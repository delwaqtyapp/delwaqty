// Pure decision logic for the backup watchdog. No bindings, no network, so it can be tested
// with `node logic.test.mjs`.

export const DEFAULTS = {
  prefix: "db-backups/",
  // Deliberately NOT under db-backups/. The alarm workflow on master takes the last sorted
  // child prefix of db-backups/ without checking that it is a timestamp, and "_alarm" sorts
  // after every digit, so a marker inside that namespace makes the freshness read see a
  // prefix that is not a dump. Outside it, no marker can be mistaken for one.
  markerPrefix: "_watchdog/alarm/",
  dispatchAfterHours: 12,
  raiseAfterHours: 26,
};

// A stored dump lives at `<prefix><stamp>/prod_<stamp>.dump.age`, stamp is `YYYYMMDDTHHMMSSZ`.
const STAMP = /^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$/;

export function stampToDate(stamp) {
  const m = STAMP.exec(stamp || "");
  if (!m) return null;
  const [, y, mo, d, h, mi, s] = m;
  const t = Date.UTC(+y, +mo - 1, +d, +h, +mi, +s);
  return Number.isFinite(t) ? new Date(t) : null;
}

// objects: [{ key, uploaded }] as returned by an R2 list with the dump prefix.
// Returns the newest dump stamp, or null when the bucket holds no dump at all.
export function newestDump(objects, prefix = DEFAULTS.prefix) {
  let best = null;
  for (const o of objects || []) {
    const key = o && o.key ? o.key : "";
    if (!key.startsWith(prefix) || !key.endsWith(".dump.age")) continue;
    // A dump is `<prefix><stamp>/prod_<stamp>.dump.age`, with all three parts agreeing.
    // Anything else under the prefix is a stray key and is not evidence of a backup: a
    // directory that is not a stamp, a dump file named for a different stamp, a marker left
    // behind by something else. The bucket is the only place that decides freshness, so the
    // reader must not trust the shape of what it finds there.
    const rest = key.slice(prefix.length);
    const parts = rest.split("/");
    if (parts.length !== 2) continue;
    const [stamp, file] = parts;
    if (file !== `prod_${stamp}.dump.age`) continue;
    const when = stampToDate(stamp);
    if (!when) continue;
    if (!best || when > best.when) best = { stamp, when, key };
  }
  return best;
}

export function ageHours(now, when) {
  return (now.getTime() - when.getTime()) / 36e5;
}

// The decision. `age` is null when the bucket holds no dump at all - which is stale by
// definition, not fresh, and must never be read as "nothing to do".
export function decide({ age, dispatchAfterHours, raiseAfterHours }) {
  const cfg = {
    dispatchAfterHours: dispatchAfterHours ?? DEFAULTS.dispatchAfterHours,
    raiseAfterHours: raiseAfterHours ?? DEFAULTS.raiseAfterHours,
  };
  if (age === null || age === undefined || Number.isNaN(age)) {
    return { action: "dispatch+raise", reason: "no dump found in the bucket" };
  }
  if (age >= cfg.raiseAfterHours) {
    return { action: "dispatch+raise", reason: `newest dump is ${age.toFixed(1)}h old, at or past ${cfg.raiseAfterHours}h` };
  }
  if (age >= cfg.dispatchAfterHours) {
    return { action: "dispatch", reason: `newest dump is ${age.toFixed(1)}h old, at or past ${cfg.dispatchAfterHours}h` };
  }
  return { action: "none", reason: `newest dump is ${age.toFixed(1)}h old` };
}
