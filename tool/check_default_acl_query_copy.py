#!/usr/bin/env python3
"""Prove the default-ACL comparison the test runs is the comparison the migration runs.

Why this exists. 1412 refuses at apply time when a default ACL this session can change hands a client role
REFERENCES or TRIGGER on a future object. Its pgTAP file cannot call that refusal - the refusal lives inside
the migration's DO block, which is applied and never edited - so the test carries a copy of the query. A copy
is a second home for a security check: edit one and the suite keeps asserting the other, green. The only
thing that makes the copy a test of the real query rather than of itself is a comparison, and this is it.

What it proves. Every statement in the migration that mentions pg_default_acl and whose reachability filter
is `pg_has_role(current_user, d.defaclrole, 'USAGE')` - the refusing one, not the print-only one - appears
VERBATIM in the test file, after whitespace normalisation. Nothing else: not that the query is right, and not
that the test asserts what the query returns.

What it cannot do. It compares text. A rewrite of the query in both places that changes its meaning passes,
and so does a copy that appears in a comment. It is a drift alarm, not a proof of behaviour.

Usage:
    python3 tool/check_default_acl_query_copy.py [--root DIR] [--self-test]

Exit codes:
    0  every refusing pg_default_acl statement appears verbatim in the test
    1  a statement does not appear, or appears altered
    2  it cannot answer: no migration, no test, or no such statement in the migration
"""
import argparse
import os
import re
import sys


class Refused(Exception):
    pass


MIGRATION = 'supabase/migrations/1412_client_grant_residue_tripwire.sql'
TEST = 'supabase/tests/1412_client_grant_residue_test.sql'


def normalise(sql):
    """Whitespace-collapsed, comment-free text. Comments are removed because the copy may sit beside its own
    explanation without that being drift."""
    sql = re.sub(r'/\*.*?\*/', ' ', sql, flags=re.S)
    sql = re.sub(r'--[^\n]*', ' ', sql)
    return re.sub(r'\s+', ' ', sql).strip()


def statements(sql):
    """Split into statements on ';' after comment removal. Good enough for a file of plain SQL and DO blocks."""
    text = re.sub(r'/\*.*?\*/', ' ', sql, flags=re.S)
    text = re.sub(r'--[^\n]*', ' ', text)
    return [normalise(s) for s in text.split(';')]


def refusing_statements(migration_sql):
    found = []
    for s in statements(migration_sql):
        if ('pg_default_acl' in s
                and "pg_has_role(current_user, d.defaclrole, 'USAGE')" in s
                and 'NOT pg_has_role' not in s):
            # The statement may be wrapped in a DO block, so the piece that matters starts at its SELECT.
            # Comparing the wrapper too would demand the test carry a copy of the DO block's scaffolding.
            if 'SELECT ' in s:
                s = s[s.index('SELECT '):]
            found.append(s)
    if not found:
        raise Refused('the migration no longer contains a pg_default_acl statement with the reachability '
                      'filter, so this check cannot answer')
    return found


def check(root):
    mig = os.path.join(root, MIGRATION)
    test = os.path.join(root, TEST)
    for p in (mig, test):
        if not os.path.isfile(p):
            raise Refused('no %s, so this check cannot answer' % os.path.relpath(p, root))
    with open(mig, encoding='utf-8') as fh:
        migration_sql = fh.read()
    with open(test, encoding='utf-8') as fh:
        test_norm = normalise(fh.read())

    findings = []
    for stmt in refusing_statements(migration_sql):
        if stmt in test_norm:
            print('check_default_acl_query_copy: the refusing query is in the test verbatim (%d characters '
                  'after normalisation)' % len(stmt))
        else:
            # Say how far the copy gets, so the report names the drift rather than just denying it.
            words = stmt.split(' ')
            keep = 0
            for i in range(1, len(words) + 1):
                if ' '.join(words[:i]) in test_norm:
                    keep = i
                else:
                    break
            findings.append('the refusing query is not in the test verbatim; the copy agrees for its first '
                            '%d of %d words and then differs: %r'
                            % (keep, len(words), ' '.join(words[max(0, keep - 4):keep + 4])))
    if findings:
        for f in findings:
            sys.stderr.write('check_default_acl_query_copy: %s\n' % f)
        return 1
    return 0


def self_test():
    good_mig = """-- a comment
DO $do$
DECLARE v text;
BEGIN
  SELECT array_agg(format('%s | %s', pg_get_userbyid(d.defaclrole), a.privilege_type))
    FROM pg_default_acl d
   WHERE pg_has_role(current_user, d.defaclrole, 'USAGE')
     AND a.privilege_type IN ('REFERENCES', 'TRIGGER');
END
$do$;
"""
    good_test = """-- the copy, beside its explanation
create function pg_temp._1412_default_acl_refusal() returns text[] language sql stable as $q$
  SELECT array_agg(format('%s | %s', pg_get_userbyid(d.defaclrole), a.privilege_type))
    FROM pg_default_acl d
   WHERE pg_has_role(current_user, d.defaclrole, 'USAGE')
     AND a.privilege_type IN ('REFERENCES', 'TRIGGER')
$q$;
"""
    failures = []

    def run(mig_text, test_text, want):
        import tempfile
        with tempfile.TemporaryDirectory() as d:
            os.makedirs(os.path.join(d, 'supabase/migrations'))
            os.makedirs(os.path.join(d, 'supabase/tests'))
            with open(os.path.join(d, MIGRATION), 'w') as fh:
                fh.write(mig_text)
            with open(os.path.join(d, TEST), 'w') as fh:
                fh.write(test_text)
            try:
                got = check(d)
            except Refused:
                got = 2
        if got != want:
            failures.append('expected exit %d, got %d' % (want, got))

    run(good_mig, good_test, 0)
    # one word changed in the copy: the drift this exists to catch
    run(good_mig, good_test.replace("IN ('REFERENCES', 'TRIGGER')", "IN ('REFERENCES')"), 1)
    # a comment in the copy is not drift
    run(good_mig, good_test.replace('-- the copy, beside its explanation',
                                    '-- the copy\n-- explained over two lines'), 0)
    # the migration lost its query: refuse rather than pass
    run(good_mig.replace('pg_default_acl', 'some_other_catalog'), good_test, 2)
    # the test is gone: refuse
    run(good_mig, '', 1)

    if failures:
        for f in failures:
            sys.stderr.write('check_default_acl_query_copy --self-test: %s\n' % f)
        return 1
    print('check_default_acl_query_copy --self-test: 5 cases, all as expected')
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    try:
        return check(args.root)
    except Refused as e:
        sys.stderr.write('check_default_acl_query_copy: REFUSED: %s\n' % e)
        return 2


if __name__ == '__main__':
    sys.exit(main())
