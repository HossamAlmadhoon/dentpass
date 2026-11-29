// DentPass service worker:
// 1. Keeps the app's files on the phone, so opening it again is fast and works on a weak signal.
// 2. Shows phone notifications and opens the app when one is tapped.

// Replaced with the commit by the build, so each release gets a fresh cache and old ones are removed.
const BUILD = '__BUILD__';
const CACHE = 'dentpass-' + BUILD;
const SCOPE = self.registration.scope;

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) =>
  event.waitUntil(
    caches
      .keys()
      .then((keys) => Promise.all(keys.filter((k) => k.startsWith('dentpass-') && k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim()),
  ),
);

// Files that never change at the same address: the app code (its name carries a fingerprint),
// Flutter's drawing engine and fonts on Google's servers, our fonts and icons.
function neverChanges(url) {
  if (url.hostname === 'www.gstatic.com' && url.pathname.startsWith('/flutter-canvaskit/')) return true;
  if (url.hostname === 'fonts.gstatic.com') return true;
  if (!url.href.startsWith(SCOPE)) return false;
  const path = url.href.slice(SCOPE.length);
  return /^main\.dart\.[0-9a-f]{8,}\.(js|mjs|wasm)$/.test(path) || /^assets\/google_fonts\//.test(path) ||
    /^icons\//.test(path) || path === 'favicon.png';
}

async function fromCacheFirst(request) {
  const cache = await caches.open(CACHE);
  const hit = await cache.match(request);
  if (hit) return hit;
  const response = await fetch(request);
  if (response.ok || response.type === 'opaque') cache.put(request, response.clone());
  return response;
}

// Everything else of ours: the newest copy when online, the saved one when the signal is bad.
async function fromNetworkFirst(request) {
  const cache = await caches.open(CACHE);
  try {
    const response = await Promise.race([
      fetch(request),
      new Promise((_, reject) => setTimeout(() => reject(new Error('slow')), 5000)),
    ]);
    if (response.ok) cache.put(request, response.clone());
    return response;
  } catch (e) {
    const hit = await cache.match(request);
    if (hit) return hit;
    return fetch(request);
  }
}

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;
  const url = new URL(request.url);
  if (neverChanges(url)) {
    event.respondWith(fromCacheFirst(request));
  } else if (url.href.startsWith(SCOPE) && !url.pathname.endsWith('push-sw.js')) {
    event.respondWith(fromNetworkFirst(request));
  }
  // Anything else (the database, maps, photos) goes straight to the network as usual.
});

self.addEventListener('push', (event) => {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch (_) {
    data = { title: 'DentPass', body: event.data ? event.data.text() : '' };
  }
  event.waitUntil(
    self.registration.showNotification(data.title || 'DentPass', {
      body: data.body || '',
      icon: 'icons/Icon-192.png',
      badge: 'icons/Icon-192.png',
      tag: data.tag,
      data: { url: data.url || './' },
    }),
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const url = (event.notification.data && event.notification.data.url) || './';
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((windows) => {
      for (const w of windows) {
        if ('focus' in w) return w.focus();
      }
      return self.clients.openWindow(url);
    }),
  );
});
