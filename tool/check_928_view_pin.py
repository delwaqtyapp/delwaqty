#!/usr/bin/env python3
"""928's pinned view definitions must agree across the migration and the rollback.

The migration pins 851's account_wallet_balances so it can refuse to build on a
predecessor that has drifted, and it creates 928's. The rollback pins 928's so it
can refuse to undo a view that has drifted, and it restores 851's. Each pinned
definition therefore appears twice - once in the migration, once in the rollback -
and the two copies can drift apart silently, which would make one of the two
guards compare against a definition that no longer exists anywhere.

This checks that the two copies of each definition are the same SQL. It reads
only files in the repository it lives in: no arguments, no author-local paths.

Run: python3 tool/check_928_view_pin.py
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MIGRATION = ROOT / 'supabase/migrations/928_wallet_summary_truth.sql'
ROLLBACK = ROOT / 'supabase/rollback/928_wallet_summary_truth_rollback.sql'


def pinned(path, label):
    """The text between the -- >>> label / -- <<< label markers, without the
    CREATE line (the two copies legitimately differ there: one is a temp view,
    the other is the real view)."""
    text = path.read_text()
    start, end = '-- >>> %s\n' % label, '-- <<< %s\n' % label
    if text.count(start) != 1 or text.count(end) != 1:
        raise SystemExit('%s: expected exactly one %s block' % (path.name, label))
    body = text.split(start, 1)[1].split(end, 1)[0]
    lines = body.splitlines()
    if lines and lines[0].lstrip().upper().startswith('CREATE'):
        lines = lines[1:]
    return '\n'.join(lines).strip()


def normalise(sql):
    return ' '.join(sql.split())


def main():
    pairs = [
        ('851', pinned(MIGRATION, 'pin:851'), pinned(ROLLBACK, 'view:851')),
        ('928', pinned(MIGRATION, 'view:928'), pinned(ROLLBACK, 'pin:928')),
    ]
    bad = 0
    for name, migration_copy, rollback_copy in pairs:
        if normalise(migration_copy) != normalise(rollback_copy):
            bad += 1
            print('928 view pin: the migration and rollback copies of the %s view differ'
                  % name)
    if bad:
        print('928 view pin: %d definition(s) drifted - fix the copy, do not relax this check'
              % bad)
        return 1
    print('928 view pin: both pinned definitions agree across the migration and the rollback')
    return 0


if __name__ == '__main__':
    sys.exit(main())
