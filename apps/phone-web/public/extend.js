// External Display: the Mac gets one more display, in this phone's shape, and the phone shows it. Windows can be dragged
// onto it from the Mac. Turning the phone turns the display.

import { createSender } from './levels.js';

const TURNED_MS = 400;
/** macOS needs a few seconds to add a display. */
const ADDING_MS = 20000;

/** True when a display `{ w, h }` stands the other way from the picture's place on this phone. */
export const isTurned = (display, picture) => (display.w >= display.h) !== (picture.w >= picture.h);

/** `pictureArea()` is the room for the picture, `{ w, h }`. `onShown` runs when the phone has become a display. */
export function createExtend({ mac, toast, pictureArea, onShown = () => {} }) {
  const button = document.querySelector('#extend');
  let on = false;
  let timer = null;
  let awake = null;

  /** Nobody touches a phone that's only a display, so ask it not to go dark. */
  async function keepAwake() {
    if (!on) {
      awake?.release().catch(() => {});
      awake = null;
    } else if (document.visibilityState === 'visible' && (!awake || awake.released)) {
      const lock = await navigator.wakeLock?.request('screen').catch(() => null);
      if (on) awake = lock ?? null;
      else lock?.release().catch(() => {});
    }
  }

  function show(answer) {
    on = !!answer.on;
    button.setAttribute('aria-checked', String(on));
    keepAwake();
    if (on && isTurned(answer, pictureArea())) turn();
  }

  // One at a time: macOS can't take a new shape while it's still adding the display.
  const reshape = createSender(() => mac.ask('extend', { ...pictureArea(), quiet: true }, { timeout: ADDING_MS })
    .then(answer => {
      on = !!answer.on;
      button.setAttribute('aria-checked', String(on));
      keepAwake();
    }, error => mac.can('extend') && toast(error.message, 'error')));

  function turn() {
    clearTimeout(timer);
    timer = setTimeout(() => on && mac.can('extend') && reshape({}), TURNED_MS);
  }

  async function change() {
    if (button.getAttribute('aria-busy') === 'true') return;
    const wanted = !on;
    button.setAttribute('aria-busy', 'true');
    try {
      show(await mac.ask('extend', { on: wanted, ...(wanted && pictureArea()) }, { timeout: ADDING_MS }));
      toast(on ? 'This phone is a display now. Drag windows to it on your Mac.' : 'Showing your Mac’s own display');
      if (on) onShown();
    } catch (error) {
      toast(error.message, 'error', change);
    }
    button.removeAttribute('aria-busy');
  }
  button.addEventListener('click', change);

  matchMedia('(orientation: landscape)').addEventListener('change', turn);
  document.addEventListener('visibilitychange', keepAwake);

  /** What the Mac says now: it ends this by itself when another display or window is chosen. */
  const look = () => {
    if (mac.can('extend') && button.getAttribute('aria-busy') !== 'true') mac.ask('extend', { quiet: true }).then(show, () => {});
  };
  mac.onChange(() => {
    button.hidden = !mac.can('extend');
    if (button.hidden) show({ on: false });
    else look();
  });
  return { look };
}
