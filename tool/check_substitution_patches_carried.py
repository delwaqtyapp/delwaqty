#!/usr/bin/env python3
"""Refuse a full-body function replacement that drops a patch made by substitution.

A migration can add a guard to a function it does not define: 708 does it by
reading pg_get_functiondef, checking an anchor appears exactly once, and
replacing the anchor with the anchor plus the guard. Nothing records that the
guard exists - it lives only in the installed body. A later migration that
replaces the whole body (CREATE OR REPLACE FUNCTION ... full text) and writes it
from the ORIGINAL body therefore drops the guard silently, and the earlier
migration's own anchor check does not run again to notice.

That happened on 2026-12-09: 708 injected a cash-collection gate into
_record_delivery_earnings, 1163 replaced the body from 595's text, and a cash
ride then settled before the captain collected the cash. 531's test caught it;
nothing else did.

This checker is deliberately narrow. It does not try to understand arbitrary
patching. It carries a list of the (function, marker, patched-in migration)
triples this pattern has already bitten, and refuses any later full-body
definition of that function whose file does not contain the marker. Adding a
triple is a one-line change, and it should be added the moment another
substitution patch is written for a function that is later replaced.

Exit codes: 0 nothing dropped, 1 a marker was dropped, 2 could not run.

Usage: tool/check_substitution_patches_carried.py [--root DIR] [--self-test]
"""
import argparse
import os
import re
import sys
import tempfile

# (function name, the exact marker text the patch injects, migration number that injects it)
PATCHES = [
    ('_record_delivery_earnings',
     '708: cash settles only after the captain collects the cash', 708),
    ('_record_order_settlement',
     '708: cash settles only after the captain collects the cash', 708),
    ('_mwallet_post',
     '749: snapshot the grace at episode start', 749),
]

DEF_RE = r'CREATE\s+OR\s+REPLACE\s+FUNCTION\s+public\.%s\s*\('


def scan(root):
    migdir = os.path.join(root, 'supabase', 'migrations')
    if not os.path.isdir(migdir):
        raise SystemExit('check_substitution_patches_carried: no %s, so there is nothing to check' % migdir)
    files = []
    for name in os.listdir(migdir):
        m = re.match(r'(\d{3,4})_.*\.sql$', name)
        if m:
            files.append((int(m.group(1)), name))
    files.sort()
    failures = []
    for fn, marker, patched_in in PATCHES:
        pat = re.compile(DEF_RE % re.escape(fn))
        for num, name in files:
            if num <= patched_in:
                continue
            text = open(os.path.join(migdir, name), encoding='utf-8', errors='replace').read()
            if not pat.search(text):
                continue
            if marker not in text:
                failures.append((num, name, fn, marker, patched_in))
    return files, failures


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default='.')
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args(argv)

    if args.self_test:
        with tempfile.TemporaryDirectory() as tmp:
            os.makedirs(os.path.join(tmp, 'supabase', 'migrations'))
            d = os.path.join(tmp, 'supabase', 'migrations')
            open(os.path.join(d, '708_a.sql'), 'w').write('-- 708: cash settles only after the captain collects the cash\n')
            # a later full-body replace that carries the marker: fine
            open(os.path.join(d, '800_b.sql'), 'w').write(
                'CREATE OR REPLACE FUNCTION public._record_delivery_earnings(p uuid)\n-- 708: cash settles only after the captain collects the cash\n')
            _, failures = scan(tmp)
            if failures:
                print('self-test FAILED: a carried marker was reported as dropped')
                return 1
            # a later full-body replace that drops it: must be refused
            open(os.path.join(d, '900_c.sql'), 'w').write(
                'CREATE OR REPLACE FUNCTION public._record_delivery_earnings(p uuid)\n-- nothing about cash here\n')
            _, failures = scan(tmp)
            if not failures or failures[0][2] != '_record_delivery_earnings':
                print('self-test FAILED: a dropped marker was not reported')
                return 1
            print('self-test ok: carried marker passes, dropped marker is refused')
            return 0

    files, failures = scan(args.root)
    if failures:
        for num, name, fn, marker, patched_in in failures:
            print('%s:%d: replaces the body of %s but does not carry the marker %r that %d injected by substitution'
                  % (name, num, fn, marker, patched_in), file=sys.stderr)
        print('check_substitution_patches_carried: %d dropped marker(s); write the replacement from the installed '
              'body, not from the original' % len(failures), file=sys.stderr)
        return 1
    print('check_substitution_patches_carried: ok, %d function(s) tracked, %d migration(s) read'
          % (len(PATCHES), len(files)))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
