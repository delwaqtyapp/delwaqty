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
and runs it against a stub psql and a stub derivation. What it proves is the list of cases in this
file, each with the name it prints on every run; there is no prose list here to fall out of step
with them, because a hand-kept list of what a suite proves is the same defect as a hand-kept list
of what the gate applies.

It also accounts for the registry rows themselves: every row must belong to a file the derivation
actually holds. A row nobody can reach is a check that cannot fail, and it reads as coverage in a
review, so it fails this test instead. The parse is exhaustive for the same reason: an entry bash
accepts and this check cannot read comes back as a problem naming the entry, never as a row that
quietly stops existing.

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

# Registry rows are read from the gate itself. A row is not declared anywhere else: a file that is
# held and has no row fails the gate, and a row for a file the derivation does not hold fails this
# check, so the two lists cannot drift apart by a generation the way they did once.


def extract(text):
    """The gate, exactly as the step runs it, dedented out of the YAML block."""
    start = text.index(FENCE_START)
    end = text.index(FENCE_END)
    block = text[start:end]
    return '\n'.join(line[10:] if line.startswith(' ' * 10) else line for line in block.splitlines())


def registry_rows(text):
    """({basename: expression}, [entries this check cannot read]) from the case block.

    The block is split on `;;`, the shell's own entry separator, so an entry cannot leave the
    accounting by being reformatted: an entry that does not yield one label and one echo comes
    back as a problem naming it, and main() fails on that. The earlier version matched a label on
    its own line followed by its echo on the next, which meant that joining those two lines - valid
    bash, and the gate still worked - dropped the row from this count and from the derivation
    comparison at the same time, so the accounting agreed with itself while a row had gone.
    """
    gate = extract(text)
    start = gate.index('case "$1" in') + len('case "$1" in')
    body = gate[start:gate.index('esac', start)]
    rows = {}
    problems = []
    for raw in body.split(';;'):
        entry = '\n'.join(l for l in raw.splitlines() if not l.strip().startswith('#'))
        if not entry.strip():
            continue
        if entry.strip().startswith('*)'):
            continue  # the default arm returns nothing on purpose; it is not a row
        label = re.search(r'(\S+\.sql)\)', entry)
        echo = re.search(r'echo\s+(?:"(.*)"|\'(.*)\')', entry)
        if not label or not echo:
            problems.append(' '.join(entry.split())[:80])
            continue
        rows[label.group(1)] = echo.group(1) if echo.group(1) is not None else echo.group(2)
    return rows, problems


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


def accounting(text):
    """Every problem this check finds in `text`, the gate source, with what it read.

    Takes the text instead of reading the workflow, so a case can hand it a registry block that
    bash accepts and the parser cannot read and watch the check fail naming that entry. The run
    against the real file proves the code path; only a case against synthetic input pins it, and
    an unreadable entry is exactly the input the real file never contains.
    """
    gate = extract(text)
    problems = []
    if '.chain-held' in gate:
        problems.append('the gate reads .chain-held, which the restore step has already emptied')
    if 'assert_held_objects "${HELD_ALL[@]}"' not in text:
        problems.append('the step never calls assert_held_objects with the derived list')
    if 'HELD_ALL' not in text:
        problems.append('the step has no single held list; the apply and assert loops can drift')
    if 'eval ' in gate:
        problems.append('the gate eval-s a command string instead of running an argv array')

    rows, unreadable = registry_rows(text)
    for entry in unreadable:
        problems.append(
            'registry_obj() has an entry this check cannot read, so a row can leave the accounting '
            'while both sides lose it: %s' % entry)
    held_now, err = closure()
    reachable = 0
    if held_now is None:
        problems.append('the derivation did not run here: %s' % err)
    else:
        for name in rows:
            if name in held_now:
                reachable += 1
            else:
                problems.append(
                    'registry row %s is not in the derivation - a row nobody can reach reads as '
                    'coverage and checks nothing' % name)
        if len(rows) != reachable:
            problems.append('registry row accounting does not add up: %d rows, %d reachable'
                            % (len(rows), reachable))
    return problems, rows, reachable, held_now


def main():
    text = WF.read_text()
    gate = extract(text)
    script = 'set -u\n' + gate

    source_problems, rows, reachable, held_now = accounting(text)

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
        # Two, not one: the gate accumulates the missing names and reports them together, and a
        # version that echoed the first and returned is how the registry fell a generation behind
        # the holdout. One file cannot tell accumulate-and-continue from echo-the-first-then-stop.
        ('two unregistered files are both named, not only the first',
         HELD + ['supabase/migrations/1140b_unregistered.sql',
                 'supabase/migrations/1140c_unregistered.sql'],
         HELD + ['supabase/migrations/1140b_unregistered.sql',
                 'supabase/migrations/1140c_unregistered.sql'], 'all_ok', 1,
         ['1140b_unregistered.sql', '1140c_unregistered.sql', 'no object assertion']),
        ('an unsatisfied object fails rather than passing on an empty result',
         HELD, HELD, 'missing_one', 1, ['merchant_receipts', 'is not satisfied']),
        ('an empty query result fails rather than reading as satisfied',
         HELD, HELD, 'empty', 1, ['is not satisfied']),
    ]

    bad = 0
    for problem in source_problems:
        bad += 1
        print('FAIL source: %s' % problem)
    # The fail-closed path, pinned. The run against the real file proved the code path works; this
    # case is what stops the path from disappearing, and it feeds the accounting synthetic text
    # because the checked-in case block is readable by definition, so the real file can never
    # exercise it. Naming the entry is the assertion, not merely getting a non-empty problem list:
    # a problem list nobody reads is the same as no problem list.
    SYNTHETIC = '\n'.join([
        FENCE_START,
        '  registry_obj() {',
        '    case "$1" in',
        '      984_readable.sql)',
        '        echo "to_regclass(\'public.pos_returns\')" ;;',
        '      985_unreadable.sql)',
        '        obj="x"; echo $obj ;;',
        '    esac',
        '  }',
        FENCE_END,
    ])
    synth_problems, synth_rows, _reach, _held = accounting(SYNTHETIC)
    named = [p for p in synth_problems if 'cannot read' in p and '985_unreadable.sql' in p]
    synth_ok = len(synth_rows) == 1 and bool(named)
    print('%-64s %s' % ('an entry the check cannot read fails and names it',
                        'ok' if synth_ok else 'FAIL'))
    if not synth_ok:
        bad += 1
        print('   rows read: %r' % list(synth_rows))
        print('   problems: %s' % ' | '.join(synth_problems)[:600])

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
        print('registry: %d row(s), %d in the derivation' % (len(rows), reachable))
    print('self-test: %s' % ('ok' if not bad else '%d case(s) failed' % bad))
    return 0 if not bad else 1


if __name__ == '__main__':
    sys.exit(main())
