// Deligo DEV: server-side route quote + idempotent test ride persistence.
// Keep Verify JWT enabled. We independently authenticate the actual user below.
// The Geoapify server key remains in Edge Function Secrets, not the rider app.
import { createClient } from "npm:@supabase/supabase-js@2.112.3";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type, x-retry-count, traceparent, tracestate, baggage",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};

function reply(status: number, body: unknown) {
  return new Response(JSON.stringify(body), { status, headers: cors });
}

function envKey(bundle: string, legacy: string) {
  const raw = Deno.env.get(bundle);
  if (raw) {
    try {
      const value = JSON.parse(raw).default;
      if (typeof value === "string" && value.length > 0) return value;
    } catch {
      // Allow fallback to the platform-injected legacy key.
    }
  }
  return Deno.env.get(legacy) ?? "";
}

const uuidV4 = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const outputColumns = "id,status,is_test,distance_m,duration_s,fare_dzd,currency,created_at";
const lookupColumns = "id,status,is_test,distance_m,duration_s,fare_dzd,currency,created_at,pickup_lat,pickup_lon,destination_lat,destination_lon";

function pointValid(lat: unknown, lon: unknown) {
  // Coarse Algerian test-area bounding rectangle, not a national border check.
  return typeof lat === "number" && Number.isFinite(lat) && lat >= 18 && lat <= 38 &&
    typeof lon === "number" && Number.isFinite(lon) && lon >= -9 && lon <= 13;
}

function straightLineKm(a: number, b: number, c: number, d: number) {
  const rad = Math.PI / 180;
  const v = Math.sin((c - a) * rad / 2) ** 2 +
    Math.cos(a * rad) * Math.cos(c * rad) * Math.sin((d - b) * rad / 2) ** 2;
  return 6371 * 2 * Math.asin(Math.sqrt(Math.max(0, Math.min(1, v))));
}

type RidePoints = {
  pickup_lat: number;
  pickup_lon: number;
  destination_lat: number;
  destination_lon: number;
};
type StoredRide = {
  id: string;
  status: string;
  is_test: boolean;
  distance_m: number;
  duration_s: number;
  fare_dzd: number;
  currency: string;
  created_at: string;
};
function samePoints(row: RidePoints, p: RidePoints) {
  return row.pickup_lat === p.pickup_lat && row.pickup_lon === p.pickup_lon &&
    row.destination_lat === p.destination_lat && row.destination_lon === p.destination_lon;
}

function publicOrder(row: StoredRide) {
  return {
    id: row.id, status: row.status, is_test: row.is_test,
    distance_m: row.distance_m, duration_s: row.duration_s,
    fare_dzd: row.fare_dzd, currency: row.currency, created_at: row.created_at,
  };
}

Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (request.method !== "POST") return reply(405, { error: "method_not_allowed" });

  const authHeader = request.headers.get("Authorization") ?? "";
  const match = /^Bearer ([^\s]+)$/i.exec(authHeader);
  // An API key alone is not a user session; reject it even if the gateway allows it.
  if (!match || match[1].split(".").length !== 3) return reply(401, { error: "sign_in_required" });

  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const publicKey = envKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
  const adminKey = envKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
  const routingKey = Deno.env.get("GEOAPIFY_ROUTING_KEY") ?? "";
  if (!url || !publicKey || !adminKey || !routingKey) {
    return reply(503, { error: "server_not_configured" });
  }

  try {
    const options = { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } };
    const authClient = createClient(url, publicKey, options);
    const { data: auth, error: authError } = await authClient.auth.getUser(match[1]);
    if (authError || !auth?.user?.id || !auth.user.email_confirmed_at) {
      return reply(401, { error: "sign_in_required" });
    }
    const riderId = auth.user.id;

    let payload;
    try {
      const raw = await request.text();
      if (raw.length > 4096) return reply(413, { error: "invalid_request" });
      payload = JSON.parse(raw);
    } catch {
      return reply(400, { error: "invalid_request" });
    }
    if (!payload || typeof payload !== "object" || Array.isArray(payload) ||
        typeof payload.client_request_id !== "string" || !uuidV4.test(payload.client_request_id) ||
        !pointValid(payload.pickup_lat, payload.pickup_lon) ||
        !pointValid(payload.destination_lat, payload.destination_lon)) {
      return reply(400, { error: "invalid_request" });
    }

    const directKm = straightLineKm(payload.pickup_lat, payload.pickup_lon, payload.destination_lat, payload.destination_lon);
    if (directKm < 0.02 || directKm > 500) return reply(400, { error: "invalid_request" });

    // Use a separate privileged client. Never forward the user's bearer token
    // to this client or expose it, the admin key, or the provider key in output.
    const admin = createClient(url, adminKey, options);
    const { data: permission, error: permissionError } = await admin
      .from("ride_test_access").select("rider_id")
      .eq("rider_id", riderId).eq("enabled", true).maybeSingle();
    if (permissionError) return reply(503, { error: "database_error" });
    if (!permission) return reply(403, { error: "test_account_not_allowed" });

    const existingQuery = () => admin.from("ride_requests").select(lookupColumns)
      .eq("rider_id", riderId).eq("client_request_id", payload.client_request_id).maybeSingle();

    const { data: existing, error: lookupError } = await existingQuery();
    if (lookupError) return reply(503, { error: "database_error" });
    if (existing) {
      if (!samePoints(existing, payload)) return reply(409, { error: "request_conflict" });
      return reply(200, { ride: publicOrder(existing) });
    }

    const { data: allowed, error: quotaError } = await admin.rpc("deligo_reserve_test_ride_attempt", { p_rider_id: riderId });
    if (quotaError) return reply(503, { error: "database_error" });
    if (allowed !== true) return reply(429, { error: "test_limit_reached" });

    // All route metrics and fares come from the server. Ignore any client price.
    const routingUrl = new URL("https://api.geoapify.com/v1/routing");
    routingUrl.search = new URLSearchParams({
      waypoints: `${payload.pickup_lat},${payload.pickup_lon}|${payload.destination_lat},${payload.destination_lon}`,
      mode: "drive", units: "metric", format: "geojson", apiKey: routingKey,
    }).toString();
    let response: Response;
    try {
      response = await fetch(routingUrl, { signal: AbortSignal.timeout(20000) });
    } catch {
      return reply(503, { error: "route_unavailable" });
    }
    if (response.status === 429) return reply(429, { error: "routing_quota" });
    if (!response.ok) return reply(422, { error: "route_unavailable" });
    const document = await response.json();
    const properties = document?.features?.[0]?.properties;
    if (!properties ||
        typeof properties.distance !== "number" || !Number.isFinite(properties.distance) ||
        properties.distance <= 0 || properties.distance > 500000 ||
        (properties.distance_units != null && properties.distance_units !== "meters") ||
        typeof properties.time !== "number" || !Number.isFinite(properties.time) ||
        properties.time < 0 || properties.time > 86400) {
      return reply(422, { error: "route_unavailable" });
    }

    const distanceM = Math.round(properties.distance);
    const durationS = Math.ceil(properties.time);
    const fareDzd = Math.max(150, Math.round(100 + (properties.distance / 1000) * 40));
    if (distanceM <= 0 || !Number.isInteger(fareDzd)) return reply(422, { error: "route_unavailable" });

    const { data: saved, error: saveError } = await admin.from("ride_requests").insert({
      rider_id: riderId,
      client_request_id: payload.client_request_id,
      pickup_lat: payload.pickup_lat,
      pickup_lon: payload.pickup_lon,
      destination_lat: payload.destination_lat,
      destination_lon: payload.destination_lon,
      distance_m: distanceM,
      duration_s: durationS,
      fare_dzd: fareDzd,
      status: "test_requested",
      is_test: true,
      currency: "DZD",
    }).select(outputColumns).single();

    if (saveError?.code === "23505") {
      // Concurrent retries may race; the unique constraint prevents duplicates.
      const { data: previous, error: err } = await existingQuery();
      if (!err && previous && samePoints(previous, payload)) return reply(200, { ride: publicOrder(previous) });
      return reply(409, { error: "request_conflict" });
    }
    if (saveError || !saved) return reply(503, { error: "database_error" });
    return reply(201, { ride: publicOrder(saved) });
  } catch {
    // Deliberately avoid raw errors, provider URLs, user coordinates or tokens.
    return reply(503, { error: "server_unavailable" });
  }
});
