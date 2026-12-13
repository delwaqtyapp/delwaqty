#!/usr/bin/env python3
"""Report whether an apply would strand a migration below the registry high-water.

This is a check, not a gate. `tool/apply_migration.py` does not call it and nothing in the
repository runs it for you: an apply that skips it proceeds. Run it on the exact files you
are about to submit, read the output, and decide. The runbook says the same in the same
words, because a document that tells an operator they are protected when they are not is
worse than no document.

What it reports. Production's high-water is a number, and the applier will not apply a file
whose number is at or below it: `plan()` gives that file the reason "at or below the
registry high-water" and skips it, and the guard inside the batch raises the same thing.
Nothing fails loudly, so a migration that merges after the mark has moved past it is work
that never happens - 971 (PR #1015) sat below the mark while a backlog through 1000 was
being planned. Two findings come out of that:

  * a migration at or below the live high-water with no registry row, in the batch named on
    the command line or, when none is named, in the whole directory;
  * a migration named with --require (971 by default) that is not in this checkout, because
    then the apply is running before the file it waits for has merged.

A migration's identity is its number and any letters attached to it, exactly as
tool/check_migration_numbers.py defines it: 424a_x.sql and 424b_y.sql are two migrations,
and neither is 424. Filenames are discovered by that same rule, so letter-suffixed files are
checked rather than silently skipped, and a recorded `424a` does not vouch for `424b`.

What it never does: write. The connection is opened with default_transaction_read_only=on,
the session is checked with SHOW transaction_read_only, and the only statement sent is a
SELECT against the registry.

What it needs: psycopg2, and a read-only connection string through --dsn or PREFLIGHT_DSN.
There is no default target and no fallback to DATABASE_URL. If psycopg2 is missing the check
refuses instead of passing, because without the registry it can only guess.

Three files are deliberately not registry-tracked and are never reported: 000_baseline.sql,
the 301-326 geo seeds, and 588_sweep_grants_destructive.sql. A check that cries wolf about
files that were never meant to be recorded gets switched off, and then it checks nothing.

The migrations already known to be below the mark with no registry row on 2026-12-07 are
listed below as KNOWN_BELOW_MARK, each with its reason. The list lives in this file rather
than in a data file on purpose: it may only shrink, and adding a number to it to quiet a new
finding has to show up as a change to code that a reviewer can see. An entry that is now
recorded, or whose file is gone, is itself a finding.

The pass gate. A production apply pass has a top: the highest number it would apply. The
applier skips by number, so once the registry records that top, a lower number with no file is
not refused later and not flagged - it is never run, silently. So a pass does not start while
any allocated number below its top is unlanded. Allocations are read from
tool/open_allocations.txt, one per line as `1005 | who | why`; an allocation below the pass top
with no migration in the directory is a finding, and a missing allocation file is a finding
too, because a gate that runs without its list passes while checking nothing.
"""

import argparse
import os
import re
import sys
from pathlib import Path

MIGRATIONS = Path("supabase/migrations")
LEDGER = "supabase_migrations.schema_migrations"
ALLOCATIONS = Path(__file__).resolve().parent / "open_allocations.txt"

# A migration's identity: leading digits plus any letters attached to them.
NUMBER_RE = re.compile(r"^(\d+)([A-Za-z]*)_")

# Keyed by identity, not by number: a suffixed file is a different migration, and 301a_x.sql
# is not the geo seed 301_geo_seed_01.sql.
BY_DESIGN_IDENTITIES = {(0, "")} | {(number, "") for number in range(301, 327)} | {(588, "")}

# Below the mark, no registry row, 2026-12-07. Shrink only: see the docstring.
KNOWN_BELOW_MARK = {
    (721, ""): "products category trigger; absent from production",
    (788, ""): "delivery recipient contact; 1 of 5 objects present",
    (790, ""): "captain onboarding trust; 1 of 40 objects present",
    (791, ""): "captain expiry and holds; 3 of 19 present",
    (794, ""): "receiver resolver role gate; present by name, body unverified",
    (796, ""): "cashier_create_shop; absent",
    (797, ""): "users insert guard; present by name, body unverified",
    (798, ""): "audit tail; 4 of 5 present",
    (803, ""): "exec grant and write gates; 15 of 17 present",
    (830, ""): "settlement sweep; present by name, body unverified",
    (835, ""): "resolve merchant shop lock; present by name, body unverified",
    (837, ""): "shift float correction; never ran - both pinned pre-images are what production has",
    (840, ""): "search_path hardening; never ran - all four functions carry search_path=public, "
         "not 'public', 'pg_temp' (read from production 2026-12-07)",
    (851, ""): "wallet accounting; absent",
    (854, ""): "captain open obligations; absent",
    (855, ""): "insurance owner adjust; absent",
    (856, ""): "the six-argument cashier_daily_close arrives from 984, which drops the "
         "five-argument one and creates it with 856's body byte for byte: the applied "
         "batch must reach 984. 856 stays out of the chain (Main, 2026-12-07)",
    (858, ""): "cashier pull available only; present by name, body unverified",
    (860, ""): "admin region scope default; production still has 'descendants'",
    (861, ""): "driver block reason; absent",
    (863, ""): "driver documents bucket policies; present",
    (864, ""): "postgis view grants; grants only, one audit table absent",
    (865, ""): "incremental pull; 1 of 4 present",
    (872, ""): "id card approval grants badge; present by name, body unverified",
    (873, ""): "id verification customer only; present by name, body unverified",
    (874, ""): "work request region fail closed; present by name, body unverified",
    (875, ""): "admin default permissions by level; absent",
    (876, ""): "admin multi role and denials; absent",
}


# A carrier claim has to name a file and a line, and this gate resolves both. A claim
# that does not resolve prints as unresolved rather than as a fact, because a gate that
# can print a carrier nobody can point to will do it again: KNOWN_BELOW_MARK used to say
# 856 was "carried by 878", which was false, and nothing in the gate could tell.
CARRIERS = {
    (856, ""): ("984_cashier_returns_gap_restore.sql", 759),
}


def resolve_carrier(ident, directory=MIGRATIONS):
    """(note, problem) for one carrier claim.

    note is what to print beside the entry, and is empty when the identity makes no
    claim. problem is set when a claim does not resolve: the file is missing, the line
    is past the end, or the line does not define or drop a function.
    """
    claim = CARRIERS.get(ident)
    if claim is None:
        return "", None
    filename, line = claim
    path = Path(directory) / filename
    if not path.exists():
        return "", ("the carrier claim for %s names %s, which is not in %s: a carrier "
                    "has to be a file that exists" % (render(ident), filename, directory))
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    if line < 1 or line > len(lines):
        return "", ("the carrier claim for %s names %s:%d, and that file has %d lines"
                    % (render(ident), filename, line, len(lines)))
    text = lines[line - 1]
    if "FUNCTION" not in text.upper():
        return "", ("the carrier claim for %s names %s:%d, which is not a function "
                    "definition or drop: %r"
                    % (render(ident), filename, line, text.strip()[:80]))
    return "carried by %s:%d" % (filename, line), None


def carrier_findings(known=None, directory=MIGRATIONS, staleness=True):
    """A problem for every carrier claim that does not resolve, and for every claim
    about an identity that is not in KNOWN_BELOW_MARK at all.

    staleness=False drops the second class: a caller passing its own known list is
    asking about that list, not about whether the real one still needs the claim.
    """
    known = KNOWN_BELOW_MARK if known is None else known
    out = []
    for ident in sorted(CARRIERS):
        if staleness and ident not in known:
            out.append("a carrier claim is recorded for %s, which is not in "
                       "KNOWN_BELOW_MARK: the claim is stale" % render(ident))
            continue
        if ident not in known:
            continue
        _note, problem = resolve_carrier(ident, directory)
        if problem:
            out.append(problem)
    return out


def identity(name):
    """(digits, letters) for a migration filename, or None when it has no number."""
    match = NUMBER_RE.match(name)
    if not match:
        return None
    return (int(match.group(1)), match.group(2))


def render(ident):
    digits, letters = ident
    return "%d%s" % (digits, letters)


def batch_problems(paths):
    """Problems with the paths named as a batch: missing, not a file, or out of order."""
    problems = []
    for path in paths:
        target = Path(path)
        if not target.exists():
            problems.append("%s does not exist, so nothing can be said about it" % path)
        elif not target.is_file():
            problems.append("%s is not a file" % path)
    ident = [(identity(Path(p).name), p) for p in paths if Path(p).is_file()]
    ident = [(i, p) for i, p in ident if i is not None]
    order = [i for i, _p in ident]
    if order != sorted(order):
        problems.append(
            "the batch is not in ascending order by number: %s. The applier refuses a "
            "batch that is not ascending, so this is not the batch it would run"
            % ", ".join(render(i) for i in order))
    return problems


def migration_identities(paths):
    """{identity: filename} for the files named, or for the directory when none are."""
    numbers = {}
    for path in paths:
        ident = identity(Path(path).name)
        if ident:
            numbers[ident] = Path(path).name
    return numbers


def directory_identities(directory=MIGRATIONS):
    return migration_identities(sorted(Path(directory).glob("*.sql")))


def registry_identity(version):
    """(digits, letters) for a registry version string, or None."""
    match = re.match(r"^(\d+)([A-Za-z]*)", version or "")
    if not match:
        return None
    return (int(match.group(1)), match.group(2))


def read_registry(dsn):
    """(high-water digits, {identities recorded}) read through a read-only session."""
    try:
        import psycopg2
    except ImportError:
        raise SystemExit(
            "preflight: psycopg2 is not installed, so the registry cannot be read. This "
            "check has no degraded mode: without the registry it can only guess, and a "
            "guess here is a check that passes while checking nothing")
    connection = psycopg2.connect(dsn, connect_timeout=20)
    connection.set_session(readonly=True, autocommit=True)
    with connection.cursor() as cursor:
        cursor.execute("SHOW transaction_read_only")
        if cursor.fetchone()[0] != "on":
            raise SystemExit(
                "preflight: the session is not read-only, and this check is not allowed "
                "to write. Refusing to continue")
        cursor.execute("SELECT version FROM %s" % LEDGER)
        rows = [row[0] for row in cursor.fetchall()]
    recorded = set()
    high_water = 0
    for version in rows:
        ident = registry_identity(version)
        if ident is None:
            continue
        recorded.add(ident)
        high_water = max(high_water, ident[0])
    return high_water, recorded


def findings(numbers, high_water, recorded, required, known=None, tree=None,
             named_batch=False):
    """The list this reports, empty when nothing in the batch is stranded."""
    known = KNOWN_BELOW_MARK if known is None else known
    # The known list is a property of the tree, not of the batch: naming two files on the
    # command line must not make the other 26 entries look stale.
    tree = numbers if tree is None else tree
    out = []
    for ident in sorted(numbers):
        digits, _letters = ident
        name = numbers[ident]
        if digits > high_water:
            continue
        if ident in recorded or ident in BY_DESIGN_IDENTITIES:
            continue
        if ident in known:
            # Known-below-mark is a property of the backlog, not a licence to apply one.
            # Naming it in the batch is the operator asking for exactly the stranding this
            # check exists to catch.
            if named_batch:
                out.append(
                    "%s is numbered %s, at or below the registry high-water %d, and has no "
                    "registry row: it is in KNOWN_BELOW_MARK as unapplied backlog, so "
                    "applying it now would be skipped with nothing written"
                    % (name, render(ident), high_water))
            continue
        out.append(
            "%s is numbered %s, at or below the registry high-water %d, and has no "
            "registry row: applying it later would be skipped with nothing written"
            % (name, render(ident), high_water))
    for ident in sorted(known):
        if ident in recorded:
            out.append(
                "%s is in KNOWN_BELOW_MARK but is now recorded: the entry is stale and "
                "has to come out, because the list may only shrink" % render(ident))
        elif ident not in tree:
            out.append(
                "%s is in KNOWN_BELOW_MARK but no such migration is in the directory: the "
                "entry is stale and has to come out, because the list may only shrink"
                % render(ident))
    out.extend(carrier_findings(known, staleness=(known is KNOWN_BELOW_MARK)))
    for digits in required:
        in_batch = [ident for ident in numbers if ident[0] == digits]
        in_tree = [ident for ident in tree if ident[0] == digits]
        if in_batch:
            continue
        if in_tree:
            # The batch names too little. Applying it moves the high-water past this file
            # and leaves it unappliable, which is the whole failure this check exists for.
            for ident in sorted(in_tree):
                out.append(
                    "%s is in the directory but not in the batch you are about to apply: "
                    "this batch would move the registry high-water past %s and leave it "
                    "with nothing written" % (tree[ident], render(ident)))
        else:
            out.append(
                "no migration numbered %d is in the batch or the directory, so the file "
                "this apply is waiting for has not merged" % digits)
    return out


def read_allocations_from_text(text, source="<text>"):
    """[(identity, note)] from an allocation list: `1005 | who | why`, # comments ignored."""
    entries = []
    for lineno, raw in enumerate(text.splitlines(), 1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        parts = [part.strip() for part in line.split("|")]
        ident = identity(parts[0] if parts[0].endswith(".sql") else parts[0] + "_x.sql")
        if ident is None:
            raise SystemExit(
                "preflight: %s:%d reads %r. One allocation per line: `1005 | who | why`"
                % (source, lineno, raw))
        entries.append((ident, " | ".join(p for p in parts[1:] if p)))
    return entries


def read_allocations(path):
    return read_allocations_from_text(Path(path).read_text(), str(path))


def allocation_findings(allocations, top, tree):
    """Allocations below the pass top that have no migration in the directory."""
    out = []
    for ident, note in sorted(allocations):
        digits = ident[0]
        if digits > top or ident in tree:
            continue
        out.append(
            "%s is allocated below the top of this pass (%d) and no migration with that "
            "number is in the directory: the applier skips by number, so once this pass "
            "records %d, %s is never run and nothing says so. Land it, or renumber it above "
            "%d, before the pass starts%s"
            % (render(ident), top, top, render(ident), top,
               (" (%s)" % note) if note else ""))
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="*",
                        help="the files you are about to apply; omitted means the "
                             "whole migrations directory")
    parser.add_argument("--dsn", default=os.environ.get("PREFLIGHT_DSN"),
                        help="read-only connection string for the target database")
    parser.add_argument("--dir", default=str(MIGRATIONS), help="migrations directory")
    parser.add_argument("--require", action="append", type=int, default=None,
                        help="a migration number that must be present (default 971)")
    parser.add_argument("--no-require", action="store_true",
                        help="check the high-water rule only")
    parser.add_argument("--allocations", default=str(ALLOCATIONS),
                        help="allocation list for the pass gate (default "
                             "tool/open_allocations.txt)")
    parser.add_argument("--no-allocations", action="store_true",
                        help="skip the pass gate; only for a target with no pass in front "
                             "of it")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)

    if args.self_test:
        return self_test()

    required = [] if args.no_require else (args.require if args.require else [971])
    if args.files:
        problems = batch_problems(args.files)
        if problems:
            for line in problems:
                print("preflight: " + line)
            return 2
    numbers = migration_identities(args.files) if args.files else directory_identities(args.dir)
    if not numbers:
        raise SystemExit("preflight: no numbered migrations in %s, so nothing was checked. "
                         "Refusing to report success"
                         % ("the files named" if args.files else args.dir))
    if not args.dsn:
        raise SystemExit("preflight: --dsn or PREFLIGHT_DSN is required; there is no "
                         "default target and no fallback")

    high_water, recorded = read_registry(args.dsn)
    tree = directory_identities(args.dir) if args.files else numbers
    problems = findings(numbers, high_water, recorded, required, tree=tree,
                        named_batch=bool(args.files))
    top = max(digits for digits, _letters in numbers)
    if args.no_allocations:
        print("preflight: pass gate skipped (--no-allocations); the pass top is %d" % top)
    else:
        if not Path(args.allocations).exists():
            raise SystemExit(
                "preflight: %s is missing, so the pass gate cannot run. A pass whose "
                "allocations are unknown is the pass this gate exists to stop; create the "
                "file, or pass --no-allocations if there is no pass in front of this apply"
                % args.allocations)
        allocations = read_allocations(args.allocations)
        below = [(i, n) for i, n in allocations if i[0] <= top]
        landed = [i for i, _n in below if i in tree]
        problems = problems + allocation_findings(allocations, top, tree)
        print("preflight: pass top %d, %d allocation(s) read from %s, %d at or below the "
              "top, %d of those landed, %d open"
              % (top, len(allocations), args.allocations, len(below), len(landed),
                 len(below) - len(landed)))
    at_or_below = [i for i in numbers if i[0] <= high_water]
    # Keyed by identity, not by number: `i[0] in KNOWN_BELOW_MARK` compares an int
    # against tuple keys and is always false, which made the known-below-mark line
    # below print only when there was nothing to print.
    known_hit = [i for i in at_or_below if i in KNOWN_BELOW_MARK]
    print("preflight: high-water %d, %d migration(s) checked (%s), %d at or below the "
          "mark, %d of those recorded, %d required present"
          % (high_water, len(numbers),
             "the named batch" if args.files else args.dir,
             len(at_or_below),
             len([i for i in at_or_below if i in recorded]),
             len([d for d in required if any(i[0] == d for i in numbers)])))
    if known_hit:
        print("preflight: %d known-below-mark migration(s) reported as known, not as "
              "failures: %s"
              % (len(known_hit), ", ".join(render(i) for i in sorted(known_hit))))
    claimed = [(i, resolve_carrier(i)[0]) for i in sorted(known_hit) if i in CARRIERS]
    for ident, note in claimed:
        if note:
            print("preflight: %s is %s" % (render(ident), note))
    if problems:
        print("preflight: %d problem(s), so this batch should not be applied:" % len(problems))
        for line in problems:
            print("  - " + line)
        return 1
    print("preflight: ok, every migration in this batch at or below the high-water is recorded")
    return 0


def self_test():
    """The identity rules, without a database."""
    failures = 0

    def expect(label, condition):
        nonlocal failures
        if condition:
            print("self-test ok: %s" % label)
        else:
            failures += 1
            print("self-test FAIL: %s" % label)

    expect("a letter suffix is part of the identity", identity("424a_x.sql") == (424, "a"))
    expect("two letters are two migrations", identity("424a_x.sql") != identity("424b_y.sql"))
    expect("a plain number has no letters", identity("863_x.sql") == (863, ""))
    expect("a file with no number has no identity", identity("DEPENDENCIES.txt") is None)
    expect("a registry version keeps its letters", registry_identity("424a") == (424, "a"))
    expect("a registry version without letters has none", registry_identity("424") == (424, ""))

    numbers = {(424, "a"): "424a_x.sql", (424, "b"): "424b_y.sql", (900, ""): "900_z.sql"}
    # 424a is recorded; 424b is not, and a recorded 424a must not vouch for it.
    found = findings(numbers, 500, {(424, "a")}, [], known={})
    expect("a recorded suffix does not cover its sibling",
           len(found) == 1 and "424b_y.sql" in found[0])
    expect("a file above the mark is not reported",
           not any("900_z.sql" in line for line in findings(numbers, 500, set(), [], known={})))
    expect("a known number is reported as known, not as a failure",
           findings({(790, ""): "790_x.sql"}, 877, set(), [], known={(790, ""): "why"}) == [])
    expect("a stale known entry is reported",
           any("only shrink" in line
               for line in findings({(900, ""): "900_z.sql"}, 877, set(), [], known={(555, ""): "why"})))
    expect("a required number that is absent is reported",
           any("971" in line for line in findings({(900, ""): "900_z.sql"}, 877, set(), [971])))
    expect("a required number that is present is not reported",
           not findings({(971, ""): "971_x.sql"}, 877, set(), [971], known={}))
    expect("naming a known-below-mark file in the batch is a problem, not a pass",
           len(findings({(851, ""): "851_x.sql"}, 877, set(), [], known={(851, ""): "why"},
                        tree={(851, ""): "851_x.sql"}, named_batch=True)) == 1)
    expect("a required migration in the directory but not in the batch is reported",
           any("not in the batch you are about to apply" in line
               for line in findings({(900, ""): "900_z.sql"}, 877, set(), [971],
                                    known={}, tree={(900, ""): "900_z.sql",
                                                    (971, ""): "971_x.sql"},
                                    named_batch=True)))
    expect("a suffix does not inherit the by-design exclusion",
           findings({(301, "a"): "301a_x.sql"}, 877, set(), [], known={}) != [])
    expect("a suffix does not inherit a known entry",
           findings({(721, "a"): "721a_x.sql"}, 877, set(), [], known={(721, ""): "why"}) != [])
    expect("a missing path is a problem",
           batch_problems(["/nonexistent/900_z.sql"]) != [])
    expect("a batch out of order is a problem",
           batch_problems(["supabase/migrations/880_x.sql",
                           "supabase/migrations/879_y.sql"]) != [])
    expect("a by-design file is never reported",
           findings({(301, ""): "301_geo_seed_01.sql"}, 877, set(), [], known={}) == [])
    pass_top_tree = {(1019, ""): "1019_x.sql"}
    expect("an allocation below the pass top with no file is a finding",
           len(allocation_findings([((1005, ""), "owner")], 1019, pass_top_tree)) == 1)
    expect("an allocation below the pass top that has landed is not a finding",
           allocation_findings([((1005, ""), "owner")], 1019,
                               {(1005, ""): "1005_x.sql", (1019, ""): "1019_x.sql"}) == [])
    expect("an allocation above the pass top is not a finding",
           allocation_findings([((1020, ""), "owner")], 1019, pass_top_tree) == [])
    open_line = allocation_findings([((1005, ""), "owner")], 1019, pass_top_tree)[0]
    expect("the finding names the allocation and the pass top",
           "1005" in open_line and "1019" in open_line)
    expect("a suffixed allocation is not covered by the plain file",
           len(allocation_findings([((1005, "a"), "")], 1019,
                                   {(1005, ""): "1005_x.sql"})) == 1)
    expect("an allocation line parses its number and note",
           read_allocations_from_text("1005 | owner | why\n# c\n1007\n") ==
           [((1005, ""), "owner | why"), ((1007, ""), "")])
    # A carrier claim has to resolve. The gate used to print "856 carried by 878",
    # which was false, and nothing in it could tell: a claim nobody can point at is
    # the failure this resolution exists to prevent.
    note, problem = resolve_carrier((856, ""))
    expect("a carrier claim that resolves names the file and the line",
           note.startswith("carried by 984_") and note.endswith(":759")
           and problem is None)
    saved = dict(CARRIERS)
    try:
        CARRIERS[(856, "")] = ("999_no_such_file.sql", 1)
        expect("a carrier claim naming a file that does not exist is a finding",
               bool(resolve_carrier((856, ""))[1]))
        CARRIERS[(856, "")] = ("984_cashier_returns_gap_restore.sql", 100000)
        expect("a carrier claim naming a line past the end is a finding",
               bool(resolve_carrier((856, ""))[1]))
        CARRIERS[(856, "")] = ("984_cashier_returns_gap_restore.sql", 1)
        expect("a carrier claim naming a line that defines nothing is a finding",
               bool(resolve_carrier((856, ""))[1]))
    finally:
        CARRIERS.clear()
        CARRIERS.update(saved)
    expect("the real tree has no unresolved carrier claim", carrier_findings() == [])
    real_tree = directory_identities()
    known_in_tree = [i for i in real_tree
                     if i[0] <= 877 and i in KNOWN_BELOW_MARK]
    expect("the known-below-mark set is found in the real tree, keyed by identity",
           (856, "") in known_in_tree and len(known_in_tree) > 20)
    expect("a carrier claim for an identity that is not known-below-mark is a finding",
           bool(carrier_findings(known={})))

    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    print("self-test: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
