// maps-proxy — server-side Google Maps webservice proxy (step 1 of the
// Maps REST → backend move).
//
// Why this exists: the client used to call maps.googleapis.com directly with
// a key restricted by an Android certificate SHA-1 that was wrong
// (see lib/services/maps/android_cert_headers.dart — deleted in step 3).
// The key now lives here, as the GOOGLE_MAPS_SERVER_KEY secret, and the
// client talks to this function instead (step 3, after this is deployed).
//
// Auth shape (office decision 2026-12-10): anon STAYS accepted — guest
// search is allowed before sign-in (AuthGuest is not a Supabase session,
// and /search is not a restricted path), so rejecting anon would break
// guest search. The hole is closed two other ways:
//   1. Attribution: the handler reads sub/role from the JWT (the gateway
//      already verified the signature — the handler only decodes the
//      payload, never verifies a signature) and logs who called. A call
//      carrying a session token is recorded as belonging to its owner;
//      a call without one is recorded as anon. Attribution is for
//      tracing abuse to an account — never for rejection.
//   2. IP rate limit inside the handler: the realistic abuse is a script
//      pulling the anon key from the APK and hammering autocomplete. The
//      limit is per-IP, in-memory, per-isolate — a first line of defense,
//      not a global counter. The hard barrier is the key itself:
//   3. QUOTA CAP (REQUIRED, part of the key — not optional): the
//      GOOGLE_MAPS_SERVER_KEY must be created in the Google Cloud Console
//      with a daily quota cap (and a per-minute quota) on the Places /
//      Geocoding APIs it is enabled for. The cap is what bounds the
//      damage no matter what the function does. Create the key WITH the
//      cap; never create an uncapped key. The deploy/secrets lane owns
//      creating the key and setting the cap.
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

// Who called, for attribution only — never for rejection. The gateway
// (verify_jwt) already verified the token's signature before the request
// reaches us, so decoding the payload here trusts nothing new: it only
// reads the claims the gateway already checked. A missing, malformed, or
// anon token is "anon"; a token with role "authenticated" and a non-empty
// sub is its owner. Exported for tests.
export type Caller =
  | { kind: "anon" }
  | { kind: "authenticated"; sub: string; role: string };

function base64UrlDecode(segment: string): string {
  const base64 = segment.replaceAll("-", "+").replaceAll("_", "/");
  const padded = base64 + "=".repeat((4 - (base64.length % 4)) % 4);
  return atob(padded);
}

export function parseCaller(req: Request): Caller {
  const header = req.headers.get("authorization");
  if (!header) return { kind: "anon" };
  const match = /^Bearer\s+(.+)$/i.exec(header);
  if (!match) return { kind: "anon" };
  const parts = match[1].split(".");
  if (parts.length !== 3) return { kind: "anon" };
  try {
    const payload = JSON.parse(base64UrlDecode(parts[1])) as Record<
      string,
      unknown
    >;
    const role = typeof payload["role"] === "string" ? payload["role"] : "";
    const sub = typeof payload["sub"] === "string" ? payload["sub"] : "";
    if (role === "authenticated" && sub.length > 0) {
      return { kind: "authenticated", sub, role };
    }
    return { kind: "anon" };
  } catch {
    return { kind: "anon" };
  }
}

// Per-IP rate limit (in-memory, per-isolate). A script hammering
// autocomplete from one IP hits this after IP_RATE_LIMIT_MAX calls in a
// window; other IPs are unaffected. This is a first line of defense, not
// a global counter — isolates do not share state, so the hard barrier
// stays the quota cap on the server key itself. Exported for tests.
export const IP_RATE_LIMIT_MAX = 60;
export const IP_RATE_LIMIT_WINDOW_MS = 60_000;

const ipRateLimit = new Map<string, { count: number; windowStart: number }>();

// Test-only: clear the limiter between tests (Deno runs all tests in one
// isolate, so the map would otherwise leak across tests).
export function resetIpRateLimit(): void {
  ipRateLimit.clear();
}

function clientIp(req: Request): string {
  const forwarded = req.headers.get("x-forwarded-for");
  if (forwarded) {
    const first = forwarded.split(",")[0]?.trim();
    if (first) return first;
  }
  const cf = req.headers.get("cf-connecting-ip")?.trim();
  if (cf) return cf;
  const real = req.headers.get("x-real-ip")?.trim();
  if (real) return real;
  return "unknown";
}

function ipRateLimited(req: Request): boolean {
  const ip = clientIp(req);
  const now = Date.now();
  const entry = ipRateLimit.get(ip);
  if (!entry || now - entry.windowStart >= IP_RATE_LIMIT_WINDOW_MS) {
    ipRateLimit.set(ip, { count: 1, windowStart: now });
    return false;
  }
  entry.count += 1;
  return entry.count > IP_RATE_LIMIT_MAX;
}

// Exported for tests (handler_test.ts imports it and stubs fetch).
export async function handleRequest(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return json({ ok: true });
  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }

  // Abuse first: a hammering IP is cut before any other work.
  if (ipRateLimited(req)) {
    return json({ error: "rateLimited" }, 429);
  }

  // Attribution, never rejection: who called, for the log.
  const caller = parseCaller(req);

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
  // Attribution log: who called, for tracing abuse to an account.
  // Anon is served (guest search) — this line records, never rejects.
  console.log(
    `[maps-proxy] kind=${kind} caller=${caller.kind}` +
      (caller.kind === "authenticated" ? ` sub=${caller.sub}` : ""),
  );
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

// Only serve when run as the entrypoint. Tests import this module and
// call handleRequest directly, so importing must not bind a port.
// Supabase runs index.ts as the entrypoint, so this is still true
// when deployed.
if (import.meta.main) {
  Deno.serve(async (req: Request) => {
    try {
      return await handleRequest(req);
    } catch (e) {
      return json({ error: "internal_error", detail: (e as Error).message }, 500);
    }
  });
}
