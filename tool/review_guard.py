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

Exit codes: 0 success, 1 usage or refusal (sentence on stderr).
"""
import argparse
import datetime
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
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


def work_blob(path):
    full = os.path.join(ROOT, path)
    if not os.path.isfile(full):
        return None
    return git('hash-object', '--', path).strip()


def classify(data):
    """Return dict path -> one of done/stale/pending/gone using working-tree content."""
    files = tracked()
    index = blobs()
    modified = set(p for p in git('diff', '--name-only', '-z').split('\0') if p)
    result = {}
    for p in files:
        rec = data['files'].get(p)
        if rec is None:
            result[p] = 'pending'
            continue
        cur = work_blob(p) if p in modified else index.get(p)
        result[p] = 'done' if cur == rec.get('blob') else 'stale'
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
    lines = []
    for p in args.paths:
        p = os.path.relpath(os.path.abspath(p), ROOT)
        b = work_blob(p)
        if b is None:
            die(f'{p} is not a file in the working tree')
        rec = {'blob': b, 'status': args.status, 'at': today, 'head': head}
        if args.note:
            rec['note'] = args.note
        data['files'][p] = rec
        lines.append(f'- `{p}` — **{args.status}**' + (f': {args.note}' if args.note else ''))
    save(data)
    title = args.batch or f'{args.status} ({len(args.paths)} file(s))'
    with open(LOG, 'a', encoding='utf-8') as f:
        f.write(f'\n### {today} @ {head} — {title}\n\n' + '\n'.join(lines) + '\n')
    print(f'recorded {len(args.paths)} file(s) as {args.status}')


def cmd_show(data, args):
    for p in args.paths:
        rec = data['files'].get(p)
        if rec is None:
            print(f'{p}: never reviewed')
            continue
        cur = work_blob(p)
        state = 'done' if cur == rec['blob'] else ('gone' if cur is None else 'stale')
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
    data = load()
    {'status': cmd_status, 'next': cmd_next, 'mark': cmd_mark,
     'show': cmd_show, 'stale': cmd_stale}[args.cmd](data, args)


if __name__ == '__main__':
    main()
