"""LESSON-017 scan (extended): INSERT column/value count check, VALUES **and**
SELECT form, across SQL/test/rollback files.

Extends /tmp/scan_insert_counts.py (VALUES-form only) with a mechanical
SELECT-form check: the SELECT list is scanned to the first top-level FROM
(or top-level ';'), tracking paren depth and string literals, and its
top-level expressions are counted against the target columns.

Comments are blanked with spaces (offsets/newlines preserved) so reported
line numbers are the ORIGINAL file's line numbers.

Also reports INSERTs with NO column list as UNCHECKED (they need a schema
check, not a count check).
"""
import re
import sys

def strip_comments_preserve(s):
    out = list(s)
    i = 0
    n = len(s)
    in_str = False
    while i < n:
        c = s[i]
        if in_str:
            if c == "'":
                if i + 1 < n and s[i + 1] == "'":
                    i += 2
                    continue
                in_str = False
            i += 1
            continue
        if c == "'":
            in_str = True
            i += 1
            continue
        if s[i:i + 2] == '--':
            j = s.find('\n', i)
            j = n if j < 0 else j
            for k in range(i, j):
                out[k] = ' '
            i = j
            continue
        if s[i:i + 2] == '/*':
            j = s.find('*/', i + 2)
            j = n if j < 0 else j + 2
            for k in range(i, j):
                if out[k] != '\n':
                    out[k] = ' '
            i = j
            continue
        i += 1
    return ''.join(out)


def split_top(s):
    parts = []
    depth = 0
    cur = ''
    i = 0
    n = len(s)
    in_str = False
    while i < n:
        c = s[i]
        if in_str:
            cur += c
            if c == "'":
                if i + 1 < n and s[i + 1] == "'":
                    cur += s[i + 1]
                    i += 2
                    continue
                in_str = False
            i += 1
            continue
        if c == "'":
            in_str = True
            cur += c
            i += 1
            continue
        if c == '(':
            depth += 1
        elif c == ')':
            depth -= 1
        if c == ',' and depth == 0:
            parts.append(cur)
            cur = ''
            i += 1
            continue
        cur += c
        i += 1
    parts.append(cur)
    return [p.strip() for p in parts if p.strip() != '']


def find_matching(s, start):
    """start at '(' index; return (inner, index_past_close)."""
    depth = 0
    i = start
    n = len(s)
    in_str = False
    while i < n:
        c = s[i]
        if in_str:
            if c == "'":
                if i + 1 < n and s[i + 1] == "'":
                    i += 2
                    continue
                in_str = False
            i += 1
            continue
        if c == "'":
            in_str = True
            i += 1
            continue
        if c == '(':
            depth += 1
        elif c == ')':
            depth -= 1
            if depth == 0:
                return s[start + 1:i], i + 1
        i += 1
    return None, n


def select_list_end(s, start):
    """Scan from `start` (just after SELECT keyword) for the first top-level
    FROM (word) or top-level ';'. Returns the index where the list ends."""
    depth = 0
    i = start
    n = len(s)
    in_str = False
    while i < n:
        c = s[i]
        if in_str:
            if c == "'":
                if i + 1 < n and s[i + 1] == "'":
                    i += 2
                    continue
                in_str = False
            i += 1
            continue
        if c == "'":
            in_str = True
            i += 1
            continue
        if c == '(':
            depth += 1
        elif c == ')':
            depth -= 1
            if depth < 0:
                return i
        elif depth == 0:
            if c == ';':
                return i
            m = re.match(r'FROM\b', s[i:], re.I)
            if m and (i == 0 or not (s[i - 1].isalnum() or s[i - 1] == '_')):
                return i
        i += 1
    return n


for path in sys.argv[1:]:
    text = open(path, encoding='utf-8', errors='replace').read()
    clean = strip_comments_preserve(text)
    fails = []
    unchecked = []
    total = 0
    for m in re.finditer(r'INSERT\s+INTO\s+([\w\."]+)\s*\(', clean, re.I):
        table = m.group(1)
        line = clean[:m.start()].count('\n') + 1
        cols_inner, end = find_matching(clean, m.end() - 1)
        if cols_inner is None:
            unchecked.append((line, table, 'unparseable column list'))
            continue
        cols = split_top(cols_inner)
        rest = clean[end:]
        vm = re.match(r'\s*VALUES\s*\(', rest, re.I)
        sm = re.match(r'\s*SELECT\b', rest, re.I)
        if vm:
            # parse every VALUES row: ( ... ), ( ... ), ...
            pos = end + vm.end() - 1  # index of '(' of first row
            row_counts = []
            ok_parse = True
            while True:
                inner, nxt = find_matching(clean, pos)
                if inner is None:
                    ok_parse = False
                    break
                row_counts.append(len(split_top(inner)))
                j = nxt
                while j < len(clean) and clean[j] in ' \t\r\n':
                    j += 1
                if j < len(clean) and clean[j] == ',':
                    k = j + 1
                    while k < len(clean) and clean[k] in ' \t\r\n':
                        k += 1
                    if k < len(clean) and clean[k] == '(':
                        pos = k
                        continue
                break
            total += 1
            if not ok_parse:
                unchecked.append((line, table, 'unparseable VALUES'))
            elif any(c != len(cols) for c in row_counts):
                fails.append((line, table, 'VALUES', len(cols), row_counts))
        elif sm:
            sel_start = end + sm.end()
            lst_end = select_list_end(clean, sel_start)
            lst = clean[sel_start:lst_end]
            lst = re.sub(r'^\s*(DISTINCT|ALL)\s+', '', lst, flags=re.I)
            exprs = split_top(lst)
            total += 1
            if len(exprs) != len(cols):
                fails.append((line, table, 'SELECT', len(cols), exprs))
        else:
            unchecked.append((line, table, 'neither VALUES nor SELECT follows'))
    # INSERTs with no column list at all: table name directly followed by
    # VALUES or SELECT (NOT a negative lookahead after the greedy name —
    # the engine backtracks one char and false-matches every INSERT).
    for m in re.finditer(r'INSERT\s+INTO\s+([\w\."]+)\s+(?:VALUES|SELECT)\b', clean, re.I):
        line = clean[:m.start()].count('\n') + 1
        unchecked.append((line, m.group(1), 'no column list'))
    print(f"{path}: {total} INSERTs with column lists checked, FAIL={len(fails)}, UNCHECKED={len(unchecked)}")
    for ln, table, form, nc, vals in fails:
        print(f"  FAIL line {ln}: {table} form={form} cols={nc} exprs={vals}")
    for ln, table, why in unchecked:
        print(f"  UNCHECKED line {ln}: {table} ({why})")
