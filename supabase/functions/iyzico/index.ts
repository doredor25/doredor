// Doredor x iyzico ödeme fonksiyonu.
//
// POST (JSON, kullanıcı oturumuyla)  -> sipariş oluşturur, iyzico ödeme sayfası adresini döner.
// POST ?cb=boost|premium|order (iyzico)    -> ödemeyi iyzico'dan doğrular, siparişi aktif eder, siteye geri yönlendirir.
//
// Gerekli gizli değişkenler (Supabase > Edge Functions > Secrets):
//   IYZICO_API_KEY, IYZICO_SECRET_KEY
//   IYZICO_BASE_URL  (test: https://sandbox-api.iyzipay.com, canlı: https://api.iyzipay.com)
import { createClient } from "npm:@supabase/supabase-js@2";

const SB_URL = Deno.env.get("SUPABASE_URL")!;
const SB_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const IYZ_KEY = Deno.env.get("IYZICO_API_KEY") ?? "";
const IYZ_SECRET = Deno.env.get("IYZICO_SECRET_KEY") ?? "";
const IYZ_BASE = (Deno.env.get("IYZICO_BASE_URL") ?? "https://sandbox-api.iyzipay.com").replace(/\/$/, "");

const db = createClient(SB_URL, SB_KEY, { auth: { persistSession: false } });

const PLANS: Record<string, { label: string; price: number }> = {
  day: { label: "Günlük Boost (24 saat)", price: 100 },
  week: { label: "Haftalık Boost (7 gün)", price: 550 },
  month: { label: "Aylık Boost (30 gün)", price: 1500 },
};
const PREMIUM = { label: "Reklamsız Doredor (tek seferlik)", price: 400 };
// "order": jeton paketleri ve 30 günlük paketler (premium, 6/10 kişilik oda). Ürün ve fiyat doredor_catalog tablosundan gelir.
const TABLE = { boost: "doredor_boosts", premium: "doredor_premium_orders", order: "doredor_orders" } as const;
type Kind = keyof typeof TABLE;

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const money = (n: number) => n.toFixed(2);

async function hmacHex(secret: string, msg: string) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(msg));
  return [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// iyzico IYZWSv2 imzalı istek.
async function iyzico(path: string, body: Record<string, unknown>) {
  const rnd = `${Date.now()}${crypto.getRandomValues(new Uint32Array(1))[0]}`;
  const payload = JSON.stringify(body);
  const signature = await hmacHex(IYZ_SECRET, rnd + path + payload);
  const auth = btoa(`apiKey:${IYZ_KEY}&randomKey:${rnd}&signature:${signature}`);
  const r = await fetch(IYZ_BASE + path, {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json", Authorization: `IYZWSv2 ${auth}`, "x-iyzi-rnd": rnd },
    body: payload,
  });
  return await r.json();
}

const clean = (v: unknown, max: number) => String(v ?? "").replace(/[\u0000-\u001f]/g, " ").trim().slice(0, max);

async function start(req: Request) {
  if (!IYZ_KEY || !IYZ_SECRET) return json({ error: "Ödeme sistemi henüz yapılandırılmadı." }, 503);

  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: auth } = await db.auth.getUser(jwt);
  const user = auth?.user;
  if (!user) return json({ error: "Ödeme için giriş yapmalısın." }, 401);

  let b: Record<string, any>;
  try { b = await req.json(); } catch { return json({ error: "Geçersiz istek." }, 400); }
  const kind = b.type as Kind;
  if (!(kind in TABLE)) return json({ error: "Geçersiz ürün." }, 400);
  if (b.consent !== true) return json({ error: "Sözleşmeleri onaylaman gerekiyor." }, 400);

  const buyer = {
    name: clean(b.buyer?.name, 50), surname: clean(b.buyer?.surname, 50),
    city: clean(b.buyer?.city, 50), address: clean(b.buyer?.address, 200),
  };
  if (!buyer.name || !buyer.surname || !buyer.city || buyer.address.length < 5) return json({ error: "Fatura bilgilerini eksiksiz doldur." }, 400);

  // Ödeme sonrası dönülecek adres, isteği yapan sitenin kendi adresi olmalı.
  let returnUrl: URL;
  try { returnUrl = new URL(String(b.return_url)); } catch { return json({ error: "Geçersiz dönüş adresi." }, 400); }
  const origin = req.headers.get("Origin");
  if ((origin && returnUrl.origin !== origin) || !/^https?:$/.test(returnUrl.protocol)) return json({ error: "Geçersiz dönüş adresi." }, 400);
  returnUrl.search = ""; returnUrl.hash = "";

  let item: { label: string; price: number }, row: Record<string, unknown>;
  if (kind === "boost") {
    item = PLANS[b.plan];
    if (!item) return json({ error: "Geçersiz paket." }, 400);
    const { data: track } = await db.from("doredor_tracks").select("id,user_id,title").eq("id", b.track_id).maybeSingle();
    if (!track || track.user_id !== user.id) return json({ error: "Yalnızca kendi şarkını boostlayabilirsin." }, 403);
    item = { ...item, label: `${item.label} - ${String(track.title).slice(0, 60)}` };
    await db.from("doredor_boosts").update({ status: "cancelled" }).eq("track_id", track.id).eq("status", "pending");
    row = { track_id: track.id, user_id: user.id, plan: b.plan };
  } else if (kind === "order") {
    const { data: c } = await db.from("doredor_catalog").select("id,label,price_try").eq("id", String(b.item ?? "")).maybeSingle();
    if (!c) return json({ error: "Geçersiz paket." }, 400);
    item = { label: c.label, price: c.price_try };
    await db.from("doredor_orders").update({ status: "cancelled" }).eq("user_id", user.id).eq("item", c.id).eq("status", "pending");
    row = { user_id: user.id, item: c.id, price_try: c.price_try };
  } else {
    item = PREMIUM;
    const { data: paid } = await db.from("doredor_premium_orders").select("id").eq("user_id", user.id).eq("status", "paid").limit(1);
    if (paid?.length) return json({ error: "Reklamsız paket zaten aktif." }, 409);
    await db.from("doredor_premium_orders").update({ status: "cancelled" }).eq("user_id", user.id).eq("status", "pending");
    row = { user_id: user.id };
  }

  const { data: order, error } = await db.from(TABLE[kind])
    .insert({ ...row, return_url: returnUrl.toString(), buyer: { ...buyer, email: user.email } })
    .select("id,price_try").single();
  if (error || !order) return json({ error: "Sipariş oluşturulamadı." }, 500);
  if (order.price_try !== item.price) return json({ error: "Fiyat doğrulanamadı." }, 500);

  const ip = (req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim() || "85.34.78.112";
  const price = money(order.price_try);
  const res = await iyzico("/payment/iyzipos/checkoutform/initialize/auth/ecom", {
    locale: "tr",
    conversationId: order.id,
    price,
    paidPrice: price,
    currency: "TRY",
    basketId: order.id,
    paymentGroup: "PRODUCT",
    callbackUrl: `${SB_URL}/functions/v1/iyzico?cb=${kind}`,
    enabledInstallments: [1],
    buyer: {
      id: user.id, name: buyer.name, surname: buyer.surname, email: user.email,
      identityNumber: "11111111111", registrationAddress: buyer.address, ip, city: buyer.city, country: "Turkey",
    },
    billingAddress: { contactName: `${buyer.name} ${buyer.surname}`, city: buyer.city, country: "Turkey", address: buyer.address },
    basketItems: [{ id: order.id, name: item.label, category1: "Dijital Hizmet", itemType: "VIRTUAL", price }],
  });

  if (res?.status !== "success" || !res.paymentPageUrl) {
    await db.from(TABLE[kind]).update({ status: "cancelled" }).eq("id", order.id);
    console.error("iyzico initialize", res?.errorCode, res?.errorMessage);
    return json({ error: res?.errorMessage || "Ödeme başlatılamadı." }, 502);
  }
  await db.from(TABLE[kind]).update({ payment_token: res.token }).eq("id", order.id);
  return json({ url: res.paymentPageUrl });
}

async function callback(req: Request, kind: Kind) {
  const form = await req.formData().catch(() => null);
  const token = String(form?.get("token") ?? "");
  const { data: order } = token
    ? await db.from(TABLE[kind]).select("id,status,price_try,return_url").eq("payment_token", token).maybeSingle()
    : { data: null };
  if (!order) {
    return new Response("<!doctype html><meta charset=utf-8><p>Ödeme sonucu doğrulanamadı. Lütfen Doredor'a geri dönün.</p>",
      { status: 400, headers: { "Content-Type": "text/html; charset=utf-8" } });
  }
  const back = (ok: boolean) => {
    const u = new URL(order.return_url);
    u.searchParams.set("odeme", ok ? "basarili" : "basarisiz");
    u.searchParams.set("tur", kind);
    return Response.redirect(u.toString(), 303);
  };
  if (order.status !== "pending") return back(order.status === "active" || order.status === "paid");

  const res = await iyzico("/payment/iyzipos/checkoutform/auth/ecom/detail", { locale: "tr", conversationId: order.id, token });
  const ok = res?.status === "success" && res.paymentStatus === "SUCCESS" && res.basketId === order.id &&
    res.currency === "TRY" && Math.abs(Number(res.paidPrice) - order.price_try) < 0.01;

  if (!ok) {
    console.error("iyzico payment failed", order.id, res?.paymentStatus, res?.errorCode, res?.errorMessage);
    await db.from(TABLE[kind]).update({ status: "cancelled" }).eq("id", order.id).eq("status", "pending");
    return back(false);
  }
  const fn = kind === "boost" ? "doredor_activate_boost" : kind === "order" ? "doredor_fulfill_order" : "doredor_mark_premium_paid";
  const { error } = await db.rpc(fn, { p_id: order.id, p_ref: String(res.paymentId ?? "") });
  if (error) console.error("activate", order.id, error.message);
  return back(!error);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const cb = new URL(req.url).searchParams.get("cb");
    if (cb) return cb in TABLE ? await callback(req, cb as Kind) : json({ error: "Geçersiz istek." }, 400);
    return await start(req);
  } catch (e) {
    console.error(e);
    return json({ error: "Beklenmeyen bir hata oluştu." }, 500);
  }
});
