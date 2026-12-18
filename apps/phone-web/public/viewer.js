import { createControls } from '/input.js';
import {
  deviceId, forgetPairing, fromBase64url, hmac, loadPairing, pairCode, parsePairingLink, phoneKey, randomNonce, savePairing, signed,
  verify
} from '/identity.js';
import { createLock } from '/lock.js';
import { openRoom } from '/relay.js';
import { scanPairingCode } from '/scan.js';
import { createScreens } from '/screens.js';
import { createAutoQuality, createDetail, isLocalRoute, pictureDetail } from '/quality.js';
import { createMac } from '/mac.js';
import { createLevels } from '/levels.js';
import { createLater } from '/later.js';
import { createBell } from '/bell.js';
import { createDesktops } from '/desktops.js';
import { createCurtain } from '/curtain.js';
import { createExtend } from '/extend.js';
import { createSound, tuned } from '/sound.js';
import { createMacs } from '/macs.js';
import { createSheet, icon } from '/sheet.js';
import { createSpeed, createSpring, resist } from '/motion.js';

const ICE_SERVERS = [{ urls: 'stun:stun.cloudflare.com:3478' }];
const video = document.querySelector('#video');
const stage = document.querySelector('#stage');
const panel = document.querySelector('#panel');
const status = document.querySelector('#status');
const stateWord = document.querySelector('#state-word');
const button = document.querySelector('#connect');
const scanButton = document.querySelector('#scan');
const installTip = document.querySelector('#install-tip');
const statsLine = document.querySelector('#stats');
const qualityChoices = document.querySelectorAll('#quality [data-quality]');
const topbar = document.querySelector('#topbar');
const copyButton = document.querySelector('#copy');
const pasteButton = document.querySelector('#paste');
const zoomReset = document.querySelector('#zoom-reset');
const toastLine = document.querySelector('#toast');
const menuDetail = document.querySelector('#menu-detail');
const held = document.querySelector('#held');
const resumingLine = document.querySelector('#resuming');
const clipboardButtons = document.querySelector('#clipboard');
const toolbar = document.querySelector('#toolbar');
const toggleKeys = document.querySelector('#toggle-keys');
const pairCodeLine = document.querySelector('#pair-code');
const unlockButton = document.querySelector('#unlock');
const mediaTiles = document.querySelector('#media');
const levelTiles = document.querySelector('#levels');
const say = (...message) => toast(...message);
const mac = createMac();
const screens = createScreens({ mac, toast: say });
const desktops = createDesktops({ mac, screens, toast: say, pictureBox: () => pictureBox(), onPlace: place => showPlace(place) });
const bell = createBell({ mac, toast: say });
createCurtain({ mac, toast: say });
const extend = createExtend({
  mac, toast: say, pictureArea: () => ({ w: video.offsetWidth, h: video.offsetHeight }), onShown: () => closeMenu()
});

// These pages' scripts come after the picture.
const later = createLater({ mac, toast: say });
let filesChannel = null;
const filesButton = document.querySelector('#files');
const files = later.page(filesButton, async () => {
  const page = (await import('/files.js')).createFiles({ toast: say });
  if (filesChannel) page.attach(filesChannel);
  return page;
});
later.page(document.querySelector('#actions'), async () => (await import('/actions.js')).createActions({ mac, toast: say }), 'actions');
later.page(document.querySelector('#view'), async () => (await import('/view.js')).createView({ mac }), 'view');
later.page(document.querySelector('#watch'), async () => {
  const page = (await import('/watch.js')).createWatch({ mac, screens, video, toast: say, onWatching: bell.show });
  return { open: () => bell.isWatching ? bell.offerStop() : page.open() };
}, 'watch');
const sound = createSound({
  mac, toast: (...message) => toast(...message),
  openChannel: () => peer?.createDataChannel('sound', { ordered: false, maxRetransmits: 0 }) ?? null
});
const macs = createMacs({
  toast: (...message) => toast(...message),
  scan: () => scanButton.click(),
  async leave() {
    disconnect();
    await wait(200); // lets the goodbye out before the page starts over
  }
});
const otherMac = document.querySelector('#other-mac');
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));

let peer = null;
let room = null;
/** True while a pairing code is being used. */
let pairingNow = false;
/** Set by the Disconnect button: stop reconnecting until the person taps Connect. */
let stopped = false;
/** Set when the network changes or the app comes back to the screen: reconnect now if the video is down. */
let nudged = false;
/** Set when the app returns to the screen, so time spent in the background isn't taken for a frozen picture. */
let stallReset = false;
/** The Mac's owner clicked Disconnect: don't reconnect by ourselves. */
let endedByMac = false;
let endReason = null;
let endMinutes = null;
/** How the picture is travelling, for the menu. */
let route = null;
let viewOnly = false;
let viewOnlyReason = 'View only';
let inputChannel = null;
// Sharp sends as many pixels as this phone can show, and all the Mac has once zoomed in. Fast sends a quarter as many as
// the Mac has, for less delay on slow networks. Automatic picks between them. Full always sends every pixel.
let quality = ['fast', 'sharp', 'full'].includes(localStorage.getItem('quality')) ? localStorage.getItem('quality') : 'auto';
let auto = createAutoQuality();
const qualityNow = document.querySelector('#quality-now');

function showQuality() {
  for (const choice of qualityChoices) choice.setAttribute('aria-pressed', String(choice.dataset.quality === quality));
  qualityNow.textContent = quality === 'auto' && inputChannel ? `${auto.sharp ? 'Sharp' : 'Fast'} now. Changes with the network.`
    : 'Sharp, or Fast while the network struggles.';
}

let zoomScale = 1;
const detail = createDetail({
  needed() {
    const box = pictureBox();
    return box ? box.width * box.height * (zoomScale * devicePixelRatio) ** 2 : 0;
  },
  onChange: () => sendQuality()
});
video.addEventListener('resize', detail.look);
addEventListener('resize', detail.look);

function sendQuality() {
  // A Mac from before `full` takes it for `sharp`, which was every pixel then.
  if (inputChannel?.readyState === 'open') inputChannel.send(JSON.stringify({ t: 'quality', v: pictureDetail(quality, { autoSharp: auto.sharp, zoomedIn: detail.full }) }));
}

for (const choice of qualityChoices) {
  choice.addEventListener('click', () => {
    quality = choice.dataset.quality;
    auto = createAutoQuality();
    localStorage.setItem('quality', quality);
    showQuality();
    sendQuality();
  });
}
showQuality();
const controls = createControls({
  video,
  pointerImage: document.querySelector('#pointer'),
  openPointerChannel: () => peer?.createDataChannel('pointer', { ordered: false, maxRetransmits: 0 }) ?? null,
  toolbar,
  keyboardInput: document.querySelector('#keyboard-input'),
  modeButton: document.querySelector('#mode'),
  ripples: document.querySelector('#ripples'),
  onMenu: () => openMenu(),
  // Three fingers, as on a Mac's trackpad: the desktop on the right comes in as the fingers go left.
  onSwipe: way => {
    if (way === 'up') desktops.open();
    else if (way !== 'down') desktops.step(way === 'left' ? 1 : -1);
  },
  onLean: x => lean(x),
  onKeys: () => setAllKeys(!allKeys),
  touch: localStorage.getItem('pointer') === 'touch',
  onPointer(trackpad) {
    localStorage.setItem('pointer', trackpad ? 'trackpad' : 'touch');
    toast(trackpad ? 'Trackpad: slide to move the Mac\'s pointer' : 'Touch: tap exactly where you want to click', 'info');
  },
  onZoom(scale) {
    zoomReset.hidden = scale === 1;
    zoomScale = scale;
    detail.look();
  },
  onMode: (control, why, message) => {
    viewOnly = !control;
    mac.offer(control ? message.can : []);
    macs.named(message.name);
    offerControl(control);
    viewOnlyReason = why === 'accessibility' ? 'View only until you allow MacRemote in Accessibility on your Mac' : 'View only';
  }
});

zoomReset.addEventListener('click', () => controls.resetZoom());

// MARK: Control panel

/** Where the Mac's picture is on this screen when nothing has moved it. */
function pictureBox() {
  if (!video.videoWidth) return null;
  const scale = Math.min(video.offsetWidth / video.videoWidth, video.offsetHeight / video.videoHeight);
  const [width, height] = [video.videoWidth * scale, video.videoHeight * scale];
  return { left: (video.offsetWidth - width) / 2, top: (video.offsetHeight - height) / 2, width, height };
}

/** How far the picture moves up so the Mac stays in view above the panel: only as much as it needs, and as there's room for. */
function liftFor(panelHeight) {
  if (!video.videoWidth || matchMedia('(orientation: landscape)').matches) return 0;
  const { top, height } = pictureBox();
  const room = top - parseFloat(getComputedStyle(topbar).top);
  return Math.max(0, Math.min(room, top + height + 10 - (innerHeight - panelHeight)));
}
const menuSheet = createSheet(document.querySelector('#menu'), {
  onMove(shown, byHand) {
    stage.style.transition = byHand ? 'none' : shown ? 'transform var(--standard) var(--ease-smooth)' : 'transform var(--leave) var(--ease-smooth)';
    const lift = shown ? liftFor(menu.offsetHeight) * shown : 0;
    stage.style.transform = lift ? `translateY(${-lift}px)` : '';
  }
});
const menu = menuSheet.element;
// Half-height pages are as tall as the panel they come from, so the picture stays where it is.
new ResizeObserver(() => menu.offsetHeight && document.documentElement.style.setProperty('--half', `${menu.offsetHeight}px`)).observe(menu);
const levels = createLevels({ mac, toast: (...message) => toast(...message), isOpen: () => menuSheet.isOpen });
const settings = createSheet(document.querySelector('#settings-sheet'));
document.querySelector('#settings').addEventListener('click', settings.open);
document.querySelector('#settings-close').addEventListener('click', settings.close);
const guide = createSheet(document.querySelector('#guide'), { onClosed: () => localStorage.setItem('guide', 'seen') });
document.querySelector('#guide-close').addEventListener('click', guide.close);
document.querySelector('#gestures').addEventListener('click', guide.open);

/** Shows only the menu items that work right now. */
function offerControl(control) {
  clipboardButtons.hidden = levelTiles.hidden = mediaTiles.hidden = toggleKeys.closest('label').hidden = !control;
}

function showMenuDetail() {
  menuDetail.textContent = resuming ? 'Reconnecting…' : `${viewOnly ? 'Viewing' : 'Controlling'}${route ? ` ${route}` : ''}`;
}

function openMenu() {
  showMenuDetail();
  menuSheet.open();
  levels.look();
  extend.look();
}
const closeMenu = menuSheet.close;
document.querySelector('#more').addEventListener('click', openMenu);
document.querySelector('#menu-close').addEventListener('click', closeMenu);
// Every button closes the panel (each also has its own listener), except those that open a page over it, the ones that
// stay lit, and the sound, brightness and music buttons, which can be tapped again and again.
menu.addEventListener('click', event => {
  const button = event.target.closest('button');
  if (!button) return;
  if (button.dataset.media) {
    if (button.dataset.media !== 'mute' || !levels.toggleMute()) controls.media(button.dataset.media);
    return;
  }
  if (button.getAttribute('role') !== 'switch' && !('page' in button.dataset)) closeMenu();
});

// The key bar can be hidden for more room; the floating ••• button stays for the menu.
let keysHidden = localStorage.getItem('keys') === 'hidden';
function showKeys() {
  document.body.classList.toggle('keys-hidden', keysHidden);
  toggleKeys.checked = !keysHidden;
}
toggleKeys.addEventListener('change', () => {
  keysHidden = !toggleKeys.checked;
  localStorage.setItem('keys', keysHidden ? 'hidden' : 'shown');
  showKeys();
});
showKeys();
if (!('switch' in HTMLInputElement.prototype)) document.documentElement.classList.add('no-switch');

// One row of keys by default, all of them with the arrow or a swipe up. People who knew the full bar start with it.
const allKeysButton = document.querySelector('#all-keys');
const BAR_SWIPE_PX = 22;
const knewFullBar = !localStorage.getItem('bar') && localStorage.getItem('guide') === 'seen';
let allKeys = knewFullBar || localStorage.getItem('bar') === 'all';

function setAllKeys(all, { still = false } = {}) {
  const before = toolbar.offsetHeight;
  const beforeWidth = toolbar.offsetWidth;
  allKeys = all;
  document.body.classList.toggle('all-keys', all);
  allKeysButton.setAttribute('aria-expanded', String(all));
  allKeysButton.setAttribute('aria-label', all ? 'Fewer keys' : 'All keys');
  if (still) return;
  localStorage.setItem('bar', all ? 'all' : 'few');
  // The page takes its new shape at once; the bar and the picture then travel there from where they were.
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  const motion = { duration: 320, easing: 'cubic-bezier(0.32, 0.72, 0, 1)' };
  if (matchMedia('(orientation: landscape)').matches) {
    const wider = toolbar.offsetWidth - beforeWidth;
    if (wider > 0) toolbar.animate({ transform: [`translateX(${wider}px)`, 'none'] }, motion);
    stage.animate({ transform: [`translateX(${wider / 2}px)`, 'none'] }, motion);
    return;
  }
  const moved = toolbar.offsetHeight - before;
  if (!moved) return;
  toolbar.animate({ transform: [`translateY(${moved}px)`, 'none'] }, motion);
  stage.animate({ transform: [`translateY(${moved / 2}px)`, 'none'] }, motion);
}
setAllKeys(allKeys, { still: true });

// In landscape the keys take the width the picture leaves over, and may use the camera's strip when it's on the far side.
const noteRatio = () => video.videoWidth && document.documentElement.style.setProperty('--ratio', String(video.videoWidth / video.videoHeight));
video.addEventListener('resize', noteRatio);
video.addEventListener('loadedmetadata', noteRatio);
/** 90 means the phone's top is at the left. */
const noteCamera = () => document.documentElement.classList.toggle('camera-left', window.orientation === 90);
window.addEventListener('orientationchange', noteCamera);
noteCamera();

let barSwipe = null;
toolbar.addEventListener('pointerdown', event => { barSwipe = { id: event.pointerId, x: event.clientX, y: event.clientY, done: false }; });
toolbar.addEventListener('pointermove', event => {
  if (barSwipe?.id !== event.pointerId || barSwipe.done || matchMedia('(orientation: landscape)').matches) return;
  const y = event.clientY - barSwipe.y;
  if (Math.abs(y) < BAR_SWIPE_PX || Math.abs(y) < Math.abs(event.clientX - barSwipe.x)) return;
  barSwipe.done = true;
  if (allKeys !== y < 0) setAllKeys(y < 0);
});
// A swipe that ends on a key doesn't press it.
toolbar.addEventListener('click', event => {
  if (barSwipe?.done) event.stopImmediatePropagation();
  barSwipe = null;
}, true);

// MARK: Desktop swipes: the picture goes with the fingers at once, then the Mac brings in the next desktop.

let leaning = 0;
let leanSpeed = null;
const leanBack = createSpring(() => leaning, x => {
  leaning = x;
  stage.style.translate = x ? `${x}px 0` : '';
});

/** `x` is how far the fingers have gone, or null once they've lifted. */
function lean(x) {
  if (x === null) return void (leaning && leanBack.to(0, leanSpeed?.at() ?? 0));
  if (!desktops.available) return;
  if (!leaning || leanBack.moving) leanSpeed = createSpeed();
  leanBack.stop();
  leaning = resist(x, stage.clientWidth * (desktops.isEnd(x < 0 ? 1 : -1) ? 0.06 : 0.3));
  leanSpeed.add(leaning);
  stage.style.translate = `${leaning}px 0`;
}

// The phone keyboard covers the bottom of the screen without resizing the page; lift the key bar above it.
if (window.visualViewport) {
  const fitKeyboard = () => {
    const covered = Math.max(0, innerHeight - visualViewport.height - visualViewport.offsetTop);
    document.documentElement.style.setProperty('--kb', `${Math.round(covered)}px`);
    document.body.classList.toggle('keyboard-open', covered > 80);
  };
  visualViewport.addEventListener('resize', fitKeyboard);
  visualViewport.addEventListener('scroll', fitKeyboard);
}

// MARK: Face ID

const lock = createLock({ button: document.querySelector('#lock'), toast: (...message) => toast(...message) });

/** With the lock on, waits for Face ID (or the passcode) before connecting. */
async function unlocked() {
  if (!lock.required || lock.unlocked) return;
  show('Unlock to connect to your Mac.', false, { busy: false, state: 'off', word: 'Locked' });
  unlockButton.hidden = false;
  try {
    await new Promise(resolve => {
      unlockButton.onclick = async () => { if (await lock.unlock()) resolve(); };
    });
  } finally {
    unlockButton.hidden = true;
    unlockButton.onclick = null;
  }
}

let toastTimer = null;
const TOAST_ICONS = { done: 'check', error: 'warning', info: 'info' };
/** `kind` is done, error or info. Errors stay longer: there's more to read. With `retry`, they carry a button for it. */
function toast(message, kind = 'done', retry = null) {
  const text = document.createElement('span');
  text.textContent = message;
  const parts = [icon(TOAST_ICONS[kind]), text];
  if (retry) {
    const again = document.createElement('button');
    again.textContent = 'Try Again';
    again.addEventListener('click', () => {
      hideToast();
      retry();
    });
    parts.push(again);
  }
  showToast(kind, ...parts);
}

/** One capsule: while it's up, new words take the old ones' place and it changes its width to fit. */
function showToast(kind, ...parts) {
  const before = toastLine.hidden || toastLine.classList.contains('leaving') ? 0 : toastLine.offsetWidth;
  if (parts.length) toastLine.replaceChildren(...parts);
  toastLine.dataset.kind = kind;
  toastLine.classList.remove('leaving');
  toastLine.hidden = false;
  const after = toastLine.offsetWidth;
  if (before && parts.length && !matchMedia('(prefers-reduced-motion: reduce)').matches) {
    const motion = { duration: 240, easing: 'cubic-bezier(0.32, 0.72, 0, 1)' };
    if (before !== after) toastLine.animate({ width: [`${before}px`, `${after}px`] }, motion);
    for (const part of parts) part.animate({ opacity: [0, 1] }, motion);
  }
  clearTimeout(toastTimer);
  toastTimer = setTimeout(hideToast, kind === 'error' ? 10000 : 2500);
}
function hideToast() {
  clearTimeout(toastTimer);
  toastLine.classList.add('leaving');
  toastTimer = setTimeout(() => { toastLine.hidden = true; }, 200);
}
// An error can be put away once it's read.
toastLine.addEventListener('click', event => { if (!event.target.closest('button')) hideToast(); });

/** Where the person is among the Mac's desktops: a dot for each, the current one long, and its name once it's known. */
function showPlace(place) {
  let dots = toastLine.querySelector('.dots');
  if (!place) return void (toastLine.hidden ||= !!dots);
  const { name = '', at, of } = place;
  const fresh = toastLine.hidden || dots?.childElementCount !== of;
  const text = fresh ? document.createElement('span') : toastLine.lastElementChild;
  if (fresh) {
    dots = document.createElement('span');
    dots.className = 'dots';
    dots.setAttribute('aria-hidden', 'true');
    dots.append(...Array.from({ length: of }, () => document.createElement('i')));
  }
  [...dots.children].forEach((dot, index) => dot.classList.toggle('here', index === at));
  if (name) text.textContent = name;
  if (fresh) showToast('place', dots, text);
  else showToast('place');
}

// The top bar fades while unused so it covers less of the Mac's screen.
let idleTimer = null;
function wakeTopbar() {
  topbar.classList.remove('idle');
  clearTimeout(idleTimer);
  idleTimer = setTimeout(() => topbar.classList.add('idle'), 3000);
}
topbar.addEventListener('pointerdown', wakeTopbar);

// Clipboard: explicit taps only, because browsers allow clipboard access just after a tap.
let clipboardRequests = new Map();
let nextClipboardId = 1;

function onChannelMessage({ data }) {
  let message;
  try { message = JSON.parse(data); } catch { return; }
  if (screens.handle(message) || mac.handle(message) || bell.handle(message)) return;
  if (message.t === 'clip' && clipboardRequests.has(message.id)) {
    clipboardRequests.get(message.id)(message);
    clipboardRequests.delete(message.id);
  }
}

/** An error message from the Mac, safe to show as is. */
class MacSays extends Error {}

/** Asks the Mac for its clipboard text. With `copyFirst`, the Mac presses ⌘C first, copying what's selected. */
function macClipboard(copyFirst = false) {
  return new Promise((resolve, reject) => {
    if (inputChannel?.readyState !== 'open') return reject(new MacSays('Not connected'));
    const id = nextClipboardId++;
    clipboardRequests.set(id, message => typeof message.s === 'string'
      ? resolve(message) : reject(new MacSays(message.error ?? 'The Mac clipboard has no text')));
    inputChannel.send(JSON.stringify({ t: 'clip-get', id, copy: copyFirst }));
    setTimeout(() => clipboardRequests.delete(id) && reject(new MacSays('Your Mac did not answer')), 5000);
  });
}

copyButton.addEventListener('click', async () => {
  wakeTopbar();
  // One tap: the Mac copies its current selection, then the text comes to this phone.
  const reply = macClipboard(true);
  try {
    // Safari keeps the tap's permission only if the write starts now, with the text arriving later.
    if (window.ClipboardItem && navigator.clipboard?.write) {
      await navigator.clipboard.write([new ClipboardItem({
        'text/plain': reply.then(message => new Blob([message.s], { type: 'text/plain' }))
      })]);
    } else {
      await navigator.clipboard.writeText((await reply).s);
    }
    toast((await reply).truncated ? 'Copied the first 32,000 characters from your Mac' : 'Copied from your Mac');
  } catch (error) {
    const fromMac = await reply.then(() => null, macError => macError);
    toast(fromMac instanceof MacSays ? fromMac.message : 'Could not copy to this phone', 'error');
  }
});

pasteButton.addEventListener('click', async () => {
  wakeTopbar();
  let text;
  try {
    text = await navigator.clipboard.readText();
  } catch {
    toast('Tap Paste when your phone asks, to send its clipboard', 'info');
    return;
  }
  if (!text) return toast('Your phone\'s clipboard has no text', 'info');
  if (inputChannel?.readyState !== 'open') return toast('Not connected', 'error');
  inputChannel.send(JSON.stringify({ t: 'clip-set', s: text.slice(0, 32000), paste: true }));
  toast(text.length > 32000 ? 'Pasted the first 32,000 characters on your Mac' : 'Pasted on your Mac');
});

function disconnect() {
  stopped = true;
  // Say goodbye first, so the Mac knows this was on purpose and not a lost connection.
  room?.send({ t: 'bye' });
  peer?.close();
  room?.close();
  retryNow?.();
}
document.querySelector('#disconnect').addEventListener('click', disconnect);

// After a network change or a return to the screen, don't wait for timeouts to notice the video is down.
function nudge() {
  if (!stopped && peer?.connectionState !== 'connected') {
    nudged = true;
    // The relay socket often dies with the old network; start over on a fresh one. Not while pairing,
    // which has its own one-time code, and not mid-handshake, where the answer still has to go out on it.
    if (!pairingNow && !peer) room?.close();
  }
  retryNow?.();
}
addEventListener('online', nudge);
navigator.connection?.addEventListener?.('change', nudge);
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState !== 'visible') return lock.noteHidden();
  lock.noteVisible();
  returnedAt = performance.now();
  // Back after a long time away with the lock on: end the session; it asks for Face ID before reconnecting.
  if (lock.required && !lock.unlocked) {
    show('Unlock to connect to your Mac.', false, { state: 'off', word: 'Locked' });
    peer?.close();
  }
  stallReset = true;
  reloadIfUpdated();
  nudge();
});

// iPhone resumes a Home Screen app or Safari tab without reloading it, so an open page could stay on an old
// version for days. Check on returning to the screen, and every few minutes while not connected.
async function deployedVersion() {
  try {
    return (await (await fetch('/version', { cache: 'no-store' })).json()).version;
  } catch {
    return null;
  }
}
const loadedVersion = deployedVersion();
async function reloadIfUpdated() {
  // The saved copy opens the page, so that's what has to be renewed first; its answer comes as a message.
  const worker = navigator.serviceWorker?.controller;
  if (worker) return worker.postMessage('check');
  const [loaded, now] = await Promise.all([loadedVersion, deployedVersion()]);
  if (loaded && now && loaded !== now) location.reload();
}
setInterval(() => { if (!panel.hidden) reloadIfUpdated(); }, 5 * 60 * 1000);
let returnedAt = performance.now();
navigator.serviceWorker?.addEventListener('message', ({ data }) => {
  // Never in the middle of using the Mac: only before the picture is up, or on coming back to the app.
  if (data === 'updated' && !pairingNow && (!panel.hidden || performance.now() - returnedAt < 5000)) location.reload();
});

/** An error the user has to act on; the page stops retrying. */
class Stop extends Error {}

/** Anything the phone keeps retrying, but that the person may be able to fix. */
class Trouble extends Error {}
const NO_ANSWER = 'Your Mac isn\'t answering. Trying again… If you removed this phone in MacRemote, scan a new pairing code.';
const NO_ROUTE = 'Your Mac answered, but this network blocks the direct connection. Trying again… Another Wi-Fi network or mobile data may work.';
const NO_DISPLAY = 'Your Mac has no display on, so there\'s nothing to show. Trying again… If it\'s a laptop, open its lid.';
/** What went wrong last time, so the next attempt keeps saying so instead of a plain "Connecting…". */
let trouble = null;
/** Why the Mac ended a session, when that's for good. A Mac older than 0.9 gives no reason. */
const FINAL_REASONS = [undefined, 'stopped', 'off', 'idle', 'removed', 'replaced'];

// MARK: Reconnecting
// After a short drop the last picture stays, dimmed, with the key bar where it was, so nothing jumps while the
// phone reconnects. The full connect screen returns if that takes long, or if the person has something to do.
const HOLD_MS = 12000;
const HELD_PX = 2048;
let resuming = false;
let holdTimer = null;
let heldMessage = null;

function holdPicture() {
  if (resuming || !panel.hidden || !video.videoWidth || (lock.required && !lock.unlocked)) return;
  const scale = Math.min(1, HELD_PX / Math.max(video.videoWidth, video.videoHeight));
  held.width = Math.round(video.videoWidth * scale);
  held.height = Math.round(video.videoHeight * scale);
  held.getContext('2d').drawImage(video, 0, 0, held.width, held.height);
  held.style.transform = video.style.transform;
  held.hidden = resumingLine.hidden = false;
  resuming = true;
  document.body.classList.add('resuming');
  offerControl(false);
  showMenuDetail();
  holdTimer = setTimeout(() => {
    const message = heldMessage ?? ['Can\'t reach your Mac. Trying again…', true, { busy: true }];
    releasePicture();
    show(...message);
  }, HOLD_MS);
}

/** Ends the hold, because the picture is back or the connect screen takes over. */
function releasePicture() {
  clearTimeout(holdTimer);
  heldMessage = null;
  if (!resuming) return;
  resuming = false;
  document.body.classList.remove('resuming');
  resumingLine.hidden = true;
  const put = () => {
    if (resuming) return;
    held.hidden = true;
    held.width = held.height = 0; // gives back the memory
  };
  // The dimmed picture clears into the live one.
  if (panel.hidden && held.animate) held.animate({ opacity: [1, 0] }, { duration: 220, easing: 'ease-out' }).finished.then(put, put);
  else put();
}

/** The drawn Mac's screen grows into the place of the real picture. */
function growInto() {
  const drawn = document.querySelector('#art .screen').getBoundingClientRect();
  const real = video.getBoundingClientRect();
  if (!drawn.width || !video.videoWidth) return;
  const scale = Math.min(real.width / video.videoWidth, real.height / video.videoHeight) * video.videoWidth / drawn.width;
  const middle = box => [box.left + box.width / 2, box.top + box.height / 2];
  const [x, y] = middle(drawn);
  const [toX, toY] = middle(real);
  panel.style.transformOrigin = `${x}px ${y + panel.scrollTop}px`;
  panel.style.setProperty('--into', `translate(${toX - x}px, ${toY - y}px) scale(${scale})`);
}

let leaving = null;
/** The Mac's picture is on screen: open the connect screen into it, or drop the held frame. */
function reveal() {
  releasePicture();
  trouble = null;
  later.fetchAll();
  if (panel.hidden || leaving) return;
  topbar.hidden = false;
  wakeTopbar();
  growInto();
  panel.classList.add('leaving');
  leaving = setTimeout(() => {
    leaving = null;
    panel.hidden = true;
    panel.classList.remove('leaving');
    if (!viewOnly && controls.enabled && localStorage.getItem('guide') !== 'seen') guide.open();
    else if (knewFullBar && !localStorage.getItem('bar') && controls.enabled && matchMedia('(orientation: portrait)').matches) {
      localStorage.setItem('bar', 'all');
      toast('Swipe the keys down for a bigger picture', 'info');
    }
  }, 440);
}

/** The status words shared with the Mac app (apps/mac-agent/DESIGN.md), always shown with a symbol. */
const NOT_PAIRED = 'Not paired';
const steps = document.querySelector('#steps');
const STATE_WORDS = { ready: 'Ready', connecting: 'Connecting…', connected: 'Connected', off: 'Off', attention: 'Needs attention' };

/** Shows a message. `offerScan` adds the Scan Pairing Code button, for any time the phone isn't connected.
    `state` picks the status word: still working means Connecting…, otherwise the person has something to do.
    `word` says it more exactly than the state's own word. `now` shows it even while the last picture is being held for a
    quick reconnect. */
function show(message, offerScan = false, { busy = !offerScan, state = busy ? 'connecting' : 'attention', word = STATE_WORDS[state], now = !!trouble } = {}) {
  if (resuming && state === 'connecting' && !now) {
    heldMessage = [message, offerScan, { busy, state, word }];
    return;
  }
  // Nothing to hold on to any more: put the key bar and zoom away too.
  if (resuming && !peer) controls.detach();
  releasePicture();
  clearTimeout(leaving);
  leaving = null;
  panel.classList.remove('leaving');
  panel.hidden = false;
  panel.dataset.state = state;
  stateWord.textContent = panel.dataset.word = word;
  // The first time, what to do comes as steps instead of a sentence.
  steps.hidden = !(status.hidden = word === NOT_PAIRED);
  pairCodeLine.hidden = true;
  statsLine.hidden = true;
  topbar.hidden = true;
  closeMenu();
  guide.close();
  status.textContent = message;
  scanButton.hidden = !offerScan;
  otherMac.hidden = !macs.others || state === 'connected';
  // In Safari (not the Home Screen app) on iPhone, suggest installing before pairing.
  installTip.hidden = !(offerScan && navigator.standalone === false);
}

scanButton.addEventListener('click', async () => {
  try {
    const link = await scanPairingCode({
      overlay: document.querySelector('#scanner'), camera: document.querySelector('#camera'),
      hint: document.querySelector('#scan-hint'), cancel: document.querySelector('#scan-cancel')
    });
    if (!link) return;
    // Start over with the scanned link, ending any connection attempt in progress.
    history.replaceState(null, '', location.pathname + link);
    location.reload();
  } catch (error) {
    show(error.name === 'NotAllowedError'
      ? 'Camera access was blocked. Allow the camera for this site in Settings, then try again.'
      : `Can't scan: ${error.message}.`, true);
  }
});

function deviceName() {
  return /iPhone|iPad|Android/.exec(navigator.userAgent)?.[0] ?? 'Phone';
}

async function waitForMac(current) {
  await current.opened;
  const first = await current.next(['mac-online', 'mac-offline'], 10000);
  if (first.t === 'mac-offline') {
    show('Waiting for your Mac. Open MacRemote and turn on remote access. If you updated MacRemote recently, it may need you to pair again.',
      true, { busy: true });
    await current.next(['mac-online']);
  }
}

async function pair(link) {
  if (!crypto.subtle) throw new Stop('Open the pairing link over HTTPS.');
  show('Pairing with your Mac…');
  const key = await phoneKey();
  const current = room = openRoom(link.macId);
  pairingNow = true;
  try {
    await waitForMac(current);
    current.send({
      t: 'pair-request', pub: key.publicKey, name: deviceName(),
      proof: await hmac(link.secret, signed.pairProof(link.macId, key.publicKey))
    });
    show('Confirm the pairing on your Mac.', true, { busy: true });
    const code = await pairCode(link.secret, link.macId, key.publicKey);
    document.querySelector('#pair-digits').textContent = `${code.slice(0, 3)} ${code.slice(3)}`;
    pairCodeLine.hidden = false;
    const reply = await current.next(['pair-ok', 'pair-denied', 'mac-offline'], 180000).catch(error => {
      throw error.message === 'timeout'
        ? new Stop('Your Mac didn\'t confirm in time. Click Pair a Phone on your Mac and scan the new code.')
        : error;
    });
    if (reply.t === 'mac-offline') throw new Stop('Your Mac went offline before confirming. Scan a new pairing code when it\'s back.');
    if (reply.t === 'pair-denied') {
      throw new Stop(reply.reason === 'refused'
        ? 'Your Mac did not pair with this phone.'
        : 'This pairing code has expired or was already used. Click Pair a Phone on your Mac for a new one.');
    }
    const macKey = reply.macPub;
    if (await deviceId(fromBase64url(macKey)) !== link.macId ||
        !await verify(macKey, signed.paired(link.macId, key.publicKey), reply.sig)) {
      throw new Stop('That reply did not come from your Mac. Try pairing again.');
    }
    await savePairing({ macId: link.macId, macKey, pairedAt: Date.now() });
  } finally {
    pairingNow = false;
    current.close();
  }
}

async function session(pairing) {
  const key = await phoneKey();
  const current = room = openRoom(pairing.macId);
  let connection = null;
  try {
    await waitForMac(current);
    // Scanning stays on offer: if this phone was removed on the Mac, a new code is the way back.
    show(trouble ?? 'Finding your Mac…', true, { busy: true });
    const phoneNonce = randomNonce();
    const time = Date.now();
    current.send({
      t: 'hello', pub: key.publicKey, nonce: phoneNonce, time, sound: 'track',
      sig: await key.sign(signed.hello(pairing.macId, key.publicKey, phoneNonce, time))
    });
    const offer = await current.next(['offer', 'denied', 'busy', 'hello-refused', 'mac-offline', 'ended'], 20000).catch(error => {
      throw error.message === 'timeout' ? new Trouble(NO_ANSWER) : error;
    });
    if (trouble === NO_ANSWER) trouble = null;
    if (offer.t === 'ended') return noteEnd(offer);
    if (offer.t === 'mac-offline') throw new Error('Your Mac went offline');
    if (offer.t === 'hello-refused') {
      throw new Stop('Your Mac didn\'t accept this phone\'s sign-in. Make sure the date and time are set automatically on both, then try again.');
    }
    if (offer.t === 'denied') {
      await forgetPairing(pairing.macId);
      throw new Stop('This phone is no longer paired with your Mac. Pair it again from MacRemote on the Mac.');
    }
    if (offer.t === 'busy') {
      show('Another phone is using your Mac. Waiting…', true, { busy: true, now: true });
      await wait(5000);
      return;
    }
    if (!await verify(pairing.macKey, signed.offer(pairing.macId, phoneNonce, offer.nonce, offer.sdp), offer.sig)) {
      throw new Stop('The connection details were not signed by your Mac, so this phone refused them.');
    }

    viewOnly = false;
    connection = peer = new RTCPeerConnection({ iceServers: [...ICE_SERVERS, ...await signedTurnServers(pairing, phoneNonce, offer)] });
    connection.ondatachannel = ({ channel }) => {
      if (channel.label === 'files') {
        filesChannel = channel;
        filesButton.hidden = false;
        return files.now?.attach(channel);
      }
      controls.attach(channel);
      screens.attach(channel);
      inputChannel = channel;
      mac.attach(channel);
      channel.addEventListener('message', onChannelMessage);
      showQuality();
      if (channel.readyState === 'open') sendQuality();
      else channel.addEventListener('open', sendQuality);
    };
    connection.ontrack = ({ track, receiver }) => {
      if (track.kind === 'audio') return sound.attach(track);
      if ('jitterBufferTarget' in receiver) receiver.jitterBufferTarget = 0;
      video.srcObject = new MediaStream([track]);
      video.requestVideoFrameCallback?.(() => { if (peer === connection && !video.paused) reveal(); });
      video.play().catch(() => {
        if (peer !== connection) return;
        show('Tap to start the video.', false, { busy: false, state: 'connected' });
        button.textContent = 'Start Video';
        button.hidden = false;
      });
    };
    await connection.setRemoteDescription({ type: 'offer', sdp: offer.sdp });
    const answer = await connection.createAnswer();
    // A browser that won't take the better sound settings still connects, with its own.
    await connection.setLocalDescription({ type: 'answer', sdp: tuned(answer.sdp) }).catch(() => connection.setLocalDescription(answer));
    await gathered(connection);
    const sdp = connection.localDescription.sdp;
    current.send({ t: 'answer', sdp, sig: await key.sign(signed.answer(pairing.macId, offer.nonce, phoneNonce, sdp)) });
    show(trouble ?? 'Starting video…');
    let ended = null;
    current.next(['ended']).then(message => { ended = message; }, () => {});
    const lasted = await watch(connection, current, () => ended !== null);
    if (ended) noteEnd(ended);
    // A session that ends as soon as it starts would otherwise be retried without a pause.
    if (!endedByMac && !stopped && lasted < 5000) throw new Error('The connection dropped');
  } finally {
    if (!stopped && !endedByMac) holdPicture();
    controls.detach({ hold: resuming });
    filesChannel = null;
    filesButton.hidden = true;
    files.now?.detach();
    screens.detach();
    mac.detach();
    sound.attach(null);
    inputChannel = null;
    clipboardRequests = new Map();
    connection?.close();
    if (peer === connection) peer = null;
    current.send({ t: 'bye' });
    current.close();
  }
}

/** Notes why the Mac ended the session. Throws when that's something to say while trying again. */
function noteEnd(message) {
  endReason = message.reason;
  endMinutes = message.minutes;
  if (FINAL_REASONS.includes(message.reason)) endedByMac = true;
  else if (message.reason === 'no-display') throw new Trouble(NO_DISPLAY);
}

/**
 * TURN servers the Mac passed on, only if its signature covers them. The plain `ice` list from Macs before 0.9.4 isn't
 * signed, so it's left out: the connection then tries the direct routes and the public STUN server only.
 */
async function signedTurnServers(pairing, phoneNonce, offer) {
  if (typeof offer.iceText !== 'string' || typeof offer.iceSig !== 'string' || offer.iceText.includes('\n')) return [];
  if (!await verify(pairing.macKey, signed.offerWithIce(pairing.macId, phoneNonce, offer.nonce, offer.iceText, offer.sdp), offer.iceSig)) {
    return [];
  }
  try { return turnServers(JSON.parse(offer.iceText)); } catch { return []; }
}

/** Keeps well-formed STUN and TURN entries. */
function turnServers(list) {
  if (!Array.isArray(list)) return [];
  return list.flatMap(server => {
    const urls = (Array.isArray(server?.urls) ? server.urls : [server?.urls]).filter(url => typeof url === 'string' && /^(stun|turns?):/.test(url));
    if (!urls.length) return [];
    return [{ urls, ...(typeof server.username === 'string' && { username: server.username }),
      ...(typeof server.credential === 'string' && { credential: server.credential }) }];
  });
}

/**
 * Waits until the network routes are known: all of them, or a public one plus a moment for others, or two
 * seconds at most. Waiting for every route could take five seconds on some networks.
 */
async function gathered(connection) {
  let publicSeenAt = null;
  for (let tick = 0; tick < 40 && connection.iceGatheringState !== 'complete'; tick++) {
    const sdp = connection.localDescription?.sdp ?? '';
    if (publicSeenAt === null && /typ (srflx|relay)/.test(sdp)) publicSeenAt = tick;
    if (publicSeenAt !== null && tick - publicSeenAt >= 5) return;
    await wait(50);
  }
}

/** Set while waiting to retry; calling it retries at once. */
let retryNow = null;

/** Waits before trying again, longer after each failure. Doesn't retry while the app is in the background. */
function retryDelay(ms) {
  return new Promise(resolve => {
    const done = () => { clearTimeout(timer); retryNow = null; resolve(); };
    const timer = setTimeout(() => {
      if (document.visibilityState === 'visible') done();
      else retryNow = done;
    }, ms);
    retryNow = done;
  });
}

/** Follows the connection until it ends. Returns how long the picture lasted, in ms. */
async function watch(connection, current, ended) {
  let connectedAt = null;
  const lasted = () => (connectedAt === null ? 0 : performance.now() - connectedAt);
  let last = null;
  let notConnected = 0;
  let wasConnected = false;
  let stalledFor = 0;
  nudged = false;
  stallReset = false;
  for (let tick = 1; ; tick++) {
    await wait(500);
    if (stopped || ended()) return lasted();
    if (['failed', 'closed'].includes(connection.connectionState)) {
      if (!wasConnected && connection.connectionState === 'failed') throw new Trouble(NO_ROUTE);
      return lasted();
    }
    if (connection.connectionState !== 'connected') {
      // Once the video has played, a drop of 4 seconds (or a network change) means starting over is faster
      // than waiting: the Mac accepts the same phone again straight away.
      notConnected += 0.5;
      if (wasConnected && notConnected >= 1.5) holdPicture();
      if (nudged || (wasConnected && notConnected >= 4)) return lasted();
      if (notConnected >= 15) throw new Trouble(NO_ROUTE);
      continue;
    }
    notConnected = 0;
    wasConnected = true;
    connectedAt ??= performance.now();
    if (tick % 2) continue;
    const second = tick / 2;
    const reports = [...(await connection.getStats()).values()];
    const inbound = reports.find(report => report.type === 'inbound-rtp' && report.kind === 'video');
    const pairReport = reports.find(report => report.type === 'candidate-pair' && report.nominated && report.state === 'succeeded');
    if (!inbound?.framesDecoded) continue;
    // The Mac sends at least five frames a second, even when the screen is still. No new frame for
    // 3 seconds means the connection is gone, even if WebRTC hasn't noticed yet.
    if (stallReset) stallReset = false, stalledFor = 0;
    else if (last && inbound.framesDecoded === last.framesDecoded) stalledFor += 1;
    else stalledFor = 0;
    if (stalledFor >= 3) return lasted();
    if (!video.paused && stalledFor === 0) {
      if (resuming) offerControl(controls.enabled);
      reveal();
    }
    // Only a view-only session shows a line here; the numbers go to the Mac's log, not the screen.
    statsLine.hidden = !viewOnly;
    statsLine.textContent = viewOnlyReason;
    if (last) {
      const seconds = (inbound.timestamp - last.timestamp) / 1000;
      const perFrame = (total, count) => {
        const frames = (inbound[count] ?? 0) - (last[count] ?? 0);
        return frames > 0 ? Math.round(((inbound[total] ?? 0) - (last[total] ?? 0)) / frames * 1000) : 0;
      };
      const end = id => reports.find(report => report.id === id);
      const candidate = id => end(id)?.candidateType ?? '?';
      const stats = {
        fps: Math.round((inbound.framesDecoded - last.framesDecoded) / seconds),
        width: inbound.frameWidth ?? video.videoWidth, height: inbound.frameHeight ?? video.videoHeight,
        decoded: inbound.framesDecoded, dropped: inbound.framesDropped ?? 0, lost: inbound.packetsLost ?? 0,
        kbps: Math.round((inbound.bytesReceived - last.bytesReceived) * 8 / 1000 / seconds),
        rttMs: Math.round((pairReport?.currentRoundTripTime ?? 0) * 1000),
        bufferMs: perFrame('jitterBufferDelay', 'jitterBufferEmittedCount'),
        decodeMs: perFrame('totalDecodeTime', 'framesDecoded'),
        processMs: perFrame('totalProcessingDelay', 'framesDecoded'),
        route: pairReport ? `${candidate(pairReport.localCandidateId)}-${candidate(pairReport.remoteCandidateId)}` : '?'
      };
      route = !pairReport ? null : isLocalRoute(end(pairReport.remoteCandidateId), end(pairReport.localCandidateId)) ? 'on your local network'
        : stats.route.includes('relay') ? 'through a relay' : 'over a direct connection';
      const packets = (inbound.packetsReceived ?? 0) - (last.packetsReceived ?? 0);
      const missing = Math.max(0, (inbound.packetsLost ?? 0) - (last.packetsLost ?? 0));
      const changed = quality === 'auto' && auto.judge({
        lost: missing / Math.max(1, packets + missing), rttMs: stats.rttMs,
        frozenMs: ((inbound.totalFreezesDuration ?? 0) - (last.totalFreezesDuration ?? 0)) * 1000
      });
      if (changed) {
        sendQuality();
        showQuality();
      }
      if (second % 5 === 0) current.send({ t: 'stats', ...stats, ...soundStats(reports), ...controls.inputStats() });
    }
    last = inbound;
  }
}

/** How the Mac's sound is doing since it was turned on: the wait in the buffer, packets lost, and how much was made up to fill gaps. */
function soundStats(reports) {
  const heard = reports.find(report => report.type === 'inbound-rtp' && report.kind === 'audio');
  if (!heard?.totalSamplesReceived) return {};
  return {
    soundMs: Math.round(heard.jitterBufferDelay / Math.max(1, heard.jitterBufferEmittedCount) * 1000), soundLost: heard.packetsLost ?? 0,
    soundFilled: `${(100 * (heard.concealedSamples - (heard.silentConcealedSamples ?? 0)) / heard.totalSamplesReceived).toFixed(1)}%`
  };
}

function endMessage() {
  const minutes = endMinutes ?? 30;
  const span = minutes % 60 ? `${minutes} minute${minutes === 1 ? '' : 's'}` : `${minutes / 60} hour${minutes === 60 ? '' : 's'}`;
  return {
    idle: `Your Mac ended the session after ${span} without use.`,
    off: 'Remote access was turned off on your Mac.',
    stopped: 'The session was ended on your Mac.',
    replaced: 'MacRemote was opened somewhere else on this phone.'
  }[endReason] ?? 'Your Mac ended the session.';
}

// A pairing link opened while this page is already open only changes the address.
addEventListener('hashchange', () => { if (parsePairingLink(location.hash)) location.reload(); });

async function main() {
  trouble = null;
  button.hidden = true;
  stopped = false;
  endedByMac = false;
  endReason = null;
  endMinutes = null;
  const link = parsePairingLink(location.hash);
  if (link) {
    try {
      await pair(link);
      history.replaceState(null, '', location.pathname);
    } catch (error) {
      history.replaceState(null, '', location.pathname);
      show(error instanceof Stop ? error.message : `Pairing failed: ${error.message}. Click Pair a Phone on your Mac to try again.`, true);
      return;
    }
  }
  const pairing = await loadPairing();
  await macs.use(pairing ?? null);
  if (!pairing) {
    show(macs.others ? 'Choose a Mac, or pair a new one.' : 'Open MacRemote on your Mac, click Pair a Phone, then scan the code.', true,
      { state: 'off', word: macs.others ? 'Not connected' : NOT_PAIRED });
    return;
  }
  let failures = 0;
  for (;;) {
    await unlocked();
    let failed = false;
    try {
      await session(pairing);
    } catch (error) {
      failed = true;
      if (error instanceof Stop) {
        show(error.message, true);
        button.textContent = 'Try Again';
        button.hidden = false;
        return;
      }
      if (!stopped) {
        trouble = error instanceof Trouble ? error.message : null;
        show(trouble ?? 'Can\'t reach your Mac. Trying again…', true, { busy: true });
      }
    }
    if (endedByMac && endReason === 'removed') {
      // The Mac's owner removed this phone: the old pairing can never work again, so go straight to scanning.
      await forgetPairing(pairing.macId);
      await macs.use(null);
      files.now?.close();
      screens.detach();
      show('Your Mac removed this phone. To connect again, click Pair a Phone on your Mac and scan the code.', true);
      return;
    }
    if (stopped || endedByMac) {
      files.now?.close();
      screens.detach();
      show(stopped ? 'You disconnected from your Mac.' : endMessage(), false, { busy: false, state: 'off', word: stopped ? 'Disconnected' : undefined });
      button.textContent = 'Connect';
      button.hidden = false;
      return;
    }
    // Back off after repeated failures (1.5 s, 3 s, 6 s … up to 30 s) to spare the battery.
    failures = failed ? failures + 1 : 0;
    await retryDelay(failed ? Math.min(30000, 1500 * 2 ** (failures - 1)) : 300);
  }
}

button.addEventListener('click', () => {
  if (button.textContent === 'Start Video') {
    video.play().then(() => { button.hidden = true; reveal(); }, () => {});
    return;
  }
  main();
});

addEventListener('pagehide', () => {
  peer?.close();
  room?.send({ t: 'bye' });
});

// A saved copy of the page, so it opens at once on any network, or none.
navigator.serviceWorker?.register('/sw.js').catch(() => {});

main();
