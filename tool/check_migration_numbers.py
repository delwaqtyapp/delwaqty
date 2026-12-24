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
import contextlib
import io
import os
import re
import shutil
import subprocess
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
    if root is not None:
        findings = findings + doc_high_water_findings(root)
    if not duplicates and not findings:
        print(
            "migration number guard: ok, no two migrations share a number, and the "
            "database is built by tool/apply_migration_chain.py, which orders "
            "migrations by number",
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
    if findings:
        print(BUILD_PATH_NOTE, file=out)
    return 1


HIGH_WATER_DOCS = (
    # (file, pattern that must state the number, in the doc that states it)
    ("docs/migration-deployment.md", r"Production's registry\s+high-water is\s+(\d+)"),
    ("supabase/migrations/DEPENDENCIES.txt",
     r"production's registry\s+high-water is\s*(?:\n#\s*)?now\s+(\d+)"),
)
LEDGER = "docs/MIGRATION_NUMBERS.md"
LEDGER_PATTERNS = (
    r"The (\d+) is production's own registry high-water",
    r"production's high-water of (\d+)",
    r"production's registry high-water is (\d+)",
)


def doc_high_water_findings(root=Path(".")):
    """Findings where a document states a production high-water the ledger does not.

    docs/migration-deployment.md said production was at 877 and master at 945 while
    production was at 1406 and the tree top was 1419, and nothing read it, so it stayed wrong
    for weeks. The number is a copy of a figure the ledger states with its source; a copy
    nothing compares is a copy that drifts. This compares it, and it refuses rather than
    passes when the ledger states no figure it can read - an unreadable source is not
    agreement.
    """
    root = Path(root)
    ledger = root / LEDGER
    if not ledger.exists():
        return ["the ledger %s is not here, so no document's production high-water can be "
                "checked against it" % LEDGER]
    text = ledger.read_text(encoding="utf-8")
    stated = set()
    for pattern in LEDGER_PATTERNS:
        stated.update(re.findall(pattern, text))
    if not stated:
        return ["%s states no production high-water this check can read; the documents below "
                "copy that figure and cannot be checked against nothing" % LEDGER]
    if len(stated) > 1:
        return ["%s states more than one production high-water (%s); a document cannot be "
                "checked against a figure the source disagrees with itself about"
                % (LEDGER, ", ".join(sorted(stated)))]
    figure = stated.pop()
    findings = []
    for name, pattern in HIGH_WATER_DOCS:
        path = root / name
        if not path.exists():
            findings.append("%s is not here, and it is one of the two documents that states "
                            "production's high-water" % name)
            continue
        body = path.read_text(encoding="utf-8")
        found = re.findall(pattern, body)
        if not found:
            findings.append("%s no longer states production's registry high-water in a form "
                            "this check can read (expected the ledger's %s); restore the "
                            "sentence or teach this check the new one" % (name, figure))
            continue
        for value in found:
            if value != figure:
                findings.append("%s says production's registry high-water is %s; %s says %s"
                                % (name, value, LEDGER, figure))
    return findings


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
            got = check(tmp, out=open("/dev/null", "w"))
            status = "ok" if got == expected else "FAIL"
            if got != expected:
                failures += 1
            print("self-test %s: %s (expected %d, got %d)" % (status, label, expected, got))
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
    # The document check. The reviewer of this change proved all four refusal paths by hand; the
    # convention here is that a refusal path gets a case, and this change argues for exactly that
    # convention elsewhere, so the cases are planted rather than described.
    def doc_root(ledger, deployment,
                 dependencies="production's registry high-water is\n# now 1406\n"):
        tmp = Path(tempfile.mkdtemp())
        (tmp / "docs").mkdir()
        (tmp / "supabase" / "migrations").mkdir(parents=True)
        (tmp / "docs" / "MIGRATION_NUMBERS.md").write_text(ledger, encoding="utf-8")
        (tmp / "docs" / "migration-deployment.md").write_text(deployment, encoding="utf-8")
        (tmp / "supabase" / "migrations" / "DEPENDENCIES.txt").write_text(
            dependencies, encoding="utf-8")
        return tmp

    LEDGER = "The 1406 is production's own registry high-water - 721 rows - read in the 09:00 read.\n"
    DEPLOY = "Production's registry\n  high-water is 1406 while master's top is 1419.\n"
    doc_cases = [
        ("the documents agree with the ledger", LEDGER, DEPLOY, 0, ""),
        ("a document disagrees with the ledger", LEDGER,
         DEPLOY.replace("is 1406", "is 877"), 1, "877"),
        ("the ledger states more than one figure", LEDGER + "production's high-water of 1405\n",
         DEPLOY, 1, "more than one"),
        ("the ledger states no figure this check can read", "no figure here\n",
         DEPLOY, 1, "states no production high-water"),
        ("a document stops stating the figure at all", LEDGER,
         "the guide no longer says it\n", 1, "no longer states"),
    ]
    for label, ledger, deployment, expected, needle in doc_cases:
        root = doc_root(ledger, deployment)
        try:
            got = doc_high_water_findings(root)
        finally:
            for child in sorted(root.rglob("*"), reverse=True):
                child.unlink() if child.is_file() else child.rmdir()
            root.rmdir()
        ok = len(got) == expected and (not needle or any(needle in f for f in got))
        if not ok:
            failures += 1
        print("self-test %s: %s (expected %d finding(s)%s, got %d: %s)"
              % ("ok" if ok else "FAIL", label, expected,
                 ", naming %r" % needle if needle else "", len(got), "; ".join(got) or "none"))

    # next_free COUNTS THE REFS, not one ref. The way it went wrong on 2026-12-22: it printed 1413
    # while a pushed branch already carried 1413, so a lane following it would have collided with work
    # that was visible in the same clone. The case is a real repository because the function's whole
    # subject is what git holds.
    repo = tempfile.mkdtemp(prefix="next-free-")
    cwd = os.getcwd()
    try:
        def git(*argv):
            subprocess.run(["git", "-C", repo] + list(argv), check=True,
                           capture_output=True, text=True)

        git("init", "-q", "-b", "master")
        git("config", "user.email", "self-test@example.invalid")
        git("config", "user.name", "self-test")
        os.makedirs(os.path.join(repo, "supabase", "migrations"))
        with open(os.path.join(repo, "supabase", "migrations", "1000_a.sql"), "w") as fh:
            fh.write("-- a\n")
        git("add", "-A")
        git("commit", "-qm", "one")
        git("checkout", "-q", "-b", "lane/takes-1005")
        with open(os.path.join(repo, "supabase", "migrations", "1005_b.sql"), "w") as fh:
            fh.write("-- b\n")
        git("add", "-A")
        git("commit", "-qm", "two")
        git("checkout", "-q", "master")
        os.chdir(repo)
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = next_free("master")
        said = buf.getvalue()
        ok = rc == 0 and "next free: 1006" in said and "lane/takes-1005" in said
        if not ok:
            failures += 1
        print("self-test %s: next_free counts a pushed branch's number, not only the tree's "
              "(expected 1006 from lane/takes-1005, got %r)" % ("ok" if ok else "FAIL", said.strip()))
        # and it says which of the rule's three inputs it could not read
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            next_free("master")
        said = buf.getvalue()
        ok = "NOT COUNTED" in said and "production" in said
        if not ok:
            failures += 1
        print("self-test %s: next_free says production's high-water was not counted "
              "(%r)" % ("ok" if ok else "FAIL", said.strip()[:120]))
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            next_free("master", 1007)
        said = buf.getvalue()
        ok = "next free: 1008" in said and "NOT COUNTED" not in said
        if not ok:
            failures += 1
        print("self-test %s: next_free takes production's high-water when it is given "
              "(%r)" % ("ok" if ok else "FAIL", said.strip()[:120]))
    finally:
        os.chdir(cwd)
        shutil.rmtree(repo, ignore_errors=True)

    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    print("self-test: %d migration cases ok" % len(cases))
    return 0


def refs_in_clone():
    """Every ref this clone can read, or an empty list when git cannot enumerate them."""
    import subprocess

    try:
        out = subprocess.run(["git", "for-each-ref", "--format=%(refname)"],
                             check=True, capture_output=True, text=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return []
    return [r for r in out.splitlines() if r.strip()]


def highest_on(ref):
    """(major, suffix, file) for the highest migration number on one ref, or None."""
    import subprocess

    try:
        out = subprocess.run(
            ["git", "ls-tree", "-r", "--name-only", ref, "--", "supabase/migrations"],
            check=True, capture_output=True, text=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return None
    best = None
    for line in out.splitlines():
        name = Path(line).name
        m = NUMBER_RE.match(name)
        if m:
            candidate = (int(m.group(1)), m.group(2).lower(), name)
            if best is None or candidate[:2] > best[:2]:
                best = candidate
    return best


def next_free(ref="origin/master", production_high_water=None):
    """The next free number, by the rule this repository actually uses.

    THE RULE: the highest of the tree top, production's high-water and every pushed claim, plus one.
    This command used to print the highest number on ONE ref plus one, and its caveat named the wrong
    gap - it warned about an open PR's file that is not pushed yet, while the way it went wrong on
    2026-12-22 was the opposite: it printed 1413 while two pushed branches carried a 1413 and two
    others a 1414, so a lane following it would have collided with work already visible in the same
    clone. A number it cannot see is a number it has to say it cannot see.

    So it reads every ref. Production's high-water is the one input git does not hold: it is a read
    of supabase_migrations.schema_migrations, so it comes in on the command line and the output says
    when it did not.
    """
    refs = refs_in_clone()
    if not refs:
        print("next free: cannot enumerate the refs in this clone, so this cannot answer",
              file=sys.stderr)
        return 2
    tree = highest_on(ref)
    if tree is None:
        print(f"next free: cannot read {ref} with git; fetch it first, e.g. git fetch origin master",
              file=sys.stderr)
        return 2
    best, where = None, None
    for r in refs:
        got = highest_on(r)
        if got is None:
            continue
        if best is None or got[:2] > best[:2]:
            best, where = got, r
    if best is None:
        print("next free: no numbered migration under supabase/migrations on any ref", file=sys.stderr)
        return 2
    candidates = [("every pushed claim", best[0], where), ("the tree", tree[0], ref)]
    if production_high_water is not None:
        candidates.append(("production's high-water", int(production_high_water),
                           "given on the command line"))
    governing, governing_n, governing_where = max(candidates, key=lambda c: c[1])
    print(f"next free: {governing_n + 1}")
    print(f"next free: the highest of the tree top, production's high-water and every pushed claim, "
          f"plus one - {governing_n} from {governing} ({governing_where})")
    print(f"next free: {len(refs)} refs read; highest on {ref} is {tree[0]} ({tree[2]})")
    if production_high_water is None:
        print("next free: NOT COUNTED: production's high-water. It is a read of "
              "supabase_migrations.schema_migrations, which git does not hold, so this answer is the "
              "highest of the tree and the pushed refs only. Pass --production-high-water N to "
              "include it; without it the answer can sit below a number production has applied.")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dir", default="supabase/migrations")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--next-free", nargs="?", const="origin/master", default=None,
                        metavar="REF",
                        help="print the next free migration number by the repository's rule: the "
                             "highest of the tree top, production's high-water and every pushed "
                             "claim, plus one. Reads every ref in the clone; REF (default "
                             "origin/master) is the tree the 'tree' line quotes")
    parser.add_argument("--production-high-water", metavar="N", default=None,
                        help="production's registry high-water, from a production read; without it "
                             "the answer covers the tree and the pushed refs only, and says so")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if args.next_free is not None:
        return next_free(args.next_free, args.production_high_water)
    return check(args.dir, root=Path("."))


if __name__ == "__main__":
    sys.exit(main())
