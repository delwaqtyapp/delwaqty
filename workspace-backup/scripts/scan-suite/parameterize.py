#!/usr/bin/env python3
"""Parameterize the canonical scan copies: every hardcoded absolute path
becomes os.environ.get('SCAN_<NAME>', '<original literal>').

The defaults are byte-identical to the originals, so with no env vars set
each script behaves EXACTLY as its r20 original. The runner sets the env
vars to point at the package under test.

Re-run after any re-copy from a later round: it is idempotent ONLY on the
original text (it asserts each replacement anchor occurs exactly once).
"""
import pathlib, re, sys

S = pathlib.Path('/home/hatch/workspace/delwaqty-scan-suite/scans')

def sub(path, old, new):
    p = S / path
    t = p.read_text()
    if t.count(old) == 0 and new in t:
        print(f'  {path}: already parameterized (skip)')
        return
    assert t.count(old) == 1, f'{path}: anchor occurs {t.count(old)}x: {old[:80]!r}'
    p.write_text(t.replace(old, new))
    print(f'  {path}: parameterized')

SQL_LIT = "'/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql'"
SQL_ENV = "os.environ.get('SCAN_SQL', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql')"
TEST_LIT = "'/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_test.sql'"
TEST_ENV = "os.environ.get('SCAN_TEST', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_test.sql')"
RB_LIT = "'/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_rollback.sql'"
RB_ENV = "os.environ.get('SCAN_ROLLBACK', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_rollback.sql')"

# 1. scan_fwdref.py (LESSON-011 fn)
sub('scan_fwdref.py', 'import re\n', 'import os, re\n')
sub('scan_fwdref.py', f"SQL = {SQL_LIT}", f"SQL = {SQL_ENV}")

# 2. scan_fwdref2.py (LESSON-011 table)
sub('scan_fwdref2.py', 'import re\n', 'import os, re\n')
sub('scan_fwdref2.py', f"SQL = {SQL_LIT}", f"SQL = {SQL_ENV}")

# 3. scan_index_volatility.py (LESSON-012)
sub('scan_index_volatility.py', 'import re\n', 'import os, re\n')
sub('scan_index_volatility.py', f"p = {SQL_LIT}", f"p = {SQL_ENV}")

# 4. scan_raise.py (LESSON-014) — FILES list -> colon-separated env var
p = S / 'scan_raise.py'
t = p.read_text()
if 'SCAN_RAISE_FILES' in t:
    print('  scan_raise.py: already parameterized (skip)')
else:
    assert t.count('import re, sys') == 1
    t = t.replace('import re, sys', 'import os, re, sys', 1)
    m = re.search(r"FILES = \[(.*?)\]\n", t, re.S)
    assert m, 'scan_raise.py: FILES list not found'
    inner = m.group(1)
    t = t[:m.start()] + "FILES = os.environ.get('SCAN_RAISE_FILES', ':'.join([" + inner + "])).split(':')\n" + t[m.end():]
    p.write_text(t)
    print('  scan_raise.py: parameterized (FILES -> SCAN_RAISE_FILES)')

# 5. scan_rpc_contracts.py (LESSON-020)
sub('scan_rpc_contracts.py',
    'ROOT = "/home/hatch/workspace"',
    'ROOT = os.environ.get(\'SCAN_ROOT\', "/home/hatch/workspace")')
sub('scan_rpc_contracts.py',
    'TEST = os.path.join(ROOT, "delwaqty-settlement-fix/build/749_settlement_fix_test.sql")',
    'TEST = os.environ.get(\'SCAN_TEST\', os.path.join(ROOT, "delwaqty-settlement-fix/build/749_settlement_fix_test.sql"))')
sub('scan_rpc_contracts.py',
    'SQL749 = os.path.join(ROOT, "delwaqty-settlement-fix/build/749_settlement_fix.sql")',
    'SQL749 = os.environ.get(\'SCAN_SQL\', os.path.join(ROOT, "delwaqty-settlement-fix/build/749_settlement_fix.sql"))')
sub('scan_rpc_contracts.py',
    'LIVE_MIG = os.path.join(ROOT, "reanchor-611-r10/live/migrations")',
    'LIVE_MIG = os.environ.get(\'SCAN_LIVE_MIGRATIONS\', os.path.join(ROOT, "reanchor-611-r10/live/migrations"))')

# 6. scan_preconditions.py (LESSON-021)
sub('scan_preconditions.py',
    'ROOT = "/home/hatch/workspace"',
    'ROOT = os.environ.get(\'SCAN_ROOT\', "/home/hatch/workspace")')
sub('scan_preconditions.py',
    'TEST = os.path.join(ROOT, "delwaqty-settlement-fix/build/749_settlement_fix_test.sql")',
    'TEST = os.environ.get(\'SCAN_TEST\', os.path.join(ROOT, "delwaqty-settlement-fix/build/749_settlement_fix_test.sql"))')

# 7. scan_lesson024.py (LESSON-024) — note: double-quoted TEST literal
sub('scan_lesson024.py', 'import re, sys', 'import os, re, sys')
sub('scan_lesson024.py',
    'TEST = "/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_test.sql"',
    'TEST = os.environ.get(\'SCAN_TEST\', "/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_test.sql")')

# 8. scan_admin_toggle.py (LESSON-023) — argv defaults -> env
sub('scan_admin_toggle.py', 'import re, sys', 'import os, re, sys')
sub('scan_admin_toggle.py',
    "SQL = sys.argv[1] if len(sys.argv) > 1 else \\\n    '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql'",
    "SQL = sys.argv[1] if len(sys.argv) > 1 else \\\n    os.environ.get('SCAN_SQL', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql')")
sub('scan_admin_toggle.py',
    "TEST = sys.argv[2] if len(sys.argv) > 2 else \\\n    '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_test.sql'",
    "TEST = sys.argv[2] if len(sys.argv) > 2 else \\\n    os.environ.get('SCAN_TEST', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_test.sql')")

# 9. check_fixture_schema.py (LESSON-016)
sub('check_fixture_schema.py',
    "ROOT = '/home/hatch/workspace/reanchor-611-r10'",
    "ROOT = os.environ.get('SCAN_FIXTURE_ROOT', '/home/hatch/workspace/reanchor-611-r10')")
sub('check_fixture_schema.py',
    "BUILD = '/home/hatch/workspace/delwaqty-settlement-fix/build'",
    "BUILD = os.environ.get('SCAN_BUILD', '/home/hatch/workspace/delwaqty-settlement-fix/build')")
sub('check_fixture_schema.py',
    "MASTER = '45c8c5822d5f5ce51af79505a753f0b53a94871f'",
    "MASTER = os.environ.get('SCAN_MASTER', '45c8c5822d5f5ce51af79505a753f0b53a94871f')")
sub('check_fixture_schema.py',
    "tree = json.load(open('/home/hatch/workspace/reanchor-611-r10/trees/master_tree_full.json'))",
    "tree = json.load(open(os.environ.get('SCAN_TREE_JSON', '/home/hatch/workspace/reanchor-611-r10/trees/master_tree_full.json')))")
sub('check_fixture_schema.py',
    "open(ROOT + '/fixture_schema_check.json', 'w')",
    "open(os.environ.get('SCAN_FIXTURE_JSON', ROOT + '/fixture_schema_check.json'), 'w')")

# 10. verify_pdispatch_pair.py (LESSON-019)
sub('verify_pdispatch_pair.py', 'import pathlib\nimport re', 'import os\nimport pathlib\nimport re')
sub('verify_pdispatch_pair.py',
    "SQL = WS / 'delwaqty-settlement-fix/build/749_settlement_fix.sql'",
    "SQL = pathlib.Path(os.environ.get('SCAN_SQL', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql'))")
sub('verify_pdispatch_pair.py',
    "RB = WS / 'delwaqty-settlement-fix/build/749_settlement_fix_rollback.sql'",
    "RB = pathlib.Path(os.environ.get('SCAN_ROLLBACK', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_rollback.sql'))")

print('parameterization complete — verify identical output vs r20 originals next')
