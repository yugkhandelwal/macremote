// Every layer that opens over the picture: the menu, the pages (Files, Desktops & Windows, Tell Me When…) and questions.
// They rise from the bottom and leave the same way. A finger can pull one down from anywhere once its content is at the
// top, let it go at any speed, and catch it again on the way. A page opened from the menu slides in over it from the
// right, and goes back the same way. A `half` page leaves the picture in view; pulling its header up makes it full height.

import { createSpeed, createSpring, resist } from './motion.js';

const SLOP_PX = 7;
const EDGE_PX = 28;
const CLOSE_PX = 150;
/** Pulling a half page's header this far changes its height. */
const GROW_PX = 36;
// How much of the finger's speed (per second) counts towards where it was going.
const CARRY = 0.22;
const LEAVE_MS = 240;
/** Out of the screen: the faster the finger, the harder the pull. The last few pixels can't be seen. */
const leavingAt = speed => ({ stiffness: 16 + Math.min(14, Math.max(0, speed) / 130), rest: 6 });
const open = new Set();

/** In Safari a swipe from the left edge is the browser's own Back; only the Home Screen app has it free. */
const edgeIsOurs = () => navigator.standalone === true || matchMedia('(display-mode: standalone)').matches;

/** The page behind can't be tapped, focused or read out while a sheet is open. */
function shieldPage() {
  for (const selector of ['#app', '#topbar', '#panel']) {
    const element = document.querySelector(selector);
    if (element) element.inert = open.size > 0;
  }
  // Only the topmost sheet can be used.
  [...open].forEach((sheet, index, all) => { sheet.element.inert = index < all.length - 1; });
}

globalThis.addEventListener?.('keydown', event => {
  if (event.key !== 'Escape' || !open.size) return;
  event.preventDefault();
  [...open].at(-1).back();
});

/** True if anything between the finger and the sheet still has content above to scroll to. */
function scrolled(target, sheet) {
  for (let at = target; at && at !== sheet.parentElement; at = at.parentElement) if (at.scrollTop > 0) return true;
  return false;
}

/** `onMove(shown, byHand)` follows how far the sheet is in, 0 to 1, for what moves along with it.
    `onEdge` answers a swipe from the left edge itself, when it returns true (Files goes up a folder). */
export function createSheet(element, { backdrop = document.querySelector('#menu-backdrop'), onClosed = () => {}, onMove = () => {}, onEdge = () => false } = {}) {
  let opener = null;
  let hideTimer = null;
  let under = null;      // the menu, or the page, that this one lies over
  let leaving = false;
  let drag = null;
  let place = 0;         // how far it's pulled, down or (going back) to the right

  const isPage = element.classList.contains('sheet');
  const isHalf = element.classList.contains('half');
  const travel = () => innerHeight - element.offsetTop;
  const canGrow = () => isHalf && !matchMedia('(orientation: landscape)').matches;

  /** Between half and full height: it takes its new shape at once, then travels there from where the finger left it. */
  function setTall(tall) {
    const before = element.getBoundingClientRect().top;
    pulled.stop();
    element.classList.toggle('tall', tall);
    letGo(element, backdrop);
    sheet.moved(1, false);
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    element.animate({ transform: [`translateY(${before - element.getBoundingClientRect().top}px)`, 'none'] },
      { duration: 320, easing: 'cubic-bezier(0.32, 0.72, 0, 1)' });
  }

  function pull(y) {
    place = y;
    element.style.transform = `translate3d(0, ${y}px, 0)`;
    element.style.opacity = '1';
    const shown = Math.min(1, Math.max(0, 1 - y / travel()));
    if (backdrop) backdrop.style.opacity = String(shown);
    sheet.moved(shown, true);
  }
  function slide(x) {
    place = x;
    element.style.transform = `translate3d(${x}px, 0, 0)`;
    under.element.style.visibility = 'visible';
    under.element.style.transform = `translate3d(${-30 * (1 - x / innerWidth)}%, 0, 0)`;
  }
  const pulled = createSpring(() => place, pull);
  const slid = createSpring(() => place, slide);

  /** Hands a layer over from the curves to the finger, or back, without a jump. */
  function byHand(on, ...layers) {
    for (const layer of layers) if (layer) layer.style.transition = on ? 'none' : '';
  }
  function letGo(...layers) {
    for (const layer of layers) {
      if (!layer) continue;
      layer.style.transform = layer.style.opacity = layer.style.visibility = '';
      layer.getBoundingClientRect();
      layer.style.transition = '';
    }
  }

  function focusBack() {
    // Back to the button that opened it, but never to the typing field: that would raise the phone keyboard.
    if (opener?.isConnected && opener.tagName === 'BUTTON') opener.focus({ preventScroll: true });
  }

  /** Off the screen: tidy up. */
  function gone() {
    clearTimeout(hideTimer);
    hideTimer = null;
    pulled.stop();
    leaving = false;
    element.hidden = true;
    element.classList.remove('from-menu', 'tall');
    delete element.dataset.under;
    letGo(element);
    if (under) under.drop();
    under = null;
    if (backdrop && ![...open].some(other => other.backdrop === backdrop)) {
      backdrop.hidden = true;
      letGo(backdrop);
    }
    onClosed();
  }

  function start() {
    leaving = true;
    open.delete(sheet);
    element.classList.remove('open', 'from-menu');
    for (const below of sheet.below()) {
      open.delete(below);
      below.element.hidden = true;
    }
    if (![...open].some(other => other.backdrop === backdrop)) backdrop?.classList.remove('open');
    shieldPage();
    if (element.contains(document.activeElement)) {
      element.blur();
      if (!open.size) (sheet.below().at(-1) ?? sheet).focusOpener();
    }
  }

  /** Caught on its way out: it's open again, wherever it is. */
  function caught() {
    const at = new DOMMatrix(getComputedStyle(element).transform).m42;
    const dim = backdrop && getComputedStyle(backdrop).opacity;
    clearTimeout(hideTimer);
    hideTimer = null;
    pulled.stop();
    byHand(true, element, backdrop);
    if (backdrop) backdrop.style.opacity = dim;
    pull(Math.max(0, at));
    leaving = false;
    for (const below of sheet.below().reverse()) open.add(below);
    open.add(sheet);
    element.classList.add('open');
    backdrop?.classList.add('open');
    shieldPage();
  }

  const sheet = {
    element,
    backdrop,
    get isOpen() { return open.has(sheet); },
    focusOpener: focusBack,
    /** Everything this lies over, nearest first. */
    below: () => under ? [under, ...under.below()] : [],
    moved(shown, byHand) {
      onMove(shown, byHand);
      under?.moved(shown, byHand);
    },

    open() {
      if (sheet.isOpen) return;
      if (leaving) gone();
      const below = [...open].at(-1);
      opener = document.activeElement;
      if (isPage && below?.backdrop === backdrop) under = below;
      element.classList.toggle('from-menu', !!under);
      if (under) element.dataset.under = '';
      open.add(sheet);
      element.hidden = false;
      if (backdrop) backdrop.hidden = false;
      element.scrollTop = 0;
      // Lay it out in its closed position first, so the move to open is animated.
      element.getBoundingClientRect();
      element.classList.add('open');
      backdrop?.classList.add('open');
      under?.element.classList.add('behind');
      if (!under) sheet.moved(1, false);
      shieldPage();
      // Focus the sheet itself, so screen readers start there without a focus ring on the first button.
      element.focus({ preventScroll: true });
    },

    /** Leaves, and the menu under it too. */
    close() {
      if (!sheet.isOpen) return;
      // The menu under a page: the page stays, with nothing to go back to.
      const over = [...open].find(other => other.isOver(sheet));
      if (over) return over.forgetMenu();
      pulled.stop();
      slid.stop();
      sheet.moved(0, false);
      start();
      letGo(element);
      if (backdrop && !backdrop.classList.contains('open')) letGo(backdrop);
      hideTimer = setTimeout(gone, LEAVE_MS);
    },

    /** To the menu, for a page opened from it. Anything else just closes. */
    back() {
      if (!sheet.isOpen) return;
      if (!under) return sheet.close();
      const menu = under;
      under = null;
      slid.stop();
      open.delete(sheet);
      leaving = true;
      element.classList.add('from-menu');
      element.classList.remove('open');
      menu.element.classList.remove('behind');
      letGo(element, menu.element);
      shieldPage();
      focusBack();
      hideTimer = setTimeout(gone, LEAVE_MS);
    },

    isOver: other => under === other,
    forgetMenu() {
      under.drop();
      under = null;
      delete element.dataset.under;
      shieldPage();
    },
    /** Put away without moving: something else covers it. */
    drop() {
      open.delete(sheet);
      element.classList.remove('open', 'behind', 'from-menu', 'tall');
      delete element.dataset.under;
      element.hidden = true;
      letGo(element);
      under?.drop();
      under = null;
      onMove(0, true);
      onClosed();
    }
  };

  element.tabIndex = -1;
  if (isPage) element.addEventListener('scroll', () => element.classList.toggle('scrolled', element.scrollTop > 2), { passive: true });
  if (!isPage) backdrop?.addEventListener('click', () => [...open].at(-1)?.close());
  element.querySelector('[data-back]')?.addEventListener('click', () => sheet.back());

  // MARK: Finger

  function begin(x, y, target) {
    const heading = !!target.closest('[data-drag]');
    const onWayOut = leaving && !element.classList.contains('from-menu');
    if (!sheet.isOpen && !onWayOut) return;
    drag = {
      x, y, from: 0, mode: null, wasLeaving: onWayOut, speed: createSpeed(),
      edge: !!under && x < EDGE_PX && edgeIsOurs(),
      up: heading && canGrow() && !element.classList.contains('tall'),
      down: onWayOut || heading || !(target.closest('[data-own-drag], input, textarea') || scrolled(target, element))
    };
    drag.speed.add(y);
    if (!onWayOut && !pulled.moving) return;
    // It was moving: hold it where it is.
    if (onWayOut) caught();
    else pulled.stop();
    drag.from = place;
    drag.mode = 'down';
  }

  /** Returns true when the movement is this sheet's, not a scroll. */
  function move(x, y) {
    if (!drag || drag.mode === 'theirs') return false;
    const dx = x - drag.x;
    const dy = y - drag.y;
    if (!drag.mode) {
      const sideways = Math.abs(dx) > Math.abs(dy);
      const ours = sideways ? drag.edge && dx > 0 : dy > 0 ? drag.down : drag.up;
      const far = Math.hypot(dx, dy);
      // A tap is never perfectly still, so the first few pixels decide nothing.
      if (far < SLOP_PX) return ours && far > 3;
      drag.mode = !ours ? 'theirs' : !sideways ? 'down' : onEdge() ? 'theirs' : 'back';
      if (drag.mode === 'theirs') return ours;
      drag.speed = createSpeed();
      // From here, not from where the finger landed, so nothing jumps.
      drag.x = x;
      drag.y = y;
      // It may still be on its way in.
      const at = new DOMMatrix(getComputedStyle(element).transform);
      drag.from = Math.max(0, drag.mode === 'back' ? at.m41 : at.m42);
      byHand(true, element, drag.mode === 'back' ? under.element : backdrop);
    }
    const back = drag.mode === 'back';
    drag.speed.add(back ? x : y);
    const to = drag.to = drag.from + (back ? x - drag.x : y - drag.y);
    if (back) slide(Math.max(0, to));
    else pull(to < 0 ? resist(to, 24) : to);
    return true;
  }

  function end(cancelled = false) {
    const was = drag;
    drag = null;
    if (!was?.mode || was.mode === 'theirs') return false;
    const speed = was.speed.at();
    const going = place + speed * CARRY;
    if (was.mode === 'back') {
      const menu = under;
      if (!cancelled && going > innerWidth * 0.4) {
        open.delete(sheet);
        shieldPage();
        slid.to(innerWidth, speed, () => {
          under = null;
          menu.element.classList.remove('behind');
          element.classList.remove('open');
          letGo(menu.element);
          shieldPage();
          focusBack();
          gone();
        }, leavingAt(speed));
      } else slid.to(0, speed, () => letGo(element, menu.element));
      return true;
    }
    if (!cancelled && was.up && (was.to < -GROW_PX || speed < -400)) {
      setTall(true);
      return true;
    }
    // From full height a short pull only goes back to half; a long or fast one closes it.
    if (!cancelled && canGrow() && element.classList.contains('tall') && place > GROW_PX && going < travel() * 0.6) {
      setTall(false);
      return true;
    }
    // Caught and let go without a pull: it carries on out.
    const resting = was.wasLeaving && Math.abs(place - was.from) < 1;
    if (!cancelled && (resting || going > Math.min(CLOSE_PX, travel() * 0.4))) {
      start();
      pulled.to(travel(), speed, gone, leavingAt(speed));
    } else pulled.to(0, speed, () => letGo(element, backdrop));
    return true;
  }

  element.addEventListener('touchstart', event => {
    if (event.touches.length > 1) return void end(true);
    begin(event.touches[0].clientX, event.touches[0].clientY, event.target);
  }, { passive: true });
  element.addEventListener('touchmove', event => {
    if (move(event.touches[0].clientX, event.touches[0].clientY) && event.cancelable) event.preventDefault();
  }, { passive: false });
  // Once it has been held or pulled, lifting the finger isn't a tap on whatever is under it.
  element.addEventListener('touchend', event => { if (end() && event.cancelable) event.preventDefault(); });
  element.addEventListener('touchcancel', () => end(true));

  // A mouse pulls by the header only.
  const handle = element.querySelector('[data-drag]');
  handle?.addEventListener('pointerdown', event => {
    if (event.pointerType === 'touch' || event.button > 0 || event.target.closest('button')) return;
    handle.setPointerCapture(event.pointerId);
    begin(event.clientX, event.clientY, event.target);
  });
  handle?.addEventListener('pointermove', event => { if (event.pointerType !== 'touch') move(event.clientX, event.clientY); });
  for (const type of ['pointerup', 'pointercancel']) {
    handle?.addEventListener(type, event => { if (event.pointerType !== 'touch') end(type === 'pointercancel'); });
  }

  return sheet;
}

/** Rows in the shape of what's coming, shown only if the Mac takes long enough to notice. */
export function showWaiting(box, rows = 4) {
  const card = document.createElement('ul');
  card.className = 'choices waiting';
  card.setAttribute('role', 'status');
  card.setAttribute('aria-label', 'Asking your Mac');
  card.append(...Array.from({ length: rows }, () => Object.assign(document.createElement('li'), { className: 'placeholder' })));
  box.replaceChildren(card);
}

/** Puts the real content in, fading it in if it replaces waiting rows. */
export function showContent(box, ...nodes) {
  const waited = box.querySelector('.waiting');
  box.replaceChildren(...nodes);
  if (waited) box.animate?.({ opacity: [0, 1] }, { duration: 150, easing: 'ease-out' });
}

/** When there's nothing to show: what happened and, if something helps, one button that does it. */
export function showProblem(box, text, label = '', act = null, image = 'info') {
  const problem = document.createElement('div');
  problem.className = 'problem';
  problem.setAttribute('role', 'status');
  const words = document.createElement('p');
  words.textContent = text;
  problem.append(icon(image), words);
  if (act) {
    const button = document.createElement('button');
    button.textContent = label;
    button.addEventListener('click', act);
    problem.append(button);
  }
  showContent(box, problem);
}

/** An icon from the set drawn at the top of index.html. */
export function icon(name) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  svg.setAttribute('class', 'icon');
  svg.setAttribute('aria-hidden', 'true');
  const use = document.createElementNS('http://www.w3.org/2000/svg', 'use');
  use.setAttribute('href', `#i-${name}`);
  svg.append(use);
  return svg;
}

let answer = null;
let question = null;
/** Asks a yes-or-no question in the app's own style. Resolves to false if it's dismissed. */
export function ask({ title, detail, confirm, cancel = 'Cancel', danger = false }) {
  const element = document.querySelector('#ask');
  const yes = document.querySelector('#ask-yes');
  if (!question) {
    question = createSheet(element, {
      backdrop: document.querySelector('#ask-backdrop'),
      onClosed: () => { answer?.(false); answer = null; }
    });
    yes.addEventListener('click', () => { answer?.(true); answer = null; question.close(); });
    document.querySelector('#ask-no').addEventListener('click', () => question.close());
  }
  answer?.(false);
  document.querySelector('#ask-title').textContent = title;
  document.querySelector('#ask-detail').textContent = detail;
  yes.textContent = confirm;
  yes.classList.toggle('danger', danger);
  document.querySelector('#ask-no').textContent = cancel;
  question.open();
  return new Promise(resolve => { answer = resolve; });
}
