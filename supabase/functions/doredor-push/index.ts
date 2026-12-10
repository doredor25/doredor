// Doredor anlık telefon bildirimi (Firebase Cloud Messaging, HTTP v1).
//
// Veritabanında yeni bir bildirim oluşunca tetikleyici bu fonksiyonu { id } ile çağırır.
// Fonksiyon, bildirimin sahibinin kayıtlı telefonlarına FCM üzerinden "veri mesajı" gönderir;
// telefondaki uygulama bildirimi kendisi gösterir.
//
// Gerekli gizli değişken (Supabase > Edge Functions > Secrets):
//   FCM_SERVICE_ACCOUNT  Firebase > Proje ayarları > Hizmet hesapları > "Yeni özel anahtar oluştur"
//                        ile indirilen JSON dosyasının tamamı.
// Yoksa fonksiyon hiçbir şey göndermez; telefonlar 15 dakikalık yedek kontrolle bildirim almaya devam eder.
//
// Güvenlik: Çağrı, veritabanındaki özel ayardaki gizli değerle (x-push-secret) doğrulanır.

const SB_URL = Deno.env.get("SUPABASE_URL")!;
const SB_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SA_RAW = Deno.env.get("FCM_SERVICE_ACCOUNT") ?? "";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

async function rpc(fn: string, args: Record<string, unknown>) {
  const r = await fetch(`${SB_URL}/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: { apikey: SB_KEY, Authorization: `Bearer ${SB_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify(args),
  });
  if (!r.ok) throw new Error(`${fn}: ${r.status} ${await r.text()}`);
  return r.status === 204 ? null : r.json();
}

// ---- Google OAuth erişim anahtarı (hizmet hesabıyla, RS256 JWT) ----
type SA = { client_email: string; private_key: string; project_id: string; token_uri?: string };
let cached: { token: string; exp: number } | null = null;

const b64url = (b: ArrayBuffer | Uint8Array | string) => {
  const bytes = typeof b === "string" ? new TextEncoder().encode(b) : new Uint8Array(b as ArrayBuffer);
  let s = "";
  for (const x of bytes) s += String.fromCharCode(x);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

async function accessToken(sa: SA) {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.exp - 60 > now) return cached.token;
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: sa.token_uri ?? "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claims}`));
  const jwt = `${header}.${claims}.${b64url(sig)}`;
  const r = await fetch(sa.token_uri ?? "https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: jwt }),
  });
  if (!r.ok) throw new Error(`Google erişim anahtarı alınamadı: ${r.status} ${await r.text()}`);
  const j = await r.json();
  cached = { token: j.access_token, exp: now + (j.expires_in ?? 3600) };
  return cached.token;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST bekleniyor" }, 405);
  let id: number;
  try { id = Number((await req.json()).id); } catch { return json({ error: "Geçersiz istek" }, 400); }
  if (!Number.isFinite(id)) return json({ error: "Geçersiz istek" }, 400);

  // Bildirim bilgisi, hedef telefonlar ve beklenen gizli değer tek sorguda (yalnızca sunucu anahtarıyla erişilir).
  const t = await rpc("doredor_push_targets", { p_id: id }) as {
    secret: string;
    n: { type: string; actor: string; actor_name: string; body: string | null; track_id: string | null; track_title: string | null } | null;
    devices: { id: string; token: string }[];
  };
  if (!t || req.headers.get("x-push-secret") !== t.secret) return json({ error: "Yetkisiz" }, 401);
  if (!t.n || !t.devices?.length) return json({ sent: 0 });
  if (!SA_RAW) return json({ sent: 0, skipped: "FCM_SERVICE_ACCOUNT ayarlı değil" });

  let sa: SA;
  try { sa = JSON.parse(SA_RAW); } catch { return json({ error: "FCM_SERVICE_ACCOUNT geçerli bir JSON değil" }, 500); }
  const token = await accessToken(sa);

  // Veri mesajı: telefondaki uygulama metni ve dokununca açılacak yeri kendisi belirler.
  const data: Record<string, string> = {
    id: String(id),
    type: t.n.type,
    actor: t.n.actor ?? "",
    actor_name: t.n.actor_name ?? "",
    body: t.n.body ?? "",
    track_id: t.n.track_id ?? "",
    track_title: t.n.track_title ?? "",
  };

  let sent = 0;
  for (const d of t.devices) {
    const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      body: JSON.stringify({ message: { token: d.token, data, android: { priority: "high", ttl: "86400s" } } }),
    });
    if (r.ok) {
      sent++;
      await rpc("doredor_push_done", { p_device: d.id, p_id: id, p_ok: true });
    } else {
      const txt = await r.text();
      // Uygulama kaldırıldıysa ya da jeton geçersizse jetonu sil; yedek kontrol çalışmaya devam eder.
      const dead = r.status === 404 || /UNREGISTERED|INVALID_ARGUMENT/.test(txt);
      await rpc("doredor_push_done", { p_device: d.id, p_id: id, p_ok: false, p_drop: dead });
      console.warn("FCM gönderilemedi", r.status, txt.slice(0, 300));
    }
  }
  return json({ sent });
});
