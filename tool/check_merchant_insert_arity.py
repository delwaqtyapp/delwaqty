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
    A path may be a file, a directory (its *.sql files are checked) or a glob.
    (default: supabase/tests/*.sql)

Exit codes:
    0  every checked insert matches its column list
    1  at least one mismatch, or no file was checked at all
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




def top_level_unions(s, start, end):
    """Positions of UNION keywords at depth 0 within [start,end)."""
    out = []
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
        elif d == 0 and re.match(r'(?i)\bunion\b', s[i:]) and (
                i == 0 or not (s[i - 1].isalnum() or s[i - 1] == '_')):
            out.append(i)
            i += len('union')
            mm = re.match(r'(?i)\s*all\b', s[i:])
            if mm:
                i += mm.end()
            continue
        i += 1
    return out


def last_select_before(s, start, pos):
    """Position of the nearest top-level SELECT at or before pos."""
    d, i, best = 0, start, -1
    while i < pos:
        c = s[i]
        if c == "'":
            i += 1
            while i < pos:
                if s[i] == "'":
                    if i + 1 < pos and s[i + 1] == "'":
                        i += 2
                        continue
                    break
                i += 1
        elif c == '(':
            d += 1
        elif c == ')':
            d -= 1
        elif d == 0 and re.match(r'(?i)\bselect\b', s[i:]) and (
                i == 0 or not (s[i - 1].isalnum() or s[i - 1] == '_')):
            best = i
            i += len('select')
            continue
        i += 1
    return best


def check_bare_unions(s, end_of_stmt_start, end):
    """Every branch of a top-level UNION must list the same number of columns.

    This is the shape 673 and 393 shipped in the second attempt at the 968
    fixture sweep: a UNION inside a plain INSERT whose later branches were
    given two extra values. It parses; the database refuses it.
    """
    bad = []
    unions = top_level_unions(s, end_of_stmt_start, end)
    if not unions:
        return bad
    starts = []
    first = last_select_before(s, end_of_stmt_start, unions[0])
    if first < 0:
        return bad
    starts.append(first)
    for u in unions:
        nxt = last_select_before(s, u, end)  # nearest select before the next branch
        starts.append(nxt)
    # starts[0] is the first branch; each union is followed by its own select
    bounds = []
    for idx, st in enumerate(starts):
        if st < 0:
            continue
        fin = unions[idx] if idx < len(unions) else end
        bounds.append((st, fin))
    counts = []
    for a, b in bounds:
        f = top_from(s, a, b)
        if f < 0:
            continue
        counts.append((a, len(split_top(s[a:f]))))
    if len(counts) < 2:
        return bad
    want = counts[0][1]
    for a, n in counts[1:]:
        if n != want:
            bad.append((s[:a].count('\n') + 1, want, f'UNION branch has {n}'))
    return bad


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
    # bare UNIONs: any statement, not only an INSERT ... SELECT
    d = 0
    i = 0
    start = 0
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
            bad.extend(check_bare_unions(s, start, i))
            start = i + 1
        i += 1
    if start < len(s):
        bad.extend(check_bare_unions(s, start, len(s)))
    return bad



def self_test():
    """Prove check_file fails on each shape it exists for, and passes a good one.

    The shapes are the ones 968 shipped and check_sql_parse accepted: a VALUES
    tuple missing a value, and a multi-row insert given the extra values in the
    first row only. A fixture that only covers the good shape would prove the
    file loads, not that the check bites.
    """
    import tempfile
    cases = [
        ('values short by one', 'insert into merchants (a, b) values (1);', 1),
        ('values matching', 'insert into merchants (a, b) values (1, 2);', 0),
        ('no insert at all', 'select 1;', 0),
        ('multi-row, extra in the first row only',
         'insert into merchants (a, b) values (1, 2, 3), (4, 5);', 1),
    ]
    tmp = tempfile.mkdtemp(prefix='arity-selftest-')
    failures = []
    for i, (label, body, want) in enumerate(cases):
        path = os.path.join(tmp, 'case%d.sql' % i)
        with open(path, 'w', encoding='utf-8') as fh:
            fh.write(body + '\n')
        got = len(check_file(path))
        if got != want:
            failures.append('%s: expected %d problem(s), got %d' % (label, want, got))
    if failures:
        for f in failures:
            sys.stderr.write('check_merchant_insert_arity --self-test: %s\n' % f)
        return 1
    print('check_merchant_insert_arity --self-test: %d case(s), all as expected' % len(cases))
    return 0


def main():
    if '--self-test' in sys.argv[1:]:
        return self_test()
    args = [a for a in sys.argv[1:] if not a.startswith('-')]
    files = []
    for a in args:
        if os.path.isdir(a):
            files.extend(sorted(glob.glob(os.path.join(a, '*.sql'))))
        elif any(ch in a for ch in '*?['):
            files.extend(sorted(glob.glob(a)))
        else:
            files.append(a)
    if not args:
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
    # A run that checked no file proved nothing. Saying "0 mismatch(es)" and
    # exiting 0 is how a checker like this goes quiet: a directory passed as an
    # argument matched nothing, the loop skipped it, and the job went green with
    # the suite unexamined. Zero files is a failure, not a pass.
    if checked == 0:
        sys.stderr.write('check_merchant_insert_arity: no file was checked, so nothing '
                         'was proved; treating that as a failure\n')
        return 1
    print(f'check_merchant_insert_arity: {checked} file(s), {total} mismatch(es)')
    return 1 if total else 0


if __name__ == '__main__':
    sys.exit(main())
