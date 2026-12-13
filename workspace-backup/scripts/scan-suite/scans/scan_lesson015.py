#!/usr/bin/env python3
"""LESSON-015 pre-existing-test scan: a migration that changes a function's
behavior must update every pre-existing test that pins the old behavior.

For each function patched by 749 (P-ORD _record_order_settlement, P-RIDE
_record_delivery_earnings, P-DIRECT _direct_commission_post, P-MWALLET
_mwallet_limits, P-DISPATCH _dispatch_delivery_internal, P-TRIP
_verify_delivery_handoff / start_trip), list every test file on master
that references it. A referencing file is:
  * UPDATED — it is in the PR's changed-files list (the team touched it
    for 749), or
  * UNCHANGED — it still pins whatever behavior it asserted before 749.
An UNCHANGED referencing file FAILs unless it is in the allowlist
(manifests/015-unaffected.json) with a recorded reason — a human verified
it references the function only in passing and asserts none of the
changed behavior. Fail-closed: a new referencing file must be updated in
the PR or explicitly allowlisted with a reason.

Test blobs are fetched from master via the GitHub API and cached by blob
sha under live/tests/ (first run fetches ~248 files, later runs only new
ones). The PR's changed-files list comes from GET /pulls/<pr>/files.

Usage: python3 scan_lesson015.py [--sql PATH] [--pr N] [--tree-json PATH]
       [--tests-cache DIR] [--allowlist PATH]
Prints a table per referencing file + TOTAL FAIL. Exit 0 iff TOTAL FAIL == 0.
"""
import base64
import json
import os
import re
import sys
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import scanlib  # noqa: E402

SQL = os.environ.get('SCAN_SQL',
                     '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql')
PR = int(os.environ.get('SCAN_PR', '611'))
TREE_JSON = os.environ.get('SCAN_TREE_JSON',
                           '/home/hatch/workspace/reanchor-611-r10/trees/master_tree_full.json')
TESTS_CACHE = os.environ.get('SCAN_TESTS_CACHE',
                             '/home/hatch/workspace/delwaqty-scan-suite/live/tests')
ALLOWLIST = os.environ.get('SCAN_015_ALLOWLIST',
                           '/home/hatch/workspace/delwaqty-scan-suite/manifests/015-unaffected.json')

for i, a in enumerate(sys.argv[1:]):
    if a == '--sql' and i + 2 < len(sys.argv):
        SQL = sys.argv[i + 2]
    if a == '--pr' and i + 2 < len(sys.argv):
        PR = int(sys.argv[i + 2])
    if a == '--tree-json' and i + 2 < len(sys.argv):
        TREE_JSON = sys.argv[i + 2]
    if a == '--tests-cache' and i + 2 < len(sys.argv):
        TESTS_CACHE = sys.argv[i + 2]
    if a == '--allowlist' and i + 2 < len(sys.argv):
        ALLOWLIST = sys.argv[i + 2]


def fetch_blob(sha):
    dest = os.path.join(TESTS_CACHE, sha + '.sql')
    if os.path.exists(dest):
        return dest
    d = scanlib.gh(f'/repos/{scanlib.REPO}/git/blobs/{sha}')
    content = base64.b64decode(d['content']).decode('utf-8', 'replace')
    with open(dest, 'w', encoding='utf-8') as f:
        f.write(content)
    return dest


def main():
    sql = open(SQL, encoding='utf-8').read()
    funcs = sorted({f for f, _, _ in scanlib.patch_sections(sql)})
    print(f'functions patched by 749: {funcs}')
    if len(funcs) != 6:
        print(f'TOTAL FAIL: 1  (expected 6 patched functions, got {len(funcs)})')
        sys.exit(1)

    tree = json.load(open(TREE_JSON))
    tests = [(e['path'], e['sha']) for e in tree['tree']
             if e['type'] == 'blob' and e['path'].startswith('supabase/tests/')
             and e['path'].endswith('.sql')]
    print(f'test files on master: {len(tests)}')
    os.makedirs(TESTS_CACHE, exist_ok=True)
    with ThreadPoolExecutor(max_workers=8) as ex:
        paths = list(ex.map(lambda t: fetch_blob(t[1]), tests))
    by_path = dict(zip([t[0] for t in tests], paths))

    pr_files = scanlib.gh(f'/repos/{scanlib.REPO}/pulls/{PR}/files?per_page=100')
    changed = {f['filename'] for f in pr_files}
    print(f'files changed in PR #{PR}: {len(changed)}')

    allow = {}
    if os.path.exists(ALLOWLIST):
        for e in json.load(open(ALLOWLIST)):
            allow[e['path']] = e
    print(f'allowlist entries: {len(allow)}')

    pat = re.compile(r'\b(' + '|'.join(re.escape(f) for f in funcs) + r')\b')
    fails = []
    refs = []
    for path, local in sorted(by_path.items()):
        text = open(local, encoding='utf-8', errors='replace').read()
        hit = sorted(set(pat.findall(text)))
        if not hit:
            continue
        status = 'UPDATED' if path in changed else 'UNCHECKED'
        if status == 'UNCHECKED':
            if path in allow:
                status = 'ALLOWLISTED'
            else:
                status = 'FAIL'
                fails.append(f'{path}: references {hit} but is UNCHANGED on '
                             f'PR #{PR} and not allowlisted')
        refs.append((path, hit, status))
    print(f'\ntest files referencing a patched function: {len(refs)}')
    for path, hit, status in refs:
        print(f'  [{status}] {path}: {hit}')
        if path in allow:
            print(f'        allowlist reason: {allow[path].get("reason", "?")} '
                  f'(verified by {allow[path].get("verified_by", "?")})')
    print(f'\nTOTAL FAIL: {len(fails)}')
    for f in fails:
        print('  FAIL:', f)
    sys.exit(1 if fails else 0)


if __name__ == '__main__':
    main()
