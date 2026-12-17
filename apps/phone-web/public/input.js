// Turns touches and the key bar into input messages for the Mac.
// Trackpad mode moves the pointer relative to its position; Touch mode clicks where you tap.

const TAP_MS = 300;
const HOLD_MS = 450;
const SLOP_PX = 8;
const SCROLL_GAIN = 2;

const MAX_ZOOM = 4;
const PINCH_PX = 24;
// Three fingers moving this far together are a swipe.
const SWIPE_PX = 44;
// Scrolling glides on after the fingers lift, slowing by this much each frame.
const GLIDE_FRICTION = 0.92;
// In Touch mode a second tap this soon and this near lands exactly on the first, so the Mac sees a double-click.
const DOUBLE_TAP_MS = 450;
const DOUBLE_TAP_PX = 24;
// Tapping a modifier twice this fast keeps it on.
const LOCK_MS = 350;
const REPEAT_DELAY_MS = 400;
const REPEAT_EVERY_MS = 60;
// The Mac takes at most 256 characters in one message.
const TEXT_PIECE = 200;
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');

// With ⌘, ⌃ or ⌥ the Mac needs the key itself, not the character it types: ⌘? is ⇧⌘/ on a US keyboard.
const SHIFTED = {
  '~': '`', '!': '1', '@': '2', '#': '3', $: '4', '%': '5', '^': '6', '&': '7', '*': '8', '(': '9', ')': '0',
  _: '-', '+': '=', '{': '[', '}': ']', '|': '\\', ':': ';', '"': "'", '<': ',', '>': '.', '?': '/'
};

/** The key to press for a typed character, and whether it needs Shift. */
export function keyFor(character) {
  if (Object.hasOwn(SHIFTED, character)) return { key: SHIFTED[character], mods: ['shift'] };
  return { key: character.toLowerCase(), mods: [] };
}

/** Cuts text into pieces the Mac accepts, never through the middle of a character or emoji. */
export function textPieces(text, size = TEXT_PIECE) {
  const characters = globalThis.Intl?.Segmenter
    ? [...new Intl.Segmenter().segment(text)].map(part => part.segment) : [...text];
  const pieces = [];
  for (let start = 0; start < characters.length; start += size) pieces.push(characters.slice(start, start + size).join(''));
  return pieces;
}

const ARROW = "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 17 23'%3E%3Cpath d='M1.5 1.5v16.5l3.900-3.600 2.600 6.300 3-1.200-2.600-6.200h5.400z' stroke='%23fff' stroke-width='1.5' stroke-linejoin='round'/%3E%3C/svg%3E";
// On a phone the Mac's pointer would be about 5 pixels tall. Never draw it smaller than this.
const POINTER_MIN_PX = 22;
// When the finger rests, the final position is sent once more on the channel that can't lose it.
const SETTLE_MS = 60;

export function createControls({
  video, pointerImage, openPointerChannel = () => null, toolbar, keyboardInput, modeButton, ripples, onMode = () => {}, onZoom = () => {}, onMenu = () => {}, onSwipe = () => {}, onLean = () => {}, onPointer = () => {}, onKeys = () => {}, touch = false
}) {
  // Pinch zoom magnifies the picture on the phone only; the Mac's screen is unchanged.
  let zoom = { scale: 1, x: 0, y: 0 };
  function applyZoom(next) {
    const width = video.offsetWidth;
    const height = video.offsetHeight;
    const scale = Math.min(MAX_ZOOM, Math.max(1, next.scale));
    zoom = scale < 1.02 ? { scale: 1, x: 0, y: 0 } : {
      scale,
      x: Math.min(0, Math.max(width * (1 - scale), next.x)),
      y: Math.min(0, Math.max(height * (1 - scale), next.y))
    };
    video.style.transform = zoom.scale === 1 ? '' : `translate(${zoom.x}px, ${zoom.y}px) scale(${zoom.scale})`;
    onZoom(zoom.scale);
    drawPointer();
  }

  /** A ring where a tap or click landed, so it's clear the tap counted. */
  function ripple(x, y, right = false) {
    if (!ripples || reducedMotion.matches) return;
    const ring = document.createElement('span');
    ring.className = right ? 'ripple right' : 'ripple';
    ring.style.left = `${x}px`;
    ring.style.top = `${y}px`;
    ring.addEventListener('animationend', () => ring.remove());
    ripples.append(ring);
  }

  // Scroll velocity from the last moments of a two-finger scroll, in pixels per frame.
  let scrollSamples = [];
  let glide = null;
  function stopGlide() {
    if (glide) cancelAnimationFrame(glide);
    glide = null;
  }
  function startGlide() {
    const now = performance.now();
    const recent = scrollSamples.filter(sample => now - sample.time < 100);
    scrollSamples = [];
    if (recent.length < 2 || reducedMotion.matches) return;
    const span = Math.max(16, recent.at(-1).time - recent[0].time);
    let vx = recent.reduce((sum, s) => sum + s.dx, 0) / span * 16;
    let vy = recent.reduce((sum, s) => sum + s.dy, 0) / span * 16;
    if (Math.hypot(vx, vy) < 4) return;
    const step = () => {
      vx *= GLIDE_FRICTION;
      vy *= GLIDE_FRICTION;
      if (Math.hypot(vx, vy) < 0.5) return stopGlide();
      pending.sx += vx;
      pending.sy += vy;
      queue();
      glide = requestAnimationFrame(step);
    };
    glide = requestAnimationFrame(step);
  }

  function showPointerMode() {
    const name = trackpad ? 'Trackpad' : 'Touch';
    modeButton.querySelector('.name').textContent = name;
    modeButton.querySelector('use').setAttribute('href', trackpad ? '#i-cursor' : '#i-hand');
    modeButton.setAttribute('aria-label', `Pointer mode: ${name}`);
  }

  let channel = null;
  let enabled = false;
  let trackpad = !touch;
  if (touch) showPointerMode();
  const armed = new Set();
  const locked = new Set();
  let lastMod = { name: '', time: 0 };
  let lastTap = null;
  const touches = new Map();
  let gesture = null;
  let pending = { dx: 0, dy: 0, sx: 0, sy: 0, to: null };
  let frameQueued = false;

  // MARK: Pointer
  // The phone owns the pointer while a finger moves it: it draws it at once and tells the Mac where it is, as
  // numbered positions on a channel that never waits for lost ones. The Mac reports the pointer too (someone may
  // use its own mouse), with the number of the last position it applied; a report that's behind is ignored.
  const pointer = { on: false, known: false, x: 0.5, y: 0.5, number: 0, unsent: false, unsettled: false };
  let lossy = null;
  let shape = { width: 17, height: 23, hotX: 1, hotY: 1 };
  let settleTimer = null;

  function usePointer(on) {
    pointer.on = on;
    pointer.known = false;
    pointer.number = 0; // the Mac counts afresh each time it allows control
    pointer.unsent = pointer.unsettled = false;
    clearTimeout(settleTimer);
    lossy = on ? openPointerChannel() : null;
    if (on) {
      pointerImage.src = ARROW;
      shape = { width: 17, height: 23, hotX: 1, hotY: 1 };
      send({ t: 'pointer', v: true });
    }
    drawPointer();
  }

  function drawPointer() {
    if (!pointerImage) return;
    const inside = pointer.x >= 0 && pointer.x <= 1 && pointer.y >= 0 && pointer.y <= 1;
    pointerImage.hidden = !(pointer.on && pointer.known && inside && video.videoWidth);
    if (pointerImage.hidden) return;
    const box = content();
    const origin = video.parentElement.getBoundingClientRect();
    // A Mac from before 0.9.3 doesn't say how many points wide the picture is; two pixels to a point is usual.
    const scale = Math.max(POINTER_MIN_PX / shape.height, box.width / (shape.of || video.videoWidth / 2));
    pointerImage.style.width = `${shape.width * scale}px`;
    pointerImage.style.height = `${shape.height * scale}px`;
    pointerImage.style.transform = `translate(${box.left - origin.left + pointer.x * box.width - shape.hotX * scale}px, ${
      box.top - origin.top + pointer.y * box.height - shape.hotY * scale}px)`;
  }
  // The key bar, the keyboard and turning the phone all resize the picture.
  new ResizeObserver(drawPointer).observe(video);
  video.addEventListener('resize', drawPointer);

  function placePointer(x, y) {
    const clamp = value => Math.min(1, Math.max(0, value));
    pointer.x = clamp(x);
    pointer.y = clamp(y);
    pointer.known = pointer.unsent = pointer.unsettled = true;
    followCursor(pointer.x, pointer.y, true);
    drawPointer();
    queue();
  }

  /** Sends where the pointer is. `sure` uses the channel that can't lose it: before a click, or at rest. */
  function sendPointer(sure) {
    pointer.unsent = false;
    const message = { t: 'moveTo', x: +pointer.x.toFixed(5), y: +pointer.y.toFixed(5), n: ++pointer.number };
    clearTimeout(settleTimer);
    if (sure || lossy?.readyState !== 'open') {
      pointer.unsettled = false;
      return send(message);
    }
    if (!enabled) return;
    lossy.send(JSON.stringify(message));
    counts.sent++;
    settleTimer = setTimeout(() => { if (pointer.unsettled) sendPointer(true); }, SETTLE_MS);
  }

  function hearPointer({ x, y, n }) {
    if (!pointer.on) return followCursor(x, y);
    // Not there yet: the phone is ahead of this report.
    if (pointer.unsent || !(n >= pointer.number)) return;
    pointer.x = x;
    pointer.y = y;
    pointer.known = true;
    followCursor(x, y);
    drawPointer();
  }

  function showPointerShape({ png, w, h, x, y, of }) {
    if (typeof png !== 'string' || ![w, h, x, y].every(Number.isFinite) || w <= 0 || h <= 0) return;
    const next = new Image();
    next.onload = () => {
      shape = { width: w, height: h, hotX: x, hotY: y, of };
      pointerImage.src = next.src;
      drawPointer();
    };
    next.src = `data:image/png;base64,${png}`;
  }

  // Counted for the stats sent to the Mac, so a lost input path can be found.
  const counts = { sent: 0, skipped: 0 };
  const send = message => {
    if (enabled && channel?.readyState === 'open') {
      channel.send(JSON.stringify(message));
      counts.sent++;
    } else {
      counts.skipped++;
    }
  };

  function takeMods() {
    const mods = [...armed];
    for (const mod of mods) if (!locked.has(mod)) armed.delete(mod);
    showMods();
    return mods;
  }

  function showMods() {
    for (const button of toolbar.querySelectorAll('[data-mod]')) {
      button.setAttribute('aria-pressed', String(armed.has(button.dataset.mod)));
      button.classList.toggle('locked', locked.has(button.dataset.mod));
    }
  }

  /** One tap uses a modifier for the next key or click; a quick second tap keeps it on until tapped again. */
  function tapMod(name) {
    const now = performance.now();
    const again = lastMod.name === name && now - lastMod.time < LOCK_MS;
    lastMod = { name, time: now };
    if (locked.has(name)) {
      locked.delete(name);
      armed.delete(name);
      lastMod.time = 0;
    } else if (again && armed.has(name)) {
      locked.add(name);
    } else if (!armed.delete(name)) {
      armed.add(name);
    }
    showMods();
  }

  // Coalesce movement to one message per frame.
  function queue() {
    if (frameQueued) return;
    frameQueued = true;
    requestAnimationFrame(() => {
      frameQueued = false;
      if (pointer.unsent) sendPointer(false);
      if (pending.to) send({ t: 'moveTo', ...pending.to });
      if (pending.dx || pending.dy) send({ t: 'move', dx: +pending.dx.toFixed(5), dy: +pending.dy.toFixed(5) });
      if (pending.sx || pending.sy) send({ t: 'scroll', dx: Math.round(pending.sx), dy: Math.round(pending.sy) });
      pending = { dx: 0, dy: 0, sx: 0, sy: 0, to: null };
    });
  }

  function flush() {
    if (pointer.on && (pointer.unsent || pointer.unsettled)) sendPointer(true);
    if (pending.to) send({ t: 'moveTo', ...pending.to });
    if (pending.dx || pending.dy) send({ t: 'move', dx: pending.dx, dy: pending.dy });
    pending = { ...pending, dx: 0, dy: 0, to: null };
  }

  // The video is letterboxed; map a touch to a 0–1 position within the picture.
  function content() {
    const rect = video.getBoundingClientRect();
    const scale = Math.min(rect.width / (video.videoWidth || 1), rect.height / (video.videoHeight || 1));
    const width = (video.videoWidth || 1) * scale;
    const height = (video.videoHeight || 1) * scale;
    return { left: rect.left + (rect.width - width) / 2, top: rect.top + (rect.height - height) / 2, width, height };
  }

  function position(x, y) {
    const box = content();
    const clamp = value => Math.min(1, Math.max(0, value));
    return { x: +clamp((x - box.left) / box.width).toFixed(5), y: +clamp((y - box.top) / box.height).toFixed(5) };
  }

  function moveTo(x, y) {
    if (pointer.on) {
      const at = position(x, y);
      return placePointer(at.x, at.y);
    }
    pending.to = position(x, y);
    queue();
  }

  /** While zoomed in, pans so the Mac's pointer (0–1 within the picture) stays in view. */
  function followCursor(x, y, moving = false) {
    if (zoom.scale === 1 || (gesture && !(moving && trackpad)) || typeof x !== 'number' || typeof y !== 'number') return;
    const width = video.offsetWidth;
    const height = video.offsetHeight;
    const fit = Math.min(width / (video.videoWidth || 1), height / (video.videoHeight || 1));
    const pictureWidth = (video.videoWidth || 1) * fit;
    const pictureHeight = (video.videoHeight || 1) * fit;
    // The pointer in the video element's own coordinates, then where it shows on screen.
    const px = (width - pictureWidth) / 2 + x * pictureWidth;
    const py = (height - pictureHeight) / 2 + y * pictureHeight;
    const sx = zoom.x + px * zoom.scale;
    const sy = zoom.y + py * zoom.scale;
    const marginX = width * 0.15;
    const marginY = height * 0.15;
    let next = null;
    if (sx < marginX || sx > width - marginX) next = { ...(next ?? zoom), x: Math.min(Math.max(sx, marginX), width - marginX) - px * zoom.scale };
    if (sy < marginY || sy > height - marginY) next = { ...(next ?? zoom), y: Math.min(Math.max(sy, marginY), height - marginY) - py * zoom.scale };
    if (next) applyZoom({ ...next, scale: zoom.scale });
  }

  function spread() {
    const [a, b] = [...touches.values()];
    return b ? Math.hypot(a.x - b.x, a.y - b.y) : 0;
  }

  function centre() {
    const points = [...touches.values()];
    return { x: points.reduce((sum, p) => sum + p.x, 0) / points.length, y: points.reduce((sum, p) => sum + p.y, 0) / points.length };
  }

  function onDown(event) {
    if (!enabled) return;
    event.preventDefault();
    stopGlide();
    try { video.setPointerCapture(event.pointerId); } catch {}
    touches.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (touches.size === 1) {
      gesture = {
        start: performance.now(), startX: event.clientX, startY: event.clientY,
        last: centre(), moved: false, maxTouches: 1, dragging: false, hold: null
      };
      gesture.hold = setTimeout(() => {
        if (!gesture || gesture.moved || gesture.maxTouches > 1) return;
        if (!trackpad) moveTo(gesture.startX, gesture.startY);
        flush();
        send({ t: 'down', b: 0, mods: takeMods() });
        gesture.dragging = true;
        navigator.vibrate?.(10);
      }, HOLD_MS);
    } else if (gesture) {
      gesture.maxTouches = Math.max(gesture.maxTouches, touches.size);
      gesture.last = centre();
      clearTimeout(gesture.hold);
      if (touches.size === 3) {
        // The first two fingers may have begun to scroll; three are a swipe and nothing else.
        gesture.swipe = { from: centre(), done: false };
        gesture.pinch = null;
        pending.sx = pending.sy = 0;
        scrollSamples = [];
      } else if (touches.size === 2) {
        gesture.pinch = { distance: spread(), centre: centre(), zoom: { ...zoom }, zooming: false };
        scrollSamples = [];
      }
    }
  }

  function onMove(event) {
    if (!enabled || !touches.has(event.pointerId) || !gesture) return;
    event.preventDefault();
    touches.set(event.pointerId, { x: event.clientX, y: event.clientY });
    const now = centre();
    const dx = now.x - gesture.last.x;
    const dy = now.y - gesture.last.y;
    gesture.last = now;
    if (Math.hypot(now.x - gesture.startX, now.y - gesture.startY) > SLOP_PX && gesture.maxTouches === 1) gesture.moved = true;
    if (gesture.swipe) {
      gesture.moved = true;
      const x = now.x - gesture.swipe.from.x;
      const y = now.y - gesture.swipe.from.y;
      if (gesture.swipe.over || touches.size !== 3) return;
      // The picture goes with the fingers, unless they're on their way up or down.
      gesture.swipe.sideways ??= Math.max(Math.abs(x), Math.abs(y)) > SLOP_PX ? Math.abs(x) > Math.abs(y) : undefined;
      if (gesture.swipe.sideways) onLean(x);
      if (gesture.swipe.done || Math.max(Math.abs(x), Math.abs(y)) < SWIPE_PX) return;
      gesture.swipe.done = true;
      onSwipe(Math.abs(x) > Math.abs(y) ? (x < 0 ? 'left' : 'right') : (y < 0 ? 'up' : 'down'));
      return;
    }
    if (touches.size === 2 && gesture.pinch) {
      const pinch = gesture.pinch;
      if (!pinch.zooming && Math.abs(spread() - pinch.distance) > PINCH_PX) pinch.zooming = true;
      if (pinch.zooming) {
        // Keep the point between the fingers under the fingers while zooming and panning.
        gesture.moved = true;
        const scale = pinch.zoom.scale * spread() / pinch.distance;
        const anchorX = (pinch.centre.x - pinch.zoom.x) / pinch.zoom.scale;
        const anchorY = (pinch.centre.y - pinch.zoom.y) / pinch.zoom.scale;
        applyZoom({ scale, x: now.x - anchorX * scale, y: now.y - anchorY * scale });
        return;
      }
    }
    if (touches.size >= 2) {
      // Two fingers never land perfectly still. Until they've really travelled, it may still be a right-click.
      if (!gesture.scrolling) {
        const from = gesture.pinch?.centre ?? now;
        if (Math.hypot(now.x - from.x, now.y - from.y) <= SLOP_PX) return;
        gesture.scrolling = gesture.moved = true;
      }
      pending.sx += dx * SCROLL_GAIN;
      pending.sy += dy * SCROLL_GAIN;
      scrollSamples.push({ time: performance.now(), dx: dx * SCROLL_GAIN, dy: dy * SCROLL_GAIN });
      if (scrollSamples.length > 12) scrollSamples.shift();
      queue();
      return;
    }
    if (gesture.maxTouches > 1 || !gesture.moved) return;
    clearTimeout(gesture.hold);
    if (trackpad) {
      const speed = Math.hypot(dx, dy);
      const gain = 1.3 * (1 + Math.min(2.5, speed / 12));
      const { width, height } = content();
      if (pointer.on && pointer.known) return placePointer(pointer.x + dx * gain / width, pointer.y + dy * gain / height);
      pending.dx += (dx * gain) / width;
      pending.dy += (dy * gain) / width;
      queue();
    } else {
      if (!gesture.dragging) {
        moveTo(gesture.startX, gesture.startY);
        flush();
        send({ t: 'down', b: 0, mods: takeMods() });
        gesture.dragging = true;
      }
      moveTo(event.clientX, event.clientY);
    }
  }

  /** The first of three fingers to lift ends the swipe; the others no longer say where it is. */
  function endSwipe() {
    if (!gesture?.swipe || gesture.swipe.over) return;
    gesture.swipe.over = true;
    onLean(null);
  }

  function onUp(event) {
    if (touches.has(event.pointerId)) endSwipe();
    if (!touches.delete(event.pointerId) || !gesture || touches.size > 0) return;
    const finished = gesture;
    gesture = null;
    clearTimeout(finished.hold);
    if (!enabled) return;
    event.preventDefault();
    flush();
    const quick = performance.now() - finished.start < TAP_MS;
    if (finished.dragging) {
      send({ t: 'up', b: 0 });
    } else if (finished.maxTouches === 2 && !finished.moved && quick) {
      if (!trackpad) moveTo(finished.startX, finished.startY), flush();
      send({ t: 'click', b: 2, mods: takeMods() });
      ripple(finished.startX, finished.startY, true);
    } else if (finished.maxTouches === 1 && !finished.moved && quick) {
      const tap = { x: finished.startX, y: finished.startY, time: performance.now() };
      if (!trackpad) {
        const second = lastTap && tap.time - lastTap.time < DOUBLE_TAP_MS
          && Math.hypot(tap.x - lastTap.x, tap.y - lastTap.y) < DOUBLE_TAP_PX;
        if (second) tap.x = lastTap.x, tap.y = lastTap.y;
        moveTo(tap.x, tap.y);
        flush();
      }
      lastTap = tap;
      send({ t: 'click', b: 0, mods: takeMods() });
      ripple(finished.startX, finished.startY);
    } else if (finished.maxTouches === 2 && finished.moved && !finished.pinch?.zooming) {
      startGlide();
    }
  }

  function onCancel(event) {
    if (touches.has(event.pointerId)) endSwipe();
    touches.delete(event.pointerId);
    if (touches.size === 0 && gesture) {
      clearTimeout(gesture.hold);
      if (gesture.dragging) send({ t: 'up', b: 0 });
      gesture = null;
    }
  }

  function sendKey(key, extra = []) {
    send({ t: 'key', k: key, mods: [...new Set([...takeMods(), ...extra])] });
  }

  function sendText(text) {
    for (const piece of textPieces(text)) send({ t: 'text', s: piece });
  }

  // Typing: a hidden field brings up the phone keyboard and its edits are forwarded to the Mac.
  // The field always holds two invisible characters. An empty field gets no "delete" event from the iPhone
  // keyboard, so without them Backspace would do nothing.
  const FILLER = '\u200B\u200B';
  function refill() {
    if (keyboardInput.value !== FILLER) keyboardInput.value = FILLER;
    keyboardInput.setSelectionRange(FILLER.length, FILLER.length);
  }
  // Backspace and Return can arrive as a key press, an edit, or both; act on the first and skip the echo.
  let lastKey = { key: '', time: 0 };
  function sendOnce(key) {
    const now = performance.now();
    if (lastKey.key === key && now - lastKey.time < 80) return;
    lastKey = { key, time: now };
    sendKey(key);
  }
  keyboardInput.addEventListener('focus', () => {
    refill();
    toolbar.querySelector('[data-action="keyboard"]')?.setAttribute('aria-pressed', 'true');
  });
  keyboardInput.addEventListener('blur', () => {
    toolbar.querySelector('[data-action="keyboard"]')?.setAttribute('aria-pressed', 'false');
  });
  keyboardInput.addEventListener('beforeinput', event => {
    // Text from predictive or non-Latin keyboards arrives as a composition, sent when it's finished.
    if (event.inputType === 'insertCompositionText') return;
    event.preventDefault();
    if (!enabled) return;
    if (event.inputType === 'insertLineBreak' || event.inputType === 'insertParagraph') {
      sendOnce('Enter');
    } else if (event.inputType.startsWith('insert')) {
      // Typing, autocorrect, paste and dictation each have their own input type; all of them carry the text.
      const text = event.data ?? event.dataTransfer?.getData('text/plain') ?? '';
      if (!text) return;
      if (text === '\n') return sendOnce('Enter');
      if (armed.size && text.length === 1) {
        const { key, mods } = keyFor(text);
        sendKey(key, mods);
      } else sendText(text);
    } else if (event.inputType.startsWith('deleteContentBackward') || event.inputType === 'deleteWordBackward') {
      sendOnce('Backspace');
    } else if (event.inputType === 'deleteContentForward') {
      sendKey('Delete');
    }
  });
  let composing = false;
  keyboardInput.addEventListener('compositionstart', () => { composing = true; });
  keyboardInput.addEventListener('compositionend', event => {
    composing = false;
    if (enabled && event.data) sendText(event.data);
    setTimeout(refill);
  });
  // Whatever happened, put the filler back so the next Backspace works too.
  keyboardInput.addEventListener('input', () => { if (!composing) refill(); });
  keyboardInput.addEventListener('keydown', event => {
    if (event.isComposing) return;
    const special = ['Escape', 'Tab', 'ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'Home', 'End', 'PageUp', 'PageDown', 'Delete'];
    const mods = [event.metaKey && 'cmd', event.altKey && 'opt', event.ctrlKey && 'ctrl', event.shiftKey && 'shift'].filter(Boolean);
    if ((event.key === 'Backspace' || event.key === 'Enter') && !mods.length) {
      event.preventDefault();
      if (enabled) sendOnce(event.key);
    } else if (special.includes(event.key) || /^F\d{1,2}$/.test(event.key) || ((event.metaKey || event.ctrlKey) && event.key.length === 1)) {
      event.preventDefault();
      if (event.key.length > 1) return sendKey(event.key, mods);
      const pressed = keyFor(event.key);
      sendKey(pressed.key, [...mods, ...pressed.mods]);
    }
  });

  // Tapping a key while typing mustn't move focus off the hidden field, or the phone keyboard would close.
  toolbar.addEventListener('pointerdown', event => {
    const button = event.target.closest('button');
    if (button && document.activeElement === keyboardInput) event.preventDefault();
    if (button && enabled && 'repeat' in button.dataset) startRepeat(button);
  });

  // Holding an arrow or Backspace repeats it, with the same modifiers throughout.
  let repeat = null;
  let skipClick = null;
  function startRepeat(button) {
    stopRepeat();
    skipClick = null;
    repeat = setTimeout(() => {
      const mods = takeMods();
      skipClick = button;
      const press = () => send({ t: 'key', k: button.dataset.key, mods });
      press();
      repeat = setInterval(press, REPEAT_EVERY_MS);
    }, REPEAT_DELAY_MS);
  }
  function stopRepeat() {
    clearTimeout(repeat);
    clearInterval(repeat);
    repeat = null;
  }
  for (const type of ['pointerup', 'pointercancel']) addEventListener(type, stopRepeat);
  addEventListener('blur', stopRepeat);
  document.addEventListener('visibilitychange', stopRepeat);
  toolbar.addEventListener('contextmenu', event => event.preventDefault());

  toolbar.addEventListener('click', event => {
    const button = event.target.closest('button');
    if (button && button === skipClick) return void (skipClick = null);
    if (!button || (!enabled && !['menu', 'keys'].includes(button.dataset.action))) return;
    if (button.dataset.action === 'menu') {
      onMenu();
    } else if (button.dataset.action === 'keys') {
      onKeys();
    } else if (button.dataset.mod) {
      tapMod(button.dataset.mod);
    } else if (button.dataset.key) {
      sendKey(button.dataset.key);
    } else if (button === modeButton) {
      trackpad = !trackpad;
      showPointerMode();
      onPointer(trackpad);
    } else if (button.dataset.action === 'fn') {
      const on = button.getAttribute('aria-pressed') !== 'true';
      button.setAttribute('aria-pressed', String(on));
      for (const key of toolbar.querySelectorAll('.fn-key')) key.hidden = !on;
      if (on) toolbar.querySelector('.fn-key')?.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: 'smooth' });
    } else if (button.dataset.action === 'keyboard') {
      if (document.activeElement === keyboardInput) keyboardInput.blur();
      else keyboardInput.focus({ preventScroll: true });
    }
  });

  video.addEventListener('pointerdown', onDown);
  video.addEventListener('pointermove', onMove);
  video.addEventListener('pointerup', onUp);
  video.addEventListener('pointercancel', onCancel);
  video.addEventListener('contextmenu', event => enabled && event.preventDefault());

  /** `keepBar` leaves the key bar in place, unused, while the phone reconnects. */
  function setEnabled(value, keepBar = false) {
    enabled = value;
    if (!value) stopRepeat();
    if (!value) keyboardInput.blur();
    if (keepBar) return;
    toolbar.hidden = !value;
    document.body.classList.toggle('control', value);
  }

  return {
    attach(dataChannel) {
      channel = dataChannel;
      channel.onmessage = ({ data }) => {
        try {
          const message = JSON.parse(data);
          if (message.t === 'cursor') return hearPointer(message);
          if (message.t === 'cursor-image') return showPointerShape(message);
          if (message.t === 'mode') {
            setEnabled(message.control === true);
            usePointer(message.control === true && message.pointer === true);
            onMode(message.control === true, message.why, message);
          }
        } catch {}
      };
      channel.onclose = () => { if (channel === dataChannel) setEnabled(false, true); };
    },
    /** With `hold`, the zoom and the key bar stay as they are, ready for the next connection. */
    detach({ hold = false } = {}) {
      stopGlide();
      if (gesture?.dragging) send({ t: 'up', b: 0 });
      endSwipe();
      gesture = null;
      touches.clear();
      if (!hold) {
        applyZoom({ scale: 1, x: 0, y: 0 });
        armed.clear();
        locked.clear();
        showMods();
      }
      setEnabled(false, hold);
      usePointer(false);
      channel = null;
    },
    get enabled() { return enabled; },
    /** Presses one of the Mac's special keys: volume, brightness or music. */
    media(key) { send({ t: 'media', k: key }); },
    inputStats() { return { inputSent: counts.sent, inputSkipped: counts.skipped, inputChannel: channel?.readyState ?? 'none' }; },
    resetZoom() { applyZoom({ scale: 1, x: 0, y: 0 }); }
  };
}
