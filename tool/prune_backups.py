#!/usr/bin/env python3
"""Retention for the off-project backup archive (R2, prefix db-backups/).

The policy, in one sentence: every nightly dump is kept for 14 days, and the newest
dump of each ISO week is kept for 42 days.

The two rules overlap on purpose, and the overlap is where a naive implementation
deletes something it meant to keep. On day 15 a dump that happens to be its week's
newest must survive and a dump that is not must go, so the decision is made once per
dump, in one function, from the timestamps in the listing.

What this program will not do, whatever the listing says:
  * delete the newest dump in the archive, at any age. A bucket that stopped being
    written to must not eventually delete its last backup and leave production with
    nothing; the retention window is a rule about old copies, not about the last one.
  * delete anything newer than the nightly window. If the arithmetic ever produces
    that, the arithmetic is wrong and the run stops.
  * empty the archive, or delete more than half of it in one pass.
  * act on a listing it does not fully understand: a key that is not exactly
    db-backups/<stamp>/prod_<stamp>.<kind>, or a stamp missing one of its three files
    (the dump uploads as a set; a set of two is a half-finished upload, and a
    half-finished upload is the last copy of nothing).

It deletes nothing itself. It prints the plan, writes the keys it would delete to
--delete-file, and exits 0 with a plan or 2 with a refusal. The step that runs it is
the only thing holding a credential.
"""

import argparse
import json
import re
import sys
from datetime import datetime, timedelta, timezone

NIGHTLY_DAYS = 14
WEEKLY_DAYS = 42
KINDS = frozenset({"dump.age", "counts.age", "sha256"})

KEY_RE = re.compile(
    r"^db-backups/(?P<stamp>\d{8}T\d{6}Z)/prod_(?P=stamp)\.(?P<kind>dump\.age|counts\.age|sha256)$"
)


def age_text(age):
    """Ages as a person reads them: 14d04h, not "14 days" for something 14.2 days old.

    The delete list prints ages, and an age that rounds down to the window it was deleted
    past reads as a bug in the program rather than a boundary in the policy.
    """
    hours = int(age.total_seconds() // 3600)
    return "%dd%02dh" % (hours // 24, hours % 24)


class Refusal(Exception):
    """The listing or the resulting plan is not something this program will act on."""


def parse_ts(value):
    text = str(value).strip().replace("Z", "+00:00")
    when = datetime.fromisoformat(text)
    if when.tzinfo is None:
        when = when.replace(tzinfo=timezone.utc)
    return when.astimezone(timezone.utc)


class DumpSet:
    """The three objects one nightly dump writes, treated as one thing."""

    def __init__(self, stamp):
        self.stamp = stamp
        self.kinds = set()
        self.when = None
        self.keys = []

    @property
    def complete(self):
        return self.kinds == KINDS

    def week(self):
        iso = self.when.isocalendar()
        return (iso[0], iso[1])


def load_objects(payload):
    if isinstance(payload, dict):
        payload = payload.get("Contents") or payload.get("objects") or []
    if not isinstance(payload, list):
        raise Refusal("the object listing is not a list of objects.")
    objects = []
    for item in payload:
        if not isinstance(item, dict) or "Key" not in item or "LastModified" not in item:
            raise Refusal("an entry in the listing has no Key and LastModified: %r" % (item,))
        objects.append((str(item["Key"]), parse_ts(item["LastModified"])))
    return objects


def group(objects):
    sets = {}
    for key, when in objects:
        match = KEY_RE.match(key)
        if not match:
            raise Refusal(
                "a key is not the shape this program understands, so nothing is deleted: %r" % key
            )
        dump = sets.setdefault(match.group("stamp"), DumpSet(match.group("stamp")))
        dump.kinds.add(match.group("kind"))
        dump.keys.append(key)
        dump.when = when if dump.when is None else max(dump.when, when)
    return list(sets.values())


def select(objects, now):
    """Return (keep, delete) as lists of (DumpSet, reason). Raises Refusal."""
    if not objects:
        raise Refusal(
            "the listing is empty. Either the archive is empty or the read failed; "
            "neither is a reason to run a delete step."
        )
    dumps = group(objects)
    for dump in dumps:
        if not dump.complete:
            raise Refusal(
                "dump %s has only %s of the three files it uploads as a set; a partial "
                "upload is not something to prune around." % (dump.stamp, sorted(dump.kinds))
            )
        if dump.when > now + timedelta(minutes=5):
            raise Refusal(
                "dump %s is dated %s, after now (%s). A clock disagreement would make "
                "every dump look old, so the run stops."
                % (dump.stamp, dump.when.isoformat(), now.isoformat())
            )

    ordered = sorted(dumps, key=lambda d: (d.when, d.stamp), reverse=True)
    newest = ordered[0]
    week_newest = {}
    for dump in ordered:  # newest first, so the first of each week is its newest
        week_newest.setdefault(dump.week(), dump)

    keep, delete = [], []
    for dump in ordered:
        age = now - dump.when
        if dump is newest:
            keep.append((dump, "the newest dump in the archive, whatever its age"))
            continue
        week = dump.week()
        if week_newest[week] is dump:
            if age <= timedelta(days=WEEKLY_DAYS):
                keep.append(
                    (dump, "newest of ISO week %d-W%02d, %s old (weekly window %dd)"
                     % (week[0], week[1], age_text(age), WEEKLY_DAYS))
                )
            else:
                delete.append(
                    (dump, "newest of ISO week %d-W%02d but %s old (weekly window %dd)"
                     % (week[0], week[1], age_text(age), WEEKLY_DAYS))
                )
        else:
            if age <= timedelta(days=NIGHTLY_DAYS):
                keep.append((dump, "%s old (nightly window %dd)" % (age_text(age), NIGHTLY_DAYS)))
            else:
                delete.append(
                    (dump, "%s old and not its week's newest (nightly window %dd)"
                     % (age_text(age), NIGHTLY_DAYS))
                )

    for dump, _ in delete:
        if dump is newest:
            raise Refusal("internal: the newest dump reached the delete list. Nothing is deleted.")
        if now - dump.when <= timedelta(days=NIGHTLY_DAYS):
            raise Refusal(
                "internal: dump %s is inside the nightly window and reached the delete "
                "list. Nothing is deleted." % dump.stamp
            )
    if not keep:
        raise Refusal("the plan would empty the archive. Nothing is deleted.")
    if len(delete) * 2 > len(dumps):
        raise Refusal(
            "the plan would delete %d of %d dumps, more than half. That is more often a "
            "listing problem than an archive that grew this way - but a long gap in dumping "
            "produces the same shape, and then this guard is doing exactly its job. Nothing is "
            "deleted either way: read the listing and decide, and the next run plans the same "
            "thing."
            % (len(delete), len(dumps))
        )
    return keep, delete


def report(keep, delete, now):
    lines = ["retention plan at %s: %d dump(s) kept, %d deleted" % (now.isoformat(), len(keep), len(delete))]
    for dump, reason in keep:
        lines.append("  keep   %s  %s" % (dump.stamp, reason))
    for dump, reason in delete:
        lines.append("  delete %s  %s" % (dump.stamp, reason))
    return "\n".join(lines)


# --- self-test -------------------------------------------------------------------
# Table-driven over fixed keys, including the cases that made the rules necessary:
# the week's newest inside the nightly window, a dump just past it that is not, a
# week's newest past the weekly window, and an archive that has stopped being written
# to, whose last dump must survive its own age.
def self_test():
    now = datetime(2026, 12, 10, 3, 0, tzinfo=timezone.utc)

    def dump(stamp, days, complete=True):
        when = (now - timedelta(days=days)).isoformat().replace("+00:00", "Z")
        kinds = ["dump.age", "counts.age", "sha256"] if complete else ["dump.age", "counts.age"]
        return [
            {"Key": "db-backups/%s/prod_%s.%s" % (stamp, stamp, kind), "LastModified": when}
            for kind in kinds
        ]

    def run(name, objects, expect_keep, expect_delete, expect_refusal=None):
        try:
            keep, delete = select(load_objects(objects), now)
        except Refusal as refusal:
            if expect_refusal is None:
                return "FAIL %s: refused unexpectedly (%s)" % (name, refusal)
            if expect_refusal not in str(refusal):
                return "FAIL %s: refused for the wrong reason (%s)" % (name, refusal)
            return None
        if expect_refusal is not None:
            return "FAIL %s: expected a refusal, got a plan" % name
        kept = sorted(d.stamp for d, _ in keep)
        deleted = sorted(d.stamp for d, _ in delete)
        if kept != sorted(expect_keep) or deleted != sorted(expect_delete):
            return "FAIL %s: kept %s deleted %s; expected kept %s deleted %s" % (
                name, kept, deleted, sorted(expect_keep), sorted(expect_delete))
        return None

    failures = []

    def check(*args, **kwargs):
        result = run(*args, **kwargs)
        if result:
            failures.append(result)

    # now is a Thursday. 2026-11-23 is the Monday of ISO week 48, 2026-11-24 its Tuesday.
    assert now.weekday() == 3
    monday = "20261123T030000Z"   # ISO W48, only dump that week, 17 days old
    tuesday = "20261124T030000Z"  # ISO W48, 16 days old, not the week's newest
    check("week's newest inside the weekly window survives the nightly window",
          dump(monday, 17), [monday], [])
    check("the same week's older dump does not survive",
          dump(monday, 17) + dump(tuesday, 16), [tuesday], [monday])
    check("a week's newest past the weekly window goes",
          dump("20261028T030000Z", 43) + dump("20261209T030000Z", 1),
          ["20261209T030000Z"], ["20261028T030000Z"])
    check("the newest dump outlives its own age when the archive stopped growing",
          dump("20261011T030000Z", 60) + dump("20260901T030000Z", 100),
          ["20261011T030000Z"], ["20260901T030000Z"])
    check("everything inside the nightly window is kept",
          dump("20261209T030000Z", 1) + dump("20261205T030000Z", 5) + dump("20261201T030000Z", 9),
          ["20261209T030000Z", "20261205T030000Z", "20261201T030000Z"], [])
    check("two dumps in one old week: the newer stays until the weekly window ends",
          dump("20261117T030000Z", 23) + dump("20261116T030000Z", 24),
          ["20261117T030000Z"], ["20261116T030000Z"])
    check("an empty listing is a refusal, not an empty plan", [], [], [],
          expect_refusal="the listing is empty")
    check("a key of the wrong shape is a refusal",
          dump("20261209T030000Z", 1) + [{"Key": "db-backups/notes.txt", "LastModified": "2026-12-01T00:00:00Z"}],
          [], [], expect_refusal="not the shape this program understands")
    check("a stamp whose filename does not match its prefix is a refusal",
          [{"Key": "db-backups/20261209T030000Z/prod_20261208T030000Z.dump.age",
            "LastModified": "2026-12-09T03:00:00Z"}],
          [], [], expect_refusal="not the shape this program understands")
    check("a half-uploaded dump is a refusal",
          dump("20261209T030000Z", 1) + dump("20261101T030000Z", 39, complete=False),
          [], [], expect_refusal="only")
    check("a dump dated in the future is a refusal",
          dump("20261209T030000Z", 1) + dump("20261220T030000Z", -10),
          [], [], expect_refusal="after now")
    check("deleting more than half the archive is a refusal",
          dump("20261209T030000Z", 1) + dump("20261208T030000Z", 2)
          + dump("20260901T030000Z", 100) + dump("20260801T030000Z", 131)
          + dump("20260701T030000Z", 162),
          [], [], expect_refusal="more than half")

    if failures:
        print("\n".join(failures))
        print("self-test: %d of %d cases failed" % (len(failures), 12))
        return 1
    print("self-test: 12 of 12 cases passed")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--self-test", action="store_true", help="run the fixed-key cases and exit")
    parser.add_argument("--objects", help="JSON listing of the bucket (aws s3api list-objects-v2 --output json)")
    parser.add_argument("--now", help="the time to plan against, ISO 8601 (default: now)")
    parser.add_argument("--delete-file", help="write the keys to delete here, one per line")
    args = parser.parse_args(argv)

    if args.self_test:
        return self_test()
    if not args.objects:
        parser.error("--objects is required unless --self-test is given")

    now = parse_ts(args.now) if args.now else datetime.now(timezone.utc)
    with open(args.objects, "r", encoding="utf-8") as handle:
        text = handle.read()
    # aws prints nothing, or the word None, for an empty result set; neither is JSON, and
    # both mean "no objects", which is a refusal the operator should read as one.
    payload = [] if text.strip() in ("", "None", "null") else json.loads(text)
    try:
        keep, delete = select(load_objects(payload), now)
    except Refusal as refusal:
        print("REFUSING: %s" % refusal, file=sys.stderr)
        print("nothing was deleted", file=sys.stderr)
        return 2

    print(report(keep, delete, now))
    keys = [key for dump, _ in delete for key in sorted(dump.keys)]
    if args.delete_file:
        with open(args.delete_file, "w", encoding="utf-8") as handle:
            for key in keys:
                handle.write(key + "\n")
    print("would delete %d object(s) across %d dump(s)" % (len(keys), len(delete)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
