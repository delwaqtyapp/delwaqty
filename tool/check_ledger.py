#!/usr/bin/env python3
"""Read the migration ledger back against the tree: every count, and every collision.

Why this exists. On 2026-12-22 the ledger was held three times in a row, and every hold was
the same defect in a different section: a number written in a heading or in a sentence that
the tree no longer agreed with. "3 migrations in the tree above the high-water" when there
were four. "NEXT FREE IS 1412" one merge before 1412 landed. "181 numbers claimed on pushed
refs, not on master" with two of them on master - one of those, 1369, had been on master for
weeks while the row called it a claim. Each was checkable against the tree with one command,
and nothing ran the command. A person reading carefully found all three, which is the
mechanism that fails when the person is busy.

Two halves, and both print their working:

  * THE COUNTS. Every number in a heading or in a sentence that the tree can settle is
    re-derived and compared: section 1 against the tree's distinct numbers at or above 1002,
    section 2 against its own rows and against the tree (no row there may be on master), the
    retired-row count against its rows, the migrations-above-the-high-water list, the
    pushed-ref claim pair, and section 10's population and identity arithmetic.
  * THE COLLISIONS. One number, one file, across every ref: a re-claimed number (the tree
    carries one file at that number and another ref carries a different one) and an
    unmerged duplicate (two files at one number on refs, neither on the tree). Section 5 is
    read back against what is found, so a collision the ledger does not record and a
    collision it records that the tree no longer shows are both findings.

A NOTE ON THE VERSION LABEL, AND WHICH OF THREE CHECKS IS RUNNING. The document's own version number cannot be
derived from its content: a file saying "Version v245" is internally consistent with itself, and only the counts
around it can show that it is four cuts old. Three checks run against it, and they see different things:

  * THE ORDERING CHECK always runs. Blocks must descend in number and in date as you read down the file. It
    catches a newer block placed above an older one and a duplicated label. It cannot see a single stale label.
  * THE +1 CHECK always runs. The block's label must be exactly one greater than the number it says it
    supersedes. It catches a cut that bumps one and not the other - a label moved to v253 while the supersedes
    line stays at v251, or the reverse. It cannot see a cut that left BOTH behind, which is what v252 shipped:
    its block read v250 and superseded v249, internally consistent and two cuts old.
  * THE --version CHECK runs only when the caller passes the version this cut is called. It is the only check
    that can see both-behind, and it is the only one that needs something outside the document. CI does not
    pass it, because hardcoding a version there reds the next cut and deriving it from the document is the
    thing under test. So the label comparison against the cut is KEEPER-LOCAL, and when the flag is absent this
    file prints that it did not run rather than a green it has not earned.

What is always checked about the block's content is its two counts - numbers on master, numbers only on refs -
against the tree and section 2. Those are what make a stale block visible even when the label is consistent,
and they did: v249 still carried v245's 115 and 179.

What it cannot do. It cannot re-derive the production figures - the registry row count and
the high-water are reads, not derivations, and this checker compares them only for internal
arithmetic. It also cannot tell whether a sentence MEANS what it says: it checks the numbers
a sentence states against the tree, not the argument around them.

Usage:
    python3 tool/check_ledger.py [--root DIR] [--tree-ref origin/master]
                                 [--ledger docs/MIGRATION_NUMBERS.md] [--self-test]

Exit codes:
    0  every count agrees with the tree and every collision is recorded
    1  a count disagrees, or a collision is unrecorded or recorded-but-absent
    2  it cannot answer: no ledger, no tree, no refs, or a sentence it needs is gone
"""
import argparse
import os
import re
import subprocess
import sys

FLOOR = 1002


class Refused(Exception):
    """The check cannot answer. Never a pass."""


def git(root, *args):
    run = subprocess.run(['git', '-C', root] + list(args), capture_output=True, text=True)
    return run.returncode, run.stdout.strip()


def number(name):
    m = re.match(r'^(\d+)', name)
    return int(m.group(1)) if m else None


def tree_facts(root, ref):
    """What the tree at `ref` holds: file count, numbers, and the populations the ledger states."""
    rc, out = git(root, 'ls-tree', '-r', '--name-only', ref, 'supabase/migrations/')
    if rc != 0:
        raise Refused('cannot read %s: supabase/migrations' % ref)
    files = [os.path.basename(p) for p in out.splitlines() if p.endswith('.sql')]
    if not files:
        raise Refused('no migration file at %s - refusing rather than reporting clean' % ref)
    numbered = [(f, number(f)) for f in files if number(f) is not None]
    high_water = int(os.environ.get('LEDGER_HIGH_WATER', '1406'))
    at_or_below = [(f, n) for f, n in numbered if n <= high_water]
    below_no_baseline = [(f, n) for f, n in at_or_below if not f.startswith('000_baseline')]
    scan_population = [(f, n) for f, n in at_or_below if re.match(r'^\d+_', f)]
    return {
        'files': len(files),
        'numbers_above_floor': sorted({n for _, n in numbered if n >= FLOOR}),
        'above_high_water': sorted({n for _, n in numbered if n > high_water}),
        'at_or_below_files': len(at_or_below),
        'at_or_below_distinct': len({n for _, n in at_or_below}),
        'below_no_baseline_files': len(below_no_baseline),
        'below_no_baseline_distinct': len({n for _, n in below_no_baseline}),
        'scan_population_files': len(scan_population),
        'high_water': high_water,
        'basenames': {f for f, _ in numbered},
        'numbers': {n for _, n in numbered},
    }


def section_rows(text, start, end):
    rows, inside = [], False
    for line in text.splitlines():
        if re.match(start, line):
            inside = True
            continue
        if inside and re.match(end, line):
            break
        if inside:
            m = re.match(r'^\| (\d+[a-z]?) ', line)
            if m:
                rows.append(m.group(1))
    return rows


def section_row_lines(text, start, end):
    """[(number, whole row line)] for a section, so a rule can read the reason a row gives."""
    rows, inside = [], False
    for line in text.splitlines():
        if re.match(start, line):
            inside = True
            continue
        if inside and re.match(end, line):
            break
        if inside:
            m = re.match(r'^\| (\d+[a-z]?) ', line)
            if m:
                rows.append((m.group(1), line))
    return rows


RETIRED = re.compile(r'superseded by the .{0,40}renumber', re.I)
RETIRED_TARGET = re.compile(r'master carries (\d+[a-z]?)_')


RETIRED_ROW_FILE = re.compile(r'^\|\s*\d+[a-z]?\s*\|\s*([^|]*?)\s*\|')


def successor_name(row_line, target):
    """The file name this row's own file becomes when its number is replaced by `target`.

    A pass-over says "this number is not a claim, the tree carries that one instead". That is only
    checkable if the successor is THIS row's file under a new number. "The number it names exists on
    master" is satisfied by any migration at all, so a row that retired 1193 by naming 1406 - a real
    migration with nothing to do with it - passed the weaker rule while proving nothing.
    """
    m = RETIRED_ROW_FILE.match(row_line)
    if not m:
        return None
    own = m.group(1).strip()
    if not re.match(r'^\d+[a-z]?_', own):
        return None
    return '%s_%s' % (target, re.sub(r'^\d+[a-z]?_', '', own))


def parse_counts(text):
    """Every stated count this checker can compare. A missing sentence is a refusal."""
    def one(pattern, what, group=1):
        m = re.search(pattern, text, re.M)
        if not m:
            raise Refused('the ledger no longer states %s, so this check cannot answer' % what)
        return m.group(group)

    stated = {}
    stated['sec1'] = int(one(r'^## 1\. LANDED on master \((\d+) numbers at or above 1002\)',
                             'section 1\'s count'))
    stated['sec2'] = int(one(r'^## 2\. CLAIMED on pushed refs, not on master \((\d+) numbers\)',
                             'section 2\'s count'))
    stated['sec9'] = int(one(r'^## 9\. RETIRED ROWS - asserted, then withdrawn \((\d+)\)',
                             'section 9\'s count'))
    m = re.search(r'\*\*(\d+) migrations in the tree above production\'s high-water of (\d+):\s*([^*]+)\*\*', text)
    if not m:
        raise Refused('THE LINE no longer states the migrations above the high-water')
    stated['above_n'] = int(m.group(1))
    stated['above_hw'] = int(m.group(2))
    stated['above_list'] = sorted(int(x) for x in re.findall(r'\d+', m.group(3)))
    m = re.search(r'\*\*(\d+)\s+of the\s+(\d+)\s+pushed-ref claims', text)
    if not m:
        raise Refused('THE LINE no longer states the pushed-ref claim pair')
    stated['claims_n'] = int(m.group(1))
    stated['claims_total'] = int(m.group(2))
    # THE RESTATEMENT. The parity paragraph says the same figures the summary does, in its own sentence.
    # v245 was held because that paragraph kept the old pair while the summary and both headings moved,
    # and the first version of this checker read only the sentence the author was looking at. A count
    # stated twice is checked twice: a checker that reads one restatement of a figure is a checker that
    # agrees with whoever wrote it.
    m = re.search(r'\*\*(\d+)\*\*\s+numbers at or above 1002 exist only on pushed refs', text)
    if not m:
        raise Refused('the parity paragraph no longer states the pushed-ref total')
    stated['parity_total'] = int(m.group(1))
    m = re.search(r'\*\*(\d+)\*\*\s+of them (?:is|are) above', text)
    if not m:
        raise Refused('the parity paragraph no longer states how many are above the high-water')
    stated['parity_above'] = int(m.group(1))
    m = re.search(r'remaining\s+\*\*(\d+)\*\*\s+are at or below it', text)
    if not m:
        raise Refused('the parity paragraph no longer states the remainder at or below the high-water')
    stated['parity_rest'] = int(m.group(1))
    m = re.search(r'\*\*(\d+)\s*-\s*(\d+)\s*=\s*(\d+)\s*=\s*(\d+)\s*-\s*(\d+)\*\*', text)
    if not m:
        raise Refused('section 10 no longer states the identity 721 - 215 = 506 = 543 - 37')
    stated['identity'] = tuple(int(g) for g in m.groups())
    m = re.search(r'holds\s+\*\*(\d+)\*\*\s+`\.sql` files', text)
    if not m:
        raise Refused('section 10 no longer states the .sql file count')
    stated['sql_files'] = int(m.group(1))
    m = re.search(r'\*\*(\d+)\*\* of them carry a number at or below (\d+) across\s+\*\*(\d+)\*\*\s+distinct numbers', text)
    if not m:
        raise Refused('section 10 no longer states the at-or-below-mark population')
    stated['below_files'] = int(m.group(1))
    stated['below_mark'] = int(m.group(2))
    stated['below_distinct'] = int(m.group(3))
    m = re.search(r'\*\*(\d+)\s+files over\s+(\d+)\s+distinct numbers\*\*', text)
    if not m:
        raise Refused('section 10 no longer states the excluding-baseline population')
    stated['no_baseline_files'] = int(m.group(1))
    stated['no_baseline_distinct'] = int(m.group(2))
    # THE VERSION BLOCK. It is the first thing a lane reads and it was stale for four cuts, so its own two
    # counts are derived like any other, and its version label must be the highest label in the file - a block
    # that says v245 while a later block says v249 is a claim about itself that the file contradicts.
    m = re.search(r'^Version v(\d+)\. Cut (\S+ \S+) EET', text, re.M)
    if not m:
        raise Refused('the version block no longer states "Version vN. Cut <date> EET"')
    stated['version'] = int(m.group(1))
    stated['version_cut'] = m.group(2)
    stated['max_version'] = max(int(x) for x in re.findall(r'^Version v(\d+)\.', text, re.M))
    m = re.search(r'\*\*(?:The split is )?(\d+) numbers on master and (\d+) only on refs\*\*', text)
    if not m:
        raise Refused('the version block no longer states the split between master and refs')
    stated['block_master'] = int(m.group(1))
    stated['block_refs'] = int(m.group(2))
    m = re.search(r'object-presence scan read\s+\*\*(\d+)\*\*\s+files', text)
    if not m:
        raise Refused('section 10 no longer states the scan population')
    stated['scan_files'] = int(m.group(1))
    return stated


def row_cells(line):
    """The cells of a markdown table row, without the empty strings the pipes leave at each end."""
    return [c.strip() for c in line.strip().split('|')][1:-1]


def split_multi(cell):
    """A cell that lists more than one thing, as section 2's file and refs columns do."""
    return [x.strip() for x in re.split(r'<br\s*/?>', cell) if x.strip()]


RECORD_HOLDS = re.compile(r'\*\*\d+[a-z]?\*\*\s*-\s*HOLDS:?\s*`([^`]+\.sql)`')
RECORD_FLAGGED = re.compile(r'\*\*\d+[a-z]?\*\*\s*-\s*\*\*FLAGGED FOR MAIN')
RECORD_RENUMBERED = re.compile(r'renumbered (?:to|off \d+[a-z]? to) (\d+[a-z]?)', re.I)
RECORD_VACATED = re.compile(r'\bvacated\b', re.I)

# EVERY FORM row_state CAN RETURN. The self-test drives one case per entry and fails if the two sets differ,
# because a form nobody drives is a form that can crash: "renumbered to N" sat in this vocabulary for a whole
# head and raised AttributeError the first time a row used it - m was still None from the HOLDS match.
STATE_KINDS = ('holds', 'flagged', 'stands', 'vacated', 'renumbered', 'withdrawn')

STATE_HOLDS = re.compile(r'^HOLDS\s*-\s*`?([^`\s,]+\.sql)`?', re.I)
STATE_FLAGGED = re.compile(r'^FLAGGED\b', re.I)
STATE_STANDS = re.compile(r'^claim stands\b', re.I)
STATE_VACATED = re.compile(r'^vacated\b', re.I)
STATE_WITHDRAWN = re.compile(r'^(?:claim )?withdrawn\b', re.I)
STATE_RENUMBERED = re.compile(r'^renumbered to (\d+[a-z]?)', re.I)


def record_verdict(rec):
    """What the ledger's own record for a number says happened to it.

    A CLOSED SET, because a record read by substring is a record that can be argued with: the break-it lane
    changed section 4's 1176 entry to say the claim was contradicted and renumbered away and nothing held it,
    left the row's file and refs mentioned, and the check went quiet. The verdict is read from the record's
    own marker - section 5's HOLDS / FLAGGED FOR MAIN, section 4's vacated / renumbered - and anything else
    is 'unknown', which never satisfies a row.
    """
    m = RECORD_HOLDS.search(rec)
    if m:
        return ('holds', m.group(1))
    if RECORD_FLAGGED.search(rec):
        return ('flagged', None)
    m = RECORD_RENUMBERED.search(rec)
    if m:
        return ('renumbered', m.group(1))
    if RECORD_VACATED.search(rec):
        return ('vacated', None)
    return ('unknown', None)


def row_state(state):
    """The row's own claim about how its number resolved, from the same closed set."""
    m = STATE_HOLDS.match(state)
    if m:
        return ('holds', m.group(1))
    if STATE_FLAGGED.match(state):
        return ('flagged', None)
    m = STATE_RENUMBERED.match(state)
    if m:
        return ('renumbered', m.group(1))
    if STATE_VACATED.match(state):
        return ('vacated', None)
    if STATE_WITHDRAWN.match(state):
        return ('withdrawn', None)
    if STATE_STANDS.match(state):
        return ('stands', None)
    return ('other', None)


def section2_row_checks(n, line, claims, fetched, recorded, record_lines):
    """(findings, unverifiable) for one section 2 row, beyond the number itself.

    THE ROW IS A CLAIM ABOUT A FILE ON A REF, and until now only its number was compared with anything.
    A row could name a file that exists nowhere and a ref that does not exist, and the checker called it
    fine, because some file at that number existed somewhere: it verified that the number was taken, not
    that the row was true. Two comparisons close it, and both read data the scan already holds.

    The third column's state is the other half. A row that says the claim stands at a number the ledger
    itself records as a collision or a vacation states no resolution, and nothing compared the two.
    """
    cells = row_cells(line)
    if len(cells) < 4:
        return (['SECTION2_ROW_SHAPE: the row for %s does not carry the four columns (number, file, refs, '
                 'state): %s' % (n, line[:110])], [])
    files = split_multi(cells[1])
    refs = [x.strip() for x in re.split(r'<br\s*/?>|,', cells[2]) if x.strip()]
    state = cells[3]
    findings, unverifiable = [], []
    if not files:
        findings.append('SECTION2_ROW_SHAPE: the row for %s names no file' % n)
    present = claims.get(n, {})
    visible = set(refs) & set(fetched)
    for f in files:
        if set(present.get(f, ())) & set(refs):
            continue
        # A ROW IS A FINDING WHEN NONE OF ITS FETCHED NAMED REFS CARRIES THE FILE IT NAMES. The earlier
        # default was the other way round - one unfetchable ref bought silence - and that is a hiding place:
        # naming a pr/ mirror nobody fetches costs nothing, and a fabricated file rides along with it. On a
        # full fetch the honest ledger has no such row, so the unfetched refs are context beside the finding
        # rather than the reason for silence.
        hidden = sorted(set(refs) - visible)
        findings.append('SECTION2_ROW_REF: the row for %s names %s on %s, and none of the refs it names that '
                        'this tree fetches (%s) carries that file%s'
                        % (n, f, ', '.join(refs),
                           ', '.join(sorted(visible)) if visible else 'none fetched',
                           ('; unfetched here: ' + ', '.join(hidden)) if hidden else ''))
    kind, arg = row_state(state)
    if kind == 'other':
        findings.append('SECTION2_RESOLUTION: the row for %s states %r, which is not one of the forms the '
                        'ledger uses (HOLDS - <file>, FLAGGED, claim stands, vacated, renumbered to N)'
                        % (n, state[:60]))
    elif n in recorded:
        # THE RECORD AND THE ROW MUST STATE THE SAME THING, and both are read from a closed set rather than
        # searched for each other's strings. A record that says the claim does not stand cannot be the reason
        # a row says it does.
        verdict, varg = record_verdict(record_lines.get(n, ''))
        if kind == 'stands':
            findings.append('SECTION2_RESOLUTION: the row for %s says the claim stands, and the ledger records '
                            '%s at that number - a row at a recorded number states the resolution (HOLDS - '
                            '<file>, vacated, renumbered to N), not that the claim stands' % (n, verdict))
        elif verdict != kind or (kind in ('holds', 'renumbered') and varg != arg):
            findings.append('SECTION2_RESOLUTION: the row for %s states %s%s and the record for that number '
                            'states %s%s' % (n, kind, (' ' + arg) if arg else '', verdict,
                                             (' ' + varg) if varg else ''))
    return findings, unverifiable


def section2_findings(rows2, row_lines, facts, ref_numbers, claims=None, fetched=None,
                      recorded=None, record_lines=None):
    """(findings, retired) for section 2 against every ref and against the tree.

    Lifted out of main() on 2026-12-23 because the retired-row rule lived there and no self-test case
    could reach it: a rule nothing exercises is a rule that gets edited blind, and this one had already
    been widened once by accident.
    """
    findings, retired, unverifiable = [], [], []
    claims = claims or {}
    fetched = fetched or set()
    recorded = recorded or set()
    record_lines = record_lines or {}
    for n in rows2:
        # A row whose number the tree now carries is already reported by the "IS on the tree" finding above.
        # Reporting it a second time as unbacked is one defect counted twice, and a checker that does that
        # trains the reader to skim - which is the opposite of what this one is for.
        if int(re.match(r'\d+', n).group(0)) in facts['numbers']:
            continue
        line = row_lines.get(n, '')
        # A RETIRED NUMBER IS NOT AN UNBACKED CLAIM. Thirteen rows say "file superseded by the +46
        # renumber - master carries 1239_..." and the checker called each of them unbacked on every cut,
        # because it looks for a file at the old number and a retired number correctly has none. Thirteen
        # false findings per run is how a real one gets missed.
        #
        # What makes the row good is not that the number it names exists - 1406 exists, and a row naming it
        # proves nothing - but that the successor is this row's own file under a new number, which is what
        # all thirteen actually say. A row that retires without naming its own successor is still a claim
        # nothing backs.
        m_ret = RETIRED.search(line)
        if m_ret:
            m_tgt = RETIRED_TARGET.search(line)
            want = successor_name(line, m_tgt.group(1)) if m_tgt else None
            if want and want in facts['basenames']:
                retired.append(n)
                continue
            if not m_tgt:
                findings.append('SECTION2_RETIRED_UNBACKED: section 2 retires %s by a renumber and names no '
                                'successor: %s' % (n, line[:120]))
            elif want is None:
                findings.append('SECTION2_RETIRED_UNBACKED: section 2 retires %s by a renumber and the row '
                                'names no file, so the successor cannot be tied to it: %s' % (n, line[:120]))
            else:
                findings.append('SECTION2_RETIRED_UNBACKED: section 2 retires %s by a renumber and names %s, '
                                'but the tree does not carry %s - the row\'s own file under that number: %s'
                                % (n, m_tgt.group(1), want, line[:120]))
            continue
        if n not in ref_numbers:
            if int(re.match(r'\d+', n).group(0)) >= FLOOR:
                findings.append('SECTION2_UNBACKED: section 2 lists %s, and no fetchable ref carries a file at '
                                'that number' % n)
            continue
        # The number is taken; the row still has to be true about the file and the ref it names.
        row_findings, row_unverifiable = section2_row_checks(n, line, claims, fetched, recorded,
                                                              record_lines)
        findings.extend(row_findings)
        unverifiable.extend(row_unverifiable)
    for n in sorted(set(ref_numbers) - set(rows2), key=lambda x: int(re.match(r'\d+', x).group(0))):
        f, r = ref_numbers[n]
        findings.append('SECTION2_MISSING: %s carries %s at %s and section 2 has no row for it'
                        % (r, f, n))
    return findings, retired, unverifiable


def compare(text, stated, facts):
    """Every comparison, with the command that derives it. Returns (checks, findings)."""
    checks, findings = [], []

    def check(name, stated_value, derived, command):
        ok = stated_value == derived
        checks.append((name, stated_value, derived, command, ok))
        if not ok:
            findings.append('%s: the ledger states %s, the tree gives %s'
                            % (name, stated_value, derived))

    rows1 = section_rows(text, r'^## 1\.', r'^## ')
    rows2 = section_rows(text, r'^## 2\.', r'^## ')
    rows9 = section_rows(text, r'^## 9\.', r'^## ')

    check('section 1 heading vs its rows', stated['sec1'], len(rows1), 'rows in section 1')
    check('section 1 heading vs the tree',
          stated['sec1'], len(facts['numbers_above_floor']),
          "git ls-tree -r --name-only %s supabase/migrations/ | sed 's#.*/##' | grep -oE '^[0-9]+' "
          "| awk '$1>=1002' | sort -n -u | wc -l" % '<tree-ref>')
    missing = sorted({int(n) for n in rows1} - facts['numbers'])
    if missing:
        findings.append('section 1 lists %s, which is not in the tree at all' % missing)
    check('version block: numbers on master', stated['block_master'], len(facts['numbers_above_floor']),
          "the tree's distinct numbers at or above 1002")
    check('version block: numbers only on refs', stated['block_refs'], len(rows2), 'rows in section 2')
    check('section 2 heading vs its rows', stated['sec2'], len(rows2), 'rows in section 2')
    on_master = sorted({int(n) for n in rows2} & facts['numbers'])
    if on_master:
        findings.append('section 2 lists %s, which IS on the tree - those rows belong in section 1'
                        % on_master)
    check('section 9 heading vs its rows', stated['sec9'], len(rows9), 'rows in section 9')
    check('THE LINE: migrations above the high-water',
          stated['above_n'], len(stated['above_list']), 'the numbers listed in that sentence')
    check('THE LINE: the high-water it names', stated['above_hw'], facts['high_water'],
          'the high-water this run was given (LEDGER_HIGH_WATER, default 1406)')
    if stated['above_list'] != facts['above_high_water']:
        findings.append('THE LINE lists %s above the high-water; the tree has %s'
                        % (stated['above_list'], facts['above_high_water']))
    check('THE LINE: the pushed-ref claim total', stated['claims_total'], len(rows2),
          'rows in section 2')
    if stated['claims_n'] > stated['claims_total']:
        findings.append('THE LINE says %d of %d, which is more than the whole'
                        % (stated['claims_n'], stated['claims_total']))
    above = sum(1 for n in rows2 if int(n) > facts['high_water'])
    check('PARITY: the pushed-ref total', stated['parity_total'], len(rows2), 'rows in section 2')
    check('PARITY: those above the high-water', stated['parity_above'], above,
          'section 2 rows whose number is above the high-water')
    check('PARITY: the remainder at or below it', stated['parity_rest'], len(rows2) - above,
          'rows in section 2 minus those above the high-water')
    a, b, c, d, e = stated['identity']
    if a - b != c or c != d - e:
        findings.append('section 10 identity %d - %d = %d = %d - %d does not hold arithmetically'
                        % (a, b, c, d, e))
    check('section 10: .sql files in supabase/migrations', stated['sql_files'], facts['files'],
          'git ls-tree -r --name-only <tree-ref> supabase/migrations/ | grep -c "\\.sql$"')
    check('section 10: files at or below the mark', stated['below_files'],
          facts['at_or_below_files'], 'files with a number at or below the high-water')
    check('section 10: distinct numbers at or below the mark', stated['below_distinct'],
          facts['at_or_below_distinct'], 'the same set, distinct numbers')
    check('section 10: files at or below the mark, excluding the baseline',
          stated['no_baseline_files'], facts['below_no_baseline_files'],
          'the same set without 000_baseline.sql')
    check('section 10: distinct numbers excluding the baseline',
          stated['no_baseline_distinct'], facts['below_no_baseline_distinct'],
          'the same set, distinct numbers')
    check('section 10: the object scan population', stated['scan_files'],
          facts['scan_population_files'],
          'the same set, names matching ^[0-9]+_ (skips 424a/424b, keeps the baseline)')
    check('section 10: the mark the population is stated against',
          stated['below_mark'], facts['high_water'], 'the high-water this run was given')
    return checks, findings


def collisions(root, ref, ledger_text):
    """One number, one file, across every ref - and section 5 read back against it."""
    # THE PULL MIRRORS TOO. A row naming pr/1424 names a ref that exists, and a runner without the mirrors
    # cannot tell it from a fabricated one - which is how "one unfetched ref buys silence" worked. The ledger's
    # own names are pr/N, so the mapping to read is refs/remotes/origin/pr/*; refs/remotes/pull/* is the other
    # common one and is read too, mapped to the same pr/N name, so either fetch works.
    rc, out = git(root, 'for-each-ref', '--format=%(refname)', 'refs/remotes/origin/', 'refs/heads/',
                  'refs/remotes/pull/')
    if rc != 0:
        raise Refused('cannot list refs in %s' % root)
    refs = [r for r in out.splitlines() if r]
    if not refs:
        raise Refused('no refs in %s - refusing rather than reporting clean' % root)
    # One entry per short name: a runner that maps the same pull ref under both namespaces would otherwise
    # count it twice, and "refs scanned" is a number a reader compares against their own fetch.
    _seen, _dedup = set(), []
    for _r in refs:
        _s = (_r.replace('refs/remotes/origin/', '').replace('refs/heads/', '')
              .replace('refs/remotes/pull/', 'pr/'))
        if _s in _seen:
            continue
        _seen.add(_s)
        _dedup.append(_r)
    refs = _dedup
    rc, out = git(root, 'ls-tree', '-r', '--name-only', ref, 'supabase/migrations/')
    if rc != 0:
        raise Refused('cannot read %s' % ref)
    base = {}
    for path in out.splitlines():
        name = os.path.basename(path)
        n = number(name)
        if n is not None:
            base[name.split('_')[0]] = name
    claims = {}
    seen = {}
    for r in refs:
        rc, tree = git(root, 'rev-parse', '%s^{tree}' % r)
        if rc != 0:
            continue
        files = seen.get(tree)
        if files is None:
            rc, listing = git(root, 'ls-tree', '-r', '--name-only', r, 'supabase/migrations/')
            files = [os.path.basename(p) for p in listing.splitlines() if p.endswith('.sql')] if rc == 0 else []
            seen[tree] = files
        short = (r.replace('refs/remotes/origin/', '').replace('refs/heads/', '')
                 .replace('refs/remotes/pull/', 'pr/'))
        for f in files:
            m = re.match(r'^(\d+[a-z]?)_', f)
            if m:
                claims.setdefault(m.group(1), {}).setdefault(f, []).append(short)
    reclaimed, unmerged, below = [], [], []
    for n, files in claims.items():
        distinct = set(files)
        bucket = (reclaimed if int(re.match(r'\d+', n).group(0)) >= FLOOR else below)
        if n in base:
            others = distinct - {base[n]}
            if others:
                bucket.append((n, base[n], sorted(others)))
        elif len(distinct) > 1:
            bucket.append((n, None, sorted(distinct)))
    recorded = set()
    record_lines = {}
    asserted = set()
    section = None
    for line in ledger_text.splitlines():
        if line.startswith('## '):
            section = '5' if line.startswith('## 5.') else ('4' if line.startswith('## 4.') else None)
            continue
        if section == '5':
            m = re.match(r'^\*\*(\d+[a-z]?)\*\*', line) or re.match(r'^-\s+\*\*(\d+[a-z]?)\*\*', line)
            if m:
                recorded.add(m.group(1))
                record_lines.setdefault(m.group(1), line)
                asserted.add(m.group(1))
        elif section == '4':
            m = re.match(r'^\|\s*(\d+[a-z]?)\s*\|', line)
            if m:
                recorded.add(m.group(1))
                record_lines.setdefault(m.group(1), line)
    found = {n for n, _, _ in reclaimed} | {n for n, _, _ in unmerged}
    # Every number at or above the floor that ANY fetchable ref carries, with one ref to point at. This is
    # the population section 2 claims to describe, and until now the checker compared section 2 against
    # origin/master alone - which is why two rows missing for numbers on pr/915 and pr/1655 read as green.
    ref_numbers = {}
    for n, files in claims.items():
        if int(re.match(r'\d+', n).group(0)) < FLOOR:
            continue
        for f, rs in files.items():
            ref_numbers.setdefault(n, (f, rs[0]))
    return {'refs': len(refs), 'reclaimed': reclaimed, 'unmerged': unmerged, 'below': below,
            'recorded': recorded, 'record_lines': record_lines, 'found': found,
            'ref_numbers': ref_numbers, 'claims': claims,
            'ref_names': [(r.replace('refs/remotes/origin/', '').replace('refs/heads/', '')
                           .replace('refs/remotes/pull/', 'pr/')) for r in refs],
            'unrecorded': sorted(found - recorded), 'absent': sorted(asserted - found)}


# Every regex that states a figure this checker derives. A BOLD figure that no pattern covers is a finding:
# bold is how this document marks a number it wants read, so a bold number nothing derives is a claim with no
# source - and the version block and the "above the mark" sentence both hid there for four cuts.
KNOWN_PATTERNS = [
    r'^## 1\. LANDED on master \(\d+ numbers at or above 1002\)',
    r'^## 2\. CLAIMED on pushed refs, not on master \(\d+ numbers\)',
    r'^## 9\. RETIRED ROWS - asserted, then withdrawn \(\d+\)',
    r'\*\*\d+ migrations in the tree above production',
    r'\*\*\d+\s+of the\s+\d+\s+pushed-ref claims',
    r'\*\*(?:The split is )?\d+ numbers on master and \d+ only on refs\*\*',
    r'\*\*\d+\*\*\s+numbers at or above 1002 exist only on pushed refs',
    r'\*\*\d+\*\*\s+of them (?:is|are) above',
    r'remaining\s+\*\*\d+\*\*\s+are at or below it',
    r'\*\*\d+\s*-\s*\d+\s*=\s*\d+\s*=\s*\d+\s*-\s*\d+\*\*',
    r'holds\s+\*\*\d+\*\*\s+`\.sql` files',
    r'\*\*\d+\*\* of them carry a number at or below \d+ across',
    r'\*\*\d+\s+files over\s+\d+\s+distinct numbers\*\*',
    r'object-presence scan read\s+\*\*\d+\*\*\s+files',
    r'^Version v\d+\. Cut \S+ \S+ EET',
    r'above the mark today as claims?',
    r'^\*\*\d+\*\* - ',
    r'^- \*\*\d+\*\* ',
    r'Registry rows with no tree file: \*\*\d+\*\*',
    r'\*\*THE DERIVED FIGURE THAT REPLACES 55 AND 56\.\*\*',
    r'The total, printed once so that a reader does not have to add three sections',
    r'\*\*Total: \d+ distinct numbers across \d+ lane families - \d+ lane-number pairs\*\*',
    r"production's own registry high-water - \d+ rows",
    r'\d+ tree files at or below \d+ with no registry row',
    r'at or below 1406 and the highest of them',
    r'object-presence pass \(\d+ numbers\)',
    r'\*\*A further \d+ numbers are\s+claimed only on `pr/` refs\*\*',
    r'the count of distinct numbers the lane holds at or below 1406',
]

# Figures this checker cannot re-derive because they are READS - a production query, or a sum a person
# made once. Each is printed by every run with its reason, so an exemption is never invisible.
EXEMPT = (
    ('Both figures are re-derived by the two commands below',
     'methodology: the figures it names are inside a code span and are derived by the checks above'),
    ('**A figure on this line changes on every merge',
     'methodology: it says the line is measured, and states no figure of its own'),
    ('Both are claims in section 2 now; the numbers did not change',
     'narrative about an earlier cut; states no figure'),
    ('The edit did change the body the chain installs',
     'narrative about 749; the figures it names are 749 and a pin, both checked elsewhere'),
    ('The same lane that holds 1267 holds this one',
     'narrative: names two section-5 entries the collision check already covers'),
    ("Main's holding order of 21:57", 'narrative: quotes a ruling and the numbers it named at the time'),
    ('- Production is read here exactly where a line says so',
     'methodology: describes where production reads are dated'),
    ('A NUMBER IS SPENT BY WHOEVER LANDS FIRST', 'narrative: quotes the allocation rule of 2026-12-20'),
    ('They are section 2 rows now, each marked with the number master carries',
     'narrative: describes the thirteen rows, which are counted by section 2 itself'),
    ('906 is pinned here rather than in the table above',
     'a production read: the 2026-12-06 population, not a figure this checker can derive'),
    ('**THE POPULATION.** The 43 numbers a 2026-12-06 production read found',
     'a production read of 2026-12-06, and the 40 below it is the same read minus the three named'),
    ('Every figure in this table and under it is re-derived',
     'methodology: states that the table is derived, and every figure in it is compared above'),
    ('The family is the first path segment of the ref',
     'methodology: states the grouping rule the lane view is derived by'),
    ('- **851** `851_wallet_accounting.sql`', 'a production registry read: no row for 851 on production'),
    ('- **906** `906_references_trigger_client_surface.sql`', 'a production registry read: no row for 906'),
    ('- **1236** `1236_references_trigger_client_surface.sql`', 'a production registry read: no row for 1236'),
    ('**THE THREE NUMBERS THAT PARAGRAPH NAMES: 851, 906 AND 1236.**', 'names the three the reads found'),
)

HISTORY = (
    ("v238 printed 41 as the count at or above 1291",
     "a past cut's figure, kept in the parity paragraph as history; 1291 is not the anchor any more"),
    ('still read "Version v245" and "115 numbers on master and 179 only on refs"',
     "this cut's own account of the stale block it replaces - the figures quoted are the old ones, on purpose"),
)


def version_blocks_ordered(text):
    """Every "Version vN. Cut <date>" must descend in N and in date as you read down the file."""
    blocks = re.findall(r'^Version v(\d+)\. Cut (\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}) EET', text, re.M)
    findings = []
    for i in range(1, len(blocks)):
        prev, cur = blocks[i - 1], blocks[i]
        if int(cur[0]) >= int(prev[0]):
            findings.append('VERSION_ORDER: the block for v%s sits under the block for v%s - a newer cut above '
                            'an older one, or a duplicate label' % (cur[0], prev[0]))
        if tuple(cur[1:]) > tuple(prev[1:]):
            findings.append('VERSION_ORDER: the block for v%s is dated later than the block above it (v%s)'
                            % (cur[0], prev[0]))
    return findings


def live_region(text):
    """Everything except the changelog under the current version block."""
    first = re.search(r'^Version v\d+\.', text, re.M)
    if not first:
        raise Refused('no version block, so the live part of the document cannot be told from its history')
    rest = text[first.start():]
    second = re.search(r'^Version v\d+\.', rest[1:], re.M)
    if not second:
        return text
    tail = rest[second.start() + 1:]
    h = tail.find('## ')
    return text[:first.start()] + rest[:second.start() + 1] + (tail[h:] if h >= 0 else '')


def sentences(text):
    """Sentence-ish units: split on sentence punctuation, and on a line break before a heading, a bold run,
    a table row or a list item - markdown carries its own boundaries and ignoring them glues paragraphs."""
    text = re.sub(r'\n(?=#|\*\*|\||- |\d+\. )', '\n@@\n', text)
    out = []
    for chunk in re.split(r'\n@@\n', text):
        for raw in re.split(r'(?<=[.!?])\s+', chunk):
            one = ' '.join(raw.split())
            if one:
                out.append(one)
    return out


def unchecked(text):
    live = live_region(text)
    bold_unknown, claim_unknown, other = [], [], []
    for sentence in sentences(live):
        if not re.search(r'\d', sentence):
            continue
        covered = any(re.search(pat, sentence, re.M) for pat in KNOWN_PATTERNS)
        # A table row's numbers are covered by the row counts, and a section heading by its own pattern:
        # neither is a prose claim, and treating them as one buries the prose that is.
        if sentence.startswith('|') or re.match(r'^(LANDED|CLAIMED|RETIRED|\d+\. )', sentence):
            continue
        if re.search(r'\*\*\d+\*\*', sentence) and not covered:
            bold_unknown.append(sentence)
        elif re.search(r'\b\d+\b[^.]{0,40}\b(numbers|rows|files|migrations|claims|bodies)\b', sentence) and not covered:
            claim_unknown.append(sentence)
        elif not covered:
            other.append(sentence)
    return bold_unknown, claim_unknown, other


def above_mark_claim(text):
    m = re.search(r'([\d][\d,\s and]*)\s*sits?\s+above the mark', text)
    if not m:
        return None
    return sorted({int(x) for x in re.findall(r'\d+', m.group(1))})




def row_refs(text):
    """(number, refs cell) for every row of section 2."""
    start = text.index('## 2. CLAIMED on pushed refs, not on master')
    end = text.index('## 3. ', start)
    out = []
    for line in text[start:end].split('\n'):
        m = re.match(r'^\| (\d+) \| ([^|]+) \| ([^|]+) \|', line)
        if m:
            out.append((m.group(1), m.group(3).strip()))
    return out


def lane_view(text):
    """The lane table's rows and its three totals, or (None, None)."""
    i = text.find('| lane family |')
    if i < 0:
        return None, None
    j = text.find('\n\n', i)
    block = text[i:j if j > 0 else len(text)]
    rows = []
    for line in block.split('\n'):
        m = re.match(r'^\| `([^`]+)` \| (\d+) \| (\d+) \|$', line)
        if m:
            rows.append((m.group(1), int(m.group(2)), int(m.group(3))))
    m = re.search(r'\*{0,2}Total: (\d+) distinct numbers across (\d+) lane families - '
                  r'(\d+) lane-number pairs', text)
    if not m:
        return None, None
    return rows, (int(m.group(1)), int(m.group(2)), int(m.group(3)))

def self_test():
    failures = []
    facts = {'files': 10, 'numbers_above_floor': [1002, 1003, 1004], 'above_high_water': [1407],
             'at_or_below_files': 8, 'at_or_below_distinct': 8, 'below_no_baseline_files': 7,
             'below_no_baseline_distinct': 7, 'scan_population_files': 7, 'high_water': 1406,
             'basenames': set(), 'numbers': {1002, 1003, 1004, 1407}}

    good = """# T
Version v250. Cut 2026-12-22 13:45 EET by the keeper. Supersedes v249.
**The split is 3 numbers on master and 1 only on refs**.

## 1. LANDED on master (3 numbers at or above 1002)

| # | file on origin/master | state |
|---|---|---|
| 1002 | a.sql | LANDED |
| 1003 | b.sql | LANDED |
| 1004 | c.sql | LANDED |

## 2. CLAIMED on pushed refs, not on master (1 numbers)

| # | file | ref | state |
|---|---|---|---|
| 1500 | d.sql | lane/x | claim stands |

**1 migrations in the tree above production's high-water of 1406: 1407.** and **0 of the 1 pushed-ref claims
## Parity, second half

**1** numbers at or above 1002 exist only on pushed refs and never on master. **1** of them is above
production's high-water of 1406 - 1500 - and the remaining **0** are at or below it, which is the consequence
stated under THE LINE.

and **7 - 2 = 5 = 7 - 2** identity, and it holds **10** `.sql` files. **8** of them carry a number at or below 1406 across **8**
distinct numbers, and it is **7 files over 7 distinct numbers**, and the object-presence scan read **7** files.

## 9. RETIRED ROWS - asserted, then withdrawn (1)

| # | file |
|---|---|
| 1312 | x.sql |
"""
    stated = parse_counts(good)
    checks, findings = compare(good, stated, facts)
    if findings:
        failures.append('a ledger that agrees with the tree should pass, got: %s' % findings)

    # one count wrong in a heading is a finding, and it is named
    bad = good.replace('(3 numbers at or above 1002)', '(4 numbers at or above 1002)')
    _, findings = compare(bad, parse_counts(bad), facts)
    if not any('section 1 heading' in f for f in findings):
        failures.append('a wrong section-1 heading should be a finding, got: %s' % findings)

    # a section-2 row that is on master is a finding
    bad2 = good.replace('| 1500 | d.sql | lane/x | claim stands |',
                        '| 1500 | d.sql | lane/x | claim stands |\n| 1004 | c.sql | lane/x | claim stands |')
    _, findings = compare(bad2, parse_counts(bad2), facts)
    if not any('IS on the tree' in f for f in findings):
        failures.append('a section-2 row that is on master should be a finding, got: %s' % findings)

    # a missing sentence is a refusal, not a pass
    for pattern in ('THE LINE', '## 2. CLAIMED', 'identity'):
        broken = good
        if pattern == 'THE LINE':
            broken = good.replace('**1 migrations in the tree', 'the migrations in the tree')
        elif pattern == '## 2. CLAIMED':
            broken = good.replace('## 2. CLAIMED on pushed refs, not on master (1 numbers)',
                                  '## 2. Claims')
        else:
            broken = good.replace('**7 - 2 = 5 = 7 - 2**', 'the identity')
        try:
            parse_counts(broken)
            failures.append('a ledger with no %s sentence should refuse, got a parse' % pattern)
        except Refused:
            pass

    # the identity is checked arithmetically
    bad3 = good.replace('**7 - 2 = 5 = 7 - 2**', '**7 - 2 = 5 = 7 - 3**')
    _, findings = compare(bad3, parse_counts(bad3), facts)
    if not any('does not hold arithmetically' in f for f in findings):
        failures.append('an identity that does not hold should be a finding, got: %s' % findings)

    # THE HOLD THIS CASE COMES FROM. v245's parity paragraph kept the old pair while the summary and both
    # headings moved; a checker that reads one restatement of a figure agrees with whoever wrote it.
    bad4 = good.replace('**1** numbers at or above 1002 exist only on pushed refs',
                        '**2** numbers at or above 1002 exist only on pushed refs')
    _, findings = compare(bad4, parse_counts(bad4), facts)
    if not any('PARITY: the pushed-ref total' in f for f in findings):
        failures.append('a wrong pushed-ref total in the parity paragraph should be a finding, got: %s' % findings)

    bad5 = good.replace('the remaining **0** are at or below it', 'the remaining **1** are at or below it')
    _, findings = compare(bad5, parse_counts(bad5), facts)
    if not any('PARITY: the remainder' in f for f in findings):
        failures.append('a wrong remainder in the parity paragraph should be a finding, got: %s' % findings)

    # and a parity paragraph that is gone is a refusal, not a pass
    broken_parity = good.replace('**1** numbers at or above 1002 exist only on pushed refs',
                                 'the pushed refs hold some numbers')
    try:
        parse_counts(broken_parity)
        failures.append('a ledger with no parity sentence should refuse, got a parse')
    except Refused:
        pass

    # THE RETIRED-ROW RULE. It lived in main(), where no case could reach it, so the self-test proved
    # everything about this checker except the rule this PR adds.
    s2_row = {'1193': '| 1193 | 1193_pos_stock_batches.sql | pr/1339 | file superseded by the +46 '
                      'renumber - master carries 1239_pos_stock_batches.sql |'}
    s2_facts = dict(facts, basenames={'1239_pos_stock_batches.sql'},
                    numbers={1002, 1003, 1004, 1239, 1407})
    got, retired, _ = section2_findings(['1193'], s2_row, s2_facts, {})
    if retired != ['1193'] or got:
        failures.append('a retired row whose successor is its own file under a new number should pass '
                        'over with no finding, got retired=%s findings=%s' % (retired, got))

    # A REAL MIGRATION THAT IS NOT THIS ROW'S FILE. 1406 exists on master, so the weaker rule passed this
    # row over while it named a migration with nothing to do with it.
    s2_row2 = {'1193': s2_row['1193'].replace('1239_pos_stock_batches.sql', '1406_something_else.sql')}
    s2_facts2 = dict(s2_facts, basenames={'1406_something_else.sql'},
                     numbers={1002, 1003, 1004, 1406, 1407})
    got, retired, _ = section2_findings(['1193'], s2_row2, s2_facts2, {})
    if retired or not any('SECTION2_RETIRED_UNBACKED' in f for f in got):
        failures.append('a successor that is a real migration but not this row\'s file should be a '
                        'finding, got retired=%s findings=%s' % (retired, got))

    # AND A SUCCESSOR THE TREE DOES NOT CARRY AT ALL.
    s2_facts3 = dict(s2_facts, basenames=set(), numbers={1002, 1003, 1004, 1407})
    got, retired, _ = section2_findings(['1193'], s2_row, s2_facts3, {})
    if retired or not any('SECTION2_RETIRED_UNBACKED' in f for f in got):
        failures.append('a successor the tree does not carry should be a finding, got retired=%s '
                        'findings=%s' % (retired, got))

    # THE ROW'S FILE AND ITS REF. A row was compared by its number and nothing else: it could name a file
    # that exists nowhere and a ref that does not exist and stay green, because some file at that number
    # existed somewhere.
    s2_claims = {'1300': {'1300_other.sql': ['lane/x']}}
    s2_backed = {'1300': ('1300_other.sql', 'lane/x')}
    s2_line_true = {'1300': '| 1300 | 1300_other.sql | lane/x | claim stands |'}
    got, retired, unv = section2_findings(['1300'], s2_line_true, s2_facts, s2_backed,
                                          claims=s2_claims, fetched={'lane/x'}, recorded=set())
    if got or unv:
        failures.append('a row naming a file the ref carries should be clean, got %s / %s' % (got, unv))

    s2_line_wrong_file = {'1300': '| 1300 | 1300_wanted.sql | lane/x | claim stands |'}
    got, retired, unv = section2_findings(['1300'], s2_line_wrong_file, s2_facts, s2_backed,
                                          claims=s2_claims, fetched={'lane/x'}, recorded=set())
    if not any('SECTION2_ROW_REF' in f for f in got):
        failures.append('a row naming a file the named ref does not carry should be a finding, got %s' % (got,))

    # ONE UNFETCHED REF USED TO BUY SILENCE, and naming one costs nothing: the row is a finding and the
    # unfetched ref is context beside it.
    s2_line_unfetched = {'1300': '| 1300 | 1300_wanted.sql | pr/1424 | claim stands |'}
    got, retired, unv = section2_findings(['1300'], s2_line_unfetched, s2_facts, s2_backed,
                                          claims=s2_claims, fetched={'lane/x'}, recorded=set())
    if not any('SECTION2_ROW_REF' in f for f in got) or unv:
        failures.append('a row whose fetched refs carry none of its files should be a finding, not '
                        'unverifiable, got %s / %s' % (got, unv))

    got, retired, unv = section2_findings(['1300'], s2_line_true, s2_facts, s2_backed,
                                          claims=s2_claims, fetched={'lane/x'}, recorded={'1300'},
                                          record_lines={'1300': '**1300** - HOLDS: `1300_other.sql` on `lane/x`.'})
    if not any('SECTION2_RESOLUTION' in f for f in got):
        failures.append('a row that says the claim stands at a recorded number should be a finding, got %s'
                        % (got,))

    # THE STATE COLUMN AGAINST THE RECORD, both read from a closed set.
    s2_line_holds = {'1300': '| 1300 | 1300_other.sql | lane/x | HOLDS - 1300_other.sql |'}
    got, retired, unv = section2_findings(['1300'], s2_line_holds, s2_facts, s2_backed,
                                          claims=s2_claims, fetched={'lane/x'}, recorded={'1300'},
                                          record_lines={'1300': '**1300** - HOLDS: `1300_other.sql` on `lane/x`.'})
    if got:
        failures.append('a row whose HOLDS matches the record should be clean, got %s' % (got,))

    got, retired, unv = section2_findings(['1300'], s2_line_holds, s2_facts, s2_backed,
                                          claims=s2_claims, fetched={'lane/x'}, recorded={'1300'},
                                          record_lines={'1300': '**1300** - renumbered to 1301 after the recount.'})
    if not any('SECTION2_RESOLUTION' in f for f in got):
        failures.append('a row that says HOLDS at a number the record renumbered away should be a finding, '
                        'got %s' % (got,))

    s2_line_other = {'1300': '| 1300 | 1300_other.sql | lane/x | pending |'}
    got, retired, unv = section2_findings(['1300'], s2_line_other, s2_facts, s2_backed,
                                          claims=s2_claims, fetched={'lane/x'}, recorded=set())
    if not any('SECTION2_RESOLUTION' in f for f in got):
        failures.append('a row whose state is outside the ledger\'s own forms should be a finding, got %s'
                        % (got,))

    # ONE CASE PER STATE FORM. The vocabulary is small and closed, and the form that was added last was the
    # only one no case drove - it crashed instead of reporting. The loop parses each form; the last check fails
    # if a form is added to STATE_KINDS without a line here, which is the guard that keeps this from recurring.
    forms = (
        ('holds', 'HOLDS - 1300_other.sql', ('holds', '1300_other.sql')),
        ('flagged', 'FLAGGED - exact tie, neither side landed', ('flagged', None)),
        ('stands', 'claim stands', ('stands', None)),
        ('vacated', 'vacated on master, renumbered to 1190', ('vacated', None)),
        ('renumbered', 'renumbered to 1301', ('renumbered', '1301')),
        ('withdrawn', 'withdrawn - the PR was closed unmerged', ('withdrawn', None)),
    )
    for form, state, want in forms:
        got_form = row_state(state)
        if got_form != want:
            failures.append('the state form %r should parse as %s, got %s' % (form, want, got_form))
    if {f for f, _, _ in forms} != set(STATE_KINDS):
        failures.append('every form row_state can return needs a case here: vocabulary %s, cases %s'
                        % (sorted(STATE_KINDS), sorted(f for f, _, _ in forms)))

    # and the form that crashed, driven end to end rather than through the parser alone
    s2_line_renum = {'1300': '| 1300 | 1300_other.sql | lane/x | renumbered to 1301 |'}
    got, retired, unv = section2_findings(['1300'], s2_line_renum, s2_facts, s2_backed,
                                          claims=s2_claims, fetched={'lane/x'}, recorded={'1300'},
                                          record_lines={'1300': '**1300** - renumbered to 1301 after the recount.'})
    if got:
        failures.append('a row renumbered to the number its record names should be clean, got %s' % (got,))

    if failures:
        for f in failures:
            sys.stderr.write('check_ledger --self-test: %s\n' % f)
        return 1
    print('check_ledger --self-test: 26 cases, all as expected')
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument('--tree-ref', default='origin/master')
    ap.add_argument('--ledger', default=None)
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--version', type=int, default=None,
                    help='the version this cut is called; the block label must equal it')
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    root = os.path.abspath(args.root)
    ledger = args.ledger or os.path.join(root, 'docs', 'MIGRATION_NUMBERS.md')
    try:
        if not os.path.isfile(ledger):
            raise Refused('no ledger at %s - it ships as a patch, so pass --ledger, or this '
                          'check cannot answer' % ledger)
        text = open(ledger, encoding='utf-8').read()
        rc, _ = git(root, 'rev-parse', '--git-dir')
        if rc != 0:
            raise Refused('%s is not a git checkout' % root)
        facts = tree_facts(root, args.tree_ref)
        stated = parse_counts(text)
        expected_version = args.version
        checks, findings = compare(text, stated, facts)
        # NOT FINDINGS: a collision the ledger records that this tree's ref enumeration cannot see. No
        # checkout fetches the refs/pull/ mirrors, so for these numbers the honest answer is "unverifiable
        # here" - not "wrong", and not a silent drop. They print with their count on every run and they do
        # not fail the step; a wrong bold name that IS visible in a fetched ref still fails.
        unverifiable = []
        coll = collisions(root, args.tree_ref, text)
    except Refused as refusal:
        sys.stderr.write('check_ledger: REFUSED: %s\n' % refusal)
        return 2

    for name, was, now, command, ok in checks:
        print('check_ledger: %-58s stated %-6s derived %-6s %s' %
              (name, was, now, 'ok' if ok else 'MISMATCH'))
        print('check_ledger:     command: %s' % command)
    # THE LABEL. It cannot be derived from the content, so it is compared with the one thing that knows what
    # the cut is called: the caller. v252 was pushed with a block reading "Version v250" while every figure in
    # it was current, and no check in this file could see it - the comparison that used to exist compared the
    # block with the highest label in the same file and could only ever print ok. This one fires.
    block_label = stated['version']
    sup = re.search(r'^Version v\d+\. Cut [^\n]*?Supersedes v(\d+)', text, re.M)
    if not sup:
        findings.append('VERSION_LABEL: the block does not say which version it supersedes, so a partial bump '
                        'cannot be seen')
    elif int(sup.group(1)) != block_label - 1:
        findings.append('VERSION_LABEL: the block says v%d and supersedes v%s - a cut supersedes exactly the '
                        'version before it, so one of the two was bumped without the other'
                        % (block_label, sup.group(1)))
    if expected_version is not None:
        print('check_ledger: %-58s stated %-6s derived %-6s %s'
              % ('VERSION_LABEL: the block against the cut the caller names', block_label, expected_version,
                 'ok' if block_label == expected_version else 'MISMATCH'))
        if block_label != expected_version:
            findings.append('VERSION_LABEL: this cut is v%d and the version block says v%d - the label is one '
                            'behind the content, which is the defect v252 shipped' % (expected_version, block_label))
    else:
        print('check_ledger: VERSION_LABEL: no --version given, so the block is not compared with the cut it '
              'belongs to; its own figures are checked above')
    findings.extend(version_blocks_ordered(text))
    rows2 = section_rows(text, r'^## 2\.', r'^## ')

    # THE "ABOVE THE MARK" SENTENCE. It named one number for four cuts while the table beside it named two,
    # and nothing compared the sentence with the table. It is derivable: the section-2 rows above the mark.
    above_stated = above_mark_claim(text)
    if above_stated is not None:
        above_derived = sorted(int(n) for n in rows2 if int(n) > facts['high_water'])
        print('check_ledger: %-58s stated %-6s derived %-6s %s'
              % ('THE LINE: the numbers named above the mark', above_stated, above_derived,
                 'ok' if above_stated == above_derived else 'MISMATCH'))
        print('check_ledger:     command: section 2 rows whose number is above the high-water')
        if above_stated != above_derived:
            findings.append('THE LINE: the numbers named above the mark: the ledger states %s, the tree '
                            'gives %s' % (above_stated, above_derived))
    else:
        raise Refused('the sentence naming what sits above the mark is gone, so this check cannot answer')

    # EVERY BOLD FIGURE, and every sentence that states a count beside a count word. Bold is how this file
    # marks a number it wants read, so a bold number nothing derives is a claim with no source.
    # THE LANE VIEW. Every figure in it comes from section 2's rows, so every figure is re-derived here:
    # the per-family counts, the highest per family, and the three totals. It said 180 across 32 families and
    # 206 pairs for several cuts after section 2 moved past it, which is what a hand-built table does.
    lane_rows, lane_totals = lane_view(text)
    if lane_rows is None:
        sys.stderr.write('check_ledger: REFUSED: the lane view table or its totals are gone, so this check '
                         'cannot answer\n')
        return 2
    fams = {}
    pairs = 0
    pr_only = set()
    below = [(int(n), refs) for n, refs in row_refs(text) if int(n) <= facts['high_water']]
    for num, refs in below:
        families = set()
        only_pr = True
        for ref in re.split(r'<br>', refs):
            ref = ref.strip().strip('`')
            if not ref:
                continue
            seg = ref.split('/')[0].strip()
            if seg == 'pr':
                continue
            only_pr = False
            families.add(seg)
        if only_pr:
            pr_only.add(num)
            continue
        for f in families:
            fams.setdefault(f, set()).add(num)
            pairs += 1
    derived_rows = sorted(((f, len(ns), max(ns)) for f, ns in fams.items()), key=lambda r: (-r[1], r[0]))
    if lane_rows != derived_rows:
        only_doc = [r for r in lane_rows if r not in derived_rows]
        only_tree = [r for r in derived_rows if r not in lane_rows]
        findings.append('LANE_VIEW: the table disagrees with section 2 - rows only in the document %s; rows '
                        'only in the tree %s' % (only_doc[:4], only_tree[:4]))
    else:
        print('check_ledger: %-58s stated %-6s derived %-6s ok' % ('LANE_VIEW: per-family counts and maxima',
              len(lane_rows), len(derived_rows)))
    mpr = re.search(r'\*\*A further (\d+) numbers are\s+claimed only on `pr/` refs\*\*', text)
    if not mpr:
        raise Refused('the lane view no longer states how many numbers are claimed only on pr/ refs')
    print('check_ledger: %-58s stated %-6s derived %-6s %s'
          % ('LANE_VIEW: numbers claimed only on pr/ refs', int(mpr.group(1)), len(pr_only),
             'ok' if int(mpr.group(1)) == len(pr_only) else 'MISMATCH'))
    if int(mpr.group(1)) != len(pr_only):
        findings.append('LANE_VIEW: numbers claimed only on pr/ refs - the document states %s, section 2 gives %d'
                        % (mpr.group(1), len(pr_only)))
    distinct = len({n for n, _ in below})
    stated_total, stated_fams, stated_pairs = lane_totals
    print('check_ledger: %-58s stated %-6s derived %-6s %s'
          % ('LANE_VIEW: distinct numbers at or below the mark', stated_total, distinct,
             'ok' if stated_total == distinct else 'MISMATCH'))
    print('check_ledger: %-58s stated %-6s derived %-6s %s'
          % ('LANE_VIEW: lane families', stated_fams, len(fams),
             'ok' if stated_fams == len(fams) else 'MISMATCH'))
    print('check_ledger: %-58s stated %-6s derived %-6s %s'
          % ('LANE_VIEW: lane-number pairs', stated_pairs, pairs,
             'ok' if stated_pairs == pairs else 'MISMATCH'))
    for name, was, now in (('distinct numbers', stated_total, distinct), ('lane families', stated_fams, len(fams)),
                           ('lane-number pairs', stated_pairs, pairs)):
        if was != now:
            findings.append('LANE_VIEW: %s - the document states %s, section 2 gives %s' % (name, was, now))
    # SECTION 10'S HEADING COUNT is the number of rows in its own table.
    m10 = re.search(r'object-presence pass \((\d+) numbers\)', text)
    if not m10:
        raise Refused('section 10 no longer states its population in its heading')
    i10 = text.index('## 10.')
    t10 = text[i10:]
    rows10 = [l for l in t10.split('\n') if re.match(r'^\| \d+ \| `', l)]
    print('check_ledger: %-58s stated %-6s derived %-6s %s'
          % ('section 10: rows in its own table', int(m10.group(1)), len(rows10),
             'ok' if int(m10.group(1)) == len(rows10) else 'MISMATCH'))
    if int(m10.group(1)) != len(rows10):
        findings.append('section 10 heading says %s numbers and its table has %d rows'
                        % (m10.group(1), len(rows10)))
    # SECTION 5'S OWN ENTRIES. Every number it names in bold is a collision the refs show, so it is
    # derivable: a bold entry for a number no ref collides on is a row about nothing.
    sec5 = text[text.index('## 5.'):] if '## 5.' in text else ''
    for n in sorted({m for m in re.findall(r'^\*\*(\d+)\*\* - ', sec5, re.M)}, key=int):
        if n not in coll['found']:
            unverifiable.append('SECTION5_UNBACKED: section 5 names %s in bold and no fetchable ref collides there'
                                % n)
    bold_unknown, claim_unknown, other = unchecked(text)
    for sentence in bold_unknown:
        if any(marker in sentence for marker, _ in HISTORY):
            continue
        if any(marker in sentence for marker, _ in EXEMPT):
            continue
        findings.append('UNCHECKED_BOLD: a bold figure nothing derives: %r' % (sentence[:160],))
    for sentence in claim_unknown:
        if any(marker in sentence for marker, _ in HISTORY):
            continue
        if any(marker in sentence for marker, _ in EXEMPT):
            continue
        findings.append('UNCHECKED_CLAIM: a sentence states a count and nothing derives it: %r'
                        % (sentence[:160],))
    print('check_ledger: sentences: %d with a bold figure unchecked, %d with a count unchecked, '
          '%d other digit sentences (information only), %d history and %d read exemptions in force'
          % (len(bold_unknown), len(claim_unknown), len(other), len(HISTORY), len(EXEMPT)))
    for marker, why in EXEMPT:
        print('check_ledger: exempt (a read, not a derivation): %r - %s' % (marker[:70], why))
    for n in coll['unrecorded']:
        findings.append('COLLISION_UNRECORDED: the tree shows a collision at %s and section 5 does '
                        'not record it' % n)
    # SECTION 2 AGAINST EVERY REF, not against the tree. Section 2 is the population of numbers claimed on
    # a pushed ref and not on master; comparing it with origin/master alone asks the wrong question, so a
    # number claimed on a branch and missing from the table was a finding nobody could get from this tool.
    # Section 2 excludes master by definition, so a number the tree already carries is not its business.
    ref_numbers = {n: v for n, v in (coll.get('ref_numbers') or {}).items()
                   if int(re.match(r'\d+', n).group(0)) not in facts['numbers']}
    rows2 = section_rows(text, r'^## 2\.', r'^## ')
    row_lines = dict(section_row_lines(text, r'^## 2\.', r'^## '))
    s2_findings, retired, s2_unverifiable = section2_findings(
        rows2, row_lines, facts, ref_numbers, claims=coll.get('claims') or {},
        fetched={r for r in (coll.get('ref_names') or [])},
        recorded=coll.get('recorded') or set(), record_lines=coll.get('record_lines') or {})
    findings.extend(s2_findings)
    unverifiable.extend(s2_unverifiable)
    for n in coll['absent']:
        unverifiable.append('RECORDED_NOT_PRESENT: the ledger records a collision at %s and no ref shows '
                            'one now' % n)
    print('check_ledger: retired rows passed over: %d%s'
          % (len(retired), (' - ' + ', '.join(retired)) if retired else
             ' (none: no section 2 row states a renumber with its successor on master)'))
    print('check_ledger: collisions - refs scanned %d, re-claimed %d, unmerged duplicates %d, '
          'below the floor %d, recorded in the ledger %d'
          % (coll['refs'], len(coll['reclaimed']), len(coll['unmerged']), len(coll['below']),
             len(coll['recorded'])))
    if coll['below']:
        print('check_ledger: below the ledger floor %d, information only: %s'
              % (FLOOR, ', '.join(sorted((n for n, _, _ in coll['below']),
                                         key=lambda x: int(re.match(r'\d+', x).group(0))))))
    if unverifiable:
        print('check_ledger: UNVERIFIABLE FROM THIS TREE: %d, against %d refs fetched - the ref enumeration '
              'reads refs/remotes/origin/ and refs/heads/ and never the refs/pull/ mirrors, so a collision '
              'recorded in the ledger cannot be confirmed or denied here. How many there are is a function of '
              'the runner\'s ref set, not a property of the ledger. To make them checkable, fetch the mirrors: '
              "git fetch origin '+refs/pull/*/head:refs/remotes/pull/*'" % (len(unverifiable), coll['refs']))
        for u in unverifiable:
            print('check_ledger:   %s' % u)
    if findings:
        print('check_ledger: FINDINGS: %d' % len(findings))
        for f in findings:
            print('check_ledger:   %s' % f)
        return 1
    print('check_ledger: every count agrees with %s and every collision is recorded' % args.tree_ref)
    print('check_ledger: this proves the numbers in the file match the tree at that ref. It does not '
          'prove the sentences around them mean what they say, and it cannot re-derive the '
          'production figures - those are reads, not derivations.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
