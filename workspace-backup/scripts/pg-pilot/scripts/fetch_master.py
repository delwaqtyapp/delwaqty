import base64, json, os, subprocess, sys
GH = ['python3', '/home/hatch/workspace/custom-connectors/custom.github/bin/gh.py']
ROOT = '/home/hatch/workspace/pg-pilot/supabase'
REF = '45c8c582'
def fetch(path, out):
    r = subprocess.run(GH + ['GET', f'/repos/delwaqtyapp/delwaqty/contents/{path}?ref={REF}'],
                       capture_output=True, text=True)
    if r.returncode != 0:
        print('FAIL', path, r.stderr[:200]); sys.exit(1)
    d = json.loads(r.stdout)
    assert d.get('encoding') == 'base64' and 'content' in d, f'bad payload {path}: {str(d)[:200]}'
    raw = base64.b64decode(''.join(d['content'].split()))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    open(out, 'wb').write(raw)
    return d['sha'], len(raw)
diff = json.load(open('/home/hatch/workspace/pg-pilot/logs/diff.json'))
jobs = []
for n in diff['missing_m'] + diff['changed_m']:
    jobs.append((f'supabase/migrations/{n}', f'{ROOT}/migrations/{n}'))
for n in diff['missing_t'] + diff['changed_t']:
    jobs.append((f'supabase/tests/{n}', f'{ROOT}/tests/{n}'))
jobs.append(('supabase/tests/vendor/supabase_test_helpers_0_0_6.sql', f'{ROOT}/tests/vendor/supabase_test_helpers_0_0_6.sql'))
jobs.append(('.github/workflows/ci.yml', f'{ROOT}/ci.yml'))
for path, out in jobs:
    sha, n = fetch(path, out)
    print(f'{path} sha={sha[:7]} bytes={n}')
print('DONE', len(jobs), 'files')
