#!/usr/bin/env python3
"""Check that every INSERT INTO merchants(...) supplies exactly as many values
as its explicit column list, for every VALUES tuple and every UNION branch of
a SELECT.

Why this exists: 968's fixture sweep shipped with three shapes that a SQL
parser accepts and the database rejects - a VALUES tuple missing its opening
paren, a SELECT list given two extra values without a comma, and a multi-row
VALUES or UNION ALL insert given the extra values in the first row or branch
only. check_sql_parse passed two of the three. Counting values against the
column list catches all of them, and it is cheap.

Scope: INSERT statements into public.merchants with an explicit column list.
That is the shape the fixtures use; widen TARGET if another table needs it.

Usage:
    python3 tool/check_merchant_insert_arity.py [paths...]
    (default: supabase/tests/*.sql)

Exit codes:
    0  every checked insert matches its column list
    1  at least one mismatch
"""
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TARGET = r'(?:public\.)?merchants'
INS = re.compile(r'\binsert\s+into\s+' + TARGET + r'\s*\(', re.I)


def split_top(s):
    """Split s on top-level commas."""
    items, depth, cur, i = [], 0, '', 0
    while i < len(s):
        c = s[i]
        if c == "'":
            cur += c
            i += 1
            while i < len(s):
                cur += s[i]
                if s[i] == "'":
                    if i + 1 < len(s) and s[i + 1] == "'":
                        cur += s[i + 1]
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            continue
        if c == '(':
            depth += 1
        elif c == ')':
            depth -= 1
        if c == ',' and depth == 0:
            items.append(cur)
            cur = ''
            i += 1
            continue
        cur += c
        i += 1
    if cur.strip():
        items.append(cur)
    return [x for x in items if x.strip()]


def close_paren(s, i):
    d = 0
    while i < len(s):
        c = s[i]
        if c == "'":
            i += 1
            while i < len(s):
                if s[i] == "'":
                    if i + 1 < len(s) and s[i + 1] == "'":
                        i += 2
                        continue
                    break
                i += 1
        elif c == '(':
            d += 1
        elif c == ')':
            d -= 1
            if d == 0:
                return i
        i += 1
    return -1


def top_from(s, start, end):
    d, i = 0, start
    while i < end:
        c = s[i]
        if c == "'":
            i += 1
            while i < end:
                if s[i] == "'":
                    if i + 1 < end and s[i + 1] == "'":
                        i += 2
                        continue
                    break
                i += 1
        elif c == '(':
            d += 1
        elif c == ')':
            d -= 1
        elif d == 0 and re.match(r'(?i)\bfrom\b', s[i:]) and (
                i == 0 or not (s[i - 1].isalnum() or s[i - 1] == '_')):
            return i
        i += 1
    return -1


def stmt_end(s, rp):
    # Start just AFTER the column list: rp is its closing paren, so scanning
    # from rp itself would drive the depth negative on that same paren and the
    # statement would run to the end of the file.
    d, i = 0, rp + 1
    while i < len(s):
        c = s[i]
        if c == "'":
            i += 1
            while i < len(s):
                if s[i] == "'":
                    if i + 1 < len(s) and s[i + 1] == "'":
                        i += 2
                        continue
                    break
                i += 1
        elif c == '(':
            d += 1
        elif c == ')':
            d -= 1
        elif c == ';' and d == 0:
            return i
        i += 1
    return len(s)


def check_file(path):
    bad = []
    s = open(path, encoding='utf-8').read()
    for m in INS.finditer(s):
        lp = m.end() - 1
        rp = close_paren(s, lp)
        if rp < 0:
            bad.append((s[:lp].count('\n') + 1, -1, 'unbalanced column list'))
            continue
        nc = len(split_top(s[lp + 1:rp]))
        end = stmt_end(s, rp)
        rest = s[rp + 1:end]
        line_of = lambda pos: s[:pos].count('\n') + 1
        mv = re.match(r'\s*values\b', rest, re.I)
        if mv:
            i = rp + 1 + mv.end()
            while i < end:
                while i < end and s[i] in ' \t\r\n,':
                    i += 1
                if i < end and s[i] == '(':
                    e = close_paren(s, i)
                    n = len(split_top(s[i + 1:e]))
                    if n != nc:
                        bad.append((line_of(i), nc, f'VALUES tuple has {n}'))
                    i = e + 1
                    continue
                break
        else:
            ms = re.match(r'\s*select\b', rest, re.I)
            if not ms:
                continue
            base = rp + 1 + ms.end()
            branches, start, i, d = [], base, base, 0
            while i < end:
                c = s[i]
                if c == "'":
                    i += 1
                    while i < end:
                        if s[i] == "'":
                            if i + 1 < end and s[i + 1] == "'":
                                i += 2
                                continue
                            break
                        i += 1
                elif c == '(':
                    d += 1
                elif c == ')':
                    d -= 1
                elif d == 0 and re.match(r'(?i)\bunion\b', s[i:]) and (
                        i == 0 or not (s[i - 1].isalnum() or s[i - 1] == '_')):
                    branches.append((start, i))
                    i += len('union')
                    mm = re.match(r'(?i)\s*all\b', s[i:])
                    if mm:
                        i += mm.end()
                    start = i
                    continue
                i += 1
            branches.append((start, end))
            for a, b in branches:
                f = top_from(s, a, b)
                if f < 0:
                    continue
                n = len(split_top(s[a:f]))
                if n != nc:
                    bad.append((line_of(a), nc, f'SELECT branch has {n}'))
    return bad


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('-')]
    if args:
        files = []
        for a in args:
            if os.path.isdir(a):
                # A directory used to be taken as a filename, match nothing, and
                # print "0 file(s), 0 mismatch(es)" - a pass for a check that
                # never ran. Expand it here, and let the zero-file guard below
                # catch anything that still comes out empty.
                files.extend(sorted(glob.glob(os.path.join(a, '*.sql'))))
            elif any(ch in a for ch in '*?['):
                files.extend(glob.glob(a))
            else:
                files.append(a)
    else:
        files = sorted(glob.glob(os.path.join(ROOT, 'supabase/tests/*.sql')))
    total = 0
    checked = 0
    for f in files:
        if not f.endswith('.sql') or not os.path.exists(f):
            continue
        checked += 1
        for line, nc, why in check_file(f):
            total += 1
            print(f'{f}:{line}: column list has {nc}, {why}')
    if checked == 0:
        print(
            'check_merchant_insert_arity: no .sql file was checked at all, so this '
            'run proves nothing. Pass a path that exists.',
            file=sys.stderr,
        )
        return 1
    print(f'check_merchant_insert_arity: {checked} file(s), {total} mismatch(es)')
    return 1 if total else 0


if __name__ == '__main__':
    sys.exit(main())
