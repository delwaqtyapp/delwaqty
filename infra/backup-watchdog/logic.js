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
  if (!Number.isFinite(t)) return null;
  const parsed = new Date(t);
  // DATE.UTC NORMALISES OUT-OF-RANGE FIELDS, so a shape check is not a parse: month 13 becomes
  // the next January, day 99 rolls into a later month, and 20261399T995959Z becomes a real
  // instant in 2027. That instant would then be "the newest dump", and because the age here is
  // computed from the stamp, a future one makes the age negative and `decide` answers "none" -
  // the check turning itself off and saying nothing. So the parsed instant is formatted back and
  // must equal the name: only a stamp that round-trips is a dump.
  const p2 = (n) => String(n).padStart(2, "0");
  const back =
    `${String(parsed.getUTCFullYear()).padStart(4, "0")}${p2(parsed.getUTCMonth() + 1)}` +
    `${p2(parsed.getUTCDate())}T${p2(parsed.getUTCHours())}${p2(parsed.getUTCMinutes())}` +
    `${p2(parsed.getUTCSeconds())}Z`;
  return back === stamp ? parsed : null;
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
  // A NEGATIVE AGE IS NEVER FRESHNESS. A stamp an hour ahead round-trips perfectly - it is a real
  // date - so the round trip cannot catch it, and `age >= 12` is false for it, which reads as
  // fresh and turns the check off exactly the way an impossible date did. Whatever produces it, a
  // dump dated in the future is a reason to distrust the bucket, not a reason to relax.
  if (age < 0) {
    return {
      action: "dispatch",
      reason: `newest dump is dated ${Math.abs(age).toFixed(1)}h in the future, so its age is not a measurement`,
    };
  }
  if (age >= cfg.raiseAfterHours) {
    return { action: "dispatch+raise", reason: `newest dump is ${age.toFixed(1)}h old, at or past ${cfg.raiseAfterHours}h` };
  }
  if (age >= cfg.dispatchAfterHours) {
    return { action: "dispatch", reason: `newest dump is ${age.toFixed(1)}h old, at or past ${cfg.dispatchAfterHours}h` };
  }
  return { action: "none", reason: `newest dump is ${age.toFixed(1)}h old` };
}
