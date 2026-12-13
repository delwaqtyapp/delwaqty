"""The test that matters: a second run of the shape must refuse, not drop.

The shape dump is a dump of end state. It opens with 261 `DROP TABLE IF EXISTS ... CASCADE`
statements, so replaying it against a database that already holds tables destroys them, and
`DROP IF EXISTS` on a populated table succeeds, so nothing reports it. This test creates a
database with one table and one row, hands the runner a batch that contains a DROP, and
requires three things: the runner exits non-zero, it says why, and the row is still there.

    python3 tool/test_restore_shape_guard.py --dsn "host=... dbname=postgres user=... password=..."

Skips (exit 0 with a message) when no DSN is given, so CI without a database is not a failure.
"""
import argparse
import re
import os
import subprocess
import sys
import tempfile
import textwrap

ap = argparse.ArgumentParser()
ap.add_argument('--dsn', default=os.environ.get('RESTORE_TEST_DSN', ''))
ap.add_argument('--keep', action='store_true')
ap.add_argument('--expect-ref', default='',
                help='project ref the runner declares; defaults to the ref in user=replay_runner.<ref>')
args = ap.parse_args()

if not args.dsn:
    print('SKIP: no --dsn and no RESTORE_TEST_DSN; nothing to test against')
    sys.exit(0)

db = 'restore_guard_test_%d' % os.getpid()
ref = args.expect_ref
if not ref:
    m = re.search(r'user=replay_runner\.([A-Za-z0-9_-]+)', args.dsn)
    if not m:
        sys.exit('cannot work out the project ref from the dsn; pass --expect-ref')
    ref = m.group(1)
env = dict(os.environ)
dsn_admin = args.dsn
dsn_db = args.dsn.replace('dbname=postgres', 'dbname=' + db)


def psql(dsn, sql, check=True):
    r = subprocess.run(['psql', dsn, '-tAc', sql], capture_output=True, text=True, env=env)
    if check and r.returncode != 0:
        sys.exit('psql failed: %s\n%s' % (sql[:80], r.stderr[:300]))
    return (r.stdout or '').strip()


psql(dsn_admin, 'drop database if exists %s with (force)' % db)
psql(dsn_admin, 'create database %s' % db)
psql(dsn_db, 'create table public.keepme (id int primary key); insert into public.keepme values (1);')

work = tempfile.mkdtemp()
shape = os.path.join(work, 'shape.sql')
with open(shape, 'w') as fh:
    fh.write(textwrap.dedent("""
        DROP TABLE IF EXISTS "public"."keepme" CASCADE;
        CREATE TABLE "public"."keepme" ("id" int primary key);
        CREATE TABLE "public"."another" ("id" int primary key);
    """).strip() + '\n')

tool = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'restore_shape.py')
r = subprocess.run([sys.executable, tool, '--shape', shape, '--db', db,
                    '--expect-ref', ref, '--queue', '--workdir', work],
                   capture_output=True, text=True, env=env)

ok = True
if r.returncode == 0:
    print('FAIL: the runner applied a DROP batch to a populated database and exited 0')
    ok = False
elif 'refusing' not in (r.stdout + r.stderr):
    print('FAIL: the runner refused but did not say why\n%s' % (r.stdout + r.stderr)[:400])
    ok = False
rows = psql(dsn_db, 'select count(*) from public.keepme', check=False)
if rows != '1':
    print('FAIL: keepme holds %r rows after the run; the guard let the drop through' % rows)
    ok = False

if not args.keep and db.startswith('restore_guard_test_'):
    # Only ever drop the database this run created, by its pid-suffixed name.
    psql(dsn_admin, 'drop database if exists %s with (force)' % db, check=False)

print('PASS: the runner refused the drop and the row survived' if ok else 'FAILED')
sys.exit(0 if ok else 1)
