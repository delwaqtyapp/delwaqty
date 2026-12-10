#!/usr/bin/env python3
"""Migration number guard: no two files in supabase/migrations/ share a number,
and no two files in supabase/tests/ share one either.

The number is the leading digits of the filename before the first underscore,
plus any letters attached to them: 863_foo.sql is 863, 424a_foo.sql is 424a and
424b_foo.sql is 424b, and 0863_foo.sql is 863 again.

What this does NOT report: a migration numbered below the highest number on
master. That is not a duplicate, it is the merge-time rule working, and a guard
that fired on it would turn every open PR numbered under master's high-water
red for being correct.

What it does report: two files in the same tree that would both land in
supabase/migrations under one number. That collision the merge-time rule cannot
settle on its own - both files survive the merge and the chain applies two
migrations under one number in filename order.

What this does NOT check, and why: test filenames. This guard used to police
them too, against an allowlist of numbers that already collided. That rule cannot
tell the two cases apart. Two files claiming one migration number is a defect; a
migration with several suites is design, and supabase/tests/983 has seven by
intent - one per writer - while eleven other numbers collide the same way. The
rule fired on the second case and called it the first, on twelve numbers that
were all legitimate. A filename in supabase/tests/ is descriptive; the number in
supabase/migrations/ is ordering. One rule cannot police both.

If a test-number check ever comes back, it has to allow many suites per
migration number and catch only a genuine duplicate. tool/test_number_collisions.txt
is kept, emptied, with that note in it.

What this DOES report, second rule: whether the build path it depends on is still in
place. This guard used to refuse a four-digit filename, because `supabase db start`
walks the directory in filename order - `1000_x.sql` sorts between `000_baseline.sql`
and `215_y.sql`, a file applied in the wrong place, whose failure names a
precondition deep inside whichever migration it should have followed. That walk is
gone: tool/start_local_db.sh boots the stack with the directory staged away and
applies the chain through tool/apply_migration_chain.py, which orders by number. So
a four-digit migration is no longer a hazard, and the rule that replaces the old one
checks that the walk has not come back - a workflow running `supabase db start`
itself, or a start script that stopped calling the chain tool, fails here.
"""

import argparse
import io
import re
import sys
import tempfile
from pathlib import Path

NUMBER_RE = re.compile(r"^(\d+)([A-Za-z]*)_")

MERGE_RULE = """
Migration numbers are assigned at merge time, by whoever merges, in merge order:
the highest number on live master plus one, skipping numbers already claimed by
open PRs. Same rule as ADRs, for the same reason.

There is no allocation list to read. Nothing records a number as promised to a
PR in advance, and an allocation is not a thing anyone holds: a number is
claimed by a pushed migration file on an open PR, and assigned at the merge. To
find what is claimed today, list the migration files on open PRs (the command in
CONTRIBUTING's "Migration numbers" section) and skip those.

A PR body that says "this is 820" is telling you what the file is called today,
not what it will be called on master - the rename is part of the merge. Two open
PRs claiming one number is not a conflict to resolve; neither keeps it.

This guard fires only on two files that would both exist in supabase/migrations
after the merge. A file numbered below master's high-water mark is not a
duplicate and is not reported.

What this DOES report, third rule: a number in the tree with no line in
supabase/migrations/RESERVATIONS.txt. A number is chosen on a branch, before
anything merges, and this is where that choice is written down; the line rides the
same commit as the file, so two lanes taking one number collide in the block, which
is a merge conflict and is loud, instead of producing two files with one number,
which is silent until the chain tries to apply. On 2026-12-10 that happened three
times - 1275 with three claimants, 971 with two, 1311 with two - and none of the
three was visible until an apply failed.

A landed file carries `merged`, not `applied`, and the difference is the point: `merged`
says the file is in the tree under this number and says nothing about any database. A merge
is not an apply, and the apply needs its own GO. `applied` is a separate state for the
opposite reason: it says a migration is applied to production, which is a fact about a
database and can only come from the applied high-water, never from a merge.

The rule has two limits, recorded rather than discovered later:

  1. It cannot see a branch that was never pushed. A file written on a laptop and
     never committed is outside every check a tree can run; that is how 1311 was
     lost, and no rule here reaches it.
  2. The block was enforced from 1297 upward until it was generated from the tree on
     2026-12-10. It now covers every number in the tree, so the floor is gone and a file
     anywhere needs a line.
"""


def number_key(name):
    """Return a comparable key for a migration filename, or None if it has none."""
    m = NUMBER_RE.match(name)
    if not m:
        return None
    return (int(m.group(1)), m.group(2).lower())


def scan(directory):
    """Return (duplicates, skipped). duplicates maps key -> sorted filenames."""
    seen = {}
    skipped = []
    for path in sorted(Path(directory).iterdir()):
        if not path.is_file() or not path.name.endswith(".sql"):
            skipped.append(path.name)
            continue
        key = number_key(path.name)
        if key is None:
            skipped.append(path.name)
            continue
        seen.setdefault(key, []).append(path.name)
    duplicates = {k: v for k, v in seen.items() if len(v) > 1}
    return duplicates, skipped


BUILD_PATH_NOTE = """
The database is built by tool/start_local_db.sh, which boots the stack with
supabase/migrations staged away and then applies the chain through
tool/apply_migration_chain.py in numeric order. That is what makes a four-digit
migration safe, and this guard now checks that it is still true instead of refusing
the number. A workflow that runs `supabase db start` itself, or a start script that
stopped calling the chain tool, puts the filename walk back and this fails on it.
"""

BUILD_SCRIPT = Path("tool") / "start_local_db.sh"
WORKFLOWS_DIR = Path(".github") / "workflows"
CHAIN_TOOL = "apply_migration_chain.py"


def _invokes_chain(script):
    """True when the script runs the chain tool, not when it mentions it.

    The script's header explains that it applies migrations through the chain tool, so a
    substring test over the whole file is satisfied by that prose: delete the call and the
    guard still passes. Read line by line, skip comments and trailing comments, and require
    the tool name where a command would put it.
    """
    pattern = re.compile(r"(?:^|[;&|]\s*)(?:exec\s+)?(?:python3?\s+)?\S*%s\b"
                         % re.escape(CHAIN_TOOL))
    for line in script.read_text(encoding="utf-8").splitlines():
        code = line.split("#", 1)[0]
        if pattern.search(code.strip()):
            return True
    return False


def build_path_findings(root=Path(".")):
    """The build path this guard's second rule depends on, read as text.

    Two ways it can stop being true, and both are silent without this: the start
    script stops calling the chain tool, or a workflow calls `supabase db start`
    directly and gets the CLI's walk back. Comments are skipped - the workflows talk
    about the walk in prose, and prose is not a build path.
    """
    findings = []
    script = Path(root) / BUILD_SCRIPT
    if not script.exists():
        findings.append("%s is gone, so nothing here can see what applies migrations"
                        % BUILD_SCRIPT)
    elif not _invokes_chain(script):
        findings.append(
            "%s does not call %s, so migrations would be applied by whatever else it "
            "runs, and nothing here checks that order" % (BUILD_SCRIPT, CHAIN_TOOL))
    workflows = Path(root) / WORKFLOWS_DIR
    if workflows.is_dir():
        for path in sorted(workflows.glob("*.yml")):
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                stripped = line.strip()
                if stripped.startswith("#"):
                    continue
                if "supabase db start" in line:
                    findings.append(
                        "%s:%d runs `supabase db start` directly; the database is "
                        "built by %s, which applies the chain in numeric order"
                        % (path, number, BUILD_SCRIPT))
    return findings


def render(key):
    number, letters = key
    return f"{number}{letters}" if letters else str(number)

RESERVATION_FILE = "RESERVATIONS.txt"
# Every number in the tree needs a line, not only those above a floor: the block was generated
# from the tree on 2026-12-10 (tool/gen_migration_reservations.py), so "below the floor is not
# consistent yet" is no longer true, and a rule that holds everywhere is worth more than one that
# holds where it was checked.
RESERVATION_FLOOR = 0
# The four states, and what each one is a claim about:
#   reserved  a branch holds the number; the file has not landed
#   merged    the file is in the tree under this number and applied nowhere
#   applied   the migration is applied to production - a fact about a database, assigned from the
#             applied high-water, never from the merge
#   vacated   the number was held and given back; it may be taken again
# `released` was the earlier spelling of `vacated` and `applied` was refused outright on the ground
# that "a merge is not an apply". Both changed together: a merge is still not an apply, which is
# exactly why `applied` is a state of its own and is not what a landed file gets by default.
RESERVATION_STATES = ("reserved", "merged", "applied", "vacated")


def parse_reservations(directory):
    """Return (entries, findings) for the reservation block in `directory`.

    entries maps a number to a list of (state, rest). findings are lines that are not a
    reservation at all: a line that does not start with a number, or one whose state is not
    one of the three, is a refusal rather than something to skip, because a block a parser
    silently ignores is a block that proves nothing.
    """
    path = Path(directory) / RESERVATION_FILE
    entries, findings = {}, []
    if not path.exists():
        return entries, findings
    for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if not parts[0].isdigit():
            findings.append(
                "%s:%d does not start with a migration number: %r" % (RESERVATION_FILE, lineno, raw))
            continue
        if len(parts) < 2:
            findings.append(
                "%s:%d names number %s and no state. A reservation states one of %s."
                % (RESERVATION_FILE, lineno, parts[0], ", ".join(RESERVATION_STATES)))
            continue
        state = parts[1].lower()
        if state not in RESERVATION_STATES:
            findings.append(
                "%s:%d names number %s in state %r, which is not one of %s"
                % (RESERVATION_FILE, lineno, parts[0], parts[1], ", ".join(RESERVATION_STATES)))
            continue
        entries.setdefault(int(parts[0]), []).append((state, " ".join(parts[2:])))
    return entries, findings


def reservation_findings(directory):
    """A migration numbered at or above the floor must have a line in the block."""
    entries, findings = parse_reservations(directory)
    for path in sorted(Path(directory).glob("*.sql")):
        key = number_key(path.name)
        if key is None:
            continue
        number = key[0]
        if number < RESERVATION_FLOOR:
            continue
        if number not in entries:
            findings.append(
                "%s carries number %d and %s has no line for %d. A number at or above %d is "
                "reserved in the block in the same commit as the file, so two lanes cannot take "
                "one number without the second one seeing the first"
                % (path.name, number, RESERVATION_FILE, number, RESERVATION_FLOOR))
        elif all(state == "vacated" for state, _rest in entries[number]):
            # `vacated` means the number was given back and may be taken again. A file under it in
            # the same tree says it was taken after all, so the line and the file disagree - and a
            # block whose states do not have to match the tree is a block that records nothing.
            findings.append(
                "%s carries number %d and %s vacates it: every line for %d is in state 'vacated', "
                "which says the number was given back. A file under a vacated number means the "
                "line was not updated when it was taken again"
                % (path.name, number, RESERVATION_FILE, number))
    return findings


def ledger_findings(directory, out=None):
    """Ways the generated block disagrees with the tree it says it describes.

    The comparison lives in tool/gen_migration_reservations.py, because that is the file that
    writes the block and the only place that knows what it means. It is called from here so the
    guard that already runs on every migration change is the thing that fails: a check nobody
    runs is the same as no check, and a second copy of the rule is a second answer.

    Only findings fail. A tree that has moved past the block's generation point is printed as a
    NOTE and changes nothing: that PR is not wrong, and the person who adds a migration does not
    own the ledger - whoever merges the next one regenerates it. A guard that goes red for a
    reason unrelated to the change is how a lane learns to read past reds.
    """
    path = Path(__file__).resolve().parent / "gen_migration_reservations.py"
    if not path.exists():
        return []
    import importlib.util
    spec = importlib.util.spec_from_file_location("gen_migration_reservations", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    findings, notes = module.inspect_ledger(directory)
    for note in notes:
        print("migration number guard: NOTE: %s" % note, file=out if out is not None else sys.stdout)
    return findings


def check(directory, out=sys.stdout, root=None):
    if not sorted(Path(directory).glob("*.sql")):
        print(
            "migration number guard: no .sql file was found under %s, so nothing was "
            "checked. An empty input is not a pass." % directory,
            file=out,
        )
        return 1
    duplicates, skipped = scan(directory)
    if skipped:
        print(
            "migration number guard: %d file(s) carry no number and were not checked: %s"
            % (len(skipped), ", ".join(skipped)),
            file=out,
        )
    findings = build_path_findings(root) if root is not None else []
    build_findings = list(findings)
    findings = findings + reservation_findings(directory) + ledger_findings(directory, out)
    if not duplicates and not findings:
        print(
            "migration number guard: ok, no two migrations share a number, every number at or "
            "above %d carries a line in %s, the block agrees with the tree it was generated "
            "from, and the database is built by "
            "tool/apply_migration_chain.py, which orders migrations by number"
            % (RESERVATION_FLOOR, RESERVATION_FILE),
            file=out,
        )
        return 0
    for key in sorted(duplicates):
        names = duplicates[key]
        print(
            "migration number guard: %d files claim number %s: %s"
            % (len(names), render(key), ", ".join(names)),
            file=out,
        )
    if duplicates:
        print(MERGE_RULE, file=out)
    for finding in findings:
        print("migration number guard: %s" % finding, file=out)
    if build_findings:
        print(BUILD_PATH_NOTE, file=out)
    return 1


def self_test():
    cases = [
        ("two files, one number", ["100_a.sql", "100_b.sql"], 1),
        ("leading zeros are the same number", ["0100_a.sql", "100_b.sql"], 1),
        ("distinct numbers", ["100_a.sql", "101_b.sql"], 0),
        ("letter suffixes are distinct numbers", ["424a_x.sql", "424b_y.sql"], 0),
        ("below master's high-water is not a duplicate", ["050_a.sql", "900_b.sql"], 0),
        ("non-sql files are skipped", ["SUPERSEDED.txt", "100_a.sql"], 0),
        ("a suffix after the number does not make it unique", ["100_a.sql", "100_a_v2.sql"], 1),
        ("three-digit numbers the CLI applies in numeric order", ["215_a.sql", "999_b.sql"], 0),
        ("a four-digit number is no longer a hazard", ["215_a.sql", "999_b.sql", "1000_c.sql"], 0),
        ("leading zeros are ordered by the number they mean", ["0863_a.sql", "215_b.sql"], 0),
        ("a letter-suffixed file the CLI skips is not a hazard", ["424a_x.sql", "425_y.sql"], 0),
    ]
    failures = 0
    for label, names, expected in cases:
        with tempfile.TemporaryDirectory() as tmp:
            for name in names:
                (Path(tmp) / name).write_text("-- test\n", encoding="utf-8")
            # These cases are about duplicate numbers, and every number now needs a reservation
            # line - the floor is gone, so a tree with no block would fail for the reservation rule
            # instead of for the thing the case is asking about. The block is planted to cover the
            # fixtures, and the reservation rule keeps its own cases below.
            block = "".join(
                "%d reserved test fixture\n" % (number_key(n) or (None,))[0]
                for n in names if (number_key(n) or (None,))[0] is not None)
            (Path(tmp) / RESERVATION_FILE).write_text(block, encoding="utf-8")
            got = check(tmp, out=open("/dev/null", "w"))
            status = "ok" if got == expected else "FAIL"
            if got != expected:
                failures += 1
            print("self-test %s: %s (expected %d, got %d)" % (status, label, expected, got))
    # The reservation block. Each case plants a tree and, where it matters, a block beside it:
    # the rule is "a number at or above the floor has a line", so the three ways it can be wrong
    # are a missing line, a line that is not a reservation, and a state nobody defined.
    reservation_cases = [
        ("a number with a reservation line",
         ["1297_a.sql"], "1297 reserved ci lane the first one\n", 0),
        ("a number with no line at all",
         ["1297_a.sql"], None, 1),
        # The floor is gone, so the bottom of the range is not exempt: a generated block covers
        # every number, and a rule that stops at a threshold is a rule with a hole below it.
        ("a number at the bottom of the range needs a line too",
         ["0_a.sql"], None, 1),
        ("the first number is covered by a line for it",
         ["0_a.sql"], "0 applied backfill 000_baseline.sql\n", 0),
        ("a comment is not a reservation",
         ["1297_a.sql"], "# 1297 reserved ci lane\n", 1),
        ("a state nobody defined is reported",
         ["1297_a.sql"], "1297 held by someone\n", 1),
        ("a line with no state is reported",
         ["1297_a.sql"], "1297\n", 1),
        ("a merged line is a reservation",
         ["1297_a.sql"], "1297 merged security reviewer what landed\n", 0),
        # `applied` is a state now, and it means applied to production - not "this file merged".
        # The old rule refused the word outright; the new one refuses it as a description of a
        # merge, which is what the state assignment is for.
        ("an applied line is a reservation: applied to production is a state",
         ["1297_a.sql"], "1297 applied backfill 1297_a.sql\n", 0),
        ("released is not a state any more: the state is vacated",
         ["1297_a.sql"], "1297 released ci lane given back\n", 1),
        ("a vacated line beside a live file disagrees with the tree",
         ["1297_a.sql"], "1297 vacated ci lane given back\n", 1),
    ]
    for label, names, block, expected in reservation_cases:
        with tempfile.TemporaryDirectory() as tmp:
            for name in names:
                (Path(tmp) / name).write_text("-- test\n", encoding="utf-8")
            if block is not None:
                (Path(tmp) / RESERVATION_FILE).write_text(block, encoding="utf-8")
            got = check(tmp, out=open("/dev/null", "w"))
            status = "ok" if got == expected else "FAIL"
            if got != expected:
                failures += 1
            print("self-test %s: %s (expected %d, got %d)" % (status, label, expected, got))

    # The block is a baseline, so the cases below are the two ways it can go stale without a
    # line being wrong on its own: a state that belongs to the other side of the boundary, and
    # a tree that has moved since the block was generated. Each plants a generated block, marked
    # as this generator writes it, because a block without the marker is not held to byte
    # agreement - the fixtures above are exactly that, and stay about their own rules.
    marker = "# %s. Do not hand-edit.\n" % (
        "GENERATED by tool/gen_migration_reservations.py")
    ledger_cases = [
        ("a generated block that describes the tree is accepted",
         ["1297_a.sql"], 1290, 1297,
         "1297 merged backfill 1297_a.sql\n", 0),
        # A landed file called applied is the reversal's own failure: the block would be saying
        # the migration is on production when the boundary it was generated at says it is not.
        ("a landed file called applied above the boundary is refused",
         ["1297_a.sql"], 1290, 1297,
         "1297 applied backfill 1297_a.sql\n", 1),
        ("a file below the boundary called merged is refused",
         ["1200_a.sql"], 1290, 1290,
         "1200 merged backfill 1200_a.sql\n", 1),
        ("a merged line with no file behind it is refused",
         ["1297_a.sql"], 1290, 1297,
         "1297 merged backfill 1297_a.sql\n1298 merged backfill 1298_b.sql\n", 1),
        # The tree moved and nobody regenerated: every line is still individually right, so this
        # is a note on the pull request and not a failure. The person who adds a migration does
        # not own the ledger; whoever merges the next one regenerates it.
        ("a tree that moved past the generation point is a note, not a failure",
         ["1297_a.sql", "1298_b.sql"], 1290, 1297,
         "1297 merged backfill 1297_a.sql\n1298 merged backfill 1298_b.sql\n", 0),
        ("a generated block with no generation line is refused",
         ["1297_a.sql"], None, None,
         "1297 merged backfill 1297_a.sql\n", 1),
    ]
    for label, names, water, top, body, expected in ledger_cases:
        with tempfile.TemporaryDirectory() as tmp:
            for name in names:
                (Path(tmp) / name).write_text("-- test\n", encoding="utf-8")
            block = marker
            if water is not None:
                block += ("# generated: date=2026-12-10 high_water=%d high_water_read=2026-12-10 tree_top=%d\n" % (water, top))
            (Path(tmp) / RESERVATION_FILE).write_text(block + body, encoding="utf-8")
            buf = io.StringIO()
            got = check(tmp, out=buf)
            status = "ok" if got == expected else "FAIL"
            if got != expected:
                failures += 1
            print("self-test %s: %s (expected %d, got %d)" % (status, label, expected, got))
            # A note that is not printed is the same as no note: the case checks both that the
            # block behind the tree does not fail and that the reader is told why.
            if expected == 0 and "note" in label and "NOTE" not in buf.getvalue():
                failures += 1
                print("self-test FAIL: %s passed without printing the note it is about" % label)

    # The build path the second rule depends on. A workflow that runs the CLI's walk
    # itself, or a start script that stopped calling the chain tool, is how this guard
    # would quietly stop protecting anything - so both are planted here, and the
    # comment case is planted too, because the workflows describe the walk in prose.
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / "tool").mkdir()
        (root / ".github" / "workflows").mkdir(parents=True)
        (root / "tool" / "start_local_db.sh").write_text(
            "python3 tool/apply_migration_chain.py\n", encoding="utf-8")
        workflow = root / ".github" / "workflows" / "ci.yml"
        workflow.write_text(
            "# `supabase db start` used to apply migrations here\n"
            "run: tool/start_local_db.sh --debug\n", encoding="utf-8")
        if build_path_findings(root):
            failures += 1
            print("self-test FAIL: a comment mentioning the CLI's walk was reported")
        else:
            print("self-test ok: a build path that applies through the chain tool is clean")
        workflow.write_text("run: supabase db start --debug\n", encoding="utf-8")
        if not build_path_findings(root):
            failures += 1
            print("self-test FAIL: a workflow running `supabase db start` was not reported")
        else:
            print("self-test ok: a workflow running the CLI's walk is reported")
        workflow.write_text("run: tool/start_local_db.sh\n", encoding="utf-8")
        (root / "tool" / "start_local_db.sh").write_text("supabase db start\n", encoding="utf-8")
        if not build_path_findings(root):
            failures += 1
            print("self-test FAIL: a start script that stopped calling the chain tool was not reported")
        else:
            print("self-test ok: a start script without the chain tool is reported")
    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    # Every case above, not only the first list: the count is the only line a reader scans, and a
    # count that covers a third of the suite reads exactly like a suite that shrank.
    total = len(cases) + len(reservation_cases) + len(ledger_cases) + 3
    print("self-test: %d case(s) ok" % total)
    return 0


def next_free(ref="origin/master"):
    """Print master's highest migration number and the next free one, from git alone.

    No token and no network: it reads the ref that is already in the clone. It cannot
    see a migration that an open PR has not pushed, so the number it prints is free as
    of that ref and nothing more - which is why the merge assigns the number for real.
    """
    import subprocess

    try:
        out = subprocess.run(
            ["git", "ls-tree", "-r", "--name-only", ref, "--", "supabase/migrations"],
            check=True, capture_output=True, text=True,
        ).stdout
    except (OSError, subprocess.CalledProcessError) as exc:
        print(f"next free: cannot read {ref} with git ({exc}); "
              f"fetch it first, e.g. git fetch origin master", file=sys.stderr)
        return 2
    numbers = []
    for line in out.splitlines():
        m = NUMBER_RE.match(Path(line).name)
        if m:
            numbers.append((int(m.group(1)), m.group(2).lower()))
    if not numbers:
        print(f"next free: no numbered migration under supabase/migrations on {ref}", file=sys.stderr)
        return 2
    highest = max(numbers)[0]
    print(f"next free: {highest + 1} (highest on {ref} is {highest})")
    print("next free: this is free as of that ref only - an open PR's file that is not "
          "pushed yet cannot be seen here, and the merge assigns the number for real")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dir", default="supabase/migrations")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--next-free", nargs="?", const="origin/master", default=None,
                        metavar="REF",
                        help="print master's highest migration number and the next free one, "
                             "reading REF (default origin/master) from git; needs no token")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if args.next_free is not None:
        return next_free(args.next_free)
    return check(args.dir, root=Path("."))


if __name__ == "__main__":
    sys.exit(main())
