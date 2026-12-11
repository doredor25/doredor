// Ağ öncelikli: bağlantı varsa güncel dosyayı getirir; ağ yoksa önbelleğe düşer.
const CACHE_NAME = "doredor-v49";
// Çevrimdışı dinleme kayıtları ayrı bir önbellekte durur; sürüm değişince silinmez.
const KEEP = ["dr-offline-v1"];
const SHELL = ["./", "./index.html", "./logo.png", "./icon-192.png", "./manifest.webmanifest"];

self.addEventListener("install", event => {
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then(cache => Promise.all(SHELL.map(u => cache.add(new Request(u, { cache: "reload" })).catch(() => {}))))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener("activate", event => {
  event.waitUntil(
    caches.keys()
      .then(keys => Promise.all(
        keys.filter(key => key !== CACHE_NAME && !KEEP.includes(key)).map(key => caches.delete(key))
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
      const cached = await caches.match(request, { ignoreSearch: request.mode === "navigate" });
      if (cached) return cached;

      // Yalnızca sayfa gezinmelerinde ana sayfaya geri dön.
      if (request.mode === "navigate") {
        const cache = await caches.open(CACHE_NAME);
        const home = (await cache.match("./", { ignoreSearch: true })) || (await cache.match("./index.html", { ignoreSearch: true }));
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
// Bildirime dokununca açık sekmeyi öne getir ya da siteyi aç.
self.addEventListener("notificationclick", event => {
  event.notification.close();
  const target = new URL((event.notification.data && event.notification.data.url) || "./?n=1", self.registration.scope).href;
  event.waitUntil((async () => {
    const all = await clients.matchAll({ type: "window", includeUncontrolled: true });
    for (const c of all) {
      if (c.url.startsWith(self.registration.scope)) {
        await c.focus();
        if ("navigate" in c) return c.navigate(target);
        return;
      }
    }
    return clients.openWindow(target);
  })());
});
