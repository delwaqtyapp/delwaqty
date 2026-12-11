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

import { DEFAULTS, newestDump, ageHours, decide, recoveryFailed } from "./logic.js";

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
    let lastDispatch = null;
    try {
      const record = await env.BACKUPS.get(`${CFG.statePrefix}dispatch.json`);
      if (record) {
        const parsed = JSON.parse(await record.text());
        const at = new Date(parsed.at);
        if (!Number.isNaN(at.getTime())) lastDispatch = at;
      }
    } catch (err) {
      lastDispatch = null;
    }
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
      lastDispatch,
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
  const recovery = recoveryFailed({ lastDispatch: state.lastDispatch, newest: state.newest, now });

  if (decision.action === "none" && !recovery) {
    return decision;
  }

  const d = await dispatchDump(env).catch((err) => ({ ok: false, status: 0, body: String(err) }));
  const dispatchNote = d.ok ? "dispatched" : `dispatch failed (${d.status} ${d.body})`;

  if (d.ok) {
    // Recorded so the next tick can ask whether this dispatch produced anything.
    try {
      await env.BACKUPS.put(
        `${CFG.statePrefix}dispatch.json`,
        JSON.stringify({ at: now.toISOString(), reason: recovery || decision.reason }),
        { httpMetadata: { contentType: "application/json" } },
      );
    } catch (err) {
      console.error("backup-watchdog: could not record the dispatch", String(err));
    }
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
    const body = {
      now: now.toISOString(),
      newest_stamp: state.newest ? state.newest.stamp : null,
      age_hours: state.age === null ? null : Number(state.age.toFixed(2)),
      dispatch_after_hours: CFG.dispatchAfterHours,
      raise_after_hours: CFG.raiseAfterHours,
      would: decision.action,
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
