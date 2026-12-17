// Bağlantı önizlemesi: mesaj ve yorumlardaki bağlantının başlık, açıklama ve görselini getirir.
// Yalnızca giriş yapmış kullanıcılar çağırabilir. Sonuçlar doredor_link_cache tablosunda 3 gün saklanır.
// Güvenlik: yalnızca http/https, 80/443 portları; yerel ağ, özel IP ve meta veri adresleri engellenir;
// yönlendirmeler tek tek yeniden denetlenir; en fazla 512 KB okunur, 6 sn zaman aşımı.
import { createClient } from "npm:@supabase/supabase-js@2";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const J = (x: unknown, status = 200) =>
  new Response(JSON.stringify(x), { status, headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "no-store" } });
const TTL_OK = 3 * 864e5, TTL_BAD = 36e5, MAX = 512 * 1024, UA = "Mozilla/5.0 (compatible; DoredorBot/1.0; +https://doredor25.github.io/doredor/)";
const rate = new Map<string, number[]>();

function privIPv4(ip: string) {
  const p = ip.split(".").map(Number);
  if (p.length !== 4 || p.some((n) => !(n >= 0 && n <= 255))) return true;
  const [a, b] = p;
  return a === 0 || a === 10 || a === 127 || (a === 100 && b >= 64 && b <= 127) || (a === 169 && b === 254) ||
    (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168) || (a === 192 && b === 0) || (a === 198 && (b === 18 || b === 19)) || a >= 224;
}
function privIPv6(ip: string) {
  const x = ip.toLowerCase().replace(/^\[|\]$/g, "");
  if (x === "::" || x === "::1") return true;
  const m = x.match(/::ffff:(\d+\.\d+\.\d+\.\d+)$/);
  if (m) return privIPv4(m[1]);
  return /^(fc|fd|fe8|fe9|fea|feb|ff)/.test(x) || x.startsWith("64:ff9b") || x.startsWith("2001:db8");
}
async function safeUrl(raw: string): Promise<URL | null> {
  let u: URL;
  try { u = new URL(raw); } catch { return null; }
  if (!/^https?:$/.test(u.protocol) || u.username || u.password) return null;
  if (u.port && u.port !== "80" && u.port !== "443") return null;
  const h = u.hostname.toLowerCase().replace(/\.$/, "");
  if (!h.includes(".") || /(^|\.)(localhost|local|internal|intranet|lan|home|corp|supabase\.co|supabase\.in)$/.test(h)) return null;
  if (/^\d+\.\d+\.\d+\.\d+$/.test(h)) return privIPv4(h) ? null : u;
  if (h.includes(":") || h.startsWith("[")) return privIPv6(h) ? null : u;
  if (/^[0-9.]+$/.test(h) || /^0x/i.test(h)) return null;
  try {
    const [a4, a6] = await Promise.all([
      Deno.resolveDns(h, "A").catch(() => [] as string[]),
      Deno.resolveDns(h, "AAAA").catch(() => [] as string[]),
    ]);
    if (!a4.length && !a6.length) return null;
    if (a4.some(privIPv4) || a6.some(privIPv6)) return null;
  } catch { /* DNS çözümü yoksa ad denetimiyle yetin */ }
  return u;
}
const ENT: Record<string, string> = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " " };
const dec = (s: string) =>
  s.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (m, e) => {
    if (e[0] === "#") { const n = e[1] === "x" || e[1] === "X" ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10); return n > 0 && n < 0x10ffff ? String.fromCodePoint(n) : ""; }
    return ENT[e.toLowerCase()] ?? m;
  }).replace(/\s+/g, " ").trim();
function meta(html: string) {
  const out: Record<string, string> = {};
  for (const m of html.matchAll(/<meta\b[^>]*>/gi)) {
    const t = m[0];
    const k = (t.match(/\b(?:property|name|itemprop)\s*=\s*["']?([^"'\s>]+)/i) || [])[1]?.toLowerCase();
    const v = (t.match(/\bcontent\s*=\s*"([^"]*)"/i) || t.match(/\bcontent\s*=\s*'([^']*)'/i) || [])[1];
    if (k && v != null && !(k in out)) out[k] = dec(v);
  }
  const title = (html.match(/<title[^>]*>([\s\S]*?)<\/title>/i) || [])[1];
  if (title) out["_title"] = dec(title);
  const icon = (html.match(/<link\b[^>]*rel\s*=\s*["'][^"']*icon[^"']*["'][^>]*>/i) || [])[0];
  if (icon) { const h = (icon.match(/\bhref\s*=\s*["']([^"']+)["']/i) || [])[1]; if (h) out["_icon"] = dec(h); }
  return out;
}
async function get(u: URL, accept: string): Promise<{ url: URL; res: Response } | null> {
  let cur = u;
  for (let i = 0; i < 4; i++) {
    const res = await fetch(cur, { redirect: "manual", signal: AbortSignal.timeout(6000), headers: { "User-Agent": UA, Accept: accept, "Accept-Language": "tr,en;q=0.8" } });
    if (res.status >= 300 && res.status < 400) {
      const loc = res.headers.get("location"); await res.body?.cancel();
      if (!loc) return null;
      const nx = await safeUrl(new URL(loc, cur).toString()); if (!nx) return null; cur = nx; continue;
    }
    return { url: cur, res };
  }
  return null;
}
async function readText(res: Response) {
  const ct = res.headers.get("content-type") || "";
  const reader = res.body?.getReader(); if (!reader) return "";
  const chunks: Uint8Array[] = []; let n = 0;
  while (n < MAX) {
    const { value, done } = await reader.read(); if (done) break;
    chunks.push(value); n += value.length;
    if (n > 4096 && new TextDecoder("latin1").decode(value).toLowerCase().includes("</head>")) break;
  }
  reader.cancel().catch(() => {});
  const buf = new Uint8Array(n); let o = 0; for (const c of chunks) { buf.set(c, o); o += c.length; }
  let cs = (ct.match(/charset=([\w-]+)/i) || [])[1];
  if (!cs) cs = (new TextDecoder("latin1").decode(buf.slice(0, 4096)).match(/<meta[^>]+charset=["']?([\w-]+)/i) || [])[1];
  try { return new TextDecoder((cs || "utf-8").toLowerCase()).decode(buf); } catch { return new TextDecoder().decode(buf); }
}
const abs = (v: string | undefined, base: URL) => { if (!v) return null; try { const x = new URL(v, base); return x.protocol === "https:" || x.protocol === "http:" ? x.toString().replace(/^http:/, "https:") : null; } catch { return null; } };
const cut = (s: string | undefined, n: number) => (s ? (s.length > n ? s.slice(0, n - 1).trimEnd() + "…" : s) : null);

async function oembed(u: URL) {
  const h = u.hostname.replace(/^www\.|^m\.|^music\./, "");
  let ep = "";
  if (h === "youtube.com" || h === "youtu.be") ep = "https://www.youtube.com/oembed?format=json&url=";
  else if (h === "open.spotify.com") ep = "https://open.spotify.com/oembed?url=";
  else if (h === "soundcloud.com") ep = "https://soundcloud.com/oembed?format=json&url=";
  if (!ep) return null;
  try {
    const r = await fetch(ep + encodeURIComponent(u.toString()), { signal: AbortSignal.timeout(5000), headers: { "User-Agent": UA } });
    if (!r.ok) return null;
    const j = await r.json();
    return { title: cut(j.title, 160), desc: j.author_name ? cut(String(j.author_name), 200) : null, image: abs(j.thumbnail_url, u), site: j.provider_name || h };
  } catch { return null; }
}
async function build(u: URL) {
  const o = await oembed(u);
  if (o && o.title) return o;
  const g = await get(u, "text/html,application/xhtml+xml;q=0.9,*/*;q=0.5");
  if (!g || !g.res.ok) { await g?.res.body?.cancel(); return null; }
  const ct = g.res.headers.get("content-type") || "";
  if (/^image\//i.test(ct)) { await g.res.body?.cancel(); return { title: null, desc: null, image: g.url.toString().replace(/^http:/, "https:"), site: g.url.hostname }; }
  if (!/html|xml/i.test(ct)) { await g.res.body?.cancel(); return null; }
  const m = meta(await readText(g.res));
  const title = m["og:title"] || m["twitter:title"] || m["_title"];
  if (!title) return null;
  return {
    title: cut(title, 160),
    desc: cut(m["og:description"] || m["twitter:description"] || m["description"], 220),
    image: abs(m["og:image:secure_url"] || m["og:image"] || m["twitter:image"] || m["twitter:image:src"], g.url),
    site: cut(m["og:site_name"] || g.url.hostname.replace(/^www\./, ""), 60),
    icon: abs(m["_icon"] || "/favicon.ico", g.url),
  };
}
async function sha(s: string) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  if (req.method !== "POST") return J({ error: "POST gerekli" }, 405);
  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data } = await db.auth.getUser(jwt);
  const uid = data?.user?.id;
  if (!uid) return J({ error: "Giriş gerekli" }, 401);
  let raw = "";
  try { raw = String((await req.json())?.url || "").trim(); } catch { /* boş */ }
  if (!raw || raw.length > 2000) return J({ error: "Geçersiz bağlantı" }, 400);
  const key = await sha(raw);
  const { data: c } = await db.from("doredor_link_cache").select("data, ok, fetched_at").eq("h", key).maybeSingle();
  if (c && Date.now() - Date.parse(c.fetched_at) < (c.ok ? TTL_OK : TTL_BAD)) return J(c.ok ? c.data : { none: true });
  const now = Date.now(), L = (rate.get(uid) || []).filter((t) => now - t < 6e5);
  if (L.length >= 60) return J({ error: "Çok fazla istek" }, 429);
  L.push(now); rate.set(uid, L);
  const u = await safeUrl(raw);
  let out: Record<string, unknown> | null = null;
  if (u) { try { out = await build(u); } catch (e) { console.warn("önizleme alınamadı", u.hostname, String(e).slice(0, 120)); } }
  const ok = !!out;
  await db.from("doredor_link_cache").upsert({ h: key, url: raw.slice(0, 2000), data: out, ok, fetched_at: new Date().toISOString() });
  return J(ok ? { ...out, url: raw } : { none: true });
});
