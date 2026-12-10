// TEST 1a — config guard: [functions.maps-proxy] must keep verify_jwt = true.
//
// verify_jwt is what rejects unauthenticated calls at the Supabase gateway,
// before the function ever runs. If that line is removed, the function
// silently accepts calls with no token — so this test pins the line itself,
// it does not assume the gateway is configured.
//
// Run (from the repo root):
//   deno test --allow-read supabase/functions/maps-proxy/config_test.ts
//
// No external imports: plain Deno.test + throw, so it runs with no network.

function fail(message: string): never {
  throw new Error(message);
}

Deno.test("config: [functions.maps-proxy] has verify_jwt = true", () => {
  const toml = Deno.readTextFileSync(
    new URL("../../config.toml", import.meta.url),
  );
  const lines = toml.split("\n");
  const start = lines.findIndex((l) => l.trim() === "[functions.maps-proxy]");
  if (start < 0) {
    fail("missing [functions.maps-proxy] section in supabase/config.toml");
  }
  for (let i = start + 1; i < lines.length; i++) {
    const line = lines[i].trim();
    if (line.startsWith("[")) break; // next section — the line is gone
    if (/^verify_jwt\s*=\s*true\b/.test(line)) return; // PASS
  }
  fail(
    "verify_jwt = true is missing under [functions.maps-proxy] — " +
      "unauthenticated calls would reach the function",
  );
});
