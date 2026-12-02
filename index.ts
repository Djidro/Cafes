// Twilio inbound SMS webhook: records STOP / START replies.
// Secrets: TWILIO_AUTH_TOKEN, SMS_WEBHOOK_URL (the exact public URL of this function)
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const xml = (s = "") => new Response(`<?xml version="1.0" encoding="UTF-8"?><Response>${s}</Response>`, { headers: { "Content-Type": "text/xml" } });

async function validSignature(req: Request, params: URLSearchParams) {
  const sig = req.headers.get("x-twilio-signature") ?? "";
  const keys = [...params.keys()].sort();
  const data = Deno.env.get("SMS_WEBHOOK_URL")! + keys.map((k) => k + params.get(k)).join("");
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(Deno.env.get("TWILIO_AUTH_TOKEN")!), { name: "HMAC", hash: "SHA-1" }, false, ["sign"]);
  const mac = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(data)));
  return btoa(String.fromCharCode(...mac)) === sig;
}

Deno.serve(async (req) => {
  const params = new URLSearchParams(await req.text());
  if (!(await validSignature(req, params))) return new Response("forbidden", { status: 403 });
  const word = (params.get("Body") ?? "").trim().toUpperCase();
  const last9 = (params.get("From") ?? "").replace(/\D/g, "").slice(-9);
  if (!last9) return xml();
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  if (["STOP", "STOPALL", "UNSUBSCRIBE", "CANCEL", "END", "QUIT"].includes(word))
    await db.from("customers").update({ unsubscribed: true }).like("phone", `%${last9}`);
  else if (["START", "YES", "UNSTOP"].includes(word))
    await db.from("customers").update({ unsubscribed: false }).like("phone", `%${last9}`);
  return xml();
});
