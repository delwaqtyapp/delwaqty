#!/usr/bin/env python3
"""Verify the P-DISPATCH v_r3 (SQL) == c_r3 (rollback §4d) round-trip pair.

The constant names v_r1/v_r2/v_r3 (SQL) and c_r1/c_a1/c_r2/c_a2/c_r3/c_a3
(rollback) are REUSED in every patch/rollback section, so a bare
find-first-match compares the WRONG pair (e.g. P-ORD's v_r3 vs §4a's c_r3).
Anchor on the unique marker '749: the gate is KEPT and re-aimed' instead.
"""
import os
import pathlib
import re

WS = pathlib.Path('/home/hatch/workspace')
SQL = pathlib.Path(os.environ.get('SCAN_SQL', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql'))
RB = pathlib.Path(os.environ.get('SCAN_ROLLBACK', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_rollback.sql'))
MARKER = '749: the gate is KEPT and re-aimed'


def extract_marked(text, name):
    ms = list(re.finditer(re.escape(name) + r" constant text := \$q\$(.*?)\$q\$;", text, re.S))
    marked = [m.group(1) for m in ms if MARKER in m.group(1)]
    assert len(marked) == 1, f'{name}: expected 1 marked constant, got {len(marked)} (total {len(ms)})'
    return marked[0]


sql_v = extract_marked(SQL.read_text(), 'v_r3')
rb_c = extract_marked(RB.read_text(), 'c_r3')
lock_lines = [l.strip() for l in sql_v.splitlines() if '_driver_lock_state(d.id)' in l]
print('SQL v_r3 (P-DISPATCH): %d chars, lock lines: %r' % (len(sql_v), lock_lines))
print(f'RB  c_r3 (§4d):        {len(rb_c)} chars')
assert sql_v == rb_c, 'P-DISPATCH v_r3 != rollback c_r3 — round-trip BROKEN'
print('P-DISPATCH v_r3 == rollback c_r3: OK (round-trip invariant holds)')
assert 'NOT v_is_cash' in sql_v, 'cash-branch structure lost!'
assert '_merchant_lock_state' not in sql_v, 'merchant lock must NOT be in the gate!'
print('cash-branch structure OK; merchant lock correctly absent')
