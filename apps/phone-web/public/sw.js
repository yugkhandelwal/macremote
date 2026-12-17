// Keeps a copy of the page on the phone, so the app opens at once on any network, or none.
// The copy always answers first. Every opening also asks the relay for its version; when that's a new one, the whole
// copy is renewed in one go, so two versions never mix, and the page is told it can reload.

const COPY = 'macremote-copy-';
/** The copy in use, and the one before it for pages still open on it. */
const KEPT = 2;
const SHELL = [
  '/', '/viewer.css', '/pages.css', '/viewer.js', '/input.js', '/identity.js', '/relay.js', '/scan.js', '/files.js', '/screens.js',
  '/sheet.js', '/motion.js', '/quality.js', '/mac.js', '/levels.js', '/desktops.js', '/view.js', '/watch.js', '/actions.js', '/later.js', '/bell.js', '/curtain.js', '/extend.js', '/sound.js', '/sound-worklet.js', '/macs.js', '/sha256.js', '/lock.js', '/manifest.webmanifest', '/icons/icon-192.png', '/icons/apple-touch-icon.png'
];

const WHOLE = '/whole';
/** The whole saved copies, newest first. Their names carry the time and the version. Each is marked at the end, so one
    that was interrupted doesn't count. */
async function copies() {
  const whole = [];
  for (const name of (await caches.keys()).filter(key => key.startsWith(COPY)).sort().reverse()) {
    if (await (await caches.open(name)).match(WHOLE)) whole.push(name);
  }
  return whole;
}
const versionOf = name => name.slice(COPY.length).split('.').slice(1).join('.');

async function deployed() {
  const reply = await fetch('/version', { cache: 'no-store' });
  if (!reply.ok) throw new Error('No version');
  return (await reply.json()).version;
}

const tagOf = reply => reply.headers.get('etag')?.replace(/^W\//, '');
/** True when every file in a copy is still what the relay serves. Unchanged files aren't sent again. */
async function isCurrent(copy) {
  const same = await Promise.all(SHELL.map(async path => {
    const reply = await fetch(path, { cache: 'no-cache' });
    if (!reply.ok) throw new Error(`No ${path}`);
    return tagOf(reply) === tagOf(await copy.match(path));
  }));
  return same.every(Boolean);
}

/** Just after a deployment, the relay can name the new version while some of its files are still the old ones. So a copy
    is compared once more when the deployment has had time to settle. */
const SETTLED_MS = 60000;
const CHECKED = '/checked';
async function needsRenewing(name, version) {
  if (!name || versionOf(name) !== version) return true;
  const copy = await caches.open(name);
  if (Date.now() - Number(name.slice(COPY.length).split('.')[0]) < SETTLED_MS || await copy.match(CHECKED)) return false;
  if (!await isCurrent(copy)) return true;
  await copy.put(CHECKED, new Response());
  return false;
}

/** Saves a complete copy if the relay has another version. Returns true if it did. */
async function renew() {
  const version = await deployed();
  const [newest] = await copies();
  if (!await needsRenewing(newest, version)) return false;
  const name = `${COPY}${Date.now()}.${version}`;
  const copy = await caches.open(name);
  const save = async path => {
    const reply = await fetch(path, { cache: 'no-cache' });
    if (!reply.ok) throw new Error(`No ${path}`);
    await copy.put(path, reply);
  };
  try {
    await Promise.all(SHELL.map(save));
    // Changed meanwhile: some files may be newer than others. The next check starts over.
    if (await deployed() !== version || !await isCurrent(copy)) throw new Error('Changed');
    await copy.put(WHOLE, new Response());
  } catch (error) {
    await caches.delete(name);
    throw error;
  }
  const kept = (await copies()).slice(0, KEPT);
  for (const old of await caches.keys()) if (!kept.includes(old)) await caches.delete(old);
  return !!newest;
}

/** Which copy each open page came from: it gets the rest of its files from there too. */
const openedFrom = new Map();
let renewing = null;
function check() {
  return renewing ??= renew().then(async updated => {
    if (updated) for (const page of await self.clients.matchAll({ type: 'window' })) page.postMessage('updated');
  }).catch(() => {}).finally(() => { renewing = null; });
}

self.addEventListener('install', event => {
  event.waitUntil(renew().then(() => self.skipWaiting()));
});

self.addEventListener('activate', event => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('message', event => {
  if (event.data === 'check') event.waitUntil(check());
});

// Tell Me When: the Mac sends these itself, encrypted for this phone.
self.addEventListener('push', event => {
  let message = {};
  try { message = event.data.json(); } catch {}
  event.waitUntil(self.registration.showNotification(message.title ?? 'MacRemote', {
    body: message.body ?? 'Something changed on your Mac.', tag: 'watch', icon: '/icons/icon-192.png'
  }));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true })
    .then(pages => pages[0]?.focus() ?? self.clients.openWindow('/')));
});

self.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  if (event.request.method !== 'GET' || url.origin !== location.origin) return;
  if (url.pathname.startsWith('/ws/') || url.pathname === '/version') return;
  const opening = event.request.mode === 'navigate';
  if (opening) event.waitUntil(check());
  event.respondWith((async () => {
    let name = openedFrom.get(event.clientId);
    if (opening || !name) [name] = await copies();
    if (!name) return fetch(event.request);
    if (opening && event.resultingClientId) openedFrom.set(event.resultingClientId, name);
    const saved = await (await caches.open(name)).match(opening ? '/' : event.request, { ignoreSearch: true });
    return saved ?? fetch(event.request);
  })());
});
