#!/usr/bin/env python3
"""LESSON-021 fixture-precondition scan for the 749 test file.

Enumerates EVERY RPC call site (PERFORM / v := / SELECT ... INTO) with the
caller uid (nearest preceding set_config('request.jwt.claim.sub',<uid>) within
10 lines above), the function name, and the call kind. The auditor then checks
each state-dependent call's preconditions against the fixture state at that
line (see the audit table printed at the end / in the report).

Precondition classes (from the 749 SQL + live pre-existing migrations):
  merchant_create_remittance_token(a) as Mu:
      sum(open goods obligations for Mu's merchant) >= a
  captain_confirm_remittance_qr(tok) as Du:
      tok non-null + a live token row + caller has open goods obligations
      to the token's merchant (else NO_OPEN_OBLIGATIONS / TOKEN_INVALID)
  driver_request_remittance_extension(ob):
      ob is an open goods obligation of the caller
  merchant_stop_remittance(obligation_id, actual, mode):
      the obligation is open and belongs to the caller's merchant
  admin_settle_customer_refusal / admin_settle_customer_refund_from_merchant_insurance:
      order exists + merchant insurance balance covers the amount
  merchant_accept_underinsured_captain(batch, driver):
      batch status = 'assigned'
  captain_confirm_delivery_code(order, code):
      order exists + code matches the order's live delivery_code
  merchant_create_trip_token(batch): batch exists, status 'assigned'
  captain_confirm_trip_start(tok, orders): token live + orders in the batch
  request_insurance_settlement(at, account): caller has insurance balance > 0
  owner_decide_settlement_request(req, ...): req pending
  owner_review_*_topup(top, ...): top pending
  *_topup_request(amount, ref, proof): caller is the right role + proof path
      first segment = caller uid (LESSON-020) + amount > 0
  driver_record_tip(order, amount, source): order exists
  _dispatch_delivery_internal(ride): ride status 'searching'
  owner_set_*_rate / owner_set_*_grace / owner_set_insurance_enabled:
      caller is the owner (ow)
"""
import os
import re

ROOT = os.environ.get('SCAN_ROOT', "/home/hatch/workspace")
TEST = os.environ.get('SCAN_TEST', os.path.join(ROOT, "delwaqty-settlement-fix/build/749_settlement_fix_test.sql"))

lines = open(TEST, encoding="utf-8").read().splitlines()
print(f"test file lines: {len(lines)}")

call_re = re.compile(
    r"(PERFORM\s+public\.([a-z_0-9]+)\s*\(|([a-z_0-9]+)\s*:=\s*public\.([a-z_0-9]+)\s*\(|"
    r"SELECT\s+public\.([a-z_0-9]+)\s*\([^;]*?\)\s+INTO)"
)
sub_re = re.compile(r"set_config\('request\.jwt\.claim\.sub',([a-z_0-9]+)::text")

sites = []
for i, ln in enumerate(lines, 1):
    for m in call_re.finditer(ln):
        if m.group(2):
            fn, kind = m.group(2), "PERFORM"
        elif m.group(4):
            fn, kind = m.group(4), "ASSIGN"
        else:
            fn, kind = m.group(5), "SELECT-INTO"
        # caller = nearest set_config sub in the 10 lines above (same DO block)
        caller = None
        for j in range(max(0, i - 11), i):
            mm = sub_re.search(lines[j])
            if mm:
                caller = mm.group(1)
        sites.append((i, caller, fn, kind, ln.strip()[:110]))

print(f"total RPC call sites: {len(sites)}")
from collections import Counter
print("\n--- calls per function ---")
for fn, n in Counter(s[2] for s in sites).most_common():
    print(f"  {n:3d}  {fn}")

print("\n--- full site list (line | caller | kind | function) ---")
for ln, caller, fn, kind, text in sites:
    print(f"  {ln:5d}  {str(caller):4s}  {kind:11s} {fn}")

# --- focused checks ---
print("\n--- (a) merchant_create_remittance_token sites ---")
for ln, caller, fn, kind, text in sites:
    if fn == "merchant_create_remittance_token":
        print(f"  line {ln}: caller={caller} kind={kind} :: {text[:100]}")

print("\n--- (b) captain_confirm_remittance_qr sites ---")
for ln, caller, fn, kind, text in sites:
    if fn == "captain_confirm_remittance_qr":
        print(f"  line {ln}: caller={caller} kind={kind} :: {text[:100]}")

print("\n--- (c) sites whose caller is NOT the expected role ---")
# expected callers per function (uid variable -> role): ow=owner, mu/mu2=merchant
# owner, du/dx=driver user, c=customer, ad=admin
expect = {
    "merchant_create_remittance_token": {"mu", "mu2"},
    "merchant_stop_remittance": {"mu", "mu2"},
    "merchant_accept_underinsured_captain": {"mu", "mu2"},
    "merchant_create_trip_token": {"mu", "mu2"},
    "merchant_insurance_topup_request": {"mu", "mu2"},
    "captain_confirm_remittance_qr": {"du", "dx"},
    "captain_confirm_delivery_code": {"du", "dx"},
    "captain_confirm_trip_start": {"du", "dx"},
    "driver_request_remittance_extension": {"du", "dx"},
    "driver_request_commission_topup": {"du", "dx"},
    "driver_insurance_topup_request": {"du", "dx"},
    "driver_record_tip": {"c", "mu", "mu2"},
    "request_insurance_settlement": {"du", "dx", "mu", "mu2"},
    "admin_settle_customer_refusal": {"ow", "ad"},
    "admin_settle_customer_refund_from_merchant_insurance": {"ow", "ad"},
    "owner_review_driver_insurance_topup": {"ow"},
    "owner_review_merchant_insurance_topup": {"ow"},
    "owner_review_driver_commission_topup": {"ow"},
    "owner_decide_settlement_request": {"ow"},
    "owner_set_insurance_enabled": {"ow"},
    "owner_set_platform_rate": {"ow"},
    "owner_set_governorate_rate": {"ow"},
    "owner_set_individual_rate": {"ow"},
    "owner_set_platform_grace": {"ow"},
    "owner_set_region_grace": {"ow"},
    "owner_set_individual_grace": {"ow"},
    "owner_set_commission_rate": {"ow"},
    "owner_set_grace_hours": {"ow"},
    "owner_set_driver_wallet_limits": {"ow"},
    "owner_set_insurance_minimums": {"ow"},
    "owner_unlock_driver": {"ow"},
    "owner_adjust_driver_commission_account": {"ow"},
}
bad = 0
neg = 0
for ln, caller, fn, kind, text in sites:
    if fn in expect and caller is not None and caller not in expect[fn]:
        # negative test? v_rejected := false in the 10 lines above the site
        # (the call sits in a BEGIN/EXCEPTION block that EXPECTS rejection)
        if any('v_rejected := false' in lines[k]
               for k in range(max(0, ln - 11), ln - 1)):
            neg += 1
            print(f"  line {ln}: {fn} called by {caller} — NEGATIVE TEST "
                  f"(expects rejection), excluded")
        else:
            print(f"  line {ln}: {fn} called by {caller}, expected one of {sorted(expect[fn])}")
            bad += 1
print(f"caller-role mismatches: {bad} (0 = all callers are the expected role)")
print(f"negative-test sites excluded: {neg} (all owner-only RPCs called as ad to prove rejection)")
print(f"sites with no caller found in the 10 lines above: "
      f"{sum(1 for s in sites if s[1] is None)}")
