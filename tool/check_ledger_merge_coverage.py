#!/usr/bin/env python3
"""Every migration number the tree GAINED in a range must carry a ledger row - with no floor.

WHY THIS EXISTS, and it is a defect this repository collected the same night the floor was
written. `tool/check_number_free.py` answers one question: is every number at or above the
ledger's floor 1002 recorded in the reservation block. That is the band where numbers are
allocated, and it is the right band for that question.

It is not a statement that nothing moves below the floor, and on 2026-12-10 the tree showed
the difference: 58 distinct numbers below 1002 were added to supabase/migrations in the
previous five days - 999, 1000 and 1001 among them - and the guard cannot see any of them.
The same night the guard went red for 1293, which was ABOVE the floor and still had no row.
So the floor was not what was wrong; the question was. A reservation scan asks "is this
number reserved", and a merge that lands with no row is invisible to it unless the number
happens to sit in the band.

This check asks the question a floor cannot fool: which numbers did the tree gain in this
range, and does the ledger carry a row for each one. History is the input, not a snapshot,
so a number that arrives at 999 is examined exactly as one that arrives at 1346.

WHAT IT READS. The commits in the range (`git log base..head`, or `git log --since`), added and
renamed files only, intersected with the files present at the head. It walks history rather than
diffing two trees, because a tree diff cannot see a file that was added and then removed inside
the range and would report the range as smaller than it was. A number that is gone from the head
is not counted, and the first line says how many of those there were, so the exclusion is
visible rather than silent.

TWO BLOCKS, TWO JOBS. The RESERVATIONS block is the register: numbers from the floor up,
reserved before a file is cut. The CATCH-UP block, added at v200, is history: migrations that
landed with no row, recorded after the fact because they happened. Keeping them apart is the
point. Folding the history into the register would turn a reservation register into a history
file and break the one thing the floor means, and narrowing this check until it went green
would have made it green by looking at less. So the register keeps its floor, the catch-up
block carries what landed below it, and this check reads both. The first line of every run
says how many rows it read from each, because a check that quietly reads less than it claims
is the defect it exists to prevent.

A ROW IS A ROW IN ANY STATE. RESERVED, MERGED and APPLIED all mean the ledger knows the
number. VACATED means the number was given up and is not available, so a file carrying it in
this range is a collision and is red - the same reading check_number_free uses.

FAIL CLOSED, because every checker failure collected tonight was a checker that reported
success on input it could not read:
  - a `.sql` file added in the range whose name carries no number is an ERROR, not a skip
  - a ledger that is missing, carries no RESERVATIONS block, or carries an empty one, exits 2
  - a base ref that does not resolve, a tree that is not a git repository, or a shallow clone
    (whose history is truncated, so the range cannot be read) exits 2
  - neither --base-ref nor --since exits 2: a check with no range would examine nothing and
    report it as clean
  - an empty range exits 0 but says in its first line that it examined no numbers, so a green
    from reading nothing is visible as exactly that

WHAT IT DOES NOT DO. It does not judge whether a row is correct, whether the number went to
the right lane, or whether two files carry one number; check_number_free and
check_migration_numbers do those. It does not look at numbers that were already in the tree
before the range: the whole corpus without a range is 433 unreserved historical numbers, and
that is a fact about 2025, not a finding about a merge.

The RESERVATIONS parser is deliberately a local copy rather than an import from
check_number_free.py. That file belongs to the CI lane, and a check whose verdict changes when
somebody else edits a neighbour is a check nobody can reason about.

Usage:
    python3 tool/check_ledger_merge_coverage.py --since 2026-12-05
    python3 tool/check_ledger_merge_coverage.py --base-ref origin/master
    python3 tool/check_ledger_merge_coverage.py --self-test

Exit codes:
    0  every number added in the range carries a ledger row
    1  a number added in the range has no row, is VACATED, or a filename could not be read
    2  the check could not answer: no ledger, no block, no range, no git, or a shallow clone
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile

BLOCK_MARK = '<!-- RESERVATIONS:'
CATCHUP_MARK = '<!-- CATCH-UP:'
NUM_RE = re.compile(r'^(\d+[a-z]*)_')
MIGRATIONS = 'supabase/migrations'
OK_STATES = ('RESERVED', 'MERGED', 'APPLIED')
PREFIX = 'check_ledger_merge_coverage:'
# A row whose source is one of these names a pull request, not a branch: there is no branch to
# compare, and a reservation recorded against a pull request cannot be tied to the ref that carries
# the file. Kept as a shape rather than a list because the ledger spells it PR-1494, PR1494 and #1494.
PR_SOURCE_RE = re.compile(r'^(PR-?\d+|#\d+)$', re.I)


def read_block(text, mark):
    """Return {number: (state, owner, at, line)} for one fenced block, or None when absent."""
    i = text.find(mark)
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
        rows[parts[0]] = (parts[1].upper(), parts[2], parts[3], line,
                          parts[4] if len(parts) > 4 else '')
    return rows


def number_key(name):
    """The number a migration filename carries, normalised, or None.

    01024 and 1024 are one migration; 424a and 424b are two. Same rule as
    check_number_free.tree_numbers, so the two checks agree on what a number is.
    """
    m = NUM_RE.match(name)
    if not m:
        return None
    digits = re.match(r'\d+', m.group(1)).group(0)
    return str(int(digits)) + m.group(1)[len(digits):]


def git(root, *args):
    p = subprocess.run(('git',) + args, cwd=root, capture_output=True, text=True)
    return p.returncode, p.stdout, p.stderr.strip()


def is_shallow(root):
    """True, False, or None when git cannot say. A shallow clone's range is a lie."""
    rc, out, _ = git(root, 'rev-parse', '--is-shallow-repository')
    if rc == 0:
        return out.strip() == 'true'
    rc2, _, _ = git(root, 'rev-parse', '--git-dir')
    if rc2 != 0:
        return None
    for cand in (os.path.join(root, '.git', 'shallow'),):
        if os.path.exists(cand):
            return True
    return False


def added_paths(root, head, base_ref=None, since=None):
    """Paths added or renamed into supabase/migrations in the range. (paths, err)."""
    if base_ref:
        rc, out, err = git(root, 'log', '--diff-filter=AR', '-M', '--name-status', '--format=',
                           '%s..%s' % (base_ref, head), '--', MIGRATIONS)
    else:
        rc, out, err = git(root, 'log', '--since=' + since, '--diff-filter=AR', '-M',
                           '--name-status', '--format=', head, '--', MIGRATIONS)
    if rc != 0:
        return None, err or 'git exited %d' % rc
    paths = set()
    for line in out.splitlines():
        if '\t' not in line:
            continue
        parts = line.split('\t')
        if parts[0] in ('A', 'R') or parts[0].startswith(('A0', 'R0', 'R1')):
            paths.add(parts[-1])
        elif parts[0][:1] in ('A', 'R'):
            paths.add(parts[-1])
    return paths, None


def check(root, ledger_path, base_ref=None, since=None, head='HEAD', head_ref=None):
    """Return (code, lines)."""
    if not base_ref and not since:
        return 2, ['%s REFUSED - neither --base-ref nor --since was given, so there is no range '
                   'and a check with no range would examine nothing and call it clean' % PREFIX]
    # (the ledger is read further down, after the range is known to be readable)
    rc, _, _ = git(root, 'rev-parse', '--git-dir')
    if rc != 0:
        return 2, ['%s REFUSED - %s is not a git repository, so history cannot be read' % (PREFIX, root)]
    shallow = is_shallow(root)
    if shallow is None:
        return 2, ['%s REFUSED - could not tell whether %s is a shallow clone, so the range cannot '
                   'be trusted' % (PREFIX, root)]
    if shallow:
        return 2, ['%s REFUSED - %s is a shallow clone, so the history behind the range is not there '
                   'and any answer would be about a truncated log; check out with full history '
                   '(actions/checkout fetch-depth: 0)' % (PREFIX, root)]
    rc, out, err = git(root, 'rev-parse', '--verify', '--quiet', head + '^{commit}')
    if rc != 0:
        return 2, ['%s REFUSED - head %s does not resolve to a commit (%s)' % (PREFIX, head, err or 'no such ref')]
    head_sha = out.strip()
    if base_ref:
        rc, out, err = git(root, 'rev-parse', '--verify', '--quiet', base_ref + '^{commit}')
        if rc != 0:
            return 2, ['%s REFUSED - base %s does not resolve to a commit (%s), so the range is unknown'
                       % (PREFIX, base_ref, err or 'no such ref')]

    ledger = ledger_path if os.path.isabs(ledger_path) else os.path.join(root, ledger_path)
    if not os.path.isfile(ledger):
        return 2, ['%s REFUSED - no ledger at %s, so nothing was checked' % (PREFIX, ledger)]
    with open(ledger, encoding='utf-8') as fh:
        ledger_text = fh.read()
    rows = read_block(ledger_text, BLOCK_MARK)
    if rows is None:
        return 2, ['%s REFUSED - %s carries no RESERVATIONS block, so nothing was checked' % (PREFIX, ledger)]
    if not rows:
        return 2, ['%s REFUSED - the RESERVATIONS block in %s is empty, so nothing was checked'
                   % (PREFIX, ledger)]
    catchup = read_block(ledger_text, CATCHUP_MARK)
    if catchup is None and CATCHUP_MARK in ledger_text:
        return 2, ['%s REFUSED - %s names the CATCH-UP block but its fence is not closed, so the block '
                   'was not read' % (PREFIX, ledger)]
    catchup = catchup or {}
    n_register, n_catchup = len(rows), len(catchup)
    # A register row wins over a catch-up row for the same number: the register is the claim, the
    # catch-up block is the record of a merge that happened without one.
    for num, row in catchup.items():
        rows.setdefault(num, row)

    paths, err = added_paths(root, head_sha, base_ref=base_ref, since=since)
    if paths is None:
        return 2, ['%s REFUSED - git could not produce the range: %s' % (PREFIX, err)]
    rc, out, err = git(root, 'ls-tree', '-r', '--name-only', head_sha, '--', MIGRATIONS)
    if rc != 0:
        return 2, ['%s REFUSED - could not list %s at %s: %s' % (PREFIX, MIGRATIONS, head_sha[:9], err)]
    present = set(l for l in out.splitlines() if l.strip())

    range_desc = ('%s..%s' % (base_ref, head_sha[:9])) if base_ref else ('since %s at %s' % (since, head_sha[:9]))
    sql_added = sorted(p for p in paths if p.endswith('.sql'))
    other_added = sorted(p for p in paths if not p.endswith('.sql'))
    gone = [p for p in sql_added if p not in present]
    sql_added = [p for p in sql_added if p in present]

    unreadable = []
    numbers = {}
    for path in sql_added:
        name = os.path.basename(path)
        key = number_key(name)
        if key is None:
            unreadable.append(path)
            continue
        numbers.setdefault(key, []).append(name)

    out_lines = ['%s read the tree at %s (head %s)'
                 % (PREFIX, head_sha, head)]
    out_lines.append('%s %d number(s) added to %s in %s checked against %d reservation row(s) and %d '
                 'catch-up row(s) in %s%s'
                 % (PREFIX, len(numbers), MIGRATIONS, range_desc, n_register, n_catchup, ledger_path,
                    '' if head_ref else '; --head-ref not given, so a number reserved to ANOTHER BRANCH '
                                        'is not distinguished'))
    out_lines.append('%s read: %d migration file(s) added and present at the head; %d added and since '
                     'removed (not counted); %d non-.sql file(s) added and not migration numbers%s'
                     % (PREFIX, len(sql_added), len(gone), len(other_added),
                        (': ' + ', '.join(os.path.basename(p) for p in other_added[:10])
                         + (' ...' if len(other_added) > 10 else '')) if other_added else ''))
    if not sql_added and not unreadable:
        out_lines.append('%s nothing to examine: the range added no migration file, so this is a green '
                         'from an empty range and not evidence that the ledger is up to date' % PREFIX)

    bad = []
    for path in unreadable:
        bad.append('%s: no number could be read from the filename, and an unreadable name is an error '
                   'rather than a skip' % path)
    for num in sorted(numbers, key=lambda n: (int(re.match(r'\d+', n).group(0)), n)):
        row = rows.get(num)
        if row is None:
            bad.append('%s (%s): added in the range and the ledger carries no row for it'
                       % (num, ', '.join(numbers[num])))
        elif row[0] not in OK_STATES:
            bad.append('%s (%s): the ledger records it as %s at %s, so a file carrying it is a collision'
                       % (num, ', '.join(numbers[num]), row[0], row[2]))
        elif row[0] == 'RESERVED' and head_ref:
            # WHOSE BRANCH IS IT. --owner in check_number_free needs a lane name, and a lane name is
            # not on the branch: the branches in flight are db/, lane/, captain/, muse/, ci/ and fix/,
            # and a prefix-to-lane table would be a second registry that drifts like the first. The
            # ledger row already records a source, so the comparison is against a recorded fact.
            src = (row[4] if len(row) > 4 else '').strip()
            norm = src[7:] if src.startswith('origin/') else src
            href = head_ref[7:] if head_ref.startswith('origin/') else head_ref
            if not norm:
                bad.append('%s (%s): reserved to %s at %s and its row records no branch and no pull '
                           'request, so the branch holding this number cannot be compared with this '
                           "pull request's head %s"
                           % (num, ', '.join(numbers[num]), row[1], row[2], href))
            elif PR_SOURCE_RE.match(norm):
                bad.append('%s (%s): reserved to %s at %s, and its row names a pull request (%s), not a '
                           'branch, so the branch that holds this number cannot be compared with this '
                           "pull request's head %s"
                           % (num, ', '.join(numbers[num]), row[1], row[2], norm, href))
            elif '/' in norm and norm != href:
                # The row's source as it is recorded, not as it was normalised: a message that
                # rewrites the fact it is complaining about is one the reader has to re-derive.
                bad.append("%s (%s): reserved to %s at %s, and its row names %s, not this pull request's "
                           'head %s - a number reserved to another branch is not free on this one'
                           % (num, ', '.join(numbers[num]), row[1], row[2], src, head_ref))
            elif '/' not in norm:
                bad.append('%s (%s): reserved to %s at %s, and its row names %s, which is neither a branch '
                           "nor a pull request, so it cannot be compared with this pull request's head %s"
                           % (num, ', '.join(numbers[num]), row[1], row[2], norm, href))
    if bad:
        out_lines.append('%s %d problem(s) in the range:' % (PREFIX, len(bad)))
        out_lines.extend('  ' + b for b in bad)
        out_lines.append('%s record the number in the ledger block in the same commit that adds the '
                         'file; the row is what makes a merge visible to every later check' % PREFIX)
        return 1, out_lines
    return 0, out_lines


def _write(path, text):
    d = os.path.dirname(path)
    if d:
        os.makedirs(d, exist_ok=True)
    with open(path, 'w', encoding='utf-8') as fh:
        fh.write(text)


def _run(root, *args):
    p = subprocess.run(('git',) + args, cwd=root, capture_output=True, text=True)
    if p.returncode != 0:
        raise RuntimeError('git %s failed in %s: %s' % (' '.join(args), root, p.stderr.strip()))
    return p.stdout.strip()


def _repo(tmp, name, base_files, add_files, rows='1200 APPLIED keeper 2026-12-09T00:00Z seed',
          block=True, ledger=True, delete_after=None, move_from=None, catchup_rows=None,
          catchup_open_fence=False):
    """A real repository: base commit, then one commit that adds add_files.

    Returns (root, base_sha). Nothing here fakes git - every case below is a real log,
    because the whole point of this check is reading history rather than a snapshot.
    """
    root = os.path.join(tmp, name)
    os.makedirs(root, exist_ok=True)
    _run(root, 'init', '-q')
    _run(root, 'config', 'user.email', 'keeper@example.invalid')
    _run(root, 'config', 'user.name', 'keeper')
    for rel, text in base_files.items():
        _write(os.path.join(root, rel), text)
    if not base_files:
        _write(os.path.join(root, 'README.md'), 'base\n')
    _run(root, 'add', '-A')
    _run(root, 'commit', '-q', '-m', 'base')
    base = _run(root, 'rev-parse', 'HEAD')
    if move_from:
        for rel in move_from:
            os.makedirs(os.path.join(root, MIGRATIONS), exist_ok=True)
            _run(root, 'mv', rel, MIGRATIONS + '/' + os.path.basename(rel))
    for rel, text in add_files.items():
        _write(os.path.join(root, rel), text)
    if add_files or move_from:
        _run(root, 'add', '-A')
        _run(root, 'commit', '-q', '-m', 'add')
    if delete_after:
        for rel in delete_after:
            os.remove(os.path.join(root, rel))
        _run(root, 'add', '-A')
        _run(root, 'commit', '-q', '-m', 'drop')
    if ledger:
        if block:
            _write(os.path.join(root, 'docs', 'MIGRATION_NUMBERS.md'),
                   '# ledger\n\n<!-- RESERVATIONS: one line per number -->\n```\n%s\n```\n' % rows)
        else:
            _write(os.path.join(root, 'docs', 'MIGRATION_NUMBERS.md'), '# ledger\n\nno block here\n')
        if catchup_rows is not None:
            with open(os.path.join(root, 'docs', 'MIGRATION_NUMBERS.md'), 'a', encoding='utf-8') as fh:
                fh.write('\n<!-- CATCH-UP: migrations that landed with no row -->\n```\n%s\n' % catchup_rows)
                if not catchup_open_fence:
                    fh.write('```\n')
    return root, base


def self_test():
    cases = []
    tmp = tempfile.mkdtemp(prefix='clmc-')
    try:
        # 1. an added number with a MERGED row is green
        root, base = _repo(tmp, 'a', {}, {'%s/1293_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1293 MERGED cashier-lane 2026-12-10T18:01+02:00 origin/master df6c4a83c (n)')
        cases.append(('an added number with a MERGED row is green',
                      check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)[0], 0))

        # 2. an added number with no row is red and is named
        root, base = _repo(tmp, 'b', {}, {'%s/1293_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed')
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)
        cases.append(('an added number with no row is red', code, 1))
        cases.append(('and the missing number is named in the output',
                      int(any('1293' in l and 'no row' in l for l in lines)), 1))

        # 3. THE POINT OF THE CHECK: a number BELOW the ledger floor with no row is red.
        #    check_number_free cannot see this file at all; this one must refuse it.
        root, base = _repo(tmp, 'c', {}, {'%s/999_below_floor.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed')
        cases.append(('a number below 1002 with no row is red, because there is no floor here',
                      check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)[0], 1))

        # 4. a VACATED row with a file carrying the number is a collision
        root, base = _repo(tmp, 'd', {}, {'%s/1335_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1335 VACATED keeper 2026-12-10T15:23+02:00 ledger (vacated)')
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)
        cases.append(('a VACATED number with a file in the range is red', code, 1))
        cases.append(('and the collision is named as a collision',
                      int(any('1335' in l and 'collision' in l for l in lines)), 1))

        # 5. an added .sql whose name carries no number is an error, not a skip
        root, base = _repo(tmp, 'e', {}, {'%s/seed_data.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed')
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)
        cases.append(('a .sql file with no number in its name is red', code, 1))
        cases.append(('and it says an unreadable name is an error rather than a skip',
                      int(any('unreadable name is an error' in l for l in lines)), 1))

        # 6. a non-.sql addition is counted and named, not silently dropped
        root, base = _repo(tmp, 'f', {}, {'%s/DEPENDENCIES.txt' % MIGRATIONS: 'x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed')
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)
        cases.append(('a non-.sql addition does not make it red', code, 0))
        cases.append(('and it is named in the first lines rather than dropped',
                      int(any('DEPENDENCIES.txt' in l for l in lines)), 1))

        # 7. an empty range is green but says it examined nothing
        root, base = _repo(tmp, 'g', {}, {}, rows='1200 APPLIED keeper 2026-12-09T00:00Z seed')
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)
        cases.append(('an empty range is green', code, 0))
        cases.append(('and says the green is from an empty range',
                      int(any('empty range' in l for l in lines)), 1))

        # 8. no ledger refuses
        root, base = _repo(tmp, 'h', {}, {'%s/1300_x.sql' % MIGRATIONS: '-- x\n'}, ledger=False)
        cases.append(('no ledger is exit 2', check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)[0], 2))

        # 9. a ledger with no block refuses
        root, base = _repo(tmp, 'i', {}, {'%s/1300_x.sql' % MIGRATIONS: '-- x\n'}, block=False)
        cases.append(('a ledger with no block is exit 2',
                      check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)[0], 2))

        # 10. an empty block refuses
        root, base = _repo(tmp, 'j', {}, {'%s/1300_x.sql' % MIGRATIONS: '-- x\n'}, rows='')
        cases.append(('an empty block is exit 2',
                      check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)[0], 2))

        # 11. no range refuses
        root, base = _repo(tmp, 'k', {}, {'%s/1300_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1300 RESERVED keeper 2026-12-10T00:00Z br (n)')
        cases.append(('no range at all is exit 2',
                      check(root, 'docs/MIGRATION_NUMBERS.md')[0], 2))

        # 12. a base ref that does not resolve refuses
        cases.append(('an unresolvable base ref is exit 2',
                      check(root, 'docs/MIGRATION_NUMBERS.md', base_ref='no-such-ref')[0], 2))

        # 13. not a git repository refuses
        plain = os.path.join(tmp, 'plain')
        _write(os.path.join(plain, 'docs', 'MIGRATION_NUMBERS.md'), 'x\n')
        cases.append(('a directory that is not a git repository is exit 2',
                      check(plain, 'docs/MIGRATION_NUMBERS.md', since='2026-12-01')[0], 2))

        # 14. a shallow clone refuses, because its history is not the history it claims
        src, _ = _repo(tmp, 'shsrc', {}, {'%s/1301_x.sql' % MIGRATIONS: '-- x\n'},
                       rows='1301 RESERVED keeper 2026-12-10T00:00Z br (n)')
        clone = os.path.join(tmp, 'shclone')
        subprocess.run(('git', 'clone', '-q', '--depth', '1', 'file://' + src, clone),
                       capture_output=True, text=True, check=True)
        cases.append(('a shallow clone is exit 2 rather than a green over a truncated log',
                      check(clone, 'docs/MIGRATION_NUMBERS.md', since='2026-01-01')[0], 2))

        # 15. added and then removed inside the range is not counted, and the line says so
        root, base = _repo(tmp, 'm', {}, {'%s/1302_gone.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed',
                           delete_after=['%s/1302_gone.sql' % MIGRATIONS])
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)
        cases.append(('a number added and removed in the range is green', code, 0))
        cases.append(('and the removed file is counted in the read line rather than vanishing',
                      int(any('since removed' in l and '1' in l for l in lines)), 1))

        # 16. a rename into supabase/migrations is an addition, not an invisible move
        root, base = _repo(tmp, 'n', {'db/1303_x.sql': '-- x\n'}, {},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed',
                           move_from=['db/1303_x.sql'])
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)
        cases.append(('a rename into migrations with no row is red', code, 1))
        cases.append(('and the renamed number is the one named',
                      int(any('1303' in l for l in lines)), 1))

        # 17. --since mode finds the addition too
        root, base = _repo(tmp, 'o', {}, {'%s/1304_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1304 MERGED lane 2026-12-10T00:00Z origin/master abc1234 (n)')
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', since='2020-01-01')
        cases.append(('--since mode reads the range and is green with a row', code, 0))
        cases.append(('and the --since range is printed with the head it read',
                      int(any('since 2020-01-01' in l for l in lines)), 1))

        # 18. --since mode is red without a row, so the mode is not a weaker path
        root, base = _repo(tmp, 'p', {}, {'%s/1305_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed')
        cases.append(('--since mode without a row is red',
                      check(root, 'docs/MIGRATION_NUMBERS.md', since='2020-01-01')[0], 1))
        # 19. the catch-up block satisfies a number the register cannot hold - the v200 shape, and the
        #     reason the check reads two blocks instead of widening one
        root, base = _repo(tmp, 'q', {}, {'%s/999_below_floor.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed',
                           catchup_rows='999 MERGED cashier-lane 2026-12-07T04:01+0200 origin/master df6c4a83c (n)')
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)
        cases.append(('a catch-up row satisfies a below-floor number', code, 0))
        cases.append(('and the first line reports both counts',
                      int(any('1 reservation row(s) and 1 catch-up row(s)' in l for l in lines)), 1))

        # 20. an empty catch-up block is legitimate: no history yet is not an unreadable block
        root, base = _repo(tmp, 'r', {}, {'%s/1200_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed', catchup_rows='')
        cases.append(('an empty catch-up block does not refuse',
                      check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)[0], 0))

        # 22. PLANT C, in the tool: a number reserved to another branch is green bare and red with
        #     --head-ref. This is the case the workflow could not see before the wiring.
        root, base = _repo(tmp, 'pc', {}, {'%s/1355_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed\n'
                                '1355 RESERVED money-chain-lane 2026-12-10T20:29+02:00 origin/lane/class-13 (n)')
        cases.append(('a number reserved to another branch is green without --head-ref',
                      check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)[0], 0))
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base, head_ref='db/another-lane')
        cases.append(('and red with --head-ref naming another branch', code, 1))
        cases.append(('and the message names the number, the lane and both refs',
                      int(any('1355' in l and 'money-chain-lane' in l and 'origin/lane/class-13' in l
                              and 'db/another-lane' in l for l in lines)), 1))
        cases.append(("and the row's own branch is green",
                      check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base,
                            head_ref='lane/class-13')[0], 0))
        cases.append(('and origin/ on the row does not make its own branch a stranger',
                      check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base,
                            head_ref='origin/lane/class-13')[0], 0))

        # 23. a row that names a pull request cannot be compared with a branch, and says so
        root, base = _repo(tmp, 'pr', {}, {'%s/1356_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed\n'
                                '1356 RESERVED money-chain-lane 2026-12-10T20:29+02:00 PR-1770 (n)')
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base, head_ref='lane/class-13')
        cases.append(('a row naming a pull request is red with --head-ref', code, 1))
        cases.append(('and the message says the row names a pull request, not a branch',
                      int(any('pull request' in l and 'not a' in l and '1356' in l for l in lines)), 1))

        # 24b. --head-ref given and empty refuses rather than falling back to the bare path
        root, base = _repo(tmp, 'empty', {}, {'%s/1355_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed\n'
                                '1355 RESERVED money-chain-lane 2026-12-10T20:29+02:00 origin/lane/class-13 (n)')
        cases.append(('an empty --head-ref refuses instead of skipping the comparison',
                      main(['--root', root, '--ledger', 'docs/MIGRATION_NUMBERS.md',
                            '--base-ref', base, '--head-ref', '']), 2))

        # 24. the first line names the tree sha that was read
        root, base = _repo(tmp, 'sha', {}, {'%s/1200_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed')
        code, lines = check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)
        cases.append(('the first line names the tree sha it read',
                      int(any(re.search(r'\b[0-9a-f]{40}\b', l) for l in lines[:1])), 1))

        # 21. a catch-up marker whose fence never closes refuses rather than reading a partial block
        root, base = _repo(tmp, 's', {}, {'%s/999_x.sql' % MIGRATIONS: '-- x\n'},
                           rows='1200 APPLIED keeper 2026-12-09T00:00Z seed',
                           catchup_rows='999 MERGED lane 2026-12-07T04:01+0200 origin/master df6c4a83c (n)',
                           catchup_open_fence=True)
        cases.append(('an unclosed catch-up fence is exit 2',
                      check(root, 'docs/MIGRATION_NUMBERS.md', base_ref=base)[0], 2))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    failures = [(name, got, want) for name, got, want in cases if got != want]
    for name, got, want in failures:
        print('FAIL: %s (got %r, wanted %r)' % (name, got, want))
    if failures:
        print('%s --self-test: %d of %d cases failed' % (PREFIX, len(failures), len(cases)))
        return 1
    print('%s --self-test: %d cases, all as expected' % (PREFIX, len(cases)))
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description='Every migration number added in a range must carry a ledger row.')
    ap.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument('--ledger', default='docs/MIGRATION_NUMBERS.md')
    ap.add_argument('--base-ref', default=None,
                    help='read the range base..head; on master that is the commit before the merge you '
                         'want covered, on a pull request it is the merge base')
    ap.add_argument('--since', default=None,
                    help='read the range as git log --since; use it to sweep a window of merges')
    ap.add_argument('--head', default='HEAD')
    ap.add_argument('--head-ref', default=None,
                    help="the pull request's head branch (github.event.pull_request.head.ref); a number "
                         "RESERVED to a different branch is red when this is given")
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args(argv)
    if args.self_test:
        return self_test()
    if args.base_ref and args.since:
        print('%s REFUSED - give --base-ref or --since, not both' % PREFIX)
        return 2
    # --head-ref given but empty is a broken invocation, not a request to skip the comparison:
    # a workflow expression that resolved to nothing would otherwise fall through to the bare
    # path and pass, which is the silent degrade this flag exists to remove.
    if args.head_ref is not None and not args.head_ref.strip():
        print('%s REFUSED - --head-ref was given and is empty, so the branch this pull request is '
               'on is unknown; an empty value is a broken invocation and not a reason to skip the '
               'comparison' % PREFIX)
        return 2
    code, lines = check(args.root, args.ledger, base_ref=args.base_ref, since=args.since,
                        head=args.head, head_ref=args.head_ref)
    for line in lines:
        print(line)
    return code


if __name__ == '__main__':
    sys.exit(main())
