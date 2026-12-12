#!/usr/bin/env python3
"""LESSON-031 JSON-RPC error-assertion scan — a test that wraps a
JSON-returning RPC in BEGIN/EXCEPTION and asserts `IF NOT v_rejected
THEN RAISE` is testing a mechanism the RPC does not have.

`captain_confirm_trip_start` returns `{'ok': false, 'code':
'TOKEN_EXPIRED'}` / `'TOKEN_INVALID'` — it never raises — so the §4s
expired/wrong/wrong-merchant token assertions failed even though the RPC
behaved correctly (test 12, $s11$; the pilot's block failed at the FIRST
strict assertion, so the later two never executed). The §4c remittance
case already does it right (it asserts the OBSERVABLE outcome).

Check: for every STRICT-form assertion in the test file — `IF NOT
v_rejected THEN RAISE EXCEPTION '<msg>'; END IF;` (no AND — the
observable form `IF NOT v_rejected AND ...` is correct and is not
checked) — find the RPC it wraps (the `public.<fn>(` call between the
nearest preceding BEGIN and its `EXCEPTION WHEN OTHERS THEN v_rejected
:= true;`) and verify the callee CAN raise:
  * callee not found in the 749 SQL -> skip (unknown; pre-existing fn).
  * callee body has NO `RAISE EXCEPTION` at all -> FAIL (the call can
    never raise; the strict form is dead — assert the returned JSON code).
  * callee body HAS a RAISE, and the message names a parenthesised code
    (e.g. (TOKEN_EXPIRED)) that NO RAISE statement mentions -> FAIL (the
    function returns that error as JSON; it cannot raise it).
  * otherwise -> skip (the RAISE may be the auth FORBIDDEN the test relies on).

Usage: python3 scan_lesson031.py <sql-file> <test-file>
Exit 0 = 0 FAILs; exit 1 = FAILs found.
"""
import re
import sys

sql_path, test_path = sys.argv[1], sys.argv[2]
sql = open(sql_path).read()
lines = open(test_path).read().splitlines()

# ---- parse 749 function bodies ---------------------------------------
bodies = {}
for m in re.finditer(r"CREATE OR REPLACE FUNCTION public\.(\w+)\(", sql):
    name = m.group(1)
    a = sql.find("AS $function$", m.end())
    if a < 0:
        continue
    b = sql.find("$function$;", a + len("AS $function$"))
    if b < 0:
        continue
    bodies[name] = sql[a + len("AS $function$"):b]

RE_STRICT = re.compile(
    r"IF NOT v_rejected THEN RAISE EXCEPTION '((?:[^']|'')*)'; END IF;")
RE_CALL = re.compile(r"public\.(\w+)\(")
RE_EXC = re.compile(r"EXCEPTION WHEN OTHERS THEN v_rejected := true;")
RE_CODE = re.compile(r"\(([A-Z][A-Z0-9_]{2,})\)")

fails = []
checked = 0
skipped = 0

for i, line in enumerate(lines):
    m = RE_STRICT.search(line)
    if not m:
        continue
    msg = m.group(1)
    # Walk back to the wrapped call: nearest EXCEPTION, then the call
    # between the nearest BEGIN above it and that EXCEPTION.
    exc_idx = None
    for j in range(i - 1, max(i - 13, -1), -1):
        if RE_EXC.search(lines[j]):
            exc_idx = j
            break
    if exc_idx is None:
        skipped += 1
        continue
    fn = None
    for j in range(exc_idx - 1, max(exc_idx - 9, -1), -1):
        if lines[j].strip() == "BEGIN":
            break
        cm = RE_CALL.search(lines[j])
        if cm:
            fn = cm.group(1)
            break
    if fn is None:
        skipped += 1
        continue
    checked += 1
    body = bodies.get(fn)
    if body is None:
        skipped += 1
        print(f"  SKIP line {i + 1}: {fn} not in the 749 SQL (pre-existing fn)")
        continue
    raises = re.findall(r"RAISE EXCEPTION[^;]*;", body, re.S)
    if not raises:
        fails.append(f"line {i + 1}: strict-form assertion wraps "
                     f"public.{fn} — its body has NO RAISE EXCEPTION at "
                     f"all, so the call can never raise; assert the "
                     f"returned JSON code instead (LESSON-031). "
                     f"Message: '{msg[:70]}'")
        continue
    cm = RE_CODE.search(msg)
    if cm and not any(cm.group(1) in r for r in raises):
        fails.append(f"line {i + 1}: strict-form assertion wraps "
                     f"public.{fn} for code {cm.group(1)} — no RAISE "
                     f"statement in its body mentions that code (it "
                     f"returns it as JSON); assert the returned code "
                     f"(LESSON-031). Message: '{msg[:70]}'")

print(f"749 functions parsed: {len(bodies)}; strict-form assertions "
      f"checked: {checked}; skipped: {skipped}")
print(f"TOTAL FAIL: {len(fails)}")
for f in fails:
    print("  FAIL:", f)
sys.exit(1 if fails else 0)
