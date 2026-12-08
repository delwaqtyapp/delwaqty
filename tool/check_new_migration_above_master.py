#!/usr/bin/env python3
"""A migration a PR adds must be numbered above the highest migration on origin/master.

A new file whose leading digits are at or below master's highest is refused by the
applier wherever the registry high-water is at or above that number, so it merges,
reports success and never runs. This catches that at authoring time.
"""
import re, subprocess, sys

BASE = "origin/master"
if "--base" in sys.argv:
    BASE = sys.argv[sys.argv.index("--base") + 1]

def sh(*a):
    return subprocess.run(a, capture_output=True, text=True, check=True).stdout

def number(path):
    m = re.match(r"supabase/migrations/(\d+)_", path)
    return int(m.group(1)) if m else None

def master_max():
    names = sh("git", "ls-tree", "-r", "--name-only", BASE, "--", "supabase/migrations").splitlines()
    nums = [n for n in (number(p) for p in names) if n is not None]
    if not nums:
        sys.exit("could not read any migration number from %s: refusing to report a pass" % BASE)
    return max(nums)

def added(head):
    out = sh("git", "diff", "--diff-filter=A", "--name-only", BASE, head,
             "--", "supabase/migrations").splitlines()
    return [(number(p), p) for p in out if number(p) is not None]

def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--") and a != BASE]
    head = args[0] if args else "HEAD"
    top = master_max()
    bad = []
    for n, p in added(head):
        if n <= top:
            bad.append((n, p))
    if bad:
        for n, p in bad:
            print("::error::%s is numbered %d, at or below master's highest migration %d on %s. "
                  "A migration at or below the high-water is skipped by the applier and never runs. "
                  "Renumber it above %d." % (p, n, top, BASE, top))
        print("refused: %d added migration(s) at or below master's highest (%d)" % (len(bad), top))
        return 1
    print("ok: every added migration is above master's highest (%d); %d added file(s) checked"
          % (top, len(added(head))))
    return 0

if __name__ == "__main__":
    sys.exit(main())
