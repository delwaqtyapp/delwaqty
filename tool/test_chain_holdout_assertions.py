#!/usr/bin/env python3
"""Exercise the returns-chain step's held-file assertion registry against a fake holdout.

The step in .github/workflows/returns-gap-chain.yml requires every file it holds out to name an
object it leaves behind. That requirement is only a check if it has been seen to fail, and it is
only the right shape if it names every gap at once rather than the first one it reaches - the
first-only version is how the registry fell a generation behind the holdout.

This extracts the registry and the completeness pass from the workflow itself, so the test cannot
drift from the step it tests, and runs it against holdouts that are complete, one short, and
several short.

Usage: python3 tool/test_chain_holdout_assertions.py
Exit 0 when every case behaves, 1 otherwise.
"""
import os
import re
import subprocess
import sys
import tempfile

WF = '.github/workflows/returns-gap-chain.yml'

HELD = [
    '984_cashier_returns_gap_restore.sql',
    '985_pos_credit_sale.sql',
    '999_zero_value_return_records_the_goods.sql',
    '1000_pos_create_sale_stamps_stock_applied.sql',
    '1001_return_stock_rowcount.sql',
    '1057_merchant_receipts.sql',
    '1242_pos_stock_exact_kinds.sql',
    '1244_pos_stock_drop_product_inventory.sql',
    '1245_pos_void_core_stock_and_deferred.sql',
    '1246_pos_void_restore_ledger.sql',
    '1247_pos_stock_ledger_ownership.sql',
]


def extract(workflow_text):
    """The registry function and the completeness pass, taken out of the step that runs them."""
    start = workflow_text.index('registry_obj() {')
    # back up to the beginning of the line that defines it
    start = workflow_text.rindex('\n', 0, start) + 1
    loop = workflow_text.index('for f in "${REST[@]}"', start)
    block = workflow_text[start:loop]
    return '\n'.join(line[10:] if line.startswith(' ' * 10) else line
                     for line in block.splitlines())


def run_case(script, held, rest=()):
    with tempfile.TemporaryDirectory() as d:
        os.mkdir(os.path.join(d, '.chain-held'))
        for name in held:
            open(os.path.join(d, '.chain-held', name), 'w').close()
        # REST is the derived remainder, which the step builds with mapfile and this harness has
        # to build by hand. It is empty in the holdout-only cases, which is also the shape that
        # proves the guard does not trip over an empty array.
        if rest:
            script = 'REST=(%s)\n' % ' '.join(rest) + script
        p = subprocess.run(['bash', '-c', script], cwd=d, capture_output=True, text=True)
        return p.returncode, p.stdout + p.stderr


def main():
    script = 'set -u\n' + extract(open(WF).read()) + '\n'
    cases = [
        ('complete holdout passes', HELD, (), 0, []),
        ('one held file without an assertion fails and names it',
         HELD + ['1139b_unregistered.sql'], (), 1, ['1139b_unregistered.sql']),
        ('three held files without assertions name all three',
         HELD + ['1139b_unregistered.sql', '1140b_other.sql', '1141b_third.sql'], (), 1,
         ['1139b_unregistered.sql', '1140b_other.sql', '1141b_third.sql']),
        ('an empty registry names every held file',
         ['9000_nothing.sql', '9001_nothing.sql'], (), 1, ['9000_nothing.sql', '9001_nothing.sql']),
        # The derived remainder is not held, so the holdout loop above never looked at it: a file
        # there with no entry reached psql as `select coalesce(::text,'MISSING')` and the step died
        # on a syntax error that named no file. This is that case, and it is the one that happened.
        ('a derived file with no entry names it instead of running SQL',
         HELD, ('1245_unregistered_derived.sql',), 1, ['1245_unregistered_derived.sql']),
        ('a held file and a derived file both without entries name both',
         HELD + ['1140b_other.sql'], ('1245_unregistered_derived.sql',), 1,
         ['1140b_other.sql', '1245_unregistered_derived.sql']),
        ('a registered derived file passes the same guard',
         HELD, ('1243_pos_stock_availability_expiry_and_scope.sql',), 0, []),
    ]
    bad = 0
    for name, held, rest, want_rc, want_named in cases:
        rc, out = run_case(script, held, rest)
        named = [w for w in want_named if w not in out]
        # A refusal has to say what is missing in words, not in SQL: that is the whole finding.
        phrase = want_rc == 0 or 'no registry entry' in out
        ok = rc == want_rc and not named and phrase
        if not phrase:
            print('   refusal did not contain the words "no registry entry"')
        # every listed file must appear, and a case that must name several must name them all
        print('%-58s rc=%d (want %d) %s' % (name, rc, want_rc, 'ok' if ok else 'FAIL'))
        if not ok:
            bad += 1
            if named:
                print('   missing from the message: %s' % ' '.join(named))
            print('   output: %s' % out.strip()[:400])
    print('self-test: %s' % ('ok' if not bad else '%d case(s) failed' % bad))
    return 0 if not bad else 1


if __name__ == '__main__':
    sys.exit(main())
