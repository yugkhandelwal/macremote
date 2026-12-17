// Files: browse the folders the Mac's owner shared, download files to this phone and upload files to the Mac.
// Runs over the `files` data channel, which the Mac opens only for phones allowed to control it.
//
// Requests and replies are JSON text. File bytes are binary messages that start with the transfer's 4-byte id.
import { Sha256 } from './sha256.js';
import { randomNonce } from './identity.js';
import { createSpeed, createSpring } from './motion.js';
import { ask, createSheet, icon, showProblem } from './sheet.js';

const CHUNK = 64 * 1024;
const HIGH_WATER = 4 * 1024 * 1024;
const MAX_DOWNLOAD = 1024 * 1024 * 1024; // The phone holds a download until it is saved.
const LOST = 'Connection lost';
const RESUME_MS = 10 * 60 * 1000;        // How long a cut-off transfer waits for the connection. The Mac keeps uploads as long.
const ANSWER_MS = 15000;                 // A listing that takes longer than this has been lost.
const ROWS = 200;                        // Rows added at a time, so long folders open at once.
const FILTER_FROM = 12;                  // Folders with at least this many items get a filter field.
const SWIPE_PX = 72;                     // A file pulled this far to the left downloads.
const LEAVE_MS = 4000;                   // How long a transfer that's over stays listed.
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

/** The icon for a file, from its name. */
export function fileIcon(name) {
  const extension = /\.([^.]+)$/.exec(name)?.[1].toLowerCase() ?? '';
  for (const [kind, extensions] of Object.entries({
    image: 'jpg jpeg png heic gif webp tiff svg psd raw dng',
    video: 'mp4 mov m4v mkv avi webm',
    audio: 'mp3 m4a wav aac flac aiff ogg',
    archive: 'zip gz tar dmg pkg rar 7z xz',
    text: 'txt md pdf doc docx pages rtf csv json html css js ts swift py xls xlsx numbers ppt pptx key log xml yml yaml'
  })) if (extensions.split(' ').includes(extension)) return kind;
  return 'file';
}

/** Files whose preview says more than their name, so it's drawn larger. */
const PICTURED = ['image', 'video'];

/** Files the Mac can usually draw a small picture of. */
const PREVIEWED = /\.(jpe?g|png|heic|gif|webp|tiff?|svg|psd|dng|mp4|mov|m4v|pdf|pages|numbers|key|docx?|xlsx?|pptx?)$/i;

export function createFiles({ toast }) {
  const element = document.querySelector('#files-sheet');
  // From the left edge, a folder goes up one; the list of folders goes back to the menu.
  const sheet = createSheet(element, { onEdge: () => !!place && (up(), true) });
  const path = document.querySelector('#files-path');
  const search = document.querySelector('#files-search');
  const filter = document.querySelector('#files-filter');
  const end = document.querySelector('#files-end');
  const title = document.querySelector('#files-title');
  const back = document.querySelector('#files-back');
  const upload = document.querySelector('#files-upload');
  const done = document.querySelector('#files-close');
  const list = document.querySelector('#files-list');
  const note = document.querySelector('#files-note');
  const warning = document.querySelector('#files-warning');
  const transfers = document.querySelector('#transfers');
  const picker = document.querySelector('#files-pick');
  const problem = document.querySelector('#files-problem');

  let channel = null;
  let nextId = 1;
  const waiting = new Map();   // id → { types, resolve, reject }
  const incoming = new Map();  // id → download state
  let place = null;            // null: the list of shared folders; otherwise { folder, path }
  let uploads = Promise.resolve();
  let can = new Set();         // what this Mac's files channel knows beyond the basics
  const abandoned = [];        // uploads cancelled while disconnected, for the Mac to clear away
  const resuming = new Set();  // called with the next open channel, or null when the wait is over

  /** The next open channel, for a transfer that lost its own. Null after ten minutes, or once `signal` is aborted. */
  function nextChannel(signal) {
    if (channel?.readyState === 'open') return Promise.resolve(channel);
    return new Promise(resolve => {
      const done = found => {
        clearTimeout(timer);
        resuming.delete(done);
        resolve(found);
      };
      const timer = setTimeout(done, RESUME_MS, null);
      resuming.add(done);
      signal.addEventListener('abort', () => done(null));
    });
  }

  function reply(id, types) {
    return new Promise((resolve, reject) => {
      waiting.set(id, { types, resolve, reject });
    });
  }

  function request(message, types, timeout = 0) {
    if (channel?.readyState !== 'open') return Promise.reject(new Error('Not connected'));
    const id = nextId++;
    const answer = reply(id, types);
    if (timeout) {
      const waiter = waiting.get(id);
      waiter.heard = () => {
        clearTimeout(waiter.timer);
        waiter.timer = setTimeout(() => waiting.delete(id) && waiter.reject(new Error('Your Mac didn’t answer.')), timeout);
      };
      waiter.heard();
    }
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
      clearTimeout(waiter.timer);
      return waiter.reject(new Error(message.error));
    }
    if (!waiter.types.includes(message.t)) return;
    // Long folders arrive in pages; every page but the last says there's more.
    if (message.t === 'list') {
      (waiter.entries ??= []).push(...message.entries);
      if (message.more) return waiter.heard?.();
      message.entries = waiter.entries;
    }
    waiting.delete(message.id);
    clearTimeout(waiter.timer);
    waiter.resolve(message);
  }

  function receiveChunk(buffer) {
    const download = incoming.get(idOf(buffer));
    if (download) download.add(buffer.slice(4));
  }

  // MARK: Browsing

  let items = [];      // everything in the folder being shown
  let matching = [];   // the part the filter lets through
  let rendered = 0;

  function entryRow({ label, detail, image, kind = '', open = false, preview = null, onTap }) {
    const item = document.createElement('li');
    const row = document.createElement('button');
    row.className = `entry ${kind}`;
    const name = document.createElement('span');
    name.className = 'name';
    name.textContent = label;
    row.append(icon(image), name);
    if (detail) {
      const small = document.createElement('span');
      small.className = 'detail';
      small.textContent = detail;
      row.append(small);
    }
    if (open) row.append(icon('chevron'));
    row.addEventListener('click', onTap);
    item.append(row);
    if (preview && can.has('thumb')) {
      item.preview = preview;
      previewing.observe(item);
    }
    return item;
  }

  // Previews are asked for only when their row is on screen, a few at a time, and kept while the page is open.
  const previews = new Map();
  let previewQueue = [];
  let previewsWaiting = 0;
  const previewing = new IntersectionObserver(seen => {
    for (const { target, isIntersecting } of seen) {
      if (isIntersecting) previewQueue.push(target);
      else previewQueue = previewQueue.filter(item => item !== target);
    }
    loadPreviews();
  }, { root: element, rootMargin: '100px' });

  async function loadPreviews() {
    while (previewsWaiting < 3 && previewQueue.length) {
      const item = previewQueue.shift();
      previewing.unobserve(item);
      if (!item.isConnected) continue;
      const { at, entry } = item.preview;
      const key = JSON.stringify([at.folder.id, at.path, entry.n, entry.m, entry.s]);
      previewsWaiting++;
      try {
        if (!previews.has(key)) {
          const { jpg } = await request({ t: 'thumb', folder: at.folder.id, path: [...at.path, entry.n] }, ['thumb'], ANSWER_MS);
          if (previews.size > 400) previews.delete(previews.keys().next().value);
          previews.set(key, jpg);
        }
        const image = document.createElement('img');
        image.className = 'preview';
        image.alt = '';
        image.src = `data:image/jpeg;base64,${previews.get(key)}`;
        item.querySelector('.icon')?.replaceWith(image);
      } catch {} // the icon stays
      previewsWaiting--;
    }
  }

  function itemRow(at, entry) {
    if (entry.d) {
      return entryRow({
        label: entry.n, image: 'folder', kind: 'folder', open: true,
        onTap: () => show({ folder: at.folder, path: [...at.path, entry.n] }, 'push')
      });
    }
    const date = new Date(entry.m * 1000).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' });
    const key = keyOf(at, entry.n);
    const image = fileIcon(entry.n);
    const item = entryRow({ label: entry.n, detail: `${formatSize(entry.s)} · ${date}`, image, kind: PICTURED.includes(image) ? 'file pictured' : 'file',
      preview: PREVIEWED.test(entry.n) ? { at, entry } : null, onTap: () => tapped(at, entry, key) });
    item.about = item.querySelector('.detail').textContent;
    item.firstElementChild.append(icon('download'));
    item.start = () => tapped(at, entry, key);
    rows.set(key, item);
    if (downloads.has(key)) paint(key);
    return item;
  }

  /** A file that's on its way can't be asked for again; one that's here is saved. */
  function tapped(at, entry, key) {
    const state = downloads.get(key);
    if (!state || state.phase === 'failed') download(at, entry, key);
    else if (state.phase === 'ready') state.act();
  }

  // MARK: Downloads, shown on the file itself

  const keyOf = (at, name) => JSON.stringify([at.folder.id, ...at.path, name]);
  const rows = new Map();       // the files being shown: key → row
  const downloads = new Map();  // key → { phase: running, waiting, ready or failed; part; text; act; card }

  function ring() {
    const made = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    made.setAttribute('viewBox', '0 0 32 32');
    made.setAttribute('class', 'ring');
    made.setAttribute('aria-hidden', 'true');
    for (const [tag, attributes] of [['circle', { class: 'track', cx: 16, cy: 16, r: 13 }], ['circle', { class: 'part', cx: 16, cy: 16, r: 13, pathLength: 1 }],
      ['path', { class: 'cross', d: 'm12.5 12.5 7 7m0-7-7 7' }], ['path', { class: 'tick', pathLength: 1, d: 'm10.500 16.500 4 4 7-8' }]]) {
      const shape = document.createElementNS('http://www.w3.org/2000/svg', tag);
      for (const [name, value] of Object.entries(attributes)) shape.setAttribute(name, value);
      made.append(shape);
    }
    return made;
  }

  /** Brings a file's row up to date with its download. */
  function paint(key) {
    const item = rows.get(key);
    const state = downloads.get(key);
    if (!item) return;
    const label = item.querySelector('.name').textContent;
    const detail = item.querySelector('.detail');
    let end = item.querySelector('.row-action');
    const showsEnd = state && state.phase !== 'failed';
    item.classList.toggle('with-action', !!showsEnd);
    item.classList.toggle('failed', state?.phase === 'failed');
    detail.textContent = state?.text ?? item.about;
    if (!showsEnd) return void end?.remove();
    if (!end) {
      end = document.createElement('button');
      end.append(ring());
      end.addEventListener('click', () => downloads.get(key)?.act());
      item.append(end);
    }
    end.className = `row-action ${state.phase}`;
    end.style.setProperty('--part', state.phase === 'ready' ? 1 : state.part);
    if (state.phase !== 'ready') end.setAttribute('aria-label', `Cancel downloading ${label}`);
    else if (!end.querySelector('.save')) {
      end.setAttribute('aria-label', `Save ${label}`);
      end.append(Object.assign(document.createElement('span'), { className: 'save', textContent: 'Save' }));
    }
  }

  /** The list at the top is for what can't be shown on a row here: uploads, and files of other folders. */
  function placeCards() {
    for (const [key, { card }] of downloads) card.hidden = rows.get(key)?.isConnected ?? false;
    transfers.hidden = [...transfers.children].every(card => card.hidden);
  }

  // Pulling a file to the left downloads it, like tapping it.
  let swipe = null;
  list.addEventListener('pointerdown', event => {
    const item = event.target.closest('li');
    if (!item?.start || event.target.closest('.row-action') || event.button > 0) return;
    swipe?.back.stop();
    const entry = item.firstElementChild;
    const speed = createSpeed();
    const next = { id: event.pointerId, item, x: event.clientX, y: event.clientY, at: 0, going: false, speed };
    next.back = createSpring(() => next.at, x => {
      next.at = x;
      entry.style.transform = x ? `translate3d(${x}px, 0, 0)` : '';
      item.classList.toggle('pulled', x !== 0);
      item.classList.toggle('far', x <= -SWIPE_PX);
    });
    next.move = x => {
      next.back.stop();
      next.at = x;
      entry.style.transform = `translate3d(${x}px, 0, 0)`;
      item.classList.add('pulled');
      item.classList.toggle('far', x <= -SWIPE_PX);
    };
    swipe = next;
  });
  list.addEventListener('pointermove', event => {
    if (swipe?.id !== event.pointerId || swipe.over) return;
    const dx = event.clientX - swipe.x;
    const dy = event.clientY - swipe.y;
    if (!swipe.going) {
      if (Math.hypot(dx, dy) < 10) return;
      if (dx > 0 || Math.abs(dx) < Math.abs(dy) * 1.5) return void (swipe.over = true);
      swipe.going = true;
      swipe.x = event.clientX;
      try { list.setPointerCapture(event.pointerId); } catch {}
    }
    const pull = Math.max(0, swipe.x - event.clientX);
    // Past the point where it counts, it follows less.
    swipe.move(-(pull > SWIPE_PX ? SWIPE_PX + (pull - SWIPE_PX) * 0.35 : pull));
    swipe.speed.add(swipe.at);
  });
  let swiped = false;
  for (const type of ['pointerup', 'pointercancel']) {
    list.addEventListener(type, event => {
      if (swipe?.id !== event.pointerId || !swipe.going) return;
      const { at, item, back, speed } = swipe;
      swipe.going = false;
      swipe.over = true;
      back.to(0, speed.at());
      swiped = true;
      setTimeout(() => { swiped = false; });
      if (type === 'pointerup' && at <= -SWIPE_PX) item.start();
    });
  }
  // A pull that ends on a file isn't a tap on it.
  list.addEventListener('click', event => {
    if (swiped) event.stopImmediatePropagation();
    swiped = false;
  }, true);

  function addRows() {
    if (!place || rendered >= matching.length) return;
    list.append(...matching.slice(rendered, rendered + ROWS).map(entry => itemRow(place, entry)));
    rendered += ROWS;
    placeCards();
  }
  new IntersectionObserver(seen => { if (seen.some(entry => entry.isIntersecting)) addRows(); },
    { root: element, rootMargin: '600px' }).observe(end);

  function say(text) {
    note.textContent = text;
    note.hidden = !text;
  }

  function render() {
    const words = filter.value.trim().toLocaleLowerCase();
    matching = words ? items.filter(entry => entry.n.toLocaleLowerCase().includes(words)) : items;
    rendered = 0;
    list.replaceChildren();
    rows.clear();
    // Names line up: if any picture here is large, every row leaves as much room.
    list.classList.toggle('pictures', can.has('thumb') && matching.some(entry => !entry.d && PICTURED.includes(fileIcon(entry.n))));
    addRows();
    placeCards();
    problem.replaceChildren();
    if (!matching.length) {
      say('');
      if (words) showProblem(problem, `Nothing here matches “${filter.value.trim()}”.`, 'Clear Filter', () => { filter.value = ''; render(); }, 'search');
      else showProblem(problem, 'This folder is empty.', 'Upload a File', () => picker.click(), 'folder');
    } else if (!words && place.total > items.length) say(`Showing the first ${items.length.toLocaleString()} of ${place.total.toLocaleString()} items.`);
    else say('');
  }
  filter.addEventListener('input', render);
  filter.addEventListener('keydown', event => { if (event.key === 'Enter') filter.blur(); });

  /** Where this folder is: each step can be tapped to go back to it. */
  function showPath() {
    path.hidden = !place;
    if (!place) return;
    const steps = [{ name: 'Files', to: null },
      ...[place.folder.name, ...place.path].map((name, depth) => ({ name, to: { folder: place.folder, path: place.path.slice(0, depth) } }))];
    path.replaceChildren(...steps.flatMap((step, index) => {
      if (index === steps.length - 1) {
        const here = document.createElement('span');
        here.textContent = step.name;
        here.setAttribute('aria-current', 'page');
        return [here];
      }
      const link = document.createElement('button');
      link.textContent = step.name;
      link.addEventListener('click', () => show(step.to, 'pop'));
      return [link, icon('chevron')];
    }));
    path.scrollLeft = path.scrollWidth;
  }

  /** Slides the new list in from the side it's on. */
  function slide(motion) {
    list.classList.remove('push', 'pop');
    if (!motion) return;
    list.getBoundingClientRect();
    list.classList.add(motion);
  }

  async function show(next, motion = '') {
    const refresh = next === place && !motion && list.children.length > 0;
    place = next;
    const shown = place;
    upload.hidden = !place;
    back.setAttribute('aria-label', place ? 'Back' : 'Back to control panel');
    element.classList.toggle('deeper', !!place);
    title.textContent = place ? (place.path.at(-1) ?? place.folder.name) : 'Files';
    warning.hidden = !place?.folder.whole;
    showPath();
    let waitingRows = null;
    if (!refresh) {
      say('');
      items = [];
      filter.value = '';
      search.hidden = true;
      list.replaceChildren();
      rows.clear();
      problem.replaceChildren();
      placeCards();
      element.scrollTop = 0;
      // Only a wait long enough to notice gets placeholder rows.
      waitingRows = setTimeout(() => {
        if (place !== shown) return;
        list.replaceChildren(...Array.from({ length: 5 }, () => Object.assign(document.createElement('li'), { className: 'placeholder', ariaHidden: 'true' })));
      }, 200);
    }
    try {
      if (!shown) {
        const { folders, can: abilities } = await request({ t: 'folders' }, ['folders'], ANSWER_MS);
        can = new Set(Array.isArray(abilities) ? abilities : []);
        if (place !== shown) return;
        say('');
        problem.replaceChildren();
        if (!folders.length) showProblem(problem, 'No folders are shared yet. On your Mac, open MacRemote, go to Shared Files and click Share a Folder.', 'Check Again', () => show(null, 'push'), 'folder');
        list.replaceChildren(...folders.map(folder => entryRow({
          label: folder.name, detail: folder.whole ? 'Every file on your Mac' : null, image: folder.whole ? 'warning' : 'folder',
          kind: folder.whole ? 'folder whole' : 'folder', open: true, onTap: () => show({ folder, path: [] }, 'push')
        })));
        warning.hidden = !folders.some(folder => folder.whole);
      } else {
        const { entries, total } = await request({ t: 'list', folder: shown.folder.id, path: shown.path }, ['list'], ANSWER_MS);
        if (place !== shown) return;
        items = entries;
        shown.total = total ?? entries.length;
        search.hidden = entries.length < FILTER_FROM;
        render();
      }
      slide(motion);
    } catch (error) {
      if (place !== shown) return;
      say('');
      list.replaceChildren();
      rows.clear();
      placeCards();
      showProblem(problem, error.message, 'Try Again', () => show(shown, 'push'), 'warning');
    } finally {
      clearTimeout(waitingRows);
    }
  }

  const up = () => show(place.path.length ? { folder: place.folder, path: place.path.slice(0, -1) } : null, 'pop');
  back.addEventListener('click', () => place ? up() : sheet.back());

  done.addEventListener('click', sheet.close);

  // MARK: Transfers

  function transferRow(name, direction) {
    const row = document.createElement('li');
    row.className = 'transfer';
    const label = document.createElement('span');
    label.className = 'name';
    label.textContent = name;
    label.setAttribute('aria-label', `${direction === 'upload' ? 'Uploading' : 'Downloading'} ${name}`);
    const status = document.createElement('span');
    status.className = 'detail';
    const bar = document.createElement('progress');
    bar.max = 1;
    bar.value = 0;
    const action = document.createElement('button');
    action.textContent = 'Cancel';
    row.append(icon(direction), label, bar, status, action);
    transfers.prepend(row);
    const remove = () => {
      row.remove();
      placeCards();
    };
    if (direction === 'upload') placeCards();
    return {
      element: row,
      progress(done, total) {
        bar.value = total ? done / total : 0;
        status.textContent = `${formatSize(done)} of ${formatSize(total)}`;
      },
      wait() { status.textContent = 'Waiting to reconnect. It continues where it stopped.'; },
      /** It's over. Something that went wrong stays until it's dismissed; the rest leaves by itself. */
      end(text, { keep = false, wrong = false } = {}) {
        bar.hidden = true;
        status.textContent = text;
        if (keep) return;
        if (wrong) {
          action.textContent = 'Dismiss';
          action.onclick = remove;
        } else {
          action.remove();
          setTimeout(remove, LEAVE_MS);
        }
      },
      action, remove
    };
  }

  function download(at, entry, key) {
    if (entry.s > MAX_DOWNLOAD) return toast(`Files over ${formatSize(MAX_DOWNLOAD)} are too big to download to the phone`, 'error');
    if (channel?.readyState !== 'open') return toast('Not connected', 'error');
    downloads.get(key)?.card.remove();
    const row = transferRow(entry.n, 'download');
    const state = { phase: 'running', part: 0, text: `0 B of ${formatSize(entry.s)}`, act: () => row.action.click(), card: row.element };
    downloads.set(key, state);
    const tell = change => {
      if (downloads.get(key) !== state) return;
      Object.assign(state, change);
      paint(key);
    };
    tell({});
    placeCards();
    const cancelled = new AbortController();
    let id = 0;
    let blobs = [];
    let parts = [];
    let pending = 0;
    let hash = new Sha256();
    let received = 0;
    let size = entry.s;
    let modified = null;
    let finished = false;

    const startOver = () => {
      blobs = [];
      parts = [];
      pending = received = 0;
      hash = new Sha256();
    };
    const stop = (text, wrong = true) => {
      finished = true;
      incoming.delete(id);
      waiting.delete(id);
      startOver();
      row.end(text, { wrong });
      if (wrong) return tell({ phase: 'failed', text: `${text} Tap to try again.` });
      if (downloads.get(key) === state) downloads.delete(key);
      paint(key);
      placeCards();
    };
    const progressed = () => {
      row.progress(received, size);
      tell({ phase: 'running', part: size ? received / size : 0, text: `${formatSize(received)} of ${formatSize(size)}` });
    };
    row.action.onclick = () => {
      cancelled.abort();
      if (channel?.readyState === 'open') channel.send(JSON.stringify({ t: 'cancel', id }));
      stop('Cancelled', false);
    };
    const transfer = {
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
        progressed();
      },
      finish(message) {
        if (finished) return;
        if (message.t === 'error') return stop(message.error);
        incoming.delete(id);
        const file = new File([...blobs, ...parts], entry.n, { type: 'application/octet-stream' });
        if (file.size !== message.size || hash.hex() !== message.sha256) {
          return stop('The file was damaged on the way. Try again.');
        }
        finished = true;
        parts = blobs = [];
        row.end(`${formatSize(file.size)} · ready`, { keep: true });
        row.action.textContent = 'Save';
        row.action.onclick = () => save(file);
        tell({ phase: 'ready', part: 1, text: `${formatSize(file.size)} · ready to save` });
      },
      /** The connection went away: carry on from here when it's back. */
      async fail(text) {
        if (finished) return;
        incoming.delete(id);
        if (!can.has('resume')) return stop(`${text}.`);
        row.wait();
        tell({ phase: 'waiting', text: 'Continues when you’re connected' });
        if (await nextChannel(cancelled.signal)) begin();
        else if (!finished) stop(`${text}.`);
      }
    };
    function begin() {
      id = nextId++;
      incoming.set(id, transfer);
      const from = modified === null ? 0 : received;
      reply(id, ['file']).then(message => {
        // The Mac starts over if the file has changed meanwhile.
        if ((message.from ?? 0) !== received) startOver();
        size = message.size;
        modified = message.m ?? null;
        progressed();
      }, error => { if (incoming.has(id)) stop(error.message); });
      channel.send(JSON.stringify({
        t: 'get', id, folder: at.folder.id, path: [...at.path, entry.n], ...(from && { from, size, m: modified })
      }));
    }
    begin();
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
    const row = transferRow(file.name, 'upload');
    const cancelled = new AbortController();
    const { signal } = cancelled;
    // Names this upload, so the Mac can find what it already has after a lost connection.
    const token = randomNonce();
    let id = 0;
    let replace = false;
    let finishing = false;
    row.action.onclick = () => {
      cancelled.abort();
      if (id && channel?.readyState === 'open') channel.send(JSON.stringify({ t: 'cancel', id, token }));
      else if (id) abandoned.push(token);
      row.end('Cancelled');
    };
    const put = () => {
      id = nextId;
      return request({ t: 'put', folder: at.folder.id, path: at.path, name: file.name, size: file.size, replace, token }, ['ready', 'exists']);
    };

    /** Sends the file, or what's left of it. Throws LOST when the connection goes. */
    async function attempt() {
      let answer = await put();
      if (answer.t === 'exists') {
        if (signal.aborted) return;
        if (finishing) throw new Error('The connection dropped just as this finished. Check the folder on your Mac.');
        replace = await ask({
          title: `Replace “${file.name}”?`, detail: 'Your Mac already has a file with this name in this folder. Replacing it can’t be undone here.',
          confirm: 'Replace', cancel: 'Keep the Mac’s File', danger: true
        });
        if (signal.aborted) return;
        if (!replace) return row.end('Kept the Mac’s file');
        answer = await put();
        if (answer.t !== 'ready') throw new Error('The Mac refused to replace it');
      }
      const have = answer.have ?? 0;
      const hash = new Sha256();
      const sending = channel;
      sending.bufferedAmountLowThreshold = HIGH_WATER / 4;
      for (let offset = 0; offset < file.size;) {
        if (signal.aborted) return;
        if (channel !== sending || sending.readyState !== 'open') throw new Error(LOST);
        if (sending.bufferedAmount > HIGH_WATER) {
          // Also wake on close: a dropped connection never drains, and this upload would block every later one.
          await new Promise(resolve => {
            sending.addEventListener('bufferedamountlow', resolve, { once: true });
            sending.addEventListener('close', resolve, { once: true });
          });
          continue;
        }
        // What the Mac already has is only read again here, so the checksum covers the whole file.
        const end = Math.min(file.size, offset + CHUNK, offset < have ? have : Infinity);
        const piece = await file.slice(offset, end).arrayBuffer();
        hash.update(piece);
        if (offset >= have) {
          if (sending.readyState !== 'open') throw new Error(LOST);
          sending.send(withId(id, piece));
        }
        offset = end;
        row.progress(Math.max(offset, have), file.size);
      }
      if (signal.aborted) return;
      if (sending.readyState !== 'open') throw new Error(LOST);
      const saved = reply(id, ['saved', 'exists']);
      finishing = true;
      sending.send(JSON.stringify({ t: 'end', id, sha256: hash.hex() }));
      const result = await saved;
      if (result.t !== 'saved') throw new Error('A file with that name appeared meanwhile. Try again.');
      row.end(`Saved on your Mac · ${formatSize(file.size)}`);
      if (place === at && sheet.isOpen) show(at);
    }

    for (;;) {
      try {
        return await attempt();
      } catch (error) {
        if (signal.aborted) return;
        if (error.message !== LOST || !can.has('resume')) return row.end(error.message, { wrong: true });
        row.wait();
        if (!await nextChannel(signal)) return signal.aborted || row.end(LOST, { wrong: true });
      }
    }
  }

  function failAll(text) {
    for (const download of [...incoming.values()]) download.fail(text);
    for (const waiter of waiting.values()) {
      clearTimeout(waiter.timer);
      waiter.reject(new Error(text));
    }
    waiting.clear();
  }

  return {
    open() {
      sheet.open();
      show(place);
    },
    attach(next) {
      channel = next;
      channel.binaryType = 'arraybuffer';
      channel.addEventListener('message', onMessage);
      channel.addEventListener('close', () => { if (channel === next) failAll(LOST); });
      const ready = () => {
        for (const token of abandoned.splice(0)) next.send(JSON.stringify({ t: 'cancel', id: nextId++, token }));
        for (const resume of [...resuming]) resume(next);
        if (sheet.isOpen) show(place);
      };
      if (channel.readyState === 'open') ready();
      else channel.addEventListener('open', ready, { once: true });
    },
    detach() {
      if (!channel) return;
      channel.removeEventListener('message', onMessage);
      channel = null;
      failAll(LOST);
    },
    close: sheet.close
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
