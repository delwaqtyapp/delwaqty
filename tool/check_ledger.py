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
  * THE BOLD FIGURES. Bold is how this document marks a figure it wants read, so every bold
    figure must be one this checker derives; one it cannot derive is UNCHECKED_BOLD. The figures
    it cannot derive are reads, not derivations, and every one of them is printed with its reason
    on every run, so an exemption is never invisible.

A NOTE ON THE VERSION LABEL. The document's own version number cannot be derived from its content: a file
saying "Version v245" is internally consistent with itself, and only the counts around it can show that it is
four cuts old. So the label is not compared with anything it cannot be compared with. What is checked is that
the blocks descend in number and in date as you read down the file, and that the block's two counts - numbers on
master, numbers only on refs - are what the tree and section 2 say today. Those counts are what make a stale
block visible, and they did: v249 still carried v245's 115 and 179.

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
import base64
import os
import re
import subprocess
import sys

FLOOR = 1002


class Refused(Exception):
    """The check cannot answer. Never a pass."""


def git(root, *args, **kw):
    run = subprocess.run(['git', '-C', root] + list(args), capture_output=True, text=True,
                         env=kw.get('env'))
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
    # Production's registry high-water, defaulted here because the gate must derive the same mark the
    # document states. 1406 was the value from the 2026-12-22 read; the read-only session of 2026-12-26
    # found 1434 over 736 rows at the 2027-01-02 09:00 EET read, so the default moved with the measurement again.
    # LEDGER_HIGH_WATER still overrides, and a run that needs a different mark should set it rather than edit this
    # line: the constant is the one figure here that comes from a live read, and a stale one makes the ledger agree
    # with itself while production has moved on. That is the blind spot this line has, and making it a read rather
    # than a constant is its own change.
    high_water = int(os.environ.get('LEDGER_HIGH_WATER', '1434'))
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


def section1_files(rows1, row_lines, facts):
    """Findings for the FILE each section 1 row names.

    Section 1's column header is `| # | file in the tree | state |`, so every row asserts two things:
    this number is in the tree, and this is the file carrying it there. Only the first was checked - a row
    could name a file that exists nowhere and stay green. Measured 2026-12-25: renaming a row's file to
    `1999_nonexistent_file.sql` exited 0, before and after the ref-visibility change.

    A row whose NUMBER is not on master is left to the existing check that already reports it; two
    findings for one defect is how a reader learns to skip both.

    WHY THIS IS NOT ROW_FILE_NOWHERE. That rule asks whether any readable ref carries the file. This one
    asks whether the tree does, because the column it reads is headed "file in the tree", and a LANDED
    row naming a file that exists only on a branch says the wrong thing about where the file is. The live
    shape of the difference: 1424_authority_reads_verified_region.sql is on #2207's branch and not on
    master, so a section 1 row naming it must be a finding here and no finding there.
    """
    findings = []
    basenames = facts.get('basenames') or set()
    by_number = {}
    for b in basenames:
        m = re.match(r'^(\d+)', b)
        if m:
            by_number.setdefault(m.group(1), b)
    for n in rows1:
        try:
            nn = int(re.match(r'\d+', str(n)).group(0))
        except AttributeError:
            continue
        if nn not in (facts.get('numbers') or set()):
            continue
        cells = row_cells(row_lines.get(n, ''))
        if len(cells) < 3:
            continue
        claimed = cells[1].strip()
        if not claimed:
            continue
        base = os.path.basename(claimed)
        m = re.match(r'^(\d+)', base)
        if m and m.group(1) != str(nn):
            findings.append('SECTION1_FILE_NUMBER: the row for %s names %s, whose number is %s'
                            % (n, base, m.group(1)))
            continue
        if base not in basenames:
            carried = by_number.get(str(nn))
            findings.append('SECTION1_FILE: the row for %s is a LANDED row and the file it names, %s, is '
                            'not in the tree; the tree carries %s for that number'
                            % (n, base, carried if carried else 'no file'))
    return findings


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
    stated['sec1'] = int(one(r'^## 1\. IN THE TREE at or above 1002 \((\d+) numbers\)',
                             'section 1\'s count'))
    stated['sec2'] = int(one(r'^## 2\. CLAIMED on pushed refs, not in the tree \((\d+) numbers\)',
                             'section 2\'s count'))
    stated['sec9'] = int(one(r'^## 9\. RETIRED ROWS - asserted, then withdrawn \((\d+)\)',
                             'section 9\'s count'))
    m = re.search(r'\*\*(\d+) migrations? in the tree above production\'s high-water of (\d+):\s*([^*]+)\*\*', text)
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
    # THE DASHED LIST. The parity paragraph states the same set twice: once in the sentence that says
    # what "sits above the mark today as claims", and once between the dashes here. Only the sentence was
    # parsed, so #2245 went green with a right count over a wrong list - the copy nothing read was the
    # copy that was wrong. Same tolerance as above_mark_claim (commas, spaces, the "and" before the last
    # number) so the two readings cannot drift apart, and no list at all is a refusal, not a pass.
    plist = parity_list_claim(text)
    if plist is None:
        raise Refused('the parity paragraph no longer names the numbers above the high-water, so this '
                      'check cannot answer')
    stated['parity_list'] = plist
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
    m = re.search(r'\*\*(?:The split is )?(\d+) numbers (?:on master|in the tree) and (\d+) only on refs\*\*', text)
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


def unseen_refs(cell_text, visible, prose=False):
    """The refs a row names that this tree does not carry.

    A ref column is a list of names - pr/1423, lane/x, master - and `visible` is what the checkout
    actually has. A name that is not in it was not looked at, which is a fact about the checkout and not
    about the ledger. On 2026-12-25 a CI checkout carrying 16 refs reported 177 section 2 rows as
    SECTION2_UNBACKED and 13 recorded collisions as RECORDED_NOT_PRESENT; the same tree in a full clone
    showed every one of them. The distinction existed here already and was applied only when a row
    literally named a pr/ ref, so a branch-named row fell through to "the ledger invented this".
    """
    # A ref CELL is a list of names separated by commas or <br>. PROSE - a section 5 record, or a bold
    # section 5 entry - is a sentence, and splitting a sentence on commas yields prose fragments, every one
    # of which is "not in this tree" and would make the row unverifiable no matter what it named. That is a
    # false negative that hides findings, which is why prose is read for backticked refs only.
    named = [] if prose else [x.strip() for x in re.split(r'<br\s*/?>|,', cell_text or '') if x.strip()]
    # A section 2 row names its refs in a cell; a section 5 record names them in backticks inside prose.
    # Both are refs, and a ref this tree does not carry was not looked at either way: three collisions
    # (1286, 1314, 1354) stayed reported as absent until the RECORD was read for refs too, because their
    # rows are LANDED rows with no ref column and the ref lives only in the record.
    for tok in re.findall(r'`([^`]+)`', cell_text or ''):
        tok = tok.strip()
        if not tok or tok.endswith('.sql') or ' ' in tok:
            continue
        if '/' in tok or re.match(r'^pr/\d+$', tok):
            named.append(tok)
    return [r for r in named if r not in visible]


def section5_unbacked(sec5, found, visible):
    """(findings, unverifiable) for the numbers section 5 names in bold.

    A bold entry claims a ref collides at that number. An entry whose own text names a ref this tree
    does not carry was not looked at: 1347 was reported as "a row about nothing" for that reason
    alone, on a checkout that carried 16 refs.
    """
    findings, unverifiable = [], []
    # The entry's own text is read for refs the same way a record is: an entry whose ref this tree does
    # not carry was not looked at, and 1347 was reported as a row about nothing for exactly that reason.
    sec5_entries, cur = {}, None
    for ln in sec5.splitlines():
        m5 = re.match(r'^\*\*(\d+)\*\* - ', ln)
        if m5:
            cur = m5.group(1)
            sec5_entries[cur] = ln
        elif cur is not None:
            if ln.strip() == '':
                cur = None
            else:
                sec5_entries[cur] = sec5_entries[cur] + ' ' + ln
    for n in sorted(sec5_entries, key=int):
        if n in found:
            continue
        unseen5 = unseen_refs(sec5_entries[n], visible, prose=True)
        if unseen5:
            unverifiable.append('SECTION5_UNVERIFIABLE: section 5 names %s in bold, and the ref it names (%s) '
                                'could not be fetched in this run - the entry was not checked, and it is not '
                                'reported as absent' % (n, ', '.join(sorted(set(unseen5)))))
        else:
            findings.append('SECTION5_UNBACKED: section 5 names %s in bold and no fetchable ref collides there'
                            % n)
    return findings, unverifiable


def collision_absence(absent, refs_by_number, unreachable, visible, records=None):
    """(findings, unverifiable) for a recorded collision that no visible ref shows."""
    findings, unverifiable = [], []
    records = records or {}
    for n in absent:
        cell = refs_by_number.get(n, '')
        record = records.get(n, '')
        needed = [r for r in re.findall(r'pr/\d+', cell + ' ' + record) if r in unreachable]
        unseen = unseen_refs(cell, visible) + unseen_refs(record, visible, prose=True)
        if needed or unseen:
            unverifiable.append('COLLISION_UNVERIFIABLE: the ledger records a collision at %s and the ref '
                                'it names (%s) could not be fetched in this run - the collision was not '
                                'looked for, and its absence is not reported'
                                % (n, ', '.join(sorted(set(needed or unseen)))))
        else:
            findings.append('RECORDED_NOT_PRESENT: the ledger records a collision at %s and no ref shows '
                            'one now' % n)
    return findings, unverifiable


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
        # A claim is refuted only by the refs it names, and only when this tree can see all of them. One
        # unfetched mirror is enough to leave the row unanswered rather than wrong: 1267's row names three
        # pr/ mirrors and one branch, and the branch carries a DIFFERENT file at that number - a finding
        # here would be the checker inventing a fact about refs it cannot read.
        if visible != set(refs):
            unverifiable.append('SECTION2_ROW_REF: the row for %s names %s on %s, and this tree fetches %s'
                                % (n, f, ', '.join(refs),
                                   ('only ' + ', '.join(sorted(visible))) if visible else 'none of those refs'))
            continue
        findings.append('SECTION2_ROW_REF: the row for %s names %s on %s, and those refs do not carry that '
                        'file' % (n, f, ', '.join(refs)))
    if state.lower().startswith('claim stands') and n in recorded:
        # The record for the number can BE the resolution - section 4 explains 1176 and names the two scratch
        # refs the section 2 row lists. What is missing is a row that says the claim stands at a number the
        # ledger records as a collision, where the record says nothing about this row's file or refs.
        rec = record_lines.get(n, '')
        if not (any(f in rec for f in files) or any(r in rec for r in refs)):
            findings.append('SECTION2_RESOLUTION: the row for %s says the claim stands, the ledger records a '
                            'collision or a vacation at that number, and the record names none of this row\'s '
                            'files or refs' % n)
    return findings, unverifiable


def section2_findings(rows2, row_lines, facts, ref_numbers, claims=None, fetched=None,
                      recorded=None, record_lines=None, unreachable=None, foreign=None, notes=None):
    """(findings, retired, unverifiable) for section 2 against every ref and against the tree.

    `foreign` is the numbers carried only by branches that are neither the tree nor the branch under test,
    and `notes` is a list the caller passes in: a gap in one of those is appended there instead of to
    `findings`, so it is reported on the run and does not fail it. The branch that owns a gap still fails
    on itself, because its number is not in `foreign`.

    Lifted out of main() because the retired-row rule lived there and no self-test case could reach it:
    a rule nothing exercises is a rule that gets edited blind, and this one had already been widened once
    by accident.
    """
    findings, retired, unverifiable = [], [], []
    claims = claims or {}
    fetched = fetched or set()
    recorded = recorded or set()
    record_lines = record_lines or {}
    unreachable = unreachable or {}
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
                # A ref this tree could not fetch is not absence - it is unverifiable, and the two are
                # reported with different words, because "the ledger invented this row" and "this run
                # could not look" are different claims.
                needed = [r for r in re.findall(r'pr/\d+', line) if r in unreachable]
                cells_unseen = row_cells(line)
                unseen = unseen_refs(cells_unseen[2] if len(cells_unseen) >= 4 else '', fetched)
                if needed or unseen:
                    unverifiable.append('SECTION2_UNVERIFIABLE: section 2 lists %s, and the ref it names (%s) '
                                        'could not be fetched in this run - this row was not checked, and it '
                                        'is not reported as absent'
                                        % (n, ', '.join(sorted(set(needed or unseen)))))
                else:
                    findings.append('SECTION2_UNBACKED: section 2 lists %s, and no fetchable ref carries a file '
                                    'at that number' % n)
            continue
        # The number is taken; the row still has to be true about the file and the ref it names.
        row_findings, row_unverifiable = section2_row_checks(n, line, claims, fetched, recorded,
                                                              record_lines)
        findings.extend(row_findings)
        unverifiable.extend(row_unverifiable)
    foreign = foreign or {}
    for n in sorted(set(ref_numbers) - set(rows2), key=lambda x: int(re.match(r'\d+', x).group(0))):
        f, r = ref_numbers[n]
        if notes is not None and n in foreign:
            # NOT THIS BRANCH'S GAP. The number is on a pushed branch, section 2 has no row for it, and the
            # branch that carries it is not the one under test - so the sentence is true, the run under
            # test is not the place to fail it, and the branch it names is where it belongs.
            ff, fr = foreign[n]
            notes.append('SECTION2_MISSING_ELSEWHERE: %s carries %s at %s and section 2 has no row for it - '
                         'that is the gap of the branch named here, not of the branch under test'
                         % (fr, ff, n))
            continue
        findings.append('SECTION2_MISSING: %s carries %s at %s and section 2 has no row for it'
                        % (r, f, n))
    return findings, retired, unverifiable


COLLISION_TOTAL = re.compile(r'\*\*(\d+) collisions\*\*,\s*in three\s+parts\s*-\s*(.*?)\n\s*\n', re.S)


def collision_total(text):
    """(total, [(label, stated, names)], section 5 text) from the one printed collision total.

    The total is printed once so that a reader does not have to add three sections, and nothing compared
    it with the sections it summarises: 15 was printed where the rows made 18, and a person reading
    carefully found it - the mechanism that fails when the person is busy. This reads what the sentence
    says so compare() can derive the same figures from the lists it names and from the entries below.
    """
    i = text.find('## 5.')
    if i < 0:
        raise Refused('section 5 is gone, so the collision total cannot be checked')
    j = text.find('## 6.', i)
    sec5 = text[i:j if j > 0 else len(text)]
    m = COLLISION_TOTAL.search(sec5)
    if not m:
        raise Refused('the printed collision total is gone, so this check cannot answer')
    total = int(m.group(1))
    tail = re.sub(r'\s+', ' ', m.group(2))
    parts = []
    for part in re.finditer(r'\*\*(\d+)\*\*\s*([^(*]*?)\(([^)]*)\)', tail):
        names = re.findall(r'\b(\d{3,4}[a-z]?)\b', part.group(3))
        parts.append((part.group(2).strip()[:44], int(part.group(1)), names))
    if len(parts) != 3:
        raise Refused('the collision total no longer names three parts, so this check cannot answer')
    return total, parts, sec5


def compare(text, stated, facts, tree_ref='origin/master'):
    """Every comparison, with the command that derives it. Returns (checks, findings)."""
    checks, findings = [], []
    # The ref these figures were derived from, named as it was read. A default run reads origin/master
    # and the CI step reads HEAD, so a label hardcoded to either one names a tree the other run did not
    # read - the same defect with the polarity flipped.
    tree_label = 'master' if tree_ref in ('origin/master', 'master') else tree_ref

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
    # ...and the file each row names, not only the number it spends.
    findings.extend(section1_files(rows1, dict(section_row_lines(text, r'^## 1\.', r'^## ')), facts))
    check('version block: numbers on %s' % tree_label, stated['block_master'], len(facts['numbers_above_floor']),
          "the tree's distinct numbers at or above 1002")
    check('version block: numbers only on refs', stated['block_refs'], len(rows2), 'rows in section 2')
    check('section 2 heading vs its rows', stated['sec2'], len(rows2), 'rows in section 2')
    on_master = sorted({int(n) for n in rows2} & facts['numbers'])
    if on_master:
        findings.append('section 2 lists %s, which IS on the tree - those rows belong in section 1'
                        % on_master)

    # THE TOTAL AGAINST ITS OWN PARTS AND ITS OWN ROWS. Three comparisons, all derivable from the document:
    # each part's bold figure against the numbers named in its own list, the total against the sum of the
    # three, and every collision entry below against the numbers the total counted.
    coll_total, coll_parts, sec5 = collision_total(text)
    for label, stated_part, names in coll_parts:
        check('COLLISION_PART: %s' % label, stated_part, len(names),
              "the numbers named in that part's own list")
    check('COLLISION_TOTAL: the printed total', coll_total,
          sum(p for _, p, _ in coll_parts), 'the sum of the three parts it names')
    named = [n for _, _, names in coll_parts for n in names]
    if len(named) != len(set(named)):
        findings.append('COLLISION_TOTAL: %s is counted in more than one part'
                        % sorted({n for n in named if named.count(n) > 1}))
    entries = re.findall(r'^(?:- )?\*\*(\d+[a-z]?)\*\*', sec5, re.M)
    uncounted = sorted({n for n in entries} - set(named))
    if uncounted:
        findings.append('COLLISION_TOTAL: section 5 lists %s as a collision and the printed total does '
                        'not count them' % uncounted)
    check('section 9 heading vs its rows', stated['sec9'], len(rows9), 'rows in section 9')
    # DERIVED FROM THE TREE, not from the sentence. Until this was fixed the "derived" column here was
    # len(above_list) - the length of the list printed in the same sentence - so the line read "stated 6
    # derived 6 ok" while saying nothing about the tree. A check whose two sides are the same sentence is
    # not a check: it agrees with whoever wrote it, which is the 202-row failure in miniature.
    check('THE LINE: migrations above the high-water',
          stated['above_n'], len(facts['above_high_water']),
          "git ls-tree -r --name-only <tree-ref> supabase/migrations/ | sed 's#.*/##' "
          "| grep -E '^[0-9]' | awk -F_ '{ n = $1; sub(/[^0-9].*$/, \"\", n); if (n + 0 > %d) print n }' "
          "| sort -n -u | wc -l" % stated['above_hw'])
    # And the sentence against itself: a count that does not match the list beside it is a typo in the
    # sentence. This is internal consistency only - it says nothing about the tree, and the label says so.
    check('THE LINE: its count vs the numbers it lists (internal, not the tree)',
          stated['above_n'], len(stated['above_list']), 'the numbers listed in that sentence')
    check('THE LINE: the high-water it names', stated['above_hw'], facts['high_water'],
          'the high-water this run was given (LEDGER_HIGH_WATER, default 1434)')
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
    # THE LIST, not only the count. A count can be right over a wrong list, which is exactly what #2245
    # shipped, so the set is compared as a set and printed as one.
    above_derived = sorted(int(n) for n in rows2 if int(n) > facts['high_water'])
    check('PARITY: the numbers it names above the high-water', stated['parity_list'], above_derived,
          'section 2 rows whose number is above the high-water, as a set')
    # THE TWO COPIES AGAINST EACH OTHER. The document states this set twice; a document that states one
    # fact twice should have the two statements check each other. When they differ both lists are printed,
    # because a reader cannot tell which copy is wrong from a count.
    mark_stated = above_mark_claim(text)
    if mark_stated is not None and mark_stated != stated['parity_list']:
        findings.append('THE TWO COPIES of the set above the high-water disagree: the "sits above the '
                        'mark" sentence names %s; the parity paragraph names %s'
                        % (mark_stated, stated['parity_list']))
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


def fetch_pr_ref(root, num, local):
    """One shallow fetch of the exact pull-request ref the ledger names, and nothing else.

    The analyze job checks out with persist-credentials: false, deliberately - a token written into
    .git/config outlives the step that needed it. So the credential is supplied to this one command as
    an http header, the token never appears in a URL, git is left unconfigured afterwards, and the only
    thing written is refs/remotes/origin/pr/<n>. Without a token the fetch falls back to whatever
    credentials the checkout left, and a failure there is reported as unverifiable rather than absent.
    """
    spec = '+refs/pull/%d/head:%s' % (num, local)
    # The token is in this command's argv, so anything that echoes argv or headers is a leak: git's own
    # trace variables print both. They are stripped for this one call rather than trusted to be unset,
    # and stderr is captured by git() and never printed - a failed fetch reports which ref failed in
    # words, not the command that ran.
    env = {k: v for k, v in os.environ.items()
           if not (k.startswith('GIT_TRACE') or k in ('GIT_CURL_VERBOSE', 'GIT_HTTP_DEBUG'))}
    tok = os.environ.get('GITHUB_TOKEN') or os.environ.get('GH_TOKEN')
    if tok:
        rc, out = git(root, 'remote', 'get-url', 'origin')
        m = re.match(r'https?://(?:[^@/]+@)?github\.com/([^/]+/[^/]+?)(?:\.git)?/?$', (out or '').strip()) if rc == 0 else None
        if m:
            header = base64.b64encode(('x-access-token:%s' % tok).encode()).decode()
            return git(root, '-c', 'http.https://github.com/.extraheader=AUTHORIZATION: basic %s' % header,
                       'fetch', '--no-tags', '--depth=1', 'origin', spec, env=env)
    return git(root, 'fetch', '--no-tags', '--depth=1', 'origin', spec, env=env)


def foreign_claims(claims, refs, tree_ref, head_ref, tree_base=None):
    """{number: (file, ref)} for numbers carried only by branches that are neither the tree nor the one under test.

    WHOSE GAP IS IT. A number a pushed branch carries and section 2 does not is a gap in that branch's pull
    request, not in the one this run is testing - but the finding used to be raised against whichever run
    happened to be executing, so a branch that pushed a migration a few minutes before its ledger row
    reddened every other pull request for as long as the gap lasted. Twice in one night, 1425 and 1430, and
    in both cases the pull request that went red was one that had nothing to do with it.

    The tree's own numbers are in scope by identity, not by its name. A tree ref that is not a ref name -
    `HEAD`, which is what the CI step passes - is carried by no ref in the enumeration, so without
    `tree_base` every number the tree carries and a branch also carries would read as another branch's.
    That is the same fail-open the 1700 case below was written for, one invocation away.

    The attribution is the fix, not the detection, and it is only made when there is a branch to attribute
    to. With no head ref - a push to master, or a local run - this returns nothing, so every number stays in
    scope and a gap is failed rather than noted: a run that cannot say whose gap it is must not quietly
    stop failing it. The same holds when the head ref names a branch this checkout does not carry. Both
    cases are covered in self_test, because the first version of this function got the empty case wrong in
    exactly that direction and nothing exercised it.
    """
    def short_of(r):
        # The tree ref arrives as `origin/master` and the refs arrive as full refnames, so both forms have to
        # land on the same short name - otherwise the tree is never in scope and every number the tree itself
        # carries reads as another branch's. Caught by the 1700 case below, which is why that case exists.
        r = r.replace('refs/remotes/origin/', '').replace('refs/heads/', '')
        return r[len('origin/'):] if r.startswith('origin/') else r
    head_ref = (head_ref or '').strip()
    head_short = None
    if head_ref:
        for r in refs:
            if short_of(r) == head_ref:
                head_short = short_of(r)
                break
    if head_short is None:
        return {}
    tree_short = short_of(tree_ref)
    foreign = {}
    for n, files in claims.items():
        if int(re.match(r'\d+', n).group(0)) < FLOOR:
            continue
        if tree_base and n in tree_base:
            continue
        carriers = {s for rs in files.values() for s in rs}
        if tree_short in carriers or head_short in carriers:
            continue
        if carriers:
            foreign[n] = (sorted(files)[0], sorted(carriers)[0])
    return foreign


def run_head_ref():
    """The ref this run is about: the pull request's head when there is one, else the ref that was pushed.

    GITHUB_HEAD_REF is set only on pull_request events, and on a push it is empty. Handing it alone to
    foreign_claims meant a push run arrived with no head at all, and with no head the attribution returns
    nothing - so every number a pushed branch carried read as unattributable on master. Measured 31 Dec:
    section 2 holds 204 such numbers, and 1444 was the first one to fire, reding Analyze & Format on every
    master push since the 1444 branch opened while check_ledger passed on every head of that branch.
    GITHUB_REF_NAME on a push is the branch that was pushed, which is the tree this run is reading.
    """
    return (os.environ.get('GITHUB_HEAD_REF') or os.environ.get('GITHUB_REF_NAME') or '').strip()


def collisions(root, ref, ledger_text):
    """One number, one file, across every ref - and section 5 read back against it."""
    rc, out = git(root, 'for-each-ref', '--format=%(refname)', 'refs/remotes/origin/', 'refs/heads/')
    if rc != 0:
        raise Refused('cannot list refs in %s' % root)
    refs = [r for r in out.splitlines() if r]
    if not refs:
        raise Refused('no refs in %s - refusing rather than reporting clean' % root)
    # The document names the refs its rows are claimed on, and a pr/ ref is not in the enumeration above.
    # Fetching every pull request head to satisfy a cross-check would be slow enough to be disabled the
    # first time it mattered, so exactly the refs the rows name are fetched and nothing wider. A ref that
    # cannot be fetched is not absence - it is unverifiable, and the two are reported with different words,
    # because "the ledger invented thirteen rows" and "this run could not look" are different claims.
    unreachable = {}
    pr_named = sorted({int(m) for _, cell in row_refs(ledger_text) for m in re.findall(r'pr/(\d+)', cell)})
    for num in pr_named:
        name = 'pr/%d' % num
        local = 'refs/remotes/origin/%s' % name
        if local in refs or ('refs/heads/%s' % name) in refs:
            continue
        rc2, _ = git(root, 'rev-parse', '--verify', '--quiet', local)
        if rc2 != 0:
            rc2, _ = fetch_pr_ref(root, num, local)
        if rc2 == 0:
            refs.append(local)
        else:
            unreachable[name] = num
    # The ref set this run actually read, split the way the enumeration builds it, so the count printed at
    # the end can say WHAT it counted: a bare "refs scanned 2109" is satisfied by any population, and two
    # checkouts of the same repo printed 2109 and 4149.
    origin_count = len([r for r in refs if r.startswith('refs/remotes/origin/')])
    head_count = len([r for r in refs if r.startswith('refs/heads/')])
    pr_fetched = len([num for num in pr_named if ('refs/remotes/origin/pr/%d' % num) in refs])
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
        short = r.replace('refs/remotes/origin/', '').replace('refs/heads/', '')
        for f in files:
            m = re.match(r'^(\d+[a-z]?)_', f)
            if m:
                claims.setdefault(m.group(1), {}).setdefault(f, []).append(short)
    reclaimed, unmerged, below = [], [], []
    for n, files in claims.items():
        distinct = set(files)
        floor_bucket = (reclaimed if int(re.match(r'\d+', n).group(0)) >= FLOOR else below)
        # The shape decides the bucket, not the floor alone. Choosing the bucket first and then
        # appending both shapes to it put every unmerged duplicate into `reclaimed`, so `unmerged`
        # was never populated - 17 re-claimed and 0 unmerged on a tree where the split is 3 and 14.
        if n in base:
            others = distinct - {base[n]}
            if others:
                floor_bucket.append((n, base[n], sorted(others)))
        elif len(distinct) > 1:
            (unmerged if int(re.match(r'\d+', n).group(0)) >= FLOOR else below).append(
                (n, None, sorted(distinct)))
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
    # run_head_ref() rather than GITHUB_HEAD_REF alone: on a push that variable is empty, and with no
    # head the attribution is empty too, so master could never say a number belonged to a branch.
    foreign_numbers = foreign_claims(claims, refs, ref, run_head_ref(), base)
    return {'refs': len(refs), 'unreachable': unreachable, 'foreign_numbers': foreign_numbers,
            'origin_count': origin_count, 'head_count': head_count,
            'pr_named': len(pr_named), 'pr_fetched': pr_fetched,
            'reclaimed': reclaimed, 'unmerged': unmerged, 'below': below,
            'recorded': recorded, 'record_lines': record_lines, 'found': found,
            'ref_numbers': ref_numbers, 'claims': claims,
            'ref_names': [r.replace('refs/remotes/origin/', '').replace('refs/heads/', '') for r in refs],
            'unrecorded': sorted(found - recorded), 'absent': sorted(asserted - found)}


# Every regex that states a figure this checker derives. A BOLD figure that no pattern covers is a finding:
# bold is how this document marks a number it wants read, so a bold number nothing derives is a claim with no
# source - and the version block and the "above the mark" sentence both hid there for four cuts.
KNOWN_PATTERNS = [
    r'IN THE TREE at or above 1002 \(\d+ numbers\)',
    r'CLAIMED on pushed refs, not in the tree \(\d+ numbers\)',
    r'^## 9\. RETIRED ROWS - asserted, then withdrawn \(\d+\)',
    r'\*\*\d+ migrations? in the tree above production',
    r'\*\*\d+\s+of the\s+\d+\s+pushed-ref claims',
    r'\*\*(?:The split is )?\d+ numbers (?:on master|in the tree) and \d+ only on refs\*\*',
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
    r'at or below \d+ and the highest of them',
    r'object-presence pass \(\d+ numbers\)',
    r'\*\*A further \d+ numbers are\s+claimed only on `pr/` refs\*\*',
    r'the count of distinct numbers the lane holds at or below \d+',
]

# Figures this checker cannot re-derive because they are READS - a production query, or a sum a person
# made once. Each is printed by every run with its reason, so an exemption is never invisible.
EXEMPT = (
    ('**The right side is owed**',
     'the owed count is the one figure no session has measured; the 731 is a production read dated in its sentence and the 553/552 are derived by section 10'),
    ('**the 215 is a 1406-mark',
     'a carried figure named as carried in the sentence, with the reason it cannot be assumed to hold'),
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
    ('is the earlier read, the one whose figure this line carried until today',
     'a production read of 2026-12-26 09:15 EET, dated in its own sentence: the header names the drift as this older '
     'read against the 2027-01-02 one, so its 731 and 1422 are history rather than live figures'),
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


def parity_list_claim(text):
    """The set the parity paragraph names between the dashes, [] when it says none are above, None when
    it names no list at all.

    The tolerance is above_mark_claim's, deliberately: the same set stated twice in one document should be
    read by one reading rule. A second, slightly different rule is how two copies of a fact stop agreeing
    while both look right.
    """
    m = re.search(r'high-water of \d+\s*-\s*([\d][\d,\s and]*?)\s*-\s*and the remaining', text)
    if m:
        return sorted({int(x) for x in re.findall(r'\d+', m.group(1))})
    if re.search(r'\*\*0\*\*\s+of them (?:is|are) above', text):
        return []
    return None


def row_refs(text):
    """(number, refs cell) for every row of section 2."""
    start = text.index('## 2. CLAIMED on pushed refs, not in the tree')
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
             # The fixture's own tree carries the files its section 1 rows name: the rows assert a file
             # as well as a number, so a fixture with no files would be a ledger that does not agree.
             'basenames': {'a.sql', 'b.sql', 'c.sql'}, 'numbers': {1002, 1003, 1004, 1407}}

    good = """# T
Version v250. Cut 2026-12-22 13:45 EET by the keeper. Supersedes v249.
**The split is 3 numbers on master and 1 only on refs**.

## 1. IN THE TREE at or above 1002 (3 numbers)

| # | file in the tree | state |
|---|---|---|
| 1002 | a.sql | LANDED |
| 1003 | b.sql | LANDED |
| 1004 | c.sql | LANDED |

## 2. CLAIMED on pushed refs, not in the tree (1 numbers)

| # | file | ref | state |
|---|---|---|---|
| 1500 | d.sql | lane/x | claim stands |

**1 migrations in the tree above production's high-water of 1406: 1407.** and **0 of the 1 pushed-ref claims
1500 sits above the mark today as claims.
## Parity, second half

**1** numbers at or above 1002 exist only on pushed refs and never on master. **1** of them is above
production's high-water of 1406 - 1500 - and the remaining **0** are at or below it, which is the consequence
stated under THE LINE.

and **7 - 2 = 5 = 7 - 2** identity, and it holds **10** `.sql` files. **8** of them carry a number at or below 1406 across **8**
distinct numbers, and it is **7 files over 7 distinct numbers**, and the object-presence scan read **7** files.

## 5. Collisions, resolved by main's rule of 2026-12-19 21:39

The total, printed once so that a reader does not have to add three sections: **2 collisions**, in three
parts - **1** resolved by the rule in this section (1500), **1** that master already holds under a different
name in 5b (1600), and **0** in 5c (none).

**1500** - HOLDS: `1500_a.sql` on `lane/x`.
- **1600** - master `1600_b.sql`; another file on `lane/y`.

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
    bad = good.replace('## 1. IN THE TREE at or above 1002 (3 numbers)',
                       '## 1. IN THE TREE at or above 1002 (4 numbers)')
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
            broken = good.replace('## 2. CLAIMED on pushed refs, not in the tree (1 numbers)',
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

    # THE LINE'S COUNT AGAINST THE TREE, not against its own list. The case is a sentence that is
    # internally perfect - it says 2 and lists two numbers - and wrong about the tree, which holds one.
    # Before this case existed the checker printed "stated 2 derived 2 ok" for it, because the derived
    # side was the length of the list in the same sentence.
    bad_line = good.replace('**1 migrations in the tree above production\'s high-water of 1406: 1407.**',
                            '**2 migrations in the tree above production\'s high-water of 1406: 1407 and 1408.**')
    if bad_line == good:
        failures.append('the THE-LINE case could not be built: its sentence is not in the fixture')
    else:
        _, findings = compare(bad_line, parse_counts(bad_line), facts)
        if not any('THE LINE: migrations above the high-water' in f for f in findings):
            failures.append('a THE-LINE count that disagrees with the tree must be a finding naming that '
                            'check, got: %s' % findings)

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

    # THE DASHED LIST. The parity paragraph names the same set the "sits above the mark" sentence does,
    # and only the sentence was parsed: #2245 went green with a right count over a wrong list. Two checks
    # come out of that - the list against section 2, and the two copies against each other.
    bad6 = good.replace('1406 - 1500 - and the remaining', '1406 - 1500 and 1408 - and the remaining')
    if bad6 == good:
        failures.append('the dashed-list case could not be built: the parity list is not in the fixture')
    else:
        _, findings = compare(bad6, parse_counts(bad6), facts)
        if not any('PARITY: the numbers it names above the high-water' in f for f in findings):
            failures.append('a wrong dashed list in the parity paragraph should be a finding, got: %s'
                            % findings)
        if not any('THE TWO COPIES' in f for f in findings):
            failures.append('two copies naming different sets should print both lists, got: %s' % findings)

    # BOTH COPIES WRONG THE SAME WAY. A check that only compares the copies agrees with them; here they
    # agree with each other and disagree with section 2, so only the set check can catch it.
    bad7 = bad6.replace('1500 sits above the mark today', '1500 and 1408 sit above the mark today')
    _, findings = compare(bad7, parse_counts(bad7), facts)
    if not any('PARITY: the numbers it names above the high-water' in f for f in findings):
        failures.append('two copies that agree with each other and not with section 2 must still be a '
                        'finding, got: %s' % findings)
    if any('THE TWO COPIES' in f for f in findings):
        failures.append('two copies that agree should not be reported as disagreeing, got: %s' % findings)

    # A PARITY PARAGRAPH WITH NO LIST IS A REFUSAL, NOT A PASS, and one that says nothing is above it
    # names the empty set rather than refusing.
    try:
        parse_counts(good.replace('1406 - 1500 - and the remaining', '1406, and the remaining'))
        failures.append('a parity paragraph with no dashed list should refuse, got a parse')
    except Refused:
        pass
    zero = ('**0** of them are above production\'s high-water of 1406 - and the remaining **0** are at or '
            'below it')
    if parity_list_claim(zero) != []:
        failures.append('a paragraph saying none are above should name the empty set, got %r'
                        % (parity_list_claim(zero),))

    # and a parity paragraph that is gone is a refusal, not a pass
    broken_parity = good.replace('**1** numbers at or above 1002 exist only on pushed refs',
                                 'the pushed refs hold some numbers')
    try:
        parse_counts(broken_parity)
        failures.append('a ledger with no parity sentence should refuse, got a parse')
    except Refused:
        pass

    # THE RETIRED-ROW RULE. It lived in main(), where no case could reach it, so the self-test proved
    # everything about this checker except the rule the port adds.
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
    # existed somewhere. These four cases are the two comparisons and the two ways a row can be honest.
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

    s2_line_unfetched = {'1300': '| 1300 | 1300_wanted.sql | pr/1424 | claim stands |'}
    got, retired, unv = section2_findings(['1300'], s2_line_unfetched, s2_facts, s2_backed,
                                          claims=s2_claims, fetched={'lane/x'}, recorded=set())
    if got or not any('SECTION2_ROW_REF' in u for u in unv):
        failures.append('a row whose only named refs this tree does not fetch should be unverifiable and '
                        'not a finding, got %s / %s' % (got, unv))

    # THE NUMBER IS ON NO VISIBLE REF, and the row names a ref this checkout does not carry. That is the
    # shape of every section 2 row in a tree with no branch refs: measured 2026-12-25 at #2198, a CI
    # checkout carrying 16 refs reported 177 rows as UNBACKED and the same tree in a full clone showed
    # every one. Unverifiable, never absent - and the control beside it keeps the finding for a row that
    # names a ref this tree can see.
    s2_line_absent_ref = {'1300': '| 1300 | 1300_wanted.sql | lane/not-in-this-tree | claim stands |'}
    got, retired, unv = section2_findings(['1300'], s2_line_absent_ref, s2_facts, {},
                                          claims=s2_claims, fetched={'lane/x'}, recorded=set())
    if got or not any('SECTION2_UNVERIFIABLE' in u for u in unv):
        failures.append('a row whose number is on no visible ref and whose ref this tree does not carry '
                        'should be unverifiable and not a finding, got %s / %s' % (got, unv))

    s2_line_absent_visible = {'1300': '| 1300 | 1300_wanted.sql | lane/x | claim stands |'}
    got, retired, unv = section2_findings(['1300'], s2_line_absent_visible, s2_facts, {},
                                          claims=s2_claims, fetched={'lane/x'}, recorded=set())
    if not any('SECTION2_UNBACKED' in f for f in got):
        failures.append('a row whose number is on no visible ref and whose ref this tree carries should '
                        'still be a finding, got %s' % (got,))

    # WHOSE GAP IS IT. A number only another branch carries is a note, and the control beside it keeps the
    # finding for the same number with no attribution - without that control the new path could excuse a gap
    # the branch under test really has, which is the whole thing the check exists to catch.
    s2_foreign_claims = {'1500': {'1500_elsewhere.sql': ['muse/somewhere-else']}}
    s2_foreign_backed = {'1500': ('1500_elsewhere.sql', 'muse/somewhere-else')}
    s2_foreign = {'1500': ('1500_elsewhere.sql', 'muse/somewhere-else')}
    notes = []
    got, retired, unv = section2_findings([], {}, s2_facts, s2_foreign_backed, claims=s2_foreign_claims,
                                          fetched={'muse/somewhere-else'}, recorded=set(),
                                          foreign=s2_foreign, notes=notes)
    if got or not any('SECTION2_MISSING_ELSEWHERE' in n for n in notes):
        failures.append('a missing row for a number only another branch carries should be a note and not a '
                        'finding, got %s / %s' % (got, notes))
    notes = []
    got, retired, unv = section2_findings([], {}, s2_facts, s2_foreign_backed, claims=s2_foreign_claims,
                                          fetched={'muse/somewhere-else'}, recorded=set(), notes=notes)
    if not any('SECTION2_MISSING' in f for f in got) or notes:
        failures.append('the same missing row with no attribution should still be a finding and not a note, '
                        'got %s / %s' % (got, notes))

    # WHOSE GAP IS IT, at the level that decides it. The first version of this returned every branch-only
    # number as foreign even when there was no head ref, so a push run would have stopped failing a gap it
    # had always failed - the sentence said one thing and the code did the other, and no case exercised the
    # empty one. These four pin the direction: attributable -> note, and no attribution -> fail.
    fc_refs = ['refs/remotes/origin/master', 'refs/remotes/origin/muse/somewhere-else',
               'refs/remotes/origin/fix/mine']
    fc_claims = {'1500': {'1500_elsewhere.sql': ['muse/somewhere-else']},
                 '1600': {'1600_mine.sql': ['fix/mine']},
                 '1700': {'1700_master.sql': ['master']}}
    got = foreign_claims(fc_claims, fc_refs, 'origin/master', 'fix/mine')
    if sorted(got) != ['1500']:
        failures.append('a number only another branch carries should be foreign when a head ref names a '
                        'different branch, got %s' % (got,))
    got = foreign_claims(fc_claims, fc_refs, 'origin/master', '')
    if got:
        failures.append('with no head ref nothing is foreign - the run must still fail the gap, got %s' % (got,))
    got = foreign_claims(fc_claims, fc_refs, 'origin/master', None)
    if got:
        failures.append('with no head ref at all nothing is foreign, got %s' % (got,))
    got = foreign_claims(fc_claims, fc_refs, 'origin/master', 'fix/not-in-this-checkout')
    if got:
        failures.append('a head ref this checkout does not carry is not an attribution, so nothing is '
                        'foreign, got %s' % (got,))
    # A TREE REF THAT IS NOT A REF NAME. The CI step passes `--tree-ref HEAD`, whose short name no ref in
    # the enumeration carries, so the tree's numbers have to be in scope by identity. Without that, 1700 -
    # on the tree and on master - reads as another branch's, which is the fail-open the case above exists
    # to catch, reached by the other invocation.
    got = foreign_claims(fc_claims, fc_refs, 'HEAD', 'fix/mine', {'1700': '1700_master.sql'})
    if sorted(got) != ['1500']:
        failures.append('a tree read at HEAD must hold its own numbers in scope, got %s' % (got,))

    # THE PUSH CASE, which is the one that was missing and cost master its green for three hours. A push
    # event carries no GITHUB_HEAD_REF, so the head has to come from GITHUB_REF_NAME - and with the head
    # named, a number only another branch carries is foreign rather than a finding. The tree is read at
    # HEAD here, which is how ci.yml invokes it.
    got = foreign_claims(fc_claims, fc_refs, 'HEAD', 'master')
    if sorted(got) != ['1500', '1600']:
        failures.append('a push run reading the tree at HEAD must attribute every number a branch other '
                        'than master carries, got %s' % (got,))
    got = foreign_claims(fc_claims, fc_refs, 'origin/master', 'master')
    if sorted(got) != ['1500', '1600']:
        failures.append('a push run at origin/master must attribute a branch-only number, got %s' % (got,))
    # And the helper that produces that head from the environment, in all three shapes.
    _saved = {k: os.environ.get(k) for k in ('GITHUB_HEAD_REF', 'GITHUB_REF_NAME')}
    try:
        os.environ['GITHUB_HEAD_REF'] = ''
        os.environ['GITHUB_REF_NAME'] = 'master'
        if run_head_ref() != 'master':
            failures.append('on a push the head ref must be the pushed branch, got %r' % (run_head_ref(),))
        os.environ['GITHUB_HEAD_REF'] = 'fix/mine'
        os.environ['GITHUB_REF_NAME'] = '1234/merge'
        if run_head_ref() != 'fix/mine':
            failures.append('on a pull request the head ref must be the PR head and not the merge ref, '
                            'got %r' % (run_head_ref(),))
        os.environ.pop('GITHUB_HEAD_REF', None)
        os.environ.pop('GITHUB_REF_NAME', None)
        if run_head_ref() != '':
            failures.append('with neither variable set the head ref must be empty, got %r' % (run_head_ref(),))
    finally:
        for k, v in _saved.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v

    # THE SAME RULE FOR A RECORDED COLLISION. Thirteen were reported absent on the same tree, by the same
    # cause: the record named a branch the checkout did not carry.
    cf, cu = collision_absence(['1500'], {'1500': 'lane/not-in-this-tree'}, set(), {'lane/x'})
    if cf or not any('COLLISION_UNVERIFIABLE' in u for u in cu):
        failures.append('a recorded collision whose row names a ref this tree does not carry should be '
                        'unverifiable and not a finding, got %s / %s' % (cf, cu))

    # A LANDED row carries no ref column, so the ref lives only in the section 5 record. Three collisions
    # (1286, 1314, 1354) stayed reported as absent until the record was read for refs too.
    cf, cu = collision_absence(['1500'], {'1500': ''}, set(), {'lane/x'},
                               {'1500': '- **1500** - master `1500_a.sql`; `1500_b.sql` on `captain/1500-x` RETIRES'})
    if cf or not any('COLLISION_UNVERIFIABLE' in u for u in cu):
        failures.append('a recorded collision whose RECORD names a ref this tree does not carry should be '
                        'unverifiable, got %s / %s' % (cf, cu))

    cf, cu = collision_absence(['1500'], {'1500': 'lane/x'}, set(), {'lane/x'})
    if cu or not any('RECORDED_NOT_PRESENT' in f for f in cf):
        failures.append('a recorded collision whose row names a ref this tree carries and which shows no '
                        'collision should still be a finding, got %s / %s' % (cf, cu))

    got, retired, unv = section2_findings(['1300'], s2_line_true, s2_facts, s2_backed,
                                          claims=s2_claims, fetched={'lane/x'}, recorded={'1300'})
    if not any('SECTION2_RESOLUTION' in f for f in got):
        failures.append('a row that says the claim stands at a number the ledger records as a collision '
                        'should be a finding, got %s' % (got,))

    # THE ROW SHAPE. A row with its ref column dropped parsed as a row and was checked as one; the four
    # columns are what every rule below reads, so a row that does not carry them is a finding, not a row.
    s2_line_short = {'1300': '| 1300 | 1300_other.sql | claim stands |'}
    got, retired, unv = section2_findings(['1300'], s2_line_short, s2_facts, s2_backed,
                                          claims=s2_claims, fetched={'lane/x'}, recorded=set())
    if not any('SECTION2_ROW_SHAPE' in f for f in got):
        failures.append('a section 2 row that does not carry four columns should be a finding, got %s' % (got,))

    # THE COLLISION TOTAL against its parts and its rows. The total is printed so a reader does not have to
    # add three sections, and nothing compared it with them: 15 stood where the rows made 18.
    bad_total = good.replace('**2 collisions**, in three', '**3 collisions**, in three')
    _, findings = compare(bad_total, parse_counts(bad_total), facts)
    if not any('COLLISION_TOTAL' in f for f in findings):
        failures.append('a total that disagrees with its three parts should be a finding, got: %s' % findings)

    bad_part = good.replace('**1** resolved by the rule in this section (1500)',
                            '**2** resolved by the rule in this section (1500)')
    _, findings = compare(bad_part, parse_counts(bad_part), facts)
    if not any('COLLISION_PART' in f for f in findings):
        failures.append('a part count that disagrees with its own list should be a finding, got: %s' % findings)

    extra_entry = good.replace('- **1600** - master `1600_b.sql`; another file on `lane/y`.',
                               '- **1600** - master `1600_b.sql`; another file on `lane/y`.\n- **1700** - a collision nobody counted.')
    _, findings = compare(extra_entry, parse_counts(extra_entry), facts)
    if not any('COLLISION_TOTAL' in f for f in findings):
        failures.append('a collision entry the total does not count should be a finding, got: %s' % findings)

    # THE CLOSING LINE IS THE CHECKER'S CONTRACT, so it has cases. Measured 2026-12-25: a clone with three
    # refs printed "every count agrees with origin/master and every collision is recorded" over 202 rows it
    # could not look at. A green line over skipped rows is the same failure as a test that passes while the
    # code is wrong.
    lines, rc = closing_state([], [], 'origin/master')
    if rc != 0 or 'every count agrees with origin/master' not in lines[-2]:
        failures.append('a clean run should close with the full sentence, got rc=%s lines=%s' % (rc, lines))
    lines, rc = closing_state([], ['a', 'b', 'c'], 'origin/master')
    # 3, not 0. The verdict was right and the signal was missing: a run that covered 3 fewer rows than it
    # claims read exactly like a complete one, because the step printed the same nothing either way. The
    # case asserted the old contract, so it moved with the code rather than being deleted.
    if rc != 3 or not any('NOT FULLY CHECKED: 3 row(s)' in l for l in lines) \
            or any('every count agrees' in l for l in lines):
        failures.append('a run with unverifiable rows must not claim the full check, got rc=%s lines=%s'
                        % (rc, lines))
    lines, rc = closing_state(['x', 'y'], ['a'], 'origin/master')
    if rc != 1 or not any('FINDINGS: 2' in l for l in lines):
        failures.append('findings must close red and count themselves, got rc=%s lines=%s' % (rc, lines))

    # SECTION 5'S BOLD ENTRIES, lifted out of main() so the rule can be asserted rather than read.
    sec5 = ('**1500** - master `1500_a.sql`; another file on `lane/x`.\n'
            '**1600** - master `1600_b.sql`; another file on `lane/not-in-this-tree`.\n')
    got, unv = section5_unbacked(sec5, {'1500': None}, {'lane/x'})
    if any('1500' in f for f in got) or any('1500' in u for u in unv):
        failures.append('an entry for a number a visible ref collides on should be clean, got %s / %s'
                        % (got, unv))
    if not any('1600' in u and 'SECTION5_UNVERIFIABLE' in u for u in unv) or any('1600' in f for f in got):
        failures.append('an entry naming a ref this tree does not carry should be unverifiable and not a '
                        'finding, got %s / %s' % (got, unv))
    got, unv = section5_unbacked('**1700** - master `1700_a.sql`.\n', set(), {'lane/x'})
    if not any('SECTION5_UNBACKED' in f for f in got) or unv:
        failures.append('an entry for a number no visible ref collides on, naming no unseen ref, should be a '
                        'finding, got %s / %s' % (got, unv))

    # SECTION 1 ASSERTS A FILE, not only a number: the column header says "file in the tree". Four
    # cases, and the third is the one that keeps the two checks distinct - a row whose number is not on
    # master belongs to the existing finding, not to this one.
    f1 = dict(facts, basenames={'a.sql', 'b.sql', 'c.sql'}, numbers={1002, 1003, 1004, 1407})
    got = section1_files(['1002'], {'1002': '| 1002 | a.sql | LANDED |'}, f1)
    if got:
        failures.append('a section 1 row naming a file the tree carries should be clean, got %s' % got)
    got = section1_files(['1002'], {'1002': '| 1002 | 1999_nonexistent_file.sql | LANDED |'}, f1)
    if not any('SECTION1_FILE_NUMBER' in f for f in got):
        failures.append('a row naming another number file should name both numbers, got %s' % got)
    # The finding has to name what the tree carries, or the reader runs a second query to act on it. The
    # fixture is numbered here so the carried file is knowable.
    f2 = dict(facts, basenames={'1002_a.sql', '1003_b.sql'}, numbers={1002, 1003, 1004, 1407})
    got = section1_files(['1002'], {'1002': '| 1002 | 1002_a_typo.sql | LANDED |'}, f2)
    if not any('SECTION1_FILE:' in f and '1002_a.sql' in f for f in got):
        failures.append('a row naming a file the tree does not carry should say what the tree carries, got %s'
                        % got)
    # THE DISCRIMINATOR against ROW_FILE_NOWHERE: a file another readable ref carries and master does not.
    # That rule stays green, because somebody has the file; this one must go red, because a LANDED row's
    # column says "file in the tree". 1424_authority_reads_verified_region.sql is the live example, on
    # #2207's branch and not on master; the fixture models it with a name the master tree does not carry.
    got = section1_files(['1002'], {'1002': '| 1002 | 1002_on_a_branch_only.sql | LANDED |'}, f2)
    if not any('SECTION1_FILE:' in f and 'not in the tree' in f for f in got):
        failures.append('a row naming a file that exists only on another ref must be a finding saying it is '
                        'not on master, got %s' % got)
    got = section1_files(['1500'], {'1500': '| 1500 | nowhere.sql | LANDED |'}, f1)
    if got:
        failures.append('a row whose number is not on master belongs to the number check, not this one, '
                        'got %s' % got)

    # THE INCOMPLETE POPULATION, driven through a checkout that genuinely cannot see its refs rather than a
    # mocked return. A fixture handing the tool an empty ref list would assert that the branch exists; the
    # defect is that a shallow checkout reads complete, so the case starts where CI starts. Cost measured on
    # this tree: one `git init` plus one depth-1 fetch of this commit, about a second and a half.
    # THE TWO CLASSES, as closing_state decides them. Rule one warns and rule two fails, and the line
    # has to name the refs because the pressure rule one applies is a person editing the ledger, and
    # nobody can edit a count.
    row = 'SECTION2_ROW_REF: the row for 1278 names 1278_x.sql on gone/one, and this tree fetches none of those refs'
    lines, rc = closing_state([], [row], 'origin/master', absent=['gone/one'], unreadable=[], unparsed=[])
    if rc != 3:
        failures.append('a row whose only unreadable ref is absent from origin must warn (3), got %d' % rc)
    if not any('ABSENT FROM ORIGIN' in l and 'gone/one' in l for l in lines):
        failures.append('the absent block must name the ref, not only count it, got %s' % lines)
    lines, rc = closing_state([], [row], 'origin/master', absent=[], unreadable=['lane/live'], unparsed=[])
    if rc != 4:
        failures.append('a row whose ref exists on origin and is still unreadable must fail (4), got %d' % rc)
    if not any('COULD NOT READ' in l and 'lane/live' in l for l in lines):
        failures.append('the could-not-read block must name the ref, got %s' % lines)
    if any('every count agrees' in l for l in lines):
        failures.append('a run that failed on class two claimed the full check')
    lines, rc = closing_state([], [row], 'origin/master', absent=[], unreadable=[], unparsed=[row])
    if rc != 4:
        failures.append('an unverifiable line no parser can read must fail (4), got %d' % rc)
    lines, rc = closing_state([], [row], 'origin/master', absent=['gone/one'], unreadable=['lane/live'],
                              unparsed=[])
    if rc != 4 or not any('ABSENT FROM ORIGIN' in l for l in lines):
        failures.append('both classes in one run must fail (4) and still print the absent block, got %d %s'
                        % (rc, lines))

    def shallow_case():
        import subprocess
        import tempfile
        root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        ledger_path = os.path.join(root, 'docs', 'MIGRATION_NUMBERS.md')
        if not os.path.isfile(ledger_path):
            return 'SKIP: no ledger in this tree, so the case cannot run here'
        head = subprocess.run(['git', '-C', root, 'rev-parse', 'HEAD'], capture_output=True, text=True)
        if head.returncode != 0:
            return 'SKIP: %s is not a git checkout' % root
        sha = head.stdout.strip()
        with tempfile.TemporaryDirectory() as tmp:
            def run(*a):
                return subprocess.run(a, capture_output=True, text=True, cwd=tmp)
            if run('git', 'init', '-q', '.').returncode != 0:
                return 'SKIP: git init failed in the temporary directory'
            fetched = run('git', 'fetch', '-q', '--depth', '1', 'file://' + root, sha)
            if fetched.returncode != 0:
                return 'SKIP: the depth-1 fetch failed (%s)' % (fetched.stderr or '').strip()[:120]
            run('git', 'update-ref', 'refs/remotes/origin/master', 'FETCH_HEAD')
            # an origin the classifier can ask, which every real checkout has: without one this tool
            # cannot tell "the remote does not have it" from "I could not ask", and the fail-closed
            # direction sends the second to class two.
            run('git', 'remote', 'add', 'origin', 'file://' + root)
            if run('git', 'checkout', '-q', 'FETCH_HEAD').returncode != 0:
                return 'SKIP: the checkout failed'
            p = subprocess.run([sys.executable, os.path.abspath(__file__), '--root', tmp,
                                '--tree-ref', 'origin/master', '--ledger', ledger_path, '--summary'],
                               capture_output=True, text=True)
            out = p.stdout + p.stderr
            # PASS ONE IS 3 HERE, and the fixture is why: its origin is this tree, which carries none of
            # the branch refs the ledger names, so every unchecked row is class one - absent from origin -
            # and class one warns. The class-two path, where the ref exists on the remote and the checkout
            # cannot read it, is classify_case() below, which builds a remote that has the ref.
            if p.returncode != 3:
                return ('expected exit 3 from a one-ref checkout whose named refs the remote does not have, '
                        'got %d: %s'
                        % (p.returncode, out.strip().splitlines()[-1][:200] if out.strip() else 'no output'))
            if 'NOT FULLY CHECKED: ' not in out:
                return 'the count line is missing from a one-ref run'
            if 'ABSENT FROM ORIGIN' not in out:
                return 'a one-ref checkout did not say which class its unchecked rows fell in'
            if 'COULD NOT READ' in out:
                return 'a ref the remote does not have was reported as unreadable rather than absent'
            if '### check_ledger: ' not in out or '(exit 3)' not in out:
                return 'the step-summary block is missing from a one-ref run'
            if 'every count agrees' in out:
                return 'a one-ref run claimed the full check'
            # WHAT THIS CASE ASSERTS ABOUT THE SECOND PASS, and what it no longer pretends to. The fetch
            # lives in the tool now, in fetch_unchecked(), and is covered by dead_ref_case() below with a
            # bare repository, a thin checkout and a branch deleted underneath it - so this case does not
            # build refspecs and has nothing to assert about them. The assertion that used to sit here
            # filtered pr/ refs out of a list and then asserted none were present, which cannot fail; its
            # comment also said ci.yml turns the UNCHECKED REF lines into refspecs, and ci.yml does no such
            # thing. What is asserted here is what the run says about itself: the refs it named.
            named = [l.split('UNCHECKED REF: ', 1)[1].strip() for l in out.splitlines()
                     if 'UNCHECKED REF: ' in l]
            if not named:
                return 'the run named no refs it could not read, so the second pass would never fire'
            # THE SECOND PASS, asserted rather than assumed: one targeted fetch has to move the run off
            # class two. What is left afterwards is either nothing (0) or refs the remote genuinely does
            # not have (3, class one) - and either way the could-not-read block is gone, which is the
            # property ci.yml depends on when it warns on 3 and fails on 4.
            p2 = subprocess.run([sys.executable, os.path.abspath(__file__), '--root', tmp,
                                 '--tree-ref', 'origin/master', '--ledger', ledger_path, '--summary',
                                 '--fetch-unchecked'], capture_output=True, text=True)
            out2 = p2.stdout + p2.stderr
            if p2.returncode not in (0, 3):
                return ('after one targeted fetch a one-ref checkout must be complete (0) or class one (3), '
                        'got %d: %s' % (p2.returncode, out2.strip().splitlines()[-1][:200] if out2.strip() else ''))
            if 'COULD NOT READ' in out2:
                return 'the second pass left rows in class two, so the retry does not resolve the checkout'
            return None

    def classify_case():
        """The split itself, against a remote that has the refs - the case shallow_case() cannot be."""
        import subprocess
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            bare = os.path.join(tmp, 'origin.git')
            work = os.path.join(tmp, 'work')
            thin = os.path.join(tmp, 'thin')
            def run(*a):
                return subprocess.run(a, capture_output=True, text=True)
            if run('git', 'init', '-q', '--bare', bare).returncode != 0:
                return 'SKIP: git init --bare failed'
            run('git', 'init', '-q', work)
            open(os.path.join(work, 'f.txt'), 'w').write('x')
            run('git', '-C', work, 'add', '-A')
            run('git', '-C', work, '-c', 'user.email=a@b', '-c', 'user.name=a', 'commit', '-qm', 'm')
            run('git', '-C', work, 'branch', 'lane/live')
            if run('git', '-C', work, 'push', '-q', bare, 'master', 'lane/live').returncode != 0:
                return 'SKIP: could not push to the temporary bare repository'
            run('git', 'init', '-q', thin)
            live = ('SECTION2_ROW_REF: the row for 1 names 1_a.sql on lane/live, and this tree fetches '
                    'none of those refs')
            gone = ('SECTION2_ROW_REF: the row for 2 names 2_b.sql on lane/gone, and this tree fetches '
                    'none of those refs')
            pr = ('COLLISION_UNVERIFIABLE: the ledger records a collision at 3 and the ref it names '
                  '(pr/1423) could not be fetched in this run')
            junk = 'SOMETHING_UNVERIFIABLE: this line names no ref in any shape the tool reads'
            # A cell written any way but <br> or comma yields one token, and that token must not be asked
            # of the remote: "not there" would make it class one and warn a person to edit a correct
            # ledger, with the real refs never checked.
            mashed = ('SECTION2_ROW_REF: the row for 4 names 4_c.sql on fix/a and fix/b, and this tree '
                      'fetches none of those refs')
            absent, unreadable, unparsed = classify_unchecked(thin, [live, gone, pr, junk], remote=bare)
            edge = ('COLLISION_UNVERIFIABLE: the ledger records a collision at 5 and the ref it names '
                    '(pr/1423/head) could not be fetched in this run')
            e_absent, e_unreadable, e_unparsed = classify_unchecked(thin, [edge], remote=bare)
            if e_absent:
                return ('pr/1423/head is well formed and is not a pull request ref, so it must not be '
                        'called absent: %s' % e_absent)
            if not any('pr/1423/head' in u for u in e_unparsed):
                return 'a pr/ token that is not pr/<digits> must be named as unreadable, got %s' % e_unparsed
            m_absent, m_unreadable, m_unparsed = classify_unchecked(thin, [mashed], remote=bare)
            if m_absent:
                return ('a ref cell written in a shape the split cannot read must not be called absent, got '
                        '%s' % m_absent)
            if not any('not a ref name' in u and 'fix/a and fix/b' in u for u in m_unparsed):
                return 'a token that is not a ref name must be named as unreadable, got %s' % m_unparsed
            if sorted(absent) != ['lane/gone', 'pr/1423']:
                return ('a branch the remote does not have, and a pull request ref it does not have, must '
                        'both be absent - the same fact about the ledger, got %s' % absent)
            if unreadable != ['lane/live']:
                return 'a ref the remote has and this checkout cannot read must be unreadable, got %s' % unreadable
            if unparsed != [junk]:
                return 'a line no parser can read a ref from must be named as such, got %s' % unparsed
            # AND THE FAIL-CLOSED DIRECTION: a remote that cannot be asked may not call anything absent.
            absent, unreadable, unparsed = classify_unchecked(thin, [live, gone], remote='/nonexistent.git')
            if absent:
                return 'a remote that cannot be asked was allowed to call refs absent: %s' % absent
            if sorted(unreadable) != ['lane/gone', 'lane/live']:
                return 'a remote that cannot be asked must send every ref to class two, got %s' % unreadable
            return None

    def dead_ref_case():
        import subprocess
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            bare = os.path.join(tmp, 'bare.git')
            work = os.path.join(tmp, 'work')
            thin = os.path.join(tmp, 'thin')
            def run(*a):
                return subprocess.run(a, capture_output=True, text=True)
            if run('git', 'init', '-q', '--bare', bare).returncode != 0:
                return 'SKIP: git init --bare failed'
            run('git', 'init', '-q', work)
            open(os.path.join(work, 'f.txt'), 'w').write('x')
            run('git', '-C', work, 'add', '-A')
            run('git', '-C', work, '-c', 'user.email=a@b', '-c', 'user.name=a', 'commit', '-qm', 'm')
            run('git', '-C', work, 'branch', 'lane/live')
            run('git', '-C', work, 'branch', 'lane/dead')
            pushed = run('git', '-C', work, 'push', '-q', bare, 'master', 'lane/live', 'lane/dead')
            if pushed.returncode != 0:
                return 'SKIP: could not push to the temporary bare repository (%s)' % (pushed.stderr or '')[:100]
            # the thin checkout: one commit, one ref, the shape ci.yml starts from
            run('git', 'init', '-q', thin)
            run('git', '-C', thin, 'fetch', '-q', '--depth', '1', bare, 'master')
            run('git', '-C', thin, 'update-ref', 'refs/remotes/origin/master', 'FETCH_HEAD')
            run('git', '-C', thin, 'checkout', '-q', 'FETCH_HEAD')
            # and the branch that will be dead by the time the second pass runs
            run('git', '-C', bare, 'update-ref', '-d', 'refs/heads/lane/dead')
            said = []
            got = fetch_unchecked(thin, ['lane/live', 'lane/dead', 'pr/1'], remote=bare, out=said.append)
            if got != ['lane/live']:
                return 'the second pass fetched %s, expected only lane/live' % got
            if run('git', '-C', thin, 'rev-parse', '--verify', '-q',
                   'refs/remotes/origin/lane/live').returncode != 0:
                return 'the second pass reported lane/live but the ref is not in the thin checkout'
            if not any('no longer on' in line and 'lane/dead' in line for line in said):
                return 'a dead ref was not named in the output: %s' % said
            if run('git', '-C', thin, 'rev-parse', '--verify', '-q',
                   'refs/remotes/origin/pr/1').returncode == 0:
                return 'a pr/ ref was fetched by the second pass; the tool fetches those itself'
            return None

    # A CASE THAT DID NOT RUN IS NOT A CASE THAT PASSED. This printed SKIP lines and still ended "every
    # case as expected" with exit 0, so a network hiccup in the depth-1 fetch turned the
    # incomplete-population case into a silent green - a green over a case that did not run, inside the
    # instrument that exists to catch exactly that. Skips are counted, printed, and they fail the run
    # unless a local run opts out on purpose.
    skips = []

    detail = classify_case()
    if detail and not detail.startswith('SKIP'):
        failures.append('the two-class split: %s' % detail)
    elif detail:
        skips.append(detail)
        print('check_ledger --self-test: %s' % detail)

    detail = dead_ref_case()
    if detail and not detail.startswith('SKIP'):
        failures.append('the dead-ref second pass: %s' % detail)
    elif detail:
        skips.append(detail)
        print('check_ledger --self-test: %s' % detail)

    # THE TWO SHAPES unchecked_refs() MUST READ. The text of the first comes from the tool itself -
    # section2_row_checks() is the code that writes the ROW_REF line, so its own output is the input -
    # because a case written from memory passed while the bug lived: the wording that broke the parser was
    # never fed to it. The second is a line captured from a real one-ref run, kept verbatim for the same
    # reason.
    row_line = ('| 1278 | 1278_pos_stock_admin_region_scope.sql | fix/1278-pos-stock-admin-region-scope'
                '<br>fix/1281-pos-customer-set-active | claim stands |')
    _, row_unverifiable = section2_row_checks('1278', row_line, {}, {'fix/1281-pos-customer-set-active'},
                                              set(), {})
    if not row_unverifiable or not row_unverifiable[0].startswith('SECTION2_ROW_REF'):
        failures.append('the fixture did not produce a SECTION2_ROW_REF line: %s' % row_unverifiable)
    else:
        got = unchecked_refs(row_unverifiable)
        want = ['fix/1278-pos-stock-admin-region-scope', 'fix/1281-pos-customer-set-active']
        if got != want:
            failures.append('the ROW_REF shape, whose refs carry no parentheses, gave %s rather than %s - '
                            'the second pass would fetch nothing for this row' % (got, want))
        if unparsed_unchecked(row_unverifiable):
            failures.append('a ROW_REF line was reported as unreadable after being read')
    parenthesised = ('SECTION2_UNVERIFIABLE: section 2 lists 1002, and the ref it names '
                     '(mig/1002-region-scoped-admin, pos/1002-scratch) could not be fetched in this run - '
                     'this row was not checked, and it is not reported as absent')
    if unchecked_refs([parenthesised]) != ['mig/1002-region-scoped-admin', 'pos/1002-scratch']:
        failures.append('the parenthesised shape stopped being read: %s'
                        % unchecked_refs([parenthesised]))
    # AND A SHAPE NEITHER REGEX KNOWS IS A REFUSAL, not an empty list: the fetch pass would otherwise
    # fetch nothing and the run would go on saying "not checked", which is what a deleted branch says.
    unknown = ('SECTION2_ROW_REF: the row for 9 names 9_x.sql on lane/9 because the ref vanished')
    if not unparsed_unchecked([unknown]):
        failures.append('a line naming a row it could not check, with no readable refs, was accepted')

    detail = shallow_case()
    if detail and not detail.startswith('SKIP'):
        failures.append('the incomplete-population case: %s' % detail)
    elif detail:
        skips.append(detail)
        print('check_ledger --self-test: %s' % detail)

    if failures:
        for f in failures:
            sys.stderr.write('check_ledger --self-test: %s\n' % f)
        return 1
    if skips:
        print('check_ledger --self-test: %d case(s) DID NOT RUN in this tree: %s'
              % (len(skips), ' | '.join(skips)))
        if os.environ.get('LEDGER_SELFTEST_ALLOW_SKIP') != '1':
            sys.stderr.write('check_ledger --self-test: REFUSED - a run in which a case did not run is not '
                             'a run in which every case passed. Set LEDGER_SELFTEST_ALLOW_SKIP=1 only for a '
                             'local run whose missing dependency is understood.\n')
            return 1
        print('check_ledger --self-test: every case that ran as expected, %d skipped by opt-out' % len(skips))
        return 0
    # The number that used to be here counted nothing: it read 20 before four cases were added and 20
    # after. A literal that never moves is not a count.
    print('check_ledger --self-test: every case as expected')
    return 0


def closing_state(findings, unverifiable, tree_ref, absent=None, unreadable=None, unparsed=None):
    """(lines, returncode) for the end of a run: what was checked, and what could not be.

    The closing line is this checker's contract, so it is decided here rather than inline in main(),
    where it can be asserted. Measured 2026-12-25: a clone with three refs produced 202 unverifiable
    lines, no findings, exit 0, and then "every count agrees with origin/master and every collision is
    recorded" - a green step whose own last line asserted a check it had not performed.
    """
    lines = []
    if findings:
        lines.append('check_ledger: FINDINGS: %d' % len(findings))
        lines.extend('check_ledger:   %s' % f for f in findings)
        return lines, 1
    absent, unreadable, unparsed = absent or [], unreadable or [], unparsed or []
    if unverifiable:
        # Exit 0 stays right for a failed fetch: a network problem is not a finding about the ledger, and
        # failing here would put a false red on every pull request. What must not happen is the full
        # sentence printed over rows this run could not look at.
        lines.append('check_ledger: NOT FULLY CHECKED: %d row(s) could not be looked at in this tree, so '
                     'this run does not cover them - the UNVERIFIABLE lines above name each one and the '
                     'ref set they are measured against' % len(unverifiable))
        # THE TWO CLASSES, NAMED, because they call for different pressure and an exit code is not
        # something a reader can see. Rule one: a ref origin no longer has is a fact about the ledger -
        # the row should be edited, and a red build over it would block every pull request until
        # somebody does that, so it warns and the line names the ref, because nobody can edit a count.
        if absent:
            lines.append('check_ledger: ABSENT FROM ORIGIN: %d ref(s) the ledger names no longer exist on '
                         'the remote, so no run can check those rows and the LEDGER is what should change: '
                         '%s' % (len(absent), ', '.join(absent)))
        # Rule two: a ref that exists on origin and is still unreadable here, or a line no parser can
        # read a ref from, is this tool's failure rather than the ledger's, and it is red.
        if unreadable or unparsed:
            # TWO SENTENCES, because they assert different things. A ref in the first list exists on the
            # remote and this checkout could not read it - that is measured, by the membership test. A
            # token in the second list is not a ref name at all, so nothing about the remote was
            # measured for it and the sentence must not say otherwise.
            if unreadable:
                lines.append('check_ledger: COULD NOT READ: %d ref(s) that exist on origin were still '
                             'unreadable in this checkout - this is the tool or the checkout, not the '
                             'ledger: %s' % (len(unreadable), ', '.join(unreadable)))
            if unparsed:
                lines.append('check_ledger: COULD NOT READ: %d line(s) or token(s) could not be read as a '
                             'ref at all, so the remote was never asked about them - this is the tool, not '
                             'the ledger:' % len(unparsed))
                for line in unparsed[:5]:
                    lines.append('check_ledger:   unreadable: %s' % line)
            lines.append('check_ledger: EXIT 4: at least one row is unchecked for a reason that is not the '
                         'ledger, so this run fails rather than warns')
            return lines, 4
        # EXIT 3, and 0 was wrong for a reason that is about the reader rather than the verdict. The verdict
        # rc 0 gave was right - a row whose refs this run could not read is not reported as wrong - but the
        # step said nothing else, so a run that covered 220 fewer rows than it claims read exactly like a
        # complete one. 3 means "no finding, and this run did not cover the population": distinct from 1
        # (findings) and 2 (the check could not answer). A caller that does not branch on it still fails
        # nothing, so this is only a signal once the step reads it - which ci.yml does in the same patch.
        return lines, 3
    lines.append('check_ledger: every count agrees with %s and every collision is recorded' % tree_ref)
    lines.append('check_ledger: this proves the numbers in the file match the tree at that ref, and that '
                 'every section 1 row names a file the tree carries. It does not prove the sentences '
                 'around them mean what they say, and it cannot re-derive the production figures - those '
                 'are reads, not derivations.')
    return lines, 0


# TWO SHAPES, and the second one is why this exists rather than a parenthesised group. SECTION2_ROW_REF
# writes its refs bare - "the row for 1278 names 1278_x.sql on fix/1278-a, fix/1281-b, and this tree
# fetches none of those refs" - while SECTION2_UNVERIFIABLE and COLLISION_UNVERIFIABLE parenthesise
# theirs. Reading only the parenthesised shape returned [] for every ROW_REF line, so the second pass
# fetched nothing for the two rows it was built to resolve and the run still said "2 row(s) not
# checked": a deleted branch and an unparsed line look the same from the outside. Anchored on the
# literal wording this tool writes, and `unparsed_unchecked` below refuses a line that matches neither
# rather than treating it as "no refs to fetch".
# WHAT A REF NAME MAY CONTAIN. A ref cell that splits into one token because it is written some other
# way - "fix/a and fix/b", a stray backtick, a space - survives the round trip through the finding text
# as a single string, and asking the remote about that string truthfully returns "not there", which put
# it in class one: a green run warning a person to edit a ledger that is correct, with the two real refs
# never fetched. A token that cannot be a ref name is a line this tool could not read, so it is class
# two and the run is red.
REF_NAME_RE = re.compile(r'^[A-Za-z0-9._/-]+$')

# AND A PULL REQUEST REF IS EXACTLY pr/<digits>, because the mapping is where the second hole was: a
# well formed token like pr/1423/head passes the shape check, the mapping below builds
# refs/pull/1423/head/head, the remote truthfully does not have that, and the row lands in class one -
# green, warning a reader about a ref they can see exists. A token that starts with pr/ and is not
# pr/<digits> is a line this tool cannot read, so it is class two.
PR_REF_RE = re.compile(r'^pr/[0-9]+$')

UNCHECKED_REF_RE = re.compile(
    r'names \S+ on (?P<row>.+?), and this tree fetches'
    r'|the ref it names \((?P<par>[^)]+)\)')


def unchecked_refs(unverifiable):
    """The refs this run named as unreadable, one per line, in the order they were reported.

    Derived from the unverifiable lines rather than from the ledger, so the list is exactly what the run
    told the reader it could not look at - a fetch driven by this cannot grow beyond the report. `pr/<n>`
    entries are included: the tool fetches those itself when it can, and a caller that wants to fetch the
    rest can skip them by prefix.
    """
    out = []
    for line in unverifiable:
        m = UNCHECKED_REF_RE.search(line)
        if not m:
            continue
        for ref in (m.group('row') or m.group('par')).split(','):
            ref = ref.strip()
            if ref and ref not in out:
                out.append(ref)
    return out


def classify_unchecked(root, unverifiable, remote='origin'):
    """(absent, unreadable, unparsed) for the rows this run could not check.

    TWO CLASSES, because they call for different pressure and a reader has to be able to tell them
    apart without reading this file. A ref the remote does not have is a fact about the ledger: the
    entry should be edited, and reddening a build over it blocks every pull request until someone does
    that - a warning that names the ref is the right pressure. A ref the remote HAS and this checkout
    still could not read, or a line no parser can read a ref from, is this tool's own failure: the
    analyze job checks out at fetch-depth 0, so there is no environment story to tell, and a green
    tick over it would be the defect this whole row is about.

    THE QUESTION ASKED OF THE REMOTE IS MEMBERSHIP, for a branch and for a pull request ref alike, and
    it is one `ls-remote` with no filter. That is what makes pr/1423 land in a class instead of falling
    through: on the measured run of 2 Jan the ledger named it, this tool could not fetch it, and it
    produced no unverifiable row at all - the cross-check reported the unreachable ref and nothing
    consumed it. It is absent when the remote has no refs/pull/1423/head, which is the same fact about
    the ledger as a deleted branch and the same edit; it is unreadable when the remote does have it and
    the fetch still failed, which is this tool's job and nobody else's.

    The failure direction is deliberate: if the ls-remote itself fails, nothing can be called absent, so
    everything lands in unreadable and the run goes red. A tool that cannot ask the remote must not
    conclude that the remote has nothing. THE BLAST RADIUS OF THAT IS WIDE AND THAT IS ON PURPOSE: one
    failed ls-remote reddens every pull request that has an unverifiable row, where this used to warn,
    and it is the same trade the ref floor above makes - a run that cannot count its population is not a
    green. The remedies are a rerun and, if it persists, the API itself; a green over an unknown
    population is not one of them.
    """
    all_refs = unchecked_refs(unverifiable)
    unparsed = unparsed_unchecked(unverifiable)
    def askable(r):
        return bool(REF_NAME_RE.match(r)) and (not r.startswith('pr/') or bool(PR_REF_RE.match(r)))
    bad = [r for r in all_refs if not askable(r)]
    if bad:
        unparsed = unparsed + ['a ref this tool captured is not a ref name, so no remote can have it: %r'
                               % r for r in bad]
        all_refs = [r for r in all_refs if askable(r)]
    if not all_refs:
        return [], [], unparsed
    rc, listing = git(root, 'ls-remote', remote)
    if rc != 0:
        return [], all_refs, unparsed
    have = set()
    for line in (listing or '').splitlines():
        parts = line.split()
        if len(parts) >= 2:
            have.add(parts[1])
    absent, unreadable = [], []
    for r in all_refs:
        wanted = 'refs/pull/%s/head' % r[len('pr/'):] if PR_REF_RE.match(r) else 'refs/heads/' + r
        (absent if wanted not in have else unreadable).append(r)
    return absent, unreadable, unparsed


def unparsed_unchecked(unverifiable):
    """Lines that report a row this run could not check and from which no ref can be read.

    A parser over prose is a parser that can silently stop parsing, and this one did: the ROW_REF shape
    carried no parentheses, `unchecked_refs` returned [] for it, and the second pass therefore fetched
    nothing for the two rows it existed to resolve while the run went on saying "2 row(s) not checked".
    A deleted branch and an unreadable line are the same sentence to a reader, and only one of them is
    fixable. So a line that says a row could not be checked, and yields no ref, is a refusal: the caller
    exits 2 and names it, because a fetch with nothing to do looks exactly like a fetch that did its job.
    """
    return [line for line in unverifiable
            if not UNCHECKED_REF_RE.search(line)]





def fetch_unchecked(root, refs, remote='origin', out=print):
    """Fetch the branch refs a run could not read, at depth 1, tolerating refs that no longer exist.

    THE ALL-OR-NOTHING FAILURE, measured 2027-01-02 on a thin checkout: one refspec naming a branch that
    was deleted makes `git fetch` exit 128 and fetch NOTHING, so a second pass built on a raw refspec list
    fails on every run and looks like a network problem. The list is filtered against the remote first -
    one ls-remote, one fetch - and a ref that no longer exists is named rather than silently dropped.
    """
    branches = [r for r in refs if not r.startswith('pr/')]
    if not branches:
        return []
    rc, listing = git(root, 'ls-remote', '--heads', remote)
    if rc != 0:
        out('check_ledger: second pass: could not list the heads on %s, so nothing was fetched' % remote)
        return []
    existing = set()
    for line in (listing or '').splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1].startswith('refs/heads/'):
            existing.add(parts[1][len('refs/heads/'):])
    wanted = [r for r in branches if r in existing]
    missing = [r for r in branches if r not in existing]
    if missing:
        out('check_ledger: second pass: %d ref(s) the run named are no longer on %s and cannot be fetched '
            'by anybody: %s' % (len(missing), remote, ', '.join(missing[:5]) +
                                (' ...' if len(missing) > 5 else '')))
    if not wanted:
        return []
    specs = ['+refs/heads/%s:refs/remotes/origin/%s' % (r, r) for r in wanted]
    rc, _ = git(root, 'fetch', '--no-tags', '--depth', '1', remote, *specs)
    if rc != 0:
        out('check_ledger: second pass: the fetch failed (git exit %d), so the rerun reports what is still '
            'unreadable' % rc)
        return []
    out('check_ledger: second pass: fetched %d branch tip(s) at depth 1' % len(wanted))
    return wanted


def summary_lines(findings, unverifiable, ref_line, rc, tree_ref):
    """The step-summary block: what this run concluded, and what it did not look at.

    THE ANNOTATION CAP, and why this exists rather than more annotations. ci.yml annotates at most ten
    findings lines, and nothing in the tree compares what a checker reported with what the run page
    showed, so a truncated list is invisible by construction. A step summary is not capped, so a summary
    carrying the count and every line makes a truncated annotation list harmless rather than misleading.
    Written for both branches: an rc-0 run with rows it could not look at writes the same block, because
    that is the run a reader is most likely to mistake for complete.
    """
    out = ['### check_ledger: %d finding(s), %d row(s) not checked (exit %d)'
           % (len(findings), len(unverifiable), rc), '']
    out.append('tree read: `%s`. A row whose refs this run could not read is not reported as wrong; the '
               'count is a property of the checkout, not of the ledger.' % tree_ref)
    if ref_line:
        out.append('')
        out.append('`%s`' % ref_line)
    if findings:
        out.append('')
        out.append('**Findings**')
        out.extend('- %s' % f for f in findings)
    if unverifiable:
        out.append('')
        out.append('**Not checked in this run (%d)** - the ledger rows whose only backing is a ref this '
                   'checkout cannot see. Fetch the mirrors to make them checkable:' % len(unverifiable))
        out.append('')
        out.append("`git fetch origin '+refs/pull/*/head:refs/remotes/pull/*'`")
        out.extend('- %s' % u for u in unverifiable)
    return out


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument('--tree-ref', default='origin/master')
    ap.add_argument('--ledger', default=None)
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--version', type=int, default=None,
                    help='the version this cut is called; the block label must equal it')
    ap.add_argument('--fetch-unchecked', dest='fetch_unchecked', action='store_true',
                    help='before reporting, fetch the branch refs this run could not read, at depth 1, '
                         'filtered against the remote so a deleted branch cannot abort the fetch')
    ap.add_argument('--summary', action='store_true',
                    help='also print the step-summary block: the counts, every finding and every row this '
                         'run could not look at')
    ap.epilog = ('Exit codes: 0 every count agrees and every row was looked at; 1 findings, the ledger '
                 'disagrees with the tree; 2 the check could not answer (no ledger, not a checkout, a '
                 'sentence it needs is gone); 3 no findings, but N rows could not be looked at in this '
                 'checkout - the run does not cover them. 3 is not a failure of the ledger: a row whose '
                 'refs this run could not read is not reported as wrong.')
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
        checks, findings = compare(text, stated, facts, args.tree_ref)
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
    if sup and int(sup.group(1)) >= block_label:
        findings.append('VERSION_LABEL: the block says v%d and that it supersedes v%s, which is not older'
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
    s5_findings, s5_unverifiable = section5_unbacked(sec5, coll['found'], set(coll.get('ref_names') or []))
    findings.extend(s5_findings)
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
    # NOT FINDINGS: a row this run could not look at. An unfetchable ref and an absent file are different
    # claims, and only one of them is about the ledger, so they print apart and only one fails the step.
    unverifiable = list(s5_unverifiable)
    row_lines = dict(section_row_lines(text, r'^## 2\.', r'^## '))
    # A gap another branch owns is reported, not failed: ::notice so it shows on the run without turning
    # the step red, and the sentence names the branch, so the information survives the change in severity.
    s2_notes = []
    s2_findings, retired, s2_unverifiable = section2_findings(
        rows2, row_lines, facts, ref_numbers, claims=coll.get('claims') or {},
        fetched=set(coll.get('ref_names') or []), recorded=coll.get('recorded') or set(),
        record_lines=coll.get('record_lines') or {}, unreachable=coll.get('unreachable') or {},
        foreign=coll.get('foreign_numbers') or {}, notes=s2_notes)
    findings.extend(s2_findings)
    unverifiable.extend(s2_unverifiable)
    for note in s2_notes:
        print('::notice::check_ledger: %s' % note)
    # PRINTED EVEN AT ZERO. The count is what keeps the attribution from becoming a blind spot: 204
    # numbers sit in section 2 and, once a push attributes them, each one is a note rather than a finding,
    # so a run that stopped printing this line would report nothing while 204 gaps went unattributed.
    print('check_ledger: section-2 gap(s) belonging to other branches: %d%s'
          % (len(s2_notes), ' - reported here, failed on the branch that carries each one'
             if s2_notes else ' (none attributed in this run)'))
    print('check_ledger: retired rows passed over: %d%s'
          % (len(retired), (' - ' + ', '.join(retired)) if retired else
             ' (none: no section 2 row states a renumber with its successor on master)'))
    coll_findings, coll_unverifiable = collision_absence(
        coll['absent'], dict(row_refs(text)), set(coll.get('unreachable') or {}),
        set(coll.get('ref_names') or []), coll.get('record_lines') or {})
    findings.extend(coll_findings)
    unverifiable.extend(coll_unverifiable)
    if coll.get('unreachable'):
        print('check_ledger: cross-check - %d pr/ ref(s) named by the ledger could not be fetched here '
              '(%s); rows on them are reported as unverifiable, never as absent'
              % (len(coll['unreachable']), ', '.join(sorted(coll['unreachable']))))
    ref_line = ('ref set: refs scanned %d (origin %d, heads %d), pr refs fetched %d of %d named, '
                '%d unreachable'
                % (coll['refs'], coll['origin_count'], coll['head_count'], coll['pr_fetched'],
                   coll['pr_named'], len(coll['unreachable'])))
    print('check_ledger: ' + ref_line)
    print('check_ledger: collisions - refs scanned %d, re-claimed %d, unmerged duplicates %d, '
          'below the floor %d, recorded in the ledger %d'
          % (coll['refs'], len(coll['reclaimed']), len(coll['unmerged']), len(coll['below']),
             len(coll['recorded'])))
    if coll['below']:
        print('check_ledger: below the ledger floor %d, information only: %s'
              % (FLOOR, ', '.join(sorted((n for n, _, _ in coll['below']),
                                         key=lambda x: int(re.match(r'\d+', x).group(0))))))
    if unverifiable:
        print('check_ledger: UNVERIFIABLE FROM THIS TREE: %d, against the ref set above - a row whose refs '
              'this run could not read is not reported as wrong. How many there are is a function of the '
              "runner's ref set, not a property of the ledger. To make them checkable, fetch the mirrors: "
              "git fetch origin '+refs/pull/*/head:refs/remotes/pull/*'" % len(unverifiable))
        for u in unverifiable:
            print('check_ledger:   %s' % u)
    if args.fetch_unchecked:
        # THE FETCH RUNS BEFORE ANY DIAGNOSTIC ABOUT LINES IT CANNOT READ, and it used to be the other way
        # round: one unparsed line returned 2 here, so the second pass attempted nothing for any row in
        # the run, and the next invocation then reported that those refs exist on origin and were still
        # unreadable when they had never been tried. A line no parser can read is carried to
        # classify_unchecked, which puts it in class two - the run is red for the right reason, and the
        # line is named. What stays here is the guidance, not a refusal.
        fetch_unchecked(root, unchecked_refs(unverifiable))
        unreadable = unparsed_unchecked(unverifiable)
        if unreadable:
            print('check_ledger: %d unverifiable line(s) name no ref this tool can read, so the second pass '
                  'fetched nothing for them; they are reported below as COULD NOT READ:' % len(unreadable))
            for line in unreadable[:5]:
                print('check_ledger:   %s' % line)
            print('check_ledger: this is a defect in the message shapes this tool writes, not in the ledger '
                  'or the checkout: teach UNCHECKED_REF_RE the shape above, or make that message state its '
                  'refs in a shape the regex reads.')
    absent = unreadable = unparsed = None
    if not findings and unverifiable:
        absent, unreadable, unparsed = classify_unchecked(root, unverifiable)
    lines, rc = closing_state(findings, unverifiable, args.tree_ref, absent, unreadable, unparsed)
    for line in lines:
        print(line)
    if args.summary:
        for ref in unchecked_refs(unverifiable):
            print('check_ledger: UNCHECKED REF: %s' % ref)
        for line in summary_lines(findings, unverifiable, ref_line, rc, args.tree_ref):
            print(line)
    return rc


if __name__ == '__main__':
    sys.exit(main())
