#!/usr/bin/env python3
"""Parse every migration and rollback file as SQL and as PL/pgSQL. No database.

Why this exists: a migration that does not parse fails halfway through an
apply, leaving a half-migrated database, which is worse than a plain bug.
Reading a 6,000-line file does not catch that; parsing it does. 749 shipped
with two anchor declarations written below BEGIN instead of in DECLARE: a
syntax error every reviewer read past and no other gate in this repo looks for.

Runs in seconds. Needs pglast (pip install pglast).

Usage:
    python3 tool/check_sql_parse.py [extra paths...]

Exit codes:
    0  every file parses as SQL and as PL/pgSQL (known parser limits aside)
    1  at least one file failed to parse
    2  the parser is not installed (fail loudly, do not silently pass)
"""
import glob
import io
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
# relpath -> the exact parser message excused there.
#
# The message is stored whole, not matched by substring. The first version
# excused a file when its message merely contained "is not a known variable",
# so any other unknown variable in that same file - a typo, a renamed column, a
# body that lost its DECLARE - was excused too, silently, because the file was
# on the list. An excuse is for one message, not for a file.
KNOWN_LIMITS = {
    'supabase/migrations/444_staff_admin_exec.sql': (
        '"v_staff.sync_state" is not a known variable',
    ),
    'supabase/migrations/652_thread_region_into_permission_checks.sql': (
        'Not implemented (LookupExplicitNamespace only supports pg_catalog and public)',
    ),
    'supabase/migrations/655_row_permission_requires_unscoped_grant.sql': (
        'Not implemented (LookupExplicitNamespace only supports pg_catalog and public)',
    ),
    'supabase/migrations/665_delivery_status_scopes_ride_region.sql': (
        'Not implemented (LookupExplicitNamespace only supports pg_catalog and public)',
    ),
    'supabase/rollback/652_thread_region_into_permission_checks_rollback.sql': (
        'Not implemented (LookupExplicitNamespace only supports pg_catalog and public)',
    ),
    'supabase/rollback/655_row_permission_requires_unscoped_grant_rollback.sql': (
        'Not implemented (LookupExplicitNamespace only supports pg_catalog and public)',
    ),
    'supabase/rollback/665_delivery_status_scopes_ride_region_rollback.sql': (
        'Not implemented (LookupExplicitNamespace only supports pg_catalog and public)',
    ),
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


def main(argv):
    try:
        from pglast import parse_plpgsql, parse_sql
    except ImportError:
        sys.stderr.write(
            'check_sql_parse: pglast is not installed.\n'
            '  pip install pglast\n'
            'Refusing to pass silently: without the parser this check proves nothing.\n')
        return 2

    paths = targets(argv[1:])
    if not paths:
        sys.stderr.write('check_sql_parse: no .sql files found\n')
        return 1

    started = time.time()
    failures = 0
    excused = 0
    for path in paths:
        rel = os.path.relpath(path, ROOT)
        sql = io.open(path, encoding='utf-8').read()
        try:
            parse_sql(sql)
        except Exception as exc:  # noqa: BLE001 - any parse failure is the finding
            sys.stderr.write('%s: SQL parse failed: %s\n' % (rel, exc))
            failures += 1
            continue
        try:
            parse_plpgsql(sql)
        except Exception as exc:  # noqa: BLE001
            msg = str(exc).strip()
            if msg in KNOWN_LIMITS.get(rel, ()):
                excused += 1
                # Named, not counted: the log says which limitation was excused
                # so a reader can tell it from the one that was not.
                sys.stderr.write('%s: excused parser limitation: %s\n' % (rel, msg))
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
