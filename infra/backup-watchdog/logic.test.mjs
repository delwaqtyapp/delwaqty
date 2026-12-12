import assert from "node:assert/strict";
import { newestDump, stampToDate, ageHours, decide } from "./logic.js";
import worker, { run, _resetCheckCache } from "./worker.js";

const results = [];
const test = async (name, fn) => {
  try {
    await fn();
    results.push(`ok   ${name}`);
  } catch (err) {
    results.push(`FAIL ${name}: ${err.message}`);
    process.exitCode = 1;
  }
};

const now = new Date("2026-12-11T12:00:00Z");
const dump = (stamp) => ({
  key: `db-backups/${stamp}/prod_${stamp}.dump.age`,
  uploaded: new Date(),
});
const realNow = new Date();
const stampFor = (base, h) => new Date(base.getTime() - h * 36e5).toISOString().replace(/[-:]/g, "").replace(/\.\d+Z$/, "Z");
const hoursAgoReal = (h) => stampFor(realNow, h);
const hoursAgo = (h) => new Date(now.getTime() - h * 36e5).toISOString().replace(/[-:]/g, "").replace(/\.\d+Z$/, "Z");

function fakeEnv({ objects, listThrows = false, dispatchStatus = 204 }) {
  const puts = [];
  const calls = [];
  globalThis.fetch = async (url, opts) => {
    calls.push({ url: String(url), method: opts && opts.method, body: opts && opts.body });
    return { ok: dispatchStatus === 204, status: dispatchStatus, text: async () => "nope" };
  };
  return {
    puts,
    calls,
    BACKUPS: {
      async list({ prefix } = {}) {
        if (listThrows) throw new Error("r2 down");
        const all = objects || [];
        return { objects: prefix ? all.filter((o) => o.key.startsWith(prefix)) : all, truncated: false };
      },
      async put(key, value) {
        puts.push({ key, value });
      },
      async get(key) {
        const found = puts.filter((p) => p.key === key).pop();
        return found ? { text: async () => String(found.value) } : null;
      },
    },
    GITHUB_TOKEN: "not-a-real-token",
  };
}

await test("stamp parses to the dump time", () => {
  assert.equal(stampToDate("20261211T041436Z").toISOString(), "2026-12-11T04:14:36.000Z");
  assert.equal(stampToDate("not-a-stamp"), null);
});

await test("a stamp that only looks like one is not a dump", () => {
  // Date.UTC accepts each of these by normalising it into a real instant, so a shape check passes
  // and the round trip is what rejects them.
  assert.equal(stampToDate("20261399T995959Z"), null, "month 13");
  assert.equal(stampToDate("20261299T995959Z"), null, "day 99");
  assert.equal(stampToDate("20261131T000000Z"), null, "the 31st of November");
  assert.equal(stampToDate("20260230T000000Z"), null, "the 30th of February");
  assert.equal(stampToDate("20262400T000000Z"), null, "hour 24");
  // A date that does exist keeps parsing, leap day included.
  assert.equal(stampToDate("20280229T000000Z").toISOString(), "2028-02-29T00:00:00.000Z");
});

await test("newestDump does not let a normalised stamp outrank a real dump", () => {
  const n = newestDump(
    [
      { key: "db-backups/20261210T174022Z/prod_20261210T174022Z.dump.age" },
      { key: "db-backups/20261399T995959Z/prod_20261399T995959Z.dump.age" },
    ],
    "db-backups/",
  );
  assert.equal(n.stamp, "20261210T174022Z");
  // And a bucket holding only that name has no dump at all, which is stale, not fresh.
  assert.equal(newestDump([{ key: "db-backups/20261399T995959Z/prod_20261399T995959Z.dump.age" }], "db-backups/"), null);
});

await test("newestDump ignores alarm markers, counts files and malformed stamps", () => {
  const n = newestDump(
    [
      { key: "db-backups/20261210T174022Z/prod_20261210T174022Z.counts.age" },
      { key: "db-backups/20261210T174022Z/prod_20261210T174022Z.dump.age" },
      { key: "db-backups/20261211T041436Z/prod_20261211T041436Z.dump.age" },
      { key: "db-backups/_alarm/20261211T050000Z.json" },
      { key: "db-backups/garbage/prod_x.dump.age" },
    ],
    "db-backups/",
  );
  assert.equal(n.stamp, "20261211T041436Z");
});

await test("an empty bucket is stale, not fresh", () => {
  assert.equal(decide({ age: null }).action, "dispatch+raise");
  assert.equal(decide({ age: 0.5 }).action, "none");
  assert.equal(decide({ age: 13 }).action, "dispatch");
  assert.equal(decide({ age: 26 }).action, "dispatch+raise");
});

await test("a dump dated in the future is a dispatch, never a quiet pass", () => {
  // A future stamp round-trips, so the round trip says nothing about it; only the sign of the age
  // does. Negative must never read as fresh.
  const r = decide({ age: -1 });
  assert.equal(r.action, "dispatch");
  assert.match(r.reason, /in the future/);
  assert.equal(decide({ age: -0.01 }).action, "dispatch");
  assert.equal(decide({ age: -100 }).action, "dispatch");
});

await test("a bucket whose newest key is an hour ahead dispatches", async () => {
  const future = new Date(now.getTime() + 36e5).toISOString().replace(/[-:]/g, "").replace(/\.\d+Z$/, "Z");
  const env = fakeEnv({ objects: [dump(future)] });
  const r = await run(env, now);
  assert.equal(r.action, "dispatch");
  assert.equal(env.calls.length, 1);
  assert.match(env.calls[0].url, /nightly-pg-dump\.yml\/dispatches$/);
});

await test("fresh bucket: nothing dispatched, nothing written", async () => {
  const env = fakeEnv({ objects: [dump(hoursAgo(1))] });
  const r = await run(env, now);
  assert.equal(r.action, "none");
  assert.equal(env.calls.length, 0);
  assert.equal(env.puts.length, 0);
});

await test("13h old: one dispatch, no alarm marker", async () => {
  const env = fakeEnv({ objects: [dump(hoursAgo(13))] });
  const r = await run(env, now);
  assert.equal(r.action, "dispatch");
  assert.equal(env.calls.length, 1);
  assert.match(env.calls[0].url, /nightly-pg-dump\.yml\/dispatches$/);
  // The dispatch is recorded so the next tick can ask whether it produced anything; the record is
  // not an alarm, so no marker is written on a plain dispatch.
  assert.equal(env.puts.filter((p) => p.key.startsWith("_watchdog/alarm/")).length, 0);
  assert.equal(env.puts.filter((p) => p.key === "_watchdog/state/dispatch.json").length, 1);
});

await test("27h old: dispatch and a marker in R2", async () => {
  const env = fakeEnv({ objects: [dump(hoursAgo(27))] });
  const r = await run(env, now);
  assert.equal(r.action, "dispatch+raise");
  assert.equal(env.calls.length, 1);
  const markers = env.puts.filter((p) => p.key.startsWith("_watchdog/alarm/"));
  assert.equal(markers.length, 1);
  assert.match(markers[0].key, /^_watchdog\/alarm\/.+\.json$/);
  assert.match(JSON.parse(markers[0].value).reason, /past 26h/);
});

await test("empty bucket: dispatch and a marker, and the reason says no dump found", async () => {
  const env = fakeEnv({ objects: [] });
  const r = await run(env, now);
  assert.equal(r.action, "dispatch+raise");
  assert.match(JSON.parse(env.puts[0].value).reason, /no dump found/);
});

await test("a failed dispatch raises even when the age is only just stale", async () => {
  const env = fakeEnv({ objects: [dump(hoursAgo(13))], dispatchStatus: 401 });
  const r = await run(env, now);
  assert.equal(r.action, "dispatch+raise");
  assert.equal(env.puts.length, 1);
  assert.match(JSON.parse(env.puts[0].value).reason, /dispatch failed \(401/);
});

await test("R2 unreadable, dispatch works: dispatch and raise, never a quiet pass", async () => {
  const env = fakeEnv({ listThrows: true });
  const r = await run(env, now);
  assert.equal(r.action, "dispatch+raise");
  const markers = env.puts.filter((p) => p.key.startsWith("_watchdog/alarm/"));
  assert.equal(markers.length, 1);
  assert.match(JSON.parse(markers[0].value).reason, /R2 unreadable/);
  assert.equal(JSON.parse(markers[0].value).r2_readable, false);
  // The accepted dispatch is persisted even though the bucket could not be read: without it the
  // next tick has nothing to measure the recovery against.
  const record = env.puts.find((p) => p.key === "_watchdog/state/dispatch.json");
  assert.ok(record, "the dispatch was recorded");
  assert.match(JSON.parse(record.value).first_unresolved_at, /^\d{4}-/);
});

await test("R2 unreadable and dispatch failed: throws after writing the marker", async () => {
  const env = fakeEnv({ listThrows: true, dispatchStatus: 500 });
  await assert.rejects(() => run(env, now), /R2 unreadable and dispatch failed/);
  assert.equal(env.puts.length, 1);
});

await test("/check returns 503 when the bucket cannot be read", async () => {
  _resetCheckCache();
  const env = fakeEnv({ listThrows: true });
  const res = await worker.fetch(new Request("https://w.example/check"), env, {});
  assert.equal(res.status, 503);
  const body = await res.json();
  assert.equal(body.error, "r2_unreadable");
});

await test("/check reports the age and what the next tick would do", async () => {
  _resetCheckCache();
  const env = fakeEnv({ objects: [dump(hoursAgoReal(13))] });
  const res = await worker.fetch(new Request("https://w.example/check"), env, {});
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.ok(Math.abs(body.age_hours - 13) < 0.05, `age ${body.age_hours}`);
  assert.equal(body.would, "dispatch");
  assert.equal(body.newest_stamp, hoursAgoReal(13));
});

await test("/check on a fresh bucket says none and does not dispatch", async () => {
  _resetCheckCache();
  const env = fakeEnv({ objects: [dump(hoursAgoReal(2))] });
  const res = await worker.fetch(new Request("https://w.example/check"), env, {});
  const body = await res.json();
  assert.equal(body.would, "none");
  assert.equal(env.calls.length, 0);
});

await test("a stray key under db-backups/ is not mistaken for a dump", () => {
  const n = newestDump(
    [
      { key: "db-backups/20261210T174022Z/prod_20261210T174022Z.dump.age" },
      { key: "db-backups/_alarm/20261211T050000Z.json" },
      { key: "db-backups/20261211T041436Z/prod_20261210T174022Z.dump.age" },
      { key: "db-backups/20261211T041436Z/counts.age" },
    ],
    "db-backups/",
  );
  assert.equal(n.stamp, "20261210T174022Z");
});

await test("the alarm marker lives outside the dump namespace", async () => {
  const env = fakeEnv({ objects: [dump(hoursAgo(27))] });
  await run(env, now);
  const markers = env.puts.filter((p) => p.key.startsWith("_watchdog/alarm/"));
  assert.equal(markers.length, 1);
  assert.match(markers[0].key, /^_watchdog\/alarm\/.+\.json$/);
  assert.ok(!markers[0].key.startsWith("db-backups/"), "a marker under db-backups/ corrupts the alarm's own read");
  // The dispatch record lives outside the namespace too, for the same reason.
  const record = env.puts.find((p) => p.key === "_watchdog/state/dispatch.json");
  assert.ok(record, "the dispatch was recorded");
  assert.ok(!record.key.startsWith("db-backups/"));
});

await test("a marker already in the bucket does not make a fresh dump look stale", async () => {
  const env = fakeEnv({
    objects: [dump(hoursAgo(1)), { key: "_watchdog/alarm/20261211T050000Z.json" }],
  });
  const r = await run(env, now);
  assert.equal(r.action, "none");
  assert.equal(env.calls.length, 0);
});

await test("/check lists once per minute, not once per request", async () => {
  let lists = 0;
  // Real time: /check reads the clock itself, and a stamp built from the fake `now` is in the
  // future relative to it, which is now a dispatch rather than a quiet pass.
  const env = fakeEnv({ objects: [dump(hoursAgoReal(3))] });
  const list = env.BACKUPS.list;
  env.BACKUPS.list = async (arg) => {
    lists += 1;
    return list(arg);
  };
  _resetCheckCache();
  await worker.fetch(new Request("https://w.example/check"), env, {});
  const afterFirst = lists;
  await worker.fetch(new Request("https://w.example/check"), env, {});
  assert.ok(afterFirst >= 2, "two prefixes are listed on a miss");
  assert.equal(lists, afterFirst, "the second request inside the minute must not list again");
});

await test("/check does not cache an unreadable bucket", async () => {
  _resetCheckCache();
  const bad = fakeEnv({ listThrows: true });
  assert.equal((await worker.fetch(new Request("https://w.example/check"), bad, {})).status, 503);
  const good = fakeEnv({ objects: [dump(hoursAgoReal(3))] });
  const res = await worker.fetch(new Request("https://w.example/check"), good, {});
  assert.equal(res.status, 200);
  assert.equal((await res.json()).would, "none");
});

await test("the dispatch carries force, so the taken-today guard yields", async () => {
  const env = fakeEnv({ objects: [dump(hoursAgo(13))] });
  await run(env, now);
  assert.equal(env.calls.length, 1);
  const body = JSON.parse(env.calls[0].body);
  assert.deepEqual(body, { ref: "master", inputs: { force: true } });
});

await test("a dispatch that produced no dump alarms on the next tick", async () => {
  const env = fakeEnv({ objects: [dump(hoursAgo(20))] });
  await env.BACKUPS.put(
    "_watchdog/state/dispatch.json",
    JSON.stringify({ at: new Date(now.getTime() - 2 * 36e5).toISOString(), reason: "13h old" }),
  );
  const r = await run(env, now);
  assert.equal(r.action, "dispatch+raise");
  assert.match(r.reason, /recovery path/);
  const marker = env.puts.find((p) => p.key.startsWith("_watchdog/alarm/"));
  assert.ok(marker, "an alarm marker was written");
  assert.match(JSON.parse(marker.value).reason, /produced no verifiable dump/);
});

await test("a dispatch inside the grace window is not called a failure", async () => {
  const env = fakeEnv({ objects: [dump(hoursAgo(13))] });
  await env.BACKUPS.put(
    "_watchdog/state/dispatch.json",
    JSON.stringify({ at: new Date(now.getTime() - 10 * 60e3).toISOString(), reason: "13h old" }),
  );
  const r = await run(env, now);
  assert.equal(r.action, "dispatch");
  assert.equal(env.puts.filter((p) => p.key.startsWith("_watchdog/alarm/")).length, 0);
});

await test("a dump newer than the dispatch clears the recovery check", async () => {
  const env = fakeEnv({ objects: [dump(hoursAgo(1))] });
  await env.BACKUPS.put(
    "_watchdog/state/dispatch.json",
    JSON.stringify({ at: new Date(now.getTime() - 2 * 36e5).toISOString(), reason: "13h old" }),
  );
  const r = await run(env, now);
  assert.equal(r.action, "none");
  assert.equal(env.calls.length, 0);
});

await test("a future-dated key does not suppress the recovery alarm", async () => {
  const future = new Date(now.getTime() + 3 * 36e5).toISOString().replace(/[-:]/g, "").replace(/\.\d+Z$/, "Z");
  const env = fakeEnv({ objects: [dump(future)] });
  await env.BACKUPS.put(
    "_watchdog/state/dispatch.json",
    JSON.stringify({ at: new Date(now.getTime() - 2 * 36e5).toISOString(), reason: "13h old" }),
  );
  const r = await run(env, now);
  assert.equal(r.action, "dispatch+raise");
  assert.match(r.reason, /recovery path/);
});



await test("a retry does not move the escalation deadline", async () => {
  // The first dispatch was five hours ago and produced nothing; the Worker retried ten minutes
  // ago. If the deadline moved with the retry this would read as a recovery in progress and never
  // escalate - a broken recovery path that looks busy forever.
  const env = fakeEnv({ objects: [dump(hoursAgo(20))] });
  await env.BACKUPS.put(
    "_watchdog/state/dispatch.json",
    JSON.stringify({
      first_unresolved_at: new Date(now.getTime() - 5 * 36e5).toISOString(),
      latest_at: new Date(now.getTime() - 10 * 60e3).toISOString(),
      reason: "13h old",
    }),
  );
  const r = await run(env, now);
  assert.equal(r.action, "dispatch+raise");
  assert.match(r.reason, /300 minutes later/);
});

await test("recording a dispatch keeps the first attempt and moves only the latest", async () => {
  const env = fakeEnv({ objects: [dump(hoursAgo(13))] });
  const first = new Date(now.getTime() - 5 * 36e5).toISOString();
  await env.BACKUPS.put(
    "_watchdog/state/dispatch.json",
    JSON.stringify({ first_unresolved_at: first, latest_at: first, reason: "13h old" }),
  );
  await run(env, now);
  const written = env.puts.filter((p) => p.key === "_watchdog/state/dispatch.json").pop();
  const state = JSON.parse(written.value);
  assert.equal(state.first_unresolved_at, first, "the first attempt is unchanged");
  assert.equal(state.latest_at, now.toISOString(), "the latest attempt moved");
});

await test("a dump newer than the first attempt clears the incident", async () => {
  const env = fakeEnv({ objects: [dump(hoursAgo(1))] });
  await env.BACKUPS.put(
    "_watchdog/state/dispatch.json",
    JSON.stringify({
      first_unresolved_at: new Date(now.getTime() - 5 * 36e5).toISOString(),
      latest_at: new Date(now.getTime() - 5 * 36e5).toISOString(),
      reason: "13h old",
    }),
  );
  const r = await run(env, now);
  assert.equal(r.action, "none");
  const cleared = env.puts.filter((p) => p.key === "_watchdog/state/dispatch.json").pop();
  assert.equal(JSON.parse(cleared.value).first_unresolved_at, null);
});

await test("/check reports the recovery decision, not just the age", async () => {
  _resetCheckCache();
  // Age is fine (6h), the incident is not: the newest dump predates the first dispatch that never
  // produced anything. A dry run that reported only the age would say "none" and be wrong.
  const env = fakeEnv({ objects: [dump(hoursAgoReal(6))] });
  await env.BACKUPS.put(
    "_watchdog/state/dispatch.json",
    JSON.stringify({
      first_unresolved_at: new Date(realNow.getTime() - 5 * 36e5).toISOString(),
      latest_at: new Date(realNow.getTime() - 10 * 60e3).toISOString(),
      reason: "13h old",
    }),
  );
  const res = await worker.fetch(new Request("https://w.example/check"), env, {});
  const body = await res.json();
  assert.equal(body.would, "dispatch+raise");
  assert.equal(body.would_dispatch, true);
  assert.equal(body.would_raise, true);
  assert.match(body.recovery_failed, /recovery path/);
});

console.log(results.join("\n"));
console.log(`\n${results.filter((r) => r.startsWith("ok")).length}/${results.length} passed`);
