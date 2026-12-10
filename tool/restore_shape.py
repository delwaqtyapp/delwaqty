"""Apply shape.sql once, then retry only the statements that failed.

THE HARD RULE. The shape dump is a dump of end state, not a script. It opens with 261
`DROP TABLE IF EXISTS ... CASCADE` statements, so applying it a second time destroys what
the first pass built - and once data is loaded it destroys the data too, because
`DROP IF EXISTS` on a populated table succeeds and reports nothing. So the file goes on
exactly once, in order, sequentially; every later pass replays only the statements that
failed, which is what the queue here does.

    python3 tool/restore_shape.py --shape SHAPE --db DB --expect-ref REF --queue

Each call applies one batch and updates the queue. Run it again until the queue stops
shrinking or the object counts stop changing.

WHAT THIS REFUSES TO DO
  * It will not run a batch containing a DROP against a database that already holds public
    tables, unless --allow-drops says so out loud. The check fails closed: if the guard's
    own query errors, returns nothing, or returns something that is not a number, the run
    stops. A guard that cannot see the target must not assume the target is empty.
  * It will not mark a statement applied that it cannot show was applied. A slice is
    credited only when psql exited 0; if psql failed, was killed, or lost its connection,
    every statement in that slice goes back in the queue.
  * It will not run slices in parallel. A DROP and the CREATE that follows it can land in
    different slices, and nothing about a restore is parallel-safe.

Statement attribution is by marker, not by line number: a statement can span many lines, so
`psql:file:LINE` cannot be mapped back to a statement index, and mapping it wrongly sends a
retry at the wrong statement.
"""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys

PROD_REF = 'bttnlkmwhorjamzemwda'
STG_HOST = 'aws-1-eu-north-1.pooler.supabase.com'
PW_PATH = '/tmp/.replaypw'
MARK = '@@%d@@'

ap = argparse.ArgumentParser()
ap.add_argument('--shape', required=True)
ap.add_argument('--db', required=True)
ap.add_argument('--expect-ref', required=True)
ap.add_argument('--batch', type=int, default=600)
ap.add_argument('--workdir', default='/tmp/shapeapply')
ap.add_argument('--queue', action='store_true')
ap.add_argument('--status', action='store_true')
ap.add_argument('--allow-drops', action='store_true')
args = ap.parse_args()
if args.expect_ref == PROD_REF:
    sys.exit('refusing: production is never a target for this runner')
os.makedirs(args.workdir, exist_ok=True)

DSN = 'host=%s port=5432 user=replay_runner.%s dbname=%s sslmode=require connect_timeout=20' % (
    STG_HOST, args.expect_ref, args.db)
env = dict(os.environ, PGPASSWORD=open(PW_PATH).read().strip(), PGCONNECT_TIMEOUT='20')
STATE = os.path.join(args.workdir, 'queue.json')
SHAPE = os.path.join(args.workdir, 'statements.json')


def split_statements(text):
    """Statements, dollar-quote, string and comment aware. Strips a UTF-8 BOM first: a BOM
    left on the front of the file turns the first statement into one that does not start
    with CREATE, which is a silent way to lose it."""
    if text.startswith('\ufeff'):
        text = text[1:]
    out, buf, i, n = [], [], 0, len(text)
    while i < n:
        ch = text[i]
        if ch == '-' and text.startswith('--', i):
            j = text.find('\n', i)
            i = n if j < 0 else j
            continue
        if ch == '/' and text.startswith('/*', i):
            j = text.find('*/', i)
            i = n if j < 0 else j + 2
            continue
        if ch in "'\"":
            q, j = ch, i + 1
            while j < n:
                if text[j] == q:
                    if j + 1 < n and text[j + 1] == q:
                        j += 2
                        continue
                    break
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
                buf.append(text[i:j])
                i = j
                continue
        if ch == ';':
            stmt = ''.join(buf).strip()
            if stmt:
                out.append(stmt + ';')
            buf, i = [], i + 1
            continue
        buf.append(ch)
        i += 1
    tail = ''.join(buf).strip()
    if tail:
        out.append(tail)
    return out


def psql(sql, timeout=120):
    """(returncode, stdout+stderr). Never raises: a caller that cannot see the answer must
    be able to tell that from a caller that saw an empty one."""
    try:
        r = subprocess.run(['psql', DSN, '-tAc', sql], capture_output=True, text=True,
                           env=env, timeout=timeout)
        return r.returncode, (r.stdout or '') + (r.stderr or '')
    except Exception as exc:                      # timeout, exec failure, anything
        return 1, 'psql did not run: %s' % exc


def public_table_count():
    """The guard's own reading of the target. Returns an int, or None when the answer could
    not be obtained - and the caller treats None as a refusal, not as zero."""
    rc, out = psql("select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace"
                   " where n.nspname='public' and c.relkind in ('r','p')")
    if rc != 0:
        print('guard: psql failed (rc=%d): %s' % (rc, out.strip()[:200]), file=sys.stderr)
        return None
    text = out.strip()
    if not text:
        print('guard: psql returned no output', file=sys.stderr)
        return None
    if not re.fullmatch(r'\d+', text):
        print('guard: psql returned something that is not a count: %r' % text[:80], file=sys.stderr)
        return None
    return int(text)


def counts():
    q = ("select (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace"
         " where n.nspname='public' and c.relkind='r'),"
         " (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace"
         " where n.nspname='public' and c.relkind='v'),"
         " (select count(*) from pg_proc p join pg_language l on l.oid=p.prolang"
         " join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and l.lanname<>'c'),"
         " (select count(*) from pg_policy),"
         " (select count(*) from pg_trigger where not tgisinternal),"
         " (select count(*) from pg_constraint where contype='f')")
    rc, out = psql(q)
    return out.strip() if rc == 0 and out.strip() else 'UNKNOWN'


digest = hashlib.sha256(open(args.shape, 'rb').read()).hexdigest()
if not os.path.exists(SHAPE) or json.load(open(SHAPE)).get('sha256') != digest:
    st = split_statements(open(args.shape, encoding='utf-8').read())
    json.dump({'sha256': digest, 'statements': st}, open(SHAPE, 'w'))
    print('statements split: %d (sha256 %s)' % (len(st), digest[:12]), flush=True)
book = json.load(open(SHAPE))
stmts = book['statements']

# The queue belongs to one shape. A queue left over from a different file would retry the
# wrong statements, so it is thrown away rather than trusted.
if os.path.exists(STATE):
    saved = json.load(open(STATE))
    if saved.get('sha256') != digest:
        print('queue was built for a different shape (sha256 %s); starting a new queue'
              % str(saved.get('sha256'))[:12], flush=True)
        os.unlink(STATE)
if not os.path.exists(STATE):
    json.dump({'sha256': digest, 'queue': list(range(len(stmts))), 'applied': 0}, open(STATE, 'w'))
state = json.load(open(STATE))

if args.status:
    print('queue=%d applied=%d counts=%s' % (len(state['queue']), state['applied'], counts()), flush=True)
    sys.exit(0)

batch = state['queue'][:args.batch]
rest = state['queue'][args.batch:]

drops = [i for i in batch if re.match(r'\s*DROP\s', stmts[i], re.I)]
if drops and not args.allow_drops:
    existing = public_table_count()
    if existing is None:
        sys.exit('refusing: the drop guard could not read the target database, so it will not '
                 'assume the target is empty. Nothing was applied.')
    if existing:
        sys.exit('refusing: this batch contains %d DROP statement(s) and %s already holds %d '
                 'public table(s). The shape dump cannot be replayed: doing so destroys them and '
                 'reports success. Apply only the failed statements, or pass --allow-drops to '
                 'wipe on purpose.' % (len(drops), args.db, existing))
    print('drop guard: target holds no public tables, allowing %d DROP statement(s)' % len(drops),
          flush=True)

path = os.path.join(args.workdir, 'batch.sql')
with open(path, 'w') as fh:
    # The platform's search_path. Without it every statement that calls a pgcrypto or
    # PostGIS helper fails at creation time, and the failure names the function rather
    # than the missing path, which is how three tables went missing on an earlier restore.
    fh.write('SET search_path = "$user", public, extensions;\n')
    for idx in batch:
        fh.write('\\echo %s\n' % (MARK % idx))
        fh.write(stmts[idx].rstrip().rstrip(';') + ';\n')

try:
    r = subprocess.run(['psql', DSN, '-q', '-v', 'ON_ERROR_STOP=0', '-f', path],
                       capture_output=True, text=True, env=env, timeout=900)
    rc, out = r.returncode, (r.stdout or '') + (r.stderr or '')
except Exception as exc:
    rc, out = 1, 'psql did not complete: %s' % exc

if rc != 0:
    # Nothing in this batch is credited. The statements may or may not have run, and the
    # only honest answer to "which ones applied" is "not this batch".
    print('batch aborted (rc=%d): nothing credited, %d statement(s) stay queued\n  %s'
          % (rc, len(batch), out.strip().splitlines()[-1][:200] if out.strip() else ''), flush=True)
    json.dump(state, open(STATE, 'w'))
    sys.exit(1)

failed, current, seen = [], None, set()
for line in out.splitlines():
    m = re.match(r'@@(\d+)@@', line.strip())
    if m:
        current = int(m.group(1))
        seen.add(current)
        continue
    if 'ERROR:' in line and current is not None:
        if 'already exists' in line or 'duplicate key value' in line:
            continue
        if current not in failed:
            failed.append(current)

# A statement whose marker never appeared never ran, whatever psql's exit code said.
never_ran = [i for i in batch if i not in seen]
state['queue'] = rest + failed + never_ran
state['applied'] += len(batch) - len(failed) - len(never_ran)
json.dump(state, open(STATE, 'w'))
print('batch=%d failed=%d never_ran=%d queue=%d applied=%d counts=%s' % (
    len(batch), len(failed), len(never_ran), len(state['queue']), state['applied'], counts()),
      flush=True)
