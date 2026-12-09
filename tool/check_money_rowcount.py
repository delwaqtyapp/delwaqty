#!/usr/bin/env python3
"""Refuse a ROW_COUNT read in a money-path migration, and refuse a new one
arriving inside spliced function text.

`GET DIAGNOSTICS ... = ROW_COUNT` describes the last SQL statement executed, not
the statement you are looking at. One statement in between and the number belongs
to something else. Nothing errors. The number then feeds a branch that decides
whether money moved.

Two populations, both counted in the output:

  banned   a `GET DIAGNOSTICS` statement in a migration whose name matches the
           money pattern below. Fourteen sites in thirteen files today.
  spliced  a `GET DIAGNOSTICS` inside a string literal, anywhere under
           supabase/migrations. This repo patches live function bodies by
           splicing text, so that is how a new one actually arrives, and a check
           over parsed statements would be green for the one case that matters.
           Ten sites in two files today.

Both populations sit in the baseline, one entry per file with the number of sites
in it and the reason written next to it. The number is exact: one more site than
the entry says fails, and one fewer fails too, so the file can only be edited
down as sites are converted. A file with no entry fails outright. Comments are
counted and then ignored: they are neither executed nor spliced.

What this does not enforce: a migration whose name does not match the money
pattern, which is why the summary line prints the repo-wide number. The rule
covers fourteen of a hundred and twenty-seven statements and the output says so.

Usage:
    python3 tool/check_money_rowcount.py [--root DIR] [--baseline PATH] [--self-test]

Exit codes:
    0  no un-baselined site, and no baseline entry that has drifted
    1  a site that should not be there, or an entry whose count no longer matches
"""
import argparse
import glob
import os
import re
import shutil
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# A migration is money-path when its name says so. The list is deliberately
# broad: a name that misses costs a site its guard, and a name that over-matches
# costs one baseline entry.
MONEY_NAME = re.compile(
    r'(cashier|payment|wallet|invoice|settle|ledger|charge|refund|payout|sale|'
    r'credit|commission|debt|balance|fare|fee|price|money)',
    re.I,
)

KEYWORD = re.compile(r'GET\s+DIAGNOSTICS', re.I)


def classify(text):
    """Every GET DIAGNOSTICS in text, with its kind and line.

    Kinds: statement (executed), literal (inside a string), comment (inside a
    comment). Dollar quotes are transparent, because in this repo they hold DO
    blocks and function bodies, which is code; single quotes are opaque, because
    they hold the text a migration splices.
    """
    hits = []
    i, n = 0, len(text)
    state = 'code'
    while i < n:
        if state == 'code':
            if text.startswith('--', i):
                state = 'line_comment'
                i += 2
                continue
            if text.startswith('/*', i):
                state = 'block_comment'
                i += 2
                continue
            if text[i] == "'":
                state = 'string'
                i += 1
                continue
            if text[i] == '$':
                m = re.match(r'\$[A-Za-z_]*\$', text[i:])
                if m:
                    tag = m.group(0)
                    start = i + len(tag)
                    end = text.find(tag, start)
                    if end < 0:
                        end = n
                    for offset, kind in classify(text[start:end]):
                        hits.append((start + offset, kind))
                    i = end + len(tag)
                    continue
            if KEYWORD.match(text, i):
                hits.append((i, 'statement'))
                i += 16
                continue
            i += 1
        elif state == 'line_comment':
            if text[i] == '\n':
                state = 'code'
            elif KEYWORD.match(text, i):
                hits.append((i, 'comment'))
            i += 1
        elif state == 'block_comment':
            if text.startswith('*/', i):
                state = 'code'
                i += 2
                continue
            if KEYWORD.match(text, i):
                hits.append((i, 'comment'))
            i += 1
        else:  # inside a single-quoted string
            if text[i] == '\\' and i + 1 < n:
                i += 2
                continue
            if text[i] == "'":
                if i + 1 < n and text[i + 1] == "'":
                    i += 2
                    continue
                state = 'code'
                i += 1
                continue
            if KEYWORD.match(text, i):
                hits.append((i, 'literal'))
            i += 1
    return hits


def line_at(text, offset):
    start = text.rfind('\n', 0, offset) + 1
    end = text.find('\n', offset)
    if end < 0:
        end = len(text)
    return ' '.join(text[start:end].split())


def read_baseline(path):
    """(file, kind) -> (count, reason). Raises ValueError on a malformed line."""
    entries = {}
    if not os.path.exists(path):
        return entries
    with open(path, encoding='utf-8') as fh:
        for number, raw in enumerate(fh, 1):
            line = raw.rstrip('\n')
            if not line.strip() or line.lstrip().startswith('#'):
                continue
            parts = line.split('\t')
            if len(parts) != 4 or not parts[2].strip().isdigit() or not parts[3].strip():
                raise ValueError('line %d: expected file<TAB>kind<TAB>count<TAB>reason, got %r'
                                 % (number, line))
            entries[(parts[0].strip(), parts[1].strip())] = (int(parts[2]), parts[3].strip())
    return entries


def scan(root):
    """Classify every hit in the tree and group the two populations by file."""
    migrations = sorted(glob.glob(os.path.join(root, 'supabase', 'migrations', '*.sql')))
    banned, spliced = {}, {}
    lines = {}
    total = {'statement': 0, 'literal': 0, 'comment': 0}
    files_with_hits = 0
    money_files = 0
    for path in migrations:
        name = os.path.basename(path)
        with open(path, encoding='utf-8', errors='replace') as fh:
            text = fh.read()
        hits = classify(text)
        if hits:
            files_with_hits += 1
        money = bool(MONEY_NAME.search(name))
        if money and any(kind == 'statement' for _, kind in hits):
            money_files += 1
        for offset, kind in hits:
            total[kind] += 1
            lines.setdefault((name, kind), []).append(line_at(text, offset))
            if kind == 'statement' and money:
                banned[(name, kind)] = banned.get((name, kind), 0) + 1
            elif kind == 'literal':
                spliced[(name, kind)] = spliced.get((name, kind), 0) + 1
    return {
        'files': len(migrations),
        'files_with_hits': files_with_hits,
        'money_files': money_files,
        'total': total,
        'banned': banned,
        'spliced': spliced,
        'lines': lines,
    }


ADVICE = {
    'statement': 'replace it with RETURNING col INTO where the DML touches at most one row '
                 '(INTO STRICT where exactly one is the contract), or with a data-modifying '
                 'CTE where the count is the point: '
                 'WITH hit AS (UPDATE ... RETURNING 1) SELECT count(*) INTO v_n FROM hit;',
    'literal': 'a string literal carrying the keyword is either anchor text this repo already '
               'has, which belongs in the baseline with its reason, or a function body being '
               'spliced into place, which is the route this population exists to close. A '
               'spliced body gets a reviewed baseline entry, never a rename.',
}


def run(root, baseline_path, out=sys.stdout):
    result = scan(root)
    problems = 0
    if not result['files']:
        print('money_rowcount: no .sql file was found under %s, so nothing was checked. '
              'An empty input is not a pass.'
              % os.path.join(root, 'supabase', 'migrations'), file=out)
        return 1
    try:
        baseline = read_baseline(baseline_path)
    except ValueError as exc:
        print('money_rowcount: %s' % exc, file=out)
        return 1

    used = set()
    for label, population in (('banned', result['banned']), ('spliced', result['spliced'])):
        for key in sorted(population):
            actual = population[key]
            entry = baseline.get(key)
            if entry is None:
                print('money_rowcount: %s site in %s (%d of them, nothing in the baseline)'
                      % (label, key[0], actual), file=out)
                for line in result['lines'][key]:
                    print('    %s' % line, file=out)
                print('money_rowcount: %s' % ADVICE[key[1]], file=out)
                problems += 1
                continue
            used.add(key)
            if actual != entry[0]:
                direction = ('one more than the baseline says, so a new site arrived'
                             if actual > entry[0]
                             else 'fewer than the baseline says, so lower it')
                print('money_rowcount: %s in %s: baseline says %d, found %d (%s)'
                      % (label, key[0], entry[0], actual, direction), file=out)
                for line in result['lines'][key]:
                    print('    %s' % line, file=out)
                problems += 1

    for key in sorted(set(baseline) - used):
        print('money_rowcount: baseline entry matches no site at all, so delete it: %s %s'
              % (key[0], key[1]), file=out)
        problems += 1

    t = result['total']
    print('', file=out)
    print('money_rowcount: %d in scope (%d statement(s) in %d money-path file(s)), '
          '%d statement(s) across %d of %d migration file(s), %d string literal(s) and '
          '%d comment line(s) counted separately'
          % (sum(result['banned'].values()), sum(result['banned'].values()),
             result['money_files'], t['statement'], result['files_with_hits'],
             result['files'], t['literal'], t['comment']), file=out)
    print('money_rowcount: the rule bans the money-path sites only. The repo-wide number is '
          'printed so the population it does not cover stays visible instead of being '
          'forgotten.', file=out)
    if problems:
        return 1
    print('money_rowcount: ok, every site is accounted for by the baseline', file=out)
    return 0


def self_test():
    """The five runs that matter, in the order they have to happen.

    The third is the whole point: a new GET DIAGNOSTICS inside spliced text has to
    fail even when the baseline is intact, because that is how one actually
    arrives.
    """
    failures = []

    def tree(body, baseline=None, name='900_wallet_x.sql'):
        d = tempfile.mkdtemp(prefix='money-rowcount-')
        os.makedirs(os.path.join(d, 'supabase', 'migrations'))
        os.makedirs(os.path.join(d, 'tool'))
        with open(os.path.join(d, 'supabase', 'migrations', name), 'w', encoding='utf-8') as fh:
            fh.write(body)
        bpath = os.path.join(d, 'tool', 'baseline.txt')
        if baseline is not None:
            with open(bpath, 'w', encoding='utf-8') as fh:
                fh.write(baseline)
        return d, bpath

    def quiet(d, b):
        with open(os.devnull, 'w') as devnull:
            return run(d, b, out=devnull)

    stmt = ("DO $$\nBEGIN\n  UPDATE public.wallets SET balance = 0 WHERE id = 1;\n"
            "  GET DIAGNOSTICS v_n = ROW_COUNT;\nEND $$;\n")
    anchor = ("DO $$\nBEGIN\n  IF position('GET DIAGNOSTICS v_n = ROW_COUNT' IN v_def) = 0 THEN\n"
              "    RAISE EXCEPTION 'no';\n  END IF;\nEND $$;\n")

    # 1. a banned site with no baseline is red
    d, b = tree(stmt)
    if quiet(d, b) != 1:
        failures.append('a money-path ROW_COUNT with no baseline was not refused')
    shutil.rmtree(d, ignore_errors=True)

    # 2. the same site, baselined at the right count, is green
    d, b = tree(stmt, '900_wallet_x.sql\tstatement\t1\tthe rule is new and this site '
                      'predates it\n')
    if quiet(d, b) != 0:
        failures.append('a correctly baselined site did not pass, so the baseline does not work')
    shutil.rmtree(d, ignore_errors=True)

    # 3. a new hit inside spliced text is red even with the baseline intact
    d, b = tree(anchor, '900_wallet_x.sql\tliteral\t1\tanchor text the migration searches for\n')
    with open(os.path.join(d, 'supabase', 'migrations', '901_innocent_name.sql'), 'w',
              encoding='utf-8') as fh:
        fh.write("DO $$\nBEGIN\n  EXECUTE 'SELECT 1; GET DIAGNOSTICS v_n = ROW_COUNT';\nEND $$;\n")
    if quiet(d, b) != 1:
        failures.append('a new GET DIAGNOSTICS inside spliced text was not refused, which is '
                        'the one case the spliced population exists for')
    shutil.rmtree(d, ignore_errors=True)

    # 4. a second site in a file whose count is already baselined is red, so the
    #    baseline cannot be satisfied by a shape that repeats
    d, b = tree(anchor + anchor,
                '900_wallet_x.sql\tliteral\t1\tanchor text the migration searches for\n')
    if quiet(d, b) != 1:
        failures.append('a second copy of a baselined shape passed, so the count is not exact')
    shutil.rmtree(d, ignore_errors=True)

    # 5. a statement in a file whose name says nothing about money is out of scope for
    #    the ban, and is still counted in the repo-wide line
    d, b = tree(stmt, name='900_unrelated.sql')
    if quiet(d, b) != 0:
        failures.append('a statement in a non-money file was banned, so the scope is wider '
                        'than the rule says')
    shutil.rmtree(d, ignore_errors=True)

    # 6. a tree with no migrations at all refuses instead of passing over nothing
    d, b = tree(stmt)
    os.remove(os.path.join(d, 'supabase', 'migrations', '900_wallet_x.sql'))
    if quiet(d, b) != 1:
        failures.append('an empty migrations directory passed, which is the defect the '
                        'zero-input runner exists for')
    shutil.rmtree(d, ignore_errors=True)

    # 7. a baseline entry whose site is gone is red, so the file only shrinks
    d, b = tree(stmt, '900_wallet_x.sql\tstatement\t2\tstale\n')
    if quiet(d, b) != 1:
        failures.append('a baseline count above the real count did not fail, so the file can '
                        'only grow')
    shutil.rmtree(d, ignore_errors=True)

    if failures:
        for f in failures:
            sys.stderr.write('check_money_rowcount --self-test: %s\n' % f)
        return 1
    print('check_money_rowcount --self-test: 7 case(s), all as expected')
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--root', default=None)
    ap.add_argument('--baseline', default=None)
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    root = args.root or ROOT
    baseline = args.baseline or os.path.join(root, 'tool', 'check_money_rowcount_baseline.txt')
    return run(root, baseline)


if __name__ == '__main__':
    sys.exit(main())
