// Deligo DEV server-only push worker. No request-supplied target, message, or URL.
// Deploy with JWT verification OFF: a high-entropy private wake header is mandatory.
// Firebase service account and Supabase service key exist only in server environment.
type Claim = { id: string; claim_key: string };
type Target = { fid: string; role: "rider" | "driver"; language: number };
type Outcome = "sent" | "retry" | "failed" | "invalid" | "expired";
type Account = { project_id: string; client_email: string; private_key: string };
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const encoder = new TextEncoder();
const authUrl = "https://oauth2.googleapis.com/token";
const scope = "https://www.googleapis.com/auth/firebase.messaging";
let cached: { value: string; expires: number } | undefined;

function equalSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
function response(status: number, data: Record<string, unknown>) {
  return new Response(JSON.stringify(data), { status, headers: { "Content-Type": "application/json", "Cache-Control": "no-store" } });
}
function b64url(bytes: Uint8Array): string {
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
function parseAccount(raw: string | undefined): Account {
  if (!raw) throw new Error("firebase_config_missing");
  const a = JSON.parse(raw);
  if (a.type !== "service_account" || typeof a.project_id !== "string" ||
      !/^[a-z0-9][a-z0-9-]{3,62}$/.test(a.project_id) ||
      typeof a.client_email !== "string" || !a.client_email.endsWith(".gserviceaccount.com") ||
      typeof a.private_key !== "string" || !a.private_key.includes("BEGIN PRIVATE KEY")) {
    throw new Error("firebase_config_invalid");
  }
  return { project_id: a.project_id, client_email: a.client_email, private_key: a.private_key };
}
async function oauth(a: Account): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.expires > now + 90) return cached.value;
  const header = b64url(encoder.encode(JSON.stringify({ alg: "RS256", typ: "JWT" })));
  const claims = b64url(encoder.encode(JSON.stringify({
    iss: a.client_email, scope, aud: authUrl, iat: now, exp: now + 3600,
  })));
  const unsigned = header + "." + claims;
  const pem = a.private_key.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const key = await crypto.subtle.importKey("pkcs8", Uint8Array.from(atob(pem), c => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const signature = b64url(new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, encoder.encode(unsigned))));
  const r = await fetch(authUrl, {
    method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: unsigned + "." + signature }),
    signal: AbortSignal.timeout(10000),
  });
  if (!r.ok) throw new Error("oauth_failed");
  const json = await r.json();
  if (typeof json.access_token !== "string" || typeof json.expires_in !== "number") throw new Error("oauth_invalid");
  cached = { value: json.access_token, expires: now + Math.min(json.expires_in, 3600) };
  return cached.value;
}
function backend() {
  const url = Deno.env.get("SUPABASE_URL");
  // Hosted functions inject the legacy service-role JWT. New secret keys
  // also work as apikey; don't send sb_secret_* as an Authorization JWT.
  let key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!key) {
    try {
      const keys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}");
      key = keys.default;
    } catch { /* fail closed */ }
  }
  if (!url || !key || new URL(url).protocol !== "https:") throw new Error("supabase_config_missing");
  const headers: Record<string, string> = { apikey: key, "Content-Type": "application/json" };
  if (!key.startsWith("sb_secret_")) headers.Authorization = "Bearer " + key;
  return async (fn: string, params: Record<string, unknown>): Promise<unknown> => {
    const r = await fetch(url.replace(/\/$/, "") + "/rest/v1/rpc/" + fn, {
      method: "POST", headers, body: JSON.stringify(params), signal: AbortSignal.timeout(8000),
    });
    if (!r.ok) throw new Error("rpc_failed");
    return r.json();
  };
}
function validTarget(value: unknown): value is Target {
  if (!value || typeof value !== "object") return false;
  const t = value as Target;
  return typeof t.fid === "string" && t.fid.length >= 10 && t.fid.length <= 256 &&
    (t.role === "driver" || t.role === "rider") && Number.isInteger(t.language) && t.language >= 0 && t.language <= 2;
}
export function buildMessage(t: Target, deliveryId: string) {
  if (!validTarget(t) || !uuid.test(deliveryId)) throw new Error("invalid_target");
  const title = t.role === "driver" ? "Deligo Driver" : "Deligo";
  // Never put account info, ride ID, coordinates, price, name, phone, or
  // event details in a lock-screen notification. Supabase inbox is authoritative.
  const body = [
    "لديك تحديث جديد. افتح التطبيق للاطلاع.",
    "Vous avez une nouvelle mise à jour. Ouvrez l’application.",
    "You have a new update. Open the app to view it.",
  ][t.language];
  return { message: {
    fid: t.fid,
    notification: { title, body }, android: { priority: "high",
      ttl: "300s",
      restricted_package_name: t.role === "driver" ? "com.deligo.deligo_driver" : "dz.deligo.deligo_rider",
      notification: { tag: "deligo-" + deliveryId, sound: "default" },
    },
  }};
}
export function classify(status: number, payload: unknown): Outcome {
  if (status >= 200 && status < 300) return "sent";
  const details = (payload as { error?: { details?: unknown[] } } | null)?.error?.details;
  if (Array.isArray(details) && details.some(d =>
    typeof d === "object" && d !== null && (d as { errorCode?: string }).errorCode === "UNREGISTERED")) return "invalid";
  if ([401, 403, 408, 429].includes(status) || status >= 500) return "retry";
  return "failed";
}
async function send(a: Account, token: string, t: Target, id: string): Promise<Outcome> {
  try {
    const r = await fetch("https://fcm.googleapis.com/v1/projects/" + a.project_id + "/messages:send", {
      method: "POST", headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" },
      body: JSON.stringify(buildMessage(t, id)), signal: AbortSignal.timeout(8000),
    });
    if (r.ok) return "sent";
    if (r.status === 401) cached = undefined;
    let json: unknown = null;
    try { json = await r.json(); } catch { /* do not log payload */ }
    return classify(r.status, json);
  } catch { return "retry"; }
}

export async function handler(req: Request): Promise<Response> {
  if (req.method !== "POST") return response(405, { ok: false });
  const expected = Deno.env.get("DELIGO_PUSH_WAKE_SECRET") || "";
  if (expected.length < 48 || !equalSecret(req.headers.get("x-deligo-push-secret") || "", expected)) {
    return response(401, { ok: false });
  }
  // Body intentionally ignored: caller cannot choose recipient, text, or event.
  try {
    const rpc = backend();
    const account = parseAccount(Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON"));
    // Check Firebase authorization before claiming so a setup failure leaves queue pending.
    const token = await oauth(account);
    const result = await rpc("deligo_claim_test_push", {});
    if (!Array.isArray(result) || result.length > 5) throw new Error("claim_invalid");
    const counts = { sent: 0, retry: 0, failed: 0, invalid: 0, expired: 0, unconfirmed: 0 };
    for (const raw of result) {
      const c = raw as Claim;
      if (!c || !uuid.test(c.id) || !uuid.test(c.claim_key)) continue;
      let outcome: Outcome;
      try {
        const target = await rpc("deligo_validate_test_push", { p_id: c.id, p_claim: c.claim_key });
        outcome = validTarget(target) ? await send(account, token, target, c.id) : "expired";
      } catch { outcome = "retry"; }
      try {
        const done = await rpc("deligo_finish_test_push", { p_id: c.id, p_claim: c.claim_key, p_result: outcome });
        if (done === "finished") counts[outcome]++;
        else counts.unconfirmed++;
      } catch { counts.unconfirmed++; /* lease will recover */ }
    }
    // Counts only, never IDs, keys, tokens, request content or raw errors.
    return response(200, { ok: true, ...counts });
  } catch { return response(503, { ok: false, code: "push_worker_unavailable" }); }
}
Deno.serve(handler);

