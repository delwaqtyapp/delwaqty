#!/usr/bin/env python3
"""Parse every migration and rollback file as SQL and as PL/pgSQL. No database.

Why this exists: a migration that does not parse fails halfway through an
apply, leaving a half-migrated database, which is worse than a plain bug.
Reading a 6,000-line file does not catch that; parsing it does. 749 shipped
with two anchor declarations written below BEGIN instead of in DECLARE: a
syntax error every reviewer read past and no other gate in this repo looks for.

Runs in seconds. Needs pglast (pip install pglast).

psql meta-commands: a rollback may be a psql script rather than plain SQL - a
`\gset`, an `\if ... \endif` block, a `\copy`. Those are client directives,
not SQL, and pglast rightly refuses them. They are removed before parsing, and
everything else is parsed unconditionally - including the SQL inside a
conditional, which psql might skip and this check will not. That is the point:
a mistake inside the branch cannot hide behind the branch.

Usage:
    python3 tool/check_sql_parse.py [extra paths...]
    python3 tool/check_sql_parse.py --self-test

Exit codes:
    0  every file parses as SQL and as PL/pgSQL (known parser limits aside)
    1  at least one file failed to parse
    2  the parser is not installed (fail loudly, do not silently pass)
"""
import glob
import io
import re
import os
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_DIRS = ('supabase/migrations', 'supabase/rollback')

# libpg_query's PL/pgSQL parser has no catalog, so it cannot resolve a record's
# fields or a non-public namespace. These two messages are the parser's limits,
# not findings. They are only excused for the files listed in KNOWN_LIMITS: a
# new occurrence anywhere else is a failure, because the same message is also
# what a typo'd variable looks like.
LIMIT_MESSAGES = (
    'is not a known variable',
    'Not implemented (LookupExplicitNamespace',
)

KNOWN_LIMITS = {
    # relpath: why the parser cannot handle it
    'supabase/migrations/444_staff_admin_exec.sql':
        'record field access on a %ROWTYPE it cannot see (v_staff.sync_state)',
    'supabase/migrations/652_thread_region_into_permission_checks.sql':
        'auth.* namespace',
    'supabase/migrations/655_row_permission_requires_unscoped_grant.sql':
        'auth.* namespace',
    'supabase/migrations/665_delivery_status_scopes_ride_region.sql':
        'auth.* namespace',
    'supabase/rollback/652_thread_region_into_permission_checks_rollback.sql':
        'auth.* namespace',
    'supabase/rollback/655_row_permission_requires_unscoped_grant_rollback.sql':
        'auth.* namespace',
    'supabase/rollback/665_delivery_status_scopes_ride_region_rollback.sql':
        'auth.* namespace',
}


def targets(extra):
    paths = []
    for d in DEFAULT_DIRS:
        paths.extend(sorted(glob.glob(os.path.join(ROOT, d, '*.sql'))))
    for p in extra:
        if any(c in p for c in '*?['):
            paths.extend(sorted(glob.glob(p)))
        else:
            paths.append(p)
    return paths


META_COMMAND = re.compile(r'^\s*\\')


def strip_psql_meta(sql):
    """Remove psql client directives, keeping every line of actual SQL.

    A line whose first non-space character is a backslash is a meta-command
    (\gset, \if, \endif, \copy, \echo). A trailing \gset on an otherwise
    complete statement is the same directive at the end of a line, so it is cut
    from the line and the statement is kept.
    """
    kept = []
    for line in sql.splitlines():
        if META_COMMAND.match(line):
            continue
        if TRAILING_GSET.search(line):
            # \gset terminates the statement for psql, so the statement needs
            # its semicolon back or the next statement runs into it.
            line = TRAILING_GSET.sub(';', line)
        kept.append(line)
    return '\n'.join(kept)


TRAILING_GSET = re.compile(r'\s+\\gset\s*$')


def self_test():
    """The parser change is only worth having if it is tested as a parser."""
    from pglast import parse_sql
    ok_sql = "SELECT to_regclass('audit.row_deletions') IS NOT NULL AS has \\gset\n\\if :has\nCREATE TABLE t(i int);\n\\endif\n\\copy (SELECT 1) TO '/tmp/x.csv' WITH CSV\n"
    bad_sql = "\\if :has\nCREATE TABLE (i int);\n\\endif\n"
    strip_only = "\\copy (SELECT 1) TO '/tmp/x.csv'\nSELECT 1;\n"

    cleaned = strip_psql_meta(ok_sql)
    if '\\' in cleaned:
        sys.stderr.write('self-test: a meta-command survived stripping\n')
        return 1
    if 'CREATE TABLE t(i int);' not in cleaned:
        sys.stderr.write('self-test: SQL inside an \\if block was dropped\n')
        return 1
    try:
        parse_sql(cleaned)
    except Exception as exc:  # noqa: BLE001
        sys.stderr.write('self-test: valid SQL inside a meta-command block failed to parse: %s\n' % exc)
        return 1
    try:
        parse_sql(strip_psql_meta(bad_sql))
        sys.stderr.write('self-test: broken SQL inside an \\if block parsed - the check would pass anything\n')
        return 1
    except Exception:  # noqa: BLE001 - this is the expected failure
        pass
    try:
        parse_sql(strip_psql_meta(strip_only))
    except Exception as exc:  # noqa: BLE001
        sys.stderr.write('self-test: a \\copy line was not skipped cleanly: %s\n' % exc)
        return 1
    print('check_sql_parse --self-test: meta-commands stripped, SQL inside them still parsed, broken SQL still caught')
    return 0


def main(argv):
    try:
        from pglast import parse_plpgsql, parse_sql
    except ImportError:
        sys.stderr.write(
            'check_sql_parse: pglast is not installed.\n'
            '  pip install pglast\n'
            'Refusing to pass silently: without the parser this check proves nothing.\n')
        return 2

    if argv[1:2] == ['--self-test']:
        return self_test()

    paths = targets(argv[1:])
    if not paths:
        sys.stderr.write('check_sql_parse: no .sql files found\n')
        return 1

    started = time.time()
    failures = 0
    excused = 0
    for path in paths:
        rel = os.path.relpath(path, ROOT)
        sql = strip_psql_meta(io.open(path, encoding='utf-8').read())
        try:
            parse_sql(sql)
        except Exception as exc:  # noqa: BLE001 - any parse failure is the finding
            sys.stderr.write('%s: SQL parse failed: %s\n' % (rel, exc))
            failures += 1
            continue
        try:
            parse_plpgsql(sql)
        except Exception as exc:  # noqa: BLE001
            msg = str(exc)
            if rel in KNOWN_LIMITS and any(m in msg for m in LIMIT_MESSAGES):
                excused += 1
                continue
            sys.stderr.write('%s: PL/pgSQL parse failed: %s\n' % (rel, msg))
            failures += 1

    took = time.time() - started
    if failures:
        sys.stderr.write('check_sql_parse: %d of %d file(s) failed to parse (%.1fs)\n'
                         % (failures, len(paths), took))
        return 1
    print('check_sql_parse: %d file(s) parse as SQL and PL/pgSQL (%.1fs, %d known parser limit(s))'
          % (len(paths), took, excused))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
