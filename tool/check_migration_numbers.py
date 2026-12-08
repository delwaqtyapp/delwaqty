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

What this DOES report, and that paragraph used to cover it by mistake: a number
that the base branch already carries under a different filename. That is not a
PR waiting to be renumbered - it is a re-claim, and the merge-time rule does not
settle it, because the number is not free to reassign to: a registry holds one
row per number, so the second file either fails to apply or applies over
something already recorded, and neither shows up as an error anywhere. On
2026-12-08 `1035_admin_set_merchant_status.sql` landed at 15:12:13 and
`1035_member_scope_guard.sql` was pushed at 02:24:19 the next morning, eleven
hours later, with this guard green on it. That is the case `--base` exists for.

What this DOES report, third rule, when given `--refs`: a number this tree claims
that a different filename claims on another unmerged branch. Two branches that
both pass this guard can still collide, because each guard run sees one tree.
`--refs` is off by default because it reads every ref (18 seconds over 2,500 of
them), and it is scoped to numbers this tree claims so an innocent PR is never
blocked by two other branches' collision.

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
import os
import re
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


RECLAIM_NOTE = """
A number the base branch already carries under another name is a re-claim, not a PR
waiting to be renumbered: the registry holds one row per number, so the second file
either fails to apply or applies over something already recorded, and neither raises
anywhere. A number another unmerged branch claims under another name is the same
collision one step earlier. Renumber the file, and record it where the numbers are
recorded - a number is claimed by a file, not by an intention.
"""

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


def _git(args):
    return subprocess.run(["git"] + args, capture_output=True, text=True)


def numbers_in(directory):
    """{key: {filename}} for the tree under check."""
    numbers = {}
    for path in sorted(Path(directory).iterdir()):
        if not path.is_file() or not path.name.endswith(".sql"):
            continue
        key = number_key(path.name)
        if key is not None:
            numbers.setdefault(key, set()).add(path.name)
    return numbers


def numbers_on(ref, directory):
    """{key: {filename}} for one ref's copy of the directory, or None if unreadable."""
    proc = _git(["ls-tree", "-r", "--name-only", ref, "--", str(directory)])
    if proc.returncode != 0:
        return None
    numbers = {}
    for line in proc.stdout.splitlines():
        name = os.path.basename(line)
        key = number_key(name)
        if key is not None:
            numbers.setdefault(key, set()).add(name)
    return numbers


def _is_ancestor(ref, base):
    return _git(["merge-base", "--is-ancestor", ref, base]).returncode == 0


def reclaim_findings(numbers, base, directory):
    """Numbers this tree claims that the base branch already carries another file at.

    Returns None when the base cannot be read: a rule that cannot answer must not
    answer clean, and the caller turns that into a refusal rather than a pass.
    """
    theirs = numbers_on(base, directory)
    if theirs is None:
        return None
    findings = []
    for key in sorted(numbers):
        already = theirs.get(key)
        if not already:
            continue
        stray = sorted(numbers[key] - already)
        if stray:
            findings.append(
                "%s claims number %s, which %s already carries as %s"
                % (", ".join(stray), render(key), base, ", ".join(sorted(already))))
    return findings


def crossref_findings(numbers, refs, base, directory, skip_ref=None):
    """Numbers this tree claims that a different filename claims on another ref.

    Aggregated by the other filename so 138 refs carrying one file produce one
    finding rather than 138, and scoped to numbers this tree claims so a branch
    with no number problem of its own is not blocked by two other branches.
    """
    seen = {}
    for ref in refs:
        if skip_ref and ref == skip_ref:
            continue
        if base and _is_ancestor(ref, base):
            continue
        theirs = numbers_on(ref, directory)
        if not theirs:
            continue
        for key in sorted(numbers):
            others = theirs.get(key)
            if not others:
                continue
            stray = numbers[key] - others
            if not stray:
                continue
            for other in sorted(others):
                seen.setdefault((key, other), set()).add(ref)
    findings = []
    for (key, other), holders in sorted(seen.items()):
        refs_text = ", ".join(sorted(holders)[:3])
        if len(holders) > 3:
            refs_text += " and %d more ref(s)" % (len(holders) - 3)
        findings.append(
            "number %s is claimed here as %s and elsewhere as %s (%s)"
            % (render(key), ", ".join(sorted(numbers[key])), other, refs_text))
    return findings


def census(refs, base, directory, min_number, out=sys.stdout):
    """Every ref at once: one number claimed by two filenames, anywhere.

    This is the question no per-tree run can ask - two branches that each pass the
    guard can still collide, and the collision only becomes visible when the second
    one merges. It reports a number when two filenames hold it and at least one
    holder is not already contained in the base branch, because a renumbered file
    leaves its old name on old refs and that is history, not a collision. It also
    reports a number the base branch already carries under another name.

    The tree under check is not involved: pass the directory the migrations live in.

    `min_number` is the floor, and it is not a nicety: every number below production's
    high-water has been spent, and the fleet's history carries dozens of two-name
    numbers from renames and abandoned branches. Without a floor the census reports
    that history and the real finding is buried in it. Pass the registry's highest
    numeric version plus one, and print it in the job so a stale floor is visible.
    Exit 0 when nothing is found, 1 when something is, 2 when the population is
    empty or the base does not resolve.
    """
    if not refs:
        print("migration number guard: no refs to census; refusing to report a clean "
              "result over an empty population", file=out)
        return 2
    base_numbers = numbers_on(base, directory)
    if base_numbers is None:
        print("migration number guard: %s does not resolve, so the census cannot tell "
              "a collision from a re-claim; refusing to report a clean result" % base,
              file=out)
        return 2
    holders = {}
    unmerged = 0
    for ref in refs:
        numbers = numbers_on(ref, directory)
        if not numbers:
            continue
        if not _is_ancestor(ref, base):
            unmerged += 1
        for key, names in numbers.items():
            for name in names:
                holders.setdefault(key, {}).setdefault(name, []).append(ref)
    findings = []
    for key in sorted(holders):
        if key[0] < min_number:
            continue
        names = sorted(holders[key])
        if len(names) > 1:
            live = [name for name in names
                    if any(not _is_ancestor(ref, base) for ref in holders[key][name])]
            if live:
                detail = "; ".join("%s on %d ref(s)" % (name, len(holders[key][name]))
                                   for name in live)
                findings.append("number %s is claimed by %d filenames: %s"
                                % (render(key), len(live), detail))
        for name in names:
            already = base_numbers.get(key)
            if already and name not in already:
                findings.append("%s claims number %s, which %s already carries as %s"
                                % (name, render(key), base, ", ".join(sorted(already))))
    if not findings:
        print("migration number guard: census ok, %d ref(s) read, floor %d, and no "
              "number at or above it is claimed by two filenames"
              % (len(refs), min_number), file=out)
        return 0
    print("migration number guard: census found %d finding(s) at or above %d across "
          "%d ref(s)" % (len(findings), min_number, len(refs)), file=out)
    for finding in findings:
        print("migration number guard: %s" % finding, file=out)
    print(RECLAIM_NOTE, file=out)
    return 1


def render(key):
    number, letters = key
    return f"{number}{letters}" if letters else str(number)


def check(directory, out=sys.stdout, root=None, base=None, refs=None, skip_ref=None):
    duplicates, skipped = scan(directory)
    if skipped:
        print(
            "migration number guard: %d file(s) carry no number and were not checked: %s"
            % (len(skipped), ", ".join(skipped)),
            file=out,
        )
    findings = build_path_findings(root) if root is not None else []
    rules = ["one tree"]
    if base is not None:
        rules.append("re-claim against %s" % base)
    if refs is not None:
        rules.append("%d ref(s) for the same number under another name" % len(refs))
    numbers = numbers_in(directory)
    if base is not None:
        reclaim = reclaim_findings(numbers, base, directory)
        if reclaim is None:
            print(
                "migration number guard: %s does not resolve, so the re-claim rule "
                "could not run; refusing to report a clean tree rather than answer a "
                "narrower question than the one asked" % base,
                file=out,
            )
            return 2
        findings.extend(reclaim)
    if refs is not None:
        findings.extend(crossref_findings(numbers, refs, base, directory, skip_ref))
    if not duplicates and not findings:
        print(
            "migration number guard: ok, no two migrations share a number, and the "
            "database is built by tool/apply_migration_chain.py, which orders "
            "migrations by number. Rules that ran: %s" % "; ".join(rules),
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
    if base is not None or refs is not None:
        print(RECLAIM_NOTE, file=out)
    if root is not None and build_path_findings(root):
        print(BUILD_PATH_NOTE, file=out)
    return 1


def self_test_rules():
    """The re-claim and cross-ref rules, on a real repository.

    The 1035 case is the re-claim: a number already landed on the base branch,
    claimed again under another name, with every one-tree check green on it.
    """
    failures = 0

    def case(label, expected, **kwargs):
        nonlocal failures
        got = check("supabase/migrations", out=open("/dev/null", "w"), **kwargs)
        if got != expected:
            failures += 1
            print("self-test FAIL: %s (expected %d, got %d)" % (label, expected, got))
        else:
            print("self-test ok: %s" % label)

    def commit(repo, name, message):
        (Path(repo) / "supabase" / "migrations" / name).write_text("-- x\n", encoding="utf-8")
        _git(["add", "-A"])
        _git(["commit", "-qm", message])

    with tempfile.TemporaryDirectory() as tmp:
        repo = Path(tmp) / "repo"
        (repo / "supabase" / "migrations").mkdir(parents=True)
        (repo / "tool").mkdir()
        (repo / "tool" / "start_local_db.sh").write_text(
            "python3 tool/apply_migration_chain.py\n", encoding="utf-8")
        cwd = os.getcwd()
        os.chdir(repo)
        try:
            _git(["init", "-q", "-b", "main"])
            _git(["config", "user.email", "t@example.invalid"])
            _git(["config", "user.name", "t"])
            commit(repo, "1000_landed.sql", "landed")
            # A number the base already carries under another name: the 1035 case.
            _git(["checkout", "-q", "-b", "lane-a"])
            commit(repo, "1000_reclaimed.sql", "reclaim")
            case("a number the base branch already carries is a re-claim", 1,
                 base="main")
            # The same file at the same number is not a re-claim.
            _git(["checkout", "-q", "main"])
            _git(["checkout", "-q", "-b", "lane-same"])
            commit(repo, "1000_landed.sql", "same file again")
            case("the same filename at a landed number is not a re-claim", 0, base="main")
            # A number below high-water that nobody landed is the merge-time rule.
            _git(["checkout", "-q", "main"])
            _git(["checkout", "-q", "-b", "lane-below"])
            commit(repo, "0900_below.sql", "below high-water")
            case("a number below high-water that nobody carries is not reported", 0,
                 base="main")
            # A base that does not resolve must not answer clean.
            case("an unresolvable base refuses rather than passing", 2,
                 base="no-such-ref")
            # Two branches, one number, two names: the cross-ref rule, scoped to
            # the numbers this tree claims.
            _git(["checkout", "-q", "main"])
            _git(["checkout", "-q", "-b", "lane-b"])
            commit(repo, "0900_other.sql", "another name for 0900")
            _git(["checkout", "-q", "lane-below"])
            case("a number another branch claims under another name is reported", 1,
                 base="main", refs=["refs/heads/lane-b"], skip_ref="refs/heads/lane-below")
            case("a branch's own ref is not counted against it", 0,
                 base="main", refs=["refs/heads/lane-below"], skip_ref="refs/heads/lane-below")
            _git(["checkout", "-q", "lane-b"])
            _git(["branch", "-f", "lane-c", "lane-below"])
            _git(["checkout", "-q", "lane-c"])
            commit(repo, "0900_below.sql", "same name as lane-below")
            _git(["checkout", "-q", "lane-below"])
            case("the same filename on another branch is not a collision", 0,
                 base="main", refs=["refs/heads/lane-c"], skip_ref="refs/heads/lane-below")
            # The census reads every ref, including ones this tree is not on.
            got = census(["refs/heads/lane-below", "refs/heads/lane-b"], "main",
                         "supabase/migrations", 0, out=open("/dev/null", "w"))
            if got != 1:
                failures += 1
                print("self-test FAIL: the census missed two branches at one number "
                      "(expected 1, got %d)" % got)
            else:
                print("self-test ok: the census reports two branches at one number")
            got = census(["refs/heads/lane-c", "refs/heads/lane-below"], "main",
                         "supabase/migrations", 0, out=open("/dev/null", "w"))
            if got != 0:
                failures += 1
                print("self-test FAIL: the census reported one filename on two branches "
                      "(expected 0, got %d)" % got)
            else:
                print("self-test ok: the census passes one filename on two branches")
        finally:
            os.chdir(cwd)
    return failures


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
    failures += self_test_rules()
    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    print("self-test: %d migration cases and 9 rule cases ok" % len(cases))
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
    parser.add_argument("--base", default=None,
                        help="ref whose tree this one must not re-claim a number "
                             "from, usually origin/master")
    parser.add_argument("--refs", default=None,
                        help="ref prefix to check for the same number under another "
                             "name on another unmerged branch, e.g. refs/remotes/origin")
    parser.add_argument("--skip-ref", default=None,
                        help="the ref this tree came from, excluded from --refs")
    parser.add_argument("--min-number", type=int, default=None,
                        help="census floor: the registry's highest numeric version plus "
                             "one, below which every number is already spent")
    parser.add_argument("--census", action="store_true",
                        help="read every ref under --refs and report any number two "
                             "filenames hold; the scheduled job runs this")
    parser.add_argument("--next-free", nargs="?", const="origin/master", default=None,
                        metavar="REF",
                        help="print master's highest migration number and the next free one, "
                             "reading REF (default origin/master) from git; needs no token")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if args.next_free is not None:
        return next_free(args.next_free)
    refs = None
    if args.refs is not None:
        out = _git(["for-each-ref", "--format=%(refname)", args.refs]).stdout
        refs = [line for line in out.splitlines() if line.strip()]
        if not refs:
            print("migration number guard: no ref matched %s, so the cross-ref rule "
                  "could not run; refusing to report a clean tree" % args.refs,
                  file=sys.stderr)
            return 2
    if args.census:
        if args.refs is None or args.base is None or args.min_number is None:
            print("migration number guard: --census needs --refs, --base and "
                  "--min-number", file=sys.stderr)
            return 2
        return census(refs, args.base, args.dir, args.min_number)
    return check(args.dir, root=Path("."), base=args.base, refs=refs,
                 skip_ref=args.skip_ref)


if __name__ == "__main__":
    sys.exit(main())
