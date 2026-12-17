// Every layer that opens over the picture: the menu, the pages (Files, Screen & Picture, Gestures) and questions.
// They all rise from the bottom and leave the same way, can be turned around mid-motion, follow a finger dragged
// down from the top, close with Esc, and keep the page behind them out of reach while open.

const CLOSE_DRAG_PX = 90;
const CLOSE_SPEED = 0.5; // px per ms
const open = new Set();

/** The page behind can't be tapped, focused or read out while a sheet is open. */
function shieldPage() {
  for (const selector of ['#app', '#topbar', '#panel', '#watcher']) {
    const element = document.querySelector(selector);
    if (element) element.inert = open.size > 0;
  }
  // Only the topmost sheet can be used.
  [...open].forEach((sheet, index, all) => { sheet.element.inert = index < all.length - 1; });
}

globalThis.addEventListener?.('keydown', event => {
  if (event.key !== 'Escape' || !open.size) return;
  event.preventDefault();
  [...open].at(-1).close();
});

export function createSheet(element, { backdrop = null, onClosed = () => {} } = {}) {
  let opener = null;
  let hideTimer = null;
  let drag = null;

  const sheet = {
    element,
    get isOpen() { return open.has(sheet); },

    open() {
      if (sheet.isOpen) return;
      clearTimeout(hideTimer);
      opener = document.activeElement;
      open.add(sheet);
      element.hidden = false;
      if (backdrop) backdrop.hidden = false;
      element.scrollTop = 0;
      // Lay it out in its closed position first, so the move to open is animated.
      element.getBoundingClientRect();
      element.classList.add('open');
      backdrop?.classList.add('open');
      shieldPage();
      // Focus the sheet itself, so screen readers start there without a focus ring on the first button.
      element.focus({ preventScroll: true });
    },

    close() {
      if (!sheet.isOpen) return;
      const hadFocus = element.contains(document.activeElement);
      open.delete(sheet);
      element.style.transform = element.style.transition = '';
      element.classList.remove('open');
      backdrop?.classList.remove('open');
      shieldPage();
      // Back to the button that opened it, but never to the typing field: that would raise the phone keyboard.
      if (hadFocus && !open.size && opener?.isConnected && opener.tagName === 'BUTTON') opener.focus({ preventScroll: true });
      hideTimer = setTimeout(() => {
        element.hidden = true;
        if (backdrop) backdrop.hidden = true;
      }, 340);
      onClosed();
    }
  };

  element.tabIndex = -1;
  backdrop?.addEventListener('click', sheet.close);

  // Dragging down from the top of the sheet. Buttons there still work: a drag starts only after some movement.
  const handle = element.querySelector('[data-drag]');
  handle?.addEventListener('pointerdown', event => {
    if (!sheet.isOpen || event.button > 0) return;
    drag = { id: event.pointerId, y: event.clientY, lastY: event.clientY, time: performance.now(), speed: 0, active: false };
  });
  handle?.addEventListener('pointermove', event => {
    if (!drag || event.pointerId !== drag.id) return;
    const moved = event.clientY - drag.y;
    if (!drag.active) {
      if (Math.abs(moved) < 8) return;
      drag.active = true;
      try { handle.setPointerCapture(event.pointerId); } catch {}
      element.style.transition = 'none';
    }
    const now = performance.now();
    drag.speed = (event.clientY - drag.lastY) / Math.max(1, now - drag.time);
    drag.lastY = event.clientY;
    drag.time = now;
    // Pulling up resists; there's nothing further to open.
    element.style.transform = `translateY(${moved > 0 ? moved : moved / 8}px)`;
  });
  const release = event => {
    if (!drag || event.pointerId !== drag.id) return;
    const { active, speed, y } = drag;
    drag = null;
    if (!active) return;
    const moved = event.clientY - y;
    element.style.transition = '';
    element.getBoundingClientRect();
    if (event.type === 'pointerup' && moved > 0 && (moved > CLOSE_DRAG_PX || speed > CLOSE_SPEED)) sheet.close();
    else element.style.transform = '';
  };
  handle?.addEventListener('pointerup', release);
  handle?.addEventListener('pointercancel', release);

  return sheet;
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
