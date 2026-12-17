// Screen picker: choose which display, or which single app window, the Mac shows on this phone.
// Uses the input channel: `sources` lists what can be shown, `source {id}` switches to it.

import { createSheet, icon, showContent, showWaiting } from './sheet.js';

export function createScreens({ toast }) {
  const button = document.querySelector('#screens');
  const list = document.querySelector('#screens-list');
  const note = document.querySelector('#screens-note');
  const done = document.querySelector('#screens-close');
  const sheet = createSheet(document.querySelector('#screens-sheet'));
  let channel = null;

  function send(message) {
    if (channel?.readyState !== 'open') return toast('Not connected', 'error');
    channel.send(JSON.stringify(message));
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
      choice.addEventListener('click', () => {
        const spinner = document.createElement('span');
        spinner.className = 'spinner';
        for (const other of list.querySelectorAll('[aria-busy]')) settle(other);
        choice.setAttribute('aria-busy', 'true');
        choice.append(spinner);
        note.textContent = `Switching to ${item.name}…`;
        note.hidden = false;
        send({ t: 'source', id: item.id });
      });
      row.append(choice);
      box.append(row);
    }
    return [heading, box];
  }

  /** Takes the spinner off a row. */
  function settle(choice) {
    choice.removeAttribute('aria-busy');
    choice.querySelector('.spinner')?.remove();
  }

  function open() {
    sheet.open();
    showWaiting(list, 3);
    note.hidden = true;
    send({ t: 'sources' });
  }

  button.addEventListener('click', open);
  done.addEventListener('click', sheet.close);

  return {
    attach(next) {
      channel = next;
      button.hidden = false;
    },
    detach() {
      channel = null;
      button.hidden = true;
      sheet.close();
    },
    /** Handles `sources` and `source` replies from the Mac. Returns true when the message was one of them. */
    handle(message) {
      if (message.t === 'sources') {
        if (message.error) {
          list.replaceChildren();
          note.textContent = message.error;
          note.hidden = false;
          return true;
        }
        note.hidden = true;
        showContent(list, ...group('Displays', message.list.filter(item => item.kind === 'display'), message.current),
          ...group('Windows', message.list.filter(item => item.kind === 'window'), message.current));
        if (!message.list.some(item => item.kind === 'window')) {
          note.textContent = 'No other app windows are open on your Mac.';
          note.hidden = false;
        }
        return true;
      }
      if (message.t === 'source') {
        if (message.error) {
          for (const choice of list.querySelectorAll('[aria-busy]')) settle(choice);
          note.textContent = message.error;
          note.hidden = false;
          return true;
        }
        sheet.close();
        if (message.reason === 'closed') toast(`That window closed. Showing ${message.name}`, 'info');
        else toast(`Showing ${message.name}`);
        return true;
      }
      return false;
    }
  };
}
