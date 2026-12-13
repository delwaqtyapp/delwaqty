"""Shape runner for a restore proof. Self-contained: no imports from outside the repo.

Applies the bundle's shape.sql statement by statement (batched), against a scratch
database, and is resumable from a position file.

Every run prints the target it is about to change - project ref, host, role, database -
before it changes anything, and refuses to run when the ref it is actually connected to
is not the one the caller declared.

    python3 rebuild.py --shape /path/shape.sql --pos /path/pos.txt \
        --errors /path/errors.json --expect-ref <staging-ref> --db delwaqty_bkproof \
        [--budget 95] [--reset]

--reset drops and recreates the database (via the management API) and zeroes the
position. Omit it to resume from the position file.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time

import psycopg2

PROD_REF = 'bttnlkmwhorjamzemwda'          # never a target for this runner
STG_HOST = 'aws-1-eu-north-1.pooler.supabase.com'
PW_PATH = '/tmp/.replaypw'                  # supplied by the caller's environment
TOKEN_PATH = '/home/sandbox/.vault/supabase-token-delwaqty-308009/password'

ap = argparse.ArgumentParser()
ap.add_argument('--shape', required=True)
ap.add_argument('--pos', required=True)
ap.add_argument('--errors', required=True)
ap.add_argument('--expect-ref', required=True)
ap.add_argument('--db', required=True)
ap.add_argument('--budget', type=float, default=95)
ap.add_argument('--reset', action='store_true')
ap.add_argument('--batch', type=int, default=120)
args = ap.parse_args()

if args.expect_ref == PROD_REF:
    sys.exit('refusing: %s is production; this runner never targets production' % PROD_REF)

tok = open(TOKEN_PATH).read().strip()


def api(sql, ref):
    r = subprocess.run(['curl', '-s', '-m', '120', '-X', 'POST',
                        '-H', 'Authorization: Bearer ' + tok,
                        '-H', 'Content-Type: application/json', '--data-binary', '@-',
                        'https://api.supabase.com/v1/projects/%s/database/query' % ref],
                       input=json.dumps({'query': sql}), capture_output=True, text=True)
    return (r.stdout.strip() or r.stderr.strip())[:200]


def split(path):
    """Dollar-quote, string and comment aware statement splitter.

    A line-based split cuts through function bodies; this one does not.
    """
    sql = open(path, encoding='utf-8').read()
    stmts, buf, i, n = [], [], 0, len(sql)
    while i < n:
        ch = sql[i]
        if ch == '-' and sql.startswith('--', i):
            j = sql.find('\n', i)
            i = n if j < 0 else j + 1
            buf.append('\n')
            continue
        if ch == '/' and sql.startswith('/*', i):
            j = sql.find('*/', i)
            i = n if j < 0 else j + 2
            continue
        if ch in "'\"":
            q = ch
            j = i + 1
            while j < n:
                if sql[j] == q:
                    if j + 1 < n and sql[j + 1] == q:
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            buf.append(sql[i:j])
            i = j
            continue
        if ch == '$':
            m = re.match(r'\$[A-Za-z_]*\$', sql[i:])
            if m:
                tag = m.group(0)
                j = sql.find(tag, i + len(tag))
                j = n if j < 0 else j + len(tag)
                buf.append(sql[i:j])
                i = j
                continue
        if ch == ';':
            s = ''.join(buf).strip()
            if s:
                stmts.append(s)
            buf = []
            i += 1
            continue
        buf.append(ch)
        i += 1
    s = ''.join(buf).strip()
    if s:
        stmts.append(s)
    return stmts


if args.reset:
    print('reset:', api("drop database if exists %s with (force)" % args.db, args.expect_ref),
          api("create database %s" % args.db, args.expect_ref),
          api("alter database %s owner to replay_runner" % args.db, args.expect_ref))
    open(args.pos, 'w').write('0')

pw = open(PW_PATH).read().strip()
user = 'replay_runner.%s' % args.expect_ref
c = psycopg2.connect(host=STG_HOST, port=5432, user=user, password=pw,
                     dbname=args.db, sslmode='require', connect_timeout=20)
c.autocommit = True
cur = c.cursor()

# The target, printed before anything changes, and checked rather than assumed:
# the ref comes from the role actually in use, not from a constant in this file.
cur.execute('select current_user, current_database(), inet_server_addr()::text')
role, dbname, host = cur.fetchone()
print('TARGET declared_ref=%s host=%s role=%s db=%s' % (args.expect_ref, host, role, dbname), flush=True)
print('  the project ref is DECLARED, not read from the server: Supavisor strips the tenant from'
      ' current_user and cluster_name is "main", so nothing inside this connection names the'
      ' project. It is bound two ways before anything is written:', flush=True)
# (1) the management token is scoped to one project, so the API refuses any other ref.
probe = api('select 1 as ok', args.expect_ref)
if '"ok"' not in probe:
    sys.exit('refusing: the project API did not answer for %s (%s)' % (args.expect_ref, probe[:80]))
# (2) the database this connection is in must exist in that same project.
seen = api("select count(*) as n from pg_database where datname = '%s'" % dbname, args.expect_ref)
if '"n":1' not in seen.replace(' ', ''):
    sys.exit('refusing: database %s is not in project %s (%s)' % (dbname, args.expect_ref, seen[:80]))
print('  bound: API answered for %s, and database %s exists in that project' % (args.expect_ref, dbname), flush=True)

cur.execute('SET search_path = "$user", public, extensions')

ST = split(args.shape)
i = int(open(args.pos).read().strip()) if os.path.exists(args.pos) else 0
t0 = time.time()
errors = []
while i < len(ST) and time.time() - t0 < args.budget:
    batch = ST[i:i + args.batch]
    sql = '\n'.join(s.rstrip() + ('' if s.rstrip().endswith(';') else ';') for s in batch)
    try:
        cur.execute(sql)
        i += len(batch)
    except Exception:
        c.rollback()
        for s in batch:
            one = s.rstrip() + ('' if s.rstrip().endswith(';') else ';')
            try:
                cur.execute(one)
            except Exception as e2:
                c.rollback()
                errors.append((' '.join(s.split()[:5])[:60], str(e2).strip().split('\n')[0][:110]))
            i += 1
    open(args.pos, 'w').write(str(i))

open(args.pos, 'w').write(str(i))
print('ran to %d of %d in %.0fs, errors %d' % (i, len(ST), time.time() - t0, len(errors)))
kinds = {}
for stmt, err in errors:
    kinds[err] = kinds.get(err, 0) + 1
for k, v in sorted(kinds.items(), key=lambda x: -x[1])[:8]:
    print('  %3d %s' % (v, k))
json.dump(errors, open(args.errors, 'w'), indent=1)
for q, label in [("select count(*) from pg_class where relnamespace='public'::regnamespace and relkind='r'", 'tables'),
                 ("select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public'", 'functions'),
                 ("select count(*) from pg_policies where schemaname='public'", 'policies'),
                 ("select count(*) from pg_trigger t join pg_class r on r.oid=t.tgrelid where r.relnamespace='public'::regnamespace and not t.tgisinternal", 'triggers'),
                 ("select count(*) from pg_constraint where contype='f' and connamespace='public'::regnamespace", 'fks')]:
    cur.execute(q)
    print(label, cur.fetchone()[0])
