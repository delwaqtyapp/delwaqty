#!/usr/bin/env python3
"""LESSON-023 scan — admin-actor preconditions + toggle enforcement.
(1) TEST: every `set_config('request.jwt.claim.sub', <var>::text)` caller
    must have its auth precondition seeded in the fixture: `ow` -> role
    'owner'; `ad` -> role 'admin' AND an active admin_management row.
(2) SQL: every payout/settle function that consumes insurance must enforce
    the insurance toggle (or be documented as not needing it).
Prints a table; TOTAL FAIL counts violations. Usage:
    python3 scan_admin_toggle.py [sql] [test]
"""
import os, re, sys

SQL = sys.argv[1] if len(sys.argv) > 1 else \
    os.environ.get('SCAN_SQL', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql')
TEST = sys.argv[2] if len(sys.argv) > 2 else \
    os.environ.get('SCAN_TEST', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_test.sql')

fails = []

# ---- (1) test-side admin-actor preconditions ----
# The seeds must EXIST (exactly once each) and sit BEFORE the first
# auth caller. Absolute line numbers are NOT pinned: the fixture grows
# (new DECLARE vars / setup rows shift everything down) and a line pin
# false-flags a healthy file — the seed at line 69 is as good as at 59
# as long as no caller runs before it.
test_lines = open(TEST).read().splitlines()
first_caller = None
for i, l in enumerate(test_lines):
    if re.search(r"set_config\('request\.jwt\.claim\.sub',\s*\w+::text", l):
        first_caller = i + 1
        break
seed_admin = [i + 1 for i, l in enumerate(test_lines)
              if 'INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true)' in l]
print(f'admin_management seed for ad: lines {seed_admin} (expected exactly one, before first caller line {first_caller})')
if len(seed_admin) != 1:
    fails.append(f'admin_management seed not found exactly once: {seed_admin}')
elif first_caller is not None and seed_admin[0] >= first_caller:
    fails.append(f'admin_management seed at line {seed_admin[0]} is at/after first caller line {first_caller}')
role_owner = [i + 1 for i, l in enumerate(test_lines)
              if "UPDATE public.users SET role='owner' WHERE id=ow;" in l]
role_admin = [i + 1 for i, l in enumerate(test_lines)
              if "UPDATE public.users SET role='admin' WHERE id=ad;" in l]
print(f"role seeds: owner ow at {role_owner}, admin ad at {role_admin} (expected exactly one each, before first caller line {first_caller})")
if len(role_owner) != 1 or len(role_admin) != 1:
    fails.append(f'role seeds not found exactly once: owner {role_owner}, admin {role_admin}')
elif first_caller is not None and (role_owner[0] >= first_caller or role_admin[0] >= first_caller):
    fails.append(f'role seeds at/after first caller line {first_caller}: owner {role_owner}, admin {role_admin}')

callers = {}
for i, l in enumerate(test_lines):
    m = re.search(r"set_config\('request\.jwt\.claim\.sub',\s*(\w+)::text", l)
    if m:
        callers.setdefault(m.group(1), []).append(i + 1)
print('auth callers in test (var -> lines):')
for var, ls in sorted(callers.items()):
    pre = 'owner seed' if var == 'ow' else \
          'admin seed + admin_management' if var == 'ad' else 'OTHER'
    print(f'  {var}: {len(ls)} calls, precondition: {pre}')
    if var not in ('ow', 'ad', 'mu', 'mu2', 'du', 'dx', 'cu', 'c'):
        fails.append(f'unexpected auth caller var {var} at lines {ls[:3]}')
# admin RPC calls and their callers
admin_rpcs = {'admin_settle_from_insurance': ('ad',),
              'admin_settle_customer_refusal': ('ad',),
              'admin_settle_customer_refund_from_merchant_insurance': ('ad',),
              'admin_review_merchant_insurance_withdraw': ('ow', 'ad'),
              'admin_review_driver_insurance_withdraw': ('ow', 'ad')}
print('admin RPC call sites (caller var -> lines):')
for rpc, allowed in admin_rpcs.items():
    sites = []
    for i, l in enumerate(test_lines):
        if rpc in l and 'PERFORM' in l:
            # caller = nearest preceding set_config sub line
            for j in range(i, max(0, i - 6), -1):
                m = re.search(r"set_config\('request\.jwt\.claim\.sub',\s*(\w+)::text", test_lines[j])
                if m:
                    sites.append((i + 1, m.group(1)))
                    break
    print(f'  {rpc}: {sites}')
    for ln, var in sites:
        if var not in allowed:
            fails.append(f'{rpc} at test line {ln} called as {var}, expected {allowed}')

# ---- (2) SQL-side toggle enforcement ----
sql = open(SQL).read()
# split into functions by CREATE OR REPLACE FUNCTION
starts = [(m.start(), m.group(1)) for m in
          re.finditer(r'CREATE OR REPLACE FUNCTION public\.(\w+)\(', sql)]
funcs = []
for k, (pos, name) in enumerate(starts):
    end = starts[k + 1][0] if k + 1 < len(starts) else len(sql)
    body = sql[pos:end]
    # DDL between function definitions (CREATE TABLE ... ;) is not function
    # code — its CHECK constraints mention ledger kinds ('guarantee_payout'
    # etc.) and would false-positive the consumes check. Strip it.
    body = re.sub(r'CREATE TABLE.*?;', '', body, flags=re.S)
    funcs.append((name, body))
print(f'\n{len(funcs)} functions in 749 SQL')
MUST_HAVE = {'admin_settle_from_insurance',
             'admin_settle_customer_refusal',
             'admin_settle_customer_refund_from_merchant_insurance'}
# functions that touch insurance money (consume / payout ledger kinds)
for name, body in funcs:
    consumes = ('_driver_insurance_consume(' in body or
                '_merchant_insurance_consume(' in body or
                "'guarantee_payout'" in body or
                "'refund_payout'" in body or
                "'customer_refusal'" in body)
    has_toggle = '_insurance_enabled()' in body
    if name in MUST_HAVE:
        status = 'OK' if has_toggle else 'FAIL'
        print(f'  {name}: consumes={consumes} toggle={has_toggle} [{status}] (MUST HAVE)')
        if not has_toggle:
            fails.append(f'{name} lacks the insurance-toggle check')
    elif consumes:
        # documented: normal cash flow / internal helpers / withdrawals
        if name in ('merchant_stop_remittance', 'captain_confirm_remittance_qr'):
            doc = ('normal cash flow (merchant-initiated shortfall / QR remittance), '
                   'not an admin guarantee payout per DESIGN §4v; '
                   'FLAGGED for trio ruling')
        elif name.startswith('_driver_insurance_consume') or \
                name.startswith('_merchant_insurance_consume') or \
                name.startswith('_driver_insurance_release') or \
                name.startswith('_merchant_insurance'):
            doc = 'internal helper, called by the gated RPCs'
        elif 'withdraw' in name or 'topup' in name or 'review' in name:
            doc = ('withdrawals of frozen balances explicitly allowed while OFF '
                   '(DESIGN §4v); topup reviews are owner-only approvals')
        else:
            doc = 'UNCLASSIFIED — needs a ruling'
            fails.append(f'{name} consumes insurance without toggle and without a documented reason')
        print(f'  {name}: consumes={consumes} toggle={has_toggle} [DOCUMENTED: {doc}]')
# functions that already had the toggle before this round (must still have it)
have = {n: ('_insurance_enabled()' in b) for n, b in funcs}
for n in ('driver_reserve_for_order', 'driver_accept_batch'):
    print(f'  {n}: toggle={have.get(n)} (pre-existing, must stay)')
    if not have.get(n):
        fails.append(f'{n} lost its toggle check')
# P-DISPATCH gate toggle (inside v_r3 constant, not a function body)
m = re.search(r"v_r3 constant text := \$q\$(.*?)\$q\$;", sql, re.S)
gate = [x for x in re.finditer(r"v_r3 constant text := \$q\$(.*?)\$q\$;", sql, re.S)
        if '749: the gate is KEPT and re-aimed' in x.group(1)]
assert len(gate) == 1, f'expected 1 marked v_r3, got {len(gate)}'
print(f"  P-DISPATCH v_r3: toggle={'NOT public._insurance_enabled()' in gate[0].group(1)} "
      f"(expected True)")
if 'NOT public._insurance_enabled()' not in gate[0].group(1):
    fails.append('P-DISPATCH v_r3 lost its toggle check')

print(f'\nTOTAL FAIL: {len(fails)}')
for f in fails:
    print('  FAIL:', f)
