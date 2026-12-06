#!/usr/bin/env python3
"""Every function a migration creates must say who may call it.

985 restated 856's cashier_return_sale with CREATE OR REPLACE and carried no
GRANT. On staging and in CI that is invisible: 856 ran there first, so the ACL
it set survived the replace. On production 856 never ran, the function was new,
and this database's default privileges for functions grant EXECUTE to postgres
and service_role only - so authenticated held nothing and every app return would
have answered 42501. Green CI could not see it, because a suite that runs as a
privileged role passes either way.

So this is a gate, not a report. For every function a migration creates, the
same file must contain a GRANT EXECUTE naming a role. A function that is meant
to be internal says so in INTERNAL below, with a reason - the same shape as the
ENFORCED list in check_rollback_coverage.py, because most of the applied history
predates the rule and a gate over all of it would block every DB change.

What is compared: each `CREATE [OR REPLACE] FUNCTION public.<name>(...)` in the
file against `GRANT EXECUTE ON FUNCTION public.<name>(...)` in the same file,
comments ignored. SECURITY DEFINER is not a special case: it is the case this
exists for.

Usage:
    python3 tool/check_function_grants.py [migration...]
    python3 tool/check_function_grants.py --self-test
Exit 1 on the first function with no grant.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIG = ROOT / 'supabase' / 'migrations'

# Migrations whose functions must all carry a grant. Extend as migrations land.
ENFORCED = [
    '985_pos_credit_sale',
]

# Functions that must NOT be granted to an app role, with the reason.
INTERNAL = {
    # 'name': 'why no app role may call it',
}

CREATE = re.compile(
    r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([a-z_][a-z0-9_]*)\s*\(', re.I)
GRANT = re.compile(
    r'GRANT\s+EXECUTE\s+ON\s+FUNCTION\s+public\.([a-z_][a-z0-9_]*)\s*\(', re.I)


def strip_comments(sql: str) -> str:
    sql = re.sub(r'/\*.*?\*/', ' ', sql, flags=re.S)
    return re.sub(r'--[^\n]*', ' ', sql)


def names(pattern, sql):
    return {m.group(1).lower() for m in pattern.finditer(sql)}


def check(path: Path):
    raw = path.read_text(encoding='utf-8')
    sql = strip_comments(raw)
    created = names(CREATE, sql)
    granted = names(GRANT, sql)
    gaps = sorted(n for n in created - granted if n not in INTERNAL)
    return created, granted, gaps


def self_test() -> int:
    ok = True
    body = ('CREATE OR REPLACE FUNCTION public.f(a uuid) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;\n')
    granted = body + 'GRANT EXECUTE ON FUNCTION public.f(uuid) TO authenticated;\n'
    commented = body + '-- GRANT EXECUTE ON FUNCTION public.f(uuid) TO authenticated;\n'
    tmp = Path('/tmp/_fcg_selftest.sql')
    for label, text, want in (
            ('grant present', granted, False),
            ('grant missing', body, True),
            ('grant only in a comment', commented, True)):
        tmp.write_text(text, encoding='utf-8')
        _, _, gaps = check(tmp)
        got = bool(gaps)
        print(f"  {'ok  ' if got == want else 'FAIL'} {label}: gap={got} want={want}")
        ok = ok and got == want
    return 0 if ok else 1


def main(argv):
    if '--self-test' in argv:
        return self_test()
    targets = [Path(a) for a in argv if not a.startswith('-')]
    if not targets:
        targets = [MIG / f'{n}.sql' for n in ENFORCED]
    rc = 0
    for path in targets:
        if not path.exists():
            print(f'MISSING {path}')
            rc = 1
            continue
        created, granted, gaps = check(path)
        print(f'{path.name}: {len(created)} functions created, {len(granted)} granted')
        for g in gaps:
            print(f'  GAP {g}: created here, no GRANT EXECUTE in this file')
            rc = 1
    return rc


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
