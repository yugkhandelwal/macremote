// Screen picker: choose which display, or which single app window, the Mac shows on this phone.
// Uses the input channel: `sources` lists what can be shown, `source {id}` switches to it.

export function createScreens({ toast }) {
  const button = document.querySelector('#screens');
  const sheet = document.querySelector('#screens-sheet');
  const list = document.querySelector('#screens-list');
  const note = document.querySelector('#screens-note');
  const done = document.querySelector('#screens-close');
  let channel = null;

  function send(message) {
    if (channel?.readyState !== 'open') return toast('Not connected');
    channel.send(JSON.stringify(message));
  }

  function group(title, items, current) {
    if (!items.length) return;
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
      choice.append(name, detail);
      choice.addEventListener('click', () => {
        note.textContent = `Switching to ${item.name}…`;
        note.hidden = false;
        send({ t: 'source', id: item.id });
      });
      row.append(choice);
      box.append(row);
    }
    list.append(heading, box);
  }

  function open() {
    sheet.hidden = false;
    list.replaceChildren();
    note.textContent = 'Asking your Mac…';
    note.hidden = false;
    send({ t: 'sources' });
  }

  button.addEventListener('click', open);
  done.addEventListener('click', () => { sheet.hidden = true; });

  return {
    attach(next) {
      channel = next;
      button.hidden = false;
    },
    detach() {
      channel = null;
      button.hidden = true;
      sheet.hidden = true;
    },
    /** Handles `sources` and `source` replies from the Mac. Returns true when the message was one of them. */
    handle(message) {
      if (message.t === 'sources') {
        list.replaceChildren();
        if (message.error) {
          note.textContent = message.error;
          return true;
        }
        note.hidden = true;
        group('Displays', message.list.filter(item => item.kind === 'display'), message.current);
        group('Windows', message.list.filter(item => item.kind === 'window'), message.current);
        if (!message.list.some(item => item.kind === 'window')) {
          note.textContent = 'No other app windows are open on your Mac.';
          note.hidden = false;
        }
        return true;
      }
      if (message.t === 'source') {
        if (message.error) {
          note.textContent = message.error;
          note.hidden = false;
          return true;
        }
        sheet.hidden = true;
        toast(message.reason === 'closed' ? `That window closed. Showing ${message.name}` : `Showing ${message.name}`);
        return true;
      }
      return false;
    }
  };
}
