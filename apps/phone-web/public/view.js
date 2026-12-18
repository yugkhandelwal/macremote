// Phone View: the controls of the window in front on the Mac, drawn at this phone's size.
// The Mac reads them through Accessibility (PhoneView.swift) and does what's tapped here.

import { createSheet, icon, showContent, showProblem, showWaiting } from './sheet.js';

const REFRESH_MS = 1500;
const SETTLE_MS = 350; // Most apps have redrawn this long after a press.

/** Groups a flat list for drawing: buttons side by side, rows and switches in cards, the rest one by one. */
export function arrange(items) {
  const blocks = [];
  const group = { button: 'keys', menu: 'keys', choice: 'keys', link: 'keys', row: 'card', toggle: 'card' };
  for (const item of items) {
    const kind = group[item.k] ?? item.k;
    const last = blocks.at(-1);
    if (group[item.k] && last?.kind === kind) last.items.push(item);
    else blocks.push({ kind, items: [item] });
  }
  return blocks;
}

/** Sorts a window's items into the parts shown one at a time: what it's about, its sidebar and its toolbar. */
export function split(items) {
  const parts = { content: [], sidebar: [], toolbar: [] };
  let part = 'content';
  for (const item of items) {
    if (item.k === 'section') part = Object.hasOwn(parts, item.r) ? item.r : 'content';
    // A toolbar's greyed-out buttons do nothing; leave them out.
    if (part === 'toolbar' && item.off) continue;
    parts[part].push(item);
  }
  for (const [name, list] of Object.entries(parts)) if (list.every(item => item.k === 'section')) delete parts[name];
  return parts;
}

const PART_NAMES = { content: 'Content', sidebar: 'Sidebar', toolbar: 'Toolbar' };
const SEARCH_FROM = 20;
/** A run of buttons longer than this is folded to its first few. */
const FOLD_FROM = 8;
const FOLD_TO = 6;

export function createView({ mac }) {
  const title = document.querySelector('#view-title');
  const app = document.querySelector('#view-app');
  const note = document.querySelector('#view-note');
  const box = document.querySelector('#view-items');
  const partsBar = document.querySelector('#view-parts');
  const search = document.querySelector('#view-search');
  const filter = document.querySelector('#view-filter');
  let shown = [];
  let part = 'content';
  /** Folded runs that were opened, by their first item. */
  const unfolded = new Set();
  let generation = null;
  let timer = null;
  let reading = false;
  /** Presses the Mac hasn't answered yet. Their buttons show progress until the window has been read again. */
  let pressing = 0;
  let failure = '';
  const sheet = createSheet(document.querySelector('#view-sheet'), { onClosed: stop });

  function stop() {
    clearTimeout(timer);
    generation = null;
  }

  function say(text) {
    note.textContent = text;
    note.hidden = !text;
  }

  async function read({ quiet = false } = {}) {
    clearTimeout(timer);
    if (!sheet.isOpen || reading) return;
    reading = true;
    try {
      // Someone typing here would lose their place if the fields were redrawn.
      const typing = box.contains(document.activeElement) && document.activeElement.matches('input:not([switch]), textarea');
      if (document.visibilityState === 'visible' && !(quiet && typing)) {
        const view = await mac.ask('view', { quiet, ...(generation !== null && { g: generation }) });
        if (sheet.isOpen && !view.same) draw(view);
        // A switch moves with the finger. If nothing changed on the Mac, it goes back.
        else if (!pressing) for (const input of box.querySelectorAll('input[switch]')) input.checked = input.defaultChecked;
      }
      failure = '';
    } catch (error) {
      generation = null;
      partsBar.hidden = search.hidden = true;
      say('');
      // It keeps trying by itself, so the same trouble isn't drawn again.
      if (failure !== error.message) showProblem(box, failure = error.message, 'Try Again', () => read(), 'warning');
    } finally {
      reading = false;
      if (!pressing) for (const pressed of box.querySelectorAll('[aria-busy]')) pressed.removeAttribute('aria-busy');
      if (sheet.isOpen) timer = setTimeout(() => read({ quiet: true }), REFRESH_MS);
    }
  }

  async function act(item, control, text) {
    control.setAttribute('aria-busy', 'true');
    pressing++;
    try {
      await mac.ask('view-do', { g: generation, i: item.i, ...(text !== undefined && { v: text }) });
      say('');
    } catch (error) {
      say(error.message);
      note.scrollIntoView({ block: 'nearest' });
      control.removeAttribute('aria-busy');
    }
    pressing--;
    clearTimeout(timer);
    timer = setTimeout(read, SETTLE_MS);
  }

  function element(tag, text, className = '') {
    const made = document.createElement(tag);
    made.textContent = text;
    if (className) made.className = className;
    return made;
  }

  function key(item) {
    const control = element('button', item.v ? `${item.n}: ${item.v}` : item.n);
    if (item.k === 'choice') control.setAttribute('aria-pressed', String(!!item.on));
    if (item.k === 'link') control.setAttribute('role', 'link');
    control.disabled = !!item.off;
    control.addEventListener('click', () => act(item, control));
    return control;
  }

  function row(item) {
    const line = document.createElement('li');
    const isKey = !['row', 'toggle'].includes(item.k);
    const isToggle = item.k === 'toggle';
    const control = element(isToggle ? 'label' : 'button', '', isKey ? 'entry press' : 'entry');
    // A row is named by its first piece of text; the rest are details such as a date or size.
    const [name, ...details] = item.k === 'row' ? item.n.split(' · ') : [item.n];
    control.append(element('span', name, 'name'));
    if (item.v) details.push(item.v);
    if (details.length) control.append(element('span', details.join(' · '), 'detail'));
    if (item.k === 'menu' || item.k === 'link') control.append(icon('chevron'));
    if (item.k === 'link') control.setAttribute('role', 'link');
    if (isToggle) {
      // The phone's own switch: the only control an iPhone gives a haptic tick in a web page.
      const input = document.createElement('input');
      input.type = 'checkbox';
      input.setAttribute('switch', '');
      input.defaultChecked = !!item.on;
      input.disabled = !!item.off;
      input.addEventListener('change', () => act(item, input));
      control.append(input);
      line.append(control);
      return line;
    }
    if (item.k === 'row' || item.k === 'choice') {
      control.setAttribute('aria-pressed', String(!!item.on));
    }
    control.disabled = !!item.off;
    control.addEventListener('click', () => act(item, control));
    line.append(control);
    return line;
  }

  function field(item) {
    const label = element('label', item.n);
    const long = item.k === 'field' && (item.v ?? '').includes('\n');
    const input = document.createElement(long ? 'textarea' : 'input');
    if (item.k === 'secret') input.type = 'password';
    input.value = item.v ?? '';
    input.disabled = !!item.off;
    for (const name of ['autocapitalize', 'autocomplete', 'autocorrect']) input.setAttribute(name, 'off');
    input.spellcheck = false;
    // `change` comes when leaving the field or pressing return, so the Mac gets finished text.
    input.addEventListener('change', () => act(item, input, input.value));
    if (!long) input.addEventListener('keydown', event => { if (event.key === 'Enter') input.blur(); });
    label.append(input);
    return label;
  }

  /** Up to three short buttons sit side by side; more than that read better as a list. */
  function buttons(items) {
    if (items.length <= 3 && items.reduce((sum, item) => sum + item.n.length + (item.v?.length ?? 0), 0) <= 30) {
      const line = element('div', '', 'keys-row');
      line.append(...items.map(key));
      return line;
    }
    const card = element('ul', '', 'choices plain');
    const fold = `${part}:${items[0].n}`;
    const folded = items.length > FOLD_FROM && !unfolded.has(fold) && !filter.value.trim();
    card.append(...(folded ? items.slice(0, FOLD_TO) : items).map(row));
    if (folded) {
      const line = document.createElement('li');
      const more = element('button', '', 'entry more');
      more.append(element('span', `Show ${items.length - FOLD_TO} More`, 'name'));
      more.addEventListener('click', () => {
        unfolded.add(fold);
        render();
      });
      line.append(more);
      card.append(line);
    }
    return card;
  }

  /** Draws the chosen part of the window. */
  function render() {
    const parts = split(shown);
    const names = Object.keys(parts);
    const now = names.includes(part) ? part : names[0];
    partsBar.hidden = names.length < 2;
    partsBar.style.gridTemplateColumns = `repeat(${names.length}, 1fr)`;
    partsBar.replaceChildren(...names.map(name => {
      const tab = element('button', PART_NAMES[name]);
      tab.setAttribute('aria-pressed', String(name === now));
      tab.addEventListener('click', () => {
        part = name;
        filter.value = '';
        render();
        sheet.element.scrollTop = 0;
      });
      return tab;
    }));
    const all = parts[now] ?? [];
    search.hidden = all.length < SEARCH_FROM;
    if (search.hidden) filter.value = '';
    const words = filter.value.trim().toLocaleLowerCase();
    const items = words ? all.filter(item => item.k !== 'section' && `${item.n} ${item.v ?? ''}`.toLocaleLowerCase().includes(words)) : all;
    const headings = all.filter(item => item.k === 'section' && item.n).length > 1;
    if (shown.length) say(words && !items.length ? `Nothing matches “${filter.value.trim()}”.` : '');
    showContent(box, ...arrange(items).flatMap(({ kind, items }) => {
      const [first] = items;
      if (kind === 'section') return headings && first.n ? [element('h3', first.n)] : [];
      if (kind === 'heading') return [element('h4', first.n)];
      if (kind === 'text') return [element('p', first.n)];
      if (kind === 'field' || kind === 'secret') return [field(first)];
      if (kind === 'keys') return [buttons(items)];
      const card = element('ul', '', 'choices plain');
      card.append(...items.map(row));
      return [card];
    }));
  }
  filter.addEventListener('input', render);
  filter.addEventListener('keydown', event => { if (event.key === 'Enter') filter.blur(); });

  function draw(view) {
    const moved = view.app !== app.textContent || (view.title || view.app) !== title.textContent;
    generation = view.g;
    title.textContent = view.title || view.app;
    app.textContent = view.app;
    const scroll = sheet.element.scrollTop;
    if (moved) {
      part = 'content';
      filter.value = '';
      unfolded.clear();
    }
    shown = view.items;
    say('');
    render();
    if (!shown.length) showProblem(box, 'This window doesn’t describe its controls. Use the picture instead.', 'Show the Picture', sheet.close, 'window');
    sheet.element.scrollTop = moved ? 0 : scroll;
  }

  document.querySelector('#view-close').addEventListener('click', sheet.close);

  mac.onChange(() => { if (!mac.can('view')) sheet.close(); });

  return {
    open() {
      title.textContent = 'Phone View';
      app.textContent = 'The window in front on your Mac';
      failure = '';
      showWaiting(box, 4);
      partsBar.hidden = search.hidden = true;
      say('');
      sheet.open();
      read();
    }
  };
}
