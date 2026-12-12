#!/usr/bin/env python3
"""LESSON-024 return-value assertion scan for the 749 test file.

Every call site of a JSON-returning RPC that gates a later status/balance
assertion MUST capture the return value and assert on it (or be wrapped in
a BEGIN/EXCEPTION v_rejected negative test). A bare PERFORM that discards
the return hides WHICH silent early return fired (toggle / NOT_FOUND /
INVALID_STATE / code), turning a one-line diagnosis into a full audit.

Covered functions (settle + remittance chain, all with silent early
returns): admin_settle_from_insurance, admin_settle_customer_refusal,
admin_settle_customer_refund_from_merchant_insurance,
merchant_create_remittance_token, captain_confirm_remittance_qr,
merchant_stop_remittance, merchant_create_trip_token.
"""
import os, re, sys

TEST = os.environ.get('SCAN_TEST', "/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_test.sql")
lines = open(TEST, encoding="utf-8").read().splitlines()

FNS = ["admin_settle_from_insurance", "admin_settle_customer_refusal",
       "admin_settle_customer_refund_from_merchant_insurance",
       "merchant_create_remittance_token", "captain_confirm_remittance_qr",
       "merchant_stop_remittance", "merchant_create_trip_token"]
call_re = re.compile(r"(?:PERFORM\s+public\.|v\s*:=\s*public\.|v\s*:=\s*\(?\s*public\.)(" + "|".join(FNS) + r")\b")

fails = 0
total = 0
for i, ln in enumerate(lines, 1):
    m = call_re.search(ln)
    if not m:
        continue
    fn = m.group(1)
    total += 1
    stripped = ln.strip()
    # (a) v := assignment -> must be followed within 6 lines by an ok/code check
    if stripped.startswith("v :="):
        window = "\n".join(lines[i:i+6])
        if ("->>'ok'" in window or "->>'code'" in window or "->>'already'" in window
                or "->>'insurance_disabled'" in window):
            print(f"  OK   line {i}: {fn} (v := + return check)")
        else:
            print(f"  FAIL line {i}: {fn} (v := but NO return check in next 6 lines)")
            fails += 1
        continue
    # (b) bare PERFORM -> must be inside a BEGIN/EXCEPTION v_rejected block:
    # look back up to 6 lines for 'BEGIN' without an intervening 'END;'
    back = "\n".join(lines[max(0, i-7):i-1])
    indented = ln.startswith("  ") or ln.startswith("\t")
    if indented and "BEGIN" in back and "END;" not in back.split("BEGIN")[-1]:
        print(f"  OK   line {i}: {fn} (v_rejected negative test)")
        continue
    # (c) bare PERFORM at line start with no check -> FAIL
    print(f"  FAIL line {i}: {fn} (bare PERFORM, no return-value assertion)")
    fails += 1

print(f"\nsettle/remittance call sites: {total}, TOTAL FAIL: {fails}")
sys.exit(1 if fails else 0)
