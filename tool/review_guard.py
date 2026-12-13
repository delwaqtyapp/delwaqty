#!/usr/bin/env python3
"""Review guard: the durable memory of the full-platform review.

Every file that has been read in the review is recorded in `.review/state.json`
with the git blob sha of the content that was read. A file is "done" only while
its current blob equals the recorded blob; the moment the file changes, it is
"stale" and comes back into the queue. Nothing that was reviewed is forgotten,
and nothing is re-read unless its content changed.

`REVIEW_LOG.md` is the human-readable, append-only journal: every `mark` call
appends one batch entry with the files, verdicts and notes.

Usage:
    python3 tool/review_guard.py status [--by-dir]
    python3 tool/review_guard.py next [-n N] [--prefix PATH]
    python3 tool/review_guard.py mark STATUS PATH... [--note TEXT] [--batch TITLE]
    python3 tool/review_guard.py show PATH...
    python3 tool/review_guard.py stale

STATUS is one of:
    ok       read, nothing wrong found
    fixed    read, defects fixed in this session (record the blob AFTER the fix)
    issue    read, a defect found and NOT fixed yet (note must say what)
    skipped  deliberately not reviewed (generated, binary, vendored); note says why

PATH arguments to `mark` and `show` are read relative to the current directory,
the way git reads them: `./CLAUDE.md`, `CLAUDE.md` and an absolute path to the
same file all name one record, stored as a repo-relative POSIX path. A path
outside the repository is refused.

A file's identity is the git blob of its working-tree content (`git hash-object`,
which applies the same clean filters and line-ending rules as `git add`), never
the index entry, so a file flagged assume-unchanged or skip-worktree is still
judged by what is on disk. Only a skip-worktree file that is absent from the
working tree (a sparse checkout) falls back to its index blob.

`mark` holds an exclusive lock (in the git directory, never committed) from the
moment it reads state.json until state.json and REVIEW_LOG.md are both written,
so two concurrent `mark` runs cannot drop each other's records.

Exit codes: 0 success, 1 usage or refusal (sentence on stderr).
"""
import argparse
import contextlib
import datetime
import json
import os
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT_REAL = os.path.realpath(ROOT)
STATE = os.path.join(ROOT, '.review', 'state.json')
LOG = os.path.join(ROOT, 'REVIEW_LOG.md')
STATUSES = ('ok', 'fixed', 'issue', 'skipped')
NEEDS_NOTE = ('issue', 'skipped')
SELF = {'.review/state.json', 'REVIEW_LOG.md'}


def die(msg):
    sys.stderr.write(f'review_guard: {msg}\n')
    sys.exit(1)


def git(*args):
    return subprocess.run(
        ['git', *args], cwd=ROOT, check=True, capture_output=True, text=True,
    ).stdout


@contextlib.contextmanager
def state_lock():
    """Exclusive lock around a read-modify-write of the review memory.

    The lock file lives in the git directory of this worktree, so it is never
    tracked and never committed. Blocks until the lock is free."""
    path = git('rev-parse', '--git-path', 'review_guard.lock').strip()
    path = path if os.path.isabs(path) else os.path.join(ROOT, path)
    with open(path, 'a+b') as fh:
        try:
            import fcntl
        except ImportError:  # Windows
            import msvcrt
            fh.seek(0)
            while True:
                try:
                    msvcrt.locking(fh.fileno(), msvcrt.LK_NBLCK, 1)
                    break
                except OSError:
                    time.sleep(0.1)
            try:
                yield
            finally:
                fh.seek(0)
                msvcrt.locking(fh.fileno(), msvcrt.LK_UNLCK, 1)
        else:
            fcntl.flock(fh.fileno(), fcntl.LOCK_EX)
            try:
                yield
            finally:
                fcntl.flock(fh.fileno(), fcntl.LOCK_UN)


def repo_path(arg):
    """Normalise a PATH argument to the repo-relative POSIX key state.json uses.

    Relative paths are read from the current directory. The directory part is
    resolved through symlinks (so a symlinked checkout still matches ROOT); the
    last component is kept as given, because a tracked symlink is its own file."""
    # Join to the current directory without collapsing '..' first: through a
    # symlinked directory, link/../a.txt is the file next to the link's target,
    # not the a.txt next to the link.
    full = arg if os.path.isabs(arg) else os.path.join(os.getcwd(), arg)
    head, tail = os.path.split(full)
    if tail in ('', os.curdir, os.pardir):
        full = os.path.realpath(full)
    else:
        full = os.path.join(os.path.realpath(head), tail)
    try:
        rel = os.path.relpath(full, ROOT_REAL)
    except ValueError:  # another drive on Windows
        die(f'{arg} is outside the repository {ROOT}')
    if rel == os.curdir or rel == os.pardir or rel.startswith(os.pardir + os.sep) or os.path.isabs(rel):
        die(f'{arg} is outside the repository {ROOT}')
    return rel.replace(os.sep, '/')


def load():
    if not os.path.exists(STATE):
        die(f'{os.path.relpath(STATE, ROOT)} does not exist; it is the review memory and must be committed')
    with open(STATE, encoding='utf-8') as f:
        data = json.load(f)
    if data.get('schema') != 1 or not isinstance(data.get('files'), dict):
        die('state.json has an unknown schema; refusing to overwrite it')
    return data


def save(data):
    data['updated_at'] = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
    data['files'] = dict(sorted(data['files'].items()))
    tmp = STATE + '.tmp'
    with open(tmp, 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
        f.write('\n')
    os.replace(tmp, STATE)


def tracked():
    return [p for p in git('ls-files', '-z').split('\0') if p and p not in SELF]


def blobs():
    out = {}
    for line in git('ls-files', '-s', '-z').split('\0'):
        if not line:
            continue
        meta, path = line.split('\t', 1)
        out[path] = meta.split()[1]
    return out


def skip_worktree():
    """Tracked paths carrying the skip-worktree bit (`git ls-files -t` tag S)."""
    out = set()
    for entry in git('ls-files', '-t', '-z').split('\0'):
        if entry.startswith('S '):
            out.add(entry[2:])
    return out


def on_disk(path):
    full = os.path.join(ROOT, path)
    return os.path.isfile(full) or os.path.islink(full)


def work_blob(path):
    """Blob of the working-tree content of one file; None when it is not on disk."""
    if not on_disk(path):
        return None
    full = os.path.join(ROOT, path)
    if os.path.islink(full):
        return subprocess.run(
            ['git', 'hash-object', '--stdin'], cwd=ROOT, check=True, capture_output=True,
            input=os.fsencode(os.readlink(full)),
        ).stdout.decode().strip()
    return git('hash-object', '--', path).strip()


def work_blobs(paths):
    """work_blob for many paths in one `git hash-object --stdin-paths` run."""
    out = {}
    batch = []
    for p in paths:
        if not on_disk(p):
            out[p] = None
        elif ('\n' in p or '\r' in p or p.startswith('"')
              or os.path.islink(os.path.join(ROOT, p))):
            # --stdin-paths reads a leading quote as a C-quoted name and drops
            # a trailing CR from each line, so such a path would hash another
            # file; hash it on its own instead.
            out[p] = work_blob(p)
        else:
            batch.append(p)
    if batch:
        res = subprocess.run(
            ['git', 'hash-object', '--stdin-paths'], cwd=ROOT, check=True, capture_output=True,
            input=''.join(p + '\n' for p in batch).encode('utf-8'),
        ).stdout.decode().split()
        if len(res) != len(batch):
            die(f'git hash-object returned {len(res)} hashes for {len(batch)} paths')
        out.update(zip(batch, res))
    return out


def current_blobs(paths):
    """Blob each path is judged by: its working-tree content, or, for a
    skip-worktree file absent from the working tree, its index blob."""
    cur = work_blobs(paths)
    missing = [p for p, b in cur.items() if b is None]
    if missing:
        sparse = skip_worktree()
        index = blobs()
        for p in missing:
            if p in sparse:
                cur[p] = index.get(p)
    return cur


def classify(data):
    """Return dict path -> one of done/stale/pending/gone using working-tree content."""
    files = tracked()
    cur = current_blobs([p for p in files if p in data['files']])
    result = {}
    for p in files:
        rec = data['files'].get(p)
        if rec is None:
            result[p] = 'pending'
            continue
        result[p] = 'done' if cur[p] == rec.get('blob') else 'stale'
    for p in data['files']:
        if p not in result:
            result[p] = 'gone'
    return result


def cmd_status(data, args):
    cls = classify(data)
    counts = {}
    for v in cls.values():
        counts[v] = counts.get(v, 0) + 1
    total = sum(1 for v in cls.values() if v != 'gone')
    if total == 0:
        die('git ls-files returned no files; refusing to report a review of nothing')
    verdicts = {}
    for rec in data['files'].values():
        verdicts[rec['status']] = verdicts.get(rec['status'], 0) + 1
    print(f"tracked files: {total}")
    for k in ('done', 'stale', 'pending', 'gone'):
        print(f"  {k:8} {counts.get(k, 0)}")
    print('recorded verdicts: ' + ', '.join(f'{k}={verdicts.get(k, 0)}' for k in STATUSES))
    if args.by_dir:
        agg = {}
        for p, v in cls.items():
            d = p.split('/')[0] if '/' in p else '.'
            if len(p.split('/')) > 2 and d in ('lib', 'test', 'supabase'):
                d = '/'.join(p.split('/')[:2])
            agg.setdefault(d, {}).setdefault(v, 0)
            agg[d][v] += 1
        for d in sorted(agg):
            c = agg[d]
            print(f"  {d:40} done={c.get('done', 0):4} stale={c.get('stale', 0):3} pending={c.get('pending', 0):4}")


def cmd_next(data, args):
    cls = classify(data)
    picks = [p for p, v in sorted(cls.items()) if v in ('pending', 'stale')
             and (not args.prefix or p.startswith(args.prefix))]
    if not picks:
        print('nothing pending' + (f' under {args.prefix}' if args.prefix else ''))
        return
    for p in picks[:args.n]:
        print(('STALE  ' if cls[p] == 'stale' else '') + p)
    if len(picks) > args.n:
        print(f'... {len(picks) - args.n} more')


def cmd_mark(data, args):
    if args.status in NEEDS_NOTE and not args.note:
        die(f'status {args.status} requires --note saying what/why')
    if not args.paths:
        die('mark needs at least one path')
    today = datetime.date.today().isoformat()
    head = git('rev-parse', '--short', 'HEAD').strip()
    paths = []
    for a in args.paths:
        p = repo_path(a)
        if p not in paths:
            paths.append(p)
    cur = work_blobs(paths)
    for p in paths:
        if cur[p] is None:
            die(f'{p} is not a file in the working tree')
    lines = []
    for p in paths:
        b = cur[p]
        rec = {'blob': b, 'status': args.status, 'at': today, 'head': head}
        if args.note:
            rec['note'] = args.note
        data['files'][p] = rec
        lines.append(f'- `{p}` — **{args.status}**' + (f': {args.note}' if args.note else ''))
    save(data)
    title = args.batch or f'{args.status} ({len(paths)} file(s))'
    with open(LOG, 'a', encoding='utf-8') as f:
        f.write(f'\n### {today} @ {head} — {title}\n\n' + '\n'.join(lines) + '\n')
    print(f'recorded {len(paths)} file(s) as {args.status}')


def cmd_show(data, args):
    paths = [repo_path(a) for a in args.paths]
    cur = current_blobs([p for p in paths if p in data['files']])
    for p in paths:
        rec = data['files'].get(p)
        if rec is None:
            print(f'{p}: never reviewed')
            continue
        state = 'done' if cur[p] == rec['blob'] else ('gone' if cur[p] is None else 'stale')
        print(f"{p}: {state}; {rec['status']} on {rec['at']} at {rec.get('head', '?')}"
              + (f"; {rec['note']}" if rec.get('note') else ''))


def cmd_stale(data, args):
    cls = classify(data)
    rows = [p for p, v in sorted(cls.items()) if v in ('stale', 'gone')]
    for p in rows:
        print(f'{cls[p]:5}  {p}')
    if not rows:
        print('no reviewed file has changed since its review')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    s = sub.add_parser('status')
    s.add_argument('--by-dir', action='store_true')
    n = sub.add_parser('next')
    n.add_argument('-n', type=int, default=40)
    n.add_argument('--prefix', default='')
    m = sub.add_parser('mark')
    m.add_argument('status', choices=STATUSES)
    m.add_argument('paths', nargs='*')
    m.add_argument('--note', default='')
    m.add_argument('--batch', default='')
    sh = sub.add_parser('show')
    sh.add_argument('paths', nargs='+')
    sub.add_parser('stale')
    args = ap.parse_args()
    if args.cmd == 'mark':
        # The whole read-modify-write: load, update, save state.json, append the log.
        with state_lock():
            cmd_mark(load(), args)
        return
    data = load()
    {'status': cmd_status, 'next': cmd_next,
     'show': cmd_show, 'stale': cmd_stale}[args.cmd](data, args)


if __name__ == '__main__':
    main()
