"""Apply shape.sql once, then retry only the statements that failed.

THE HARD RULE: the shape dump opens with 261 `DROP TABLE IF EXISTS ... CASCADE` statements,
so it is a dump of end state, not a script that can be replayed. Applying it a second time
destroys what the first pass built, and once data is loaded it destroys the data too - with
no error, because DROP IF EXISTS on a populated table succeeds. So: the file goes on exactly
once; every later pass replays only the statements that failed, which is what the queue does
here. The drop guard below refuses any batch that contains a DROP against a database that
already holds tables, unless the caller passes --allow-drops.

Why this exists: the shape dump begins with 261 `DROP TABLE IF EXISTS ... CASCADE` statements.
Re-running the file to pick up the statements that failed on a missing dependency therefore
DESTROYS what the previous pass built, and would destroy loaded data. A retry pass has to be
the failed statements only, never the file again.

    python3 apply_shape.py --shape ... --db ... --expect-ref ... --queue
        # initialises the queue with every statement, then applies a batch and updates it
    python3 apply_shape.py ... --queue --status
        # prints the queue size and current object counts

Each call consumes one batch (default 2000 statements) from the queue and pushes that batch's
failures to the back, so a later call retries them after their dependencies exist.
"""
import argparse
import json
import os
import re
import subprocess
import sys

PROD_REF = 'bttnlkmwhorjamzemwda'
STG_HOST = 'aws-1-eu-north-1.pooler.supabase.com'
PW_PATH = '/tmp/.replaypw'

ap = argparse.ArgumentParser()
ap.add_argument('--shape', required=True)
ap.add_argument('--db', required=True)
ap.add_argument('--expect-ref', required=True)
ap.add_argument('--batch', type=int, default=2000)
ap.add_argument('--workdir', default='/tmp/shapeapply')
ap.add_argument('--queue', action='store_true')
ap.add_argument('--parallel', type=int, default=1)
ap.add_argument('--allow-drops', action='store_true')
ap.add_argument('--status', action='store_true')
args = ap.parse_args()
if args.expect_ref == PROD_REF:
    sys.exit('refusing: production')
os.makedirs(args.workdir, exist_ok=True)
DSN = 'host=%s port=5432 user=replay_runner.%s dbname=%s sslmode=require connect_timeout=20' % (
    STG_HOST, args.expect_ref, args.db)
env = dict(os.environ, PGPASSWORD=open(PW_PATH).read().strip(), PGCONNECT_TIMEOUT='20')
STATE = os.path.join(args.workdir, 'queue.json')
SHAPE = os.path.join(args.workdir, 'statements.json')


def split_with_lines(text):
    out, buf, i, n, line, start_line, started = [], [], 0, len(text), 1, 1, False
    while i < n:
        ch = text[i]
        if ch == '\n':
            line += 1
        if not started and not ch.isspace():
            start_line, started = line, True
        if ch == '-' and text.startswith('--', i):
            j = text.find('\n', i)
            i = n if j < 0 else j
            continue
        if ch == '/' and text.startswith('/*', i):
            j = text.find('*/', i)
            if j < 0:
                i = n
            else:
                line += text.count('\n', i, j)
                i = j + 2
            continue
        if ch in "'\"":
            q, j = ch, i + 1
            while j < n:
                if text[j] == q:
                    if j + 1 < n and text[j + 1] == q:
                        j += 2
                        continue
                    break
                if text[j] == '\n':
                    line += 1
                j += 1
            buf.append(text[i:j + 1])
            i = j + 1
            continue
        if ch == '$':
            m = re.match(r'\$([A-Za-z_0-9]*)\$', text[i:])
            if m:
                tag = m.group(0)
                j = text.find(tag, i + len(tag))
                j = n if j < 0 else j + len(tag)
                line += text.count('\n', i, j)
                buf.append(text[i:j])
                i = j
                continue
        if ch == ';':
            stmt = ''.join(buf).strip()
            if stmt:
                out.append(stmt + ';')
            buf, started, i = [], False, i + 1
            continue
        buf.append(ch)
        i += 1
    tail = ''.join(buf).strip()
    if tail:
        out.append(tail)
    return out


def counts():
    q = ("select (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace"
         " where n.nspname='public' and c.relkind='r'),"
         " (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace"
         " where n.nspname='public' and c.relkind='v'),"
         " (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace"
         " where n.nspname='public'),"
         " (select count(*) from pg_policy),"
         " (select count(*) from pg_trigger where not tgisinternal),"
         " (select count(*) from pg_constraint where contype='f')")
    r = subprocess.run(['psql', DSN, '-tAc', q], capture_output=True, text=True, env=env, timeout=60)
    return r.stdout.strip()


if not os.path.exists(SHAPE):
    st = split_with_lines(open(args.shape, encoding='utf-8').read())
    json.dump(st, open(SHAPE, 'w'))
    print('statements split: %d' % len(st), flush=True)

stmts = json.load(open(SHAPE))
if not os.path.exists(STATE):
    json.dump({'queue': list(range(len(stmts))), 'done': 0}, open(STATE, 'w'))

state = json.load(open(STATE))
if args.status:
    print('queue=%d applied=%d counts=%s' % (len(state['queue']), state['done'], counts()), flush=True)
    sys.exit(0)

batch = state['queue'][:args.batch]
rest = state['queue'][args.batch:]

# THE HARD RULE. The shape dump opens with 261 `DROP TABLE IF EXISTS ... CASCADE`
# statements, so replaying it against a database that already holds tables silently
# destroys them - and DROP IF EXISTS on a populated table succeeds, so nothing reports
# it. This guard is the difference between a retry and a wipe: a batch that contains a
# DROP is refused unless the target has no tables at all, or the caller says
# --allow-drops out loud.
has_drop = any(re.match(r'\s*DROP\s', stmts[i], re.I) for i in batch)
if has_drop and not args.allow_drops:
    r = subprocess.run(['psql', DSN, '-tAc',
                        "select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace"
                        " where n.nspname='public' and c.relkind in ('r','p')"],
                       capture_output=True, text=True, env=env, timeout=60)
    existing = int((r.stdout or '0').strip() or 0)
    if existing:
        sys.exit('refusing: this batch contains DROP statements and %s already holds %d public '
                 'table(s). The shape dump is a dump of end state, not a script that can be '
                 'replayed: re-running it here would destroy them and report success. To retry, '
                 'apply only the failed statements (this queue already does that). To wipe on '
                 'purpose, pass --allow-drops.' % (args.db, existing))
    print('drop guard: target has no public tables, allowing %d DROP statement(s)' %
          sum(1 for i in batch if re.match(r'\s*DROP\s', stmts[i], re.I)), flush=True)

# The statements are independent enough to run in parallel slices, and one connection
# costs ~160ms per statement, so the wall clock is dominated by round trips.
n = max(1, min(args.parallel, len(batch)))
size = (len(batch) + n - 1) // n
procs, files = [], []
for k in range(n):
    part = batch[k * size:(k + 1) * size]
    if not part:
        continue
    path = os.path.join(args.workdir, 'batch%d.sql' % k)
    files.append((path, part))
    with open(path, 'w') as fh:
        for idx in part:
            fh.write(stmts[idx].rstrip().rstrip(';') + ';\n')
    procs.append(subprocess.Popen(['psql', DSN, '-q', '-v', 'ON_ERROR_STOP=0', '-f', path],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, env=env))
failed = []
for (path, part), pr in zip(files, procs):
    err = pr.communicate()[1] or ''
    fail_lines = {int(m.group(1)) for m in re.finditer(r'psql:[^:]+:(\d+): ERROR', err)}
    failed += [part[k - 1] for k in sorted(fail_lines) if 0 < k <= len(part)]
state['queue'] = rest + failed
state['done'] += len(batch) - len(failed)
json.dump(state, open(STATE, 'w'))
print('batch=%d failed=%d queue=%d applied=%d counts=%s' % (
    len(batch), len(failed), len(state['queue']), state['done'], counts()), flush=True)
