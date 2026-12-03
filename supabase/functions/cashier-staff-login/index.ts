// cashier-staff-login: session-only login for a shop's staff on the Windows till.
//
// POST { merchant_id: uuid, username: text, password: text }
//   200 { access_token, refresh_token, expires_in, token_type, staff_id, must_change_password }
//   400 bad_request | 401 invalid_credentials | 429 too_many_attempts
//   503 temporarily_unavailable
//
// Staff usernames are unique per shop only (442), so the shop id is part of
// the login. The server maps (merchant_id, username) to the staff auth email
// with cashier_staff_login_resolve (650, service role only) and signs in
// with GoTrue. Same shape and rules as auth-login-identifier (440):
//   - unknown user, disabled user, shop not entitled, flag off and wrong
//     password all answer the IDENTICAL 401 { error: "invalid_credentials" },
//     with a dummy GoTrue check on the unknown path and a padded response
//     time so they cannot be told apart;
//   - the attempt is reserved first (auth_login_begin) under a bucket per
//     shop + username (5 failures / 10 min) plus the per-IP bucket; locked
//     out answers 429 before any other work;
//   - any backend error, timeout or accounting failure answers 503 and
//     never issues tokens; tokens leave only after the success is recorded.
// The response carries staff_id (the merchant_staff row) so the till can
// check that the session belongs to the person picked on the roster.
//
// Deploy: supabase functions deploy cashier-staff-login (verify_jwt stays ON;
// the till calls it with the anon key as bearer token, see supabase/config.toml).

import { createClient } from "npm:@supabase/supabase-js@2.39.0";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "content-type, authorization, apikey, x-client-info",
};

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json", ...CORS_HEADERS },
  });
}

const INVALID = { error: "invalid_credentials" };
const UNAVAILABLE = { error: "temporarily_unavailable" };
const MIN_RESPONSE_MS = Number(
  Deno.env.get("AUTH_LOGIN_MIN_RESPONSE_MS") ?? "800",
);
const GOTRUE_TIMEOUT_MS = 5000;
const RPC_TIMEOUT_MS = 10000;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// The LAST x-forwarded-for entry is appended by the trusted edge.
function callerIp(req: Request): string {
  const fwd = req.headers.get("x-forwarded-for") ?? "";
  const parts = fwd.split(",");
  return (parts[parts.length - 1] ?? "").trim() || "unknown";
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function timedFetch(timeoutMs: number) {
  return (input: RequestInfo | URL, init?: RequestInit) =>
    fetch(input, { ...init, signal: AbortSignal.timeout(timeoutMs) });
}

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(text),
  );
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

type SignInOutcome =
  | { kind: "success"; session: any }
  | { kind: "credential" }
  | { kind: "unavailable" };

const CREDENTIAL_STATUSES = new Set([400, 401, 422]);

async function trySignIn(
  client: any,
  email: string,
  password: string,
): Promise<SignInOutcome> {
  try {
    const { data, error } = await client.auth.signInWithPassword({ email, password });
    if (!error && data?.session) return { kind: "success", session: data.session };
    if (error && CREDENTIAL_STATUSES.has(error.status)) return { kind: "credential" };
    console.error("staff-login gotrue error", error?.name ?? "unknown");
    return { kind: "unavailable" };
  } catch (e) {
    console.error("staff-login gotrue throw", e instanceof Error ? e.name : "unknown");
    return { kind: "unavailable" };
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return json({}, 200);
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const started = Date.now();

  let merchantId: string;
  let username: string;
  let password: string;
  try {
    const body = await req.json();
    merchantId = String(body?.merchant_id ?? "").trim().toLowerCase();
    username = String(body?.username ?? "").trim().toLowerCase();
    password = String(body?.password ?? "");
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  if (
    !UUID_RE.test(merchantId) ||
    username === "" || username.length > 64 ||
    password === "" || password.length > 128
  ) {
    return json({ error: "bad_request" }, 400);
  }

  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const service = createClient(url, serviceKey, {
    global: { fetch: timedFetch(RPC_TIMEOUT_MS) },
  });
  const anon = createClient(url, anonKey, {
    global: { fetch: timedFetch(GOTRUE_TIMEOUT_MS) },
  });

  const key = `staff:${merchantId}:${username}`;
  const ip = callerIp(req);

  try {
    const { data: attemptId, error: beginError } = await service.rpc(
      "auth_login_begin",
      { p_identifier_key: key, p_ip: ip },
    );
    if (beginError) {
      console.error("staff-login begin error", beginError.code ?? "unknown");
      return json(UNAVAILABLE, 503);
    }
    if (typeof attemptId !== "number") {
      return json({ error: "too_many_attempts" }, 429);
    }

    const finish = async (success: boolean): Promise<boolean> => {
      const { data: recorded, error: finishError } = await service.rpc(
        "auth_login_finish",
        { p_attempt_id: attemptId, p_success: success },
      );
      if (finishError || recorded !== true) {
        console.error("staff-login finish error", finishError?.code ?? "row-mismatch");
        return false;
      }
      return true;
    };

    const failCredentials = async (): Promise<Response> => {
      if (!(await finish(false))) return json(UNAVAILABLE, 503);
      const elapsed = Date.now() - started;
      const target = MIN_RESPONSE_MS + Math.floor(Math.random() * 100);
      if (elapsed < target) await sleep(target - elapsed);
      return json(INVALID, 401);
    };

    const { data: resolved, error: resolveError } = await service.rpc(
      "cashier_staff_login_resolve",
      { p_merchant_id: merchantId, p_username: username },
    );
    if (resolveError) {
      console.error("staff-login resolve error", resolveError.code ?? "unknown");
      await finish(false);
      return json(UNAVAILABLE, 503);
    }

    const email = resolved && typeof resolved.email === "string" ? resolved.email : "";
    const staffId = resolved && typeof resolved.staff_id === "string" ? resolved.staff_id : "";
    // 662: a first-password row resolves too. The flag leaves this function only on the
    // 200 below, i.e. after GoTrue accepted the password, so it is no oracle.
    const mustChange = resolved?.must_change_password === true;
    const knownAccount = email !== "" && staffId !== "";
    const targetEmail = knownAccount
      ? email
      : `missing-${await sha256Hex(key)}@login.invalid`;

    const outcome = await trySignIn(anon, targetEmail, password);

    if (outcome.kind === "unavailable") {
      await finish(false);
      return json(UNAVAILABLE, 503);
    }
    if (outcome.kind === "credential" || !knownAccount) {
      return await failCredentials();
    }

    if (!(await finish(true))) return json(UNAVAILABLE, 503);

    const s = outcome.session;
    return json({
      access_token: s.access_token,
      refresh_token: s.refresh_token,
      expires_in: s.expires_in,
      token_type: s.token_type,
      staff_id: staffId,
      // The one-time password: the session may only change the password
      // (every cashier RPC refuses a must_change_password staff).
      must_change_password: mustChange,
    }, 200);
  } catch (e) {
    console.error("staff-login error", e instanceof Error ? e.name : "unknown");
    return json(UNAVAILABLE, 503);
  }
});
