"""Prove a nightly bundle restores: fresh scratch DB from shape.sql, rows from the CSVs, auth from JSON."""
import json, os, subprocess, sys, tarfile
import psycopg2
from psycopg2.extras import execute_values

import argparse

PROD = 'bttnlkmwhorjamzemwda'

ap = argparse.ArgumentParser()
ap.add_argument('db', nargs='?', default='delwaqty_bkproof')
ap.add_argument('bundle')
ap.add_argument('--expect-ref', required=True,
                help='the project ref this run is allowed to write to')
ap.add_argument('--work', default='/tmp/bkproof')
args = ap.parse_args()

STG = args.expect_ref
DB = args.db
BUNDLE = args.bundle
WORK = args.work

if STG == PROD:
    sys.exit('refusing: %s is production; this script never writes to production' % PROD)
tok = open('/home/sandbox/.vault/supabase-token-delwaqty-308009/password').read().strip()
pw = open('/tmp/.replaypw').read().strip()


def api(sql, proj=STG):
    r = subprocess.run(['curl', '-s', '-m', '180', '-X', 'POST',
                        '-H', 'Authorization: Bearer ' + tok,
                        '-H', 'Content-Type: application/json', '--data-binary', '@-',
                        'https://api.supabase.com/v1/projects/%s/database/query' % proj],
                       input=json.dumps({'query': sql}), capture_output=True, text=True)
    return r.stdout.strip()[:300]


def assert_target(cur, expect_ref, label):
    """Print the database this run is about to change, and refuse unless it is the one the
    caller declared. The ref is DECLARED, not read from the server - Supavisor strips the
    tenant from current_user and cluster_name is "main" - so it is bound two ways: the
    management token is scoped to one project, and the database we are in must exist in it."""
    cur.execute('select current_user, current_database(), inet_server_addr()::text')
    role, dbname, host = cur.fetchone()
    print('%s declared_ref=%s host=%s role=%s db=%s' % (label, expect_ref, host, role, dbname), flush=True)
    if expect_ref == PROD:
        sys.exit('refusing: %s is production; write phases never run there' % PROD)
    probe = api('select 1 as ok', expect_ref)
    if '"ok"' not in probe:
        sys.exit('refusing: the project API did not answer for %s (%s)' % (expect_ref, probe[:80]))
    seen = api("select count(*) as n from pg_database where datname = '%s'" % dbname, expect_ref)
    if '"n":1' not in seen.replace(' ', ''):
        sys.exit('refusing: database %s is not in project %s' % (dbname, expect_ref))
    print('  bound: API answered for %s, and database %s exists in that project' % (expect_ref, dbname), flush=True)


os.makedirs(WORK, exist_ok=True)
for f in os.listdir(WORK):
    os.unlink(os.path.join(WORK, f))
with tarfile.open(BUNDLE) as tar:
    tar.extractall(WORK)
man = json.load(open(os.path.join(WORK, 'manifest.json')))
print('bundle stamp', man['stamp'], 'tables', len(man['tables']), 'auth', len(man['auth']), flush=True)

PHASE = os.environ.get('PHASE', 'all')
if PHASE in ('all', '1'):
    print('create db:', api("drop database if exists %s with (force)" % DB), api("create database %s" % DB),
          api("alter database %s owner to replay_runner" % DB), flush=True)

dsn = "host=aws-1-eu-north-1.pooler.supabase.com port=5432 user=replay_runner.%s dbname=%s sslmode=require connect_timeout=30" % (STG, DB)
env = dict(os.environ, PGPASSWORD=pw)
if PHASE in ('all', '1'):
    r = subprocess.run(['psql', dsn, '-X', '-q', '-v', 'ON_ERROR_STOP=0', '-f', os.path.join(WORK, 'shape.sql')],
                       capture_output=True, text=True, env=env)
    errs = [l for l in r.stderr.split('\n') if 'ERROR' in l]
    print('shape applied, errors', len(errs), flush=True)
    for l in errs[:6]:
        print('   ', l[:150], flush=True)
if PHASE == '1':
    print('PHASE1 done')
    raise SystemExit(0)

c = psycopg2.connect(dsn, connect_timeout=30)
c.autocommit = True
cur = c.cursor()
assert_target(cur, args.expect_ref, 'WRITE TARGET')
cur.execute("SET statement_timeout='300s'")

# FORCE RLS off so COPY works for the owner
cur.execute("select relname from pg_class where relnamespace='public'::regnamespace and relkind='r' and relforcerowsecurity")
forced = [x[0] for x in cur.fetchall()]
for t in forced:
    cur.execute('ALTER TABLE public."%s" NO FORCE ROW LEVEL SECURITY' % t)

# drop FKs on the cyclic set (recomputed from production)
pp = open('/home/sandbox/.vault/delwaqty-prod-db-backup-ro-supavisor-pooler-695863/password').read().strip()
prod = psycopg2.connect(host='aws-0-eu-north-1.pooler.supabase.com', port=5432, user='backup_ro.' + PROD,
                        password=pp, dbname='postgres', sslmode='require', connect_timeout=30)
prod.set_session(readonly=True, autocommit=True)
pc = prod.cursor()
pc.execute('select current_user')
_pu = pc.fetchone()[0]
print('READ-ONLY SOURCE ref=%s role=%s (selects only)' % (_pu.split('.')[-1], _pu), flush=True)
if not _pu.startswith('backup_ro'):
    sys.exit('refusing: production connection is not the read-only role')
pc.execute("""select conrelid::regclass::text, confrelid::regclass::text from pg_constraint
 where contype='f' and connamespace='public'::regnamespace""")
edges = [(a.split('.')[-1].strip('"'), b.split('.')[-1].strip('"')) for a, b in pc.fetchall()]
tables = sorted(man['tables'])
S = set(tables)
children = {}
indeg = {t: 0 for t in tables}
for p, ch in edges:
    if p in S and ch in S and p != ch:
        children.setdefault(p, set()).add(ch)
for p, chs in children.items():
    for ch in chs:
        indeg[ch] += 1
q = sorted([t for t in tables if indeg[t] == 0])
order = []
while q:
    t = q.pop(0)
    order.append(t)
    for ch in sorted(children.get(t, ())):
        indeg[ch] -= 1
        if indeg[ch] == 0:
            q.append(ch)
left = [t for t in tables if t not in set(order)]
print('order', len(order), 'cyclic', len(left), flush=True)

pc.execute("""select n.nspname, conrelid::regclass::text, conname, pg_get_constraintdef(c.oid)
 from pg_constraint c join pg_namespace n on n.oid=c.connamespace
 where contype='f' and n.nspname='public'""")
prodfk = [(x[0], x[1].split('.')[-1].strip('"'), x[2], x[3]) for x in pc.fetchall()]
cycle_defs = [x for x in prodfk if x[1] in left]
for sch, t, name, ddl in cycle_defs:
    try:
        cur.execute('ALTER TABLE public."%s" DROP CONSTRAINT IF EXISTS "%s"' % (t, name))
    except Exception as e:
        c.rollback()
print('dropped cycle fks', len(cycle_defs), flush=True)

cur.execute("""select r.relname, a.attname from pg_attribute a join pg_class r on r.oid=a.attrelid
 join pg_namespace n on n.oid=r.relnamespace where n.nspname='public' and a.attgenerated<>'' and a.attnum>0""")
gen = {}
for t, col in cur.fetchall():
    gen.setdefault(t, []).append(col)


def cols(t):
    cur.execute("select a.attname from pg_attribute a join pg_class r on r.oid=a.attrelid join pg_namespace n on n.oid=r.relnamespace where n.nspname='public' and r.relname=%s and a.attnum>0 and not a.attisdropped order by a.attnum", (t,))
    return [x[0] for x in cur.fetchall()]


GUARD = ['trg_chat_ensure_room_active', 'trg_service_bookings_guard']


def load(t):
    f = os.path.join(WORK, 'public.%s.csv' % t)
    g = gen.get(t, [])
    if not g:
        with open(f, newline='') as fh:
            cur.copy_expert('COPY public."%s" FROM STDIN WITH (FORMAT csv)' % t, fh)
    else:
        cur.execute('DROP TABLE IF EXISTS pg_temp.st')
        cur.execute('CREATE TEMP TABLE st AS SELECT * FROM public."%s" WITH NO DATA' % t)
        with open(f, newline='') as fh:
            cur.copy_expert('COPY pg_temp.st FROM STDIN WITH (FORMAT csv)', fh)
        keep = [x for x in cols(t) if x not in g]
        cl = ','.join('"%s"' % x for x in keep)
        cur.execute('INSERT INTO public."%s" (%s) SELECT %s FROM pg_temp.st' % (t, cl, cl))


for t in tables:
    for n in GUARD:
        try:
            cur.execute('ALTER TABLE public."%s" DISABLE TRIGGER "%s"' % (t, n))
        except Exception:
            c.rollback()

pending = [t for t in tables]
errs2 = {}
rounds = 0
while pending and rounds < 5:
    rounds += 1
    still = []
    for t in pending:
        try:
            load(t)
        except Exception as e:
            c.rollback()
            errs2[t] = str(e).strip().split('\n')[0][:120]
            still.append(t)
    if len(still) == len(pending):
        break
    pending = still
print('loaded rounds', rounds, 'failing', len(pending), flush=True)

for sch, t, name, ddl in cycle_defs:
    try:
        cur.execute('ALTER TABLE public."%s" ADD CONSTRAINT "%s" %s' % (t, name, ddl))
    except Exception as e:
        c.rollback()
        errs2['fk:' + name] = str(e).strip().split('\n')[0][:120]

for t in forced:
    cur.execute('ALTER TABLE public."%s" FORCE ROW LEVEL SECURITY' % t)
for t in tables:
    for n in GUARD:
        try:
            cur.execute('ALTER TABLE public."%s" ENABLE TRIGGER "%s"' % (t, n))
        except Exception:
            c.rollback()

# auth rows from JSON
for t, n in man['auth'].items():
    f = os.path.join(WORK, 'auth.%s.json' % t)
    if not os.path.exists(f):
        continue
    rows = json.load(open(f))
    if not rows:
        continue
    cur.execute("select a.attname from pg_attribute a join pg_class r on r.oid=a.attrelid join pg_namespace n on n.oid=r.relnamespace where n.nspname='auth' and r.relname=%s and a.attnum>0 and not a.attisdropped and a.attgenerated='' order by a.attnum", (t,))
    have = [x[0] for x in cur.fetchall()]
    keys = [k for k in rows[0] if k in have]
    cl = ','.join('"%s"' % k for k in keys)
    vals = [tuple(json.dumps(r.get(k)) if isinstance(r.get(k), (dict, list)) else r.get(k) for k in keys) for r in rows]
    try:
        execute_values(cur, 'INSERT INTO auth."%s" (%s) VALUES %%s' % (t, cl), vals, page_size=200)
    except Exception as e:
        c.rollback()
        errs2['auth:' + t] = str(e).strip().split('\n')[0][:120]

# compare
mism = []
for t, want in man['tables'].items():
    try:
        cur.execute('select count(*) from public."%s"' % t)
        got = cur.fetchone()[0]
    except Exception:
        c.rollback()
        got = 'ERR'
    if got != want:
        mism.append((t, got, want))
print('PUBLIC EXACT %d of %d' % (len(man['tables']) - len(mism), len(man['tables'])), flush=True)
for m in mism[:20]:
    print('   ', m, errs2.get(m[0], '')[:80], flush=True)
amism = []
for t, want in man['auth'].items():
    try:
        cur.execute('select count(*) from auth."%s"' % t)
        got = cur.fetchone()[0]
    except Exception:
        c.rollback()
        got = 'ERR'
    if got != want:
        amism.append((t, got, want))
print('AUTH EXACT %d of %d' % (len(man['auth']) - len(amism), len(man['auth'])), flush=True)
for m in amism[:10]:
    print('   ', m, flush=True)
print('ERRORS', json.dumps(errs2)[:800], flush=True)
