#!/usr/bin/env python3
"""LESSON-020 RPC return-value contract scan for the 749 test file.

(1) Proof-path audit: every proof-path argument must satisfy the migration
    functions' own rule — first path segment = caller uid (the uid set by the
    immediately preceding set_config('request.jwt.claim.sub',<uid>::text)).
(2) PERFORM audit: every PERFORM of a JSON-returning RPC must be followed by
    a check that would fail if the RPC silently returned {'ok': false} —
    i.e. within the following 25 lines there is a RAISE EXCEPTION / ASSERT,
    or a SELECT ... INTO followed by an IF-check. A PERFORM with NO
    following check is UNCOVERED (a LESSON-020 violation). The window does
    NOT stop at the next PERFORM: the test checks setup+review CHAINS with
    one state assertion after the chain, and that assertion covers every
    PERFORM in the chain (it fails if any of them silently returned ok:false).

Return types resolved from the 749 SQL definitions + the live pre-existing
migration files in ~/workspace/reanchor-611-r10/live/migrations/.
"""
import os
import re
import sys

ROOT = os.environ.get('SCAN_ROOT', "/home/hatch/workspace")
TEST = os.environ.get('SCAN_TEST', os.path.join(ROOT, "delwaqty-settlement-fix/build/749_settlement_fix_test.sql"))
SQL749 = os.environ.get('SCAN_SQL', os.path.join(ROOT, "delwaqty-settlement-fix/build/749_settlement_fix.sql"))
LIVE_MIG = os.environ.get('SCAN_LIVE_MIGRATIONS', os.path.join(ROOT, "reanchor-611-r10/live/migrations"))

# ---------- return-type map ----------
def parse_returns(path):
    """name -> return type for CREATE [OR REPLACE] FUNCTION public.name(...) RETURNS type"""
    text = open(path, encoding="utf-8", errors="ignore").read()
    out = {}
    for m in re.finditer(
        r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([a-z_0-9]+)\s*\([^;]*?\)\s*RETURNS\s+([a-z_0-9 ]+?)(?:\s+LANGUAGE|\s+SET|\s+SECURITY|\s+STABLE|\s+VOLATILE|\s+AS|\n)",
        text, re.IGNORECASE | re.DOTALL):
        out[m.group(1)] = m.group(2).strip().lower()
    return out

ret = parse_returns(SQL749)
print(f"749 SQL: {len(ret)} functions parsed")
# pre-existing functions called via PERFORM that 749 does not define
for fname in ["161_cash_settlement_system.sql", "533_merchant_commission_wallet.sql",
              "604_platform_top_vulns.sql", "708_cash_settlement_after_collection.sql",
              "616_commission_silent_rates.sql", "614_driver_operational_gates.sql"]:
    p = os.path.join(LIVE_MIG, fname)
    if os.path.exists(p):
        for k, v in parse_returns(p).items():
            ret.setdefault(k, v)
print(f"total known functions: {len(ret)}")

# ---------- test file ----------
lines = open(TEST, encoding="utf-8").read().splitlines()
print(f"test file lines: {len(lines)}")

# ---------- (1) proof-path audit ----------
proof_re = re.compile(r"'(?:[^']*/)?[^']*\.jpg'|\"[^\"]*\.jpg\"")
# find every call whose argument list contains a .jpg path (literal or expr)
proof_sites = []
for i, ln in enumerate(lines, 1):
    if ".jpg" in ln and ("_topup" in ln or "topup" in ln):
        # caller uid = the set_config sub in the 2 lines above
        caller = None
        for j in range(max(0, i - 4), i):
            m = re.search(r"set_config\('request\.jwt\.claim\.sub',([a-z_0-9]+)::text", lines[j])
            if m:
                caller = m.group(1)
        proof_sites.append((i, caller, ln.strip()))
print(f"\n--- (1) proof-path sites: {len(proof_sites)} ---")
fail1 = 0
for ln, caller, text in proof_sites:
    # literal 'proofs/...' fails; <uid>::text || '/...' passes iff uid == caller
    if "'proofs/" in text or '"proofs/' in text:
        print(f"  FAIL line {ln}: caller={caller} literal proofs/ path: {text[:120]}")
        fail1 += 1
    else:
        m = re.search(r"([a-z_0-9]+)::text\s*\|\|\s*'/[^']*\.jpg'", text)
        if m and m.group(1) == caller:
            print(f"  OK   line {ln}: caller={caller} path starts with caller uid")
        else:
            print(f"  ???  line {ln}: caller={caller} text={text[:120]}")
            fail1 += 1
print(f"proof-path FAIL: {fail1}")

# ---------- (2) PERFORM audit ----------
perform_re = re.compile(r"^\s*PERFORM\s+(?:public\.)?([a-z_0-9]+)\s*\(")
check_re = re.compile(r"RAISE\s+EXCEPTION|ASSERT\b")
select_into_re = re.compile(r"SELECT\b.*\bINTO\b")
jsonb_performs = []
other_performs = []
unknown = []
for i, ln in enumerate(lines, 1):
    m = perform_re.match(ln)
    if not m:
        continue
    fn = m.group(1)
    if fn == "set_config":
        continue
    rt = ret.get(fn)
    if rt is None:
        unknown.append((i, fn, ln.strip()))
    elif rt == "jsonb":
        jsonb_performs.append((i, fn, ln.strip()))
    else:
        other_performs.append((i, fn, rt, ln.strip()))

print(f"\n--- (2) PERFORM audit ---")
print(f"jsonb-returning PERFORM: {len(jsonb_performs)}")
print(f"non-jsonb PERFORM: {len(other_performs)}")
print(f"unknown return type: {len(unknown)}")
for ln, fn, text in unknown:
    print(f"  UNKNOWN line {ln}: {fn}: {text[:110]}")

# coverage: for each jsonb PERFORM, look ahead 25 lines for a RAISE
# EXCEPTION / ASSERT check. The window does NOT stop at the next PERFORM:
# the test's idiom is a setup+review CHAIN (e.g. topup_request, then
# owner_review) checked by ONE state assertion (balance / row count)
# after the chain — that assertion fails if EITHER call silently
# returned {'ok': false}, so it covers every PERFORM in the chain.
# Stopping at the next PERFORM false-flags every chained call.
covered = 0
uncovered = []
for idx, (ln, fn, text) in enumerate(jsonb_performs):
    window = lines[ln:ln + 25]  # lines AFTER the PERFORM
    hit = None
    for k, w in enumerate(window):
        if check_re.search(w):
            hit = (ln + 1 + k, w.strip()[:100])
            break
    if hit:
        covered += 1
    else:
        uncovered.append((ln, fn, text))
print(f"jsonb PERFORM with a following RAISE/ASSERT check: {covered}")
print(f"jsonb PERFORM with NO following check (UNCOVERED): {len(uncovered)}")
for ln, fn, text in uncovered:
    print(f"  UNCOVERED line {ln}: {fn}: {text[:110]}")

print(f"\nTOTAL FAIL: proof={fail1} uncovered={len(uncovered)} unknown={len(unknown)}")
