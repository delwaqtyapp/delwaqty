// maps-proxy — server-side Google Maps webservice proxy (step 1 of the
// Maps REST → backend move).
//
// Why this exists: the client still calls maps.googleapis.com directly, with a
// key restricted to four Android packages by certificate fingerprint
// (lib/services/maps/android_cert_headers.dart, deleted in step 3). This
// function exists so the key can leave the client: it holds the server key as
// the GOOGLE_MAPS_SERVER_KEY secret, and the client moves to it in step 3.
//
// What the certificate situation actually was, because an earlier version of
// this comment said "a key restricted by an Android certificate SHA-1 that was
// wrong" and that read as a diagnosis it never was: the client sent
// F12D4D9E... as X-Android-Cert while the release APKs are signed with
// 63F88308..., so the app asserted an identity it did not have from 22
// November. It broke nothing, because Google compares that header against the
// key's registered fingerprint list and the list carried both values. The
// claim was corrected in 7672b14cf (branch fix/maps-cert-constant), which
// lands after this file. Nothing here depended on it either way.
//
// Contract (v1 — the three live kinds only):
//   POST { kind, params, sessiontoken? }
//     kind: 'autocomplete' | 'details' | 'reverse-geocode'
//     params: Google query params, allowlisted per kind (see ALLOWED_PARAMS).
//       'key' is never accepted from the caller — the server key is set here.
//     sessiontoken: forwarded to Google unchanged when present (billing
//       sessions are created client-side; a proxy-generated token per
//       keystroke would bill every keystroke as a session).
//   Success (Google status OK / ZERO_RESULTS): 200, Google JSON verbatim
//     (predictions / result / results — the shapes the client parses).
//   Google error statuses are mapped to the app's GeocodingErrorKind names:
//     OVER_QUERY_LIMIT / HTTP 429 -> 429 { error: 'rateLimited' }
//     REQUEST_DENIED             -> 403 { error: 'denied', detail }
//     NOT_FOUND                  -> 404 { error: 'notFound' }
//     anything else              -> 502 { error: 'unknown', detail }
//     transport failure          -> 502 { error: 'network', detail }
//   Secret missing: 401 { error: 'unconfigured_maps_server_key' }.
//
// NOT in v1: nearbySearch / Directions (no live callers), server cache
// (step 6, needs a migration + the DB keeper). Open questions (one key or
// two, server-key restriction shape, cache TTLs, Static maps fate, web/iOS
// map key) are flagged in the PR body — they are not decided here.
//
// Secret: GOOGLE_MAPS_SERVER_KEY — set by the deploy/secrets lane from the
// office/owner via the secure flow. Never in chat, never in files.

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

type Kind = "autocomplete" | "details" | "reverse-geocode";

const GOOGLE_BASE = "https://maps.googleapis.com";
// QUOTA CEILINGS THIS FUNCTION INHERITS, so nobody discovers them from a
// support ticket. Project delwaqty0 carries, per day: Geocoding v3 requests
// 200, Places API requests 160, and - the ones nobody chose - Geocoding v4
// GeocodeAddress 20 and GeocodeLocation 20. v1 of this proxy only calls the v3
// endpoints, so the 20/day ceilings do not bite today. If a future kind moves
// to the v4 API it inherits 20 calls a day, and the failure will look like a
// broken address feature on the twentieth lookup rather than a quota.
// The per-minute quotas (3,000 Geocoding, 6,000 Places) are the loose ones:
// the daily cap is the only thing bounding a burst, and it is not instant - a
// reduced cap took about 75 seconds to start refusing when it was tested.


const ENDPOINTS: Record<Kind, string> = {
  "autocomplete": "/maps/api/place/autocomplete/json",
  "details": "/maps/api/place/details/json",
  "reverse-geocode": "/maps/api/geocode/json",
};

// Params the caller may forward, per kind. Anything else — including 'key'
// and 'sessiontoken' inside params — is stripped, never forwarded.
const ALLOWED_PARAMS: Record<Kind, readonly string[]> = {
  "autocomplete": ["input", "language", "components", "location", "radius", "origin"],
  "details": ["place_id", "language", "fields"],
  "reverse-geocode": ["latlng", "language"],
};

const REQUIRED_PARAMS: Record<Kind, readonly string[]> = {
  "autocomplete": ["input"],
  "details": ["place_id"],
  "reverse-geocode": ["latlng"],
};

const GOOGLE_TIMEOUT_MS = 10_000;

function isKind(value: unknown): value is Kind {
  return value === "autocomplete" || value === "details" ||
    value === "reverse-geocode";
}

async function handleRequest(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return json({ ok: true });
  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }

  const serverKey = Deno.env.get("GOOGLE_MAPS_SERVER_KEY");
  if (!serverKey) {
    return json({ error: "unconfigured_maps_server_key" }, 401);
  }

  const body = await req.json().catch(() => null);
  if (body === null || typeof body !== "object" || Array.isArray(body)) {
    return json({ error: "invalid_json" }, 400);
  }
  const { kind, params, sessiontoken } = body as {
    kind?: unknown;
    params?: unknown;
    sessiontoken?: unknown;
  };
  if (!isKind(kind)) {
    return json({ error: "invalid_kind" }, 400);
  }
  if (
    params !== undefined &&
    (params === null || typeof params !== "object" || Array.isArray(params))
  ) {
    return json({ error: "invalid_params" }, 400);
  }
  const rawParams = (params ?? {}) as Record<string, unknown>;
  for (const name of REQUIRED_PARAMS[kind]) {
    const value = rawParams[name];
    if (typeof value !== "string" || value.trim().length === 0) {
      return json({ error: "missing_param", detail: name }, 400);
    }
  }
  if (
    sessiontoken !== undefined &&
    (typeof sessiontoken !== "string" || sessiontoken.length === 0)
  ) {
    return json({ error: "invalid_sessiontoken" }, 400);
  }

  const query = new URLSearchParams();
  query.set("key", serverKey);
  for (const name of ALLOWED_PARAMS[kind]) {
    const value = rawParams[name];
    if (typeof value === "string" && value.length > 0) {
      query.set(name, value);
    }
  }
  if (typeof sessiontoken === "string" && sessiontoken.length > 0) {
    query.set("sessiontoken", sessiontoken);
  }

  let res: Response;
  try {
    res = await fetch(
      `${GOOGLE_BASE}${ENDPOINTS[kind]}?${query.toString()}`,
      { signal: AbortSignal.timeout(GOOGLE_TIMEOUT_MS) },
    );
  } catch (e) {
    return json(
      { error: "network", detail: (e as Error).message.slice(0, 500) },
      502,
    );
  }
  if (res.status === 429) {
    return json({ error: "rateLimited" }, 429);
  }
  if (!res.ok) {
    return json({ error: "network", detail: `HTTP ${res.status}` }, 502);
  }
  const data = await res.json().catch(() => null) as
    | Record<string, unknown>
    | null;
  if (data === null || typeof data !== "object") {
    return json({ error: "network", detail: "invalid_response" }, 502);
  }
  const status = typeof data["status"] === "string"
    ? data["status"] as string
    : "UNKNOWN_ERROR";
  switch (status) {
    case "OK":
    case "ZERO_RESULTS":
      return json(data);
    case "OVER_QUERY_LIMIT":
      return json({ error: "rateLimited" }, 429);
    case "REQUEST_DENIED": {
      const detail = typeof data["error_message"] === "string"
        ? data["error_message"].slice(0, 500)
        : undefined;
      return json(
        detail !== undefined
          ? { error: "denied", detail }
          : { error: "denied" },
        403,
      );
    }
    case "NOT_FOUND":
      return json({ error: "notFound" }, 404);
    default: {
      const detail = typeof data["error_message"] === "string"
        ? data["error_message"].slice(0, 500)
        : status;
      return json({ error: "unknown", detail }, 502);
    }
  }
}

Deno.serve(async (req: Request) => {
  try {
    return await handleRequest(req);
  } catch (e) {
    return json({ error: "internal_error", detail: (e as Error).message }, 500);
  }
});
