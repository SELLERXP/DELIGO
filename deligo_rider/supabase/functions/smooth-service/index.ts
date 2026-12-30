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
const outputColumns = "id,status,is_test,distance_m,duration_s,fare_dzd,currency,created_at,service_kind,parcel_size,parcel_weight_g";
const lookupColumns = outputColumns + ",pickup_lat,pickup_lon,destination_lat,destination_lon,recipient_alias,recipient_demo_phone";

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
  service_kind: string;
  parcel_size: string | null;
  parcel_weight_g: number | null;
  recipient_alias: string | null;
  recipient_demo_phone: string | null;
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
  service_kind: string;
  parcel_size: string | null;
  parcel_weight_g: number | null;
};
function samePoints(row: RidePoints, p: RidePoints) {
  return row.pickup_lat === p.pickup_lat && row.pickup_lon === p.pickup_lon &&
    row.destination_lat === p.destination_lat && row.destination_lon === p.destination_lon &&
    row.service_kind === p.service_kind && row.parcel_size === p.parcel_size && row.parcel_weight_g === p.parcel_weight_g &&
    row.recipient_alias === p.recipient_alias && row.recipient_demo_phone === p.recipient_demo_phone;
}

function publicOrder(row: StoredRide) {
  return {
    id: row.id, status: row.status, is_test: row.is_test,
    distance_m: row.distance_m, duration_s: row.duration_s,
    fare_dzd: row.fare_dzd, currency: row.currency, created_at: row.created_at,
    service_kind: row.service_kind, parcel_size: row.parcel_size, parcel_weight_g:row.parcel_weight_g,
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
    // Food quote: store coordinates and tariffs are read server-side; no client prices.
    if (payload?.action === "food_quote") {
      if (!uuidV4.test(typeof payload.partner_id === "string" ? payload.partner_id : "") ||
          !uuidV4.test(typeof payload.client_request_id === "string" ? payload.client_request_id : "") ||
          !pointValid(payload.destination_lat, payload.destination_lon) ||
          !Array.isArray(payload.cart) || payload.cart.length < 1 || payload.cart.length > 20)
        return reply(400, { error: "invalid_cart" });
      const cart = [];
      const seen = new Set<string>();
      for (const item of payload.cart) {
        if (!item || typeof item.id !== "string" || !uuidV4.test(item.id) || !Number.isInteger(item.qty) ||
            item.qty < 1 || item.qty > 10 || seen.has(item.id.toLowerCase()))
          return reply(400, { error: "invalid_cart" });
        const rawExtras = item.addons === undefined ? [] : item.addons;
        if (!Array.isArray(rawExtras) || rawExtras.length > 8 ||
            rawExtras.some((id: unknown) => typeof id !== "string" || !uuidV4.test(id)))
          return reply(400, { error: "invalid_cart" });
        const addons = rawExtras.map((id: string) => id.toLowerCase()).sort();
        if (new Set(addons).size !== addons.length) return reply(400, { error: "invalid_cart" });
        seen.add(item.id.toLowerCase());
        cart.push({ id: item.id.toLowerCase(), qty: item.qty, addons });
      }
      const admin = createClient(url, adminKey, options);
      const ctx = await admin.rpc("deligo_food_quote_context", { p_rider: riderId, p_partner: payload.partner_id });
      if (ctx.error || !ctx.data) return reply(503, { error: "food_schema_unavailable" });
      const policy = ctx.data;
      if (policy.result !== "ok") return reply(200, { result: policy.result });
      if (!pointValid(policy.lat, policy.lon) || !uuidV4.test(policy.partner_revision) ||
          !uuidV4.test(policy.tariff_id) || !Number.isInteger(policy.max_delivery_km) ||
          policy.max_delivery_km < 1 || policy.max_delivery_km > 100) return reply(503, { error: "database_error" });
      const direct = straightLineKm(policy.lat, policy.lon, payload.destination_lat, payload.destination_lon);
      if (direct < 0.02) return reply(200, { result: "invalid_destination" });
      if (direct > policy.max_delivery_km) return reply(200, { result: "too_far" });
      const quota = await admin.rpc("deligo_reserve_test_ride_attempt", { p_rider_id: riderId });
      if (quota.error) return reply(503, { error: "database_error" });
      if (quota.data !== true) return reply(200, { result: "limit_reached" });
      const route = new URL("https://api.geoapify.com/v1/routing");
      route.search = new URLSearchParams({
        waypoints: `${policy.lat},${policy.lon}|${payload.destination_lat},${payload.destination_lon}`,
        mode: "drive", units: "metric", format: "geojson", apiKey: routingKey,
      }).toString();
      let routed: Response;
      try { routed = await fetch(route, { signal: AbortSignal.timeout(20000) }); }
      catch { return reply(503, { error: "route_unavailable" }); }
      if (!routed.ok) return reply(422, { error: "route_unavailable" });
      const props = (await routed.json())?.features?.[0]?.properties;
      if (!props || typeof props.distance !== "number" || !Number.isFinite(props.distance) || props.distance < 1 ||
          (props.distance_units != null && props.distance_units !== "meters") ||
          typeof props.time !== "number" || !Number.isFinite(props.time) || props.time < 0 || props.time > 86400)
        return reply(422, { error: "route_unavailable" });
      if (props.distance > policy.max_delivery_km * 1000) return reply(200, { result: "too_far" });
      const quote = await admin.rpc("deligo_food_make_quote", {
        p_rider: riderId, p_partner: payload.partner_id, p_client: payload.client_request_id,
        p_partner_revision: policy.partner_revision, p_tariff: policy.tariff_id, p_cart: cart,
        p_dest_lat: payload.destination_lat, p_dest_lon: payload.destination_lon,
        p_distance: Math.round(props.distance), p_duration: Math.ceil(props.time),
      });
      if (quote.error || !quote.data) return reply(503, { error: "database_error" });
      return reply(200, quote.data);
    }
    // A harmless capability probe: old function rejects it before routing or insertion.
    if (payload && payload.action === "parcel_capability") {
      const probe = createClient(url, adminKey, options);
      const { error } = await probe.from("ride_requests").select("service_kind,parcel_size,parcel_weight_g", { head: true }).limit(1);
      return error ? reply(503, { error: "parcel_schema_unavailable" }) : reply(200, { parcel_enabled: true, parcel_weight_enabled: true });
    }
    if (!payload || typeof payload !== "object" || Array.isArray(payload) ||
        typeof payload.client_request_id !== "string" || !uuidV4.test(payload.client_request_id) ||
        !pointValid(payload.pickup_lat, payload.pickup_lon) ||
        !pointValid(payload.destination_lat, payload.destination_lon)) {
      return reply(400, { error: "invalid_request" });
    }

    const kind = payload.service_kind ?? "ride";
    if (kind !== "ride" && kind !== "parcel") return reply(400, { error: "invalid_request" });
    if (kind === "parcel") {
      const weightValid = Number.isInteger(payload.parcel_weight_g) &&
        payload.parcel_weight_g >= 100 && payload.parcel_weight_g <= 100000 &&
        payload.parcel_size == null;
      const legacyValid = payload.parcel_weight_g == null &&
        ["small", "medium", "large"].includes(payload.parcel_size);
      if ((!weightValid && !legacyValid) ||
          typeof payload.recipient_alias !== "string" ||
          Array.from(payload.recipient_alias.trim()).length < 2 ||
          Array.from(payload.recipient_alias.trim()).length > 40 ||
          typeof payload.recipient_demo_phone !== "string" ||
          !/^000[0-9]{7}$/.test(payload.recipient_demo_phone)) {
        return reply(400, { error: "invalid_parcel" });
      }
      payload.recipient_alias = payload.recipient_alias.trim();
    } else {
      if (payload.parcel_size != null || payload.parcel_weight_g != null || payload.recipient_alias != null || payload.recipient_demo_phone != null)
        return reply(400, { error: "invalid_request" });
    }
    payload.service_kind = kind;
    payload.parcel_size = payload.parcel_size ?? null;
    payload.parcel_weight_g = payload.parcel_weight_g ?? null;
    payload.recipient_alias = payload.recipient_alias ?? null;
    payload.recipient_demo_phone = payload.recipient_demo_phone ?? null;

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
      service_kind: payload.service_kind,
      parcel_size: payload.parcel_size,
      parcel_weight_g: payload.parcel_weight_g,
      recipient_alias: payload.recipient_alias,
      recipient_demo_phone: payload.recipient_demo_phone,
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
