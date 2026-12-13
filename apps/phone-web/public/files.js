// Files: browse the folders the Mac's owner shared, download files to this phone and upload files to the Mac.
// Runs over the `files` data channel, which the Mac opens only for phones allowed to control it.
//
// Requests and replies are JSON text. File bytes are binary messages that start with the transfer's 4-byte id.
import { Sha256 } from './sha256.js';

const CHUNK = 64 * 1024;
const HIGH_WATER = 4 * 1024 * 1024;
const MAX_DOWNLOAD = 1024 * 1024 * 1024; // The phone holds a download until it is saved.
const BLOB_EVERY = 16 * 1024 * 1024;     // Received pieces are merged into a Blob this often, which the browser can keep on disk.

export function formatSize(bytes) {
  if (bytes < 1000) return `${bytes} B`;
  const units = ['KB', 'MB', 'GB'];
  let value = bytes;
  let unit = -1;
  do { value /= 1000; unit++; } while (value >= 1000 && unit < units.length - 1);
  return `${value.toFixed(value < 10 ? 1 : 0)} ${units[unit]}`;
}

export function withId(id, bytes) {
  const message = new Uint8Array(4 + bytes.byteLength);
  new DataView(message.buffer).setUint32(0, id);
  message.set(new Uint8Array(bytes), 4);
  return message.buffer;
}

export function idOf(buffer) {
  return buffer.byteLength >= 4 ? new DataView(buffer).getUint32(0) : -1;
}


export function createFiles({ toast, onOpenChange }) {
  const button = document.querySelector('#files');
  const sheet = document.querySelector('#files-sheet');
  const title = document.querySelector('#files-title');
  const back = document.querySelector('#files-back');
  const upload = document.querySelector('#files-upload');
  const done = document.querySelector('#files-close');
  const list = document.querySelector('#files-list');
  const note = document.querySelector('#files-note');
  const warning = document.querySelector('#files-warning');
  const transfers = document.querySelector('#transfers');
  const picker = document.querySelector('#files-pick');

  let channel = null;
  let nextId = 1;
  const waiting = new Map();   // id → { types, resolve, reject }
  const incoming = new Map();  // id → download state
  let place = null;            // null: the list of shared folders; otherwise { folder, path }
  let uploads = Promise.resolve();

  function reply(id, types) {
    return new Promise((resolve, reject) => {
      waiting.set(id, { types, resolve, reject });
    });
  }

  function request(message, types) {
    if (channel?.readyState !== 'open') return Promise.reject(new Error('Not connected'));
    const id = nextId++;
    const answer = reply(id, types);
    channel.send(JSON.stringify({ ...message, id }));
    return answer;
  }

  function onMessage({ data }) {
    if (typeof data !== 'string') return receiveChunk(data);
    let message;
    try { message = JSON.parse(data); } catch { return; }
    const download = incoming.get(message.id);
    if (download && (message.t === 'done' || message.t === 'error')) return download.finish(message);
    const waiter = waiting.get(message.id);
    if (!waiter) return;
    if (message.t === 'error') {
      waiting.delete(message.id);
      return waiter.reject(new Error(message.error));
    }
    if (!waiter.types.includes(message.t)) return;
    waiting.delete(message.id);
    waiter.resolve(message);
  }

  function receiveChunk(buffer) {
    const download = incoming.get(idOf(buffer));
    if (download) download.add(buffer.slice(4));
  }

  // MARK: Browsing

  function entryRow(label, detail, onTap, folder) {
    const item = document.createElement('li');
    const row = document.createElement('button');
    row.className = folder ? 'entry folder' : 'entry';
    const name = document.createElement('span');
    name.className = 'name';
    name.textContent = label;
    row.append(name);
    if (detail) {
      const small = document.createElement('span');
      small.className = 'detail';
      small.textContent = detail;
      row.append(small);
    }
    row.addEventListener('click', onTap);
    item.append(row);
    return item;
  }

  async function show(next) {
    place = next;
    back.hidden = !place;
    upload.hidden = !place;
    title.textContent = place ? (place.path.at(-1) ?? place.folder.name) : 'Files';
    note.hidden = true;
    if (warning) warning.hidden = !place?.folder.whole;
    list.replaceChildren();
    try {
      if (!place) {
        const { folders } = await request({ t: 'folders' }, ['folders']);
        if (place) return;
        if (!folders.length) {
          note.textContent = 'No folders are shared yet. On your Mac, open MacRemote and click Share… next to Shared folders.';
          note.hidden = false;
        }
        for (const folder of folders) {
          const row = entryRow(folder.name, folder.whole ? '⚠︎ Every file on your Mac' : null, () => show({ folder, path: [] }), true);
          if (folder.whole) row.firstChild.classList.add('whole');
          list.append(row);
        }
        if (warning) warning.hidden = !folders.some(folder => folder.whole);
        return;
      }
      const shown = place;
      const { entries } = await request({ t: 'list', folder: place.folder.id, path: place.path }, ['list']);
      if (place !== shown) return;
      if (!entries.length) {
        note.textContent = 'This folder is empty.';
        note.hidden = false;
      }
      for (const entry of entries) {
        if (entry.d) {
          list.append(entryRow(entry.n, null, () => show({ folder: shown.folder, path: [...shown.path, entry.n] }), true));
        } else {
          const date = new Date(entry.m * 1000).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' });
          list.append(entryRow(entry.n, `${formatSize(entry.s)} · ${date}`, () => download(shown, entry), false));
        }
      }
    } catch (error) {
      note.textContent = error.message;
      note.hidden = false;
    }
  }

  back.addEventListener('click', () => {
    if (!place) return;
    show(place.path.length ? { folder: place.folder, path: place.path.slice(0, -1) } : null);
  });

  function open() {
    sheet.hidden = false;
    onOpenChange?.(true);
    show(place);
  }

  function close() {
    sheet.hidden = true;
    onOpenChange?.(false);
  }

  button.addEventListener('click', open);
  done.addEventListener('click', close);

  // MARK: Transfers

  function transferRow(name, direction) {
    const row = document.createElement('li');
    row.className = 'transfer';
    const label = document.createElement('span');
    label.className = 'name';
    label.textContent = `${direction} ${name}`;
    const status = document.createElement('span');
    status.className = 'detail';
    const bar = document.createElement('progress');
    bar.max = 1;
    bar.value = 0;
    const action = document.createElement('button');
    action.textContent = 'Cancel';
    row.append(label, bar, status, action);
    transfers.prepend(row);
    transfers.hidden = false;
    return {
      progress(done, total) {
        bar.value = total ? done / total : 0;
        status.textContent = `${formatSize(done)} of ${formatSize(total)}`;
      },
      end(text, { keep = false } = {}) {
        bar.hidden = true;
        status.textContent = text;
        if (!keep) action.remove();
      },
      action,
      remove() {
        row.remove();
        transfers.hidden = !transfers.children.length;
      }
    };
  }

  function download(at, entry) {
    if (entry.s > MAX_DOWNLOAD) return toast(`Files over ${formatSize(MAX_DOWNLOAD)} are too big to download to the phone`);
    if (channel?.readyState !== 'open') return toast('Not connected');
    const id = nextId++;
    const row = transferRow(entry.n, '↓');
    const blobs = [];
    let parts = [];
    let pending = 0;
    const hash = new Sha256();
    let received = 0;
    let size = entry.s;
    let finished = false;
    const stop = text => {
      finished = true;
      incoming.delete(id);
      waiting.delete(id);
      row.end(text);
    };
    row.action.onclick = () => {
      channel?.readyState === 'open' && channel.send(JSON.stringify({ t: 'cancel', id }));
      stop('Cancelled');
    };
    incoming.set(id, {
      add(bytes) {
        hash.update(bytes);
        parts.push(bytes);
        pending += bytes.byteLength;
        if (pending >= BLOB_EVERY) {
          blobs.push(new Blob(parts));
          parts = [];
          pending = 0;
        }
        received += bytes.byteLength;
        row.progress(received, size);
      },
      async finish(message) {
        if (finished) return;
        if (message.t === 'error') return stop(message.error);
        incoming.delete(id);
        const file = new File([...blobs, ...parts], entry.n, { type: 'application/octet-stream' });
        parts = [];
        if (file.size !== message.size || hash.hex() !== message.sha256) {
          return stop('The file was damaged on the way. Try again.');
        }
        finished = true;
        row.end(`${formatSize(file.size)} · ready`, { keep: true });
        row.action.textContent = 'Save';
        row.action.onclick = () => save(file);
      },
      fail(text) { if (!finished) stop(text); }
    });
    reply(id, ['file']).then(message => {
      size = message.size;
      row.progress(0, size);
    }, error => stop(error.message));
    channel.send(JSON.stringify({ t: 'get', id, folder: at.folder.id, path: [...at.path, entry.n] }));
  }

  async function save(file) {
    // On iPhone the share sheet offers Save to Files and, for pictures and videos, Save to Photos.
    const typed = new File([file], file.name, { type: guessType(file.name) });
    if (navigator.canShare?.({ files: [typed] })) {
      try {
        await navigator.share({ files: [typed] });
        return;
      } catch (error) {
        if (error.name === 'AbortError') return;
      }
    }
    const link = document.createElement('a');
    link.href = URL.createObjectURL(typed);
    link.download = file.name;
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 60_000);
  }

  upload.addEventListener('click', () => picker.click());
  picker.addEventListener('change', () => {
    const at = place;
    const chosen = [...picker.files];
    picker.value = '';
    for (const file of chosen) uploads = uploads.then(() => send(at, file));
  });

  async function send(at, file) {
    const row = transferRow(file.name, '↑');
    let id = 0;
    let cancelled = false;
    row.action.onclick = () => {
      cancelled = true;
      if (id && channel?.readyState === 'open') channel.send(JSON.stringify({ t: 'cancel', id }));
      row.end('Cancelled');
    };
    try {
      const hash = new Sha256();
      const details = { t: 'put', folder: at.folder.id, path: at.path, name: file.name, size: file.size };
      id = nextId;
      let answer = await request({ ...details, replace: false }, ['ready', 'exists']);
      if (answer.t === 'exists') {
        if (cancelled) return;
        if (!confirm(`“${file.name}” already exists in this folder on your Mac. Replace it?`)) return row.end('Kept the Mac’s copy');
        id = nextId;
        answer = await request({ ...details, replace: true }, ['ready', 'exists']);
        if (answer.t !== 'ready') throw new Error('The Mac refused to replace it');
      }
      const sending = channel;
      sending.bufferedAmountLowThreshold = HIGH_WATER / 4;
      for (let offset = 0; offset < file.size; offset += CHUNK) {
        if (cancelled) return;
        if (channel !== sending || sending.readyState !== 'open') throw new Error('Connection lost');
        if (sending.bufferedAmount > HIGH_WATER) {
          // Also wake on close: a dropped connection never drains, and this upload would block every later one.
          await new Promise(resolve => {
            sending.addEventListener('bufferedamountlow', resolve, { once: true });
            sending.addEventListener('close', resolve, { once: true });
          });
        }
        const piece = await file.slice(offset, offset + CHUNK).arrayBuffer();
        hash.update(piece);
        sending.send(withId(id, piece));
        row.progress(Math.min(offset + CHUNK, file.size), file.size);
      }
      if (cancelled) return;
      const saved = reply(id, ['saved', 'exists']);
      sending.send(JSON.stringify({ t: 'end', id, sha256: hash.hex() }));
      const result = await saved;
      if (result.t !== 'saved') throw new Error('A file with that name appeared meanwhile. Try again.');
      row.end(`Saved on your Mac · ${formatSize(file.size)}`);
      if (place === at && !sheet.hidden) show(at);
    } catch (error) {
      if (!cancelled) row.end(error.message);
    }
  }

  function failAll(text) {
    for (const download of [...incoming.values()]) download.fail(text);
    for (const waiter of waiting.values()) waiter.reject(new Error(text));
    waiting.clear();
  }

  return {
    attach(next) {
      channel = next;
      channel.binaryType = 'arraybuffer';
      channel.addEventListener('message', onMessage);
      channel.addEventListener('close', () => { if (channel === next) failAll('Connection lost'); });
      button.hidden = false;
      if (!sheet.hidden) show(place);
    },
    detach() {
      if (!channel) return;
      channel.removeEventListener('message', onMessage);
      channel = null;
      failAll('Connection lost');
      button.hidden = true;
    },
    close
  };
}

function guessType(name) {
  const extension = name.split('.').pop().toLowerCase();
  return {
    jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', heic: 'image/heic', gif: 'image/gif', webp: 'image/webp',
    mp4: 'video/mp4', mov: 'video/quicktime', m4v: 'video/x-m4v', mp3: 'audio/mpeg', m4a: 'audio/mp4',
    pdf: 'application/pdf', txt: 'text/plain', csv: 'text/csv', zip: 'application/zip'
  }[extension] ?? 'application/octet-stream';
}
