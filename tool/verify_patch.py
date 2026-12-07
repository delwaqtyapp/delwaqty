#!/usr/bin/env python3
"""Verify that a patch applied fully: hunk count and resulting line count.

Why this exists: `git apply` exits 0 or 1, and a patch that applied with a hunk
silently absent looks exactly like one that applied whole. The cheap check is
arithmetic - every file's result must be base lines + added - removed - so it
needs the patch, the tree after applying, and the ref the patch was cut against.

Usage:
  tool/verify_patch.py PATCH [TREE] --base REF
  tool/verify_patch.py /downloads/x.patch . --base origin/master

BASE IS REQUIRED, WITH NO DEFAULT. A verifier that can compare against the wrong
ref will, and a default is what makes it do so silently: comparing against HEAD
on a branch that already contains the change reports every file as a mismatch.

Three parsing traps, each of which produced a wrong verdict here before it was
fixed. They are written down because the next person to touch this will
reintroduce them:
  1. A REMOVED SQL COMMENT READS AS A FILE HEADER. A removed line whose text
     starts with `--` renders in the patch as `--- ...`, which the naive parser
     takes for the `--- a/path` header. Hunk state must be tracked: only outside
     a hunk are `---` and `+++` headers.
  2. A `git format-patch` SIGNATURE READS AS A REMOVAL. format-patch appends a
     line of exactly `-- ` before the version signature; inside no hunk it is
     not diff content at all. Parsing stops at it.
  3. HEAD IS NOT THE BASE. See above. The default was removed rather than
     documented.

A mismatch is a hard failure: exit 1, with the file, the counts and the expected
line count printed. A patch whose base ref does not contain a file it modifies
prints NO-BASE for that file and fails, because the line count cannot be checked.
"""
import argparse, os, re, subprocess, sys


def parse(patch):
    files, cur, in_hunk = [], None, False
    for line in open(patch, encoding='utf-8', errors='replace').read().splitlines():
        if line == '-- ':                      # trap 2: format-patch signature
            break
        if line.startswith('diff --git '):
            m = re.match(r'diff --git a/(\S+) b/(\S+)', line)
            cur = {'path': m.group(2), 'hunks': 0, 'add': 0, 'rem': 0, 'new': False, 'del': False}
            files.append(cur); in_hunk = False; continue
        if cur is None:
            continue
        if in_hunk:                            # trap 1: hunk state decides what a prefix means
            if line.startswith('@@'):
                cur['hunks'] += 1; continue
            if line.startswith('+'):
                cur['add'] += 1; continue
            if line.startswith('-'):
                cur['rem'] += 1; continue
            if line.startswith(' ') or line == '' or line.startswith('\\'):
                continue
            in_hunk = False
        if line.startswith('@@'):
            cur['hunks'] += 1; in_hunk = True; continue
        if line.startswith('new file mode'):
            cur['new'] = True
        elif line.startswith('deleted file mode'):
            cur['del'] = True
    return files


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('patch')
    ap.add_argument('tree', nargs='?', default='.')
    ap.add_argument('--base', required=True, help='the ref the patch was cut against')
    a = ap.parse_args()
    ok, total = True, 0
    for f in parse(a.patch):
        p = os.path.join(a.tree, f['path']); total += f['hunks']
        if f['del']:
            print(f"  deleted {f['path']}"); continue
        if not os.path.exists(p):
            print(f"  FAIL    {f['path']}: absent after applying"); ok = False; continue
        actual = len(open(p, encoding='utf-8', errors='replace').read().splitlines())
        if f['new']:
            expected = f['add']
        else:
            try:
                base = subprocess.run(['git', 'show', f"{a.base}:{f['path']}"],
                                      capture_output=True, text=True, check=True).stdout
            except subprocess.CalledProcessError:
                print(f"  NO-BASE {f['path']}: {a.base} does not contain it"); ok = False; continue
            expected = len(base.splitlines()) + f['add'] - f['rem']
        verdict = 'ok' if actual == expected else 'MISMATCH'
        if actual != expected:
            ok = False
        print(f"  {verdict:8} {f['path']}: hunks={f['hunks']} +{f['add']}/-{f['rem']} "
              f"lines={actual} expected={expected}")
    print(f"HUNKS_TOTAL={total} FILES={len(parse(a.patch))} RESULT={'PASS' if ok else 'FAIL'}")
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
