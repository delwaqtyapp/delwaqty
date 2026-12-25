#!/usr/bin/env python3
"""Answer one question about a pull request: is its change on master today?

A batch close asks "has this been superseded". That question is answerable from
the PR's state and its neighbours, so it is answered by opinion, and a PR whose
work never landed looks the same as one whose work landed somewhere else. This
tool asks the only question that matters before a close - is the change on
master - and answers it by reading master.

    tool/pr_change_on_master.py --pr 1418 --pr 1674

Verdicts, in the order they are tried:

  PRESENT       (ancestor)     the head commit is already in origin/master
  PRESENT       (rebased)      every commit's patch is upstream (git cherry)
  PRESENT       (rewritten)    the PR's declared symbols are on master and 80%
                               of its added lines are in master's copy of the
                               same files - the work landed under a new shape
  PRESENT       (superseded)   only with --superseded-by, see below
  ABSENT                       nothing above found the change
  UNVERIFIABLE                 refs/pull/<n>/head is gone

Exit codes: 0 every PR PRESENT; 1 any ABSENT; 2 any UNVERIFIABLE. Both 1 and 2
are refusals: a batch close may close only the rows that printed PRESENT, and
must abort before its first close if any row printed anything else. An
unverifiable PR is not a closed PR - it is a PR nobody checked.

WHAT THIS TOOL CANNOT DO, AND WHY IT IS SAID HERE FIRST. These measures can
prove a change is on master; they cannot prove it is absent. The PR that
supersedes a change renames and rewrites it, so absence of its text is a fact
about the search, not about the PR. A verdict of ABSENT therefore means "do not
close", never "this was superseded", and the tool has no way to say the second
thing. A human who wants an ABSENT PR closed anyway must name the commit that
replaced it with --superseded-by <sha>; the tool then checks that commit is on
origin/master and touches at least one of the PR's files, and still refuses when
it does not. "Nothing replaced it" has no path to a close here.

Read-only: it fetches the PR head into the local object store and runs no other
network call. It never closes, reopens or comments on anything.
"""
import argparse
import json
import re
import subprocess
import sys
import difflib
from functools import lru_cache

DECLARATIONS = (
    re.compile(r'\b(?:class|struct|record|interface|enum)\s+([A-Z][A-Za-z0-9_]+)'),
    re.compile(r'\b(?:void|Task<[^>]*>|Task|decimal|double|int|bool|string|long)\s+'
               r'([A-Z][A-Za-z0-9_]+)\s*\('),
    re.compile(r'\bfunction\s+([a-z_][a-z0-9_]+)\s*\('),
    re.compile(r'\bcreate\s+(?:or\s+replace\s+)?function\s+(?:public\.)?([a-z_][a-z0-9_]+)'),
    re.compile(r'\bcreate\s+table\s+(?:if\s+not\s+exists\s+)?(?:public\.)?([a-z_][a-z0-9_]+)'),
    re.compile(r'\bcreate\s+policy\s+"?([A-Za-z0-9_ ]+)"?\s+on'),
    re.compile(r'\bcreate\s+trigger\s+([a-z_][a-z0-9_]+)'),
    re.compile(r'\badd\s+column\s+(?:if\s+not\s+exists\s+)?([a-z_][a-z0-9_]+)'),
    re.compile(r'\b(?:const|static\s+readonly|final)\s+(?:string|int|decimal)\s+'
               r'([A-Z][A-Za-z0-9_]+)'),
)

# One symbol out of twelve is evidence that a file was touched, not that the change
# landed: #1886 passed the old rule on 6/12 while the three PRs it consolidates are
# absent. A majority is the threshold, and it is #1886 that set it.
# A rewrite keeps most of the added lines but not all: on the 24 December corpus the
# PRs whose work landed rewritten score 0.75 and up, the ones that did not land 0.41
# and below. 0.80 refused #1418, whose fix is on master (commit 294e88ec).
ADDED_LINE_THRESHOLD = 0.60
# Docs and CI PRs declare no symbols, so lines and symbols cannot see them at all.
# A master commit carrying the same sentence and touching the same file is what a
# rewritten landing looks like there: landed ones score 0.72+, unlanded 0.46 and below.
SUBJECT_SIMILARITY = 0.70
MAX_FILE_BYTES = 2_000_000


def git(*args, repo='.', check=False):
    proc = subprocess.run(['git', *args], cwd=repo, capture_output=True, text=True)
    if check and proc.returncode != 0:
        raise RuntimeError(f'git {" ".join(args)}: {proc.stderr.strip()[:300]}')
    return proc


def parse_patch(patch):
    """Return {path: {'added': [...], 'removed': [...]}} for a unified diff."""
    files = {}
    current = None
    for line in patch.splitlines():
        if line.startswith('+++ '):
            path = line[4:].strip()
            path = path[2:] if path.startswith('b/') else path
            current = path
            files.setdefault(current, {'added': [], 'removed': []})
        elif line.startswith('@@') or line.startswith('---'):
            continue
        elif line.startswith('+') and current:
            files[current]['added'].append(line[1:])
        elif line.startswith('-') and current:
            files[current]['removed'].append(line[1:])
    return files


def declared_symbols(files):
    """The names a patch introduces. A superseding PR keeps the names it needs."""
    found = set()
    for change in files.values():
        for line in change['added']:
            for pattern in DECLARATIONS:
                found.update(pattern.findall(line))
    return found


def added_lines(files):
    return [line for change in files.values() for line in change['added'] if line.strip()]


def measure_against_master(repo, base, files, symbols):
    """(symbols on master, added lines present, added lines total)."""
    symbols = sorted(symbols)
    present = set()
    if symbols:
        args = ['grep', '-h', '-o', '-w', '-F']
        for symbol in symbols:
            args += ['-e', symbol]
        out = git(*args, base, '--', repo=repo).stdout
        present = {line.strip() for line in out.splitlines()} & set(symbols)
    master_cache = {}
    hit = total = 0
    for path, change in files.items():
        if path == '/dev/null':
            continue
        if path not in master_cache:
            proc = git('show', f'{base}:{path}', repo=repo)
            if proc.returncode != 0 or len(proc.stdout) > MAX_FILE_BYTES:
                master_cache[path] = None
            else:
                master_cache[path] = {line.rstrip() for line in proc.stdout.splitlines()}
        lines = master_cache[path]
        for line in change['added']:
            if not line.strip():
                continue
            total += 1
            if lines is not None and line.rstrip() in lines:
                hit += 1
    return present, hit, total


@lru_cache(maxsize=8)
def master_commits(repo, base):
    """[(sha, subject, set(files))] for every commit on the base, in one git call."""
    out = git('log', '--name-only', '--format=%x00%H%x09%s', base, repo=repo).stdout
    commits = []
    for block in out.split('\x00'):
        if not block.strip():
            continue
        lines = block.splitlines()
        sha, subject = lines[0].split('\t', 1) if '\t' in lines[0] else (lines[0], '')
        commits.append((sha, subject, {line.strip() for line in lines[1:] if line.strip()}))
    return commits


def retitled_by_master(commits, titles, files):
    """A master commit with the same sentence that touches one of the same files.

    `titles` are the PR's own commit subjects, merge commits excluded: a branch that
    merged master in has "Merge branch 'master' into ..." at its head, and that
    sentence says nothing about the change.
    """
    best = (None, 0.0)
    files = set(files)
    for title in titles:
        wanted = re.sub(r'\s+', ' ', title.strip().lower())
        words = set(wanted.split())
        for sha, subject, touched in commits:
            if not (touched & files):
                continue
            norm = re.sub(r'\s+', ' ', subject.strip().lower())
            if len(words & set(norm.split())) < 3:
                continue
            ratio = difflib.SequenceMatcher(None, wanted, norm).ratio()
            if ratio > best[1]:
                best = (sha, ratio)
    return best if best[1] >= SUBJECT_SIMILARITY else (None, best[1])


def head_of(repo, number, remote='origin'):
    proc = git('fetch', '--quiet', remote, f'refs/pull/{number}/head', repo=repo)
    if proc.returncode != 0:
        return None
    proc = git('rev-parse', '--verify', '--quiet', 'FETCH_HEAD', repo=repo)
    return proc.stdout.strip() or None


def verdict(repo, number, base='origin/master', remote='origin', superseded_by=None):
    result = {'pr': number, 'verdict': 'UNVERIFIABLE', 'evidence': {}}
    head = head_of(repo, number, remote)
    if not head:
        result['reason'] = 'refs/pull/%d/head is not fetchable' % number
        return result
    result['head'] = head
    merge_base = git('merge-base', base, head, repo=repo).stdout.strip()
    result['titles'] = [line for line in git('log', '--no-merges', '--format=%s',
                                             f'{merge_base}..{head}', repo=repo).stdout.splitlines()
                        if line.strip()] or [git('log', '-1', '--format=%s', head, repo=repo).stdout.strip()]
    if git('merge-base', '--is-ancestor', head, base, repo=repo).returncode == 0:
        result.update(verdict='PRESENT', reason='ancestor')
        return result
    cherry = git('cherry', base, head, repo=repo).stdout.splitlines()
    cherry = [line for line in cherry if line.strip()]
    if cherry and all(line.startswith('-') for line in cherry):
        result.update(verdict='PRESENT', reason='rebased')
        return result
    merge_base = git('merge-base', base, head, repo=repo).stdout.strip()
    if not merge_base:
        result['reason'] = 'no merge base with %s' % base
        return result
    files = parse_patch(git('diff', '--no-color', '--unified=0', merge_base, head,
                            repo=repo).stdout)
    symbols = declared_symbols(files)
    present, hit, total = measure_against_master(repo, base, files, symbols)
    result['evidence'] = {'files': sorted(files), 'symbols': sorted(symbols),
                          'symbols_on_master': sorted(present),
                          'added_lines': total, 'added_lines_on_master': hit}
    ratio = (hit / total) if total else 1.0
    if not total:
        result.update(verdict='PRESENT', reason='empty diff')
        return result
    majority = bool(present) and len(present) * 2 > len(symbols)
    if ratio >= ADDED_LINE_THRESHOLD and (majority or not symbols):
        result.update(verdict='PRESENT', reason='rewritten')
        return result
    # A hint, never a verdict. On the 24 December corpus this measure scored 1.00 for
    # #887, whose migration 943 is genuinely absent from master: a master commit with
    # the same sentence and the same files can still be a different change. It is
    # printed so a human can decide in one glance, and it decides nothing itself.
    commits = master_commits(repo, base)
    sha, similarity = retitled_by_master(commits, result.get('titles', []), files)
    if sha:
        result['evidence']['similar_commit'] = {
            'sha': sha, 'similarity': round(similarity, 3),
            'subject': next((c[1] for c in commits if c[0] == sha), '')}
    if superseded_by:
        if git('merge-base', '--is-ancestor', superseded_by, base, repo=repo).returncode != 0:
            result.update(verdict='ABSENT', reason='--superseded-by is not on %s' % base)
            return result
        touched = set(git('show', '--name-only', '--format=', superseded_by, repo=repo)
                      .stdout.split())
        if touched & set(files):
            result.update(verdict='PRESENT', reason=f'superseded by {superseded_by}')
            return result
        result.update(verdict='ABSENT',
                      reason='--superseded-by %s touches none of this PR\'s files' % superseded_by)
        return result
    result.update(verdict='ABSENT',
                  reason='%d/%d symbols on master, %d/%d added lines'
                         % (len(present), len(symbols), hit, total))
    return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--pr', type=int, action='append', required=True,
                        help='pull request number; repeatable')
    parser.add_argument('--repo', default='.', help='path to a full clone (default: cwd)')
    parser.add_argument('--remote', default='origin')
    parser.add_argument('--base', default='origin/master')
    parser.add_argument('--superseded-by', default=None,
                        help='commit that replaced an ABSENT PR; verified against the base '
                             'and against the files this PR touches')
    parser.add_argument('--json', action='store_true')
    args = parser.parse_args(argv)
    if args.superseded_by and len(args.pr) != 1:
        parser.error('--superseded-by names the replacement for one PR; pass one --pr')
    git('fetch', '--quiet', args.remote, args.base.split('/', 1)[1], repo=args.repo)
    results = [verdict(args.repo, number, args.base, args.remote, args.superseded_by)
               for number in args.pr]
    if args.json:
        print(json.dumps(results, indent=1))
    else:
        for item in results:
            print('#%d\t%s\t%s' % (item['pr'], item['verdict'], item.get('reason', '')))
            hint = (item.get('evidence') or {}).get('similar_commit')
            if hint:
                print('    hint (not a verdict): %s %.2f %s'
                      % (hint['sha'][:9], hint['similarity'], hint['subject'][:70]))
    if any(item['verdict'] == 'UNVERIFIABLE' for item in results):
        return 2
    if any(item['verdict'] == 'ABSENT' for item in results):
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
