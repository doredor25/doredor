// Sesli odalar için bağlantı sunucuları (STUN/TURN).
// Mobil hatlarda kişiler doğrudan bağlanamadığında ses, TURN (aktarma) sunucusu üzerinden geçer.
// Gizli değişkenler (Supabase > Edge Functions > Secrets), ikisi de metered.ca panelinden:
//   METERED_APP      isteğe bağlı, varsayılan "doredor" (doredor.metered.live)
//   METERED_API_KEY  TURN kimlik bilgisi API anahtarı
// Tanımlı değilse yalnızca ücretsiz STUN döner; aynı ağdaki/çoğu ev internetindeki kişiler yine bağlanır.
import { createClient } from "npm:@supabase/supabase-js@2";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const APP = Deno.env.get("METERED_APP") || "doredor";   // doredor.metered.live
const KEY = Deno.env.get("METERED_API_KEY") ?? "";
const STUN = [{ urls: ["stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302"] }];
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};
let cache: { at: number; servers: unknown[] } | null = null;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data } = await db.auth.getUser(jwt);
  if (!data?.user) return new Response(JSON.stringify({ error: "Giriş gerekli" }), { status: 401, headers: { ...CORS, "Content-Type": "application/json" } });
  let servers: unknown[] = STUN;
  if (APP && KEY) {
    if (cache && Date.now() - cache.at < 30 * 60 * 1000) servers = cache.servers;
    else {
      try {
        const r = await fetch(`https://${APP}.metered.live/api/v1/turn/credentials?apiKey=${encodeURIComponent(KEY)}`);
        const list = await r.json();
        if (Array.isArray(list) && list.length) { servers = [...STUN, ...list]; cache = { at: Date.now(), servers }; }
      } catch (e) { console.error("TURN alınamadı", e); }
    }
  }
  return new Response(JSON.stringify({ iceServers: servers, turn: servers.length > 1 }), { headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "no-store" } });
});
