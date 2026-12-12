// Turns touches and the key bar into input messages for the Mac.
// Trackpad mode moves the pointer relative to its position; Touch mode clicks where you tap.

const TAP_MS = 300;
const HOLD_MS = 450;
const SLOP_PX = 8;
const SCROLL_GAIN = 2;

export function createControls({ video, toolbar, keyboardInput, modeButton, onMode = () => {} }) {
  let channel = null;
  let enabled = false;
  let trackpad = true;
  const armed = new Set();
  const touches = new Map();
  let gesture = null;
  let pending = { dx: 0, dy: 0, sx: 0, sy: 0, to: null };
  let frameQueued = false;

  const send = message => {
    if (enabled && channel?.readyState === 'open') channel.send(JSON.stringify(message));
  };

  function takeMods() {
    const mods = [...armed];
    armed.clear();
    for (const button of toolbar.querySelectorAll('[data-mod]')) button.setAttribute('aria-pressed', 'false');
    return mods;
  }

  // Coalesce movement to one message per frame.
  function queue() {
    if (frameQueued) return;
    frameQueued = true;
    requestAnimationFrame(() => {
      frameQueued = false;
      if (pending.to) send({ t: 'moveTo', ...pending.to });
      if (pending.dx || pending.dy) send({ t: 'move', dx: +pending.dx.toFixed(5), dy: +pending.dy.toFixed(5) });
      if (pending.sx || pending.sy) send({ t: 'scroll', dx: Math.round(pending.sx), dy: Math.round(pending.sy) });
      pending = { dx: 0, dy: 0, sx: 0, sy: 0, to: null };
    });
  }

  function flush() {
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
    pending.to = position(x, y);
    queue();
  }

  function centre() {
    const points = [...touches.values()];
    return { x: points.reduce((sum, p) => sum + p.x, 0) / points.length, y: points.reduce((sum, p) => sum + p.y, 0) / points.length };
  }

  function onDown(event) {
    if (!enabled) return;
    event.preventDefault();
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
    if (Math.hypot(now.x - gesture.startX, now.y - gesture.startY) > SLOP_PX && touches.size === 1) gesture.moved = true;
    if (touches.size >= 2) {
      if (Math.abs(dx) + Math.abs(dy) > 0.5) gesture.moved = true;
      pending.sx += dx * SCROLL_GAIN;
      pending.sy += dy * SCROLL_GAIN;
      queue();
      return;
    }
    if (gesture.maxTouches > 1 || !gesture.moved) return;
    clearTimeout(gesture.hold);
    if (trackpad) {
      const speed = Math.hypot(dx, dy);
      const gain = 1.3 * (1 + Math.min(2.5, speed / 12));
      const width = content().width;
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

  function onUp(event) {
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
    } else if (finished.maxTouches === 1 && !finished.moved && quick) {
      if (!trackpad) moveTo(finished.startX, finished.startY), flush();
      send({ t: 'click', b: 0, mods: takeMods() });
    }
  }

  function onCancel(event) {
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

  // Typing: a hidden field brings up the phone keyboard; its edits are forwarded, then cleared.
  keyboardInput.addEventListener('beforeinput', event => {
    event.preventDefault();
    if (!enabled) return;
    if (event.inputType === 'insertText' || event.inputType === 'insertReplacementText' || event.inputType === 'insertFromPaste') {
      const text = event.data ?? event.dataTransfer?.getData('text/plain') ?? '';
      if (!text) return;
      if (armed.size && text.length === 1) sendKey(text.toLowerCase());
      else send({ t: 'text', s: text.slice(0, 256) });
    } else if (event.inputType === 'deleteContentBackward') {
      sendKey('Backspace');
    } else if (event.inputType === 'insertLineBreak' || event.inputType === 'insertParagraph') {
      sendKey('Enter');
    }
  });
  keyboardInput.addEventListener('keydown', event => {
    const special = ['Escape', 'Tab', 'ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'Home', 'End', 'PageUp', 'PageDown', 'Delete'];
    const mods = [event.metaKey && 'cmd', event.altKey && 'opt', event.ctrlKey && 'ctrl', event.shiftKey && 'shift'].filter(Boolean);
    if (special.includes(event.key) || /^F\d{1,2}$/.test(event.key) || ((event.metaKey || event.ctrlKey) && event.key.length === 1)) {
      event.preventDefault();
      sendKey(event.key.length === 1 ? event.key.toLowerCase() : event.key, mods);
    }
  });

  toolbar.addEventListener('click', event => {
    const button = event.target.closest('button');
    if (!button || !enabled) return;
    if (button.dataset.mod) {
      const on = !armed.has(button.dataset.mod);
      on ? armed.add(button.dataset.mod) : armed.delete(button.dataset.mod);
      button.setAttribute('aria-pressed', String(on));
    } else if (button.dataset.key) {
      sendKey(button.dataset.key);
    } else if (button === modeButton) {
      trackpad = !trackpad;
      modeButton.textContent = trackpad ? 'Trackpad' : 'Touch';
      modeButton.setAttribute('aria-label', `Pointer mode: ${modeButton.textContent}`);
    } else if (button.dataset.action === 'keyboard') {
      if (document.activeElement === keyboardInput) keyboardInput.blur();
      else keyboardInput.focus();
    }
  });

  video.addEventListener('pointerdown', onDown);
  video.addEventListener('pointermove', onMove);
  video.addEventListener('pointerup', onUp);
  video.addEventListener('pointercancel', onCancel);
  video.addEventListener('contextmenu', event => enabled && event.preventDefault());

  function setEnabled(value) {
    enabled = value;
    toolbar.hidden = !value;
    document.body.classList.toggle('control', value);
    if (!value) keyboardInput.blur();
  }

  return {
    attach(dataChannel) {
      channel = dataChannel;
      channel.onmessage = ({ data }) => {
        try {
          const message = JSON.parse(data);
          if (message.t === 'mode') {
            setEnabled(message.control === true);
            onMode(message.control === true, message.why);
          }
        } catch {}
      };
      channel.onclose = () => setEnabled(false);
    },
    detach() {
      if (gesture?.dragging) send({ t: 'up', b: 0 });
      gesture = null;
      touches.clear();
      setEnabled(false);
      channel = null;
    },
    get enabled() { return enabled; }
  };
}
