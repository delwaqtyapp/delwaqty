#!/usr/bin/env python3
"""Refuse a RAISE whose shape the PL/pgSQL parser cannot read.

Why this exists: a mechanical ASSERT-to-RAISE conversion wrote

    RAISE EXCEPTION 'some message' || v_detail;
    RAISE EXCEPTION format('message %s', v_x);

and both are syntax errors. RAISE is not a function call. Its grammar is

    RAISE [level] 'format' [, expr [, expr ...]] [USING option = expr, ...];
    RAISE [level] condition_name [USING ...];
    RAISE [level] SQLSTATE 'code' [USING ...];
    RAISE;

so after the format string the parser accepts a comma, USING, or the end of the
statement, and nothing else: a `||` there is an error, and `format(` is read as a
condition name followed by a parenthesis.

Usage:
    python3 tool/check_raise_syntax.py [--root DIR] [--self-test]
Exit codes:
    0  every RAISE reads as one of the four shapes above
    1  a RAISE does not, or no .sql file was found to scan at all
"""
import argparse
import glob
import os
import re
import sys

LEVELS = {'DEBUG', 'LOG', 'INFO', 'NOTICE', 'WARNING', 'EXCEPTION'}
WORD = re.compile(r'[A-Za-z_][A-Za-z_0-9]*')


class Bad(Exception):
    pass


def skip_space(s, i):
    while i < len(s) and s[i] in ' \t\r\n':
        i += 1
    return i


def read_string(s, i):
    if s[i] in 'eE' and i + 1 < len(s) and s[i + 1] == "'":
        i += 1  # E'...' is a literal with backslash escapes
    assert s[i] == "'"
    i += 1
    out = []
    while i < len(s):
        if s[i] == "'":
            if i + 1 < len(s) and s[i + 1] == "'":
                out.append("'")
                i += 2
                continue
            return ''.join(out), i + 1
        out.append(s[i])
        i += 1
    raise Bad('unterminated string literal')


def skip_expression(s, i):
    depth = 0
    while i < len(s):
        c = s[i]
        if c == "'":
            _, i = read_string(s, i)
            continue
        if c == '$':
            m = re.match(r'\$[A-Za-z_0-9]*\$', s[i:])
            if m:
                tag = m.group(0)
                j = s.find(tag, i + len(tag))
                if j == -1:
                    raise Bad('unterminated dollar-quoted string')
                i = j + len(tag)
                continue
        if c in '([':
            depth += 1
        elif c in ')]':
            depth -= 1
        elif depth == 0:
            if c in ',;':
                return i
            if c in 'uU' and re.match(r'(?i)using\b', s[i:]):
                return i
        i += 1
    raise Bad('statement not terminated')


def check_raise(s, i):
    i = skip_space(s, i)
    m = WORD.match(s, i)
    if m and m.group(0).upper() in LEVELS:
        i = skip_space(s, m.end())
    if i < len(s) and s[i] == ';':
        return i + 1
    if re.match(r'(?i)using\b', s[i:]):
        return skip_expression(s, i) + 1
    if m and re.match(r'(?i)sqlstate\b', s[i:]):
        i = skip_space(s, i + len('sqlstate'))
        if i >= len(s) or s[i] != "'":
            raise Bad('SQLSTATE must be followed by a string literal')
        _, i = read_string(s, i)
        i = skip_space(s, i)
        if i < len(s) and s[i] == ';':
            return i + 1
        if re.match(r'(?i)using\b', s[i:]):
            return skip_expression(s, i) + 1
        raise Bad("after SQLSTATE 'code' the parser expects USING or ;")
    if i < len(s) and (s[i] == "'" or (s[i] in 'eE' and i + 1 < len(s) and s[i + 1] == "'")):
        fmt, i = read_string(s, i)
        # SQL joins adjacent string literals separated by a newline into one, which is how
        # long messages in this tree are written. Joined on the same line is an error.
        while True:
            j = i
            while j < len(s) and s[j] in ' \t':
                j += 1
            if j < len(s) and s[j] == '\n':
                k = skip_space(s, j)
                if k < len(s) and (s[k] == "'" or (s[k] in 'eE' and k + 1 < len(s) and s[k + 1] == "'")):
                    more, i = read_string(s, k)
                    fmt += more
                    continue
            i = j if j < len(s) and s[j] != '\n' else i
            break
        i = skip_space(s, i)
        args = 0
        if i < len(s) and s[i] == ',':
            i = skip_space(s, i + 1)
            while True:
                i = skip_expression(s, i)
                args += 1
                if i < len(s) and s[i] == ',':
                    i = skip_space(s, i + 1)
                    continue
                break
            i = skip_space(s, i)
        if re.match(r'(?i)using\b', s[i:]):
            i = skip_expression(s, i)
            return i + 1
        if i >= len(s) or s[i] != ';':
            raise Bad("after the format string the parser expects , or USING or ;, found %r"
                      % (s[i:i + 12].split('\n')[0]))
        bare = re.sub(r'%%', '', fmt)
        holes = len(re.findall(r'%', bare))
        if holes > args:
            raise Bad('format string has %d placeholder(s) and %d argument(s)'
                      % (holes, args))
        return i + 1
    m = WORD.match(s, i)
    if m:
        i = skip_space(s, m.end())
        if i < len(s) and s[i] == ';':
            return i + 1
        if re.match(r'(?i)using\b', s[i:]):
            return skip_expression(s, i) + 1
        raise Bad('a condition name must be followed by USING or ;')
    raise Bad('RAISE is followed by %r' % (s[i:i + 12].split('\n')[0],))


def scan_text(s):
    problems = []
    i = 0
    n = len(s)
    while i < n:
        c = s[i]
        if c == '-' and s.startswith('--', i):
            j = s.find('\n', i)
            i = n if j == -1 else j + 1
            continue
        if c == '/' and s.startswith('/*', i):
            j = s.find('*/', i + 2)
            i = n if j == -1 else j + 2
            continue
        if c == "'":
            try:
                _, i = read_string(s, i)
            except Bad as e:
                problems.append((s[:i].count('\n') + 1, str(e)))
                return problems
            continue
        if c == '$':
            m = re.match(r'\$[A-Za-z_0-9]*\$', s[i:])
            if m:
                tag = m.group(0)
                j = s.find(tag, i + len(tag))
                if j == -1:
                    i += len(tag)
                    continue
                # A DO block or a function body is dollar-quoted and IS plpgsql, so it is
                # scanned rather than skipped: skipping it is how the first version of this
                # check passed a tree full of broken guards.
                base = s[:i].count('\n')
                for line, msg in scan_text(s[i + len(tag):j]):
                    problems.append((base + line, msg))
                i = j + len(tag)
                continue
        m = WORD.match(s, i)
        if m and m.group(0).upper() == 'RAISE':
            before = s[:i].rstrip()
            boundary = (not before) or before[-1] == ';' or bool(re.search(
                r'(?i)(then|else|begin|loop|declare|exception)\s*$', before[-24:]))
            if boundary:
                try:
                    i = check_raise(s, m.end())
                except Bad as e:
                    problems.append((s[:i].count('\n') + 1, str(e)))
                    j = s.find(';', i)
                    i = n if j == -1 else j + 1
                continue
        i = m.end() if m else i + 1
    return problems


def scan_tree(root):
    files = sorted(glob.glob(os.path.join(root, 'supabase', '**', '*.sql'), recursive=True))
    # supabase/reference is a dump of production bodies kept for reading, not a file any
    # applier runs, so it is not this check's population.
    files = [f for f in files if os.path.join('supabase', 'reference') not in f]
    if not files:
        return None, ['no .sql file was found under supabase/, so nothing was scanned. '
                      'An empty input is not a pass.']
    problems = []
    for path in files:
        rel = os.path.relpath(path, root)
        with open(path, encoding='utf-8', errors='replace') as fh:
            text = fh.read()
        for line, msg in scan_text(text):
            problems.append('%s:%d: %s' % (rel, line, msg))
    return len(files), problems


def self_test():
    failures = []
    bad = [
        "RAISE EXCEPTION 'a' || v_x;",
        "RAISE EXCEPTION format('a %s', v_x);",
        "RAISE NOTICE '100% done';",
        "RAISE EXCEPTION 'a' 'b';",
    ]
    good = [
        "RAISE EXCEPTION 'a';",
        "RAISE EXCEPTION '%', v_x;",
        "RAISE EXCEPTION '%', 'a' || v_x;",
        "RAISE EXCEPTION '%', format('a %s', v_x);",
        "RAISE EXCEPTION 'a' USING ERRCODE = 'P0001';",
        "RAISE EXCEPTION 'a' USING HINT = 'b', DETAIL = 'c';",
        "RAISE EXCEPTION '100%% done';",
        "RAISE NOTICE '% %', a, b;",
        "RAISE;",
        "RAISE EXCEPTION SQLSTATE 'P0001';",
    ]
    for src in bad:
        if not scan_text('BEGIN\n  %s\nEND;' % src):
            failures.append('should have refused: %s' % src)
    for src in good:
        got = scan_text('BEGIN\n  %s\nEND;' % src)
        if got:
            failures.append('should have passed: %s -> %s' % (src, got[0][1]))
    if failures:
        for f in failures:
            sys.stderr.write('check_raise_syntax --self-test: %s\n' % f)
        return 1
    print('check_raise_syntax --self-test: %d cases, all as expected' % (len(bad) + len(good)))
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    scanned, problems = scan_tree(args.root)
    for p in problems:
        print('raise_syntax: %s' % p)
    if scanned is None:
        print('raise_syntax: %s' % problems[0])
        return 1
    print('raise_syntax: %d .sql file(s) read, %d RAISE statement(s) the parser cannot read'
          % (scanned, len(problems)))
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
