// What the phone's picture shows. The Picture page has the Mac's displays and the sharpness; one window by itself is
// chosen in Desktops & Windows, or here when the Mac can't list its desktops.
// Uses the input channel: `sources` lists what can be shown, `source {id}` switches to it.

import { createSheet, icon, showContent, showProblem, showWaiting } from './sheet.js';

const ANSWER_MS = 10000;

export function createScreens({ mac, toast }) {
  const button = document.querySelector('#screens');
  const list = document.querySelector('#screens-list');
  const note = document.querySelector('#screens-note');
  const sheet = createSheet(document.querySelector('#screens-sheet'));
  let channel = null;
  let listing = null;    // { promise, resolve, reject } of the question on its way
  let switching = null;

  function question(message) {
    const asked = {};
    asked.promise = new Promise((resolve, reject) => Object.assign(asked, { resolve, reject }));
    asked.timer = setTimeout(() => asked.reject(new Error('Your Mac didn’t answer.')), ANSWER_MS);
    if (channel?.readyState === 'open') channel.send(JSON.stringify(message));
    else asked.reject(new Error('Not connected'));
    const done = () => {
      clearTimeout(asked.timer);
      if (listing === asked) listing = null;
      if (switching === asked) switching = null;
    };
    asked.promise.then(done, done);
    return asked;
  }

  /** What can be shown, and the id of what is: { list: [{ id, kind, name, detail }], current }. */
  const sources = () => (listing ??= question({ t: 'sources' })).promise;

  /** Shows a display, or one window by itself. Resolves to its name. */
  function select(id) {
    switching?.reject(new Error('Something else was chosen'));
    return (switching = question({ t: 'source', id })).promise;
  }

  function group(title, items, current) {
    if (!items.length) return [];
    const heading = document.createElement('h3');
    heading.textContent = title;
    const box = document.createElement('ul');
    box.className = 'choices';
    for (const item of items) {
      const row = document.createElement('li');
      const choice = document.createElement('button');
      choice.className = 'entry';
      choice.setAttribute('aria-pressed', String(item.id === current));
      const name = document.createElement('span');
      name.className = 'name';
      name.textContent = item.name;
      const detail = document.createElement('span');
      detail.className = 'detail';
      detail.textContent = item.id === current ? `${item.detail} · showing now` : item.detail;
      choice.append(icon(item.kind === 'display' ? 'display' : 'window'), name, detail);
      choice.addEventListener('click', async () => {
        if (item.id === current) return sheet.close();
        say('');
        choice.setAttribute('aria-busy', 'true');
        try {
          const shown = await select(item.id);
          sheet.close();
          toast(`Showing ${shown}`);
        } catch (error) {
          if (sheet.isOpen) say(error.message);
        }
        choice.removeAttribute('aria-busy');
      });
      row.append(choice);
      box.append(row);
    }
    return [heading, box];
  }

  function say(text) {
    note.textContent = text;
    note.hidden = !text;
  }

  async function load() {
    showWaiting(list, 1);
    say('');
    try {
      const { list: items, current } = await sources();
      if (!sheet.isOpen) return;
      const windows = items.filter(item => item.kind === 'window');
      showContent(list, ...group('Showing', items.filter(item => item.kind === 'display'), current),
        ...(mac.can('spaces') ? [] : group('One window', windows, current)));
      if (mac.can('spaces')) say('For one window by itself, choose Only This in Desktops & Windows.');
      else if (!windows.length) say('No other app windows are open on your Mac.');
    } catch (error) {
      showProblem(list, error.message, 'Try Again', load, 'warning');
    }
  }

  button.addEventListener('click', () => {
    sheet.open();
    load();
  });
  document.querySelector('#screens-close').addEventListener('click', sheet.close);

  return {
    sources, select,
    attach(next) {
      channel = next;
      button.hidden = false;
    },
    detach() {
      channel = null;
      listing?.reject(new Error('Connection lost'));
      switching?.reject(new Error('Connection lost'));
      button.hidden = true;
      sheet.close();
    },
    /** Handles `sources` and `source` replies from the Mac. Returns true when the message was one of them. */
    handle(message) {
      if (message.t === 'sources') {
        if (message.error) listing?.reject(new Error(message.error));
        else listing?.resolve(message);
        return true;
      }
      if (message.t !== 'source') return false;
      // The Mac also says so when it goes back to the display by itself.
      if (message.reason === 'closed') toast(`That window closed. Showing ${message.name}`, 'info');
      else if (message.error) switching?.reject(new Error(message.error));
      else switching?.resolve(message.name);
      return true;
    }
  };
}
