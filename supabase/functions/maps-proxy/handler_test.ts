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
