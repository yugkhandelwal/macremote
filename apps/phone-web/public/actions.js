// One-tap things: open an app, run a Shortcut, lock the Mac, and cover its display.

import { ask, createSheet, icon, showContent, showWaiting } from './sheet.js';

const RECENT = 4;

export function createActions({ mac, toast }) {
  const button = document.querySelector('#actions');
  const search = document.querySelector('#actions-search');
  const filter = document.querySelector('#actions-filter');
  const note = document.querySelector('#actions-note');
  const list = document.querySelector('#actions-list');
  const curtain = document.querySelector('#curtain');
  const lock = document.querySelector('#lock-mac');
  const sheet = createSheet(document.querySelector('#actions-sheet'));
  let items = [];
  /** Each app's own icon, fetched from the Mac when its row comes into view. */
  const icons = new Map();
  let queue = [];
  let fetching = 0;
  const seeing = new IntersectionObserver(seen => {
    for (const { target, isIntersecting } of seen) {
      if (isIntersecting) queue.push(target);
      else queue = queue.filter(row => row !== target);
    }
    fetchIcons();
  }, { rootMargin: '200px' });

  function showIcon(row) {
    const image = document.createElement('img');
    image.className = 'app-icon';
    image.alt = '';
    image.src = `data:image/png;base64,${icons.get(row.app)}`;
    row.querySelector('.icon')?.replaceWith(image);
  }

  async function fetchIcons() {
    while (fetching < 4 && queue.length) {
      const row = queue.shift();
      seeing.unobserve(row);
      if (!row.isConnected) continue;
      fetching++;
      mac.ask('icon', { item: row.app, quiet: true }).then(({ png }) => {
        icons.set(row.app, png);
        showIcon(row);
      }, () => {}).finally(() => {
        fetching--;
        fetchIcons();
      });
    }
  }

  /** What was used last on this phone, newest first. */
  let recent = [];
  try { recent = JSON.parse(localStorage.getItem('recent-actions')) ?? []; } catch {}

  function say(text) {
    note.textContent = text;
    note.hidden = !text;
  }

  async function run(item, control) {
    control.setAttribute('aria-busy', 'true');
    say('');
    try {
      const { name, finished } = await mac.ask(item.kind === 'app' ? 'open' : 'shortcut', { item: item.id }, { timeout: 20000 });
      recent = [item.id, ...recent.filter(id => id !== item.id)].slice(0, RECENT);
      localStorage.setItem('recent-actions', JSON.stringify(recent));
      sheet.close();
      toast(item.kind === 'app' ? `Opened ${name}` : finished ? `Ran ${name}` : `${name} is running`);
    } catch (error) {
      say(error.message);
      sheet.element.scrollTop = 0;
    }
    control.removeAttribute('aria-busy');
  }

  function group(title, entries) {
    if (!entries.length) return [];
    const heading = document.createElement('h3');
    heading.textContent = title;
    const box = document.createElement('ul');
    box.className = 'choices';
    box.append(...entries.map(item => {
      const line = document.createElement('li');
      const control = document.createElement('button');
      control.className = 'entry';
      const name = document.createElement('span');
      name.className = 'name';
      name.textContent = item.n;
      control.append(icon(item.kind === 'app' ? 'app' : 'bolt'), name);
      if (item.run) {
        const detail = document.createElement('span');
        detail.className = 'detail';
        detail.textContent = 'Open now';
        control.append(detail);
      }
      if (item.kind === 'app') {
        control.app = item.id;
        if (icons.has(item.id)) showIcon(control);
        else if (mac.can('icons')) seeing.observe(control);
      }
      control.addEventListener('click', () => run(item, control));
      line.append(control);
      return line;
    }));
    return [heading, box];
  }

  function draw() {
    const words = filter.value.trim().toLocaleLowerCase();
    const matching = words ? items.filter(item => item.n.toLocaleLowerCase().includes(words)) : items;
    const used = words ? [] : recent.flatMap(id => matching.filter(item => item.id === id));
    const rest = matching.filter(item => !used.includes(item));
    seeing.disconnect();
    queue = [];
    showContent(
      list,
      ...group('Used lately', used), ...group('Shortcuts', rest.filter(item => item.kind === 'shortcut')),
      ...group('Open apps', rest.filter(item => item.run)), ...group('Apps', rest.filter(item => item.kind === 'app' && !item.run))
    );
    say(matching.length ? '' : `Nothing matches “${filter.value.trim()}”.`);
  }
  filter.addEventListener('input', draw);
  filter.addEventListener('keydown', event => { if (event.key === 'Enter') filter.blur(); });

  button.addEventListener('click', async () => {
    sheet.open();
    filter.value = '';
    if (items.length) draw();
    else {
      say('');
      showWaiting(list, 6);
    }
    try {
      const { apps, shortcuts } = await mac.ask('actions', {}, { timeout: 15000 });
      items = [...apps.map(item => ({ ...item, kind: 'app' })), ...shortcuts.map(item => ({ ...item, kind: 'shortcut' }))];
      search.hidden = items.length < 12;
      if (sheet.isOpen) draw();
    } catch (error) {
      if (!items.length) list.replaceChildren();
      say(error.message);
    }
  });
  document.querySelector('#actions-close').addEventListener('click', sheet.close);

  // MARK: Lock and curtain

  lock.addEventListener('click', async () => {
    const yes = await ask({
      title: 'Lock your Mac?', detail: 'You may have to be at your Mac to unlock it. Apps keep running.', confirm: 'Lock Mac'
    });
    if (!yes) return;
    mac.ask('lock').then(() => toast('Your Mac is locked'), error => toast(error.message, 'error'));
  });

  const showCurtain = ({ on }) => curtain.setAttribute('aria-checked', String(!!on));
  curtain.addEventListener('click', async () => {
    const on = curtain.getAttribute('aria-checked') !== 'true';
    if (on && localStorage.getItem('curtain') !== 'explained') {
      const yes = await ask({
        title: 'Cover your Mac’s display?',
        detail: 'People near your Mac see a black screen; you still see everything here. When you disconnect, your Mac locks, and you may have to be there to unlock it.',
        confirm: 'Cover Display'
      });
      if (!yes) return;
      localStorage.setItem('curtain', 'explained');
    }
    curtain.setAttribute('aria-busy', 'true');
    try {
      showCurtain(await mac.ask('curtain', { on }));
      toast(on ? 'Your Mac’s display is covered' : 'Your Mac’s display is visible again');
    } catch (error) {
      toast(error.message, 'error');
    }
    curtain.removeAttribute('aria-busy');
  });

  mac.onChange(() => {
    button.hidden = lock.hidden = !mac.can('actions');
    curtain.hidden = !mac.can('curtain');
    if (button.hidden) {
      items = [];
      icons.clear();
      sheet.close();
    }
    if (!curtain.hidden) mac.ask('curtain', { quiet: true }).then(showCurtain, () => {});
  });
}
