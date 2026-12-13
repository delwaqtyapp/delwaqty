#!/usr/bin/env python3
"""LESSON-016 fixture-schema check for the 749 test file.

For every table the 749 test file INSERTs into, reconstruct the effective
schema (NOT NULL columns WITHOUT a default) from the live master migrations
(45c8c582, fetched via the GitHub API — no clone) + the workspace 749 SQL
(itself the last migration applied before the test runs), in migration order,
then check every INSERT's supplied column list covers all of them.

Parsing rules (conservative, mechanical):
- Dollar-quoted blocks, -- line comments and /* */ block comments are
  stripped before any statement matching (function bodies must not be
  mistaken for DDL).
- CREATE TABLE public.X (...) — top-level comma split (paren depth aware,
  string literals stripped first). Per column def: NOT NULL via \\bNOT\\s+NULL\\b,
  has-default via \\bDEFAULT\\b / GENERATED ... IDENTITY / GENERATED ... STORED.
  Table-level PRIMARY KEY (cols) marks those columns NOT NULL.
- ALTER TABLE ... ADD COLUMN [IF NOT EXISTS] col type [NOT NULL] [DEFAULT ...]
  (also without the COLUMN keyword). ALTER COLUMN ... SET/DROP NOT NULL,
  SET/DROP DEFAULT. DROP COLUMN. ADD CONSTRAINT ... PRIMARY KEY (cols).
- A column is REQUIRED iff NOT NULL and no default and not generated.
"""
import base64, json, os, re, sys
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
from dynamic_credentials import add_surrogate_to_request, read_json_response
import urllib.request, urllib.error

ROOT = os.environ.get('SCAN_FIXTURE_ROOT', '/home/hatch/workspace/reanchor-611-r10')
BUILD = os.environ.get('SCAN_BUILD', '/home/hatch/workspace/delwaqty-settlement-fix/build')
MASTER = os.environ.get('SCAN_MASTER', '45c8c5822d5f5ce51af79505a753f0b53a94871f')
BASE = "https://api.github.com"
TARGETS = ['users', 'regions', 'merchants', 'drivers', 'vehicles',
           'driver_insurance_accounts', 'orders', 'direct_handoffs',
           'order_direct_payments', 'driver_obligations', 'rides',
           'delivery_batches', 'merchant_insurance_withdrawals',
           'grace_periods', 'driver_commission_accounts']

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        raise RuntimeError("redirect refused")

def get(path):
    req = urllib.request.Request(BASE + path, method="GET")
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("X-GitHub-Api-Version", "2022-11-28")
    add_surrogate_to_request(req, "custom.github", allowed_hosts=["api.github.com"])
    with urllib.request.build_opener(NoRedirect()).open(req, timeout=60) as resp:
        return read_json_response(resp)

def strip_sql(sql):
    # strip dollar-quoted blocks first (function bodies / DO blocks)
    sql = re.sub(r"\$[A-Za-z_][A-Za-z0-9_]*\$.*?\$[A-Za-z_][A-Za-z0-9_]*\$",
                 " ", sql, flags=re.S)
    sql = re.sub(r"\$\$.*?\$\$", " ", sql, flags=re.S)
    # block comments, then line comments, then string literals
    sql = re.sub(r"/\*.*?\*/", " ", sql, flags=re.S)
    sql = re.sub(r"--[^\n]*", " ", sql)
    sql = re.sub(r"'([^']|'')*'", "''", sql)
    return sql

def split_top_commas(s):
    parts, depth, cur = [], 0, []
    for ch in s:
        if ch == '(':
            depth += 1
        elif ch == ')':
            depth -= 1
        if ch == ',' and depth == 0:
            parts.append(''.join(cur)); cur = []
        else:
            cur.append(ch)
    if cur:
        parts.append(''.join(cur))
    return parts

def parse_column_def(defn):
    """Return (name, not_null, has_default) or None for table-level items."""
    d = defn.strip()
    if not d:
        return None
    up = d.upper()
    if up.startswith(('PRIMARY KEY', 'UNIQUE', 'CHECK', 'FOREIGN KEY',
                      'CONSTRAINT', 'EXCLUDE', 'LIKE')):
        return None
    m = re.match(r'"?([A-Za-z_][A-Za-z0-9_$]*)"?\s+', d)
    if not m:
        return None
    name = m.group(1)
    rest = d[m.end():]
    not_null = re.search(r"\bNOT\s+NULL\b", rest, re.I) is not None
    has_default = (re.search(r"\bDEFAULT\b", rest, re.I) is not None
                   or re.search(r"\bGENERATED\b.*\bIDENTITY\b", rest, re.I) is not None
                   or re.search(r"\bGENERATED\b.*\bSTORED\b", rest, re.I) is not None)
    return (name, not_null, has_default)

def apply_create_table(schema, table, body):
    cols = {}
    pk_cols = []
    for part in split_top_commas(body):
        p = part.strip()
        up = p.upper()
        if up.startswith('PRIMARY KEY'):
            m = re.search(r"\(([^)]*)\)", p)
            if m:
                pk_cols = [c.strip().strip('"') for c in m.group(1).split(',')]
            continue
        c = parse_column_def(p)
        if c:
            cols[c[0]] = {'not_null': c[1], 'default': c[2]}
    for pk in pk_cols:
        if pk in cols:
            cols[pk]['not_null'] = True
    schema[table] = cols

def apply_alter(schema, stmt):
    # ADD CONSTRAINT ... PRIMARY KEY (cols) — must be tried BEFORE the generic
    # ADD branch, or "ADD CONSTRAINT" is misread as a column named CONSTRAINT.
    m = re.search(
        r"ALTER\s+TABLE\s+(?:ONLY\s+)?(?:IF\s+EXISTS\s+)?(?:public\.)?\"?([A-Za-z_][A-Za-z0-9_$]*)\"?\s+"
        r"ADD\s+CONSTRAINT\s+\S+\s+PRIMARY\s+KEY\s*\(([^)]*)\)",
        stmt, re.I | re.S)
    if m:
        table = m.group(1)
        if table in schema:
            for c in m.group(2).split(','):
                c = c.strip().strip('"')
                if c in schema[table]:
                    schema[table][c]['not_null'] = True
        return
    # ADD COLUMN (never a CONSTRAINT)
    m = re.search(
        r"ALTER\s+TABLE\s+(?:ONLY\s+)?(?:IF\s+EXISTS\s+)?(?:public\.)?\"?([A-Za-z_][A-Za-z0-9_$]*)\"?\s+"
        r"ADD\s+(?!CONSTRAINT\b)(?:COLUMN\s+)?(?:IF\s+NOT\s+EXISTS\s+)?\"?([A-Za-z_][A-Za-z0-9_$]*)\"?\s+(.*)$",
        stmt, re.I | re.S)
    if m:
        table, col, rest = m.group(1), m.group(2), m.group(3)
        # rest is only this action: stop at the first top-level comma
        rest = split_top_commas(rest)[0]
        if table in schema:
            not_null = re.search(r"\bNOT\s+NULL\b", rest, re.I) is not None
            has_default = (re.search(r"\bDEFAULT\b", rest, re.I) is not None
                           or re.search(r"\bGENERATED\b.*\bIDENTITY\b", rest, re.I) is not None)
            schema[table][col] = {'not_null': not_null, 'default': has_default}
        return
    # ALTER COLUMN SET/DROP NOT NULL / SET/DROP DEFAULT
    m = re.search(
        r"ALTER\s+TABLE\s+(?:ONLY\s+)?(?:IF\s+EXISTS\s+)?(?:public\.)?\"?([A-Za-z_][A-Za-z0-9_$]*)\"?\s+"
        r"ALTER\s+(?:COLUMN\s+)?\"?([A-Za-z_][A-Za-z0-9_$]*)\"?\s+"
        r"(SET\s+NOT\s+NULL|DROP\s+NOT\s+NULL|SET\s+DEFAULT\b.*|DROP\s+DEFAULT)",
        stmt, re.I | re.S)
    if m:
        table, col, action = m.group(1), m.group(2), m.group(3).upper()
        if table in schema and col in schema[table]:
            if action.startswith('SET NOT NULL'):
                schema[table][col]['not_null'] = True
            elif action.startswith('DROP NOT NULL'):
                schema[table][col]['not_null'] = False
            elif action.startswith('SET DEFAULT'):
                schema[table][col]['default'] = True
            elif action.startswith('DROP DEFAULT'):
                schema[table][col]['default'] = False
        return
    # DROP COLUMN
    m = re.search(
        r"ALTER\s+TABLE\s+(?:ONLY\s+)?(?:IF\s+EXISTS\s+)?(?:public\.)?\"?([A-Za-z_][A-Za-z0-9_$]*)\"?\s+"
        r"DROP\s+(?:COLUMN\s+)?(?:IF\s+EXISTS\s+)?\"?([A-Za-z_][A-Za-z0-9_$]*)\"?",
        stmt, re.I)
    if m:
        table, col = m.group(1), m.group(2)
        if table in schema:
            schema[table].pop(col, None)
        return

def process_migration(sql_text, schema, fname):
    clean = strip_sql(sql_text)
    # CREATE TABLE ... ( ... ) — find matching close paren
    for m in re.finditer(
            r"CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(?:public\.)?\"?([A-Za-z_][A-Za-z0-9_$]*)\"?\s*\(",
            clean, re.I):
        table = m.group(1)
        if table not in TARGETS:
            continue
        start = m.end() - 1
        depth, i = 0, start
        while i < len(clean):
            if clean[i] == '(':
                depth += 1
            elif clean[i] == ')':
                depth -= 1
                if depth == 0:
                    break
            i += 1
        apply_create_table(schema, table, clean[start + 1:i])
    # ALTER TABLE statements (split on semicolons at top level — clean text has
    # no string literals left, so a plain split is safe here)
    for stmt in clean.split(';'):
        if re.search(r"\bALTER\s+TABLE\b", stmt, re.I):
            apply_alter(schema, stmt)

def main():
    tree = json.load(open(os.environ.get('SCAN_TREE_JSON', '/home/hatch/workspace/reanchor-611-r10/trees/master_tree_full.json')))  # persistent; /tmp is cleared between runs
    migs = [(e['path'], e['sha']) for e in tree['tree']
            if e['type'] == 'blob' and
            (e['path'].startswith('supabase/migrations/') or
             e['path'].startswith('supabase/migrations_archive/')) and
            e['path'].endswith('.sql')]
    def _num(p):
        m = re.match(r'(\d+)', p[0].split('/')[-1])
        return int(m.group(1)) if m else 10 ** 9
    # numeric migration order ACROSS both dirs (archive holds 1-214,
    # migrations/ holds 0 + 215-744; the two dirs are disjoint by number and
    # together form the applied history — path sort would apply 215-744
    # BEFORE 1-214 and let an old CREATE overwrite later ALTERs).
    migs.sort(key=_num)
    print(f"migration files on master: {len(migs)}")
    outdir = os.path.join(ROOT, 'live', 'migrations')
    os.makedirs(outdir, exist_ok=True)

    def fetch_one(entry):
        path, sha = entry
        dest = os.path.join(outdir, os.path.basename(path))
        if os.path.exists(dest):
            return (path, 'cached')
        try:
            d = get(f"/repos/delwaqtyapp/delwaqty/git/blobs/{sha}")
            content = base64.b64decode(d['content']).decode('utf-8', 'replace')
            with open(dest, 'w') as f:
                f.write(content)
            return (path, 'ok')
        except Exception as e:
            return (path, f'FAIL {e}')

    fails = []
    with ThreadPoolExecutor(max_workers=8) as ex:
        for path, res in ex.map(fetch_one, migs):
            if res not in ('ok', 'cached'):
                fails.append((path, res))
    print(f"fetched. failures: {len(fails)}")
    for p, r in fails:
        print('  ', p, r)

    schema = {}
    for path, _ in migs:
        f = os.path.join(outdir, os.path.basename(path))
        process_migration(open(f).read(), schema, path)
    # 749 SQL itself is the last migration applied before the test runs
    process_migration(open(BUILD + '/749_settlement_fix.sql').read(), schema,
                      '749_settlement_fix.sql (workspace)')

    print("\n=== effective REQUIRED columns (NOT NULL, no default) per table ===")
    required = {}
    for t in TARGETS:
        if t not in schema:
            print(f"{t}: *** NO CREATE TABLE FOUND ***")
            required[t] = None
            continue
        req = sorted(c for c, v in schema[t].items()
                     if v['not_null'] and not v['default'])
        required[t] = req
        print(f"{t}: {req}")

    # parse INSERTs in the 749 test file
    test = open(BUILD + '/749_settlement_fix_test.sql').read()
    test_clean = strip_sql(test)
    inserts = []
    for m in re.finditer(
            r"INSERT\s+INTO\s+(?:auth|public)\.\"?([A-Za-z_][A-Za-z0-9_$]*)\"?\s*\(([^)]*)\)",
            test_clean, re.I | re.S):
        table = m.group(1)
        cols = [c.strip().strip('"') for c in m.group(2).split(',')]
        inserts.append((table, cols))
    # INSERTs without a column list
    nolist = re.findall(r"INSERT\s+INTO\s+(?:auth|public)\.\"?[A-Za-z_][A-Za-z0-9_$]*\"?\s+VALUES",
                        test_clean, re.I)
    print(f"\nINSERT statements with column list: {len(inserts)}; "
          f"without column list: {len(nolist)}")

    print("\n=== fixture check ===")
    problems = []
    seen = {}
    for table, cols in inserts:
        seen.setdefault(table, set()).update(cols)
    for table in sorted(seen):
        if table == 'users' and False:
            pass
        req = required.get(table)
        if req is None:
            print(f"{table}: SKIP (no schema found)")
            continue
        missing = [c for c in req if c not in seen[table]]
        status = 'OK' if not missing else 'FAIL'
        print(f"{table}: supplied={sorted(seen[table])} required={req} "
              f"missing={missing} -> {status}")
        if missing:
            problems.append((table, missing))
    print(f"\nTOTAL FAIL: {len(problems)}")
    for t, mm in problems:
        print(f"  {t}: missing {mm}")
    json.dump({'required': {k: v for k, v in required.items()},
               'supplied': {k: sorted(v) for k, v in seen.items()},
               'problems': problems},
              open(os.environ.get('SCAN_FIXTURE_JSON', ROOT + '/fixture_schema_check.json'), 'w'), indent=1)

if __name__ == '__main__':
    main()
