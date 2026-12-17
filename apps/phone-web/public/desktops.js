// Desktops & Windows: the Mac's desktops and full-screen apps as small maps, in the order macOS keeps them. Tap one to
// go there, or a window below to bring it up wherever it is. Three fingers on the picture do the same as on a Mac's
// trackpad: left or right moves one along, up opens this page.

import { createSheet, icon, showContent, showWaiting } from './sheet.js';

/** Where a window is drawn on its desktop's map, in percent, kept inside the map and never too small to see. */
export function placeOf([x, y, w, h]) {
  const width = Math.min(1, Math.max(0.12, w));
  const height = Math.min(1, Math.max(0.16, h));
  const keep = (value, size) => Math.min(1 - size, Math.max(0, value));
  const percent = value => `${+(value * 100).toFixed(1)}%`;
  return { left: percent(keep(x, width)), top: percent(keep(y, height)), width: percent(width), height: percent(height) };
}

/** `onPlace({ name, at, of })` shows where the person is among the desktops; the name is missing until the Mac says it.
    `onPlace(null)` puts that away. */
export function createDesktops({ mac, toast, onPlace = () => {} }) {
  const button = document.querySelector('#desktops');
  const key = document.querySelector('#desktops-key');
  const maps = document.querySelector('#desktops-maps');
  const windows = document.querySelector('#desktops-windows');
  const note = document.querySelector('#desktops-note');
  const sheet = createSheet(document.querySelector('#desktops-sheet'));
  const icons = new Map();
  let moving = false;
  let queued = 0;
  /** Which desktop the Mac was on when it last said. */
  let last = null;

  function say(text) {
    note.textContent = text;
    note.hidden = !text;
  }

  /** An app's icon, or a plain window until the Mac has sent it. */
  function appIcon(path) {
    const place = document.createElement('span');
    place.className = 'app';
    place.append(icon('window'));
    if (!path || !mac.can('icons')) return place;
    if (!icons.has(path)) icons.set(path, mac.ask('icon', { item: path, quiet: true }).then(({ png }) => `data:image/png;base64,${png}`));
    icons.get(path).then(source => {
      const image = document.createElement('img');
      image.alt = '';
      image.src = source;
      place.replaceChildren(image);
    }, () => icons.delete(path));
    return place;
  }

  async function go(control, fields, name) {
    if (moving) return;
    moving = true;
    control.setAttribute('aria-busy', 'true');
    say('');
    try {
      await mac.ask('space', fields, { timeout: 20000 });
      sheet.close();
      toast(`Showing ${name}`);
    } catch (error) {
      say(error.message);
      sheet.element.scrollTop = 0;
    }
    control.removeAttribute('aria-busy');
    moving = false;
  }

  function map(space) {
    const line = document.createElement('li');
    const control = document.createElement('button');
    control.className = 'desktop';
    control.setAttribute('aria-pressed', String(space.on));
    const screen = document.createElement('span');
    screen.className = space.full ? 'screen full' : 'screen';
    // The Mac lists the window in front first, so draw from the back.
    for (const window of [...space.w].reverse()) {
      const box = appIcon(window.p);
      box.classList.add('window');
      Object.assign(box.style, space.full && space.w.length === 1 ? { inset: '0' } : placeOf(window.r));
      screen.append(box);
    }
    const name = document.createElement('span');
    name.className = 'name';
    name.textContent = space.n;
    const detail = document.createElement('span');
    detail.className = 'detail';
    const apps = [...new Set(space.w.map(window => window.a))];
    detail.textContent = space.on ? 'On screen now' : space.full ? 'Full screen' : apps.length ? apps.join(', ') : 'No windows';
    control.append(screen, name, detail);
    control.addEventListener('click', () => space.on ? sheet.close() : go(control, { item: space.id }, space.n));
    line.append(control);
    return line;
  }

  function rows(space) {
    if (space.full || !space.w.length) return [];
    const heading = document.createElement('h3');
    heading.textContent = `Windows on ${space.n}`;
    const box = document.createElement('ul');
    box.className = 'choices';
    box.append(...space.w.map(window => {
      const line = document.createElement('li');
      const control = document.createElement('button');
      control.className = 'entry';
      const name = document.createElement('span');
      name.className = 'name';
      name.textContent = window.n;
      control.append(appIcon(window.p), name);
      if (window.a !== window.n) {
        const detail = document.createElement('span');
        detail.className = 'detail';
        detail.textContent = window.a;
        control.append(detail);
      }
      control.addEventListener('click', () => go(control, { w: window.id }, window.n));
      line.append(control);
      return line;
    }));
    return [heading, box];
  }

  function remember(list) {
    const at = list.findIndex(space => space.on);
    last = at < 0 ? null : { at, of: list.length };
  }

  async function load() {
    try {
      const { list, ratio } = await mac.ask('spaces');
      if (!sheet.isOpen) return;
      maps.style.setProperty('--screen', String(ratio || 1.6));
      remember(list);
      showContent(maps, ...list.map(map));
      showContent(windows, ...list.flatMap(rows));
      say('');
      maps.querySelector('[aria-pressed="true"]')?.scrollIntoView({ block: 'nearest' });
    } catch (error) {
      if (!maps.childElementCount) windows.replaceChildren();
      say(error.message);
    }
  }

  function open() {
    if (button.hidden || sheet.isOpen) return;
    onPlace(null); // the page says it better, and the message would cover its title
    sheet.open();
    if (!maps.childElementCount) showWaiting(windows, 3);
    load();
  }

  /** One desktop along. A swipe during a move counts once it's done. */
  async function step(direction) {
    if (button.hidden) return;
    if (moving) {
      queued = direction;
      return;
    }
    moving = true;
    navigator.vibrate?.(8);
    // Show the move at once; the Mac's answer has the last word.
    if (last && last.of > 1) onPlace({ at: Math.min(last.of - 1, Math.max(0, last.at + direction)), of: last.of });
    try {
      const { n, at, of } = await mac.ask('space', { step: direction });
      last = { at, of };
      if (of > 1) onPlace({ name: n, at, of });
      else toast(`${n} is the only one. Add more in Mission Control on your Mac.`, 'info');
    } catch (error) {
      toast(error.message, 'error');
    }
    moving = false;
    const next = queued;
    queued = 0;
    if (next) step(next);
  }

  button.addEventListener('click', open);
  key.addEventListener('click', open);
  document.querySelector('#desktops-close').addEventListener('click', sheet.close);
  mac.onChange(() => {
    button.hidden = key.hidden = !mac.can('spaces');
    if (!button.hidden) {
      mac.ask('spaces', { quiet: true }).then(({ list }) => remember(list), () => {});
      return;
    }
    last = null;
    queued = 0;
    icons.clear();
    maps.replaceChildren();
    windows.replaceChildren();
    sheet.close();
  });

  return {
    open, step,
    get available() { return !button.hidden; },
    /** True when there's surely nothing further that way (1 is right, -1 left). */
    isEnd: direction => !!last && (direction > 0 ? last.at >= last.of - 1 : last.at <= 0)
  };
}
