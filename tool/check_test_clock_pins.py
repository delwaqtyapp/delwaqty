#!/usr/bin/env python3
"""Refuse a test file that pins a date or timestamp and also reads a clock.

Why this exists: on 2026-12-08 master went red with no code change anywhere. The
fixture in `supabase/tests/1115_cashier_sync_push_shift_resolution_test.sql`
pinned `v_t0 := '2026-12-01 10:00:00+00'` and opened a shift five hours before it;
the assertion counted shifts older than seven days and required zero. At
2026-12-08 05:00:00 UTC a rolling window crossed that fixture's own row, the count
became one, and the job went red: green at 04:57, red at 05:04. Two lanes spent
the morning reading the shift path because a fixture is a clock.

The rule that came out of it (AGENTS.md R12): pin the window, not the date, and
assert a delta around the operation rather than the state of the world after it.
A delta cannot age. A snapshot can.

What this check can see, and what it cannot. A test file that reads no clock at
all cannot cross anything, so the population that matters is the files that do
both: pin a date and read a clock. That is a small, decidable set, and this check
fails on any file that joins it. The scan is recursive: `supabase/tests/quarantine`
is where a file goes to be forgotten, which makes it the last directory to leave
out of a check, and `supabase/tests/vendor` is a file a lane does not write but is
scanned all the same and named in the baseline. It does not know whether a pinned value is
compared against a clock inside a function the test calls, so a baselined file is
not thereby proved safe - it was read once, and the line says what the pin is for.
The number it prints is the count against the total it scanned.

Usage:
    python3 tool/check_test_clock_pins.py [--root DIR] [--baseline PATH]

Exit codes:
    0  no file outside the baseline pins a date and reads a clock, and every
       baseline line still names a file that does
    1  a file joined the population, a baseline line went stale, or no test file
       was found to scan at all
"""
import argparse
import glob
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASELINE = 'tool/check_test_clock_pins_baseline.txt'

# A clock read. Deliberately not `interval '7 days'` on its own: a fixture that
# subtracts a fixed interval from a fixed timestamp is a clock the same way a
# window is, but it cannot move with the wall clock, so it cannot cross anything
# by itself.
CLOCK = re.compile(
    r"\b(now\s*\(\s*\)|current_date\b|current_timestamp\b|clock_timestamp\s*\(\s*\)"
    r"|statement_timestamp\s*\(\s*\)|localtimestamp\b|transaction_timestamp\s*\(\s*\))",
    re.I)

# A pinned date or timestamp literal: 'YYYY-MM-DD' or 'YYYY-MM-DD HH:MM[:SS]' with
# an optional offset. A time with no date ('10:00') is not matched: on its own it
# cannot cross a day boundary, and the CURRENT_DATE class in R12 is named in the
# rule rather than guessed at here.
PIN = re.compile(
    r"'(\d{4})-(\d{2})-(\d{2})(?:[ T]\d{2}:\d{2}(?::\d{2})?(?:\.\d+)?"
    r"(?:[+-]\d{2}(?::?\d{2})?|Z)?)?'")

# A pinned value written as the value of a window key. This is the same fuse
# reached from the other end: the code lets a caller supply the end of a window
# (`expires_at = p_expires_at`), so a fixture that pins one has chosen the period
# itself, and an assertion that the row is still active then depends on when it
# runs. There is no baseline for this shape: none exists in the tree today, so the
# first one is a failure to fix by computing the value, not a line to add.
WINDOW_KEYS = ('expires_at', 'valid_until', 'confirm_deadline', 'support_until',
               'deadline', 'ends_at', 'end_at', 'expires_on', 'due_at')
# The value is quoted either way on purpose: a SQL column assignment writes it in
# single quotes, and a JSON payload inside a SQL string writes it in double ones.
WINDOW_PIN = re.compile(
    r"[\"']?(?:" + '|'.join(WINDOW_KEYS) + r")[\"']?\s*[,:]\s*[\"']?"
    r"(\d{4})-(\d{2})-(\d{2})(?:[ T]\d{2}:\d{2}(?::\d{2})?(?:\.\d+)?"
    r"(?:[+-]\d{2}(?::?\d{2})?|Z)?)?[\"']?", re.I)


def load_baseline(path):
    """Return {relpath: reason}. A line without a reason is a problem, not a pass."""
    entries = {}
    problems = []
    if not os.path.exists(path):
        return entries, problems
    with open(path, encoding='utf-8') as fh:
        for n, line in enumerate(fh, 1):
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            if '|' not in line:
                problems.append('%s:%d: a baseline line needs <path>|<what the pin is for>'
                                % (os.path.basename(path), n))
                continue
            rel, reason = line.split('|', 1)
            rel, reason = rel.strip(), reason.strip()
            if not reason:
                problems.append('%s:%d: %s has no reason' % (os.path.basename(path), n, rel))
                continue
            entries[rel] = reason
    return entries, problems


def scan(root, baseline_path):
    """Return (scanned, clockless, mixing, problems)."""
    tests_dir = os.path.join(root, 'supabase', 'tests')
    # Recursive on purpose. supabase/tests/quarantine holds a file the runner does
    # not run, which is exactly where a fuse would sit undisturbed, and
    # supabase/tests/vendor holds the pgTAP helper library: neither is a fixture a
    # lane writes, and a check that skips them is counting a population it chose.
    files = sorted(glob.glob(os.path.join(tests_dir, '**', '*.sql'), recursive=True))
    if not files:
        return 0, 0, {}, {}, ['no .sql file was found under %s, so nothing was scanned. '
                              'An empty input is not a pass.' % os.path.relpath(tests_dir, root)]

    baseline, problems = load_baseline(baseline_path)
    clockless = 0
    mixing = {}
    for path in files:
        rel = os.path.relpath(path, root)
        with open(path, encoding='utf-8', errors='replace') as fh:
            text = fh.read()
        has_clock = bool(CLOCK.search(text))
        if not has_clock:
            clockless += 1
            continue
        pins = PIN.findall(text)
        if pins:
            mixing[rel] = sorted({'-'.join(p[:3]) for p in pins})

    window_pins = {}
    for path in files:
        rel = os.path.relpath(path, root)
        with open(path, encoding='utf-8', errors='replace') as fh:
            text = fh.read()
        found = [m.group(0).split(':')[0].strip() for m in WINDOW_PIN.finditer(text)]
        if found:
            window_pins[rel] = found
    for rel in sorted(window_pins):
        problems.append('%s writes a pinned value into a window key (%s). Compute the end from '
                        'now(), so the period is not chosen by the fixture.'
                        % (rel, ', '.join(window_pins[rel][:3])))

    for rel in sorted(mixing):
        if rel not in baseline:
            problems.append('%s pins a date (%s) and reads a clock. Compute the value from '
                            'now(), or assert a delta around the operation, or add a line to '
                            '%s saying what the pin is for.'
                            % (rel, ', '.join(mixing[rel][:3]), os.path.basename(baseline_path)))
    for rel in sorted(baseline):
        if not os.path.exists(os.path.join(root, rel)):
            problems.append('%s is in the baseline and is not in the tree: delete the line'
                            % rel)
        elif rel not in mixing:
            problems.append('%s is in the baseline and no longer pins a date beside a clock: '
                            'delete the line, the list only shrinks' % rel)
    return len(files), clockless, mixing, window_pins, problems


def self_test():
    """Prove the scan fails on the shapes it names, and only on those."""
    failures = []

    def tree(pin, clock):
        """A one-file tree, so each case is scanned on its own."""
        root = tempfile.mkdtemp(prefix='clock-pins-selftest-')
        tests = os.path.join(root, 'supabase', 'tests')
        os.makedirs(tests)
        body = 'select 1;\n'
        if pin:
            body += "select '2026-12-01 10:00:00+00'::timestamptz;\n"
        if clock:
            body += 'select now();\n'
        with open(os.path.join(tests, 'case_test.sql'), 'w', encoding='utf-8') as fh:
            fh.write(body)
        return root, os.path.join(root, 'baseline.txt')

    def baseline_at(path, text):
        with open(path, 'w', encoding='utf-8') as fh:
            fh.write(text)

    cases = [
        ('a file that pins a date and reads a clock', True, True, 1),
        ('a file that pins a date and reads no clock', True, False, 0),
        ('a file that reads a clock and pins nothing', False, True, 0),
        ('a file that does neither', False, False, 0),
    ]
    for label, pin, clock, want in cases:
        root, base = tree(pin, clock)
        baseline_at(base, '')
        _, _, _, _, problems = scan(root, base)
        if len(problems) != want:
            failures.append('%s: expected %d problem(s), got %d: %s'
                            % (label, want, len(problems), '; '.join(problems)[:200] or 'none'))

    # A baselined mixing file passes.
    root, base = tree(True, True)
    baseline_at(base, 'supabase/tests/case_test.sql|the pin is the shift clock under test\n')
    _, _, _, _, problems = scan(root, base)
    if problems:
        failures.append('a baselined mixing file should pass, got: %s' % '; '.join(problems)[:200])

    # A baselined file that stopped mixing fails, so the list only shrinks.
    root, base = tree(True, False)
    baseline_at(base, 'supabase/tests/case_test.sql|this file pins but reads no clock\n')
    _, _, _, _, problems = scan(root, base)
    if not any('no longer pins' in p for p in problems):
        failures.append('a baseline line that stopped mixing should fail, got: %s'
                        % ('; '.join(problems)[:200] or 'nothing'))

    # A baseline line naming a file that is not in the tree fails.
    root, base = tree(True, True)
    baseline_at(base, 'supabase/tests/case_test.sql|the pin under test\n'
                      'supabase/tests/gone_test.sql|not in the tree\n')
    _, _, _, _, problems = scan(root, base)
    if not any('not in the tree' in p for p in problems):
        failures.append('a baseline line naming a file that is not in the tree should fail, '
                        'got: %s' % ('; '.join(problems)[:200] or 'nothing'))

    # A baseline line with no reason is a problem, not a pass.
    root, base = tree(True, True)
    baseline_at(base, 'supabase/tests/case_test.sql|\n')
    _, _, _, _, problems = scan(root, base)
    if not any('no reason' in p for p in problems):
        failures.append('a baseline line with no reason should fail, got: %s'
                        % ('; '.join(problems)[:200] or 'nothing'))

    # A pinned value in a window key fails even with no clock in the file.
    root = tempfile.mkdtemp(prefix='clock-pins-selftest-')
    tests = os.path.join(root, 'supabase', 'tests')
    os.makedirs(tests)
    with open(os.path.join(tests, 'case_test.sql'), 'w', encoding='utf-8') as fh:
        fh.write("select public.offer_create('{\"expires_at\": \"2026-12-01 10:00:00+00\"}'::jsonb);\n")
    base = os.path.join(root, 'baseline.txt')
    open(base, 'w').close()
    _, _, _, wp, problems = scan(root, base)
    if not wp or not any('window key' in p for p in problems):
        failures.append('a pinned window value should fail with no clock in the file, got: %s'
                        % ('; '.join(problems)[:200] or 'nothing'))
    # The same call with a computed end passes.
    with open(os.path.join(tests, 'case_test.sql'), 'w', encoding='utf-8') as fh:
        fh.write("select public.offer_create(jsonb_build_object('expires_at', "
                 "now() + interval '1 day'));\n")
    _, _, _, wp, problems = scan(root, base)
    if wp or problems:
        failures.append('a computed window end should pass, got: %s'
                        % ('; '.join(problems)[:200] or 'a window pin'))

    # An empty input is a refusal, not a pass.
    empty = tempfile.mkdtemp(prefix='clock-pins-empty-')
    _, _, _, _, problems = scan(empty, os.path.join(empty, 'baseline.txt'))
    if not problems:
        failures.append('an empty tree should fail, got a pass')

    if failures:
        for f in failures:
            sys.stderr.write('check_test_clock_pins --self-test: %s\n' % f)
        return 1
    print('check_test_clock_pins --self-test: %d cases, all as expected' % (len(cases) + 7))
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--root', default=None)
    ap.add_argument('--baseline', default=None)
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    root = args.root or ROOT
    baseline = args.baseline or os.path.join(root, BASELINE)
    scanned, clockless, mixing, window_pins, problems = scan(root, baseline)
    for p in problems:
        print('clock_pins: %s' % p)
    entries, _ = load_baseline(baseline)
    print('clock_pins: %d of %d test file(s) pin a date and read a clock; %d are in the '
          'baseline, %d are new; %d read no clock at all and cannot cross anything'
          % (len(mixing), scanned, len(entries), len(set(mixing) - set(entries)), clockless))
    print('clock_pins: %d test file(s) write a pinned value into a window key; that shape has '
          'no baseline, so the count has to stay at zero' % len(window_pins))
    print('clock_pins: this proves the population did not grow. It does not prove the '
          'baselined files are safe: whether a pinned value meets a clock inside the '
          'function a test calls is not something a file can be read for.')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
