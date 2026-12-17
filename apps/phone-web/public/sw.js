// Keeps a copy of the page so the Home Screen app opens without a network and can say what's wrong.
// Network first: a fresh copy always wins, so updates arrive as before; the saved copy is only a fallback, used
// when there's no network or the page itself takes more than a few seconds. A page opened from the saved copy gets
// all its other files from there too, so two versions never mix.

const CACHE = 'macremote-shell';
const PAGE_TIMEOUT_MS = 4000;
/** Open pages that came from the saved copy. */
const fromCache = new Set();
const SHELL = [
  '/', '/viewer.css', '/pages.css', '/viewer.js', '/input.js', '/identity.js', '/relay.js', '/scan.js', '/files.js', '/screens.js',
  '/sheet.js', '/motion.js', '/quality.js', '/mac.js', '/levels.js', '/desktops.js', '/view.js', '/watch.js', '/actions.js', '/later.js', '/bell.js', '/curtain.js', '/sound.js', '/sound-worklet.js', '/macs.js', '/sha256.js', '/lock.js', '/manifest.webmanifest', '/icons/icon-192.png', '/icons/apple-touch-icon.png'
];

self.addEventListener('install', event => {
  event.waitUntil(caches.open(CACHE).then(cache => cache.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', event => {
  event.waitUntil(self.clients.claim());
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
  event.respondWith((async () => {
    const saved = async () => await caches.match(event.request, { ignoreSearch: true })
      ?? (opening ? await caches.match('/') : undefined);
    if (!opening && fromCache.has(event.clientId)) {
      const copy = await saved();
      if (copy) return copy;
    }
    try {
      const response = await fetch(event.request, opening ? { signal: AbortSignal.timeout(PAGE_TIMEOUT_MS) } : undefined);
      if (response.ok) {
        const copy = response.clone();
        caches.open(CACHE).then(cache => cache.put(url.pathname === '/index.html' ? '/' : event.request, copy)).catch(() => {});
      }
      return response;
    } catch (error) {
      const copy = await saved();
      if (!copy) throw error;
      if (opening && event.resultingClientId) fromCache.add(event.resultingClientId);
      return copy;
    }
  })());
});
