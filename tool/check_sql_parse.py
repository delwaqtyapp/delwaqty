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
    1  at least one file failed to parse, or a named path is not there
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
    # A path that is not there is refused, not opened. This check used to raise
    # FileNotFoundError here, which reads as a crash rather than a refusal, and
    # tool/check_zero_input_refusal.py caught it by probing every checker with a
    # path that does not exist. An input that is not there is not a pass.
    missing = [p for p in paths if not os.path.isfile(p)]
    if missing:
        sys.stderr.write(
            'check_sql_parse: %d named path(s) are not readable files: %s\n'
            'Refusing: an input that is not there is not a pass.\n'
            % (len(missing), ', '.join(os.path.relpath(p, ROOT) for p in missing[:5])))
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
    # The scope is part of the count. The tree holds 1317 .sql files and this reads two
    # directories of it, so "724 file(s) parse" without them is a true number that invites the
    # wrong conclusion - the money lane quoted 726 on a branch with two more migrations and it
    # looked like drift until the directories were named.
    named = argv[1:]
    scope = (' + '.join(DEFAULT_DIRS)) if not named else ('the tree, plus %d named path(s)' % len(named))
    print('check_sql_parse: %d file(s) parse as SQL and PL/pgSQL under %s (%.1fs, %d known parser '
          'limit(s))' % (len(paths), scope, took, excused))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
