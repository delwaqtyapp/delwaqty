#!/usr/bin/env python3
"""Exercise the returns-chain step's held-file assertion gate against a fake holdout and a fake psql.

The step in .github/workflows/returns-gap-chain.yml requires every file it holds out to name an
object it leaves behind, and to assert that object in the database. Three things had to be true for
that to be a check at all, and none of them was:

  * the list it asserted had to be the list it applied. It was not: the five roots were applied by
    a hardcoded loop and the assertion loop iterated the derived remainder only, so a run printed
    one object assertion while applying six files.
  * the completeness pass had to fail when it examined nothing. It could not: it read
    `ls .chain-held` after the restore step had already moved every held file out of that
    directory, so it compared zero against zero and passed.
  * the list and the derivation must not be the same list. They are: HELD_ALL is built from the
    derivation and the gate re-runs the derivation to compare against it, which can only pass. The
    five roots are therefore checked separately, against the fixed list the step builds and
    validates before it, so a derivation that returned a subset is named rather than trusted.

This test extracts the gate from the workflow itself - so it cannot drift from the step it tests -
and runs it against a stub psql and a stub derivation. It proves the gate fails on an empty list,
fails when one file is dropped between apply and assert, fails when a root is missing from the
derivation, fails when the derivation itself is empty, fails when a held file has no registry
entry, and fails when the database does not satisfy an entry. Then it proves the real six pass.

It also accounts for the registry rows themselves: every row must belong to a file the derivation
actually holds, or be declared anticipated here with the reason. A row nobody can reach is a check
that cannot fail, and it reads as coverage in a review.

Usage: python3 tool/test_chain_holdout_assertions.py
Exit 0 when every case behaves, 1 otherwise.
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

WF = Path('.github/workflows/returns-gap-chain.yml')
DERIVE = ['python3', 'tool/derive_chain_holdout.py', '--allow-absent-roots', '--paths-only']

FENCE_START = '# --- held-file assertion gate: extracted and run by tool/test_chain_holdout_assertions.py ---'
FENCE_END = '# --- end held-file assertion gate ---'

HELD = [
    'supabase/migrations/984_cashier_returns_gap_restore.sql',
    'supabase/migrations/985_pos_credit_sale.sql',
    'supabase/migrations/999_zero_value_return_records_the_goods.sql',
    'supabase/migrations/1000_pos_create_sale_stamps_stock_applied.sql',
    'supabase/migrations/1001_return_stock_rowcount.sql',
    'supabase/migrations/1057_merchant_receipts.sql',
]

# Registry rows for files that are not on this ref yet. Each one has to say why it is reachable
# later, or it is a row nobody can reach and should be removed.
ANTICIPATED = {
    '1134_pos_stock_exact_kinds.sql':
        'pos_stock series: 1134 requires 985 1001 1131 1132, so it joins the holdout when the series lands',
    '1136_pos_stock_drop_product_inventory.sql':
        'pos_stock series: 1136 requires 1131 1133 1134, so it joins the holdout when the series lands',
    '1137_pos_void_core_stock_and_deferred.sql':
        'pos_stock series: 1137 requires 985 1131 1134, so it joins the holdout when the series lands',
    '1138_pos_void_restore_ledger.sql':
        'pos_stock series: 1138 requires 985 1137, so it joins the holdout when the series lands',
    '1139_pos_stock_ledger_ownership.sql':
        'pos_stock series: 1139 requires 1001 1131 1134, so it joins the holdout when the series lands',
}


def extract(text):
    """The gate, exactly as the step runs it, dedented out of the YAML block."""
    start = text.index(FENCE_START)
    end = text.index(FENCE_END)
    block = text[start:end]
    return '\n'.join(line[10:] if line.startswith(' ' * 10) else line for line in block.splitlines())


def registry_rows(text):
    """{basename: expression} from the case block, read from the workflow itself."""
    gate = extract(text)
    # A row may carry comment lines between its label and its expression; four of them do.
    return dict(re.findall(r'^ +(\S+\.sql)\)\n(?:\s*#[^\n]*\n)*\s+echo "(.*)" ;;$', gate, re.M))


def stub_psql(directory):
    path = Path(directory) / 'psql'
    path.write_text('''#!/bin/sh
for a in "$@"; do sql="$a"; done
case "${STUB_PSQL_MODE:-all_ok}" in
  all_ok) echo "ok" ;;
  empty) : ;;
  missing_one)
    case "$sql" in *merchant_receipts*) echo "MISSING" ;; *) echo "ok" ;; esac ;;
  *) echo "ok" ;;
esac
''')
    path.chmod(0o755)
    return str(path)


def run_case(script, asserted, derived, mode='all_ok'):
    with tempfile.TemporaryDirectory() as d:
        stub_psql(d)
        listing = Path(d) / 'derived.txt'
        listing.write_text('\n'.join(derived) + ('\n' if derived else ''))
        env = dict(os.environ)
        env['PATH'] = d + os.pathsep + env['PATH']
        env['DB'] = 'stub'
        env['STUB_PSQL_MODE'] = mode
        call = '%s\nDERIVE_CMD=(cat %s)\nassert_held_objects %s\n' % (script, listing, ' '.join(asserted))
        p = subprocess.run(['bash', '-c', call], cwd=d, env=env, capture_output=True, text=True)
        return p.returncode, p.stdout + p.stderr


def closure():
    """The files the derivation holds on this tree, as basenames."""
    p = subprocess.run(DERIVE, capture_output=True, text=True)
    if p.returncode != 0:
        return None, p.stderr.strip()[:200]
    return {os.path.basename(l) for l in p.stdout.splitlines() if l.endswith('.sql')}, None


def main():
    text = WF.read_text()
    gate = extract(text)
    script = 'set -u\n' + gate

    source_problems = []
    if '.chain-held' in gate:
        source_problems.append('the gate reads .chain-held, which the restore step has already emptied')
    if 'assert_held_objects "${HELD_ALL[@]}"' not in text:
        source_problems.append('the step never calls assert_held_objects with the derived list')
    if 'HELD_ALL' not in text:
        source_problems.append('the step has no single held list; the apply and assert loops can drift')
    if 'eval ' in gate:
        source_problems.append('the gate eval-s a command string instead of running an argv array')

    rows = registry_rows(text)
    held_now, err = closure()
    reachable = anticipated = 0
    if held_now is None:
        source_problems.append('the derivation did not run here: %s' % err)
    else:
        for name in rows:
            if name in held_now:
                reachable += 1
            elif name in ANTICIPATED:
                anticipated += 1
            else:
                source_problems.append(
                    'registry row %s is not in the derivation and is not declared anticipated - '
                    'a row nobody can reach reads as coverage and checks nothing' % name)
        if len(rows) != reachable + anticipated:
            source_problems.append('registry row accounting does not add up: %d rows, %d reachable, %d anticipated'
                                   % (len(rows), reachable, anticipated))

    cases = [
        ('the real six, asserted and derived, pass',
         HELD, HELD, 'all_ok', 0, ['asserted 6 of 6 derived held file(s)']),
        ('one file dropped between apply and assert fails and names it',
         HELD[:5], HELD, 'all_ok', 1, ['1057_merchant_receipts.sql', 'derived but never asserted']),
        ('a derivation that omits a root fails and names the root',
         [h for h in HELD if not h.startswith('supabase/migrations/985_')],
         [h for h in HELD if not h.startswith('supabase/migrations/985_')], 'all_ok', 1,
         ['does not include the root', '985']),
        ('an empty asserted list fails rather than comparing zero to zero',
         [], HELD, 'all_ok', 1, ['derived but never asserted']),
        ('an empty derivation fails rather than asserting nothing',
         [], [], 'all_ok', 1, ['named no held file']),
        ('a held file with no registry entry fails and names it',
         HELD + ['supabase/migrations/1140b_unregistered.sql'],
         HELD + ['supabase/migrations/1140b_unregistered.sql'], 'all_ok', 1,
         ['1140b_unregistered.sql', 'no object assertion']),
        ('an unsatisfied object fails rather than passing on an empty result',
         HELD, HELD, 'missing_one', 1, ['merchant_receipts', 'is not satisfied']),
        ('an empty query result fails rather than reading as satisfied',
         HELD, HELD, 'empty', 1, ['is not satisfied']),
    ]

    bad = 0
    for problem in source_problems:
        bad += 1
        print('FAIL source: %s' % problem)
    for name, asserted, derived, mode, want_rc, want_text in cases:
        rc, out = run_case(script, asserted, derived, mode)
        missing = [w for w in want_text if w not in out]
        ok = rc == want_rc and not missing
        print('%-64s rc=%d (want %d) %s' % (name, rc, want_rc, 'ok' if ok else 'FAIL'))
        if not ok:
            bad += 1
            if missing:
                print('   not in the output: %s' % ' | '.join(missing))
            print('   output: %s' % out.strip()[:600])
    if held_now is not None:
        print('registry: %d row(s), %d in the derivation, %d declared anticipated'
              % (len(rows), reachable, anticipated))
    print('self-test: %s' % ('ok' if not bad else '%d case(s) failed' % bad))
    return 0 if not bad else 1


if __name__ == '__main__':
    sys.exit(main())
