// Ağ öncelikli: bağlantı varsa güncel dosyayı getirir; ağ yoksa önbelleğe düşer.
const CACHE_NAME = "doredor-v10";

self.addEventListener("install", event => {
  event.waitUntil(self.skipWaiting());
});

self.addEventListener("activate", event => {
  event.waitUntil(
    caches.keys()
      .then(keys => Promise.all(
        keys.filter(key => key !== CACHE_NAME).map(key => caches.delete(key))
      ))
      .then(() => self.clients.claim())
  );
});

self.addEventListener("fetch", event => {
  const request = event.request;
  if (request.method !== "GET" || request.headers.has("range")) return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;

  // API yanıtlarını ve büyük medya dosyalarını önbelleğe alma.
  if (/\/(?:rest\/v1|auth\/v1|storage\/v1|realtime\/v1|functions\/v1)(?:\/|$)/i.test(url.pathname)) return;
  if (/\.(?:mp3|m4a|aac|wav|wave|ogg|oga|flac|mp4|m4v|webm|mov|m3u8|mpd)$/i.test(url.pathname)) return;
  if (request.destination === "audio" || request.destination === "video") return;

  event.respondWith((async () => {
    try {
      const response = await fetch(request);
      if (response && response.ok && response.type === "basic") {
        const copy = response.clone();
        event.waitUntil(
          caches.open(CACHE_NAME).then(cache => cache.put(request, copy)).catch(() => {})
        );
      }
      return response;
    } catch (error) {
      const cached = await caches.match(request);
      if (cached) return cached;

      // Yalnızca sayfa gezinmelerinde ana sayfaya geri dön.
      if (request.mode === "navigate") {
        const home = await caches.match("./index.html");
        if (home) return home;
      }
      return new Response("Çevrimdışısınız ve bu içerik önbellekte bulunmuyor.", {
        status: 503,
        statusText: "Service Unavailable",
        headers: { "Content-Type": "text/plain; charset=utf-8" }
      });
    }
  })());
});