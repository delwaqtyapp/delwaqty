#!/usr/bin/env python3
"""Refuse a migration that writes to rows it does not create without saying so.

A migration that UPDATEs or DELETEs rows it does not create is making an
assumption about data that already exists. On a database built by the whole
chain that assumption usually holds, because a lower-numbered file seeded the
row. On a database built from a partial set - a restore, a registry with a gap,
production - it may not, and there are only three honest outcomes:

  asserts   the file fails when the row is absent, and says so in a message
  guarded   the file detects the absence and takes a named other path
  inert     the file changes nothing when the row is absent, and that is correct

The failure this check exists for is the fourth: a statement that silently
matches nothing and reports success, because it is indistinguishable from a fix
that ran.

Each top-level UPDATE or DELETE, and each one inside a DO block, that targets a
table the same file does not create must carry one declaration in the comment
block immediately above it:

    -- row-assumption: asserts
    -- row-assumption: guarded: <why>
    -- row-assumption: inert: <why>

This is a text check on purpose: what it enforces is a claim the file makes
about itself, and no database test can read a comment.
"""
import os
import re
import sys

DECL = re.compile(r'--\s*row-assumption:\s*(asserts|guarded|inert)\b\s*:?\s*(.*)')
WRITE = re.compile(r'\s*(UPDATE|DELETE\s+FROM)\s+(?:ONLY\s+)?(?:public\.)?"?([a-z0-9_]+)"?', re.I)
WRITE_LINE = re.compile(r'(?m)^[ \t]*(UPDATE|DELETE\s+FROM)\s+(?:ONLY\s+)?(?:public\.)?"?([a-z0-9_]+)"?', re.I)
CREATE_TABLE = re.compile(r'CREATE\s+(?:UNLOGGED\s+)?TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(?:public\.)?"?([a-z0-9_]+)"?', re.I)
DO_TAG = re.compile(r'\bDO\s+\$([A-Za-z0-9_]*)\$', re.I)
FUNC = re.compile(r'CREATE\s+(?:OR\s+REPLACE\s+)?(?:FUNCTION|PROCEDURE)\s+[^;]*?\bAS\s+\$([A-Za-z0-9_]*)\$', re.I)
TEMP = re.compile(r'^(pg_temp|_|tmp_)', re.I)


def blank(text, start, end):
    return text[:start] + ' ' * (end - start) + text[end:]


def strip_function_bodies(text):
    out = text
    for m in reversed(list(FUNC.finditer(text))):
        tag = '$' + m.group(1) + '$'
        j = text.find(tag, m.end())
        if j >= 0:
            out = blank(out, m.start(), j + len(tag))
    return out


def statements(text):
    """(offset, sql) for each statement, semicolons outside quotes and dollars."""
    out, start, i, n = [], 0, 0, len(text)
    while i < n:
        c = text[i]
        if c == '$':
            m = re.match(r'\$([A-Za-z0-9_]*)\$', text[i:])
            if m:
                tag = m.group(0)
                j = text.find(tag, i + len(tag))
                if j < 0:
                    break
                i = j + len(tag)
                continue
        if c == "'":
            j = i + 1
            while j < n and not (text[j] == "'" and text[j - 1] != '\\'):
                j += 1
            i = j + 1
            continue
        if text[i:i + 2] == '--':
            j = text.find('\n', i)
            i = n if j < 0 else j
            continue
        if c == ';':
            out.append((start, text[start:i]))
            start = i + 1
        i += 1
    if text[start:].strip():
        out.append((start, text[start:]))
    return out


def tables_created(text):
    return {m.group(1).lower() for m in CREATE_TABLE.finditer(text)}


def find_hits(text):
    """Writes to tables this file does not create: (offset, verb, table).

    Line-anchored on purpose: a statement is found where it starts a line, which
    covers top-level writes and writes inside a DO block's BEGIN/END without
    needing to parse either, and the function bodies are blanked first so a body
    that runs at call time is not mistaken for a migration-time write.
    """
    created = tables_created(text)
    body = strip_function_bodies(text)
    hits = []
    for m in WRITE_LINE.finditer(body):
        table = m.group(2).lower()
        if table in created or TEMP.match(table):
            continue
        hits.append((m.start(), m.group(1).upper().split()[0], table))
    return sorted(set(hits))


def declaration_above(text, offset, lookback=900):
    """The last declaration in the comment lines above the statement.

    Only comment lines count: a declaration inside a string literal is text the
    migration prints, not a claim it makes.
    """
    window = text[max(0, offset - lookback):offset]
    found = None
    for line in window.splitlines():
        stripped = line.lstrip()
        if not stripped.startswith('--'):
            continue
        m = DECL.search(stripped)
        if m:
            found = (m.group(1), m.group(2).strip())
    return found


def check_file(path):
    with open(path, encoding='utf-8', errors='replace') as fh:
        text = fh.read()
    problems = []
    for offset, verb, table in find_hits(text):
        decl = declaration_above(text, offset)
        if decl is None:
            line = text.count('\n', 0, offset) + 1
            problems.append((line, verb, table, 'no -- row-assumption: declaration'))
        elif decl[0] in ('guarded', 'inert') and not decl[1]:
            line = text.count('\n', 0, offset) + 1
            problems.append((line, verb, table, 'declared %s without a reason' % decl[0]))
    return problems


def load_baseline(path):
    """(path, verb, table) -> count of hits still accepted without a declaration."""
    budget = {}
    if not path or not os.path.exists(path):
        return budget
    with open(path, encoding='utf-8') as fh:
        for line in fh:
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            parts = line.split('\t')
            if len(parts) != 4:
                continue
            key = (parts[0], parts[1].upper(), parts[2].lower())
            budget[key] = int(parts[3])
    return budget


def run(paths, baseline=None, write_baseline=None):
    if write_baseline:
        counts = {}
        for path in paths:
            for _line, verb, table, _why in check_file(path):
                key = (os.path.basename(path), verb, table)
                counts[key] = counts.get(key, 0) + 1
        with open(write_baseline, 'w', encoding='utf-8') as fh:
            fh.write('# row-assumption baseline: writes that predate the check.\n')
            fh.write('# Generated %s. Each line is path<TAB>verb<TAB>table<TAB>count.\n' % __import__('datetime').date.today().isoformat())
            fh.write('# Remove a line when its file declares its row assumption; a count that\n')
            fh.write('# shrinks by annotating one statement is the check working.\n')
            for (path, verb, table), n in sorted(counts.items()):
                fh.write('%s\t%s\t%s\t%d\n' % (path, verb, table, n))
        print('wrote %s with %d entries' % (write_baseline, len(counts)))
        return 0
    budget = load_baseline(baseline)
    if not paths:
        print('refusing: no migration files to check - a check that passes on an '
              'empty set is not a check', file=sys.stderr)
        return 2
    total = 0
    known = 0
    for path in paths:
        for line, verb, table, why in check_file(path):
            key = (os.path.basename(path), verb, table)
            if budget.get(key, 0) > 0:
                budget[key] -= 1
                known += 1
                continue
            print('%s:%d: %s %s: %s' % (path, line, verb, table, why))
            total += 1
    if known:
        print('%d hit(s) accepted from the baseline; annotate them when you touch the file'
              % known, file=sys.stderr)
    if total:
        print('\n%d undeclared write(s). Each one is a claim about data that already '
              'exists: declare it asserts, guarded or inert, in the comment above the '
              'statement.' % total, file=sys.stderr)
        return 1
    print('ok: every write to a table this file does not create declares its row assumption')
    return 0


def self_test():
    import tempfile
    cases = [
        ('undeclared update', 'UPDATE public.orders SET x = 1 WHERE id = 1;\n', 1),
        ('declared asserts', '-- row-assumption: asserts\nUPDATE public.orders SET x = 1;\n', 0),
        ('declared guarded with reason', '-- row-assumption: guarded: fresh chains have no merchants\nUPDATE public.orders SET x = 1;\n', 0),
        ('guarded without reason', '-- row-assumption: guarded\nUPDATE public.orders SET x = 1;\n', 1),
        ('table created in the same file', 'CREATE TABLE public.t(a int);\nUPDATE public.t SET a = 2;\n', 0),
        ('delete is a write', 'DELETE FROM public.orders WHERE id = 1;\n', 1),
        ('write inside a DO block', 'DO $x$\nBEGIN\n  DELETE FROM public.orders;\nEND $x$;\n', 1),
        ('declared inside a DO block', 'DO $x$\nBEGIN\n  -- row-assumption: inert: nothing to convert on an empty database\n  DELETE FROM public.orders;\nEND $x$;\n', 0),
        ('write inside a function body is not a migration-time write',
         'CREATE OR REPLACE FUNCTION public.f() RETURNS void LANGUAGE plpgsql AS $b$\nBEGIN\n  UPDATE public.orders SET x = 1;\nEND $b$;\n', 0),
        ('declaration in a string does not count',
         "SELECT '-- row-assumption: asserts';\nUPDATE public.orders SET x = 1;\n", 1),
    ]
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        for name, body, want in cases:
            path = os.path.join(tmp, 'case.sql')
            with open(path, 'w', encoding='utf-8') as fh:
                fh.write(body)
            got = 1 if check_file(path) else 0
            status = 'ok' if got == want else 'FAIL'
            if got != want:
                failures += 1
            print('self-test %s: %s (expected %d, got %d)' % (status, name, want, got))
        empty = run([])
        status = 'ok' if empty == 2 else 'FAIL'
        if empty != 2:
            failures += 1
        print('self-test %s: an empty file list is refused (expected 2, got %d)' % (status, empty))
    print('self-test: %d failure(s)' % failures)
    return 1 if failures else 0


def main(argv):
    if '--self-test' in argv:
        return self_test()
    baseline = write_baseline = None
    rest = []
    i = 1
    while i < len(argv):
        if argv[i] == '--baseline' and i + 1 < len(argv):
            baseline = argv[i + 1]; i += 2; continue
        if argv[i] == '--write-baseline' and i + 1 < len(argv):
            write_baseline = argv[i + 1]; i += 2; continue
        rest.append(argv[i]); i += 1
    paths = [a for a in rest if not a.startswith('-')]
    if not paths:
        root = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                            'supabase', 'migrations')
        paths = sorted(os.path.join(root, f) for f in os.listdir(root)
                       if f.endswith('.sql')) if os.path.isdir(root) else []
    return run(paths, baseline=baseline, write_baseline=write_baseline)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
