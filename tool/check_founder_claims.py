#!/usr/bin/env python3
"""Refuse a claim about the founder, or about production, that nothing backs.

Two defects, one shape. A migration header said "Founder decision 2026-12-19" for
the pharmacy directory and no message from him carries it. Another said 1366 was
not applied, and it was applied - six closures present, measured on production.
Both are documents asserting a state nobody measured, both read as authority, and
no checker in this repository could see either: a comment parses, and a sentence
pins nothing.

So two claims are checked, in the files that ship:

  the founder   a line that says he decided, approved, directed, corrected, asked
                or wanted something must name an entry of the register in
                docs/FOUNDER_DECISIONS.md, by id, on that line. An entry carries
                the date, the channel, the message id and the sentence he actually
                wrote, or is marked UNSOURCED with what would end that.

  production    a line that says something is not applied, unapplied, absent from
                production or absent until a later file must name a measurement
                entry, by id, on that line. An entry carries the query that
                decided it, the date it was run and the result - because a header
                that says "not applied" with no query behind it is the same
                failure as a header that says "founder decision" with no message.

What is matched is the claim, not the word. `founder nav` is a widget key in a
hundred Dart tests and `founderNavBlur` is a constant; neither says he decided
anything, and a phrase list of the spellings someone thought of is how a guard
grows holes. The founder pattern requires an authority word near the noun; the
production pattern requires the state, not the object.

The baseline is the debt that existed when this landed: every claim today without
an id, one per line, with what it would take to source it. It only shrinks - a
baselined line that gains an id, or that no longer matches, fails this check, so
the entry has to be deleted rather than forgotten.

What this proves: a new claim of his authority, or of production's state, names an
entry that exists.
What it does not prove: that the message id, or the query, is real. Nothing in a
file can read a message or run a query, so that half is the reviewer's, and both
register blocks say so at their own top rather than implying a check that is not
there.

Usage:
    python3 tool/check_founder_claims.py [--root DIR]
    python3 tool/check_founder_claims.py --self-test
"""
import argparse
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

REGISTER = os.path.join('docs', 'FOUNDER_DECISIONS.md')
BASELINE = os.path.join('tool', 'check_founder_claims_baseline.txt')
FOUNDER_BEGIN, FOUNDER_END = '<!-- REGISTER:BEGIN -->', '<!-- REGISTER:END -->'
MEASURED_BEGIN, MEASURED_END = '<!-- MEASUREMENTS:BEGIN -->', '<!-- MEASUREMENTS:END -->'

# Where a claim can ship from. docs/ is excluded on purpose: the register and the
# handoffs are where decisions are discussed, and requiring the register to cite
# itself would be a loop.
SCAN = (
    ('supabase', ('.sql',)),
    ('lib', ('.dart',)),
    ('test', ('.dart',)),
    ('tool', ('.txt', '.sh', '.py')),
)

FOUNDER_CLAIM = re.compile(
    r"\bfounder'?s?\b[^.\n]{0,60}\b(decision|decisions|decided|approval|approved|"
    r"approves|direction|directed|rule|rules|instruction|instructed|said|says|asked|"
    r"wanted|wants|chose|choice|requirement|required|correction|corrected|verbatim|"
    r"mockup|image)\b|\bby founder\b",
    re.IGNORECASE)

PRODUCTION_CLAIM = re.compile(
    r"\b(not applied|unapplied|never applied|absent until|is not applied|"
    r"not present in production|not in production)\b",
    re.IGNORECASE)

# (name, pattern, any id, the id kind it needs, block start, block end, roots)
# A production claim is only checked under supabase/: that is where a migration header
# asserting an object is absent ships to production. The tools describe their own state
# machines in the same words ("not applied" is what the applier calls a migration it has
# not run), and a claim about the applier's logic is not a claim about the database.
CLASSES = (
    ('founder', FOUNDER_CLAIM, re.compile(r'PM-\d{8}-\d{2}|DL-\d{8}-\d{2}'),
     re.compile(r'DL-\d{8}-\d{2}'), FOUNDER_BEGIN, FOUNDER_END,
     ('supabase', 'lib', 'test', 'tool')),
    ('production', PRODUCTION_CLAIM, re.compile(r'PM-\d{8}-\d{2}'),
     re.compile(r'PM-\d{8}-\d{2}'), MEASURED_BEGIN, MEASURED_END,
     ('supabase/migrations', 'supabase/rollback')),
)

# A production claim is a comment, not a message. `RAISE EXCEPTION '1217 is not
# applied'` is a runtime guard telling the operator what to run next; a header saying
# "not applied to production" is the claim that misled a reader. The line is checked
# only when it is a comment, and only in the files that ship to the database.
COMMENT = re.compile(r'^\s*(--|#|//|/\*|\*)')

ROW = re.compile(r'^\|\s*((?:DL|PM)-\d{8}-\d{2})\s*\|')


def read_block(root, begin, end):
    """{id: row} from one register block, or a refusal."""
    path = os.path.join(root, REGISTER)
    if not os.path.isfile(path):
        raise SystemExit('refused: %s is missing, so no claim can be sourced' % REGISTER)
    text = open(path, encoding='utf-8').read()
    if begin not in text or end not in text:
        raise SystemExit(
            'refused: %s carries no %s ... %s block, so there is nothing to check a '
            'claim against' % (REGISTER, begin, end))
    block = text.split(begin, 1)[1].split(end, 1)[0]
    entries = {}
    for line in block.splitlines():
        match = ROW.match(line.strip())
        if match:
            entries[match.group(1)] = line.strip()
    if not entries:
        raise SystemExit(
            'refused: the %s block in %s is empty, so every claim would be refused for '
            'the wrong reason' % (begin, REGISTER))
    return entries


def read_baseline(root):
    """{('path', line): reason} - the debt that existed when this landed."""
    path = os.path.join(root, BASELINE)
    if not os.path.isfile(path):
        return {}
    out = {}
    for raw in open(path, encoding='utf-8'):
        line = raw.rstrip('\n')
        if not line.strip() or line.lstrip().startswith('#'):
            continue
        head, _, reason = line.partition('#')
        where = head.strip()
        if ':' not in where:
            raise SystemExit('refused: baseline line %r names no file:line' % line)
        file_part, _, number = where.rpartition(':')
        out[(file_part.strip(), int(number))] = reason.strip()
    return out


def lines(root):
    """[(path, number, text)] for every line of every scanned file."""
    found = []
    for top, suffixes in SCAN:
        base = os.path.join(root, top)
        if not os.path.isdir(base):
            continue
        for directory, _, files in os.walk(base):
            for name in sorted(files):
                if not name.endswith(suffixes):
                    continue
                full = os.path.join(directory, name)
                rel = os.path.relpath(full, root)
                if rel in (BASELINE, os.path.join('tool', 'check_founder_claims.py')):
                    continue
                try:
                    text = open(full, encoding='utf-8', errors='replace').read()
                except OSError:
                    continue
                for number, line in enumerate(text.splitlines(), 1):
                    found.append((rel, number, line))
    if not found:
        raise SystemExit(
            'refused: not one file under supabase/, lib/, test/ or tool/ was examined, '
            'so nothing here says anything about the tree')
    return found


def run(root):
    everything = lines(root)
    baseline = read_baseline(root)
    failures, stale, summary, seen = [], [], [], set()
    for name, claim, any_id, wanted_id, begin, end, roots in CLASSES:
        entries = read_block(root, begin, end)
        sourced = excused = refused = 0
        for path, number, text in everything:
            if not claim.search(text):
                continue
            if not any(path == r or path.startswith(r + os.sep) for r in roots):
                continue
            if name == 'production' and not COMMENT.match(text):
                continue
            seen.add((path, number))
            ids = wanted_id.findall(text)
            if ids:
                missing = [i for i in ids if i not in entries]
                if missing:
                    failures.append('%s:%d names %s, which the %s register does not carry'
                                    % (path, number, ', '.join(missing), name))
                else:
                    sourced += 1
                continue
            if any_id.search(text) and wanted_id is not any_id:
                # a production claim citing a founder id, or the reverse: the id is
                # the wrong kind, and a wrong kind is not a source.
                failures.append('%s:%d names an id of the wrong register for a %s claim'
                                % (path, number, name))
                continue
            if (path, number) in baseline:
                excused += 1
                continue
            refused += 1
            failures.append('%s:%d claims the %s with no register id'
                            % (path, number, name))
        summary.append('%s: %d sourced, %d baselined, %d refused, %d register entr(ies)'
                       % (name, sourced, excused, refused, len(entries)))

    for (path, number), reason in sorted(baseline.items()):
        if (path, number) not in seen:
            stale.append('%s:%d is baselined, but no line there makes a claim any more'
                         % (path, number))

    for line in failures + stale:
        print('FAIL %s' % line)
    for line in summary:
        print(line)
    print('the message ids and the queries are the reviewer\'s to check, not this '
          'file\'s')
    return 0 if not failures and not stale else 1


def case(name, files, register_rows, measured_rows, baseline_rows, want):
    with tempfile.TemporaryDirectory() as root:
        os.makedirs(os.path.join(root, 'docs'))
        os.makedirs(os.path.join(root, 'supabase', 'migrations'))
        os.makedirs(os.path.join(root, 'tool'))
        with open(os.path.join(root, REGISTER), 'w', encoding='utf-8') as handle:
            handle.write('# register\n%s\n' % FOUNDER_BEGIN)
            for row in register_rows:
                handle.write('%s\n' % row)
            handle.write('%s\n%s\n' % (FOUNDER_END, MEASURED_BEGIN))
            for row in measured_rows:
                handle.write('%s\n' % row)
            handle.write('%s\n' % MEASURED_END)
        with open(os.path.join(root, BASELINE), 'w', encoding='utf-8') as handle:
            for row in baseline_rows:
                handle.write('%s\n' % row)
        for rel, body in files.items():
            full = os.path.join(root, rel)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with open(full, 'w', encoding='utf-8') as handle:
                handle.write(body)
        try:
            got = run(root)
        except SystemExit as exc:
            got = str(exc)
        ok = got == want
        print('%s %s' % ('ok  ' if ok else 'FAIL', name))
        if not ok:
            print('     wanted %r, got %r' % (want, got))
        return ok


FOUNDER_ROW = '| DL-20261212-01 | 2026-12-12 | phone | UNSOURCED | x | y | z |'
MEASURED_ROW = '| PM-20261222-01 | 2026-12-22 | select 1 | x present | 1366 |'


def self_test():
    ok = True
    ok &= case('a founder claim with a register id passes',
               {'supabase/migrations/1_x.sql': '-- Founder decision DL-20261212-01: x\n'},
               [FOUNDER_ROW], [MEASURED_ROW], [], 0)
    ok &= case('a founder claim with no id fails',
               {'supabase/migrations/1_x.sql': '-- Founder decision 2026-12-12: x\n'},
               [FOUNDER_ROW], [MEASURED_ROW], [], 1)
    ok &= case('a founder claim naming an id the register lacks fails',
               {'supabase/migrations/1_x.sql': '-- Founder decision DL-20260101-09: x\n'},
               [FOUNDER_ROW], [MEASURED_ROW], [], 1)
    ok &= case('a baselined claim is excused',
               {'supabase/migrations/1_x.sql': '-- Founder decision 2026-12-12: x\n'},
               [FOUNDER_ROW], [MEASURED_ROW],
               ['supabase/migrations/1_x.sql:1  # debt'], 0)
    ok &= case('a stale baseline entry fails',
               {'supabase/migrations/1_x.sql': '-- nothing to see\n'},
               [FOUNDER_ROW], [MEASURED_ROW],
               ['supabase/migrations/1_x.sql:1  # debt'], 1)
    ok &= case('the word inside an identifier is not a claim',
               {'lib/a.dart': 'static const double founderNavBlur = 22.0;\n'},
               [FOUNDER_ROW], [MEASURED_ROW], [], 0)
    ok &= case('a production claim with no measurement fails',
               {'supabase/migrations/1_x.sql': '-- 9 is not applied on production\n'},
               [FOUNDER_ROW], [MEASURED_ROW], [], 1)
    ok &= case('a production claim with a measurement passes',
               {'supabase/migrations/1_x.sql': '-- 9 is not applied (PM-20261222-01)\n'},
               [FOUNDER_ROW], [MEASURED_ROW], [], 0)
    ok &= case('a production claim citing a founder id fails',
               {'supabase/migrations/1_x.sql': '-- 9 is not applied (DL-20261212-01)\n'},
               [FOUNDER_ROW], [MEASURED_ROW], [], 1)
    ok &= case('nothing examined at all is refused',
               {}, [FOUNDER_ROW], [MEASURED_ROW], [],
               'refused: not one file under supabase/, lib/, test/ or tool/ was '
               'examined, so nothing here says anything about the tree')
    ok &= case('an empty founder block is refused',
               {'supabase/migrations/1_x.sql': '-- Founder decision DL-20261212-01: x\n'},
               [], [MEASURED_ROW], [],
               'refused: the %s block in docs/FOUNDER_DECISIONS.md is empty, so every '
               'claim would be refused for the wrong reason' % FOUNDER_BEGIN)
    print('self-test: %s' % ('all cases pass' if ok else 'FAILED'))
    return 0 if ok else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', default=ROOT)
    parser.add_argument('--self-test', action='store_true')
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    return run(os.path.abspath(args.root))


if __name__ == '__main__':
    sys.exit(main())
