#!/usr/bin/env python3
"""List comments and docs that cite a migration number with no file behind it.

THIS IS A CANDIDATE LIST. IT IS NOT A DETECTOR AND IT MUST NOT GATE A MERGE.

It reports references whose number has no file in supabase/migrations, supabase/rollback or
supabase/migrations_archive, with the file, the line and the line's text, so a person reads a
couple of dozen lines and picks the real ones out. It cannot tell a defect from prose:

  * 749 line 2049 says "after 800", with no path and no word "migration". That is the reference
    that prompted this script, and this script does not catch it. A pattern narrow enough to be
    safe misses it; a pattern wide enough to catch it flags every bare three-digit number in the
    tree, which is thousands of lines.
  * Ranges read as single numbers ("migrations 450-555"), historical narrative in the decision
    log reads as a live reference, and the archive holds 001-060, which later files cite constantly.

Measured on master 05c08da3 with the archive excluded: 26 hits over 11 distinct numbers (37, 434,
450, 600, 684, 705, 714, 752, 805, 987, 1119), of which roughly half are prose or ranges. The real
ones found by reading were 434, 600, 752 and 805.

Exit status is 0 whether or not it finds anything, because nothing should gate on this. It prints
the count so a person can see whether the tree got worse.
"""
import os
import re
import sys

ROOTS = ("supabase/migrations", "supabase/rollback", "supabase/migrations_archive")
SCAN_EXT = (".sql", ".sh", ".md", ".py")
PATTERN = re.compile(r"migration[s]?\s+(\d{3,4})\b|migrations/(\d{3,4})_")


def known_numbers(root):
    nums = set()
    for d in ROOTS:
        p = os.path.join(root, d)
        if not os.path.isdir(p):
            continue
        for f in os.listdir(p):
            m = re.match(r"^(\d+)_", f)
            if m:
                nums.add(int(m.group(1)))
    return nums


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    known = known_numbers(root)
    hits = []
    for dp, dn, fn in os.walk(root):
        if "/.git" in dp or "/node_modules" in dp:
            continue
        for f in sorted(fn):
            if not f.endswith(SCAN_EXT):
                continue
            p = os.path.join(dp, f)
            try:
                lines = open(p, encoding="utf-8", errors="ignore").read().splitlines()
            except OSError:
                continue
            for i, line in enumerate(lines, 1):
                for m in PATTERN.finditer(line):
                    n = int(m.group(1) or m.group(2))
                    if n not in known:
                        hits.append((n, p, i, line.strip()[:160]))
    for n, p, i, text in sorted(hits):
        print("%-5d %s:%d  %s" % (n, p, i, text))
    print("")
    print("candidates: %d hit(s) over %d distinct number(s)" % (len(hits), len({h[0] for h in hits})))
    print("This is a candidate list, not a defect count. Read the lines; do not gate on this.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
