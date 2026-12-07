"""Clean rebuild of a scratch DB from the bundle's shape.sql, with the platform's
search_path set first. Resumable via /tmp/rb_pos.txt. Usage: rebuild.py [budget_seconds] [reset]"""
import json, os, re, subprocess, sys, time
import psycopg2

STG = 'adcgqoccrgauqdoplsgg'
DB = 'delwaqty_bkproof'
tok = open('/home/sandbox/.vault/supabase-token-delwaqty-308009/password').read().strip()
pw = open('/tmp/.replaypw').read().strip()
POS = '/tmp/rb_pos.txt'
budget = float(sys.argv[1]) if len(sys.argv) > 1 else 95
reset = 'reset' in sys.argv


def api(sql):
    r = subprocess.run(['curl', '-s', '-m', '120', '-X', 'POST',
                        '-H', 'Authorization: Bearer ' + tok, '-H', 'Content-Type: application/json',
                        '--data-binary', '@-',
                        'https://api.supabase.com/v1/projects/%s/database/query' % STG],
                       input=json.dumps({'query': sql}), capture_output=True, text=True)
    return (r.stdout.strip() or r.stderr.strip())[:200]


if reset:
    print('drop:', api("drop database if exists %s with (force)" % DB))
    print('create:', api("create database %s" % DB))
    print('owner:', api("alter database %s owner to replay_runner" % DB))
    open(POS, 'w').write('0')

src = open('/tmp/threestep.py').read()
s0 = src.index('def split(path):'); e0 = src.index('cur.execute("CREATE TEMP TABLE _load')
ns = {'re': re}; exec(src[s0:e0], ns)
ST = ns['split']('/tmp/bkproof/shape.sql')

c = psycopg2.connect(host='aws-1-eu-north-1.pooler.supabase.com', port=5432,
                     user='replay_runner.adcgqoccrgauqdoplsgg', password=pw,
                     dbname=DB, sslmode='require', connect_timeout=20)
c.autocommit = True
cur = c.cursor()
cur.execute('SET search_path = "$user", public, extensions')
cur.execute("select extname from pg_extension")
have = {r[0] for r in cur.fetchall()}
need = [('pgcrypto', 'extensions'), ('pg_trgm', 'public'), ('uuid-ossp', 'extensions'),
        ('postgis', 'public'), ('pg_net', 'extensions')]
for name, sch in need:
    if name not in have:
        try:
            cur.execute('CREATE EXTENSION IF NOT EXISTS "%s" WITH SCHEMA "%s"' % (name, sch))
            print('installed', name, 'in', sch)
        except Exception as e:
            c.rollback()
            print('EXT FAIL', name, str(e).split('\n')[0][:110])
cur.execute("select extname from pg_extension")
print('extensions:', sorted(r[0] for r in cur.fetchall()))

i = int(open(POS).read().strip()) if os.path.exists(POS) else 0
t0 = time.time()
errors = []
B = 120
while i < len(ST) and time.time() - t0 < budget:
    batch = ST[i:i + B]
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
    open(POS, 'w').write(str(i))

print('ran to', i, 'of', len(ST), 'in %.0fs' % (time.time() - t0), 'errors', len(errors))
kinds = {}
for stmt, err in errors:
    kinds[err] = kinds.get(err, 0) + 1
for k, v in sorted(kinds.items(), key=lambda x: -x[1])[:8]:
    print('  %3d %s' % (v, k))
json.dump(errors, open('/tmp/rb_errors.json', 'w'), indent=1)
for q, label in [("select count(*) from pg_class where relnamespace='public'::regnamespace and relkind='r'", 'tables'),
                 ("select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public'", 'functions'),
                 ("select count(*) from pg_policies where schemaname='public'", 'policies'),
                 ("select count(*) from pg_trigger t join pg_class r on r.oid=t.tgrelid where r.relnamespace='public'::regnamespace and not t.tgisinternal", 'triggers'),
                 ("select count(*) from pg_constraint where contype='f' and connamespace='public'::regnamespace", 'fks')]:
    cur.execute(q)
    print(label, cur.fetchone()[0])
