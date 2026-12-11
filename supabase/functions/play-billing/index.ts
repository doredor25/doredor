// Doredor x Google Play satın alma doğrulaması.
//
// POST (JSON, kullanıcı oturumuyla) {token, product, track_id?}
//   -> satın almayı Google Play Developer API'den doğrular, jetonu/paketi/boostu yükler, ürünü tüketir.
//
// Gerekli gizli değişken (Supabase > Edge Functions > Secrets):
//   GOOGLE_PLAY_SA_JSON  — Play Console'a "Finansal veriler / siparişleri yönet" izniyle eklenmiş
//                          Google Cloud hizmet hesabının JSON anahtarının tamamı.
//   PLAY_PACKAGE         — (isteğe bağlı) varsayılan com.doredor.app
import { createClient } from "npm:@supabase/supabase-js@2";

const SB_URL = Deno.env.get("SUPABASE_URL")!;
const SB_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SA_RAW = Deno.env.get("GOOGLE_PLAY_SA_JSON") ?? "";
const PKG = Deno.env.get("PLAY_PACKAGE") ?? "com.doredor.app";
const db = createClient(SB_URL, SB_KEY, { auth: { persistSession: false } });

const PRODUCTS = new Set(["c100", "c250", "c600", "c1500", "premium", "room6", "room10", "boost_day", "boost_week", "boost_month"]);

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const b64url = (b: ArrayBuffer | Uint8Array | string) => {
  const bytes = typeof b === "string" ? new TextEncoder().encode(b) : new Uint8Array(b as ArrayBuffer);
  let s = ""; for (const x of bytes) s += String.fromCharCode(x);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

let cached: { token: string; exp: number } | null = null;
async function googleToken(): Promise<string> {
  if (cached && cached.exp > Date.now() + 60_000) return cached.token;
  const sa = JSON.parse(SA_RAW);
  const now = Math.floor(Date.now() / 1000);
  const head = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = b64url(JSON.stringify({
    iss: sa.client_email, scope: "https://www.googleapis.com/auth/androidpublisher",
    aud: "https://oauth2.googleapis.com/token", iat: now, exp: now + 3600,
  }));
  const pem = String(sa.private_key).replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${head}.${claim}`));
  const r = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: `${head}.${claim}.${b64url(sig)}` }),
  });
  const t = await r.json();
  if (!t.access_token) throw new Error("google auth: " + (t.error_description ?? t.error ?? r.status));
  cached = { token: t.access_token, exp: Date.now() + (t.expires_in ?? 3600) * 1000 };
  return cached.token;
}

const API = (product: string, token: string) =>
  `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(PKG)}/purchases/products/${encodeURIComponent(product)}/tokens/${encodeURIComponent(token)}`;

async function handle(req: Request) {
  if (!SA_RAW) return json({ error: "Google Play ödemeleri henüz yapılandırılmadı." }, 503);
  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: auth } = await db.auth.getUser(jwt);
  const user = auth?.user;
  if (!user) return json({ error: "Giriş yapmalısın." }, 401);

  let b: Record<string, any>;
  try { b = await req.json(); } catch { return json({ error: "Geçersiz istek." }, 400); }
  const token = String(b.token ?? ""), product = String(b.product ?? "");
  if (!token || token.length > 4096 || !PRODUCTS.has(product)) return json({ error: "Geçersiz satın alma." }, 400);
  const isBoost = product.startsWith("boost_");
  const track = isBoost ? String(b.track_id ?? "") : null;
  if (isBoost && !/^[0-9a-f-]{36}$/i.test(track!)) return json({ error: "Boost için şarkı seçilmeli." }, 400);

  const gt = await googleToken();
  const r = await fetch(API(product, token), { headers: { Authorization: `Bearer ${gt}` } });
  if (r.status === 404 || r.status === 400) return json({ error: "Satın alma bulunamadı." }, 400);
  if (!r.ok) { console.error("play get", r.status, await r.text()); return json({ error: "Google Play'e ulaşılamadı, sonra tekrar denenecek." }, 502); }
  const p = await r.json();

  // purchaseState: 0 satın alındı, 1 iptal, 2 beklemede
  if (p.purchaseState === 2) return json({ status: "pending" });
  if (p.purchaseState !== 0) return json({ error: "Ödeme tamamlanmadı." }, 400);
  if (p.obfuscatedExternalAccountId && p.obfuscatedExternalAccountId !== user.id)
    return json({ error: "Bu satın alma başka bir hesaba ait." }, 403);

  const { data, error } = await db.rpc("doredor_play_fulfill", {
    p_token: token, p_user: user.id, p_product: product, p_order: String(p.orderId ?? ""), p_track: track,
  });
  if (error) { console.error("fulfill", error.message); return json({ error: "Satın alma yüklenemedi." }, 409); }

  // Tüketilmemişse tüket (aynı paket yeniden alınabilsin). Uygulama da ayrıca tüketir; ikisi de güvenli.
  if (p.consumptionState === 0) {
    const c = await fetch(API(product, token) + ":consume", { method: "POST", headers: { Authorization: `Bearer ${gt}` } });
    if (!c.ok) console.error("consume", c.status, await c.text());
  }
  return json({ status: data === "dup" ? "already" : "ok", product });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try { return await handle(req); } catch (e) { console.error(e); return json({ error: "Beklenmeyen bir hata oluştu." }, 500); }
});
