#!/usr/bin/env python3
"""Exact two-way ratchet for migration refusals and client error maps.

Server producer set: static uppercase `code` values in a balanced
jsonb_build_object call whose own key/value pairs include `ok=false`.
There are also 353 refusals whose code is missing or dynamic. They are counted
separately and reported as a known blind spot, never assumed to produce any
particular code.

Client set: static uppercase machine-code strings in the 18 manually scoped
user-facing error/reason mapping helpers listed below. We select those helpers
by their function names and their error-display purpose, not every switch with
string cases. Status/value labels and admin_permission_labels.dart are excluded.

The baseline is the exact current symmetric-difference set, separated into
produced-but-unmapped (P) and mapped-but-unproduced (M). Any new or stale entry
fails and prints the code plus baseline line where applicable.
"""
from __future__ import annotations
import argparse
from pathlib import Path
import re
import sys

CLIENT_MAPPERS = {
    # One selected entry point per user-facing mapping. `_driverLifecycleErrorText`
    # and `_delegationErrorText` are included because message-code matching is
    # localized even though those codes are not uppercase literals.
    'checkoutErrorMessage', 'captainOnboardingErrorText', '_serverCodeErrorText',
    'payoutErrorText', 'bookingStatusErrorText', 'insuranceErrorText',
    'orderChatErrorText', 'adminOrderStatusMessage', '_walletLookupError',
    'adminDeliveryStatusMessage', 'driverApplicationReasonText', '_userListError',
    '_reviewErrorText', 'refundErrorText', 'posSaleErrorText',
    'posCustomerErrorText', 'directErrorText', '_delegationErrorText',
}
CALL = re.compile(r'\bjsonb_build_object\s*\(', re.I)
UPPER = re.compile(r'[A-Z][A-Z0-9_]*\Z')


def strip_sql_comments(text: str) -> str:
    """Blank SQL comments while preserving quoted strings and line numbers."""
    out = []
    i = 0
    single = False
    dollar = None
    while i < len(text):
        if dollar:
            if text.startswith(dollar, i):
                out.extend(dollar)
                i += len(dollar)
                dollar = None
            else:
                out.append(text[i])
                i += 1
            continue
        if single:
            out.append(text[i])
            if text[i] == "'":
                if i + 1 < len(text) and text[i + 1] == "'":
                    out.append(text[i + 1])
                    i += 2
                    continue
                single = False
            i += 1
            continue
        if text[i] == "'":
            single = True
            out.append(text[i])
            i += 1
            continue
        if text[i] == '$':
            tag = re.match(r'\$[A-Za-z_][A-Za-z0-9_]*\$|\$\$', text[i:])
            if tag:
                dollar = tag.group(0)
                out.extend(dollar)
                i += len(dollar)
                continue
        if text.startswith('--', i):
            end = text.find('\n', i)
            if end < 0:
                out.extend(' ' for _ in text[i:])
                break
            out.extend('\n' if c == '\n' else ' ' for c in text[i:end])
            i = end
            continue
        if text.startswith('/*', i):
            end = text.find('*/', i + 2)
            end = len(text) - 2 if end < 0 else end
            block = text[i:end + 2]
            out.extend('\n' if c == '\n' else ' ' for c in block)
            i = end + 2
            continue
        out.append(text[i])
        i += 1
    return ''.join(out)


def split_call_args(text: str, start: int):
    args = []
    arg_start = start
    depth = 1
    single = False
    i = start
    while i < len(text):
        char = text[i]
        if single:
            if char == "'":
                if i + 1 < len(text) and text[i + 1] == "'":
                    i += 2
                    continue
                single = False
        elif char == "'":
            single = True
        elif char == '(':
            depth += 1
        elif char == ')':
            depth -= 1
            if depth == 0:
                args.append(text[arg_start:i])
                return args
        elif char == ',' and depth == 1:
            args.append(text[arg_start:i])
            arg_start = i + 1
        i += 1
    return None


def scalar(expr: str):
    expr = expr.strip()
    if expr.lower() in ('true', 'false', 'null'):
        return expr.lower()
    match = re.fullmatch(r"'((?:''|[^'])*)'", expr)
    return match.group(1).replace("''", "'") if match else None


def migration_sets(root: Path):
    paths = sorted((root / 'supabase/migrations').glob('*.sql'))
    if not paths:
        raise ValueError('no SQL migration files found')
    codes = set()
    dynamic_sites = 0
    for path in paths:
        sql = strip_sql_comments(path.read_text(encoding='utf-8', errors='replace'))
        for call in CALL.finditer(sql):
            args = split_call_args(sql, call.end())
            if args is None:
                continue
            pairs = []
            for index in range(0, len(args) - 1, 2):
                pairs.append((scalar(args[index]), scalar(args[index + 1])))
            if ('ok', 'false') not in pairs:
                continue
            code = next((value for key, value in pairs if key == 'code'), None)
            if not code or not UPPER.fullmatch(code):
                dynamic_sites += 1
            else:
                codes.add(code)
    return codes, dynamic_sites, len(paths)


def matching_brace(text: str, opening: int):
    depth = 0
    quote = None
    i = opening
    while i < len(text):
        if quote:
            if text[i] == '\\':
                i += 2
                continue
            if text[i] == quote:
                if i + 1 < len(text) and text[i + 1] == quote:
                    i += 2
                    continue
                quote = None
            i += 1
            continue
        if text.startswith('//', i):
            end = text.find('\n', i)
            i = len(text) if end < 0 else end
            continue
        if text.startswith('/*', i):
            end = text.find('*/', i + 2)
            i = len(text) if end < 0 else end + 2
            continue
        if text[i] in "'\"":
            quote = text[i]
        elif text[i] == '{':
            depth += 1
        elif text[i] == '}':
            depth -= 1
            if depth == 0:
                return text[opening + 1:i]
        i += 1
    return ''


def dart_method_body(text: str, name: str):
    # Declaration must begin a line, preventing calls from being mistaken for it.
    decl = re.search(
        r'^[ \t]*(?:String\??|void|bool|[A-Z][A-Za-z0-9_]*\??)\s+'
        + re.escape(name) + r'\s*\(', text, re.M)
    if not decl:
        return None
    opening = text.find('(', decl.start())
    depth = 0
    quote = None
    i = opening
    while i < len(text):
        char = text[i]
        if quote:
            if char == '\\':
                i += 2
                continue
            if char == quote:
                if i + 1 < len(text) and text[i + 1] == quote:
                    i += 2
                    continue
                quote = None
        elif char in "'\"":
            quote = char
        elif char == '(':
            depth += 1
        elif char == ')':
            depth -= 1
            if depth == 0:
                break
        i += 1
    if depth:
        return None
    tail = text[i + 1:]
    arrow = re.match(r'\s*=>\s*', tail)
    if arrow:
        expr_start = i + 1 + arrow.end()
        switch = re.search(r'\bswitch\s*\(', text[expr_start:])
        if switch:
            brace = text.find('{', expr_start + switch.start())
            if brace >= 0:
                return matching_brace(text, brace)
        return text[expr_start:]
    brace = text.find('{', i + 1)
    return matching_brace(text, brace) if brace >= 0 else None


def client_set(root: Path):
    keys = set()
    classified = []
    for name in sorted(CLIENT_MAPPERS):
        match = None
        body = None
        for path in sorted((root / 'lib').rglob('*.dart')):
            text = path.read_text(encoding='utf-8', errors='replace')
            candidate = dart_method_body(text, name)
            if candidate is not None:
                match = (path, candidate)
                break
        if match is None:
            raise ValueError(f'client error mapper not found: {name}')
        path, body = match
        # Literal uppercase machine-code values in these explicitly scoped
        # error/reason helpers are keys whether used by switch, contains, or regex.
        body = re.sub(r'//[^\n]*|/\*.*?\*/', ' ', body, flags=re.S)
        found = set(re.findall(r"['\"]([A-Z][A-Z0-9_]+)['\"]", body))
        for quote, expression in re.findall(r"r(['\"])(.*?)\1", body, re.S):
            found.update(re.findall(r'\b([A-Z][A-Z0-9_]+)\b', expression))
        found = {code for code in found if not code.endswith('_')}
        keys.update(found)
        classified.append((path.relative_to(root).as_posix(), name, len(found)))
    return keys, classified


def read_baseline(path: Path):
    rows = {}
    lines = {}
    errors = []
    if not path.is_file():
        return rows, lines, ['baseline file missing']
    for number, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
        value = line.strip()
        if not value or value.startswith('#'):
            continue
        fields = value.split('|', 2)
        if (len(fields) != 3 or fields[0] not in ('P', 'M')
                or not UPPER.fullmatch(fields[1]) or not fields[2].strip()):
            errors.append(f'{path.name}:{number}: expected P|CODE|reason or M|CODE|reason')
            continue
        key = (fields[0], fields[1])
        if key in rows:
            errors.append(f'{path.name}:{number}: duplicate {fields[0]} code {fields[1]}')
        rows[key] = fields[2]
        lines[key] = number
    return rows, lines, errors



def self_test(report_path=None):
    """Run four red controls and a final green comparison in memory."""
    failures = []
    self_test_output = []
    def emit(line):
        self_test_output.append(line)
        print(line)
    base = {('P', 'SERVER_ONLY'), ('M', 'CLIENT_ONLY')}
    cases = [
        ('new produced code', base | {('P', 'FAKE_MIGRATION_CODE')}, base,
         'NEW mismatch produced but unmapped: FAKE_MIGRATION_CODE'),
        ('new mapped code', base | {('M', 'FAKE_CLIENT_CODE')}, base,
         'NEW mismatch mapped but unproduced: FAKE_CLIENT_CODE'),
        ('baseline line removed while mismatch remains', base,
         base - {('P', 'SERVER_ONLY')}, 'NEW mismatch produced but unmapped: SERVER_ONLY'),
        ('mismatch fixed but baseline line remains', base - {('P', 'SERVER_ONLY')},
         base, 'BASELINE LINE 3 stale: SERVER_ONLY'),
    ]
    baseline_lines = {('P', 'SERVER_ONLY'): 3, ('M', 'CLIENT_ONLY'): 4}
    for label, current, expected, want in cases:
        diagnostics = compare_sets(current, expected, baseline_lines)
        ok = any(want in line for line in diagnostics)
        if not ok:
            failures.append(f'{label}: expected diagnostic not found')
        emit(f'{"FAIL" if ok else "BAD CONTROL"}: {label}: '
             + ('; '.join(diagnostics) if diagnostics else '(no mismatch)'))
    restored = compare_sets(base, base, baseline_lines)
    if restored:
        failures.append('restored comparison should pass but reported: ' + '; '.join(restored))
    emit('PASS: restored sets match' if not failures else 'FAIL: restored sets did not match')
    # Parser fixtures: comments ignored, nested calls balanced, same-object success excluded.
    fixture = """-- jsonb_build_object('ok', false, 'code', 'COMMENT_ONLY')
SELECT jsonb_build_object('ok', true, 'code', 'SUCCESS_ONLY');
SELECT jsonb_build_object('ok', false, 'detail', jsonb_build_object('x', 1), 'code', 'REAL_REFUSAL');
"""
    clean = strip_sql_comments(fixture)
    found = set()
    for call in CALL.finditer(clean):
        args = split_call_args(clean, call.end())
        pairs = [(scalar(args[i]), scalar(args[i + 1]))
                 for i in range(0, len(args) - 1, 2)] if args else []
        if ('ok', 'false') in pairs:
            code = next((value for key, value in pairs if key == 'code'), None)
            if code and UPPER.fullmatch(code):
                found.add(code)
    if found != {'REAL_REFUSAL'}:
        failures.append(f'parser fixture extracted {sorted(found)}, expected REAL_REFUSAL')
    emit('PASS: syntax-aware parser fixture' if found == {'REAL_REFUSAL'} else 'FAIL: parser fixture')
    if report_path:
        report_path.write_text('\n'.join(self_test_output) + '\n', encoding='utf-8')
    return 1 if failures else 0


def compare_sets(current, expected, baseline_lines):
    lines=[]
    for kind, code in sorted(current - expected):
        noun='produced but unmapped' if kind=='P' else 'mapped but unproduced'
        lines.append(f'NEW mismatch {noun}: {code}')
    for kind, code in sorted(expected - current):
        noun='produced but unmapped' if kind=='P' else 'mapped but unproduced'
        lines.append(f'BASELINE LINE {baseline_lines.get((kind, code), 0)} stale: {code} is no longer {noun}')
    return lines


def mutation_case(root: Path, case: str):
    """Temporary-copy integration control: mutate only temp inputs, run normal checker."""
    import shutil
    import tempfile
    with tempfile.TemporaryDirectory(prefix='refusal-code-control-') as temp:
        copy = Path(temp)
        shutil.copytree(root / 'supabase/migrations', copy / 'supabase/migrations')
        shutil.copytree(root / 'lib', copy / 'lib')
        (copy / 'tool').mkdir()
        shutil.copy2(root / 'tool/check_refusal_code_baseline.py', copy / 'tool/check_refusal_code_baseline.py')
        shutil.copy2(root / 'tool/refusal_code_baseline.txt', copy / 'tool/refusal_code_baseline.txt')
        baseline = copy / 'tool/refusal_code_baseline.txt'
        text = baseline.read_text(encoding='utf-8')
        if case == 'new-produced':
            sql = copy / 'supabase/migrations/9999_ratchet_control.sql'
            sql.write_text("SELECT jsonb_build_object('ok', false, 'code', 'RATCHET_FAKE_MIGRATION_CODE');\n", encoding='utf-8')
        elif case == 'new-mapped':
            source = copy / 'lib/features/insurance/data/insurance_api.dart'
            body = source.read_text(encoding='utf-8')
            body = body.replace("    'INSURANCE_DISABLED' => l10n.insInsuranceIsStoppedRightNow,", "    'RATCHET_FAKE_CLIENT_CODE' => l10n.insInsuranceIsStoppedRightNow,\n    'INSURANCE_DISABLED' => l10n.insInsuranceIsStoppedRightNow,", 1)
            source.write_text(body, encoding='utf-8')
        elif case == 'removed-baseline':
            baseline.write_text('\n'.join(line for line in text.splitlines() if not line.startswith('P|ABOVE_CEILING|')) + '\n', encoding='utf-8')
        elif case == 'fixed-stale-baseline':
            baseline.write_text(text, encoding='utf-8')
            # Simulate the producer being fixed by adding a client error-map case;
            # the baseline line remains stale and must be removed explicitly.
            source = copy / 'lib/features/insurance/data/insurance_api.dart'
            body = source.read_text(encoding='utf-8')
            body = body.replace("    'INSURANCE_DISABLED' => l10n.insInsuranceIsStoppedRightNow,", "    'ABOVE_CEILING' => l10n.insInsuranceIsStoppedRightNow,\n    'INSURANCE_DISABLED' => l10n.insInsuranceIsStoppedRightNow,", 1)
            source.write_text(body, encoding='utf-8')
        import subprocess
        command = [sys.executable, str(copy / 'tool/check_refusal_code_baseline.py'), '--root', str(copy)]
        result = subprocess.run(command, capture_output=True, text=True, timeout=30)
        output = (result.stdout + result.stderr).strip()
        print(output)
        if result.returncode != 1:
            print(f'CONTROL FAILED: wanted mismatch exit 1, got {result.returncode}')
            return 1
        return 0

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parent.parent)
    parser.add_argument('--self-test', action='store_true', help='exercise set transitions without changing repository files')
    parser.add_argument('--self-test-report', type=Path, help='write the self-test transcript to a report file')
    parser.add_argument('--test-case', choices=('new-produced', 'new-mapped', 'removed-baseline', 'fixed-stale-baseline'), help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.self_test:
        return self_test(args.self_test_report)
    if args.test_case:
        return mutation_case(args.root.resolve(), args.test_case)
    root = args.root.resolve()
    try:
        produced, dynamic_sites, migration_count = migration_sets(root)
        mapped, classified = client_set(root)
    except (OSError, ValueError) as error:
        print(f'REFUSED: {error}')
        return 2
    current = ({('P', code) for code in produced - mapped}
               | {('M', code) for code in mapped - produced})
    baseline_path = root / 'tool/refusal_code_baseline.txt'
    baseline, line_numbers, errors = read_baseline(baseline_path)
    if errors:
        for error in errors:
            print('REFUSED:', error)
        return 2
    baseline_keys = set(baseline)
    new = current - baseline_keys
    stale = baseline_keys - current
    print(f'migrations={migration_count} distinct_static_refusal_codes={len(produced)}')
    print(f'dynamic_or_missing_code_refusal_sites={dynamic_sites} (known blind spot; no codes inferred)')
    print('supported producer form: same jsonb_build_object call has ok=false and literal uppercase code=...')
    print('excluded forms: RAISE EXCEPTION, success=false/reason, computed code expression, and dynamic/missing code')
    print(f'client_error_mappers={len(classified)} distinct_mapped_codes={len(mapped)}')
    print(f'produced_unmapped={len(produced - mapped)} mapped_unproduced={len(mapped - produced)}')
    print('error-map scope: ' + ', '.join(name for _, name, _ in classified))
    for diagnostic in compare_sets(current, baseline_keys, line_numbers):
        print(diagnostic)
    if new or stale:
        print('FAIL: current mismatch membership differs from baseline')
        return 1
    print(f'PASS: exact mismatch membership matches baseline ({len(baseline)} entries)')
    return 0


if __name__ == '__main__':
    sys.exit(main())
