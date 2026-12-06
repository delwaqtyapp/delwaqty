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
same file must contain a GRANT EXECUTE naming a role.

It is automatic over every migration, not opt-in per migration: 867 is replacing
the opt-in list in check_rollback_coverage.py with automatic enforcement, and a
second opt-in list here would be the duplicate source of truth that file warns
about. The history that predates this rule is recorded in BASELINE, one
`migration:function` per line, so the gate fails on anything NEW and a legacy gap
cannot hide a fresh one. Regenerate with --update-baseline only when a gap is
deliberately accepted, and say why in the commit.

Two escape hatches, both visible:
  - BASELINE: a gap that existed before this gate. It does not fail the build.
  - INTERNAL: a function that must NOT be granted, with the reason written out.

What is compared: each `CREATE [OR REPLACE] FUNCTION public.<name>(...)` in the
file against `GRANT EXECUTE ON FUNCTION public.<name>(...)` in the same file,
comments ignored. SECURITY DEFINER is not a special case: it is the case this
exists for.

Usage:
    python3 tool/check_function_grants.py [migration...]
    python3 tool/check_function_grants.py --self-test
    python3 tool/check_function_grants.py --update-baseline
Exit 1 on the first new function with no grant.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIG = ROOT / 'supabase' / 'migrations'

# Functions that must NOT be granted to an app role, with the reason. Each entry is a
# claim a reviewer can check against the migration, not a way to quiet the gate.
INTERNAL = {
    '_pos_transfer_ref': 'definer helper; 985 revokes it from authenticated on purpose and '
                         'only pos_create_sale / pos_record_debt_payment call it',
    '_pos_void_core': 'definer helper; reached through pos_void_sale and the staff entry points, '
                      'never called directly by a role',
    '_pos_return_commission': 'definer helper; reached through cashier_return_sale and '
                              'pos_void_sale',
    '_pos_debt_adopt_payment': 'trigger function; invoked by trg_pos_debt_adopt_payment, '
                               'never called by a role',
    'platform_commission_summary': 'ASSUMPTION: a replace of a function that exists in every '
                                   'database, so CREATE OR REPLACE preserves its ACL. This is '
                                   'the same assumption that was false for cashier_return_sale '
                                   'on production - if this function is ever created on a '
                                   'database that never had it, it needs a GRANT like any other',
}

CREATE = re.compile(
    r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([a-z_][a-z0-9_]*)\s*\(', re.I)
GRANT = re.compile(
    r'(?:GRANT|REVOKE)\s+(?:ALL\s+)?(?:EXECUTE\s+)?ON\s+FUNCTION\s+public\.([a-z_][a-z0-9_]*)\s*\(',
    re.I)


def strip_comments(sql: str) -> str:
    sql = re.sub(r'/\*.*?\*/', ' ', sql, flags=re.S)
    return re.sub(r'--[^\n]*', ' ', sql)


def names(pattern, sql):
    return {m.group(1).lower() for m in pattern.finditer(sql)}


def check(path: Path):
    raw = path.read_text(encoding='utf-8')
    sql = strip_comments(raw)
    created = names(CREATE, sql)
    granted = names(GRANT, sql)  # GRANT or REVOKE: either one answers who may call it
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


def baseline_path() -> Path:
    return ROOT / 'tool' / 'function_grant_baseline.txt'


def load_baseline():
    path = baseline_path()
    if not path.exists():
        return set()
    out = set()
    for line in path.read_text(encoding='utf-8').splitlines():
        line = line.split('#', 1)[0].strip()
        if line:
            out.add(line)
    return out


def scan(targets):
    """Return {(migration, function): path} for every created function with no grant."""
    gaps = {}
    for path in targets:
        created, granted, missing = check(path)
        for name in missing:
            gaps[(path.stem, name)] = path
    return gaps


def main(argv):
    if '--self-test' in argv:
        return self_test()
    targets = [Path(a) for a in argv if not a.startswith('-')]
    if not targets:
        targets = sorted(MIG.glob('*.sql'))
    gaps = scan(targets)

    if '--update-baseline' in argv:
        lines = ['# Legacy gaps recorded when the gate was introduced, one migration:function',
                 '# per line. A line here does not fail the build; a gap not here does.',
                 '# Regenerate with --update-baseline only for a deliberately accepted gap.']
        lines += [f'{mig}:{fn}' for (mig, fn) in sorted(gaps)]
        baseline_path().write_text('\n'.join(lines) + '\n', encoding='utf-8')
        print(f'baseline written: {len(gaps)} legacy gaps')
        return 0

    base = load_baseline()
    new = {k: v for k, v in gaps.items() if f'{k[0]}:{k[1]}' not in base}
    print(f'{len(targets)} migrations, {len(gaps)} functions with no grant '
          f'({len(gaps) - len(new)} in the baseline)')
    for (mig, fn), path in sorted(new.items()):
        print(f'  GAP {mig}: {fn} created here, with no GRANT and no REVOKE in this file')
    return 1 if new else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
