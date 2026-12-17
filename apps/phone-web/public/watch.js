// Tell Me When: choose part of the picture, and the Mac says when it changes or stops changing. The Mac does the
// watching, so this phone can disconnect meanwhile; a notification brings the news.

import { pushKey } from './identity.js';
import { createSheet } from './sheet.js';

const REFRESH_MS = 500;
const NOTIFY_MS = 8000;
/** Nothing smaller than this many pixels on the phone: it couldn't be taken hold of again. */
const SMALLEST_PX = 32;
/** An edge this close to a window's edge goes to it. */
const SNAP_PX = 12;
const WHOLE = { x: 0, y: 0, w: 1, h: 1 };

/**
 * The part after a drag of (dx, dy), all as fractions of the picture. `grip` is "move", or the corner being dragged:
 * "nw", "ne", "sw" or "se". It never leaves the picture or gets smaller than `least` ({w, h}).
 */
export function dragged(part, grip, dx, dy, least = { w: 0, h: 0 }) {
  const clamp = (value, from, to) => Math.min(Math.max(value, from), Math.max(from, to));
  if (grip === 'move') return { ...part, x: clamp(part.x + dx, 0, 1 - part.w), y: clamp(part.y + dy, 0, 1 - part.h) };
  let left = part.x, top = part.y, right = part.x + part.w, bottom = part.y + part.h;
  if (grip.includes('w')) left = clamp(left + dx, 0, right - least.w);
  else right = clamp(right + dx, left + least.w, 1);
  if (grip.includes('n')) top = clamp(top + dy, 0, bottom - least.h);
  else bottom = clamp(bottom + dy, top + least.h, 1);
  return { x: left, y: top, w: right - left, h: bottom - top };
}

/** `part` with its moving edges put on the nearest of `windows`' edges, where one is within `near` ({x, y}). */
export function snapped(part, grip, windows, near, least = { w: 0, h: 0 }) {
  const lines = (from, size) => [0, 1, ...windows.flatMap(window => [window[from], window[from] + window[size]])];
  const nearest = (value, all, reach) => all.reduce((best, line) => Math.abs(line - value) <= Math.abs(best ?? Infinity) && Math.abs(line - value) <= reach
    ? line - value : best, null);
  const along = (from, size, reach, start, end) => {
    const all = lines(from, size);
    const first = part[from], last = part[from] + part[size];
    const toFirst = start ? nearest(first, all, reach) : null;
    const toLast = end ? nearest(last, all, reach) : null;
    if (start && end) { // moving: the closer of its two edges decides, and it keeps its size
      const by = toFirst === null || (toLast !== null && Math.abs(toLast) < Math.abs(toFirst)) ? toLast ?? 0 : toFirst;
      return [Math.min(1 - part[size], Math.max(0, first + by)), part[size]];
    }
    const [a, b] = [first + (toFirst ?? 0), last + (toLast ?? 0)];
    return b - a >= least[size] ? [a, b - a] : [first, part[size]];
  };
  const moving = grip === 'move';
  const [x, w] = along('x', 'w', near.x, moving || grip.includes('w'), moving || grip.includes('e'));
  const [y, h] = along('y', 'h', near.y, moving || grip.includes('n'), moving || grip.includes('s'));
  return { x, y, w, h };
}

/** The part of the picture a window takes, from the Mac's [x, y, width, height]. */
export function visible([x, y, w, h]) {
  const left = Math.max(0, x), top = Math.max(0, y);
  return { x: left, y: top, w: Math.min(1, x + w) - left, h: Math.min(1, y + h) - top };
}

const within = (promise, ms) => Promise.race([promise, new Promise((_, reject) => setTimeout(() => reject(new Error('Too slow')), ms))]);

/** `onWatching(answer)` hears from the Mac once it's watching. */
export function createWatch({ mac, screens, video, toast, onWatching }) {
  const stage = document.querySelector('#watch-stage');
  const shot = document.querySelector('#watch-shot');
  const picture = document.querySelector('#watch-picture');
  const area = document.querySelector('#watch-area');
  const whole = document.querySelector('#watch-whole');
  const note = document.querySelector('#watch-note');
  const startButton = document.querySelector('#watch-start');
  const help = document.querySelector('#watch-help');
  const goals = document.querySelectorAll('#watch-goal [data-goal]');
  let goal = 'change';
  let part = WHOLE;
  let drag = null;
  /** The windows in the picture, the one in front first; empty when the Mac can't say. */
  let windows = [];
  let timer = null;
  let frame = null;
  const sheet = createSheet(document.querySelector('#watch-sheet'), { onClosed: () => { clearInterval(timer); drag = null; } });

  function say(text) {
    note.textContent = text;
    note.hidden = !text;
  }

  // MARK: Picture
  // The page has its own copy of the picture, so the controls never cover it and zoom doesn't matter.

  function drawPicture() {
    const { videoWidth, videoHeight } = video;
    if (!videoWidth) return;
    const ratio = videoWidth / videoHeight;
    sheet.element.style.setProperty('--shape', ratio);
    const room = stage.getBoundingClientRect();
    // Room around it for the corners' dots.
    const width = Math.floor(Math.min(room.width - 12, (room.height - 20) * ratio));
    if (width < 1) return;
    shot.style.width = `${width}px`;
    shot.style.height = `${Math.floor(width / ratio)}px`;
    const pixels = Math.min(videoWidth, Math.round(width * Math.min(2, devicePixelRatio)));
    const lines = Math.round(pixels / ratio);
    if (picture.width !== pixels || picture.height !== lines) Object.assign(picture, { width: pixels, height: lines });
    picture.getContext('2d').drawImage(video, 0, 0, pixels, lines);
  }
  new ResizeObserver(() => { if (sheet.isOpen) drawPicture(); }).observe(stage);

  /** Draws the chosen part, once a frame however fast the finger moves. */
  function place(next) {
    part = next;
    frame ??= requestAnimationFrame(() => {
      frame = null;
      const percent = value => `${value * 100}%`;
      shot.style.setProperty('--left', percent(part.x));
      shot.style.setProperty('--top', percent(part.y));
      shot.style.setProperty('--right', percent(1 - part.x - part.w));
      shot.style.setProperty('--bottom', percent(1 - part.y - part.h));
      const all = part.w > 0.995 && part.h > 0.995;
      whole.disabled = all;
      area.setAttribute('aria-label', all ? 'Watching the whole picture' : `Watching ${Math.round(part.w * 100)}% by ${Math.round(part.h * 100)}% of the picture`);
    });
  }

  // MARK: Choosing

  stage.addEventListener('pointerdown', event => {
    if (drag || event.button > 0) return;
    event.preventDefault();
    const box = shot.getBoundingClientRect();
    const x = Math.min(1, Math.max(0, (event.clientX - box.left) / box.width));
    const y = Math.min(1, Math.max(0, (event.clientY - box.top) / box.height));
    const inside = x >= part.x && x <= part.x + part.w && y >= part.y && y <= part.y + part.h;
    const all = part.w > 0.995 && part.h > 0.995;
    const grip = event.target.dataset?.grip ?? (inside && !all ? 'move' : 'new');
    drag = { id: event.pointerId, x: event.clientX, y: event.clientY, box, grip, from: grip === 'new' ? { x, y, w: 0, h: 0 } : part };
    try { stage.setPointerCapture(event.pointerId); } catch {}
  });
  stage.addEventListener('pointermove', event => {
    if (!drag || event.pointerId !== drag.id) return;
    const dx = (event.clientX - drag.x) / drag.box.width;
    const dy = (event.clientY - drag.y) / drag.box.height;
    const least = { w: Math.min(1, SMALLEST_PX / drag.box.width), h: Math.min(1, SMALLEST_PX / drag.box.height) };
    const near = { x: SNAP_PX / drag.box.width, y: SNAP_PX / drag.box.height };
    const onto = (next, grip) => place(snapped(next, grip, windows, near, least));
    if (Math.hypot(event.clientX - drag.x, event.clientY - drag.y) >= 10) drag.moved = true;
    if (drag.grip !== 'new') return onto(dragged(drag.from, drag.grip, dx, dy, least), drag.grip);
    // A tap chooses a window, below; a drag on an open spot draws a new part, towards wherever the finger goes.
    if (!drag.moved) return;
    const { x, y } = drag.from;
    const corner = (dy < 0 ? 'n' : 's') + (dx < 0 ? 'w' : 'e');
    const start = {
      x: dx < 0 ? Math.max(0, x - least.w) : Math.min(x, 1 - least.w), y: dy < 0 ? Math.max(0, y - least.h) : Math.min(y, 1 - least.h), ...least
    };
    const grow = (moved, size) => Math.sign(moved) * Math.max(0, Math.abs(moved) - size);
    onto(dragged(start, corner, grow(dx, least.w), grow(dy, least.h), least), corner);
  });
  for (const type of ['pointerup', 'pointercancel']) {
    stage.addEventListener(type, event => {
      if (event.pointerId !== drag?.id) return;
      const { moved, grip, box } = drag;
      drag = null;
      if (type === 'pointercancel' || moved || !['new', 'move'].includes(grip)) return;
      const x = (event.clientX - box.left) / box.width;
      const y = (event.clientY - box.top) / box.height;
      const tapped = windows.find(window => x >= window.x && x <= window.x + window.w && y >= window.y && y <= window.y + window.h);
      if (tapped) place(tapped);
    });
  }

  /** Where the windows are, if the picture is a whole display. */
  async function findWindows() {
    windows = [];
    help.textContent = 'Drag over the part to watch. Move it, or pull a corner to fit.';
    if (!mac.can('spaces')) return;
    try {
      const [{ list }, { current }] = await Promise.all([mac.ask('spaces', { quiet: true }), screens.sources()]);
      if (!current?.startsWith('d:')) return;
      windows = (list.find(space => space.on)?.w ?? []).map(window => visible(window.r)).filter(({ w, h }) => w > 0.05 && h > 0.05);
      if (windows.length) help.textContent = 'Tap a window, or drag over the part to watch. Edges snap to windows.';
    } catch {} // without them the part is simply drawn by hand
  }
  // With a keyboard: arrows move the part, with Shift they resize it.
  area.addEventListener('keydown', event => {
    const by = { ArrowLeft: [-0.02, 0], ArrowRight: [0.02, 0], ArrowUp: [0, -0.02], ArrowDown: [0, 0.02] }[event.key];
    if (!by) return;
    event.preventDefault();
    place(dragged(part, event.shiftKey ? 'se' : 'move', ...by, { w: 0.05, h: 0.05 }));
  });
  whole.addEventListener('click', () => place(WHOLE));

  for (const choice of goals) {
    choice.addEventListener('click', () => {
      goal = choice.dataset.goal;
      for (const other of goals) other.setAttribute('aria-pressed', String(other === choice));
    });
  }

  // MARK: Watching

  /** How the Mac can reach this phone when the app is closed, or null if notifications aren't possible. */
  async function notifications() {
    if (!('Notification' in window) || !('PushManager' in window)) return null;
    // The question may take as long as the person needs; the rest mustn't.
    if (await Notification.requestPermission() !== 'granted') return null;
    return within(subscription(), NOTIFY_MS);
  }

  async function subscription() {
    const key = await pushKey();
    const worker = await navigator.serviceWorker.ready;
    const subscribe = () => worker.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key.publicKey });
    const subscribed = await subscribe().catch(async () => {
      // A subscription made with another key blocks a new one.
      await (await worker.pushManager.getSubscription())?.unsubscribe();
      return subscribe();
    });
    const { p256dh, auth } = subscribed.toJSON().keys;
    return { endpoint: subscribed.endpoint, p256dh, auth, key: key.privateKey };
  }

  startButton.addEventListener('click', async () => {
    if (startButton.getAttribute('aria-busy') === 'true') return;
    startButton.setAttribute('aria-busy', 'true');
    say('');
    const { x, y, w, h } = part;
    // The permission question must come straight from this tap.
    const push = await notifications().catch(() => null);
    try {
      onWatching(await mac.ask('watch', { x, y, w, h, goal, ...(push && { push }) }));
      sheet.close();
      if (push) toast('Watching. You can close the app; a notification will tell you.');
      else if (navigator.standalone === false) toast('Watching while this page is open. Add MacRemote to your Home Screen to get notifications.', 'info');
      else toast('Watching while this app is open. Allow notifications in Settings to hear when it’s closed.', 'info');
    } catch (error) {
      say(error.message);
    }
    startButton.removeAttribute('aria-busy');
  });

  document.querySelector('#watch-close').addEventListener('click', sheet.close);
  mac.onChange(() => { if (!mac.can('watch')) sheet.close(); });

  return {
    open() {
      sheet.open();
      say('');
      place(WHOLE);
      drawPicture();
      clearInterval(timer);
      timer = setInterval(drawPicture, REFRESH_MS);
      findWindows();
    }
  };
}
