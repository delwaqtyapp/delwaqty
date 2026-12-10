#!/usr/bin/env python3
"""Every migration number in the tree must be reserved in the ledger.

WHY THIS EXISTS, and it is a collision rather than a principle. On 2026-12-09 two
lanes cut a migration numbered 1286 within six minutes of each other: one opened a
PR at 15:27:11Z, the other wrote a file at 17:29 EET having read the open PR list
and seen nothing. Both lists were snapshots of one moment, and neither lane could
see the other. The applier's identity for a file is its `version`: whichever lands
first writes the 1286 row and the other is refused for good with "already recorded
as 1286 with different text".

`check_migration_numbers.py` cannot catch that. It compares the files in ONE tree,
so a number another branch is about to open is invisible to it, and it says so in
its own docstring. This check closes that window by reading the one thing that is
not a snapshot: the ledger's reservation block, which a lane records before it cuts.

WHAT IT READS. The fenced block under `<!-- RESERVATIONS:` in
`docs/MIGRATION_NUMBERS.md`, one line per number:

    <number> <STATE> <owner> <recorded-at> <source> [(note)]

STATE is RESERVED, MERGED, APPLIED or VACATED. A number in `supabase/migrations/` needs a
RESERVED, MERGED or APPLIED line. VACATED means the number is recorded and not available:
a file carrying it is a collision with the reason the number was vacated.

WHOSE NUMBER IS IT. `--owner <lane>` makes a number RESERVED to a different lane red, which is the
collision that started this: a lane must not cut a file on a number another lane already recorded.
Without --owner the check still finds unreserved numbers, and says so in its first line, because a
check that quietly examines less than it claims is the defect it exists to prevent.

WHAT IT DOES NOT DO. It does not compare two files for the same number - that is
`check_migration_numbers.py`'s job, and running both is the point. It does not
judge whether a reservation was granted correctly; it checks that one exists.

A CHECK THAT CANNOT ANSWER REFUSES. A missing ledger, a missing block or an empty
block exits 2, never 0: a clean result from a check that read nothing is worse than
no check at all.

WHAT IT DOES NOT CHECK, AND SAYS SO. Only numbers at or above the ledger's floor,
which is 1002: this file is titled "from 1002 up" and everything below that predates
the reservation rule. The first line of every run names the floor and how many
numbers in the tree fell below it, because a check that quietly examines less than it
claims is the defect it exists to prevent. Before the floor existed this tool read
all 483 numbers in supabase/migrations and refused 433 of them, every one below 1002,
so it could not pass on this repository at all - a check that cannot pass is not a
strict check, it is an unused one.

Usage:
    python3 tool/check_number_free.py [--root DIR] [--ledger PATH] [--owner LANE]
    python3 tool/check_number_free.py --self-test

Exit codes:
    0  every number in supabase/migrations/ is reserved in the ledger
    1  a number is not reserved, or is reserved to someone else, or is VACATED
    2  the check could not answer: no ledger, no block, or no migrations directory
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile

BLOCK_MARK = '<!-- RESERVATIONS:'
NUM_RE = re.compile(r'^(\d+[a-z]*)_')
# The ledger records four states: RESERVED, MERGED, APPLIED, VACATED. A number that is
# in supabase/migrations/ is available to that tree in the first three - MERGED means it
# reached master and has not been applied yet, which is a real state in this repo (1296
# is merged and production's high-water is 1290). Knowing fewer states than the ledger
# records makes this check report a correct tree as broken.
OK_STATES = ('RESERVED', 'MERGED', 'APPLIED')

# The ledger's own first number, from its title. A number below it predates the
# reservation rule and is not this tool's business; --floor moves it for a corpus
# that starts somewhere else.
LEDGER_FLOOR = 1002


def read_reservations(text):
    """Return {number: (state, owner, at, line)} or None when there is no block."""
    i = text.find(BLOCK_MARK)
    if i < 0:
        return None
    j = text.find('```', i)
    if j < 0:
        return None
    k = text.find('```', j + 3)
    if k < 0:
        return None
    rows = {}
    for line in text[j + 3:k].splitlines():
        line = line.strip()
        if not line or line.startswith('#'):
            continue
        parts = line.split()
        if len(parts) < 4:
            continue
        rows[parts[0]] = (parts[1].upper(), parts[2], parts[3], line)
    return rows


def tree_sha(root):
    """The commit this run read, or '' when root is not a git tree.

    Named in the first line because four times on 2026-12-10 a lane reported what a branch
    contained from a patch's diffstat rather than from the tree. A check that says which tree it
    read can be compared with the tree someone else read.
    """
    try:
        p = subprocess.run(('git', '-C', root, 'rev-parse', 'HEAD'),
                           capture_output=True, text=True)
    except OSError:
        return ''
    return p.stdout.strip() if p.returncode == 0 else ''


def tree_numbers(root):
    """Return {number: [filenames]} for supabase/migrations, or None if absent."""
    d = os.path.join(root, 'supabase', 'migrations')
    if not os.path.isdir(d):
        return None
    out = {}
    for name in sorted(os.listdir(d)):
        if not name.endswith('.sql'):
            continue
        m = NUM_RE.match(name)
        if m:
            # The key is the number, not the spelling of it: 01024 and 1024 are the same
            # migration, and keying on the literal made the checker refuse a file whose number
            # the ledger reserved, while tool/check_migration_numbers.py read the same tree as
            # fine. The letter suffix is kept, because 424a and 424b are different migrations.
            digits = re.match(r'\d+', m.group(1)).group(0)
            key = str(int(digits)) + m.group(1)[len(digits):]
            out.setdefault(key, []).append(name)
    return out


def check(root, ledger_path, owner=None, floor=LEDGER_FLOOR):
    """Return (code, lines). With owner, a number reserved to another lane is red."""
    ledger = ledger_path if os.path.isabs(ledger_path) else os.path.join(root, ledger_path)
    if not os.path.isfile(ledger):
        return 2, ['check_number_free: REFUSED - no ledger at %s, so nothing was checked' % ledger]
    with open(ledger, encoding='utf-8') as fh:
        rows = read_reservations(fh.read())
    if rows is None:
        return 2, ['check_number_free: REFUSED - %s carries no RESERVATIONS block, so nothing was checked' % ledger]
    if not rows:
        return 2, ['check_number_free: REFUSED - the RESERVATIONS block in %s is empty, so nothing was checked' % ledger]
    numbers = tree_numbers(root)
    if numbers is None:
        return 2, ['check_number_free: REFUSED - no supabase/migrations under %s' % root]
    if not numbers:
        # An empty corpus is not a clean corpus. A glob that stops matching - a directory moved, a
        # filename rule changed, a checkout that is not the tree it claims - reads as zero numbers
        # and every one of them is reserved, so the check passes while certifying nothing.
        return 2, ['check_number_free: REFUSED - %s holds no migration files, so an empty corpus is '
                   'not a pass' % os.path.join(root, 'supabase', 'migrations')]

    def ordinal(n):
        return int(re.match(r'\d+', n).group(0))

    below = sorted((n for n in numbers if ordinal(n) < floor), key=lambda n: (ordinal(n), n))
    numbers = {n: v for n, v in numbers.items() if ordinal(n) >= floor}

    out = ['check_number_free: read the tree at %s' % (tree_sha(root) or 'no git tree at %s' % root),
           'check_number_free: %d number(s) at or above the floor %d in supabase/migrations checked against '
           '%d reservation line(s) in %s; %d number(s) below %d not examined%s'
           % (len(numbers), floor, len(rows), ledger_path, len(below), floor,
              '' if owner else '; --owner not given, so a number reserved to ANOTHER lane is not distinguished')]
    if below:
        out.append('check_number_free: not examined, below the ledger floor %d: %s'
                   % (floor, ', '.join(below[:20]) + (' ...' if len(below) > 20 else '')))
    bad = []
    for num in sorted(numbers, key=lambda n: (ordinal(n), n)):
        row = rows.get(num)
        if row is None:
            bad.append('%s (%s): not reserved at all' % (num, ', '.join(numbers[num])))
        elif row[0] not in OK_STATES:
            bad.append('%s (%s): reserved to %s at %s and its state is %s, so it is not available'
                       % (num, ', '.join(numbers[num]), row[1], row[2], row[0]))
        elif row[0] == 'RESERVED' and owner and row[1] != owner:
            bad.append("%s (%s): reserved to %s at %s, not to %s - this file carries another lane's number"
                       % (num, ', '.join(numbers[num]), row[1], row[2], owner))
    if bad:
        out.append('check_number_free: %d number(s) are not reserved for this tree:' % len(bad))
        out.extend('  ' + b for b in bad)
        out.append('check_number_free: reserve the number in the ledger block before cutting the file; '
                   'a number that is not recorded there is not allocated')
        return 1, out
    return 0, out


def _write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as fh:
        fh.write(text)


def self_test():
    cases = []

    def tree(tmp, nums, block=True, block_rows='1 APPLIED keeper 2026-12-09T00:00Z seed'):
        _write(os.path.join(tmp, 'supabase', 'migrations', '%s_x.sql' % nums[0]), '-- x\n')
        for n in nums[1:]:
            _write(os.path.join(tmp, 'supabase', 'migrations', '%s_y.sql' % n), '-- y\n')
        if block:
            _write(os.path.join(tmp, 'docs', 'MIGRATION_NUMBERS.md'),
                   '# ledger\n\n<!-- RESERVATIONS: one line per number -->\n```\n%s\n```\n' % block_rows)

    tmp = tempfile.mkdtemp()
    try:
        # 1. a reserved number, green
        d = os.path.join(tmp, 'a'); tree(d, ['1287'], block_rows='1287 RESERVED keeper 2026-12-09T17:34+02:00 br')
        cases.append(('a reserved number is green', check(d, 'docs/MIGRATION_NUMBERS.md')[0], 0))
        # 2. an applied number, green
        d = os.path.join(tmp, 'b'); tree(d, ['1200'], block_rows='1200 APPLIED keeper 2026-12-09T00:00Z seed')
        cases.append(('an applied number is green', check(d, 'docs/MIGRATION_NUMBERS.md')[0], 0))
        # 2a2. a merged number, green: the ledger records MERGED for a number that reached
        # master and has not been applied yet, and a tree carrying that file is not in error.
        d = os.path.join(tmp, 'b1'); tree(d, ['1320'], block_rows='1320 MERGED keeper 2026-12-10T09:00+02:00 PR-1704')
        cases.append(('a merged number is green', check(d, 'docs/MIGRATION_NUMBERS.md')[0], 0))
        # 2a3. a vacated number, red - the state that means the number is not available
        d = os.path.join(tmp, 'b1v'); tree(d, ['1326'], block_rows='1326 VACATED keeper 2026-12-10T09:00+02:00 ledger-v189')
        cases.append(('a vacated number is red', check(d, 'docs/MIGRATION_NUMBERS.md')[0], 1))
        # 2b. a number reserved to another lane, red when the owner is given
        d = os.path.join(tmp, 'b2'); tree(d, ['1288'], block_rows='1288 RESERVED money-chain-lane 2026-12-09T17:34+02:00 PR-1494')
        cases.append(('a number reserved to another lane is green without --owner', check(d, 'docs/MIGRATION_NUMBERS.md')[0], 0))
        code, lines = check(d, 'docs/MIGRATION_NUMBERS.md', owner='keeper')
        cases.append(('and red with --owner keeper', code, 1))
        cases.append(('and the message names the lane that holds it',
                      any('money-chain-lane' in l and 'another lane' in l for l in lines), True))
        # 2c. my own reservation passes with --owner
        d = os.path.join(tmp, 'b3'); tree(d, ['1287'], block_rows='1287 RESERVED keeper 2026-12-09T17:34+02:00 br')
        cases.append(('my own reservation is green with --owner keeper', check(d, 'docs/MIGRATION_NUMBERS.md', owner='keeper')[0], 0))
        # 3. a number nobody reserved, red
        d = os.path.join(tmp, 'c'); tree(d, ['1290'], block_rows='1287 RESERVED keeper 2026-12-09T17:34+02:00 br')
        code, lines = check(d, 'docs/MIGRATION_NUMBERS.md')
        cases.append(('an unreserved number is red', code, 1))
        cases.append(('and the message names it as unreserved',
                      any('1290' in l and 'not reserved at all' in l for l in lines), True))
        # 4. a number reserved to another lane and vacated, red, naming the owner
        d = os.path.join(tmp, 'd'); tree(d, ['1286'], block_rows='1286 VACATED money-chain-lane 2026-12-09T15:27:11Z PR-1490')
        code, lines = check(d, 'docs/MIGRATION_NUMBERS.md')
        cases.append(('a vacated number is red', code, 1))
        cases.append(('and the message names the owner and the minute',
                      any('money-chain-lane' in l and '15:27:11Z' in l for l in lines), True))
        # 5. no ledger at all, refusal not a pass
        d = os.path.join(tmp, 'e'); tree(d, ['1287'])
        os.remove(os.path.join(d, 'docs', 'MIGRATION_NUMBERS.md'))
        cases.append(('a missing ledger refuses', check(d, 'docs/MIGRATION_NUMBERS.md')[0], 2))
        # 6. a ledger with no block, refusal
        d = os.path.join(tmp, 'f'); tree(d, ['1287'], block=False)
        cases.append(('a ledger with no block refuses', check(d, 'docs/MIGRATION_NUMBERS.md')[0], 2))
        # 6b. a corpus with no migration files at all, refusal not a pass
        d = os.path.join(tmp, 'f2')
        _write(os.path.join(d, 'docs', 'MIGRATION_NUMBERS.md'),
               '# ledger\n\n<!-- RESERVATIONS: one line per number -->\n```\n1287 RESERVED keeper 2026-12-09T17:34+02:00 br\n```\n')
        os.makedirs(os.path.join(d, 'supabase', 'migrations'), exist_ok=True)
        code, lines = check(d, 'docs/MIGRATION_NUMBERS.md')
        cases.append(('an empty corpus refuses', code, 2))
        cases.append(('and the message names the directory it read',
                      any('supabase/migrations' in l and 'empty corpus' in l for l in lines), True))
        # 6c. a leading zero is the same number, not a different one
        d = os.path.join(tmp, 'f3')
        _write(os.path.join(d, 'supabase', 'migrations', '01024_x.sql'), '-- x\n')
        _write(os.path.join(d, 'docs', 'MIGRATION_NUMBERS.md'),
               '# ledger\n\n<!-- RESERVATIONS: one line per number -->\n```\n1024 RESERVED keeper 2026-12-09T00:00Z br\n```\n')
        code, lines = check(d, 'docs/MIGRATION_NUMBERS.md')
        cases.append(('a leading-zero filename is the same number as the ledger row', code, 0))
        # 7. a letter-suffixed number is matched by its letters
        d = os.path.join(tmp, 'g'); tree(d, ['424a'], block_rows='424a RESERVED keeper 2026-12-09T00:00Z br')
        cases.append(('a letter-suffixed number is reserved by its letters', check(d, 'docs/MIGRATION_NUMBERS.md')[0], 0))
        # 8. a number below the ledger floor is not examined, and is named as not examined
        d = os.path.join(tmp, 'h'); tree(d, ['424a'], block_rows='1001 APPLIED keeper 2026-12-09T00:00Z seed')
        code, lines = check(d, 'docs/MIGRATION_NUMBERS.md')
        cases.append(('a number below the floor is green', code, 0))
        cases.append(('and the run says it did not examine it',
                      any('not examined' in l and '424a' in l for l in lines), True))
        # The first line now names the tree sha it read, so the floor is named on line two.
        # Both are the header: what was read and how much of it.
        cases.append(('and the header names the floor', 'floor 1002' in '\n'.join(lines[:2]), True))
        cases.append(('and the header names the tree sha it read',
                      bool(re.search(r'\b[0-9a-f]{40}\b', lines[0])) or 'no git tree' in lines[0], True))
        # 9. a number at the floor, unreserved, is red
        d = os.path.join(tmp, 'i'); tree(d, ['1002'], block_rows='1001 APPLIED keeper 2026-12-09T00:00Z seed')
        code, lines = check(d, 'docs/MIGRATION_NUMBERS.md')
        cases.append(('a number at the floor is red when unreserved', code, 1))
        cases.append(('and the message names it', any('1002' in l and 'not reserved at all' in l for l in lines), True))
        # 10. the floor can be moved, and then the same number is out of scope
        d = os.path.join(tmp, 'j'); tree(d, ['1290'], block_rows='1001 APPLIED keeper 2026-12-09T00:00Z seed')
        cases.append(('a raised floor takes a number out of scope',
                      check(d, 'docs/MIGRATION_NUMBERS.md', floor=1300)[0], 0))
        cases.append(('and it is still red at the default floor',
                      check(d, 'docs/MIGRATION_NUMBERS.md')[0], 1))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    failures = [(n, got, want) for n, got, want in cases if got != want]
    for name, got, want in cases:
        print('  %-58s got %-6r want %r' % (name, got, want))
    if failures:
        print('check_number_free --self-test: %d of %d cases failed' % (len(failures), len(cases)))
        return 1
    print('check_number_free --self-test: %d cases, all as expected' % len(cases))
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default='.')
    ap.add_argument('--ledger', default='docs/MIGRATION_NUMBERS.md')
    ap.add_argument('--owner', default=None,
                    help='this lane name as the ledger records it; makes a number reserved to another lane red')
    ap.add_argument('--floor', type=int, default=LEDGER_FLOOR,
                    help="the ledger's first number; anything below it is not examined and is named in the "
                         "first line (default %d)" % LEDGER_FLOOR)
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    code, lines = check(args.root, args.ledger, owner=args.owner, floor=args.floor)
    for line in lines:
        print(line)
    return code


if __name__ == '__main__':
    sys.exit(main())
