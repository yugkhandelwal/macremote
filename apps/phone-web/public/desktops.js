// Desktops & Windows: the Mac's desktops and full-screen apps as small maps, in the order macOS keeps them, and the
// windows on each. Tap a map or a window to go there; Only This makes one window the whole picture. Three fingers on the
// picture do the same as on a Mac's trackpad: left or right moves one along, up opens this page.

import { createSheet, icon, showContent, showProblem, showWaiting } from './sheet.js';

/** Where a window is drawn on its desktop's map, in percent, kept inside the map and never too small to see. */
export function placeOf([x, y, w, h]) {
  const width = Math.min(1, Math.max(0.12, w));
  const height = Math.min(1, Math.max(0.16, h));
  const keep = (value, size) => Math.min(1 - size, Math.max(0, value));
  const percent = value => `${+(value * 100).toFixed(1)}%`;
  return { left: percent(keep(x, width)), top: percent(keep(y, height)), width: percent(width), height: percent(height) };
}

/** `onPlace({ name, at, of })` shows where the person is among the desktops; the name is missing until the Mac says it.
    `onPlace(null)` puts that away. `pictureBox()` is where the Mac's picture is on this screen. */
export function createDesktops({ mac, screens, toast, pictureBox = () => null, onPlace = () => {} }) {
  const button = document.querySelector('#desktops');
  const key = document.querySelector('#desktops-key');
  const maps = document.querySelector('#desktops-maps');
  const windows = document.querySelector('#desktops-windows');
  const hint = document.querySelector('#desktops-hint');
  const note = document.querySelector('#desktops-note');
  const sheet = createSheet(document.querySelector('#desktops-sheet'));
  const icons = new Map();
  let moving = false;
  let queued = 0;
  /** Which desktop the Mac was on when it last said. */
  let last = null;
  /** The window that is the whole picture now, as `w:…`, and the display to go back to. */
  let only = null;
  let display = null;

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

  /** The chosen map grows into the Mac's picture, and the picture shows through. */
  function grow(screen) {
    const to = pictureBox();
    if (!to || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const from = screen.getBoundingClientRect();
    const copy = document.createElement('div');
    copy.className = 'desktop growing';
    copy.setAttribute('aria-hidden', 'true');
    copy.append(screen.cloneNode(true));
    Object.assign(copy.style, { left: `${from.left}px`, top: `${from.top}px`, width: `${from.width}px`, height: `${from.height}px` });
    document.body.append(copy);
    const there = `translate(${to.left - from.left}px, ${to.top - from.top}px) scale(${to.width / from.width}, ${to.height / from.height})`;
    const remove = () => copy.remove();
    copy.animate([{ transform: 'none', opacity: 1 }, { transform: there, opacity: 1, offset: 0.7 }, { transform: there, opacity: 0 }],
      { duration: 460, easing: 'cubic-bezier(0.32, 0.72, 0, 1)', fill: 'forwards' }).finished.then(remove, remove);
  }

  /** Does something on the Mac that changes the picture, then leaves for the picture. */
  async function go(control, act, message, screen = null) {
    if (moving) return;
    moving = true;
    control.setAttribute('aria-busy', 'true');
    say('');
    try {
      await act();
      if (screen) grow(screen);
      sheet.close();
      toast(message);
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
    control.addEventListener('click', () => {
      if (space.on && !only) {
        grow(screen);
        return sheet.close();
      }
      // With one window as the picture, the desktop it's on can be chosen too: that shows all of it again.
      go(control, () => space.on ? showDisplay() : mac.ask('space', { item: space.id }, { timeout: 20000 }), `Showing ${space.n}`, screen);
    });
    line.append(control);
    return line;
  }

  async function showDisplay() {
    if (!display) throw new Error('Your Mac has no display to show.');
    await screens.select(display);
  }

  async function showOnly(id, window, space) {
    if (space && !space.on) await mac.ask('space', { w: window }, { timeout: 20000 });
    await screens.select(id);
  }

  /** One window: going to it, and making it the whole picture. */
  function row({ id, title, app, path, goTo, space }) {
    const line = document.createElement('li');
    line.className = 'with-action';
    const control = document.createElement('button');
    control.className = 'entry';
    const name = document.createElement('span');
    name.className = 'name';
    name.textContent = title;
    control.append(appIcon(path), name);
    if (app !== title) {
      const detail = document.createElement('span');
      detail.className = 'detail';
      detail.textContent = app;
      control.append(detail);
    }
    const target = `w:${id}`;
    const solo = document.createElement('button');
    solo.className = 'pill';
    solo.textContent = 'Only This';
    solo.setAttribute('aria-label', `Show only ${title}`);
    solo.setAttribute('aria-pressed', String(only === target));
    const alone = () => go(solo, () => showOnly(target, id, space), `Showing only ${title}`);
    solo.addEventListener('click', () => only === target ? go(solo, showDisplay, 'Showing the whole display') : alone());
    control.addEventListener('click', () => goTo ? go(control, goTo, `Showing ${title}`) : alone());
    line.append(control, solo);
    return line;
  }

  function group(title, rows) {
    if (!rows.length) return [];
    const heading = document.createElement('h3');
    heading.textContent = title;
    const box = document.createElement('ul');
    box.className = 'choices';
    box.append(...rows);
    return [heading, box];
  }

  function remember(list) {
    const at = list.findIndex(space => space.on);
    last = at < 0 ? null : { at, of: list.length };
  }

  async function load() {
    if (!maps.childElementCount) showWaiting(windows, 3);
    try {
      // The windows of other displays are only in the second list; without it, the rest still works.
      const [{ list, ratio }, shown] = await Promise.all([mac.ask('spaces'), screens.sources().catch(() => ({ list: [] }))]);
      if (!sheet.isOpen) return;
      only = shown.current?.startsWith('w:') ? shown.current : null;
      if (shown.current?.startsWith('d:')) display = shown.current;
      display ??= shown.list.find(item => item.kind === 'display')?.id ?? null;
      const here = new Set(list.flatMap(space => space.w.map(window => `w:${window.id}`)));
      maps.style.setProperty('--screen', String(ratio || 1.6));
      remember(list);
      showContent(maps, ...list.map(map));
      showContent(windows,
        ...list.filter(space => !space.full).flatMap(space => group(`Windows on ${space.n}`, space.w.map(window => row({
          id: window.id, title: window.n, app: window.a, path: window.p, space,
          goTo: () => mac.ask('space', { w: window.id }, { timeout: 20000 })
        })))),
        ...group('On other displays', shown.list.filter(item => item.kind === 'window' && !here.has(item.id))
          .map(item => row({ id: item.id.slice(2), title: item.name, app: item.detail }))));
      hint.hidden = list.length < 2;
      if (!here.size && !windows.childElementCount) showProblem(windows, 'No app windows are open. Open & Run starts an app.', '', null, 'window');
      say('');
      maps.querySelector('[aria-pressed="true"]')?.scrollIntoView({ block: 'nearest' });
    } catch (error) {
      if (maps.childElementCount) say(error.message);
      else showProblem(windows, error.message, 'Try Again', load, 'warning');
    }
  }

  function open() {
    if (button.hidden || sheet.isOpen) return;
    onPlace(null); // the page says it better
    sheet.open();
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
    last = only = display = null;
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
