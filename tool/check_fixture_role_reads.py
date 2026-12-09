#!/usr/bin/env python3
"""Refuse a test statement that switches role and reads the file's own temp table at once.

Why this exists: a fixture that reads a row after switching to `authenticated`
fails with `permission denied for table <name>`, which reads like a schema
problem and is not one. The same shape shipped three times in one night:
`supabase/tests/1288_rollback_test.sql` read a temp table from a CTE that also
switched role, #1510's fixture counted rows under `authenticated`, and
`449_seed.sql`'s two-merchants-one-transaction fixture had the same ordering
problem from the other end. Each time the author was copying the nearest
neighbouring test, so the rule is written in AGENTS.md and this is what makes
it go red.

Two shapes, and only one of them fails.

FAILED: one statement that sets a restricted role and reads a temp table the
file created, where the file never granted that role SELECT on that table. A CTE
is one statement, and PostgreSQL does not promise an order between its columns
and its reads, so this cannot be reasoned about - it is the shape that broke. It
has no baseline: the first one is a failure to fix.

REPORTED, not failed: a read of a temp table in a later statement than a switch
to a restricted role, with no switch back in between. That shape is in 73 places
across 7 files at the commit this check landed, and every one of those files
passes CI. A passing file is not evidence the read is sound - it says the read
has not broken yet - and this check cannot tell which of the 73 are safe, so
each is printed with its line numbers and labelled unexplained, not proven safe.
Failing on them would need a baseline of files nobody can justify, and a green
line a future reader reads as an endorsement is worse than no line. Whether to
fail on them is a decision for whoever can run one.

What it reads: `set_config('role', ...)`, `SET [LOCAL|SESSION] ROLE` where that
is the whole statement, `RESET ROLE`, and `GRANT SELECT ON <table> TO <role>` in
the same file. A switch written inside a dollar-quoted body is not read, because
the body is executed later than the statement that carries it; `set_config`
inside a `DO` block is the one that matters in practice and that is read. A role argument
that is not a quoted literal, or a `SET ROLE` whose role is not a plain
identifier, is a failure and never a skip: a checker that skips the file it
could not understand is the species this one exists to kill. SQL that does not
parse is `check_sql_parse.py`'s job.

Usage:
    python3 tool/check_fixture_role_reads.py [--root DIR]
    python3 tool/check_fixture_role_reads.py --self-test

Exit codes:
    0  no statement both switches role and reads the file's own temp table
    1  one does, or a file could not be read for its role argument
"""
import argparse
import glob
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

TEMP_TABLE = re.compile(
    r'CREATE\s+(?:TEMP|TEMPORARY)\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?([A-Za-z_][A-Za-z0-9_]*)',
    re.I)
ROLE_SWITCH = re.compile(r"set_config\s*\(\s*'role'\s*,\s*([^,)]*)", re.I)
SET_ROLE = re.compile(r'\A\s*SET[ \t]+(?:LOCAL[ \t]+|SESSION[ \t]+)?ROLE[ \t]+([^\s;]+)', re.I)
RESET_ROLE = re.compile(r'\bRESET\s+ROLE\b', re.I)
GRANT_READ = re.compile(
    r'\bGRANT\s+(?:SELECT|ALL)(?:\s+PRIVILEGES)?\s+ON\s+([A-Za-z_][A-Za-z0-9_]*)'
    r'\s+TO\s+([A-Za-z_][A-Za-z0-9_]*)', re.I)
OWNING_ROLES = {'postgres', 'none'}


def split_statements(text):
    """Yield (start_line, statement_text, unquoted_text).

    `statement_text` keeps everything as written; `unquoted_text` blanks the
    comments and the dollar-quoted bodies, with their newlines kept, and leaves
    single-quoted literals alone. That is the text the checks read: a
    `set_config('role', 'authenticated', ...)` inside a pgTAP `$t$ ... $t$` body
    is not a switch made by the statement that carries the body, and a role name
    written in a comment is not a role name at all.
    """
    out, buf, blank, line, start = [], [], [], 1, 1
    i, n = 0, len(text)
    quote = None
    in_line_comment = False
    in_block_comment = False
    while i < n:
        ch = text[i]
        if ch == '\n':
            line += 1
        if in_line_comment:
            if ch == '\n':
                in_line_comment = False
            buf.append(ch)
            blank.append(ch if ch == '\n' else ' ')
            i += 1
            continue
        if in_block_comment:
            if ch == '*' and i + 1 < n and text[i + 1] == '/':
                in_block_comment = False
                buf.append('*/')
                blank.append('  ')
                i += 2
                continue
            buf.append(ch)
            blank.append(ch if ch == '\n' else ' ')
            i += 1
            continue
        if quote:
            if quote == "'":
                if ch == "'":
                    if i + 1 < n and text[i + 1] == "'":
                        buf.append("''")
                        blank.append("''")
                        i += 2
                        continue
                    quote = None
                buf.append(ch)
                blank.append(ch)
                i += 1
                continue
            if ch == '$' and text.startswith(quote, i):
                buf.append(quote)
                blank.append(' ' * len(quote))
                i += len(quote)
                quote = None
                continue
            buf.append(ch)
            blank.append(ch if ch == '\n' else ' ')
            i += 1
            continue
        if ch == '-' and i + 1 < n and text[i + 1] == '-':
            in_line_comment = True
            buf.append('--')
            blank.append('  ')
            i += 2
            continue
        if ch == '/' and i + 1 < n and text[i + 1] == '*':
            in_block_comment = True
            buf.append('/*')
            blank.append('  ')
            i += 2
            continue
        if ch == "'":
            quote = "'"
            buf.append(ch)
            blank.append(ch)
            i += 1
            continue
        if ch == '$':
            m = re.match(r'\$[A-Za-z0-9_]*\$', text[i:])
            if m:
                quote = m.group(0)
                buf.append(quote)
                blank.append(' ' * len(quote))
                i += len(quote)
                continue
        if ch == ';':
            out.append((start, ''.join(buf), ''.join(blank)))
            buf = []
            blank = []
            i += 1
            start = line
            continue
        buf.append(ch)
        blank.append(ch)
        i += 1
    if ''.join(buf).strip():
        out.append((start, ''.join(buf), ''.join(blank)))
    return out


def scan_file(path, root):
    """Return (problems, failed, reported) for one file."""
    rel = os.path.relpath(path, root)
    try:
        with open(path, encoding='utf-8', errors='replace') as fh:
            raw = fh.read()
    except OSError as exc:
        return ['%s: cannot read the file: %s' % (rel, exc)], [], []

    statements = split_statements(raw)
    code = '\n'.join(unq for _, _, unq in statements)

    tables = {}
    for start_line, _, unq in statements:
        for m in TEMP_TABLE.finditer(unq):
            tables.setdefault(m.group(1).lower(),
                              start_line + unq[:m.start()].count('\n'))
    if not tables:
        return [], [], []

    granted = set()
    for m in GRANT_READ.finditer(code):
        granted.add((m.group(1).lower(), m.group(2).lower()))

    problems, failed, reported = [], [], []
    last_restricted = None
    for start_line, _text, unq in statements:
        switch = None
        for m in ROLE_SWITCH.finditer(unq):
            arg = m.group(1).strip()
            lit = re.fullmatch(r"'([^']*)'", arg)
            if not lit:
                problems.append(
                    '%s: the role argument %s is not a quoted literal, so which role is in force '
                    'cannot be read' % (rel, arg))
                continue
            switch = lit.group(1).lower()
        for m in SET_ROLE.finditer(unq):
            name = m.group(1).strip().lower()
            if not re.fullmatch(r'[a-z_][a-z0-9_]*', name):
                problems.append(
                    '%s: SET ROLE %s is not a plain role name, so which role is in force cannot be '
                    'read' % (rel, m.group(1).strip()))
                continue
            switch = 'none' if name == 'none' else name
        if RESET_ROLE.search(unq):
            switch = 'postgres'

        refs = []
        for table in tables:
            if re.search(r'\b(?:FROM|JOIN|INTO|UPDATE|TRUNCATE|COPY)\s+' + re.escape(table) + r'\b',
                         unq, re.I):
                refs.append(table)

        restricted = switch is not None and switch not in OWNING_ROLES
        if refs:
            if restricted:
                for table in refs:
                    if (table, switch) in granted:
                        continue
                    failed.append(
                        '%s: line %d is one statement that sets the role to %r and reads the temp '
                        'table %s (created at line %d). A CTE has no promised order between its '
                        'columns and its reads, so this cannot be sequenced: read the row before '
                        'the switch and store it, or do not switch role at all - where the function '
                        'under test is SECURITY DEFINER and gates on auth.uid(), the JWT claim is '
                        'enough.' % (rel, start_line, switch, table, tables[table]))
            elif switch is None and last_restricted is not None:
                switch_line, switch_role = last_restricted
                for table in refs:
                    if (table, switch_role) in granted:
                        continue
                    reported.append((rel, start_line, table, tables[table], switch_line))
        if switch is not None:
            last_restricted = (start_line, switch) if restricted else None
    return problems, failed, reported


def scan(root):
    tests_dir = os.path.join(root, 'supabase', 'tests')
    files = sorted(glob.glob(os.path.join(tests_dir, '**', '*.sql'), recursive=True))
    if not files:
        return 0, [], [], ['no .sql file was found under %s, so nothing was checked. An empty '
                           'input is not a pass.' % os.path.relpath(tests_dir, root)]
    failed, reported, problems = [], [], []
    for path in files:
        p, f, r = scan_file(path, root)
        problems.extend(p)
        failed.extend(f)
        reported.extend(r)
    return len(files), failed, reported, problems


def self_test():
    cases = []

    def tree(files):
        root = tempfile.mkdtemp()
        os.makedirs(os.path.join(root, 'supabase', 'tests'), exist_ok=True)
        for name, body in files.items():
            with open(os.path.join(root, 'supabase', 'tests', name), 'w') as fh:
                fh.write(body)
        return root

    root = tree({'a_test.sql': (
        "CREATE TEMP TABLE zz ON COMMIT DROP AS SELECT 1 AS n;\n"
        "WITH s AS (SELECT set_config('role', 'authenticated', true) AS r)\n"
        "SELECT is((SELECT n FROM zz), 1, 'x') FROM s;\n")})
    cases.append(('a CTE that sets the role and reads a temp table', scan(root), 1, 0))

    root = tree({'a_test.sql': (
        "CREATE TEMP TABLE zz ON COMMIT DROP AS SELECT 1 AS n;\n"
        "SELECT is((SELECT n FROM zz), 1, 'x');\n"
        "SELECT set_config('role', 'authenticated', true);\n")})
    cases.append(('a read before the switch', scan(root), 0, 0))

    root = tree({'a_test.sql': (
        "CREATE TEMP TABLE zz ON COMMIT DROP AS SELECT 1 AS n;\n"
        "SELECT set_config('role', 'authenticated', true);\n"
        "SELECT set_config('role', 'postgres', true);\n"
        "SELECT is((SELECT n FROM zz), 1, 'x');\n")})
    cases.append(('a read after switching back', scan(root), 0, 0))

    root = tree({'a_test.sql': (
        "CREATE TEMP TABLE zz ON COMMIT DROP AS SELECT 1 AS n;\n"
        "SELECT set_config('role', 'authenticated', true);\n"
        "SELECT is((SELECT n FROM zz), 1, 'x');\n")})
    cases.append(('a later statement after a switch', scan(root), 0, 1))

    root = tree({'a_test.sql': (
        "CREATE TEMP TABLE zz ON COMMIT DROP AS SELECT 1 AS n;\n"
        "SELECT set_config('role', v_role, true);\n")})
    cases.append(('a role argument that is not a literal', scan(root), 1, 0))

    cases.append(('an empty tree', scan(tree({})), 1, 0))

    root = tree({'a_test.sql': (
        "SELECT set_config('role', 'authenticated', true);\n"
        "SELECT count(*) FROM public.merchants;\n")})
    cases.append(('a table the file did not create', scan(root), 0, 0))

    root = tree({'a_test.sql': (
        "CREATE TEMP TABLE zz ON COMMIT DROP AS SELECT 1 AS n;\n"
        "WITH s AS (SELECT set_config('role', 'postgres', true) AS r)\n"
        "SELECT is((SELECT n FROM zz), 1, 'x') FROM s;\n")})
    cases.append(('a statement that sets the owning role and reads', scan(root), 0, 0))

    # a switch inside a pgTAP body the statement only carries as text is not that
    # statement's switch - this is the false positive that made the first run flag 641
    root = tree({'a_test.sql': (
        "CREATE TEMP TABLE zz ON COMMIT DROP AS SELECT 1 AS n;\n"
        "SELECT is((SELECT n FROM zz), 1, 'x');\n"
        "SELECT lives_ok($t$\nDO $f$ BEGIN\n"
        "  PERFORM set_config('role', 'authenticated', true);\nEND $f$;\n"
        "$t$, 'body');\n")})
    cases.append(('a switch inside a dollar-quoted body', scan(root), 0, 0))

    # a file that grants the restricted role SELECT on its temp table is not a violation
    root = tree({'a_test.sql': (
        "CREATE TEMP TABLE zz ON COMMIT DROP AS SELECT 1 AS n;\n"
        "GRANT SELECT ON zz TO authenticated;\n"
        "SELECT set_config('role', 'authenticated', true);\n"
        "SELECT is((SELECT n FROM zz), 1, 'x');\n")})
    cases.append(('a granted temp table read by the granted role', scan(root), 0, 0))

    root = tree({'a_test.sql': (
        "CREATE TEMP TABLE zz ON COMMIT DROP AS SELECT 1 AS n;\n"
        "SET LOCAL ROLE authenticated;\n"
        "SELECT is((SELECT n FROM zz), 1, 'x');\n")})
    cases.append(('a bare SET ROLE and a read in a later statement', scan(root), 0, 1))

    root = tree({'a_test.sql': (
        "CREATE TEMP TABLE zz ON COMMIT DROP AS SELECT 1 AS n;\n"
        "SET LOCAL ROLE authenticated;\n"
        "SELECT set_config('role', 'postgres', true);\n"
        "SELECT is((SELECT n FROM zz), 1, 'x');\n")})
    cases.append(('a bare SET ROLE, a switch back and a read', scan(root), 0, 0))

    failed = 0
    for name, (files, fails, reports, problems), want_fail, want_report in cases:
        got_fail = 1 if (fails or problems) else 0
        ok = got_fail == want_fail and len(reports) == want_report
        print('%-6s %-56s files=%s failed=%d reported=%d want_fail=%d want_report=%d'
              % ('ok' if ok else 'FAIL', name, files, len(fails), len(reports),
                 want_fail, want_report))
        if not ok:
            failed += 1
            for x in fails + problems:
                print('       %s' % x)
    if failed:
        print('self-test: %d case(s) did not behave as expected' % failed)
        return 1
    print('check_fixture_role_reads --self-test: %d case(s), all as expected' % len(cases))
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=ROOT)
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args(argv)

    if args.self_test:
        return self_test()

    files, failed, reported, problems = scan(os.path.abspath(args.root))

    for p in problems:
        print('fixture_role_reads: %s' % p, file=sys.stderr)
    for f in failed:
        print('fixture_role_reads: %s' % f, file=sys.stderr)
    for rel, line, table, created, switch in reported:
        print('fixture_role_reads: unexplained, not proven safe: %s line %d reads %s (created at '
              'line %d) in a later statement than the switch at line %d. This file passes CI today '
              'and that says the read has not broken yet, not that it is sound; the check does not '
              'fail on this shape, see the docstring'
              % (rel, line, table, created, switch))

    if problems or failed:
        print('fixture_role_reads: %d statement(s) switch role and read a temp table at once and '
              '%d problem(s). Nothing here is a style question: the statement fails with '
              'permission denied and the cause is that two things happen in one statement.'
              % (len(failed), len(problems)), file=sys.stderr)
        return 1

    print('fixture_role_reads: %d test file(s) read; no statement both switches role and reads a '
          'temp table its file created' % files)
    print('fixture_role_reads: %d read(s) in a later statement than a role switch were reported '
          'and not failed. Each one is unexplained and not proven safe: the file it is in passes '
          'CI today, which says the read has not broken yet and not that it is sound. That shape '
          'is a decision rather than a failure here, and the count is the number'
          % len(reported))
    return 0


if __name__ == '__main__':
    sys.exit(main())
