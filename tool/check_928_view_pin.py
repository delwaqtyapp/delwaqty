#!/usr/bin/env python3
"""928's pinned view definitions must agree across the migration and the rollback.

The migration pins 851's account_wallet_balances so it can refuse to build on a
predecessor that has drifted, and it creates 928's. The rollback pins 928's so it
can refuse to undo a view that has drifted, and it restores 851's. Each pinned
definition therefore appears twice - once in the migration, once in the rollback -
and the two copies can drift apart silently, which would make one of the two
guards compare against a definition that no longer exists anywhere.

This checks that the two copies of each definition are the same SQL. Comments are
not part of that comparison: PostgreSQL's deparser never emits them, so a comment
cannot make a guard pass or fail, and two copies that differ only in a comment are
the same definition. Everything else is compared, including comments' effect on
line structure: a comment that swallowed the line after it would silently drop a
real expression from one copy, so the stripper stops at the newline and the
self-test below fails if it ever stops eating it.

It reads only files in the repository it lives in: no arguments, no author-local
paths.

Run: python3 tool/check_928_view_pin.py
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MIGRATION = ROOT / 'supabase/migrations/928_wallet_summary_truth.sql'
ROLLBACK = ROOT / 'supabase/rollback/928_wallet_summary_truth_rollback.sql'

DOLLAR_TAG = re.compile(r'\$[A-Za-z_0-9]*\$')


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


def strip_comments(sql):
    """Remove -- comments that are outside string literals and dollar quotes.

    A -- inside a quoted literal is data, not a comment, and the deparser keeps
    it; a comment itself is never deparsed. The newline that ends a comment is
    kept, so the line after it stays a line of its own.
    """
    out = []
    i, n = 0, len(sql)
    in_single = False
    in_dollar = None
    while i < n:
        ch = sql[i]
        if in_dollar is not None:
            if sql.startswith(in_dollar, i):
                out.append(in_dollar)
                i += len(in_dollar)
                in_dollar = None
                continue
            out.append(ch)
            i += 1
            continue
        if in_single:
            out.append(ch)
            if ch == "'":
                if i + 1 < n and sql[i + 1] == "'":
                    out.append("'")
                    i += 2
                    continue
                in_single = False
            i += 1
            continue
        if ch == "'":
            in_single = True
            out.append(ch)
            i += 1
            continue
        if ch == '$':
            m = DOLLAR_TAG.match(sql, i)
            if m:
                in_dollar = m.group(0)
                out.append(in_dollar)
                i += len(in_dollar)
                continue
        if ch == '-' and i + 1 < n and sql[i + 1] == '-':
            j = sql.find('\n', i)
            if j == -1:
                break
            i = j
            continue
        out.append(ch)
        i += 1
    return ''.join(out)


def normalise(sql):
    return ' '.join(strip_comments(sql).split())


def self_test():
    """The comparison must be blind to comments and awake to everything else."""
    bad = []
    # a comment whose newline was eaten would swallow the next line, and two
    # different definitions would compare equal
    left = "SELECT a\n-- a comment\nFROM t"
    right = "SELECT a\n"
    if normalise(left) == normalise(right):
        bad.append('a comment swallowed the line after it')
    # -- inside a string literal is data
    if "'a--b'" not in normalise("SELECT 'a--b' AS x"):
        bad.append('a -- inside a string literal was stripped as a comment')
    # a quoted string containing a quote is still a string
    if "'it''s--x'" not in normalise("SELECT 'it''s--x' AS x"):
        bad.append("an escaped quote inside a string literal broke the stripper")
    # a comment's text is not part of the definition
    if normalise("SELECT a -- one wording\nFROM t") != normalise("SELECT a -- another wording\nFROM t"):
        bad.append('a comment text difference changed the comparison')
    # and real SQL still compares unequal
    if normalise("SELECT a FROM t") == normalise("SELECT b FROM t"):
        bad.append('a real expression difference compared equal')
    return bad


def main():
    bad = self_test()
    if bad:
        for b in bad:
            print('928 view pin self-test: %s' % b)
        print('928 view pin self-test: the checker itself is broken - fix it, do not run it')
        return 1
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
