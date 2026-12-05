#!/usr/bin/env python3
"""LESSON-022 scan: RETURNING-variable type match.

For every `RETURNING <col> INTO <var>` site in the 749 SQL / test / rollback:
  - resolve the target table from the nearest preceding `INSERT INTO` in the
    same statement,
  - resolve the column's type from the CREATE TABLE in the 749 SQL
    (test/rollback resolve against the SQL's table map — they define no
    tables of their own),
  - resolve the variable's declared type from the enclosing function's
    DECLARE block (or the DO block's DECLARE in a test file),
  - FAIL when the declared type != the column type.
Comments and string literals are blanked with spaces so reported line
numbers are the ORIGINAL file's line numbers; dollar-quoted function
bodies are scanned as code (the DECLARE/RETURNING live inside them).

Usage: python3 scan_returning_types.py <sql> <test> <rollback> [updated ...]
Prints a table per file and a TOTAL FAIL line. Exit 0 iff TOTAL FAIL == 0.
"""
import re, sys

SQL = sys.argv[1]

def blank_comments_and_strings(text):
    """Blank -- comments and '...' string literals (spaces, newlines kept)."""
    out = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == '-' and i + 1 < n and text[i + 1] == '-':
            j = text.find('\n', i)
            j = n if j == -1 else j
            out.append(' ' * (j - i))
            i = j
        elif c == "'":
            j = i + 1
            while j < n:
                if text[j] == "'":
                    if j + 1 < n and text[j + 1] == "'":
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            out.append(' ' * (j - i))
            i = j
        else:
            out.append(c)
            i += 1
    return ''.join(out)

def parse_tables(text):
    """table name -> {column name -> type string} from CREATE TABLE blocks."""
    tables = {}
    for m in re.finditer(r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(?:public\.)?(\w+)\s*\(', text):
        name = m.group(1)
        start = m.end()
        depth = 1
        i = start
        while i < len(text) and depth:
            if text[i] == '(':
                depth += 1
            elif text[i] == ')':
                depth -= 1
            i += 1
        body = text[start:i - 1]
        cols = {}
        for line in body.splitlines():
            cm = re.match(r'\s*"?(\w+)"?\s+((?:timestamp|time)\s+with\s+time\s+zone|[\w\.]+(?:\s*\([^)]*\))?)', line)
            if cm and cm.group(1).upper() not in ('CONSTRAINT', 'PRIMARY', 'UNIQUE', 'FOREIGN', 'CHECK'):
                cols[cm.group(1)] = cm.group(2).strip()
        tables[name] = cols
    return tables

def enclosing_declare(lines, idx):
    """Collect DECLARE vars for the function/DO block enclosing lines[idx].

    Searches backwards for CREATE OR REPLACE FUNCTION / DO $$, then takes
    every line from the first DECLARE up to BEGIN. Returns {var: type}.
    """
    j = idx
    while j >= 0:
        if re.search(r'CREATE\s+OR\s+REPLACE\s+FUNCTION|^\s*DO\s+\$\$', lines[j]):
            break
        j -= 1
    if j < 0:
        return None
    decl = {}
    k = j
    while k <= idx:
        if re.match(r'\s*DECLARE\s*$', lines[k]) or re.match(r'\s*DECLARE\s+\S', lines[k]):
            # gather DECLARE lines until BEGIN (or the function header end)
            frag = lines[k]
            if re.match(r'\s*DECLARE\s*$', lines[k]):
                k += 1
                while k <= idx and not re.match(r'\s*BEGIN\b', lines[k]):
                    frag += ' ' + lines[k]
                    k += 1
            for part in frag.split(';'):
                pm = re.match(r'\s*(?:DECLARE\s+)?(\w+)\s+(.+?)\s*$', part)
                if pm:
                    t = pm.group(2)
                    t = re.split(r'\s*:=', t)[0].strip()
                    # first token (or qualified %ROWTYPE)
                    tm = re.match(r'([\w\.]+(?:%ROWTYPE)?)', t)
                    if tm:
                        decl[pm.group(1)] = tm.group(1)
            break
        k += 1
    return decl

def scan_file(path, tables):
    raw = open(path, encoding='utf-8').read()
    text = blank_comments_and_strings(raw)
    lines = text.splitlines()
    rows = []
    for i, line in enumerate(lines):
        for m in re.finditer(r'RETURNING\s+(\w+)\s+INTO\s+(\w+)', line):
            col, var = m.group(1), m.group(2)
            # nearest preceding INSERT INTO (same statement)
            tbl = None
            for j in range(i, max(-1, i - 40), -1):
                im = re.search(r'INSERT\s+INTO\s+(?:public\.)?(\w+)', lines[j])
                if im:
                    tbl = im.group(1)
                    break
                if ';' in lines[j] and j != i:
                    break
            coltype = tables.get(tbl, {}).get(col) if tbl else None
            decl = enclosing_declare(lines, i)
            vartype = decl.get(var) if decl is not None else None
            if coltype is None or vartype is None:
                verdict = 'UNRESOLVED'
            elif coltype == vartype or (coltype.startswith(vartype) and '%' in vartype):
                verdict = 'OK'
            else:
                verdict = 'FAIL'
            rows.append((i + 1, tbl, col, coltype, var, vartype, verdict))
    return rows

def main():
    tables = parse_tables(blank_comments_and_strings(open(SQL, encoding='utf-8').read()))
    total_fail = 0
    for path in sys.argv[1:]:
        rows = scan_file(path, tables)
        print(f'== {path}: {len(rows)} RETURNING ... INTO sites')
        for ln, tbl, col, ct, var, vt, verdict in rows:
            print(f'  line {ln}: {tbl}.{col} ({ct}) -> {var} ({vt}) [{verdict}]')
            if verdict == 'FAIL':
                total_fail += 1
        fails = [r for r in rows if r[6] == 'FAIL']
        print(f'  FAIL: {len(fails)}')
    print(f'TOTAL FAIL: {total_fail}')
    sys.exit(0 if total_fail == 0 else 1)

if __name__ == '__main__':
    main()
