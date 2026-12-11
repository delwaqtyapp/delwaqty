#!/usr/bin/env python3
"""Fail when a file names a migration that is not there.

Why this exists: migration numbers are assigned at merge time, so a migration
that is written as 888 can land as 901. The dangerous part is not the file name,
it is the text inside: an error message that says "888: post rate anchor not
found" sends whoever reads it to a file that no longer has that number, and a
comment that names a rollback file by path sends an operator to a path that does
not exist. That is the worst kind of stale text, because it reads as an
instruction.

The rule: inside a watched file, every `NNN:` or `NNN_name` token must name a
migration or a rollback that exists in this repository. A number that names
nothing is a leftover from an earlier numbering, and this check fails on it.

The watch list is explicit rather than the whole tree, because the number
pattern appears legitimately in older files that predate the rule (geo seeds and
their coordinates, for one). Add a file here when its text carries its own
number, and the check keeps it honest from then on.

Usage:
    python3 tool/check_migration_number_refs.py [--self-test] [paths...]
Exit 1 on the first watched file that names a migration which does not exist.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIG = ROOT / 'supabase' / 'migrations'
RB = ROOT / 'supabase' / 'rollback'

# Files whose text carries its own migration number. Discovered rather than
# listed, so a file that is renumbered later is still watched: everything from
# 901 up, plus the older tests this branch edited.
WATCH_MIN = 901
EXTRA = [
    'supabase/tests/595_settlement_fail_loud_test.sql',
    'supabase/tests/596_settlement_fail_loud_rest_test.sql',
    'supabase/tests/604_platform_top_vulns_test.sql',
    'supabase/tests/607_commission_residuals_test.sql',
    'supabase/tests/616_commission_silent_rates_test.sql',
]


def watched():
    out = []
    for d in (MIG, RB, ROOT / 'supabase' / 'tests'):
        for p in sorted(d.glob('*.sql')):
            m = re.match(r'(\d{3})_', p.name)
            if m and int(m.group(1)) >= WATCH_MIN:
                out.append(str(p.relative_to(ROOT)))
    return out + EXTRA

# `888:` in a message, `888_` in a file or stem reference. Not `12:19:44` and not
# a date, because both would need three digits immediately before the separator.
TOKEN = re.compile(r'(?<!\d)(\d{3})(?=[:_])')


def existing_numbers():
    nums = set()
    for d in (MIG, RB):
        for p in d.glob('*.sql'):
            m = re.match(r'(\d{3})_', p.name)
            if m:
                nums.add(m.group(1))
    return nums


def scan(paths):
    have = existing_numbers()
    problems = []
    for rel in paths:
        p = Path(rel)
        if not p.is_absolute():
            p = ROOT / rel
        if not p.exists():
            problems.append(f'{rel}: watched file is missing')
            continue
        text = p.read_text()
        for i, line in enumerate(text.splitlines(), 1):
            for m in TOKEN.finditer(line):
                n = m.group(1)
                if n not in have:
                    problems.append(f'{rel}:{i}: names migration {n}, which does not exist')
    return problems


def self_test():
    """The check has to fail on a planted leftover, or it is a claim, not a check."""
    import tempfile
    tmp = Path(tempfile.mkdtemp())
    f = tmp / 'planted.sql'
    f.write_text("RAISE EXCEPTION '888: post rate anchor not found exactly once';\n"
                 "RAISE EXCEPTION '749: the real one';\n")
    problems = scan([str(f)])
    if not any('888' in p for p in problems):
        print('self-test FAILED: a planted 888 reference was not caught')
        return 1
    if any('749' in p for p in problems):
        print('self-test FAILED: an existing migration number was reported as stale')
        return 1
    print('self-test passed: a planted stale number is caught, a real one is not')
    return 0


def main(argv):
    if '--self-test' in argv:
        return self_test()
    paths = [a for a in argv[1:] if not a.startswith('-')] or watched()
    problems = scan(paths)
    if problems:
        for p in problems:
            print(p)
        print(f'\n{len(problems)} stale migration reference(s)')
        return 1
    print(f'{len(paths)} file(s): every migration number they name exists')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
