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
import re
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

# Bodies the parser cannot judge, pinned one at a time as (relpath, line, message).
#
# Not a file allowlist: a file on a list excuses every body in it. Not a message match: the same
# sentence is exactly what a typo looks like - `v_cuont := 1` gives "v_cuont is not a known
# variable", so matching the words alone turns a typo into a green run with a line that calls it a
# documented limit. All three parts, or nothing: if 617 moves, the triple stops matching, the body
# is judged, it reds, and one line of reading says whether it moved or broke. Red is the safe
# direction. A second body that trips a parser limit is a person's decision, not a pattern's.
BODY_LIMITS = (
    ('supabase/rollback/617_platform_discovery_8_25_rollback.sql', 1716,
     '"v_staff.sync_state" is not a known variable'),
)


def pinned_body_limit(rel, line, msg):
    """The pinned (file, line, message) this failure matches, or None. All three parts must match."""
    for pin in BODY_LIMITS:
        if pin[0] == rel and pin[1] == line and pin[2] in msg:
            return pin
    return None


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


# A body handed to the database as a string is not SQL to the parser: `EXECUTE 'CREATE FUNCTION ...'`
# parses as a string literal, so everything inside it was unread. That is where a missing `;` hides -
# the file parses, applies, and the function fails at run time. Measured 2026-12-26: 386 EXECUTE
# literals across 54 files, and the four files that build a body by concatenation were the ones this
# check could not see into at all.
#
# This folds the concatenation when every piece is a literal, and parses the result. What it cannot
# fold - a body assembled from a variable, from format(), or from pieces separated by a comment - is
# counted and printed, never silently skipped: a body this check did not read is a body it cannot
# vouch for.
#
# What "parsed" means here, stated so the number is not read as more than it is: a folded
# `CREATE FUNCTION ... AS '<body>'` is parsed as SQL, and the body is still a string to the parser -
# PostgreSQL does not validate a function body at parse time either. So "N bodies parsed" means N whose
# STATEMENT parses, which is the class a missing semicolon inside the statement belongs to. It is not
# body validation.
_EXECUTE = re.compile(r'\bEXECUTE\s+', re.IGNORECASE)
_OPERAND = re.compile(r'\$([A-Za-z_0-9]*)\$')


def _operand(text, i):
    """One EXECUTE operand at i -> (kind, value, next index). Kinds: lit, var, format, other."""
    n = len(text)
    while i < n and text[i] in ' \t\r\n':
        i += 1
    if i >= n:
        return 'other', '', i
    if text[i] == "'":
        k = i + 1
        buf = []
        while k < n:
            if text[k] == "'":
                if k + 1 < n and text[k + 1] == "'":
                    buf.append("'")
                    k += 2
                    continue
                break
            buf.append(text[k])
            k += 1
        return 'lit', ''.join(buf), k + 1
    if text[i] == '$':
        m = _OPERAND.match(text, i)
        if m:
            tag = m.group(0)
            start = i + len(tag)
            end = text.find(tag, start)
            if end != -1:
                return 'lit', text[start:end], end + len(tag)
    m = re.match(r'format\s*\(', text[i:], re.IGNORECASE)
    if m:
        return 'format', '', i + m.end()
    m = re.match(r'[A-Za-z_][A-Za-z_0-9.]*', text[i:])
    if m:
        return 'var', m.group(0), i + m.end()
    return 'other', '', i


def _mask(text):
    """A same-length copy with comments and the insides of strings blanked out.

    The word EXECUTE appears inside comments and inside single-quoted messages - 35 of the 3992 matches
    on the tree are that - and a scan over the raw text reports them as statements it did not read,
    which is a line that contains no EXECUTE at all. Offsets are preserved so the operands can still be
    read from the original text.

    Dollar-quoted bodies are NOT masked: a DO block's body is real code that runs, and a function
    body's EXECUTE runs when the function is called, so both are statements worth reading. Blanking
    them would hide the very bodies this check exists for.
    """
    out = list(text)
    i = 0
    n = len(text)
    while i < n:
        if text.startswith('/*', i):
            end = text.find('*/', i + 2)
            end = n if end == -1 else end + 2
            for k in range(i, end):
                if out[k] != '\n':
                    out[k] = ' '
            i = end
            continue
        if text.startswith('--', i):
            end = text.find('\n', i)
            end = n if end == -1 else end
            for k in range(i, end):
                out[k] = ' '
            i = end
            continue
        if text[i] == "'":
            k = i + 1
            while k < n:
                if text[k] == "'":
                    if k + 1 < n and text[k + 1] == "'":
                        k += 2
                        continue
                    break
                k += 1
            for j in range(i + 1, min(k, n)):
                if out[j] != '\n':
                    out[j] = ' '
            i = k + 1
            continue
        i += 1
    return ''.join(out)


def _next_significant(text, i):
    """Index of the next character that is not whitespace, a /* ... */ comment, or a -- comment.

    `--` to end of line belongs here for the same reason `/* */` does: a comment between two
    operands is not the end of the chain. Leaving it out let a line comment stop the walk, and the
    `||` on the next line was never seen - which read a body that would not run as parsed.
    """
    n = len(text)
    while i < n:
        if text[i] in ' \t\r\n':
            i += 1
            continue
        if text.startswith('/*', i):
            end = text.find('*/', i + 2)
            if end == -1:
                return n
            i = end + 2
            continue
        if text.startswith('--', i):
            end = text.find('\n', i + 2)
            if end == -1:
                return n
            i = end + 1
            continue
        return i
    return n


def execute_bodies(text):
    """Yield (line, sql) for every EXECUTE whose whole body is a constant, and (line, None) for the rest."""
    masked = _mask(text)
    for m in _EXECUTE.finditer(masked):
        i = m.end()
        parts = []
        kinds = set()
        while True:
            kind, value, i = _operand(text, i)
            kinds.add(kind)
            if kind == 'lit':
                parts.append(value)
            if kind == 'format':
                depth = 1
                j = i
                while j < len(text) and depth:
                    if text[j] == '(':
                        depth += 1
                    elif text[j] == ')':
                        depth -= 1
                    j += 1
                i = j
            # The chain continues across a comment as well as across whitespace. `\s*\|\|` here
            # missed `EXECUTE 'a' -- note\n || 'b'`, and the operand walk then stopped with only
            # literals in hand: the fragment was yielded as the body and a body that would not run
            # was counted as parsed.
            nxt = _next_significant(text, i)
            if not text.startswith('||', nxt):
                break
            i = nxt + 2
        line = text.count('\n', 0, m.start()) + 1
        # A `||` still standing after the chain means the operand walk stopped early on something
        # between two pieces, and the body that would be parsed is a fragment. That is "not read",
        # never "parsed": a fragment parses and the real body does not. Comments no longer stop the
        # walk (that was the hole), so what lands here is an operator the walk does not follow.
        nxt = _next_significant(text, i)
        if text.startswith('||', nxt):
            yield line, None
            continue
        if kinds == {'lit'}:
            yield line, ''.join(parts)
        else:
            # EVERY execute lands in one of the two numbers. A token this function saw and did not
            # yield is a body it did not read, and a count that leaves a few out is the optimistic
            # number that makes a green run look like coverage.
            yield line, None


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


def self_test():
    """The shapes this check must read, must not read, and must not invent a failure for."""
    cases = [
        # text, want_read (bool), name
        ("EXECUTE 'SELECT 1' || ' FROM t';", True, "a constant concatenation is folded and read"),
        ("EXECUTE 'SELECT 1' /* c */ || ' FROM broken';", True,
         "a block comment between operands is folded across: the whole body is read, not a fragment"),
        ("EXECUTE 'CREATE FUNCTION f() RETURNS int AS ' /* c */ || '$q$ SELECT 1 $q$';", True,
         "a block comment between operands on a good body is read, not refused"),
        ("EXECUTE format('SELECT %s', v);", False, "format() is not read"),
        ("EXECUTE v_sql;", False, "a bare variable is not read"),
        ("EXECUTE E'SELECT 1';", False, "an E'' string is declined rather than guessed at"),
        ("EXECUTE 'SELECT 1';", True, "a single literal is read"),
        ("EXECUTE 'SELECT 1' -- note\n || ' FROM broken';", True,
         "a line comment between operands is folded across: the whole body is read, not a fragment"),
        ("EXECUTE 'CREATE FUNCTION f() RETURNS int AS ' -- note\n || '$q$ SELECT 1 $q$';", True,
         "a line comment between operands on a good body is read, not refused"),
    ]
    failures = 0
    for text, want_read, name in cases:
        got = list(execute_bodies(text))
        read = [b for _, b in got if b is not None]
        if (len(read) > 0) != want_read:
            print("FAIL  %s (read=%d of %d)" % (name, len(read), len(got)))
            failures += 1
        else:
            print("PASS  %s" % name)
    # Every EXECUTE the function sees lands in one of the two numbers.
    many = "EXECUTE 'A';\nEXECUTE v;\nEXECUTE format('B');\nEXECUTE 'C' || 'D';\n"
    if len(list(execute_bodies(many))) == 4:
        print("PASS  every EXECUTE is accounted for, read or not")
    else:
        print("FAIL  accounting: %d of 4 accounted" % len(list(execute_bodies(many))))
        failures += 1
    # The class this check exists for: a function body that will not run, inside a folded EXECUTE.
    # Without the second parse this body is "parsed" and the missing semicolon is invisible.
    from pglast import parse_plpgsql
    good = ("CREATE FUNCTION f() RETURNS int AS $q$ BEGIN IF true THEN RETURN 1; END IF; RETURN 0; "
            "END $q$ LANGUAGE plpgsql")
    bad = ("CREATE FUNCTION f() RETURNS int AS $q$ BEGIN IF true THEN RETURN 1 END IF; RETURN 0; "
           "END $q$ LANGUAGE plpgsql")
    try:
        parse_plpgsql(good)
        print("PASS  a good folded function body parses as PL/pgSQL")
    except Exception as exc:  # noqa: BLE001
        print("FAIL  the good body was refused: %s" % exc)
        failures += 1
    try:
        parse_plpgsql(bad)
        print("FAIL  a body missing a semicolon before END IF parsed - the class is invisible again")
        failures += 1
    except Exception:
        print("PASS  a body missing a semicolon before END IF is caught by the second parse")
    # The excusal is a triple, and each part is load-bearing. A message match alone excuses a typo:
    # `v_cuont := 1` produces exactly the sentence the pinned entry names.
    pinned = BODY_LIMITS[0]
    typo_body = ("CREATE FUNCTION f() RETURNS int AS $q$ DECLARE v int; BEGIN v_cuont := 1; "
                 "RETURN 0; END $q$ LANGUAGE plpgsql")
    try:
        parse_plpgsql(typo_body)
        print("FAIL  a typo'd variable parsed - the reproduction for this case is gone")
        failures += 1
    except Exception as exc:  # noqa: BLE001
        typo_msg = str(exc)
    checks = [
        (pinned[0], pinned[1], pinned[2], True, "the pinned triple is excused"),
        (pinned[0], pinned[1] + 1, pinned[2], False,
         "the same message one line away is NOT excused: a moved body reds"),
        ('supabase/migrations/999_elsewhere.sql', pinned[1], pinned[2], False,
         "the same message in another file is NOT excused: a file is not a licence"),
        (pinned[0], pinned[1], typo_msg, False,
         "a typo'd variable at the pinned file and line is NOT excused: the words alone are not a pin"),
    ]
    for rel, line, msg, want, name in checks:
        got = pinned_body_limit(rel, line, msg) is not None
        if got != want:
            print("FAIL  %s (excused=%s)" % (name, got))
            failures += 1
        else:
            print("PASS  %s" % name)
    print("---")
    print("self-test: %s" % ("pass" if failures == 0 else "%d failure(s)" % failures))
    return 1 if failures else 0


def main(argv):
    try:
        from pglast import parse_plpgsql, parse_sql
    except ImportError:
        sys.stderr.write(
            'check_sql_parse: pglast is not installed.\n'
            '  pip install pglast\n'
            'Refusing to pass silently: without the parser this check proves nothing.\n')
        return 2

    if '--self-test' in argv[1:]:
        return self_test()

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
    bodies_read = 0
    runtime_bodies = 0
    body_excused = []
    file_excused = []
    pins_used = set()
    for path in paths:
        rel = os.path.relpath(path, ROOT)
        sql = io.open(path, encoding='utf-8').read()
        try:
            parse_sql(sql)
        except Exception as exc:  # noqa: BLE001 - any parse failure is the finding
            sys.stderr.write('%s: SQL parse failed: %s\n' % (rel, exc))
            failures += 1
            continue
        # The bodies this file hands to the database as strings.
        for line, body in execute_bodies(sql):
            if body is None:
                runtime_bodies += 1
                continue
            try:
                parse_sql(body)
                # The body is usually a CREATE FUNCTION, whose PL/pgSQL is a string to the SQL parser:
                # without this, "parsed" means the statement parsed and the function's own body was
                # never looked at - which is the class this check exists for. Measured: of 390 folded
                # bodies exactly one trips this, and it is the parser's documented limit.
                parse_plpgsql(body)
            except Exception as exc:  # noqa: BLE001
                msg = str(exc)
                pin = pinned_body_limit(rel, line, msg)
                if pin is not None:
                    # Excused only as this exact file, at this exact line, with this exact message.
                    pins_used.add(pin)
                    body_excused.append((rel, line, msg.splitlines()[0][:120]))
                    continue
                sys.stderr.write('%s: EXECUTE body at line %d failed to parse: %s\n' % (rel, line, exc))
                failures += 1
                continue
            # One body, one line: a body that was excused is printed as excused and is not also
            # counted in the parsed number. Counting it in both made the parsed number read higher
            # than the number of bodies this check actually judged.
            bodies_read += 1
        try:
            parse_plpgsql(sql)
        except Exception as exc:  # noqa: BLE001
            msg = str(exc)
            if rel in KNOWN_LIMITS and any(m in msg for m in LIMIT_MESSAGES):
                file_excused.append((rel, msg.splitlines()[0][:120]))
                continue
            sys.stderr.write('%s: PL/pgSQL parse failed: %s\n' % (rel, msg))
            failures += 1
            continue

    # A pin that matched nothing is drift: the file was renamed, the body moved, or the limitation
    # went away. Left silent, the pin would keep excusing a line that no longer exists and the next
    # real failure at that spot would be excused by a stale entry. Only checked on a full-tree run,
    # because a run over named paths never sees most of the tree and would red on every invocation.
    unused_pins = [pin for pin in BODY_LIMITS if pin not in pins_used] if not argv[1:] else []
    if unused_pins:
        for pin in unused_pins:
            sys.stderr.write(
                'check_sql_parse: pinned parser limit no longer matches anything: %s line %d %r\n'
                '  Re-pin it or remove it. A stale pin excuses nothing and hides the next failure there.\n'
                % pin)
        failures += len(unused_pins)

    took = time.time() - started
    if failures:
        sys.stderr.write('check_sql_parse: %d of %d file(s) failed to parse (%.1fs)\n'
                         % (failures, len(paths), took))
        return 1
    print('check_sql_parse: %d file(s) parse as SQL and PL/pgSQL (%.1fs)' % (len(paths), took))
    # Stated every run, because a check that hides what it did not read is a check you cannot size.
    print('check_sql_parse: %d EXECUTE body/bodies parsed, %d composed at run time and not read'
          % (bodies_read, runtime_bodies))
    if file_excused:
        # Named with its message, not counted: "3 known limits" is a number a reader cannot size,
        # and the message is what tells them whether the parser or the file is the problem.
        for rel, msg in file_excused:
            print('check_sql_parse: %s excused by a pinned parser limit: %s' % (rel, msg))
    if body_excused:
        for rel, line, msg in body_excused:
            print('check_sql_parse: %s line %d body excused by a pinned parser limit: %s'
                  % (rel, line, msg))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
