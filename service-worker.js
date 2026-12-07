const CACHE_NAME = 'doredor-v31';
const APP_SHELL = [
  './',
  './index.html',
  './style.css',
  './app.js',
  './manifest.json',
  './tracks.json',
  './404.html',
  './gizlilik.html',
  './kullanim-sartlari.html',
  './ai-telif.html',
  './icon-192.png',
  './icon-512.png',
  './icon-maskable-512.png'
];
const API_PATH = /\/(?:rest\/v1|auth\/v1|storage\/v1|realtime\/v1|functions\/v1)(?:\/|$)/i;
const MEDIA_PATH = /\.(?:mp3|m4a|aac|wav|wave|ogg|oga|flac|mp4|m4v|webm|mov|m3u8|mpd)$/i;

self.addEventListener('install', event => {
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then(cache => cache.addAll(APP_SHELL))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', event => {
  event.waitUntil(
    caches.keys()
      .then(keys => Promise.all(
        keys.filter(key => key !== CACHE_NAME).map(key => caches.delete(key))
      ))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', event => {
  const request = event.request;
  if (request.method !== 'GET') return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  if (API_PATH.test(url.pathname)) return;
  if (MEDIA_PATH.test(url.pathname)) return;
  if (request.destination === 'audio' || request.destination === 'video') return;

  event.respondWith(
    fetch(request).then(response => {
      if (response.ok && response.type === 'basic') {
        const contentType = response.headers.get('content-type') || '';
        if (!/^(?:audio|video)\//i.test(contentType)) {
          const copy = response.clone();
          caches.open(CACHE_NAME).then(cache => cache.put(request, copy));
        }
      }
      return response;
    }).catch(() =>
      caches.match(request).then(cached => cached || caches.match('./index.html'))
    )
  );
});
