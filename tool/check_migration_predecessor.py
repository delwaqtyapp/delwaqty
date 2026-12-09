#!/usr/bin/env python3
"""A migration that claims a predecessor must name it by path and by blob.

WHY THIS EXISTS. On the night of 2026-12-09 a migration was renumbered three times
(1284, then 1286, then 1287) and its header said so in prose: "Supersedes 1236 and
906", "re-cut from 1286". A reviewer was then asked to check a comparison against the
file it replaced, went looking for a 1286 file, and found none, because the 1286 cut
had never been pushed. Three lanes spent two hours on a question that one line of
structured text would have answered: the earlier cut was at 1284 on a branch, by blob
`2e0a2c10`, and the two files it supersedes were on master by blob `d576b2d4` and
`5d6d0c53`.

The lesson is not "write better prose". It is that a claim about a file should name a
file that exists, in a form a machine can check, so the next reader does not have to
take anyone's word for it and does not have to ask three lanes where it lives.

WHAT IT REQUIRES, for every migration file it examines, in the file's leading comment
header (the `--` lines at the top, before any statement):

    -- Predecessor: none

or one line per file it replaces:

    -- Predecessor: supabase/migrations/1236_references_trigger_client_surface.sql blob d576b2d4dd294ce3b83253b469f31b75c0f49715

and it fails when:

  * the header names a predecessor in prose - supersedes, replaces, renumbered, re-cut,
    based on - and carries no structured line, because that is the exact shape that
    cost two hours;
  * the header carries no predecessor line at all, because a rule that applies only to
    files that opt in is a rule nobody follows: a file with no predecessor says so;
  * the header says `none` and also claims a predecessor in prose, which cannot both
    be true;
  * a named path does not exist in the tree, or a named blob does not exist in the
    object database, which is the "exists on one machine" defect stated as a red line;
  * the line is malformed, because a half-parsed claim is worse than no claim.

WHAT IT DOES NOT DO. It does not check that the named blob is the right predecessor, or
that the change between them is correct; only that both exist and can be fetched. When
the named blob is not the current content of the named path, it prints a NOTE rather
than failing: a predecessor on another branch is legitimate, and the reader needs to
know to fetch it rather than be told the claim is false.

THE FLOOR, and why it is where it is. Applied migration files are never edited, so they
can never gain a header line; requiring one of them would make this check red on the
tree it ships to. Files numbered at or below `--floor` are therefore not examined. The
default is 1286, and the reason it is not higher is that the migration this check exists
for is 1287: a rule whose first act is to grandfather the case that motivated it has
already told you what it is worth. 1287 is examined, and it was red the first time the
check was run against it, which is why #1497 carries a two-line header patch naming 1236
and 906 by path and blob.

EVERY RUN SAYS WHAT IT LOOKED AT. The first line states how many files were examined
and how many were not, and a pass ends with an `ok` line that repeats the examined
count. A green check that does not say what it looked at is indistinguishable from a
green check that looked at nothing.

A CHECK THAT CANNOT ANSWER REFUSES. Without git, blob existence cannot be verified, so
the check exits 2 rather than pass. A clean result from a check that read nothing, or
that could not read part of what it claims to check, is worse than no check.

Usage:
    python3 tool/check_migration_predecessor.py [--root DIR] [--floor N] [--path FILE]
    python3 tool/check_migration_predecessor.py --self-test

Exit codes:
    0  every examined file declares its predecessor as `none` or as path and blob
    1  at least one examined file does not, and each is named with its reason
    2  the check could not answer: no migrations directory, no git, or a bad argument
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile

# Files at or below this number are applied or under review before the rule landed and
# are not examined. See THE FLOOR in the module docstring for why this is 1286.
DEFAULT_FLOOR = 1286

NUM_RE = re.compile(r'^(\d+[a-z]*)_')
PRED_RE = re.compile(r'^--\s*Predecessor:\s*(.+?)\s*$', re.I)
# A header may name a migration file for reasons that are not a claim about where its body came
# from - 1291's header names the tree top in order to show how its number was arrived at. The
# check cannot tell those apart by shape, so the header says which one it is: a path declared on a
# `Not a predecessor:` line is not a claim anywhere in that header, and every other named path is.
NOT_PRED_RE = re.compile(r'^--\s*Not a predecessor:\s*(\S+\.sql)\s*$', re.I)
PAIR_RE = re.compile(r'^(\S+\.sql)\s+blob\s+([0-9a-f]{7,40})$', re.I)
# A predecessor claim is recognised by its SHAPE, not by a verb alone. The first version of
# this check matched the bare word REPLACE, so a header that said `CREATE OR REPLACE` - the
# most common statement in the file, and a claim about nothing - was reported as claiming a
# predecessor, and a reviewer had to rewrite honest sentences to get a file through. A check
# that makes the honest description harder to write than the dishonest one is backwards.
#
# So a line is a claim when it names a migration file, or the word predecessor, or a claim
# verb TOGETHER WITH a number that could be a migration number. `OR REPLACE` is removed first
# so the SQL verb cannot supply the verb half on its own.
CLAIM_VERB_RE = re.compile(r'\b(supersed\w*|replac\w+|renumber\w*|re-?cut\b|based on)\b', re.I)
# Negation of a claim verb, before it ("does not replace", "never superseded") and after it
# ("replaces no file", "supersedes nothing"). Dropped before the claim test, occurrence by
# occurrence, so a real claim in the same line or header still fires.
NEG_BEFORE_RE = re.compile(r'\b(?:no|not|never|nor|cannot|n\'t)\s+(?:longer\s+|ever\s+)?'
                           r'(supersed\w*|replac\w+|renumber\w*|re-?cut|based on)\b', re.I)
NEG_AFTER_RE = re.compile(r'\b(supersed\w*|replac\w+|renumber\w*|re-?cut|based on)\s+'
                          r'(?:no|nothing|none|neither)\b', re.I)
SQL_OR_REPLACE_RE = re.compile(r'\bor\s+replace\b', re.I)
MIGRATION_PATH_RE = re.compile(r'(?<![\w./-])[A-Za-z0-9_./-]*\d+[a-z]*_[A-Za-z0-9_]+\.sql\b', re.I)
MIGRATION_NUMBER_RE = re.compile(r'(?<![\w.])[1-9]\d{2,3}[a-z]?(?![\w.])')


def is_predecessor_claim(line, own_name=None):
    """True when a header line claims a predecessor, judged by the shape of the claim."""
    if MIGRATION_PATH_RE.search(line):
        paths = [m.group(0) for m in MIGRATION_PATH_RE.finditer(line)]
        others = [q for q in paths
                  if (own_name is None or not q.endswith(own_name))
                  and '/rollback/' not in q and not q.endswith('_rollback.sql')]
        if others:
            return True
    if 'predecessor' in line.lower():
        return True
    verb_source = SQL_OR_REPLACE_RE.sub(' ', line)
    # A NEGATED verb is not a claim, and an honest header needs to be able to say so out loud:
    # "this file replaces no file in this tree, because 1285 has no file in this tree" is the
    # sentence that makes 1291's `Predecessor: none` honest, and the first version of this check
    # reported it as a prose claim. A check must not make the honest description harder to write
    # than the dishonest one. Only the negated occurrence is dropped: an unnegated claim elsewhere
    # in the same header still fires, so "replaces no file, supersedes 1284" is still a claim.
    verb_source = NEG_BEFORE_RE.sub(' ', verb_source)
    verb_source = NEG_AFTER_RE.sub(' ', verb_source)
    return bool(CLAIM_VERB_RE.search(verb_source) and MIGRATION_NUMBER_RE.search(verb_source))


def header_lines(text):
    """The leading `--` comment block, as (lineno, line) pairs."""
    out = []
    for i, line in enumerate(text.splitlines(), 1):
        if line.strip() == '':
            if out:
                break
            continue
        if line.lstrip().startswith('--'):
            out.append((i, line))
            continue
        break
    return out


def git(root, *args):
    return subprocess.run(['git', '-C', root] + list(args),
                          capture_output=True, text=True)


def has_git(root):
    r = git(root, 'rev-parse', '--git-dir')
    return r.returncode == 0


def blob_exists(root, blob):
    return git(root, 'cat-file', '-e', blob).returncode == 0


def head_blob(root, path):
    r = git(root, 'rev-parse', 'HEAD:%s' % path)
    return r.stdout.strip() if r.returncode == 0 else None


def examine(root, path, name):
    """Return (problems, notes) for one file."""
    with open(os.path.join(root, path), encoding='utf-8', errors='replace') as fh:
        text = fh.read()
    head = header_lines(text)
    preds = []
    problems = []
    notes = []
    for lineno, line in head:
        m = PRED_RE.match(line)
        if not m:
            continue
        value = m.group(1)
        if value.strip().lower().rstrip('.') == 'none':
            preds.append(('none', None, None, lineno))
            continue
        pm = PAIR_RE.match(value.strip())
        if not pm:
            problems.append('%s:%d: malformed predecessor line: it must be `none` or '
                            '`<path>.sql blob <sha>`: %s' % (name, lineno, value))
            continue
        preds.append(('pair', pm.group(1), pm.group(2).lower(), lineno))

    marked = [os.path.basename(m.group(1))
              for m in (NOT_PRED_RE.match(l) for _, l in head) if m]

    def _unmarked(line):
        for base in marked:
            line = line.replace(base, ' ')
        return line

    claims = [(lineno, line) for lineno, line in head
              if not PRED_RE.match(line) and not NOT_PRED_RE.match(line)
              and is_predecessor_claim(_unmarked(line), name)]
    if not preds:
        if claims:
            problems.append('%s:%d: the header claims a predecessor in prose and names no path and no blob; '
                            'add `-- Predecessor: <path>.sql blob <sha>` per file it replaces'
                            % (name, claims[0][0]))
        else:
            problems.append('%s: the header declares no predecessor; add `-- Predecessor: none` '
                            'if it has none' % name)
        return problems, notes
    if any(kind == 'none' for kind, _, _, _ in preds) and claims:
        problems.append('%s:%d: the header says `Predecessor: none` and also claims a predecessor in prose'
                        % (name, claims[0][0]))
    for kind, ppath, blob, lineno in preds:
        if kind != 'pair':
            continue
        if not os.path.isfile(os.path.join(root, ppath)):
            problems.append('%s:%d: predecessor path does not exist in this tree: %s'
                            % (name, lineno, ppath))
            continue
        if not blob_exists(root, blob):
            problems.append('%s:%d: predecessor blob is not in the object database, so nobody can fetch it: %s (%s)'
                            % (name, lineno, blob, ppath))
            continue
        at_head = head_blob(root, ppath)
        if at_head and at_head != blob and not at_head.startswith(blob):
            notes.append('%s:%d: NOTE the named blob is not the current content of %s at HEAD (%s); '
                         'the reviewer must fetch that blob, not the path'
                         % (name, lineno, ppath, at_head[:9]))
    return problems, notes


def migration_files(root, floor):
    d = os.path.join(root, 'supabase', 'migrations')
    if not os.path.isdir(d):
        return None, None
    examined, skipped = [], []
    for name in sorted(os.listdir(d)):
        if not name.endswith('.sql'):
            continue
        m = NUM_RE.match(name)
        if not m:
            continue
        num = m.group(1)
        if int(re.match(r'\d+', num).group(0)) <= floor:
            skipped.append(name)
        else:
            examined.append(name)
    return examined, skipped


def check(root, floor):
    examined, skipped = migration_files(root, floor)
    if examined is None:
        return 2, ['check_migration_predecessor: REFUSED - no supabase/migrations under %s' % root]
    if not has_git(root):
        return 2, ['check_migration_predecessor: REFUSED - %s is not a git checkout, so a named blob cannot be '
                   'verified to exist' % root]
    out = ['check_migration_predecessor: %d file(s) above the floor examined, %d at or below %d not examined '
           '(applied files are never edited and cannot gain a header line)'
           % (len(examined), len(skipped), floor)]
    problems, notes = [], []
    for name in examined:
        p, n = examine(root, os.path.join('supabase', 'migrations', name), name)
        problems.extend(p)
        notes.extend(n)
    for note in notes:
        out.append(note)
    if problems:
        out.append('check_migration_predecessor: %d problem(s) in %d examined file(s):'
                   % (len(problems), len(examined)))
        out.extend('  ' + p for p in problems)
        return 1, out
    out.append('check_migration_predecessor: ok, %d file(s) examined and every one declares a predecessor '
               'that exists (floor %d, %d at or below it not examined)'
               % (len(examined), floor, len(skipped)))
    return 0, out


def _git_init(d):
    for args in (['init', '-q'], ['add', '-A'],
                 ['-c', 'user.email=t@t', '-c', 'user.name=t', 'commit', '-q', '-m', 'x']):
        subprocess.run(['git', '-C', d] + args, check=True, capture_output=True)


def _blob(d, path):
    return subprocess.run(['git', '-C', d, 'rev-parse', 'HEAD:%s' % path],
                          capture_output=True, text=True).stdout.strip()


def _write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as fh:
        fh.write(text)


def self_test():
    cases = []
    tmp = tempfile.mkdtemp()
    try:
        def repo(tag, pre_header):
            """A tree with 1236 on master, and a new 1290 file carrying pre_header."""
            d = os.path.join(tmp, tag)
            _write(os.path.join(d, 'supabase', 'migrations', '1236_base.sql'), '-- base\nselect 1;\n')
            _git_init(d)
            _write(os.path.join(d, 'supabase', 'migrations', '1290_new.sql'), pre_header + '\nselect 2;\n')
            return d, _blob(d, 'supabase/migrations/1236_base.sql')

        d, blob = repo('a', '-- Predecessor: none')
        code, lines = check(d, 1286)
        cases.append(('declares none, green', code, 0))

        # The honest sentence that `Predecessor: none` needs, and that the first version of this
        # check reported as a prose claim: a negated verb is not a claim.
        d, blob = repo('neg', '-- Predecessor: none\n'
                               '-- This file replaces no file in this tree, because 1237 has no file\n'
                               '-- in this tree.')
        code, lines = check(d, 1286)
        cases.append(('"replaces no file" is not a claim, green', code, 0))

        # The same negation must not swallow a real claim standing beside it.
        d, blob = repo('neg2', '-- Predecessor: none\n'
                               '-- This file replaces no file, and it supersedes 1237 in part.')
        code, lines = check(d, 1286)
        cases.append(('"replaces no file, supersedes 1237" is still a claim, red',
                      code != 0, True))
        # Its own green run, not the previous case's `lines`: coupling a case to the variable left
        # by the case above it is how a self-test goes quiet without anyone noticing.
        d, blob = repo('count', '-- Predecessor: none')
        code, lines = check(d, 1286)
        cases.append(('a pass names the examined count', any('ok, 1 file(s) examined' in l for l in lines), True))
        cases.append(('and the first line names the floor', any('at or below 1286 not examined' in l for l in lines), True))

        # Naming a file for a reason that is not a predecessor, and saying so, is not a claim.
        d, blob = repo('mark', '-- Predecessor: none\n'
                                '-- tree top 1286 (`1286_carried_shortfall_not_payable_by_code.sql`), so 1291.\n'
                                '-- Not a predecessor: supabase/migrations/1286_carried_shortfall_not_payable_by_code.sql')
        cases.append(('a marked path named for context is not a claim, green', check(d, 1286)[0], 0))

        d, blob = repo('unmark', '-- Predecessor: none\n'
                                 '-- tree top 1286 (`1286_carried_shortfall_not_payable_by_code.sql`), so 1291.')
        cases.append(('the same mention without the marker is a claim, red', check(d, 1286)[0] != 0, True))

        d, blob = repo('b', '-- Predecessor: supabase/migrations/1236_base.sql blob %s' % blob)
        cases.append(('names an existing path and blob, green', check(d, 1286)[0], 0))

        d, blob = repo('c', '-- Supersedes 1236 and 906, both of which stay unapplied.')
        code, lines = check(d, 1286)
        cases.append(('prose claim with no path or blob, red', code, 1))
        cases.append(('and it names the prose claim as the reason',
                      any('claims a predecessor in prose' in l for l in lines), True))

        d, blob = repo('d', '-- nothing here about where this file came from')
        code, lines = check(d, 1286)
        cases.append(('no predecessor line at all, red rather than skipped', code, 1))
        cases.append(('and it asks for an explicit none',
                      any('Predecessor: none' in l for l in lines), True))

        d, blob = repo('e', '-- Predecessor: supabase/migrations/1286_gone.sql blob %s' % blob)
        code, lines = check(d, 1286)
        cases.append(('path not in the tree, red', code, 1))
        cases.append(('and it says the path does not exist',
                      any('does not exist in this tree' in l for l in lines), True))

        d, blob = repo('f', '-- Predecessor: supabase/migrations/1236_base.sql blob 0000000000000000000000000000000000000000')
        code, lines = check(d, 1286)
        cases.append(('blob not in the object database, red', code, 1))
        cases.append(('and it says nobody can fetch it',
                      any('not in the object database' in l for l in lines), True))

        d, blob = repo('g', '-- Predecessor: none\n-- Supersedes 1236 in prose')
        cases.append(('none plus a prose claim naming a number, red', check(d, 1286)[0], 1))

        # The false positive a reviewer hit: the SQL verb, and no claim about anything.
        d, blob = repo('g2', '-- Predecessor: none\n'
                              '-- CREATE OR REPLACE FUNCTION public.f() replaces the old guard body.')
        cases.append(('CREATE OR REPLACE in the header no longer fires', check(d, 1286)[0], 0))

        d, blob = repo('g3', '-- Predecessor: none\n-- This file is a renumber of the guard migration.')
        cases.append(('a verb with no migration number does not fire either', check(d, 1286)[0], 0))

        d, blob = repo('g4', '-- Predecessor: none\n'
                              '-- Renumbered from 1286, which another lane held.')
        cases.append(('renumbered from a number still fires', check(d, 1286)[0], 1))

        d, blob = repo('g5', '-- Predecessor: none\n'
                              '-- Supersedes supabase/migrations/1236_base.sql, which is on master.')
        cases.append(('a named migration path still fires', check(d, 1286)[0], 1))

        d, blob = repo('g6', '-- Predecessor: none\n'
                              '-- Its rollback is supabase/rollback/1290_new_rollback.sql.')
        cases.append(('naming its own rollback path does not fire', check(d, 1286)[0], 0))

        d, blob = repo('h', '-- Predecessor: 1236 (no path, no blob)')
        cases.append(('malformed line, red', check(d, 1286)[0], 1))

        d, blob = repo('i', '-- Predecessor: none')
        code, lines = check(d, 1290)
        cases.append(('a file at the floor is not examined, green', code, 0))
        cases.append(('and the run says nothing was examined', any('0 file(s) above the floor examined' in l for l in lines), True))

        d, blob = repo('j', '-- Predecessor: supabase/migrations/1236_base.sql blob %s\n'
                            '-- Predecessor: supabase/migrations/1286_gone.sql blob %s' % (blob, blob))
        code, lines = check(d, 1286)
        cases.append(('two predecessors, one bad, red', code, 1))
        cases.append(('and only the bad one is named',
                      sum('does not exist in this tree' in l for l in lines) == 1, True))

        d, blob = repo('k', '-- Predecessor: none')
        shutil.rmtree(os.path.join(d, '.git'))
        cases.append(('no git, refuses rather than passing', check(d, 1286)[0], 2))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    failures = [(n, got, want) for n, got, want in cases if got != want]
    for name, got, want in cases:
        print('  %-58s got %-6r want %r' % (name, got, want))
    if failures:
        print('check_migration_predecessor --self-test: %d of %d cases failed' % (len(failures), len(cases)))
        return 1
    print('check_migration_predecessor --self-test: %d cases, all as expected' % len(cases))
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default='.')
    ap.add_argument('--floor', type=int, default=DEFAULT_FLOOR)
    ap.add_argument('--path', default=None, help='check one file, ignoring the floor')
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if args.path:
        if not has_git(args.root):
            print('check_migration_predecessor: REFUSED - %s is not a git checkout' % args.root)
            return 2
        p, n = examine(args.root, args.path, os.path.basename(args.path))
        print('check_migration_predecessor: 1 file examined (%s)' % args.path)
        for note in n:
            print(note)
        for problem in p:
            print('  ' + problem)
        if not p:
            print('check_migration_predecessor: ok, 1 file examined and it declares a predecessor that exists')
        return 1 if p else 0
    code, lines = check(args.root, args.floor)
    for line in lines:
        print(line)
    return code


if __name__ == '__main__':
    sys.exit(main())
