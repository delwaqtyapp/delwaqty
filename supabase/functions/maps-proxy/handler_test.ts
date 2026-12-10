// TEST 2 — key guard: a caller-supplied `key` inside params must NEVER
// reach Google. The server key (GOOGLE_MAPS_SERVER_KEY) is the only key
// sent. The allowlist in index.ts closes this today; this test proves it
// by assertion, so it goes red if the allowlist is ever loosened.
//
// Run (from the repo root):
//   deno test --allow-env supabase/functions/maps-proxy/handler_test.ts
//
// No external imports and no real network: global fetch is stubbed, the
// server key is a fake test value set via Deno.env (never a real key).

import { handleRequest } from "./index.ts";

const SERVER_KEY = "SERVER_KEY_FOR_TEST_ONLY";
const ATTACKER_KEY = "ATTACKER_SUPPLIED_KEY";

function stubFetch(captured: { url: string | null }): () => void {
  const original = globalThis.fetch;
  globalThis.fetch = async (input: RequestInfo | URL, _init?: RequestInit) => {
    captured.url = String(input);
    return new Response(JSON.stringify({ status: "OK", predictions: [] }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  };
  return () => {
    globalThis.fetch = original;
  };
}

async function post(
  kind: string,
  params: Record<string, string>,
  sessiontoken?: string,
) {
  return await handleRequest(
    new Request("http://localhost/", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(
        sessiontoken !== undefined
          ? { kind, params, sessiontoken }
          : { kind, params },
      ),
    }),
  );
}

Deno.test("handler: caller-supplied key in autocomplete params is dropped", async () => {
  Deno.env.set("GOOGLE_MAPS_SERVER_KEY", SERVER_KEY);
  const captured = { url: null as string | null };
  const restore = stubFetch(captured);
  try {
    const res = await post("autocomplete", { input: "cai", key: ATTACKER_KEY });
    if (res.status !== 200) {
      throw new Error(`expected 200, got ${res.status}: ${await res.text()}`);
    }
    if (captured.url === null) throw new Error("Google was never called");
    const url = new URL(captured.url);
    if (url.searchParams.get("key") !== SERVER_KEY) {
      throw new Error(
        `outgoing Google call did not use the server key: ${captured.url}`,
      );
    }
    if (captured.url.includes(ATTACKER_KEY)) {
      throw new Error(
        `caller-supplied key leaked into the Google call: ${captured.url}`,
      );
    }
  } finally {
    restore();
    Deno.env.delete("GOOGLE_MAPS_SERVER_KEY");
  }
});

Deno.test("handler: caller-supplied key in details params is dropped", async () => {
  Deno.env.set("GOOGLE_MAPS_SERVER_KEY", SERVER_KEY);
  const captured = { url: null as string | null };
  const restore = stubFetch(captured);
  try {
    const res = await post("details", { place_id: "ChIJx", key: ATTACKER_KEY });
    if (res.status !== 200) {
      throw new Error(`expected 200, got ${res.status}: ${await res.text()}`);
    }
    if (captured.url === null) throw new Error("Google was never called");
    const url = new URL(captured.url);
    if (url.searchParams.get("key") !== SERVER_KEY) {
      throw new Error(
        `outgoing Google call did not use the server key: ${captured.url}`,
      );
    }
    if (captured.url.includes(ATTACKER_KEY)) {
      throw new Error(
        `caller-supplied key leaked into the Google call: ${captured.url}`,
      );
    }
  } finally {
    restore();
    Deno.env.delete("GOOGLE_MAPS_SERVER_KEY");
  }
});

// TEST 3 — session-token guard: the client-generated session token must
// reach Google UNCHANGED. Billing sessions are created client-side; the
// token is what attributes each call to a user's session. Without this
// test, a refactor could drop the forwarding while every other test stays
// green and billing changes silently — every call would bill on the server
// key with no per-user attribution, which is exactly the attribution this
// whole move exists for. The handler forwards the top-level `sessiontoken`
// from the POST body as the `sessiontoken` query param on the outgoing
// Google call; this test proves it by assertion, so it goes red if the
// forwarding is ever removed.
const SESSION_TOKEN = "tok-9f3a7c2e";

Deno.test("handler: sessiontoken is forwarded to Google unchanged", async () => {
  Deno.env.set("GOOGLE_MAPS_SERVER_KEY", SERVER_KEY);
  const captured = { url: null as string | null };
  const restore = stubFetch(captured);
  try {
    const res = await post("autocomplete", { input: "cai" }, SESSION_TOKEN);
    if (res.status !== 200) {
      throw new Error(`expected 200, got ${res.status}: ${await res.text()}`);
    }
    if (captured.url === null) throw new Error("Google was never called");
    const url = new URL(captured.url);
    if (url.searchParams.get("sessiontoken") !== SESSION_TOKEN) {
      throw new Error(
        `sessiontoken did not reach Google unchanged: ${captured.url}`,
      );
    }
    if (!captured.url.includes(`sessiontoken=${SESSION_TOKEN}`)) {
      throw new Error(
        `sessiontoken not verbatim in the Google call: ${captured.url}`,
      );
    }
  } finally {
    restore();
    Deno.env.delete("GOOGLE_MAPS_SERVER_KEY");
  }
});

// TEST 4 — attribution: a call carrying a session token is recorded as
// belonging to its owner. The handler reads sub/role from the JWT for
// attribution and logging, never for rejection: guest search stays open
// (anon is what delivers it), and signed-in traffic must still be
// attributable so abuse can be traced to an account. Without this test, a
// refactor could drop the claim reading while every other test stays green
// and signed-in calls would stop being attributable. The fake JWT below is
// built locally in the test (no real key, no real secret): the gateway
// already verified the signature before the handler runs, so the handler
// only decodes the payload — it never verifies a signature itself.
function fakeJwt(payload: Record<string, unknown>): string {
  const b64url = (s: string) =>
    btoa(s).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
  return `${b64url(JSON.stringify({ alg: "HS256", typ: "JWT" }))}.${
    b64url(JSON.stringify(payload))
  }.fakesignature`;
}

function captureLogs(): { lines: string[]; restore: () => void } {
  const lines: string[] = [];
  const original = console.log;
  console.log = (...args: unknown[]) => {
    lines.push(args.map(String).join(" "));
  };
  return {
    lines,
    restore: () => {
      console.log = original;
    },
  };
}

function authedPost(token: string) {
  return handleRequest(
    new Request("http://localhost/", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Authorization": `Bearer ${token}`,
        "x-forwarded-for": "5.6.7.8",
      },
      body: JSON.stringify({ kind: "autocomplete", params: { input: "cai" } }),
    }),
  );
}

Deno.test("handler: a call with a session token is attributed to its owner", async () => {
  Deno.env.set("GOOGLE_MAPS_SERVER_KEY", SERVER_KEY);
  const captured = { url: null as string | null };
  const restoreFetch = stubFetch(captured);
  const logs = captureLogs();
  try {
    const res = await authedPost(
      fakeJwt({ sub: "user-123", role: "authenticated" }),
    );
    if (res.status !== 200) {
      throw new Error(`expected 200, got ${res.status}: ${await res.text()}`);
    }
    const attribution = logs.lines.join("\n");
    if (!attribution.includes("user-123")) {
      throw new Error(
        `session call was not attributed to its owner; logs:\n${attribution}`,
      );
    }
  } finally {
    logs.restore();
    restoreFetch();
    Deno.env.delete("GOOGLE_MAPS_SERVER_KEY");
  }
});

Deno.test("handler: a call without a session token is served as anon", async () => {
  Deno.env.set("GOOGLE_MAPS_SERVER_KEY", SERVER_KEY);
  const captured = { url: null as string | null };
  const restoreFetch = stubFetch(captured);
  const logs = captureLogs();
  try {
    const res = await handleRequest(
      new Request("http://localhost/", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-forwarded-for": "5.6.7.9",
        },
        body: JSON.stringify({
          kind: "autocomplete",
          params: { input: "cai" },
        }),
      }),
    );
    if (res.status !== 200) {
      throw new Error(`expected 200, got ${res.status}: ${await res.text()}`);
    }
    const attribution = logs.lines.join("\n");
    if (!attribution.includes("caller=anon")) {
      throw new Error(
        `anon call was not recorded as anon; logs:\n${attribution}`,
      );
    }
  } finally {
    logs.restore();
    restoreFetch();
    Deno.env.delete("GOOGLE_MAPS_SERVER_KEY");
  }
});

// TEST 5 — IP rate limit: repeated calls from one IP are capped, other IPs
// are unaffected. The realistic abuse is a script pulling the anon key from
// the APK and hammering autocomplete — the limit is per-IP inside the
// handler because that is where the hammering lands. Without this test, a
// refactor could drop the limiter while every other test stays green and
// the proxy would answer every hammered call. The test fires calls until
// a 429 appears (at most 70 attempts) and asserts it appears after real
// successes — so a limiter that blocks everything also fails.
Deno.test("handler: repeated calls from one IP are rate limited", async () => {
  Deno.env.set("GOOGLE_MAPS_SERVER_KEY", SERVER_KEY);
  const captured = { url: null as string | null };
  const restore = stubFetch(captured);
  try {
    let successes = 0;
    let limited = false;
    for (let i = 0; i < 70; i++) {
      const res = await handleRequest(
        new Request("http://localhost/", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-forwarded-for": "1.2.3.4",
          },
          body: JSON.stringify({
            kind: "autocomplete",
            params: { input: "cai" },
          }),
        }),
      );
      if (res.status === 200) {
        successes++;
        continue;
      }
      if (res.status === 429) {
        const body = await res.json() as Record<string, unknown>;
        if (body["error"] !== "rateLimited") {
          throw new Error(`429 without rateLimited: ${JSON.stringify(body)}`);
        }
        limited = true;
        break;
      }
      throw new Error(`unexpected status ${res.status} on call ${i + 1}`);
    }
    if (!limited) {
      throw new Error(
        `rate limit never engaged: ${successes} calls from one IP all succeeded`,
      );
    }
    if (successes < 10) {
      throw new Error(
        `limiter blocks too early: only ${successes} calls succeeded`,
      );
    }
    // A different IP is unaffected.
    const other = await handleRequest(
      new Request("http://localhost/", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-forwarded-for": "9.9.9.9",
        },
        body: JSON.stringify({
          kind: "autocomplete",
          params: { input: "cai" },
        }),
      }),
    );
    if (other.status !== 200) {
      throw new Error(`other IP: expected 200, got ${other.status}`);
    }
  } finally {
    restore();
    Deno.env.delete("GOOGLE_MAPS_SERVER_KEY");
  }
});
