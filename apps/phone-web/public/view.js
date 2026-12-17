// Phone View: the controls of the window in front on the Mac, drawn at this phone's size.
// The Mac reads them through Accessibility (PhoneView.swift) and does what's tapped here.

import { createSheet } from './sheet.js';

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

export function createView({ mac }) {
  const button = document.querySelector('#view');
  const title = document.querySelector('#view-title');
  const app = document.querySelector('#view-app');
  const note = document.querySelector('#view-note');
  const box = document.querySelector('#view-items');
  let generation = null;
  let timer = null;
  let reading = false;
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
      const typing = box.contains(document.activeElement) && /^(INPUT|TEXTAREA)$/.test(document.activeElement.tagName);
      if (document.visibilityState === 'visible' && !(quiet && typing)) {
        const view = await mac.ask('view', { quiet, ...(generation !== null && { g: generation }) });
        if (sheet.isOpen && !view.same) draw(view);
      }
    } catch (error) {
      generation = null;
      box.replaceChildren();
      say(error.message);
    } finally {
      reading = false;
      if (sheet.isOpen) timer = setTimeout(() => read({ quiet: true }), REFRESH_MS);
    }
  }

  async function act(item, control, text) {
    control.setAttribute('aria-busy', 'true');
    try {
      await mac.ask('view-do', { g: generation, i: item.i, ...(text !== undefined && { v: text }) });
      say('');
    } catch (error) {
      say(error.message);
      note.scrollIntoView({ block: 'nearest' });
    }
    control.removeAttribute('aria-busy');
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
    const control = element('button', '', 'entry');
    // A row is named by its first piece of text; the rest are details such as a date or size.
    const [name, ...details] = item.k === 'row' ? item.n.split(' · ') : [item.n];
    control.append(element('span', name, 'name'));
    if (details.length) control.append(element('span', details.join(' · '), 'detail'));
    if (item.k === 'toggle') {
      control.setAttribute('role', 'switch');
      control.setAttribute('aria-checked', String(!!item.on));
      const knob = element('span', '', 'switch');
      knob.setAttribute('aria-hidden', 'true');
      control.append(knob);
    } else {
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

  function draw(view) {
    const moved = view.app !== app.textContent || (view.title || view.app) !== title.textContent;
    generation = view.g;
    title.textContent = view.title || view.app;
    app.textContent = view.app;
    say(view.items.length ? '' : 'This window doesn’t describe its controls. Use the picture instead.');
    const scroll = sheet.element.scrollTop;
    box.replaceChildren(...arrange(view.items).map(({ kind, items }) => {
      const [first] = items;
      if (kind === 'section') return element('h3', first.n);
      if (kind === 'heading') return element('h4', first.n);
      if (kind === 'text') return element('p', first.n);
      if (kind === 'field' || kind === 'secret') return field(first);
      const group = element(kind === 'card' ? 'ul' : 'div', '', kind === 'card' ? 'choices plain' : 'keys-row');
      group.append(...items.map(kind === 'card' ? row : key));
      return group;
    }));
    sheet.element.scrollTop = moved ? 0 : scroll;
  }

  button.addEventListener('click', () => {
    title.textContent = 'Phone View';
    app.textContent = 'The window in front on your Mac';
    box.replaceChildren();
    say('Reading the window…');
    sheet.open();
    read();
  });
  document.querySelector('#view-close').addEventListener('click', sheet.close);

  mac.onChange(() => {
    button.hidden = !mac.can('view');
    if (button.hidden) sheet.close();
  });
}
