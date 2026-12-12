#!/usr/bin/env python3
"""LESSON-029 latest-row determinism + generated-string escaping scan.

Two checks over the 749 test file (single-transaction pgTAP):

1. LATEST-ROW DETERMINISM — any `ORDER BY created_at DESC|ASC ... LIMIT 1`
   inside the test is a FAIL. Postgres `now()` is the transaction start
   time, so every row created during the test carries the SAME created_at
   and the ORDER BY is a tie: Postgres returns an arbitrary row — in the
   21st CI failure it returned the STALE already-used §4c token instead of
   the fresh 800 token, and `captain_confirm_remittance_qr` hit its
   idempotent no-op and settled nothing. Rows must be selected by an
   unambiguous key (the id/token returned by the creating call).
   Comment lines (starting with `--`) are ignored: the file documents the
   rule in comments.
2. GENERATED-STRING ESCAPING — every lives_ok description (the string
   after the closing `$tag$,`) must contain no UNESCAPED single quote.
   A `'` inside a description is a syntax error that silently kills the
   rest of the file (the $s21$ apostrophe hid tests 22–29 in the 21st CI
   failure). A doubled quote `''` is legal escaping and is allowed.
3. STRUCTURE — the number of `SELECT lives_ok(` blocks must equal the
   `SELECT plan(N);` count (29), so a dropped block is caught.

Usage: python3 scan_lesson029.py <test-file>
Exit 0 = 0 FAILs; exit 1 = FAILs found.
"""
import re
import sys

path = sys.argv[1]
lines = open(path).read().splitlines()

fails = []
RE_LATEST = re.compile(
    r"ORDER\s+BY\s+created_at\s+(?:DESC|ASC)\b[^;]*?\bLIMIT\s+1\b",
    re.IGNORECASE)
RE_PLAN = re.compile(r"SELECT\s+plan\((\d+)\);")
RE_LIVES_OK = re.compile(r"SELECT\s+lives_ok\(\$(\w+)\$")
RE_CLOSE = re.compile(r"^\s*\$(\w+)\$,\s*'(.*)'\);$")

plan_n = None
lives_ok_count = 0
closes = []

for i, line in enumerate(lines):
    ln = i + 1
    s = line.strip()
    if s.startswith('--'):
        continue
    m = RE_PLAN.search(s)
    if m:
        plan_n = int(m.group(1))
    if RE_LIVES_OK.search(s):
        lives_ok_count += 1
    if RE_LATEST.search(s):
        fails.append(f"line {ln}: non-deterministic latest-row selection "
                     f"`ORDER BY created_at ... LIMIT 1` — now() is "
                     f"constant inside the single-transaction test: {s[:120]}")
    mc = RE_CLOSE.match(line)
    if mc:
        tag, body = mc.group(1), mc.group(2)
        closes.append((ln, tag))
        # Any ' not part of a doubled '' is an unescaped quote.
        j = 0
        while j < len(body):
            if body[j] == "'":
                if j + 1 < len(body) and body[j + 1] == "'":
                    j += 2
                    continue
                fails.append(f"line {ln}: unescaped apostrophe in lives_ok "
                             f"description of ${tag}$ — reword or double "
                             f"it (''): ...{body[max(0, j - 30):j + 10]}...")
                break
            j += 1

if plan_n is not None and lives_ok_count != plan_n:
    fails.append(f"structure: plan({plan_n}) but {lives_ok_count} "
                 f"lives_ok blocks — a block was dropped or duplicated")

print(f"lives_ok blocks: {lives_ok_count} (plan {plan_n}); "
      f"descriptions checked: {len(closes)}")
print(f"TOTAL FAIL: {len(fails)}")
for f in fails:
    print("  FAIL:", f)
sys.exit(1 if fails else 0)
