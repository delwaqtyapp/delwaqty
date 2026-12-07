#!/usr/bin/env python3
"""Parse every migration, rollback and pgTAP test file as SQL and as PL/pgSQL. No database.

Why this exists: a migration that does not parse fails halfway through an
apply, leaving a half-migrated database, which is worse than a plain bug.
Reading a 6,000-line file does not catch that; parsing it does. 749 shipped
with two anchor declarations written below BEGIN instead of in DECLARE: a
syntax error every reviewer read past and no other gate in this repo looks for.

pgTAP test files are here for the same reason, one layer out. They were checked
only when the pgTAP job reached them, which is after the database builds, so a
typo in one costs a red CI cycle to discover and a test file that never runs
costs nothing at all - the same shape as a guard whose reach is narrower than
its name. Their SQL is the SQL that asserts money moved, so it is worth reading
before the job does.

They are not plain SQL, though: pgTAP files run through psql and use two client
commands, `\\i file` to pull a file in and `\\g /dev/null` to throw a statement's
output away instead of ending it with a semicolon. Five files in this tree use
them, and a parser handed the raw file fails on the first one. split_client_
commands() removes them before parsing and leaves every backslash inside a
string, a quoted identifier or a dollar-quoted body alone: 'pharmacy\\_%'
ESCAPE '\\' is a value, not a command.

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
import os
import re
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_DIRS = ('supabase/migrations', 'supabase/rollback', 'supabase/tests')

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


def split_client_commands(sql):
    """The SQL with psql meta-commands replaced by ';', plus what was replaced.

    A meta-command is client syntax, not SQL: `\\i file` pulls another file in,
    and `\\g` (or `\\gset`, `\\gexec`) sends the current statement's output
    somewhere instead of ending it with a semicolon. Replacing rather than
    deleting matters: `SELECT ... \\g /dev/null` carries no semicolon, so
    deleting the command would run that statement into the next one and report a
    syntax error that is not there.

    Returns (sql, commands_replaced, includes). A backslash inside a string, a
    quoted identifier or a dollar-quoted body is copied through untouched.
    """
    out = []
    includes = []
    replaced = 0
    index = 0
    length = len(sql)
    while index < length:
        char = sql[index]
        if char == "'":
            escaped = (index > 0 and sql[index - 1] in 'Ee'
                       and (index < 2 or not (sql[index - 2].isalnum()
                                              or sql[index - 2] == '_')))
            cursor = index + 1
            while cursor < length:
                if escaped and sql[cursor] == '\\':
                    cursor += 2
                    continue
                if sql[cursor] == "'":
                    if cursor + 1 < length and sql[cursor + 1] == "'":
                        cursor += 2
                        continue
                    cursor += 1
                    break
                cursor += 1
            out.append(sql[index:cursor])
            index = cursor
            continue
        if char == '"':
            cursor = index + 1
            while cursor < length:
                if sql[cursor] == '"':
                    if cursor + 1 < length and sql[cursor + 1] == '"':
                        cursor += 2
                        continue
                    cursor += 1
                    break
                cursor += 1
            out.append(sql[index:cursor])
            index = cursor
            continue
        if char == '-' and sql.startswith('--', index):
            cursor = sql.find('\n', index)
            cursor = length if cursor < 0 else cursor
            out.append(sql[index:cursor])
            index = cursor
            continue
        if char == '/' and sql.startswith('/*', index):
            depth = 1
            cursor = index + 2
            while cursor < length and depth:
                if sql.startswith('/*', cursor):
                    depth += 1
                    cursor += 2
                    continue
                if sql.startswith('*/', cursor):
                    depth -= 1
                    cursor += 2
                    continue
                cursor += 1
            out.append(sql[index:cursor])
            index = cursor
            continue
        if char == '$':
            tag = re.match(r'\$[A-Za-z_][A-Za-z0-9_]*\$|\$\$', sql[index:])
            if tag:
                closer = sql.find(tag.group(0), index + len(tag.group(0)))
                if closer >= 0:
                    end = closer + len(tag.group(0))
                    out.append(sql[index:end])
                    index = end
                    continue
        if char == '\\':
            cursor = sql.find('\n', index)
            cursor = length if cursor < 0 else cursor
            command = sql[index:cursor]
            if command.startswith('\\i '):
                includes.append(command[3:].strip())
            replaced += 1
            out.append(';')
            index = cursor
            continue
        out.append(char)
        index += 1
    return ''.join(out), replaced, includes


def self_test():
    """The scanner is the part that can be wrong silently, so it is tested."""
    cases = [
        ('a \\g terminator ends the statement it follows',
         "SELECT 1 \\g /dev/null\nSELECT 2;\n", "SELECT 1 ;\nSELECT 2;\n", 1),
        ('an \\i include is replaced and its path returned',
         "\\i supabase/rollback/880_x.sql\nSELECT 1;\n", ";\nSELECT 1;\n", 1),
        ('a backslash inside a string literal is a value, not a command',
         "SELECT 1 WHERE 'pharmacy\\_%' LIKE 'x' ESCAPE '\\';\n",
         "SELECT 1 WHERE 'pharmacy\\_%' LIKE 'x' ESCAPE '\\';\n", 0),
        ('a backslash inside a dollar-quoted body is a value',
         "DO $$ BEGIN PERFORM 'a\\g b'; END $$;\n",
         "DO $$ BEGIN PERFORM 'a\\g b'; END $$;\n", 0),
        ('a doubled quote does not end the literal early',
         "SELECT 'it''s \\g here';\n", "SELECT 'it''s \\g here';\n", 0),
        ('an E-string backslash escape does not end the literal early',
         "SELECT E'it\\'s \\g';\n", "SELECT E'it\\'s \\g';\n", 0),
        ('a comment mentioning a backslash is a comment',
         "-- run with \\g in psql\nSELECT 1;\n", "-- run with \\g in psql\nSELECT 1;\n", 0),
    ]
    failures = 0
    for label, given, expected, commands in cases:
        got, replaced, includes = split_client_commands(given)
        ok = got == expected and replaced == commands
        if label.startswith('an \\i'):
            ok = ok and includes == ['supabase/rollback/880_x.sql']
        if ok:
            print('self-test ok: %s (%d command(s))' % (label, replaced))
        else:
            failures += 1
            print('self-test FAIL: %s' % label)
            print('    given    %r' % given)
            print('    expected %r, got %r' % (expected, got))
            print('    commands expected %d, got %d; includes %r'
                  % (commands, replaced, includes))
    if failures:
        print('self-test: %d of %d cases wrong' % (failures, len(cases)))
        return 1
    print('self-test: %d cases ok' % len(cases))
    return 0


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
    if '--self-test' in argv[1:]:
        return self_test()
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
    client_commands = 0
    for path in paths:
        rel = os.path.relpath(path, ROOT)
        sql = io.open(path, encoding='utf-8').read()
        sql, replaced, includes = split_client_commands(sql)
        client_commands += replaced
        for included in includes:
            if not any(included.startswith(d + '/') for d in DEFAULT_DIRS):
                sys.stderr.write('%s: includes %s, which no directory here is '
                                 'parsed from\n' % (rel, included))
                failures += 1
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
    print('check_sql_parse: %d file(s) parse as SQL and PL/pgSQL (%.1fs, %d known parser '
          'limit(s), %d psql command(s) set aside)'
          % (len(paths), took, excused, client_commands))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
