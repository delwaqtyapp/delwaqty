#!/usr/bin/env python3
"""Refuse a new migration that ships no rollback.

check_rollback_coverage.py proves that a rollback removes what its migration
creates. It is blind to the migration that ships no rollback at all, because
its own rule is that a migration without a rollback file is out of scope
rather than a failure. On 2026-12-07 #983 arrived with nine migrations and one
rollback and every gate on that PR was green, for exactly that reason.

This is the ratchet. tool/rollback_presence_baseline.txt names every migration
that had no rollback when this check landed; those are known debt and stay
visible in one file instead of blocking the repository. A migration that is
not named there and has no rollback fails the gate.

The list only shrinks. An entry whose migration now has a rollback, or whose
migration no longer exists, is itself a failure: otherwise the file slowly
becomes a record of what used to be true and the count stops meaning anything.

A rollback is supabase/rollback/<stem>_rollback.sql, the same convention
scripts/run_rollback.sh and check_rollback_coverage.py already read.

Usage:
    python3 tool/check_rollback_presence.py
    python3 tool/check_rollback_presence.py --self-test

Exit 0 when every migration either has a rollback or is named in the baseline.
Exit 1 on a migration with no rollback that the baseline does not name.
Exit 2 when the baseline is stale: an entry that no longer describes debt.
"""

import argparse
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASELINE = ROOT / 'tool' / 'rollback_presence_baseline.txt'


def read_baseline(path):
    """Every non-comment line, stripped. Order is not significant."""
    names = []
    for line in path.read_text(encoding='utf-8').splitlines():
        line = line.strip()
        if not line or line.startswith('#'):
            continue
        names.append(line)
    return names


def survey(mig_dir, rb_dir):
    """Return (migrations, missing): every migration stem, and those with no rollback."""
    migrations = sorted(p.stem for p in Path(mig_dir).glob('*.sql'))
    missing = [s for s in migrations if not (Path(rb_dir) / (s + '_rollback.sql')).exists()]
    return migrations, missing


def check(mig_dir, rb_dir, baseline_path):
    """Return (new_debt, stale_entries, counts) without printing anything."""
    migrations, missing = survey(mig_dir, rb_dir)
    baseline = read_baseline(Path(baseline_path))
    named = set(baseline)
    new_debt = [s for s in missing if s not in named]
    stale = [s for s in baseline if s not in set(missing)]
    return new_debt, stale, (len(migrations), len(missing), len(baseline))


def report(new_debt, stale, counts, baseline_path):
    total, missing, baselined = counts
    print('rollback presence: %d migration(s), %d with no rollback, %d named in the baseline'
          % (total, missing, baselined))
    failed = False
    if new_debt:
        failed = True
        print()
        print('FAIL: %d migration(s) ship no rollback and are not in the baseline:' % len(new_debt))
        for s in new_debt:
            print('  %s  (expected supabase/rollback/%s_rollback.sql)' % (s, s))
        print()
        print('A new migration meets the current bar, not the historical average. Write the')
        print('rollback, or prove it cannot be written and say so in review. Do not add a line')
        print('to %s: the list only shrinks.' % baseline_path)
    if stale:
        failed = True
        print()
        print('FAIL: %d baseline entr(ies) no longer describe debt:' % len(stale))
        for s in stale:
            has = (ROOT / 'supabase' / 'rollback' / (s + '_rollback.sql')).exists()
            why = 'now has a rollback' if has else 'no longer a migration'
            print('  %s  (%s)' % (s, why))
        print()
        print('Delete those lines. A baseline that is not pruned is a record of what used to be')
        print('true, and its count stops meaning anything.')
    return 1 if new_debt else (2 if stale else 0)


def self_test():
    """Three cases, run through the real check, in a throwaway tree."""
    ok = True
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        mig = root / 'supabase' / 'migrations'
        rb = root / 'supabase' / 'rollback'
        mig.mkdir(parents=True)
        rb.mkdir(parents=True)
        base = root / 'baseline.txt'

        (mig / '001_old.sql').write_text('select 1;\n')
        (mig / '002_new.sql').write_text('select 2;\n')
        (mig / '003_covered.sql').write_text('select 3;\n')
        (rb / '003_covered_rollback.sql').write_text('select 3;\n')
        base.write_text('# a comment\n001_old\n')

        new_debt, stale, counts = check(mig, rb, base)
        if new_debt != ['002_new']:
            print('self-test FAILED: expected 002_new as new debt, got %r' % (new_debt,))
            ok = False
        if stale:
            print('self-test FAILED: expected no stale entries, got %r' % (stale,))
            ok = False

        # a covered migration is not debt, and a baselined one is not reported again
        base.write_text('001_old\n002_new\n')
        new_debt, stale, counts = check(mig, rb, base)
        if new_debt or stale:
            print('self-test FAILED: a fully covered tree reported %r / %r' % (new_debt, stale))
            ok = False

        # the baseline only shrinks: a rollback added later makes its entry stale
        (rb / '002_new_rollback.sql').write_text('select 2;\n')
        new_debt, stale, counts = check(mig, rb, base)
        if stale != ['002_new']:
            print('self-test FAILED: expected 002_new stale once it has a rollback, got %r' % (stale,))
            ok = False

        # and a migration that disappears takes its entry with it
        base.write_text('001_old\n')
        (mig / '001_old.sql').unlink()
        new_debt, stale, counts = check(mig, rb, base)
        if stale != ['001_old']:
            print('self-test FAILED: expected 001_old stale once the migration is gone, got %r' % (stale,))
            ok = False

    if ok:
        print('self-test passed: new debt fails, baselined debt passes, the baseline only shrinks')
    return 0 if ok else 1


def main():
    parser = argparse.ArgumentParser(description='Refuse a new migration that ships no rollback.')
    parser.add_argument('--self-test', action='store_true',
                        help='run the cases in a throwaway tree and exit')
    parser.add_argument('--root', default=None,
                        help='repository root to check (default: this file\'s parent directory)')
    parser.add_argument('--baseline', default=None,
                        help='baseline file to read (default: tool/rollback_presence_baseline.txt)')
    args = parser.parse_args()

    if args.self_test:
        return self_test()

    root = Path(args.root).resolve() if args.root else ROOT
    baseline = Path(args.baseline) if args.baseline else root / 'tool' / 'rollback_presence_baseline.txt'
    new_debt, stale, counts = check(root / 'supabase' / 'migrations', root / 'supabase' / 'rollback', baseline)
    return report(new_debt, stale, counts, baseline)


if __name__ == '__main__':
    sys.exit(main())
