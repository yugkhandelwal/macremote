// Keeps a copy of the page so the Home Screen app opens without a network and can say what's wrong.
// Network first: a fresh copy always wins, so updates arrive as before; the saved copy is only a fallback.

const CACHE = 'macremote-shell';
const SHELL = [
  '/', '/viewer.css', '/viewer.js', '/input.js', '/identity.js', '/relay.js', '/scan.js', '/files.js', '/screens.js',
  '/sha256.js', '/lock.js', '/manifest.webmanifest', '/icons/icon-192.png', '/icons/apple-touch-icon.png'
];

self.addEventListener('install', event => {
  event.waitUntil(caches.open(CACHE).then(cache => cache.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', event => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  if (event.request.method !== 'GET' || url.origin !== location.origin) return;
  if (url.pathname.startsWith('/ws/') || url.pathname === '/version') return;
  event.respondWith((async () => {
    try {
      const response = await fetch(event.request);
      if (response.ok) {
        const copy = response.clone();
        caches.open(CACHE).then(cache => cache.put(url.pathname === '/index.html' ? '/' : event.request, copy));
      }
      return response;
    } catch (error) {
      const saved = await caches.match(event.request, { ignoreSearch: true })
        ?? (event.request.mode === 'navigate' ? await caches.match('/') : undefined);
      if (saved) return saved;
      throw error;
    }
  })());
});
