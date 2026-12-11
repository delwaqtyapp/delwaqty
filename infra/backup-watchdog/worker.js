// Backup watchdog: keeps a nightly dump from quietly ageing out when GitHub's scheduler drops
// its fires. Not deployed. See README.md for the deploy steps and what each one costs.
//
// Two things it does, both on the same hourly tick:
//   1. dispatch the dump workflow when the newest object is older than DISPATCH_AFTER_HOURS;
//   2. raise, when the newest object is older than RAISE_AFTER_HOURS, or when the dispatch it
//      just attempted failed.
//
// The read-only route answers "how old is the newest backup" with no credential at all, which
// is the question that has to be answerable from anywhere when something is wrong.

import { DEFAULTS, newestDump, ageHours, decide, recoveryFailed, recovered, nextDispatchState } from "./logic.js";

const CFG = {
  prefix: DEFAULTS.prefix,
  alarmMarkerPrefix: DEFAULTS.markerPrefix,
  dispatchAfterHours: 12,
  raiseAfterHours: 26,
  repo: "delwaqtyapp/delwaqty",
  workflowFile: "nightly-pg-dump.yml",
  ref: "master",
  // /check is public and every call costs a listing, so a caller would otherwise decide what we
  // spend. One answer per minute per isolate is enough for a question whose subject changes
  // once a night.
  checkCacheMs: 60_000,
  // Where the Worker records the dispatch it sent, so the next tick can ask whether it produced
  // anything. Outside db-backups/, like the alarm marker, so it can never be read as a dump.
  statePrefix: "_watchdog/state/",
};

async function listAll(env, prefix) {
  const objects = [];
  let cursor;
  do {
    const page = await env.BACKUPS.list({ prefix, cursor });
    for (const o of page.objects) objects.push({ key: o.key, uploaded: o.uploaded });
    cursor = page.truncated ? page.cursor : undefined;
  } while (cursor);
  return objects;
}

// Reading the bucket is the one step whose failure must not be silent: if R2 cannot be read we
// do not know whether a backup exists, so we say so and we still try to make one.
async function readState(env, now) {
  try {
    const objects = await listAll(env, CFG.prefix);
    const newest = newestDump(objects, CFG.prefix);
    // The dispatch we sent last, if any. A failed read here is not a failed backup, so it is
    // swallowed: the age question is answered either way, and a missing record only means the
    // recovery check has nothing to compare.
    let dispatchState = null;
    try {
      const record = await env.BACKUPS.get(`${CFG.statePrefix}dispatch.json`);
      if (record) dispatchState = JSON.parse(await record.text());
    } catch (err) {
      dispatchState = null;
    }
    // `at` is the shape an earlier build wrote; it is read as the first unresolved attempt so an
    // upgrade does not lose an incident that is already open.
    const firstUnresolvedAt = dispatchState
      ? dispatchState.first_unresolved_at || dispatchState.at
      : null;
    const firstUnresolved = firstUnresolvedAt ? new Date(firstUnresolvedAt) : null;
    const latestAttempt = dispatchState && dispatchState.latest_at ? new Date(dispatchState.latest_at) : firstUnresolved;
    const markers = await listAll(env, CFG.alarmMarkerPrefix);
    const alarm = markers
      .filter((o) => o.key.endsWith(".json"))
      .sort((a, b) => String(a.key).localeCompare(String(b.key)))
      .pop();
    return {
      ok: true,
      newest,
      age: newest ? ageHours(now, newest.when) : null,
      lastAlarm: alarm ? alarm.key.slice(CFG.alarmMarkerPrefix.length) : null,
      firstUnresolved,
      latestAttempt,
    };
  } catch (err) {
    return { ok: false, error: String((err && err.message) || err) };
  }
}

async function dispatchDump(env) {
  const res = await fetch(
    `https://api.github.com/repos/${CFG.repo}/actions/workflows/${CFG.workflowFile}/dispatches`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.GITHUB_TOKEN}`,
        Accept: "application/vnd.github+json",
        "Content-Type": "application/json",
        "User-Agent": "delwaqty-backup-watchdog",
      },
      // `force` is what makes the taken-today guard yield: without it a day that already has a
      // dump answers 204 and takes nothing, which is a recovery that never ran.
      body: JSON.stringify({ ref: CFG.ref, inputs: { force: true } }),
    },
  );
  // 204 is the only success. Everything else is a dispatch that did not happen.
  return { ok: res.status === 204, status: res.status, body: res.ok ? "" : (await res.text()).slice(0, 200) };
}

// Recording a dispatch never moves the first unresolved attempt. That is the whole point: a retry
// updates `latest_at` and leaves the deadline alone.
async function recordDispatch(env, now, reason) {
  let previous = null;
  try {
    const record = await env.BACKUPS.get(`${CFG.statePrefix}dispatch.json`);
    if (record) previous = JSON.parse(await record.text());
  } catch (err) {
    previous = null;
  }
  try {
    await env.BACKUPS.put(
      `${CFG.statePrefix}dispatch.json`,
      JSON.stringify(nextDispatchState({ previous, now, reason })),
      { httpMetadata: { contentType: "application/json" } },
    );
  } catch (err) {
    console.error("backup-watchdog: could not record the dispatch", String(err));
  }
}

// A credible dump arrived after the first unresolved attempt: the incident is over.
async function clearDispatch(env) {
  try {
    await env.BACKUPS.put(
      `${CFG.statePrefix}dispatch.json`,
      JSON.stringify({ first_unresolved_at: null, latest_at: null, reason: "recovered" }),
      { httpMetadata: { contentType: "application/json" } },
    );
  } catch (err) {
    console.error("backup-watchdog: could not clear the dispatch record", String(err));
  }
}

async function raise(env, now, why, state) {
  // The marker is written to R2 first: it needs no token, so it still lands when the GitHub
  // side is the thing that is broken.
  const stamp = now.toISOString().replace(/[-:]/g, "").replace(/\.\d+Z$/, "Z");
  const marker = {
    raised_at: now.toISOString(),
    reason: why,
    newest_stamp: state && state.newest ? state.newest.stamp : null,
    age_hours: state && state.age !== null && state.age !== undefined ? Number(state.age.toFixed(2)) : null,
    r2_readable: Boolean(state && state.ok),
  };
  try {
    await env.BACKUPS.put(`${CFG.alarmMarkerPrefix}${stamp}.json`, JSON.stringify(marker), {
      httpMetadata: { contentType: "application/json" },
    });
  } catch (err) {
    console.error("backup-watchdog: could not write the alarm marker", String(err));
  }
  console.error("backup-watchdog: RAISED", JSON.stringify(marker));
  return marker;
}

// One cached answer per isolate. Best effort by nature: isolates are short-lived and there is
// one per location, so this bounds the cost of a caller hammering /check rather than
// guaranteeing a single listing a minute globally.
let checkCache = { at: 0, body: null };

async function run(env, now = new Date()) {  const state = await readState(env, now);

  if (!state.ok) {
    // R2 unreadable. We cannot tell fresh from stale, so we act as if stale and say so.
    const d = await dispatchDump(env).catch((err) => ({ ok: false, status: 0, body: String(err) }));
    if (!d.ok) {
      await raise(env, now, `R2 unreadable (${state.error}) and the dispatch failed (${d.status})`, state);
      throw new Error(`backup-watchdog: R2 unreadable and dispatch failed: ${state.error} / ${d.status}`);
    }
    // An accepted dispatch on an unreadable bucket is still a dispatch: it has to be recorded, or
    // the next tick has nothing to measure the recovery against and a recovery that never lands
    // stays invisible.
    await recordDispatch(env, now, `R2 unreadable (${state.error})`);
    await raise(env, now, `R2 unreadable (${state.error}); dispatched a dump instead of guessing`, state);
    return { action: "dispatch+raise", reason: "R2 unreadable" };
  }

  const decision = decide({
    age: state.age,
    dispatchAfterHours: CFG.dispatchAfterHours,
    raiseAfterHours: CFG.raiseAfterHours,
  });

  // A DISPATCH WE SENT IS NOT A BACKUP WE HAVE. This is checked before the age, and it does not
  // care what the newest key says: if the dump we asked for has not arrived, the recovery path is
  // broken and that is louder than any age.
  // A dump that answers the first unresolved attempt closes the incident; until then every retry
  // measures against that first attempt, never against itself.
  if (recovered({ firstUnresolved: state.firstUnresolved, newest: state.newest, now })) {
    await clearDispatch(env);
    state.firstUnresolved = null;
  }
  const recovery = recoveryFailed({
    firstUnresolved: state.firstUnresolved,
    newest: state.newest,
    now,
  });

  if (decision.action === "none" && !recovery) {
    return decision;
  }

  const d = await dispatchDump(env).catch((err) => ({ ok: false, status: 0, body: String(err) }));
  const dispatchNote = d.ok ? "dispatched" : `dispatch failed (${d.status} ${d.body})`;

  if (d.ok) {
    // Recorded so a later tick can ask whether this dispatch produced anything. A retry updates
    // the latest attempt only; the deadline stays where the first unresolved attempt put it.
    await recordDispatch(env, now, recovery || decision.reason);
  }

  if (recovery) {
    await raise(env, now, `${recovery}; ${dispatchNote}`, state);
    return { action: "dispatch+raise", reason: `${recovery}; ${dispatchNote}` };
  }

  if (decision.action === "dispatch+raise" || !d.ok) {
    // A dispatch that did not happen is an alarm condition on its own: at that point nothing
    // is going to make a new backup, and waiting for the next tick to say so wastes an hour.
    await raise(env, now, `${decision.reason}; ${dispatchNote}`, state);
    return { action: "dispatch+raise", reason: `${decision.reason}; ${dispatchNote}` };
  }

  return { action: "dispatch", reason: `${decision.reason}; ${dispatchNote}` };
}

export default {
  async scheduled(event, env, ctx) {
    // waitUntil keeps the invocation alive for the whole decision.
    ctx.waitUntil(
      run(env).catch((err) => {
        // A thrown error is the only signal left when every channel is down, so let it show.
        console.error("backup-watchdog: run failed", String(err));
        throw err;
      }),
    );
  },

  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (url.pathname !== "/check") {
      return new Response("backup-watchdog: GET /check\n", { status: 404 });
    }
    const now = new Date();
    if (checkCache.body && now.getTime() - checkCache.at < CFG.checkCacheMs) {
      return Response.json(checkCache.body, {
        status: 200,
        headers: { "Cache-Control": "public, max-age=60", "X-Check-Cache": "hit" },
      });
    }
    const state = await readState(env, now);
    if (!state.ok) {
      // Never 200 with an unknown age: an unreachable bucket is not a fresh backup. And never
      // cached: the answer has to be able to change the moment the bucket comes back.
      return Response.json(
        { now: now.toISOString(), error: "r2_unreadable", detail: state.error },
        { status: 503, headers: { "Cache-Control": "no-store" } },
      );
    }
    const decision = decide({
      age: state.age,
      dispatchAfterHours: CFG.dispatchAfterHours,
      raiseAfterHours: CFG.raiseAfterHours,
    });
    // A dry run that omits the recovery decision cannot tell you what the real run will do: an
    // incident can be open while the age looks fine, because a future-dated key is not an age.
    const recovery = recoveryFailed({
      firstUnresolved: state.firstUnresolved,
      newest: state.newest,
      now,
    });
    const wouldDispatch = Boolean(recovery) || decision.action !== "none";
    const body = {
      now: now.toISOString(),
      newest_stamp: state.newest ? state.newest.stamp : null,
      age_hours: state.age === null ? null : Number(state.age.toFixed(2)),
      dispatch_after_hours: CFG.dispatchAfterHours,
      raise_after_hours: CFG.raiseAfterHours,
      would: recovery ? "dispatch+raise" : decision.action,
      would_dispatch: wouldDispatch,
      would_raise: Boolean(recovery) || decision.action === "dispatch+raise",
      recovery_failed: recovery,
      first_unresolved_at: state.firstUnresolved ? state.firstUnresolved.toISOString() : null,
      latest_dispatch_at: state.latestAttempt ? state.latestAttempt.toISOString() : null,
      // A dispatch that is accepted but fails as a run still raises on the tick after it, which
      // this route cannot see. `would_raise` is what this tick knows, not a promise.
      last_alarm: state.lastAlarm,
    };
    checkCache = { at: now.getTime(), body };
    // 200 means the bucket was read and the age is known, not that the age is good: the verdict
    // is in the body, and `would` says what the next tick will do.
    return Response.json(body, {
      status: 200,
      headers: { "Cache-Control": "public, max-age=60", "X-Check-Cache": "miss" },
    });
  },
};

export { run, CFG };
export function _resetCheckCache() { checkCache = { at: 0, body: null }; }
