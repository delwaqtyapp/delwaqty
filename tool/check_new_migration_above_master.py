#!/usr/bin/env python3
"""A migration a change adds must be numbered above the highest migration on the base branch.

A new file whose leading digits are at or below the base branch's highest is refused by
the applier wherever the registry high-water has reached that number, so it merges,
reports success and never runs. This refuses it at authoring time, when a renumber is one
command and one comment.

Exit codes: 0 clean, 1 an added migration is at or below the base's highest, 2 the
comparison could not be made at all. 2 is never 0: a pass produced by a broken lookup is
indistinguishable from a pass produced by a clean tree, so it is reported as its own
failure instead of as an answer.
"""
import re
import subprocess
import sys

EXIT_CLEAN = 0
EXIT_REFUSED = 1
EXIT_UNREADABLE = 2


def git(*a):
    """Run a git command. Never raises: the caller decides what a failure means."""
    p = subprocess.run(("git",) + a, capture_output=True, text=True)
    return p.returncode, p.stdout, p.stderr


def unreadable(what, detail):
    detail = " ".join((detail or "").split())[:400]
    print(
        "::error::cannot read %s, so this check refuses rather than answering clean. "
        "A pass from a broken lookup is indistinguishable from a clean tree.%s"
        % (what, (" git said: " + detail) if detail else "")
    )
    return EXIT_UNREADABLE


def number(path):
    m = re.match(r"supabase/migrations/(\d+)_", path)
    return int(m.group(1)) if m else None


def paths(out):
    """Split git path output that was fetched with -z.

    Without -z, git quotes a path holding a non-ASCII byte and prints it with
    C-style escapes ("926_\\330\\252.sql"), which does not match the number
    pattern, so that file would be dropped from both the high-water and the
    added list - present, added, and never judged. No path under
    supabase/migrations holds a non-ASCII byte today; this is here so the first
    one that does is judged like any other.
    """
    return [p for p in out.split("\0") if p]


def base_high_water(base):
    rc, out, err = git("rev-parse", "--verify", "--quiet", base + "^{commit}")
    if rc != 0 or not out.strip():
        return None, unreadable("the base ref %s" % base, err or "no such commit")
    rc, out, err = git(
        "ls-tree", "-r", "-z", "--name-only", base, "--", "supabase/migrations"
    )
    if rc != 0:
        return None, unreadable("supabase/migrations on %s" % base, err)
    nums = [n for n in (number(p) for p in paths(out)) if n is not None]
    if not nums:
        return None, unreadable(
            "any migration number on %s" % base,
            "ls-tree listed no <digits>_<name>.sql path under supabase/migrations",
        )
    return max(nums), None


def main():
    argv = sys.argv[1:]
    base = "origin/master"
    if "--base" in argv:
        i = argv.index("--base")
        if i + 1 >= len(argv):
            return unreadable("--base", "the flag was given with no ref after it")
        base = argv[i + 1]
        argv = argv[:i] + argv[i + 2:]
    head = argv[0] if argv else "HEAD"

    top, fail = base_high_water(base)
    if fail is not None:
        return fail

    rc, out, err = git("rev-parse", "--verify", "--quiet", head + "^{commit}")
    if rc != 0 or not out.strip():
        return unreadable("the head ref %s" % head, err or "no such commit")

    # --no-renames: with rename detection on, a migration renumbered downward is
    # reported as R100 and never reaches the added list, so the one edit most likely
    # to produce a below-high-water file would pass clean. Without it the same edit
    # is an add - the new path is judged - plus a delete. A rename that keeps a
    # number above the high-water still passes: the new path's number is what is
    # judged, not how the path got there.
    rc, out, err = git(
        "diff",
        "--no-renames",
        "-z",
        "--diff-filter=A",
        "--name-only",
        base,
        head,
        "--",
        "supabase/migrations",
    )
    if rc != 0:
        return unreadable("the added files between %s and %s" % (base, head), err)

    # is not None, not truthiness: a file numbered 0 is present, and 0 is falsy.
    added = [(number(p), p) for p in paths(out) if number(p) is not None]
    bad = [(n, p) for n, p in added if n <= top]
    if bad:
        for n, p in bad:
            print(
                "::error::%s is numbered %d, at or below %s's highest migration %d. "
                "A migration at or below the high-water is skipped by the applier and never runs. "
                "Renumber it above %d and update anything inside it that names its own number: "
                "the version is written into the file body as well as the filename, so renaming "
                "the file alone leaves a body that still says %d."
                % (p, n, base, top, top, n)
            )
        print("refused: %d added migration(s) at or below the high-water %d" % (len(bad), top))
        return EXIT_REFUSED

    print(
        "ok: every added migration is above %s's highest (%d); %d added file(s) checked"
        % (base, top, len(added))
    )
    return EXIT_CLEAN


if __name__ == "__main__":
    sys.exit(main())
