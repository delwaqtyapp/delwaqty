#!/usr/bin/env python3
"""LESSON-010 scan: PostgreSQL has no CREATE POLICY IF NOT EXISTS and no
ADD CONSTRAINT IF NOT EXISTS. Any occurrence is a hard CI failure at the
statement that contains it (the first bad statement aborts the whole
migration apply).

Canonical patterns are `DROP POLICY IF EXISTS` + `CREATE POLICY` and
`DROP CONSTRAINT IF EXISTS` + plain `ADD CONSTRAINT` (confirmed in live
migration 704).

Usage: python3 scan_lesson010.py <sql> <test> <rollback> [updated ...]
Prints per-file counts and TOTAL FAIL. Exit 0 iff TOTAL FAIL == 0.
"""
import re
import sys

PATTERNS = ['CREATE POLICY IF NOT EXISTS', 'ADD CONSTRAINT IF NOT EXISTS']

total = 0
for path in sys.argv[1:]:
    text = open(path, encoding='utf-8', errors='replace').read()
    upper = text.upper()
    hits = []
    for pat in PATTERNS:
        for m in re.finditer(re.escape(pat), upper):
            line = upper[:m.start()].count('\n') + 1
            hits.append((line, pat))
    print(f'{path}: {len(hits)} forbidden-pattern occurrence(s)')
    for ln, pat in hits:
        print(f'  FAIL line {ln}: {pat}')
    total += len(hits)
print(f'TOTAL FAIL: {total}')
sys.exit(1 if total else 0)
