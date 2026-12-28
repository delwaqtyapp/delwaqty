#!/usr/bin/env python3
"""A migration's removed-text pattern list and the array that mirrors it must be the same set.

Why this exists. 1423 carries a tripwire: the texts it removed, each asserted gone from the bodies
it rewrote. It runs once, at the migration's own position, and can never see a later re-emit. The
pgTAP test carries the same list as a standing check that runs on every CI run - and on
2026-12-26 that copy held twelve of the fourteen, missing the two DECLARATION forms
('v_stock integer;', 'v_prev_stock integer') while its header called them "the thirteen texts".
Three things were wrong and each was invisible to the other two: the array was short, the word
matched neither list, and nothing compared either to the source. The array is the standing check,
so a body re-emitted with an integer shelf would have shown a 0.4 kg shelf as 0 on the reconcile
screen with CI silent.

What it checks, in both directions:
  * set equality between the migration's list and each test array that mirrors it - names, not
    counts, so a short list and a long list both fail and the finding names the entries;
  * no duplicates on either side, because a set comparison that ignores a repeat calls two
    different lists equal;
  * a stated count in the TEST file ("fourteen texts", "12 patterns") matches the array in it.

  The count half reads the test only, and it learned that from its first run: on 1423 it fired on
  the migration's own "Two texts, and the second one was found after the first pass" - a sentence
  about two texts inside one block, next to a list of fourteen. A migration's comments are allowed
  to talk about a few texts; the standing copy's count is the one that must agree with its array,
  and that is the word that was wrong on 2026-12-26.

What it refuses to do. A comparison that silently compares nothing is the bug it exists to catch,
so an empty population is exit 2, not a pass: no migration carrying a list, or no test array to
compare against, means this check cannot answer.

Usage:
    python3 tool/check_pattern_lists.py [--root DIR] [--self-test]

Exit codes:
    0  every pair agrees and every stated count matches
    1  a pair disagrees, a list repeats an entry, or a stated count is wrong
    2  refused: nothing was compared (no list found, or no mirror to compare it with)
"""
import argparse
import os
import re
import sys
import tempfile

ARRAY_RE = re.compile(r"v_patterns\s+text\[\]\s*:=\s*ARRAY\[(.*?)\]\s*;", re.S)
ENTRY_RE = re.compile(r"'((?:[^']|'')*)'")
WORD_NUMBERS = {
    'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8,
    'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14,
    'fifteen': 15, 'sixteen': 16, 'seventeen': 17, 'eighteen': 18, 'nineteen': 19, 'twenty': 20,
}
STATED_RE = re.compile(r"\b(\d{1,3}|" + '|'.join(WORD_NUMBERS) + r")\s+(?:removed\s+)?(?:texts|patterns)\b",
                       re.I)


def strip_comments(sql):
    """Drop -- comments so a quoted string inside one cannot be read as an entry."""
    return '\n'.join(re.sub(r'--.*$', '', line) for line in sql.split('\n'))


def entries(path):
    """The list in a file, or None when the file carries no pattern array."""
    with open(path, encoding='utf-8') as f:
        sql = f.read()
    m = ARRAY_RE.search(strip_comments(sql))
    if not m:
        return None
    return [e.replace("''", "'") for e in ENTRY_RE.findall(m.group(1))]


def stated_counts(path):
    """Every '<N> texts' / '<N> patterns' claim in the file, as (number, line, the phrase)."""
    with open(path, encoding='utf-8') as f:
        text = f.read()
    found = []
    for m in STATED_RE.finditer(text):
        raw = m.group(1).lower()
        n = WORD_NUMBERS.get(raw)
        if n is None:
            n = int(raw)
        line = text[:m.start()].count('\n') + 1
        found.append((n, line, m.group(0)))
    return found


def pairs(root):
    """(migration, test) pairs where the test mirrors a migration that carries a list."""
    mig_dir = os.path.join(root, 'supabase', 'migrations')
    tst_dir = os.path.join(root, 'supabase', 'tests')
    if not os.path.isdir(mig_dir):
        return [], 'no supabase/migrations under %s' % root
    if not os.path.isdir(tst_dir):
        return [], 'no supabase/tests under %s' % root
    tests = sorted(os.listdir(tst_dir))
    out = []
    for name in sorted(os.listdir(mig_dir)):
        if not name.endswith('.sql'):
            continue
        num = re.match(r'(\d+)_', name)
        if not num:
            continue
        mig = os.path.join(mig_dir, name)
        if entries(mig) is None:
            continue
        for t in tests:
            if t.startswith(num.group(1) + '_') and t.endswith('_test.sql'):
                out.append((mig, os.path.join(tst_dir, t)))
    return out, None


def check(root, quiet=False):
    ps, why = pairs(root)
    if why:
        sys.stderr.write('check_pattern_lists: REFUSED: %s, so there is nothing to compare\n' % why)
        return 2
    if not ps:
        sys.stderr.write('check_pattern_lists: REFUSED: no migration carries a v_patterns list, so '
                         'nothing was compared\n')
        return 2
    findings = []
    compared = 0
    for mig, tst in ps:
        rel_m, rel_t = os.path.relpath(mig, root), os.path.relpath(tst, root)
        left = entries(mig)
        right = entries(tst)
        if right is None:
            findings.append('%s carries a pattern list and %s does not, so the standing copy is gone '
                            'and nothing checks those texts on a later re-emit' % (rel_m, rel_t))
            continue
        compared += 1
        for name, lst in ((rel_m, left), (rel_t, right)):
            seen, dupes = set(), []
            for e in lst:
                if e in seen and e not in dupes:
                    dupes.append(e)
                seen.add(e)
            for d in dupes:
                findings.append('%s lists %r more than once, so a set comparison would call two '
                                'different lists equal' % (name, d))
        for e in left:
            if e not in right:
                findings.append('%s is in %s and not in %s' % (repr(e), rel_m, rel_t))
        for e in right:
            if e not in left:
                findings.append('%s is in %s and not in %s' % (repr(e), rel_t, rel_m))
        for n, line, phrase in stated_counts(tst):
            if n != len(right):
                findings.append('%s:%d says %r and the array holds %d - a stated count a person '
                                'typed, describing a list a machine can count'
                                % (rel_t, line, phrase, len(right)))
    if compared == 0:
        sys.stderr.write('check_pattern_lists: REFUSED: %d migration(s) carry a list and none has a '
                         'test array to compare against, so nothing was compared\n' % len(ps))
        return 2
    if findings:
        for f in findings:
            sys.stderr.write('check_pattern_lists: %s\n' % f)
        sys.stderr.write('check_pattern_lists: %d finding(s) over %d pair(s)\n'
                         % (len(findings), compared))
        return 1
    if not quiet:
        print('check_pattern_lists: %d pair(s) compared, lists identical, no duplicates, every stated '
              'count matches' % compared)
    return 0


def write_case(root, num, mig_list, tst_list, stated=None, test_has_array=True):
    mig_dir = os.path.join(root, 'supabase', 'migrations')
    tst_dir = os.path.join(root, 'supabase', 'tests')
    os.makedirs(mig_dir, exist_ok=True)
    os.makedirs(tst_dir, exist_ok=True)
    with open(os.path.join(mig_dir, '%s_case.sql' % num), 'w', encoding='utf-8') as f:
        f.write("DO $t$ DECLARE\n  v_patterns text[] := ARRAY[\n")
        f.write(',\n'.join("    '%s'" % e.replace("'", "''") for e in mig_list))
        f.write("\n  ];\nBEGIN END $t$;\n")
    with open(os.path.join(tst_dir, '%s_case_test.sql' % num), 'w', encoding='utf-8') as f:
        if stated is not None:
            f.write('-- %s texts this file removed\n' % stated)
        if test_has_array:
            f.write("DO $t$ DECLARE\n  v_patterns text[] := ARRAY[\n")
            f.write(',\n'.join("    '%s'" % e.replace("'", "''") for e in tst_list))
            f.write("\n  ];\nBEGIN END $t$;\n")
        else:
            f.write('-- nothing here\n')


def self_test():
    cases = [
        ('identical lists pass', dict(num='9001', mig_list=['a', 'b'], tst_list=['a', 'b']), 0),
        ('a missing entry names it', dict(num='9002', mig_list=['a', 'b'], tst_list=['a']), 1),
        ('an extra entry names it', dict(num='9003', mig_list=['a'], tst_list=['a', 'b']), 1),
        ('a duplicate fails on either side',
         dict(num='9004', mig_list=['a', 'a', 'b'], tst_list=['a', 'b']), 1),
        ('a stated count that disagrees fails',
         dict(num='9005', mig_list=['a', 'b'], tst_list=['a', 'b'], stated='three'), 1),
        ('a list that gained an entry with the count left alone fails',
         dict(num='9006', mig_list=['a', 'b', 'c'], tst_list=['a', 'b', 'c'], stated='two'), 1),
        ('a stated count that agrees passes',
         dict(num='9007', mig_list=['a', 'b'], tst_list=['a', 'b'], stated='two'), 0),
        ('the only mirror losing its array refuses rather than passing',
         dict(num='9008', mig_list=['a'], tst_list=[], test_has_array=False), 2),
    ]
    fails = 0
    for name, kwargs, want in cases:
        root = tempfile.mkdtemp(prefix='pattern-lists-')
        write_case(root, **kwargs)
        got = check(root, quiet=True)
        ok = got == want
        print('%-58s want %d got %d %s' % (name, want, got, 'ok' if ok else 'FAIL'))
        fails += 0 if ok else 1
    empty = tempfile.mkdtemp(prefix='pattern-lists-empty-')
    got = check(empty, quiet=True)
    ok = got == 2
    print('%-58s want 2 got %d %s' % ('an empty tree refuses rather than passing', got,
                                      'ok' if ok else 'FAIL'))
    fails += 0 if ok else 1
    print('check_pattern_lists --self-test: %d case(s), %s'
          % (len(cases) + 1, 'all as expected' if not fails else '%d FAILED' % fails))
    return 0 if not fails else 1


def main(argv):
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument('--self-test', action='store_true')
    a = ap.parse_args(argv[1:])
    if a.self_test:
        return self_test()
    return check(a.root)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
