#!/usr/bin/env python3
"""Parse-check every supabase/rollback/*.sql without needing a database.

Why this exists: 613, 614 and 615 shipped rollbacks whose guard block ended
with `END $r;` instead of `END $r$;`. Nothing caught it - CI never runs these
files - and the first time anyone found out was on a disposable database,
where Postgres answered 42601 (unterminated dollar-quoted string). A rollback
that cannot parse is a safety net that is not there, and three live money
functions had one.

The check lexes each file the way Postgres does for the constructs that
matter here:

  - line comments (-- ...), block comments (/* ... */, nestable),
    single-quoted strings ('' escape, E'\\'' escape), double-quoted
    identifiers, and dollar-quoted blocks ($tag$ ... $tag$, same tag to open
    and close, properly nested);
  - every dollar-quoted block that opens must close by end of file;
  - the file must not be empty.

It deliberately does not judge anything else: 449, 451, 556 and 601 legitimately
wrap themselves in BEGIN/COMMIT, they are applied history, and a gate that
rejects them would block every DB PR. Only parseability is enforced.

Exit 1 on the first problem in any file. --self-test checks the checker.

Usage:
    python3 tool/check_rollback_sql.py [--self-test] [paths...]
"""

import os
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gha  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
ROLLBACK_DIR = ROOT / 'supabase' / 'rollback'

IDENT_START = set('abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_')
IDENT_CONT = IDENT_START | set('0123456789')


class Problem(Exception):
    pass


def lex(text):
    """Yield ('code', line, text) tokens and ('dollar', line, tag) events.

    Raises Problem on an unterminated string, comment or dollar-quote.
    """
    i, n, line = 0, len(text), 1
    while i < n:
        ch = text[i]
        if ch == '\n':
            line += 1
            i += 1
            continue
        # line comment
        if text.startswith('--', i):
            j = text.find('\n', i)
            i = n if j < 0 else j
            continue
        # block comment (Postgres nests them)
        if text.startswith('/*', i):
            depth, i, start = 1, i + 2, line
            while i < n and depth:
                if text.startswith('/*', i):
                    depth += 1
                    i += 2
                elif text.startswith('*/', i):
                    depth -= 1
                    i += 2
                else:
                    if text[i] == '\n':
                        line += 1
                    i += 1
            if depth:
                raise Problem(f'{start}: block comment is never closed')
            continue
        # single-quoted string (E'' allows backslash escapes)
        if ch == "'" or (ch in 'eE' and text.startswith("'", i + 1)):
            escapes = ch in 'eE'
            start = line
            if escapes:
                i += 1
            i += 1
            while i < n:
                c = text[i]
                if c == '\n':
                    line += 1
                    i += 1
                elif escapes and c == '\\':
                    i += 2
                elif c == "'":
                    if text.startswith("''", i):
                        i += 2
                    else:
                        i += 1
                        break
                else:
                    i += 1
            else:
                raise Problem(f'{start}: single-quoted string is never closed')
            continue
        # double-quoted identifier
        if ch == '"':
            start = line
            i += 1
            while i < n:
                c = text[i]
                if c == '\n':
                    line += 1
                    i += 1
                elif c == '"':
                    if text.startswith('""', i):
                        i += 2
                    else:
                        i += 1
                        break
                else:
                    i += 1
            else:
                raise Problem(f'{start}: quoted identifier is never closed')
            continue
        # dollar-quoted block
        if ch == '$':
            j = i + 1
            if j < n and text[j] == '$':
                tag = '$$'
                body_start = j + 1
            elif j < n and text[j] in IDENT_START:
                k = j
                while k < n and text[k] in IDENT_CONT:
                    k += 1
                if k < n and text[k] == '$':
                    tag = text[i:k + 1]
                    body_start = k + 1
                else:
                    yield ('code', line, ch)
                    i += 1
                    continue
            else:
                yield ('code', line, ch)
                i += 1
                continue
            start = line
            yield ('dollar-open', line, tag)
            end = text.find(tag, body_start)
            if end < 0:
                raise Problem(
                    f'{start}: dollar-quoted block {tag} is never closed '
                    f'(a missing closing tag makes the whole file unparseable: '
                    f'Postgres 42601)')
            line += text.count('\n', body_start, end)
            i = end + len(tag)
            yield ('dollar-close', line, tag)
            continue
        if ch == ';':
            yield ('statement-end', line, ';')
            i += 1
            continue
        if ch in IDENT_START:
            k = i
            while k < n and text[k] in IDENT_CONT:
                k += 1
            word = text[i:k].upper()
            yield ('word', line, word)
            i = k
            continue
        i += 1


def check_text(name, text):
    if not text.strip():
        return [f'{name}: file is empty']
    problems = []
    stack = []
    last_word = None
    try:
        for kind, line, value in lex(text):
            if kind == 'dollar-open':
                stack.append((value, line))
            elif kind == 'dollar-close':
                if not stack:
                    problems.append(f'{name}:{line}: closing {value} with nothing open')
                elif stack[-1][0] != value:
                    problems.append(
                        f'{name}:{line}: closing {value} does not match open '
                        f'{stack[-1][0]} (opened at line {stack[-1][1]})')
                    stack.pop()
                else:
                    stack.pop()
            elif kind == 'word':
                last_word = (value, line)
            elif kind == 'statement-end':
                last_word = None
    except Problem as exc:
        problems.append(f'{name}:{exc}')
        stack = []
    for tag, line in stack:
        problems.append(
            f'{name}:{line}: dollar-quoted block {tag} is never closed '
            f'(Postgres 42601)')
    return problems


SELF_TESTS = [
    ('unclosed guard tag', 'DO $r$\nBEGIN\n  NULL;\nEND $r;\n', True),
    ('correct guard tag', 'DO $r$\nBEGIN\n  NULL;\nEND $r$;\n', False),
    ('function body', 'AS $function$\nselect 1;\n$function$;\n', False),
    ('unclosed function body', 'AS $function$\nselect 1;\n', True),
    ('nested bodies', 'DO $do$\nBEGIN\n  EXECUTE $g$ select 1 $g$;\nEND $do$;\n', False),
    # A DO/function body is opaque to the SQL lexer: a stray tag inside it is
    # a plpgsql-level problem, caught when the body is compiled, not here.
    ('nested body is opaque', 'DO $do$\nBEGIN\n  EXECUTE $g$ select 1 $g;\nEND $do$;\n', False),
    ('anon dollar quote', 'select $$\nhello\n$$;\n', False),
    ('dollar text inside a string', "select '$g$ not a tag';\nDO $r$\nBEGIN\nNULL;\nEND $r$;\n", False),
    ('dollar text inside a comment', "-- $g$ in a comment\nDO $r$\nBEGIN\nNULL;\nEND $r$;\n", False),
    ('begin inside a body is fine', 'DO $r$\nBEGIN\n NULL;\nEND $r$;\n', False),
]


def self_test():
    failures = 0
    for name, text, should_fail in SELF_TESTS:
        problems = check_text(name, text)
        ok = bool(problems) == should_fail
        print(f'{"ok" if ok else "FAIL"}  {name}')
        failures += 0 if ok else 1
    if failures:
        print(f'{failures} self-test failure(s)')
        return 1
    print(f'all {len(SELF_TESTS)} self-tests passed')
    return 0


def main(argv):
    if '--self-test' in argv:
        return self_test()
    paths = [Path(a) for a in argv if not a.startswith('-')]
    if not paths:
        paths = sorted(ROLLBACK_DIR.glob('*.sql'))
    if not paths:
        print(f'::error::no rollback files found under {ROLLBACK_DIR}')
        return 1
    problems = []
    for path in paths:
        try:
            problems.extend(check_text(path.name, path.read_text(encoding='utf-8')))
        except OSError as exc:
            problems.append(f'{path.name}: cannot read ({exc})')
    if problems:
        gha.report(problems, heading="rollback SQL check")
        return 1
    print(f'{len(paths)} rollback file(s) parse clean')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
