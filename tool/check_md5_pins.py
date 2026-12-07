#!/usr/bin/env python3
"""Fail when a body-md5 pin in supabase/migrations changes class or target.

A pin is a bare 32-hex literal in a migration. It is one of three things:
  cross  - it matches a function body that a DIFFERENT file defines
  own    - it matches a body the same file defines
  no-body- it matches no body my scan can see (policy expression, index,
           fingerprint), or a body built by DDL the scan cannot read

What this protects: a four-line edit to a function body silently invalidates
every preflight that pinned the old body, and the failure surfaces later as a
red chain on somebody else's branch. The snapshot records what each pin was, so
the change is reported here, by file and line, before it becomes a build.

FLOOR, NOT CEILING. The scan reads dollar-quoted CREATE OR REPLACE bodies and
bare 32-hex literals. Bodies built by EXECUTE'd DDL, and digests written in any
other form, are invisible to it. Green here means "nothing the scan can see
changed", not "no pin broke".

Usage:
  tool/check_md5_pins.py                 # check against the snapshot
  tool/check_md5_pins.py --write-baseline# rewrite the snapshot (review the diff)
"""
import argparse, glob, hashlib, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MIG = os.path.join(ROOT, 'supabase', 'migrations')
SNAP = os.path.join(ROOT, 'tool', 'md5_pins_baseline.txt')

FN_RE = re.compile(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(?:public\.)?([a-zA-Z0-9_]+)'
                   r'\s*\((.*?)\)\s*(?:RETURNS.*?)?AS\s+\$([a-zA-Z0-9_]*)\$(.*?)\$\3\s*\$', re.S)
HEX_RE = re.compile(r'\b([0-9a-f]{32})\b')


def ordered(files):
    def key(p):
        b = os.path.basename(p)
        m = re.match(r'(\d+)', b)
        return (int(m.group(1)) if m else 0, b)
    return sorted(files, key=key)


def scan():
    files = ordered(glob.glob(os.path.join(MIG, '*.sql')))
    md5_to_defs = {}
    for f in files:
        text = open(f, encoding='utf-8', errors='replace').read()
        for m in FN_RE.finditer(text):
            h = hashlib.md5(m.group(4).encode()).hexdigest()
            md5_to_defs.setdefault(h, []).append((os.path.basename(f), m.group(1)))
    rows, bodies_pinned = [], {}
    for f in files:
        base = os.path.basename(f)
        for i, line in enumerate(open(f, encoding='utf-8', errors='replace'), 1):
            for h in HEX_RE.findall(line):
                defs = md5_to_defs.get(h)
                if not defs:
                    rows.append((base, h, 'no-body', '-', i)); continue
                for src, fn in defs:
                    cls = 'own' if src == base else 'cross'
                    rows.append((base, h, cls, f'{src}:{fn}', i))
                    bodies_pinned.setdefault(f'{src}:{fn}', set()).add(base)
    return rows, bodies_pinned


def load():
    if not os.path.exists(SNAP):
        return None
    out = []
    for line in open(SNAP, encoding='utf-8'):
        line = line.rstrip('\n')
        if not line or line.startswith('#'):
            continue
        parts = line.split('|')
        if len(parts) >= 4:
            out.append((parts[0], parts[1], parts[2], parts[3], int(parts[4]) if len(parts) > 4 and parts[4].isdigit() else 0))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--write-baseline', action='store_true')
    a = ap.parse_args()
    rows, bodies_pinned = scan()
    if a.write_baseline:
        with open(SNAP, 'w', encoding='utf-8') as fh:
            fh.write('# body-md5 pins in supabase/migrations, by file, digest, class and target.\n')
            fh.write('# Written by tool/check_md5_pins.py --write-baseline. Reviewed by hand once.\n')
            fh.write('# class: cross = another file defines the body; own = this file does;\n')
            fh.write('#        no-body = matches no body the scan can see (policy expression, index,\n')
            fh.write('#        fingerprint, or DDL the scan cannot read). Those are accepted, not noticed.\n')
            fh.write('# format: file|md5|class|target|line\n')
            for base, h, cls, target, line in sorted(rows, key=lambda r: (r[0], r[1], r[2], r[3])):
                fh.write(f'{base}|{h}|{cls}|{target}|{line}\n')
        print(f'md5 pins: wrote {len(rows)} row(s) to {os.path.relpath(SNAP, ROOT)}')
        return 0
    snap = load()
    if snap is None:
        print('md5 pins: no snapshot; run --write-baseline once and review it')
        return 1
    key = lambda r: (r[0], r[1], r[2], r[3])
    before = {key(r) for r in snap}
    now = {key(r) for r in rows}
    line_of = {(r[0], r[1], r[2], r[3]): r[4] for r in rows}
    lost = sorted(before - now)
    new = sorted(now - before)
    problems = []
    for base, h, cls, target in lost:
        problems.append(f'pin gone or retargeted: {base} pins {h} ({cls} -> {target}) no longer holds')
    for base, h, cls, target in new:
        problems.append(f'pin added or moved: {base}:{line_of.get((base,h,cls,target),0)} pins {h} ({cls} -> {target})')
    # a body that was pinned by someone and now is pinned by nobody
    before_bodies = {t for (_, _, c, t) in before if c != 'no-body'}
    now_bodies = {t for (_, _, c, t) in now if c != 'no-body'}
    for body in sorted(before_bodies - now_bodies):
        problems.append(f'body lost its last pin: {body} was pinned before and nothing pins it now')
    if problems:
        print('md5 pins: FAIL - the pin map changed. This is a floor, not a ceiling: bodies built by')
        print('md5 pins: EXECUTE\'d DDL and digests in other forms are invisible to this scan.')
        for p in problems:
            print('  ' + p)
        return 1
    print(f'md5 pins: ok - {len(now)} pin row(s) match the snapshot ({sum(1 for r in now if r[2]=="cross")} cross-file)')
    print('md5 pins: this is a floor, not a ceiling: EXECUTE\'d DDL and other digest forms are invisible.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
