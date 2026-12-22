#!/usr/bin/env python3
"""Every row in the rule table that has no check must be named in the paragraph
that lists the gaps.

R9 says a check that reports a count reports what it examined against what
exists, and fails when the two differ. This is R9 applied to the rule table
itself, which is a document that reports a count of enforced rules. The table is
eleven rows; the paragraph under it says which of them are not enforced. Those
two lists are written by hand, in the same file, by people who are reading for
the rule and not for the correspondence, so they drift the way every hand-written
pair drifts: a row picks up a NOT ENFORCED clause and the paragraph keeps
describing the table as it was.

The one this was built for: R6 says it is enforced inside the applier and not
outside one. A partial gap reads like an enforced row at a glance, so it survived
every read of that paragraph. A script found it in one run.

What it proves: every row carrying a gap clause is named in the paragraph, and
every row the paragraph names exists. What it does not prove: that a row's
classification is right. A row whose wording hides its own gap reads as enforced
here exactly as it does to a person.

Fail closed. A row it cannot classify fails rather than passing, and so does a
table with no paragraph to compare against. The summary says how many rows were
compared against how many exist, so a table that grows a row this check cannot
read says "compared 11 of 12" instead of reporting a clean run.

Usage:
    python3 tool/check_honest_state.py [--file PATH] [--self-test]

Exit codes:
    0  every row with a gap is named in the paragraph
    1  a gap row is unnamed, the paragraph names a row that does not exist, a row
       cannot be classified, or the paragraph is not in the file
"""
import argparse
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_FILE = 'AGENTS.md'

ROW = re.compile(r'^\|\s*(R\d+)\s*\|')
SECTION = re.compile(r'^##\s+0\.')
HEADING = re.compile(r'^#{2,4}\s+The honest state of this table')
GAP = re.compile(r'NOT ENFORCED|does not enforce', re.I)
MENTION = re.compile(r'\bR\d+\b')


def cells(line):
    body = line.strip()
    if body.startswith('|'):
        body = body[1:]
    if body.endswith('|'):
        body = body[:-1]
    return [c.strip() for c in body.split('|')]


def section_0(lines):
    start = None
    for i, line in enumerate(lines):
        if SECTION.match(line):
            start = i
            break
    if start is None:
        return None
    end = len(lines)
    for i in range(start + 1, len(lines)):
        if lines[i].startswith('## '):
            end = i
            break
    return lines[start:end]


def paragraph(lines):
    for i, line in enumerate(lines):
        if HEADING.match(line):
            body = []
            for line2 in lines[i + 1:]:
                if line2.startswith('#') or line2.strip() == '---':
                    break
                body.append(line2)
            return ' '.join(body)
    return None


def audit(path):
    """Return (problems, summary) for one file."""
    with open(path, encoding='utf-8') as fh:
        lines = fh.read().split('\n')

    rows, unclassified = {}, []
    for line in lines:
        m = ROW.match(line)
        if not m:
            continue
        parts = cells(line)
        if len(parts) < 3 or not parts[2].strip():
            unclassified.append(m.group(1))
            continue
        rows[m.group(1)] = parts[2]

    if not rows and not unclassified:
        return ['no rule row was found in %s, so nothing was compared. An empty input is '
                'not a pass.' % os.path.basename(path)], ''

    sec = section_0(lines)
    if sec is None:
        return ['no section 0 in %s: the table this check guards is not in the tree.'
                % os.path.basename(path)], ''

    text = paragraph(sec if sec else lines)
    if text is None:
        return ['no "The honest state of this table" paragraph, so there is nothing to '
                'compare the table against. A missing paragraph is not a pass.'], ''

    problems = []
    for rid in unclassified:
        problems.append('%s has no third cell, so this check cannot tell whether it needs a '
                        'check or has one. Fail closed: give it a cell.' % rid)

    gaps = sorted((rid for rid, cell in rows.items() if GAP.search(cell)),
                  key=lambda s: int(s[1:]))
    named = set(MENTION.findall(text))
    for rid in gaps:
        if rid not in named:
            problems.append('%s carries a gap clause and the paragraph does not name it: %s'
                            % (rid, rows[rid]))

    for rid in sorted(named - set(rows), key=lambda s: int(s[1:])):
        problems.append('the paragraph names %s, which is not a row in the table' % rid)

    summary = ('honest_state: compared %d of %d row(s); %d carry a gap clause and %d of them '
               'are named in the paragraph'
               % (len(rows), len(rows) + len(unclassified), len(gaps),
                  len([r for r in gaps if r in named])))
    return problems, summary


def self_test():
    header = '## 0. Rules are checks, not sentences\n\n| # | Rule | What fails |\n|---|---|---|\n'
    footer = '\n### The honest state of this table\n\nPARA\n\n---\n\n## 1. Next\n'
    failures = []

    def file(rows, para):
        d = tempfile.mkdtemp(prefix='honest-state-')
        p = os.path.join(d, 'AGENTS.md')
        with open(p, 'w', encoding='utf-8') as fh:
            fh.write(header + '\n'.join(rows) + footer.replace('PARA', para))
        return d, p

    enforced = '| R1 | a rule | `tool/check_x.py` fails. |'
    gap = '| R2 | a rule | **NOT ENFORCED:** nothing fails. |'
    partial = '| R3 | a rule | `tool/check_y.py` inside the applier. **NOT ENFORCED outside it.** |'

    cases = [
        ('a gap row is named', [enforced, gap], 'R2 has none.', 0),
        ('a gap row is unnamed', [enforced, gap], 'R1 is checked.', 1),
        ('a partial gap that reads like an enforced row', [enforced, partial], 'R1 is checked.', 1),
        ('the paragraph names a row that does not exist', [enforced], 'R9 has none.', 1),
        ('a row with no third cell fails closed', ['| R4 | a rule | |'], 'R4 is fine.', 1),
        ('no paragraph at all', [enforced, gap], '', 1),
    ]
    for name, rows, para, expected in cases:
        d, p = file(rows, para)
        problems, _ = audit(p)
        got = 1 if problems else 0
        if got != expected:
            failures.append('%s: expected exit %d, got %d (%s)'
                            % (name, expected, got, problems[:1]))
        import shutil
        shutil.rmtree(d, ignore_errors=True)

    if failures:
        for f in failures:
            sys.stderr.write('check_honest_state --self-test: %s\n' % f)
        return 1
    print('check_honest_state --self-test: %d case(s), all as expected' % len(cases))
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--file', default=None)
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    path = args.file or os.path.join(ROOT, DEFAULT_FILE)
    if not os.path.exists(path):
        print('honest_state: %s is not in the tree, so nothing was compared. An empty input '
              'is not a pass.' % os.path.relpath(path, ROOT))
        return 1
    problems, summary = audit(path)
    for p in problems:
        print('honest_state: %s' % p)
    if summary:
        print(summary)
    if problems:
        return 1
    print('honest_state: ok, the paragraph accounts for every row that has no check')
    return 0


if __name__ == '__main__':
    sys.exit(main())
