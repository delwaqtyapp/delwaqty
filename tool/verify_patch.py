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

Five parsing traps, each of which produced a wrong verdict here before it was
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
  4. A PATCH WITH NO `diff --git` HEADER PARSED TO ZERO FILES AND PASSED. A
     plain unified diff (`--- a/x` / `+++ b/x`, no git preamble) yielded an empty
     file list, and an empty list is a loop that never runs: the verdict printed
     PASS having checked nothing. Plain diffs are parsed now, and ZERO FILES IS A
     REFUSAL, not a pass. A guard that cannot fail is worse than no guard,
     because it is counted as one.
  5. A FILE NAMED WITH NO HUNKS IS ALSO A REFUSAL. A header with nothing under it
     says the patch touches the file but gives the arithmetic nothing to check.

A mismatch is a hard failure: exit 1, with the file, the counts and the expected
line count printed. A patch whose base ref does not contain a file it modifies
prints NO-BASE for that file and fails, because the line count cannot be checked.
"""
import argparse, os, re, subprocess, sys


def _header_pair(lines, i):
    """True when line i is a file header pair (`--- path` then `+++ path`).

    Checked before hunk accounting because a `--- ` line inside a hunk is
    otherwise indistinguishable from a removal whose text starts with `--`
    (trap 1), and a boundary arriving mid-hunk would be counted as one more
    removed line. The path token must look like a path: no spaces, and a dot.
    """
    if not (lines[i].startswith('--- ') and i + 1 < len(lines)
            and lines[i + 1].startswith('+++ ')):
        return False
    def ok(t):
        t = t[4:].split('\t')[0].strip()
        if t == '/dev/null':
            return True          # a new or deleted file names no path here
        return bool(t) and ' ' not in t and '.' in t
    return ok(lines[i]) and ok(lines[i + 1])


def _path_of(line):
    path = line[4:].split('\t')[0].strip()
    if path.startswith('b/'):
        path = path[2:]
    if path.endswith('.orig'):
        path = path[:-5]
    return path


def parse(patch):
    lines = open(patch, encoding='utf-8', errors='replace').read().splitlines()
    files, cur, in_hunk, skip_headers = [], None, False, False
    for i, line in enumerate(lines):
        if line == '-- ':
            break
        if line.startswith('diff --git '):
            m = re.match(r'diff --git a/(\S+) b/(\S+)', line)
            cur = {'path': m.group(2), 'hunks': 0, 'add': 0, 'rem': 0, 'new': False, 'del': False}
            files.append(cur); in_hunk = False; skip_headers = True; continue
        if _header_pair(lines, i):
            if skip_headers:
                skip_headers = False; continue
            path = _path_of(lines[i + 1])
            if files and files[-1]['path'] == path and files[-1]['hunks'] == 0:
                # trap 6: a header pair repeated for the same file before its
                # first hunk (a doubled `--- /dev/null` / `+++ b/x`). It names
                # one file, not two, and the second pair is the one with hunks.
                cur = files[-1]
            else:
                cur = {'path': path, 'hunks': 0, 'add': 0, 'rem': 0,
                       'new': lines[i][4:].split('\t')[0].strip() == '/dev/null',
                       'del': path == '/dev/null'}
                files.append(cur)
            in_hunk = False; continue
        if in_hunk:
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
        if cur is None:
            continue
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
    files = parse(a.patch)
    if not files:                              # trap 4: a guard that cannot fail
        print(f"  NO-FILES {a.patch}: parsed zero files. A patch that names no file "
              f"cannot be verified, and an empty list must not read as a pass.")
        print("HUNKS_TOTAL=0 FILES=0 RESULT=REFUSED")
        return 2
    ok, total = True, 0
    for f in files:
        p = os.path.join(a.tree, f['path']); total += f['hunks']
        if f['del']:
            print(f"  deleted {f['path']}"); continue
        if f['hunks'] == 0 and not f['new']:    # trap 5
            print(f"  FAIL    {f['path']}: named with no hunks, nothing to check"); ok = False; continue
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
    print(f"HUNKS_TOTAL={total} FILES={len(files)} RESULT={'PASS' if ok else 'FAIL'}")
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
