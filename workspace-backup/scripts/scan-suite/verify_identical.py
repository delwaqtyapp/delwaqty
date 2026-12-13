#!/usr/bin/env python3
"""Verify each canonical scan produces BYTE-IDENTICAL stdout + exit code
vs its r20 original on the current package.

Usage: python3 verify_identical.py [name ...]  (default: all except the
slow network one; use 'fixture' to include check_fixture_schema.py)
"""
import subprocess, sys

BUILD = '/home/hatch/workspace/delwaqty-settlement-fix/build'
R20 = '/home/hatch/workspace/reanchor-611-r20'
SUITE = '/home/hatch/workspace/delwaqty-scan-suite/scans'
UPD = [
    '/home/hatch/workspace/reanchor-611-r8/updated/533_merchant_commission_wallet_test.sql',
    '/home/hatch/workspace/reanchor-611-r8/updated/604_platform_top_vulns_test.sql',
    '/home/hatch/workspace/reanchor-611-r9/updated/708_cash_settlement_after_collection_test.sql',
    '/home/hatch/workspace/reanchor-611-r9/updated/395_platform_credit_test.sql',
    '/home/hatch/workspace/reanchor-611-r9/updated/settlement_system_regression.sql',
]
SQL = BUILD + '/749_settlement_fix.sql'
TEST = BUILD + '/749_settlement_fix_test.sql'
RB = BUILD + '/749_settlement_fix_rollback.sql'

# name -> argv (after the script path)
CASES = {
    'scan_fwdref': [],
    'scan_fwdref2': [],
    'scan_index_volatility': [],
    'scan_raise': [],
    'scan_insert_counts': [SQL, TEST, RB] + UPD,
    'scan_extension_funcs': [SQL, TEST, RB] + UPD,
    'scan_rpc_contracts': [],
    'scan_preconditions': [],
    'scan_returning_types': [SQL, TEST, RB] + UPD,
    'scan_admin_toggle': [],
    'scan_lesson024': [],
    'scan_cleanup_order': [TEST],
    'scan_lesson026': [TEST],
    'verify_pdispatch_pair': [],
    'check_fixture_schema': [],
}

def run(script, args, timeout=600):
    r = subprocess.run(['python3', script] + args, capture_output=True,
                       text=True, timeout=timeout)
    return r.returncode, r.stdout, r.stderr

names = sys.argv[1:] or [n for n in CASES if n != 'check_fixture_schema']
if 'fixture' in names:
    names = [n for n in names if n != 'fixture'] + ['check_fixture_schema']

allok = True
for name in names:
    args = CASES[name]
    rc1, out1, err1 = run(f'{R20}/{name}.py', args)
    rc2, out2, err2 = run(f'{SUITE}/{name}.py', args)
    same = (rc1 == rc2 and out1 == out2)
    print(f"{name}: {'IDENTICAL' if same else 'DIFFERS'} (rc {rc1} vs {rc2}, "
          f"stdout {len(out1)} vs {len(out2)} bytes)")
    if not same:
        allok = False
        import difflib
        for line in list(difflib.unified_diff(
                out1.splitlines(), out2.splitlines(),
                'r20-original', 'suite-canonical', lineterm=''))[:40]:
            print('   ', line)
        if err1 != err2:
            print('    stderr original:', err1[:500])
            print('    stderr canonical:', err2[:500])
print('\nALL IDENTICAL' if allok else '\nMISMATCHES FOUND — do not ship the suite')
sys.exit(0 if allok else 1)
