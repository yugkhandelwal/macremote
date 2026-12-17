// Open & Run: the Mac's apps and Shortcuts as an app drawer. What was used last and what's open come first, then every
// app from A to Z with a strip of letters to slide along; Shortcuts have their own tab. Search looks through both.

import { createSheet, icon, showContent, showProblem } from './sheet.js';

const FIRST = 8;          // places in the first rows: what was used last, then what's open
const LETTERS_FROM = 28;  // apps it takes before the strip of letters is worth its room
const COLUMNS = 4;

/** The letter an app is filed under; anything that doesn't start with A to Z is under #. */
export function letterOf(name) {
  const letter = name.trim().normalize('NFD').charAt(0).toUpperCase();
  return letter >= 'A' && letter <= 'Z' ? letter : '#';
}

/** A to Z, then everything else, as the letters run. */
export function sorted(items) {
  const last = item => letterOf(item.n) === '#';
  return [...items].sort((a, b) => last(a) - last(b) || a.n.localeCompare(b.n, undefined, { numeric: true, sensitivity: 'base' }));
}

/** The first rows: what was used last on this phone, newest first, then the open apps. */
export function firstOf(items, recent, most = FIRST) {
  const used = recent.flatMap(id => items.filter(item => item.id === id));
  return [...used, ...items.filter(item => item.run && !used.includes(item))].slice(0, most);
}

/** What matches, with names that start with the words first. */
export function found(items, words) {
  const wanted = words.trim().toLocaleLowerCase();
  const at = item => {
    const name = item.n.toLocaleLowerCase();
    return name.startsWith(wanted) ? 0 : name.includes(` ${wanted}`) ? 1 : name.includes(wanted) ? 2 : 3;
  };
  return sorted(items).filter(item => at(item) < 3).sort((a, b) => at(a) - at(b));
}

export function createActions({ mac, toast }) {
  const element = document.querySelector('#actions-sheet');
  const search = document.querySelector('#actions-search');
  const filter = document.querySelector('#actions-filter');
  const tabs = document.querySelector('#actions-tabs');
  const note = document.querySelector('#actions-note');
  const list = document.querySelector('#actions-list');
  const letters = document.querySelector('#actions-letters');
  const sheet = createSheet(element);
  let items = [];
  let kind = 'app';
  let busy = false;

  // MARK: Icons, fetched from the Mac as their tiles come into view

  const icons = new Map();
  let queue = [];
  let fetching = 0;
  const seeing = new IntersectionObserver(seen => {
    for (const { target, isIntersecting } of seen) {
      if (isIntersecting) queue.push(target);
      else queue = queue.filter(tile => tile !== target);
    }
    fetchIcons();
  }, { root: element, rootMargin: '300px' });

  function showIcon(tile, fresh = false) {
    const image = document.createElement('img');
    image.alt = '';
    image.decoding = 'async';
    image.src = `data:image/png;base64,${icons.get(tile.app)}`;
    const art = tile.querySelector('.art');
    art.classList.remove('empty');
    art.replaceChildren(image);
    if (fresh) image.animate?.({ opacity: [0, 1] }, { duration: 150, easing: 'ease-out' });
  }

  function fetchIcons() {
    while (fetching < 6 && queue.length) {
      const tile = queue.shift();
      seeing.unobserve(tile);
      if (!tile.isConnected) continue;
      if (icons.has(tile.app)) {
        showIcon(tile);
        continue;
      }
      fetching++;
      mac.ask('icon', { item: tile.app, quiet: true }).then(({ png }) => {
        icons.set(tile.app, png);
        showIcon(tile, true);
      }, () => {}).finally(() => {
        fetching--;
        fetchIcons();
      });
    }
  }

  // MARK: Opening and running

  let recent = [];
  try { recent = JSON.parse(localStorage.getItem('recent-actions')) ?? []; } catch {}

  function say(text) {
    note.textContent = text;
    note.hidden = !text;
  }

  async function run(item, tile) {
    if (busy) return;
    busy = true;
    tile.setAttribute('aria-busy', 'true');
    say('');
    try {
      const { name, finished } = await mac.ask(item.kind === 'app' ? 'open' : 'shortcut', { item: item.id }, { timeout: 20000 });
      recent = [item.id, ...recent.filter(id => id !== item.id)].slice(0, FIRST);
      localStorage.setItem('recent-actions', JSON.stringify(recent));
      sheet.close();
      toast(item.kind === 'app' ? `Opened ${name}` : finished ? `Ran ${name}` : `${name} is running`);
    } catch (error) {
      say(error.message);
    }
    tile.removeAttribute('aria-busy');
    busy = false;
  }

  // MARK: The drawer

  function tileFor(item) {
    const place = document.createElement('li');
    const tile = document.createElement('button');
    tile.className = item.kind === 'app' ? 'app-tile' : 'app-tile shortcut';
    const art = document.createElement('span');
    art.className = 'art';
    const name = document.createElement('span');
    name.className = 'name';
    name.textContent = item.n;
    tile.append(art, name);
    if (item.run) {
      tile.classList.add('running');
      tile.setAttribute('aria-label', `${item.n}, open now`);
    }
    if (item.kind === 'app') {
      tile.app = item.id;
      art.append(icon('app'));
      art.classList.add('empty');
      if (icons.has(item.id)) showIcon(tile);
      else if (mac.can('icons')) seeing.observe(tile);
    } else art.append(icon('bolt'));
    tile.addEventListener('click', () => run(item, tile));
    place.append(tile);
    return place;
  }

  function grid(entries, label) {
    const box = document.createElement('ul');
    box.className = 'apps';
    box.setAttribute('aria-label', label);
    box.append(...entries.map(item => {
      const place = tileFor(item);
      place.dataset.letter = letterOf(item.n);
      return place;
    }));
    return box;
  }

  function heading(text) {
    const made = document.createElement('h3');
    made.textContent = text;
    return made;
  }

  function draw() {
    const words = filter.value.trim();
    const apps = items.filter(item => item.kind === 'app');
    const shortcuts = items.filter(item => item.kind === 'shortcut');
    seeing.disconnect();
    queue = [];
    search.hidden = !items.length;
    tabs.hidden = !!words || !apps.length || !shortcuts.length;
    if (!apps.length) kind = 'shortcut';
    else if (!shortcuts.length) kind = 'app';
    for (const tab of tabs.children) tab.setAttribute('aria-pressed', String(tab.dataset.kind === kind));
    letters.hidden = true;
    if (!items.length) return showProblem(list, 'Your Mac didn’t list any apps or Shortcuts.', 'Try Again', load);
    if (words) {
      const matching = found(items, words);
      if (!matching.length) return showProblem(list, `Nothing matches “${words}”.`, 'Clear Search', () => { filter.value = ''; draw(); }, 'search');
      const box = grid(matching, 'Matching apps and Shortcuts');
      // Return opens this one.
      box.firstElementChild.firstElementChild.classList.add('best');
      return showContent(list, box);
    }
    if (kind === 'shortcut') return showContent(list, grid(sorted(shortcuts), 'Shortcuts'));
    const first = firstOf(items, recent);
    const all = sorted(apps);
    showContent(list, ...(first.length ? [heading('Recent and open'), grid(first, 'Recent and open'), heading('All apps')] : []), grid(all, 'All apps'));
    drawLetters(all);
  }

  const best = () => list.querySelector('.best');
  filter.addEventListener('input', () => {
    element.scrollTop = 0;
    draw();
  });
  filter.addEventListener('keydown', event => {
    if (event.key !== 'Enter') return;
    filter.blur();
    best()?.click();
  });
  tabs.addEventListener('click', event => {
    const tab = event.target.closest('[data-kind]');
    if (!tab || tab.dataset.kind === kind) return;
    const from = tab.dataset.kind === 'shortcut' ? 28 : -28;
    kind = tab.dataset.kind;
    element.scrollTop = 0;
    draw();
    if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
      list.animate?.({ transform: [`translateX(${from}px)`, 'none'], opacity: [0, 1] }, { duration: 240, easing: 'cubic-bezier(0.32, 0.72, 0, 1)' });
    }
  });

  // MARK: Letters

  let holding = null;

  function drawLetters(apps) {
    const used = [...new Set(apps.map(item => letterOf(item.n)))];
    letters.hidden = apps.length < LETTERS_FROM || used.length < 5;
    letters.replaceChildren(...used.map(letter => {
      const span = document.createElement('span');
      span.textContent = span.dataset.letter = letter;
      return span;
    }));
  }

  /** Shows the apps under the letter at this height, and dims the rest while the finger is there. */
  function pick(y) {
    const spans = letters.children;
    const { top, height } = spans[0].getBoundingClientRect();
    const span = spans[Math.min(spans.length - 1, Math.max(0, Math.floor((y - top) / height)))];
    if ( span === holding) return;
    holding?.classList.remove('here');
    holding = span;
    span.classList.add('here');
    const all = list.querySelector('.apps:last-child');
    all.classList.add('picking');
    let first = null;
    for (const place of all.children) {
      const here = place.dataset.letter === span.textContent;
      place.classList.toggle('here', here);
      if (here) first ??= place;
    }
    const finder = element.querySelector('.finder').getBoundingClientRect().bottom;
    if (first) element.scrollTop += first.getBoundingClientRect().top - finder - 12;
  }
  letters.addEventListener('pointerdown', event => {
    event.preventDefault();
    try { letters.setPointerCapture(event.pointerId); } catch {}
    letters.classList.add('held');
    pick(event.clientY);
  });
  letters.addEventListener('pointermove', event => { if (letters.classList.contains('held')) pick(event.clientY); });
  for (const type of ['pointerup', 'pointercancel']) {
    letters.addEventListener(type, () => {
      letters.classList.remove('held');
      holding?.classList.remove('here');
      holding = null;
      list.querySelector('.picking')?.classList.remove('picking');
    });
  }

  // MARK: Asking the Mac

  function showWaitingTiles() {
    const box = document.createElement('ul');
    box.className = 'apps waiting';
    box.setAttribute('role', 'status');
    box.setAttribute('aria-label', 'Asking your Mac');
    box.append(...Array.from({ length: COLUMNS * 5 }, () => Object.assign(document.createElement('li'), { className: 'ghost' })));
    list.replaceChildren(box);
  }

  async function load() {
    if (!items.length) {
      say('');
      search.hidden = tabs.hidden = letters.hidden = true;
      showWaitingTiles();
    }
    try {
      const { apps, shortcuts } = await mac.ask('actions', {}, { timeout: 15000 });
      const next = [...apps.map(item => ({ ...item, kind: 'app' })), ...shortcuts.map(item => ({ ...item, kind: 'shortcut' }))];
      // Drawn already from last time: leave it alone under the finger unless something changed.
      const same = items.length && JSON.stringify(next) === JSON.stringify(items);
      items = next;
      if (sheet.isOpen && !same && !busy) draw();
    } catch (error) {
      if (items.length) say(error.message);
      else showProblem(list, error.message, 'Try Again', load, 'warning');
    }
  }

  document.querySelector('#actions-close').addEventListener('click', sheet.close);
  mac.onChange(() => { if (!mac.can('actions')) sheet.close(); });

  return {
    open() {
      sheet.open();
      filter.value = '';
      say('');
      kind = 'app';
      if (items.length) draw();
      load();
    }
  };
}
