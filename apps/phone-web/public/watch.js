// Tell Me When: choose part of the picture, and the Mac says when it changes or stops changing. The Mac does the
// watching, so this phone can disconnect meanwhile; a notification brings the news.

import { pushKey, base64url } from './identity.js';
import { ask } from './sheet.js';

/** The part of the Mac's picture under a rectangle on screen, as fractions of the picture, or null if they don't meet. */
export function partOf(picture, rect) {
  const clamp = value => Math.min(1, Math.max(0, value));
  const left = clamp((rect.left - picture.left) / picture.width);
  const top = clamp((rect.top - picture.top) / picture.height);
  const right = clamp((rect.right - picture.left) / picture.width);
  const bottom = clamp((rect.bottom - picture.top) / picture.height);
  return right > left && bottom > top ? { x: left, y: top, w: right - left, h: bottom - top } : null;
}

export function createWatch({ mac, video, toast }) {
  const button = document.querySelector('#watch');
  const state = document.querySelector('#watch-state');
  const overlay = document.querySelector('#watcher');
  const area = document.querySelector('#watch-area');
  const panel = document.querySelector('#watch-panel');
  const goals = document.querySelectorAll('#watch-goal [data-goal]');
  let goal = 'change';
  let rect = null;
  let from = null;
  let watching = null;

  function showState(answer) {
    watching = answer?.watching ? answer : null;
    state.hidden = !watching;
  }

  function place(next) {
    rect = next;
    Object.assign(area.style, { left: `${rect.left}px`, top: `${rect.top}px`, width: `${rect.right - rect.left}px`, height: `${rect.bottom - rect.top}px` });
  }

  /** The whole visible picture, above the panel. */
  function everything() {
    const picture = video.getBoundingClientRect();
    const covered = panel.getBoundingClientRect();
    const bottom = covered.width >= innerWidth - 1 ? Math.min(innerHeight, covered.top) : innerHeight;
    return {
      left: Math.max(0, picture.left), top: Math.max(0, picture.top),
      right: Math.min(innerWidth, picture.right), bottom: Math.max(Math.max(0, picture.top) + 20, Math.min(bottom, picture.bottom))
    };
  }

  function close() {
    overlay.hidden = true;
    document.querySelector('#app').inert = false;
  }

  button.addEventListener('click', async () => {
    if (watching) {
      const since = new Date(watching.since * 1000).toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' });
      const stop = await ask({
        title: 'Your Mac is watching', detail: `Since ${since}, for something that ${watching.goal === 'still' ? 'stops changing' : 'changes'}.`,
        confirm: 'Stop Watching', cancel: 'Keep Watching'
      });
      if (stop) mac.ask('watch-stop').then(showState, error => toast(error.message, 'error'));
      return;
    }
    overlay.hidden = false;
    document.querySelector('#app').inert = true;
    place(everything());
    document.querySelector('#watch-start').focus({ preventScroll: true });
  });

  overlay.addEventListener('pointerdown', event => {
    if (panel.contains(event.target)) return;
    from = { x: event.clientX, y: event.clientY };
    try { overlay.setPointerCapture(event.pointerId); } catch {}
  });
  overlay.addEventListener('pointermove', event => {
    if (!from || Math.hypot(event.clientX - from.x, event.clientY - from.y) < 8) return;
    place({
      left: Math.min(from.x, event.clientX), top: Math.min(from.y, event.clientY),
      right: Math.max(from.x, event.clientX), bottom: Math.max(from.y, event.clientY)
    });
  });
  for (const type of ['pointerup', 'pointercancel']) overlay.addEventListener(type, () => { from = null; });
  addEventListener('resize', () => { if (!overlay.hidden) place(everything()); });

  for (const choice of goals) {
    choice.addEventListener('click', () => {
      goal = choice.dataset.goal;
      for (const other of goals) other.setAttribute('aria-pressed', String(other === choice));
    });
  }

  /** How the Mac can reach this phone when the app is closed, or null if notifications aren't possible. */
  async function notifications() {
    if (!('Notification' in window) || !('PushManager' in window)) return null;
    if (await Notification.requestPermission() !== 'granted') return null;
    const key = await pushKey();
    const worker = await navigator.serviceWorker.ready;
    const subscribe = () => worker.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key.publicKey });
    const subscription = await subscribe().catch(async () => {
      // A subscription made with another key blocks a new one.
      await (await worker.pushManager.getSubscription())?.unsubscribe();
      return subscribe();
    });
    const { p256dh, auth } = subscription.toJSON().keys;
    return { endpoint: subscription.endpoint, p256dh, auth, key: key.privateKey };
  }

  document.querySelector('#watch-cancel').addEventListener('click', close);
  document.querySelector('#watch-start').addEventListener('click', async () => {
    const part = partOf(video.getBoundingClientRect(), rect);
    if (!part) return toast('Drag over the Mac’s picture', 'info');
    close();
    // The permission question must come straight from this tap.
    const push = await notifications().catch(() => null);
    try {
      showState(await mac.ask('watch', { ...part, goal, ...(push && { push }) }));
      if (push) toast('Watching. You can close the app; a notification will tell you.');
      else if (navigator.standalone === false) toast('Watching while this page is open. Add MacRemote to your Home Screen to get notifications.', 'info');
      else toast('Watching while this app is open. Allow notifications in Settings to hear when it’s closed.', 'info');
    } catch (error) {
      toast(error.message, 'error');
    }
  });

  mac.onChange(() => {
    button.hidden = !mac.can('watch');
    showState(null);
    if (button.hidden) return close();
    mac.ask('watch-state', { quiet: true }).then(showState, () => {});
  });

  return {
    /** Returns true when the message was the Mac's news. */
    handle(message) {
      if (message.t !== 'watched') return false;
      showState(null);
      toast(`${message.title}. ${message.body}`, 'info');
      navigator.vibrate?.(200);
      return true;
    }
  };
}
