#!/usr/bin/env python3
"""LESSON-038 created_at-window scan — a `created_at` compared against
`now() - interval` cannot detect "just now" in a single-transaction test.

The 749 pgTAP file runs in ONE transaction, so every `created_at` ties to
the transaction start (LESSON-029). Test 21 ($s20$) checked
`created_at > now() - interval '1 minute'` to prove the suspension review
wrote no NEW guarantee_payout row — but the window matched rows from
EARLIER blocks ($s06$, $s12$) regardless of what the call under test did.
The migration was correct; the test's detector was blind.

Check: any `created_at` (or `updated_at` / `paid_at` / any *_at timestamp
column) compared with `>` / `>=` / `<` / `<=` against an expression
containing `now() - interval` (or `clock_timestamp() - interval`) on a
non-comment line -> FAIL. Recency does not exist in a single-transaction
test: assert the RPC's return code and compare a balance/count before vs
after the call instead.

Usage: python3 scan_lesson038.py <test-file>
Exit 0 = 0 FAILs; exit 1 = FAILs found.
"""
import re
import sys

test_path = sys.argv[1]
lines = open(test_path).read().splitlines()

fails = []
pat = re.compile(
    r"\b(created_at|updated_at|paid_at|consumed_at|used_at|expires_at|"
    r"granted_at|decided_at|settled_at)\b\s*(>=|<=|>|<)\s*"
    r"(now\(\)|clock_timestamp\(\))\s*-\s*interval",
    re.IGNORECASE,
)
pat2 = re.compile(
    r"(now\(\)|clock_timestamp\(\))\s*-\s*interval[^;]*"
    r"\b(created_at|updated_at|paid_at|consumed_at|used_at|expires_at|"
    r"granted_at|decided_at|settled_at)\b",
    re.IGNORECASE,
)
for i, line in enumerate(lines, 1):
    s = line.strip()
    if s.startswith('--'):
        continue
    if pat.search(line) or pat2.search(line):
        fails.append((i, line.strip()[:120]))

print(f"TOTAL FAIL: {len(fails)}")
for ln, txt in fails:
    print(f"  FAIL test:{ln}: {txt}")
sys.exit(1 if fails else 0)
