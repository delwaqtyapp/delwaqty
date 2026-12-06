#!/usr/bin/env python3
"""Migration number guard: no two files in supabase/migrations/ share a number.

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
"""

import argparse
from datetime import datetime, timezone
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

NUMBER_RE = re.compile(r"^(\d+)([A-Za-z]*)_")

MIGRATIONS = "supabase/migrations"
ORIGIN_PREFIX = "refs/remotes/origin/"

ACROSS_REFS_NOTE = """
This reads every ref, not one tree. The question a person actually has when they
start a migration is "is this number free across everything in flight", and the
single-tree check answered "is this tree consistent" - a different question, and
one that was green all three times a number was claimed twice this morning.
"""

UNREADABLE_NOTE = """
A ref this could not read is printed above and fails the check. A number checker
that silently skips a ref is how a 906 happens: the answer "free" would be an
answer about the refs it managed to see.
"""

MERGE_RULE = """
Migration numbers are assigned at merge time, by whoever merges, in merge order:
the highest number on live master plus one, skipping numbers already claimed by
open PRs. Same rule as ADRs, for the same reason.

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


def render(key):
    number, letters = key
    return f"{number}{letters}" if letters else str(number)


def check(directory, out=sys.stdout):
    duplicates, skipped = scan(directory)
    if skipped:
        print(
            "migration number guard: %d file(s) carry no number and were not checked: %s"
            % (len(skipped), ", ".join(skipped)),
            file=out,
        )
    if not duplicates:
        print("migration number guard: ok, no two migrations share a number", file=out)
        return 0
    for key in sorted(duplicates):
        names = duplicates[key]
        print(
            "migration number guard: %d files claim number %s: %s"
            % (len(names), render(key), ", ".join(names)),
            file=out,
        )
    print(MERGE_RULE, file=out)
    return 1




def git(*args):
    """Run git and return its stdout. Raises SystemExit with git's own words."""
    try:
        return subprocess.check_output(["git", *args], text=True, stderr=subprocess.STDOUT)
    except FileNotFoundError:
        raise SystemExit("migration number guard: git is not on PATH")
    except subprocess.CalledProcessError as exc:
        raise SystemExit(f"migration number guard: git {' '.join(args)} failed:\n{exc.output}")


def fetch_branches():
    """Fetch every branch of origin. Returns (ok, message)."""
    try:
        subprocess.check_output(
            # --prune: a deleted branch keeps its ref under refs/remotes/origin/
            # without it, so a branch that was merged and deleted still holds its
            # migration number here and still fails the check that the merge
            # resolved. The answer would describe branches that no longer exist.
            ["git", "fetch", "--no-tags", "--prune", "origin",
             "+refs/heads/*:refs/remotes/origin/*"],
            text=True, stderr=subprocess.STDOUT)
        return True, "fetched every branch of origin"
    except subprocess.CalledProcessError as exc:
        return False, f"git fetch failed, so the ref list is what this clone already had:\n{exc.output}"


def last_fetch_time():
    """When this clone last fetched, from FETCH_HEAD. None when it cannot be known."""
    try:
        stamp = git("log", "-1", "--format=%cI", "FETCH_HEAD").strip()
    except SystemExit:
        return None
    return stamp or None


def list_refs():
    """Every origin branch ref this clone has, HEAD excluded."""
    out = git("for-each-ref", "--format=%(refname)", ORIGIN_PREFIX)
    return [line.strip() for line in out.splitlines()
            if line.strip() and not line.strip().endswith("/HEAD")]


def repo_slug():
    """owner/repo, from the environment CI sets or from origin's URL."""
    slug = os.environ.get("GITHUB_REPOSITORY", "")
    if slug:
        return slug
    try:
        url = git("remote", "get-url", "origin").strip()
    except SystemExit:
        return ""
    m = re.search(r"[:/]([^/:]+/[^/:]+?)(?:\.git)?$", url)
    return m.group(1) if m else ""


def open_pull_head_refs(slug, out=sys.stdout):
    """Fetch every open pull request's head as refs/pull/N/head. Returns (refs, reason).

    A branch pushed from a fork has no branch ref in this repository, so a scan of
    origin's branches cannot see it - and a fork is exactly where someone outside
    the push access of this repo works. GitHub publishes each pull request's head
    commit inside the base repository at refs/pull/N/head, which is the only ref
    that reaches a fork's work.
    """
    if not shutil.which("gh"):
        return None, "gh is not installed, so open pull request heads could not be listed"
    try:
        listed = subprocess.check_output(
            # --paginate, because this repository has more than a hundred open
            # pull requests and a single page would silently omit the rest: a
            # number claimed on page two would look free, which is the exact
            # failure the check exists to prevent. The listing said "every open
            # pull request" and read one page.
            ["gh", "api", "--paginate", "repos/%s/pulls?state=open&per_page=100" % slug,
             "--jq", ".[].number"], text=True, stderr=subprocess.STDOUT)
    except subprocess.CalledProcessError as exc:
        return None, "listing open pull requests failed:\n%s" % exc.output
    numbers = [line.strip() for line in listed.splitlines() if line.strip()]
    if not numbers:
        return [], ""
    specs = ["+refs/pull/%s/head:refs/pull/%s/head" % (n, n) for n in numbers]
    try:
        subprocess.check_output(["git", "fetch", "--no-tags", "origin"] + specs,
                                text=True, stderr=subprocess.STDOUT)
    except subprocess.CalledProcessError as exc:
        return None, "fetching pull request heads failed:\n%s" % exc.output
    refs = ["refs/pull/%s/head" % n for n in numbers]
    print("migration number guard: %d open pull request head(s) read, forks included (%s)"
          % (len(refs), ", ".join("pull/" + n for n in numbers)), file=out)
    return refs, ""


def collect(refs, ls_tree=None):
    """Return (holders, unreadable).

    holders: number key -> {blob sha: [(ref, filename), ...]}
    unreadable: [(ref, reason), ...] for every ref whose tree could not be read.
    """
    ls_tree = ls_tree or (lambda ref: git("ls-tree", "-r", ref, MIGRATIONS))
    holders, unreadable = {}, []
    for ref in refs:
        try:
            listing = ls_tree(ref)
        except SystemExit as exc:
            unreadable.append((ref, str(exc).splitlines()[0] if str(exc) else "unreadable"))
            continue
        for line in listing.splitlines():
            # git separates the object metadata from the path with a TAB and the
            # path may contain spaces, so splitting on any whitespace truncates
            # "906_add table.sql" to "906_add" - which does not end in .sql, gets
            # skipped, and leaves that number looking free.
            meta, _, path = line.partition("\t")
            parts = meta.split()
            if not path or len(parts) < 3:
                continue
            blob = parts[2]
            name = path.rsplit("/", 1)[-1]
            # Only a .sql file in supabase/migrations is a migration. A numbered
            # note next to it - 906_notes.txt - is not a holder of 906, and
            # counting it either collides with the real 906 or pushes the next
            # free number past a number nobody used.
            if not name.endswith(".sql"):
                continue
            key = number_key(name)
            if key is None:
                continue
            holders.setdefault(key, {}).setdefault(blob, []).append((ref, name))
    return holders, unreadable


def short(ref):
    if ref.startswith("refs/pull/"):
        return "pull/" + ref[len("refs/pull/"):]
    return ref[len(ORIGIN_PREFIX):] if ref.startswith(ORIGIN_PREFIX) else ref


def across_refs(refs, holders, unreadable, out=sys.stdout):
    """Fail only when two different files claim one number.

    A revision is the same path with different bytes on a branch that is behind:
    the branch carries an older body of a file master already has. Both branches
    cannot land it, because it is one path, so nothing collides - and reporting it
    would cry wolf on the normal case, which is most of the branches behind master
    at any moment. A collision is two different paths claiming one number: both
    files survive the merge, the chain applies two migrations under one number in
    filename order, and the merge rule cannot settle it.

    Same path, different bytes -> revision, warn.
    Different paths, same bytes  -> a copy under two names, warn (one file will land).
    Different paths, different bytes -> collision, fail.
    """
    collisions, renames, revisions = [], [], []
    for key, blobs in sorted(holders.items()):
        names = {name for group in blobs.values() for _, name in group}
        if len(names) > 1 and len(blobs) > 1:
            collisions.append((key, blobs))
        elif len(names) > 1:
            renames.append((key, blobs))
        elif len(blobs) > 1:
            revisions.append((key, blobs))
    print(ACROSS_REFS_NOTE, file=out)
    print("refs read: %d (%s)" % (len(refs), ", ".join(short(r) for r in refs[:6]) +
                                  (", ..." if len(refs) > 6 else "")), file=out)
    if unreadable:
        print("refs NOT read: %d" % len(unreadable), file=out)
        for ref, reason in unreadable:
            print("  %s: %s" % (short(ref), reason), file=out)
        print(UNREADABLE_NOTE, file=out)
    for key, blobs in revisions:
        names = sorted({name for group in blobs.values() for _, name in group})
        print("migration number guard: number %s is one file (%s) with %d revisions across refs - "
              "a branch behind master, not a collision" % (render(key), ", ".join(names), len(blobs)),
              file=out)
        for blob, group in sorted(blobs.items()):
            for ref, name in sorted(group):
                print("  %s on %s (blob %s)" % (name, short(ref), blob[:10]), file=out)
    for key, blobs in renames:
        names = sorted({name for group in blobs.values() for _, name in group})
        print("migration number guard: number %s is the same file under %d names (%s) - a rename "
              "in flight, not a collision" % (render(key), len(names), ", ".join(names)), file=out)
    for key, blobs in collisions:
        print("migration number guard: number %s carries %d different files:" % (render(key), len(blobs)),
              file=out)
        for blob, group in sorted(blobs.items()):
            for ref, name in sorted(group):
                print("  %s on %s (blob %s)" % (name, short(ref), blob[:10]), file=out)
    if collisions or unreadable:
        print("migration number guard: %d collision(s), %d unreadable ref(s)"
              % (len(collisions), len(unreadable)), file=out)
        return 1
    print("migration number guard: ok, every number is held by one file; %d revision(s) and "
          "%d rename(s) reported above and not failed" % (len(revisions), len(renames)), file=out)
    return 0


def next_free(holders, out=sys.stdout, refs=None, fetched_at=None, fetched=True):
    """Print what holds each number in flight and the next number nobody holds."""
    numbers = {}
    for key, blobs in holders.items():
        number, letters = key
        for blob, group in blobs.items():
            for ref, name in group:
                numbers.setdefault(number, set()).add(name)
    if not numbers:
        print("migration number guard: no numbered migrations found on any ref", file=out)
        return 1
    for number in sorted(numbers):
        print("%4d  %s" % (number, ", ".join(sorted(numbers[number]))), file=out)
    candidate = max(numbers) + 1
    while candidate in numbers:
        candidate += 1
    print("", file=out)
    if refs is not None:
        # Say what was seen, so "free" cannot be mistaken for "free everywhere".
        # A stale ref list answers "free" about a repository that no longer exists,
        # and the person acting on it has no way to tell.
        when = fetched_at or "unknown"
        if fetched:
            print("read %d ref(s), fetched just now (%s)" % (len(refs), when), file=out)
        else:
            print("read %d ref(s) from this clone WITHOUT fetching. Last fetch: %s. Anything "
                  "pushed after that is invisible here." % (len(refs), when), file=out)
            print("NOT AN ANSWER: this number is what this clone knows, not what the repository "
                  "holds. Re-run without --no-fetch.", file=out)
            print("next free as this clone sees it: %d" % candidate, file=out)
            return 1
    print("next free migration number: %d" % candidate, file=out)
    print("highest in flight: %d. Take %d, and if it is still free when you merge, the merge rule "
          "moves it up again." % (max(numbers), candidate), file=out)
    return 0


def self_test():
    cases = [
        ("two files, one number", ["100_a.sql", "100_b.sql"], 1),
        ("leading zeros are the same number", ["0100_a.sql", "100_b.sql"], 1),
        ("distinct numbers", ["100_a.sql", "101_b.sql"], 0),
        ("letter suffixes are distinct numbers", ["424a_x.sql", "424b_y.sql"], 0),
        ("below master's high-water is not a duplicate", ["050_a.sql", "900_b.sql"], 0),
        ("non-sql files are skipped", ["SUPERSEDED.txt", "100_a.sql"], 0),
        ("a suffix after the number does not make it unique", ["100_a.sql", "100_a_v2.sql"], 1),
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
    # Across refs: one number, two different files, two branches.
    trees = {
        "refs/remotes/origin/master": "100644 blob aaaa\tsupabase/migrations/905_x.sql\n",
        "refs/remotes/origin/b1": "100644 blob bbbb\tsupabase/migrations/906_x.sql\n",
        "refs/remotes/origin/b2": "100644 blob cccc\tsupabase/migrations/906_y.sql\n",
    }
    holders, unreadable = collect(list(trees), ls_tree=trees.get)
    with tempfile.TemporaryDirectory() as tmp:
        got = across_refs(list(trees), holders, unreadable, out=open(tmp + "/out", "w"))
        if got != 1 or unreadable:
            failures += 1
            print("self-test FAIL: two files under 906 across refs should fail")
        else:
            print("self-test ok: two files under 906 across refs fail")

    # Same number, same blob, two refs: a rename in flight, warn only.
    same = {
        "refs/remotes/origin/b1": "100644 blob dddd\tsupabase/migrations/906_x.sql\n",
        "refs/remotes/origin/b2": "100644 blob dddd\tsupabase/migrations/906_y.sql\n",
    }
    holders, unreadable = collect(list(same), ls_tree=same.get)
    with tempfile.TemporaryDirectory() as tmp:
        got = across_refs(list(same), holders, unreadable, out=open(tmp + "/out", "w"))
        if got != 0:
            failures += 1
            print("self-test FAIL: one blob under two names should warn, not fail")
        else:
            print("self-test ok: one blob under two names warns")

    # An unreadable ref must be named and must fail the check.
    def broken(ref):
        raise SystemExit("fatal: not a tree object")
    holders, unreadable = collect(["refs/remotes/origin/gone"], ls_tree=broken)
    with tempfile.TemporaryDirectory() as tmp:
        got = across_refs(["refs/remotes/origin/gone"], holders, unreadable, out=open(tmp + "/out", "w"))
        if got != 1 or len(unreadable) != 1:
            failures += 1
            print("self-test FAIL: an unreadable ref must fail and be named")
        else:
            print("self-test ok: an unreadable ref fails and is named")

    # Next free skips every number in flight.
    holders, _ = collect(list(trees), ls_tree=trees.get)
    with tempfile.TemporaryDirectory() as tmp:
        sink = open(tmp + "/out", "w")
        next_free(holders, out=sink, refs=list(trees), fetched_at="00:00:00", fetched=True)
        sink.close()
        text = open(tmp + "/out").read()
    if "next free migration number: 907" not in text:
        failures += 1
        print("self-test FAIL: next free after 905 and 906 should be 907")
    else:
        print("self-test ok: next free skips numbers in flight")

    # Same path, different bytes on a branch behind: a revision, not a collision.
    rev = {
        "refs/remotes/origin/master": "100644 blob aaaa\tsupabase/migrations/906_x.sql\n",
        "refs/remotes/origin/behind": "100644 blob bbbb\tsupabase/migrations/906_x.sql\n",
    }
    holders, unreadable = collect(list(rev), ls_tree=rev.get)
    with tempfile.TemporaryDirectory() as tmp:
        got = across_refs(list(rev), holders, unreadable, out=open(tmp + "/out", "w"))
        if got != 0:
            failures += 1
            print("self-test FAIL: one path with two revisions across refs must warn, not fail")
        else:
            print("self-test ok: one path with two revisions across refs warns")

    # A stale list must refuse to give a number, not give one quietly.
    holders, _ = collect(list(trees), ls_tree=trees.get)
    with tempfile.TemporaryDirectory() as tmp:
        got = next_free(holders, out=open(tmp + "/out", "w"), refs=list(trees),
                        fetched_at="00:00:00", fetched=False)
    if got != 1:
        failures += 1
        print("self-test FAIL: next free from an unrefreshed list must fail, not answer")
    else:
        print("self-test ok: next free from an unrefreshed list fails instead of answering")

    # A numbered note is not a holder of that number.
    mixed = {
        "refs/remotes/origin/b1": "100644 blob aaaa\tsupabase/migrations/906_notes.txt\n",
        "refs/remotes/origin/b2": "100644 blob bbbb\tsupabase/migrations/906_x.sql\n",
    }
    holders, unreadable = collect(list(mixed), ls_tree=mixed.get)
    with tempfile.TemporaryDirectory() as tmp:
        got = across_refs(list(mixed), holders, unreadable, out=open(tmp + "/out", "w"))
    numbers_held = [number for number, _ in holders]
    if got != 0 or numbers_held != [906]:
        failures += 1
        print("self-test FAIL: a numbered .txt must not hold or collide on a number")
    else:
        print("self-test ok: a numbered .txt does not hold a migration number")

    # An unknown last-fetch time must say unknown, not now.
    holders, _ = collect(list(trees), ls_tree=trees.get)
    with tempfile.TemporaryDirectory() as tmp:
        sink = open(tmp + "/out", "w")
        next_free(holders, out=sink, refs=list(trees), fetched_at=None, fetched=False)
        sink.close()
        text = open(tmp + "/out").read()
    if "Last fetch: unknown" not in text:
        failures += 1
        print("self-test FAIL: an unknown fetch time must say unknown")
    else:
        print("self-test ok: an unknown fetch time says unknown")

    # A migration whose name contains a space still holds its number.
    spaced = {
        "refs/remotes/origin/b1": "100644 blob aaaa\tsupabase/migrations/906_add table.sql\n",
    }
    holders, _ = collect(list(spaced), ls_tree=spaced.get)
    if 906 not in [number for number, _ in holders]:
        failures += 1
        print("self-test FAIL: a migration name with a space must still hold its number")
    else:
        print("self-test ok: a migration name with a space holds its number")

    # --include-fork-heads with --no-fetch is a contradiction, not a preference.
    #
    # Run it from an empty directory, not from the checkout this test is sitting
    # in. The first version ran it in place, and it passed on a developer clone
    # because that clone has origin refs - while in CI the checkout has none, so
    # the run stopped at "no origin branches found" instead. The refusal was real
    # in both places but for a different reason, and the case only failed on the
    # runner. An argument contradiction must be refused before anything is read,
    # so the test proves that from a directory where there is nothing to read.
    import subprocess as _sp
    import tempfile as _tf
    here = str(Path(__file__).resolve())
    with _tf.TemporaryDirectory() as empty:
        out = _sp.run([sys.executable, here, "--next-free", "--include-fork-heads", "--no-fetch"],
                      capture_output=True, text=True, cwd=empty)
    if out.returncode == 0 or "--include-fork-heads needs a fetch" not in out.stdout:
        failures += 1
        print("self-test FAIL: --include-fork-heads with --no-fetch must refuse and say why")
    else:
        print("self-test ok: --include-fork-heads with --no-fetch refuses and says why")

    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    print("self-test: %d cases ok" % (len(cases) + 10))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dir", default="supabase/migrations")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--across-refs", action="store_true",
                        help="check every origin branch, not just this tree")
    parser.add_argument("--next-free", action="store_true",
                        help="print what holds each number in flight and the next free one")
    parser.add_argument("--no-fetch", action="store_true",
                        help="use the refs this clone already has instead of fetching; the "
                             "answer is not authoritative and the command exits non-zero")
    parser.add_argument("--include-fork-heads", action="store_true",
                        help="also read every open pull request's head, including forks")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if not (args.across_refs or args.next_free):
        return check(args.dir)
    fetched = False
    if not args.no_fetch:
        ok, message = fetch_branches()
        print("migration number guard: " + message)
        fetched = ok
        if not ok:
            # The fix for answering from a stale list is not a louder warning; it
            # is refusing to answer. A green check built on refs this clone
            # happened to have is the same defect as a check that never ran.
            print("migration number guard: refusing to report on a stale ref list. "
                  "Fix the remote, or run with --no-fetch and read it as a local view, "
                  "which also fails.")
            return 1
    else:
        print("migration number guard: --no-fetch given, so this reads only the refs already in "
              "this clone. A branch pushed a minute ago is not in it.")
    if args.include_fork_heads and args.no_fetch:
        # Reading pull request heads requires a fetch, so the two flags contradict
        # each other. Doing one and not the other silently would produce a list
        # that looks like every ref and is not.
        #
        # Refused here, before the ref list is read, and not after it: when this
        # check sat below the "no origin branches found" return, a clone with no
        # remote refs answered that error instead, so the same contradiction was
        # reported as a missing remote and the flags were never named. Which
        # mistake you got depended on the clone you ran it in.
        print("migration number guard: --include-fork-heads needs a fetch, and --no-fetch "
              "forbids one. Drop one of them; a list of branches without the pull requests "
              "is not the answer this asks for.")
        return 1
    refs = list_refs()
    if not refs:
        print("migration number guard: no origin branches found; run from a clone with a remote")
        return 1
    if args.include_fork_heads:
        slug = repo_slug()
        if not slug:
            print("migration number guard: cannot tell which repository this is, so open pull "
                  "request heads were not read")
            return 1
        head_refs, reason = open_pull_head_refs(slug)
        if head_refs is None:
            print("migration number guard: refusing to answer without the pull request heads. "
                  + reason)
            return 1
        refs = refs + head_refs
    holders, unreadable = collect(refs)
    if args.next_free:
        # The freshness boundary is when this clone last fetched, not when the
        # command ran. Printing now() there claims a currency the ref list does
        # not have: a branch that claimed a number an hour ago, before the last
        # fetch, is invisible, and "since 09:02" says otherwise.
        status = next_free(holders, refs=refs,
                           fetched_at=datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
                           if fetched else (last_fetch_time() or "unknown"),
                           fetched=fetched)
        if unreadable:
            print("migration number guard: %d ref(s) could not be read, so a number may be in "
                  "use there:" % len(unreadable))
            for ref, reason in unreadable:
                print("  %s: %s" % (short(ref), reason))
            return 1
        return status
    return across_refs(refs, holders, unreadable)


if __name__ == "__main__":
    sys.exit(main())
