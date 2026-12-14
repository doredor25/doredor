// Ağ öncelikli: bağlantı varsa güncel dosyayı getirir; ağ yoksa önbelleğe düşer.
const CACHE_NAME = "doredor-v61";
// Çevrimdışı dinleme kayıtları ayrı bir önbellekte durur; sürüm değişince silinmez.
const KEEP = ["dr-offline-v1", "dr-media-v1"];
// Sessiz medya önbelleği: dinlenen şarkılar ve görülen kapak/profil resimleri telefonda tutulur,
// tekrar açılınca sunucudan değil buradan gelir (daha hızlı, veri trafiği daha az). Kullanıcı bir şey fark etmez.
const MEDIA = "dr-media-v1";
const MAX_AUDIO = 60, MAX_IMG = 400, MAX_AUDIO_BYTES = 15 * 1024 * 1024;
const isStore = u => /\.supabase\.co$/i.test(u.hostname) && /\/storage\/v1\/(?:object|render\/image)\/public\//.test(u.pathname);
const isAudio = (u, r) => r.destination === "audio" || /\.(?:mp3|m4a|aac|wav|ogg|oga|opus|flac)$/i.test(u.pathname);
const isImg = (u, r) => r.destination === "image" || /\.(?:jpe?g|png|webp|gif|avif)$/i.test(u.pathname);
const keyOf = u => u.origin + u.pathname;
async function trim(kind, max) {
  try {
    const c = await caches.open(MEDIA), keys = (await c.keys()).filter(k => (kind === "a") === /\.(?:mp3|m4a|aac|wav|ogg|oga|opus|flac)$/i.test(new URL(k.url).pathname));
    for (let i = 0; i < keys.length - max; i++) await c.delete(keys[i]);
  } catch (e) {}
}
// Önbellekteki tam dosyadan istenen bayt aralığını (Range) üretir; ses oynatıcıları ileri sararken bunu ister.
async function ranged(res, req) {
  const blob = await res.blob(), type = res.headers.get("Content-Type") || blob.type || "application/octet-stream";
  const m = /bytes=(\d*)-(\d*)/.exec(req.headers.get("range") || "");
  if (!m) return new Response(blob, { status: 200, headers: { "Content-Type": type, "Content-Length": String(blob.size), "Accept-Ranges": "bytes" } });
  let a = m[1] === "" ? Math.max(0, blob.size - (+m[2] || 0)) : +m[1], b = m[2] === "" || m[1] === "" ? blob.size - 1 : Math.min(+m[2], blob.size - 1);
  if (a >= blob.size || a > b) return new Response(null, { status: 416, headers: { "Content-Range": "bytes */" + blob.size } });
  const part = blob.slice(a, b + 1);
  return new Response(part, { status: 206, headers: { "Content-Type": type, "Content-Length": String(part.size), "Content-Range": "bytes " + a + "-" + b + "/" + blob.size, "Accept-Ranges": "bytes" } });
}
async function media(event, url, req, audio) {
  const key = keyOf(url);
  const hit = (await caches.match(key, { cacheName: "dr-offline-v1" }).catch(() => null)) || (await caches.match(key, { cacheName: MEDIA }).catch(() => null)) || (await caches.match(req.url, { cacheName: "dr-offline-v1" }).catch(() => null));
  if (hit) return audio ? ranged(hit, req) : hit;
  // Önbellekte yoksa: ortadan başlayan bir aralık isteği (ileri sarma) doğrudan ağa gider.
  const m = /bytes=(\d*)-/.exec(req.headers.get("range") || "");
  if (m && +m[1] > 0) return fetch(req);
  try {
    const net = await fetch(new Request(req.url, { mode: "cors", credentials: "omit" }));
    if (!net.ok || net.status !== 200) return net.ok ? net : fetch(req);
    const len = +net.headers.get("Content-Length") || 0;
    if (audio && len > MAX_AUDIO_BYTES) return net;
    // Dosya akarak çalmaya başlar; aynı anda kopyası arka planda telefona yazılır (tek indirme).
    const copy = net.clone();
    event.waitUntil(caches.open(MEDIA).then(c => c.put(key, copy)).then(() => trim(audio ? "a" : "i", audio ? MAX_AUDIO : MAX_IMG)).catch(() => {}));
    if (!audio) return net;
    const h = new Headers(net.headers); h.set("Accept-Ranges", "bytes");
    return new Response(net.body, { status: 200, headers: h });
  } catch (e) {
    return fetch(req);
  }
}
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
  if (request.method !== "GET") return;
  const url = new URL(request.url);
  // Supabase'deki herkese açık şarkı ve resimler: önce telefondaki kopya. Klipler (video) ağdan akar.
  if (isStore(url) && !/\.(?:mp4|m4v|mov|webm)$/i.test(url.pathname) && request.destination !== "video") {
    const a = isAudio(url, request), i = !a && isImg(url, request);
    if (a || i) { event.respondWith(media(event, url, request, a)); return; }
  }
  if (request.headers.has("range")) return;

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
