#!/usr/bin/env python3
"""Run a pull request's rollbacks against a database and check they restore what they claim.

check_rollback_sql.py proves a rollback parses. check_rollback_file.py proves it is
shaped like a rollback and cannot end its own transaction. check_rollback_coverage.py
proves, statically, that the rollback mentions what the migration creates. None of the
three runs one.

That gap is the reason this exists. On 2026-12-27 the owner was about to apply five
migrations whose rollbacks had never been executed anywhere, and 1432's rollback is the
worked example of why reading is not enough: the check it had to remove is one a script
can report success without touching, because a rollback that exits 0 has proved only
that psql did not fail.

What this does, per migration the diff touches:

  1. records the definition of every object the migration creates or replaces, as the
     database holds it with the migration applied;
  2. runs the migration's rollback through scripts/run_rollback.sh - the only supported
     applier - and requires both a zero exit and no ERROR line in its output;
  3. asserts, against the database afterwards:
       * every table, function, trigger, view, sequence, index, policy, type and cron
         job the migration CREATES is gone;
       * every function or view the migration REPLACES still exists, and its definition
         is no longer the one the migration installed.

What it does not assert, and prints as a NOT ASSERTED block on every run: columns and
constraints (the static coverage check does not compare them either, and 1432 keeps a
column on purpose), grants, data, and DDL inside a DO block or dynamic SQL, which the
parser cannot see. A migration whose rollback has a recorded gap in
check_rollback_coverage.BASELINE has that gap's objects exempted here, by name, and the
run says so - one register, read by both checks, rather than a second list that drifts.

Scope is the diff, not the tree: a pull request pays for the migrations it touches.

Usage:
    python3 tool/check_rollback_restores.py --db-url postgresql://... FILE [FILE...]
    python3 tool/check_rollback_restores.py --self-test
Exit 1 on the first migration whose rollback does not restore what it claims.
"""

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ROLLBACK_DIR = ROOT / 'supabase' / 'rollback'
RUN_ROLLBACK = ROOT / 'scripts' / 'run_rollback.sh'

# Kinds this check asserts. Columns and constraints are deliberately absent: see the
# NOT ASSERTED block, and 1432's rollback header for why a blanket rule on them would be
# wrong rather than strict.
CREATED_KINDS = ('table', 'function', 'trigger', 'view', 'sequence', 'index', 'policy',
                 'type', 'cron')

CRON_SCHEDULE = re.compile(r"cron\.schedule\(\s*'([^']+)'", re.IGNORECASE)


def _sval(node):
    """A pglast name part as text: String nodes carry .sval, plain str is already text."""
    return getattr(node, 'sval', node)


def _objname(parts):
    """('public','t') -> 't'; a qualified name is asserted by its last part."""
    parts = [_sval(p) for p in parts or []]
    return parts[-1] if parts else ''


class Obj:
    """One object a migration creates or replaces, keyed the way the register keys them."""

    __slots__ = ('kind', 'name')

    def __init__(self, kind, name):
        self.kind = kind
        self.name = name

    @property
    def key(self):
        return f'{self.kind}:{self.name}'

    def __repr__(self):
        return f'Obj({self.key})'


def plan(sql):
    """What this migration creates, and what it replaces.

    Returns (created, replaced): two dicts keyed by '<kind>:<name>'. A statement this
    parser does not recognise contributes nothing, which is why the NOT ASSERTED block
    exists rather than an implied all-clear.
    """
    import pglast
    from pglast import ast

    created, replaced = {}, {}

    def add(store, kind, name):
        if name:
            store[f'{kind}:{name}'] = Obj(kind, name)

    for raw in pglast.parse_sql(sql):
        node = raw.stmt
        if isinstance(node, ast.CreateStmt):
            add(created, 'table', _objname([node.relation.relname]))
        elif isinstance(node, ast.CreateFunctionStmt):
            add(replaced if getattr(node, 'replace', False) else created,
                'function', _objname(node.funcname))
        elif isinstance(node, ast.CreateTrigStmt):
            add(created, 'trigger', _objname([node.trigname]))
        elif isinstance(node, ast.ViewStmt):
            add(replaced if getattr(node, 'replace', False) else created,
                'view', _objname([node.view.relname]))
        elif isinstance(node, ast.CreateSeqStmt):
            add(created, 'sequence', _objname([node.sequence.relname]))
        elif isinstance(node, ast.IndexStmt):
            add(created, 'index', _objname([node.idxname]))
        elif isinstance(node, ast.CreatePolicyStmt):
            add(created, 'policy', _objname([node.policy_name]))
        elif isinstance(node, ast.CreateEnumStmt):
            # typeName, not type_name: pglast 8.9 names this field in camel case, and getting it
            # wrong is not a missing assertion - it is a traceback on any migration that creates an
            # enum, which is 000_baseline.sql, so the step would die on the first file in the chain.
            add(created, 'type', _objname(node.typeName))
    # cron.schedule is a function call, not DDL: no parse tree to read, so the text is
    # read the way check_rollback_coverage.py reads it.
    for name in CRON_SCHEDULE.findall(sql):
        add(created, 'cron', name)
    return created, replaced


ACL_KINDS = {}
ACL_PRIVS = {'select', 'insert', 'update', 'delete', 'truncate', 'references', 'trigger',
             'execute', 'usage', 'create', 'connect', 'temporary', 'maintain'}


def plan_acls(sql):
    """Grants and revokes this migration performs, as assertions the catalog can settle.

    A grant-only or revoke-only migration creates no object, so the object assertions above say
    nothing about it - and 139 of 558 migrations in the tree are that shape. The restoration of an
    ACL is readable from the catalog, so it does not have to be excused: a GRANT must be absent
    after the rollback and a REVOKE must be present again.

    What is skipped, and reported as such: `GRANT ... ON ALL TABLES IN SCHEMA` (the objects are
    whatever exists at run time, not what the file names), column-level privileges, default
    privileges, and any privilege this list does not name.
    """
    import pglast
    from pglast import ast
    # The enums live in pglast.enums, not pglast.ast - the first version of this read them off
    # pglast.ast and raised AttributeError on the first migration it met.
    from pglast.enums import GrantTargetType, ObjectType

    kinds = {
        ObjectType.OBJECT_TABLE: 'table',
        ObjectType.OBJECT_SEQUENCE: 'sequence',
        ObjectType.OBJECT_SCHEMA: 'schema',
        ObjectType.OBJECT_FUNCTION: 'function',
    }
    out = []
    for raw in pglast.parse_sql(sql):
        node = raw.stmt
        if not isinstance(node, ast.GrantStmt):
            continue
        kind = kinds.get(node.objtype)
        if kind is None or node.targtype != GrantTargetType.ACL_TARGET_OBJECT:
            continue
        # GRANT ALL leaves `privileges` as None (it means every privilege, not none), and some
        # forms leave `objects` or `grantees` None. 263 of 559 migrations in the tree tripped over
        # this, which is a traceback on the step rather than an assertion - the same class of
        # failure as the enum field name below.
        for obj in node.objects or []:
            if isinstance(obj, ast.ObjectWithArgs):
                name = _objname(obj.objname)
            elif isinstance(obj, ast.RangeVar):
                name = obj.relname
            else:
                name = _sval(obj)
            for priv in node.privileges or []:
                priv_name = getattr(priv, 'priv_name', None)
                if not priv_name or priv_name.lower() not in ACL_PRIVS:
                    continue
                for grantee in node.grantees or []:
                    who = getattr(grantee, 'rolename', None) or 'PUBLIC'
                    out.append({'action': 'grant' if node.is_grant else 'revoke', 'kind': kind,
                                'name': name, 'priv': priv_name.upper(), 'grantee': who})
    return out


# --- the database, behind a seam the self-test can replace ---------------------

class Db:
    """The catalog questions this check asks, over psql. One call per question."""

    def __init__(self, url, run=subprocess.run):
        self.url = url
        self._run = run

    def _q(self, statement):
        out = self._run(['psql', self.url, '-At', '-v', 'ON_ERROR_STOP=1', '-c', statement],
                        capture_output=True, text=True)
        if out.returncode != 0:
            raise RuntimeError(f'the catalog read failed: {out.stderr.strip()[:400]}')
        return out.stdout.strip()

    def definition(self, obj):
        """The object's definition, whitespace-normalised, or '' when it is absent."""
        flat = r"regexp_replace(%s, '\s+', ' ', 'g')"
        if obj.kind == 'function':
            body = ("coalesce((SELECT string_agg(" + (flat % 'pg_get_functiondef(p.oid)')
                    + ", ' | ' ORDER BY p.oid) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace "
                    + f"WHERE n.nspname = 'public' AND p.proname = '{obj.name}'), '')")
        elif obj.kind == 'view':
            body = ("coalesce((SELECT " + (flat % 'pg_get_viewdef(c.oid)')
                    + f" FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relname = '{obj.name}'), '')")
        elif obj.kind == 'trigger':
            body = ("coalesce((SELECT string_agg(" + (flat % 'pg_get_triggerdef(t.oid)')
                    + ", ' | ' ORDER BY t.oid) FROM pg_trigger t "
                    + f"WHERE t.tgname = '{obj.name}' AND NOT t.tgisinternal), '')")
        elif obj.kind == 'table':
            body = f"(SELECT coalesce(to_regclass('public.{obj.name}')::text, ''))"
        elif obj.kind == 'sequence':
            body = f"(SELECT coalesce(to_regclass('public.{obj.name}')::text, ''))"
        elif obj.kind == 'index':
            body = f"(SELECT coalesce(to_regclass('public.{obj.name}')::text, ''))"
        elif obj.kind == 'type':
            body = f"(SELECT coalesce(to_regtype('public.{obj.name}')::text, ''))"
        elif obj.kind == 'policy':
            body = ("coalesce((SELECT string_agg(polname, ' | ') FROM pg_policy "
                    + f"WHERE polname = '{obj.name}'), '')")
        elif obj.kind == 'cron':
            body = ("coalesce((SELECT string_agg(jobname, ' | ') FROM cron.job "
                    + f"WHERE jobname = '{obj.name}'), '')")
        else:
            raise ValueError(f'{obj.kind} is not a kind this check asserts')
        return self._q('SELECT ' + body + ';')


    def acl(self, item):
        """Does this grantee hold this privilege on this object right now?

        Read from aclexplode rather than has_*_privilege, which answers true through PUBLIC and
        through role membership: the question here is whether THIS grant is in place, not whether
        the grantee could exercise the privilege by some other route.
        """
        grantee = item['grantee']
        who = ("CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END")
        if item['kind'] in ('table', 'sequence'):
            default = 's' if item['kind'] == 'sequence' else 'r'
            sql = ("SELECT count(*) FROM pg_class c, aclexplode(coalesce(c.relacl, "
                   f"acldefault('{default}', c.relowner))) a "
                   f"WHERE c.oid = 'public.{item['name']}'::regclass "
                   f"AND a.privilege_type = '{item['priv']}' AND {who} = '{grantee}'")
        elif item['kind'] == 'schema':
            sql = ("SELECT count(*) FROM pg_namespace n, aclexplode(coalesce(n.nspacl, "
                   "acldefault('n', n.nspowner))) a "
                   f"WHERE n.nspname = '{item['name']}' "
                   f"AND a.privilege_type = '{item['priv']}' AND {who} = '{grantee}'")
        else:
            sql = ("SELECT count(*) FROM pg_proc p, aclexplode(coalesce(p.proacl, "
                   "acldefault('f', p.proowner))) a "
                   f"WHERE p.proname = '{item['name']}' "
                   f"AND a.privilege_type = '{item['priv']}' AND {who} = '{grantee}'")
        return self._q(sql) not in ('', '0')


class Runner:
    """scripts/run_rollback.sh, and the two ways it can fail."""

    def __init__(self, db_url, run=subprocess.run):
        self.db_url = db_url
        self._run = run

    def __call__(self, path):
        import os
        env = dict(os.environ, ROLLBACK_DB_URL=self.db_url)
        out = self._run(['bash', str(RUN_ROLLBACK), str(path)],
                        capture_output=True, text=True, env=env)
        text = (out.stdout or '') + (out.stderr or '')
        if out.returncode != 0:
            return False, text, f'the rollback exited {out.returncode}'
        # run_rollback.sh fails an ERROR line itself; this is the second pair of eyes, so a
        # change to that script cannot quietly make this step completion-only.
        bad = [l for l in text.splitlines() if l.startswith('ERROR:')]
        if bad:
            return False, text, f'the rollback printed {len(bad)} ERROR line(s): {bad[0][:200]}'
        return True, text, ''


# --- the check ------------------------------------------------------------------

def exemptions(stem):
    """Objects this migration's rollback may leave, from the register the static check uses."""
    try:
        sys.path.insert(0, str(ROOT / 'tool'))
        import check_rollback_coverage as cov
    except Exception:
        return {}, ''
    entry = cov.BASELINE.get(stem)
    if not entry:
        return {}, ''
    kind, reason, keys = entry
    return {k: kind for k in keys}, reason


def check(paths, db, runner, out=print):
    """Run each migration's rollback and assert it restored what it claims.

    Returns a list of problems; empty means every assertion held. `db` and `runner` are
    injected so the self-test drives the whole decision path without a database.
    """
    problems = []
    created_all, replaced_before, replaced_after = {}, {}, {}
    acl_all, execution_only = {}, []
    failed = {}
    exempt_all, exempt_notes = {}, []
    order = []

    for p in paths:
        path = Path(p)
        stem = path.stem
        rb = ROLLBACK_DIR / f'{stem}_rollback.sql'
        if not rb.exists():
            problems.append(f'{stem}: no rollback file at {rb.relative_to(ROOT)}')
            continue
        text = path.read_text(encoding='utf-8')
        created, replaced = plan(text)
        acls = plan_acls(text)
        exempt, reason = exemptions(stem)
        for key in list(created) + list(replaced):
            if key in exempt:
                created.pop(key, None)
                replaced.pop(key, None)
                exempt_all[key] = stem
                exempt_notes.append(f'{stem} {key} ({exempt[key]})')
        order.append((stem, rb))
        if not created and not replaced and not acls:
            # A migration that creates nothing, replaces nothing and grants nothing has no
            # restoration this check can see. Saying so is the whole point: 139 of 558 migrations
            # in the tree are that shape, and a green line over one of them is a green line over
            # nothing.
            execution_only.append(stem)
        for i, item in enumerate(acls):
            acl_all[f'{stem}\t{i}'] = (stem, item)
        for key, obj in created.items():
            created_all[f'{stem}\t{key}'] = (stem, obj)
        for key, obj in replaced.items():
            try:
                replaced_before[f'{stem}\t{key}'] = db.definition(obj)
            except RuntimeError as err:
                problems.append(f'{stem}: could not read {obj.key} before the rollback: {err}')
                continue
            replaced_after[f'{stem}\t{key}'] = (stem, obj)

    # Rollbacks run newest first: a rollback reads the state its own migration left, and
    # an older migration's rollback expects the newer ones gone.
    for stem, rb in reversed(order):
        ok, text, why = runner(rb)
        if not ok:
            problems.append(f'{stem}: {why}')
            failed[stem] = why
            if text:
                out(text.rstrip())
            continue
        out(f'RESTORES {stem}: {rb.name} ran clean')

    for key, (stem, obj) in created_all.items():
        if stem in failed:
            continue
        try:
            still = db.definition(obj)
        except RuntimeError as err:
            problems.append(f'{stem}: could not read {obj.key} after the rollback: {err}')
            continue
        if still:
            problems.append(f'{stem}: the rollback left {obj.key} in place ({still[:200]})')

    for key, (stem, obj) in replaced_after.items():
        if stem in failed:
            continue
        before = replaced_before.get(key, '')
        try:
            after = db.definition(obj)
        except RuntimeError as err:
            problems.append(f'{stem}: could not read {key} after the rollback: {err}')
            continue
        if not after:
            problems.append(f'{stem}: the rollback removed {obj.key}, which it only replaces')
        elif after == before:
            problems.append(
                f'{stem}: the rollback left {obj.key} exactly as the migration installed it, so '
                f'nothing it replaced is back')

    for key, (stem, item) in acl_all.items():
        if stem in failed:
            continue
        try:
            held = db.acl(item)
        except (RuntimeError, AttributeError) as err:
            problems.append(f'{stem}: could not read the ACL of {item["kind"]}:{item["name"]} '
                            f'for {item["grantee"]}: {err}')
            continue
        # The migration granted it, so the rollback must have taken it away; the migration revoked
        # it, so the rollback must have put it back.
        wanted = item['action'] == 'revoke'
        if held != wanted:
            problems.append(
                f'{stem}: after the rollback {item["grantee"]} {"still holds" if held else "does not hold"} '
                f'{item["priv"]} on {item["kind"]}:{item["name"]}, and the migration '
                f'{item["action"]}d it')

    out(f'asserted: {len(created_all)} created object(s) absent, '
        f'{len(replaced_after)} replaced object(s) changed, '
        f'{len(acl_all)} ACL assertion(s) across {len({v[0] for v in acl_all.values()})} migration(s)')
    for stem in execution_only:
        out(f'EXECUTION ONLY: {stem} creates nothing, replaces nothing and grants nothing this '
            f'check can see, so the only thing asserted about it is that its rollback ran')
    for stem, why in failed.items():
        out(f'NOT ASSERTED: {stem}, whose rollback failed ({why}) - nothing about it is claimed')
    out('NOT ASSERTED: columns and constraints (the static coverage check does not compare them '
        'either); column-level privileges, GRANT ... ON ALL TABLES IN SCHEMA, and default '
        'privileges; data; DDL inside a DO block or dynamic SQL, which the parser cannot see')
    for note in exempt_notes:
        out(f'EXEMPT (recorded gap in check_rollback_coverage.BASELINE): {note}')
    return problems


# --- self-test ------------------------------------------------------------------

def self_test():
    """The decision path, without a database: every case names what it would catch."""
    import tempfile

    failures = 0
    cases = 0

    def report(name, ok, detail=''):
        nonlocal failures, cases
        cases += 1
        if ok:
            print(f'  self-test ok: {name}')
        else:
            failures += 1
            print(f'  SELF-TEST FAIL {name}: {detail}')

    class FakeDb:
        """Before the rollback runs it answers `defs`; afterwards, `after`.

        The distinction is the whole check: the same read has to give a different answer
        on the two sides, and a fake that cannot change would pass any rollback at all.
        """

        def __init__(self, defs, after=None, acls=None):
            self.defs = defs
            self.after = after
            self.acls = acls or {}
            self.reads = []

        def flip(self):
            if self.after is not None:
                self.defs = self.after

        def definition(self, obj):
            self.reads.append(obj.key)
            return self.defs.get(obj.key, '')

        def acl(self, item):
            self.reads.append(f"acl:{item['kind']}:{item['name']}:{item['priv']}:{item['grantee']}")
            return self.acls.get(item['name'], False)

    def fake_runner(result=(True, 'run_rollback: ran 1 file', ''), db=None):
        calls = []

        def run(path):
            calls.append(path)
            if db is not None:
                db.flip()
            return result
        run.calls = calls
        return run

    def fixture(sql, stem='9999_selftest'):
        tmp = Path(tempfile.mkdtemp())
        mig = tmp / f'{stem}.sql'
        mig.write_text(sql, encoding='utf-8')
        rb = ROLLBACK_DIR / f'{stem}_rollback.sql'
        rb.write_text('-- fixture\n', encoding='utf-8')
        return mig, rb

    def cleanup(rb):
        try:
            rb.unlink()
        except FileNotFoundError:
            pass

    # Parsing: the four kinds the coverage check compares, plus a replaced function.
    created, replaced = plan("""
        CREATE TABLE public.t1 (id int);
        CREATE OR REPLACE FUNCTION public.f1() RETURNS int LANGUAGE sql AS 'SELECT 1';
        CREATE TRIGGER trg1 AFTER INSERT ON public.t1 FOR EACH ROW EXECUTE FUNCTION public.f1();
        CREATE VIEW public.v1 AS SELECT 1;
        SELECT cron.schedule('job1', '* * * * *', 'SELECT 1');
    """)
    report('the parse finds every created kind and the replaced function',
           set(created) == {'table:t1', 'trigger:trg1', 'view:v1', 'cron:job1'}
           and set(replaced) == {'function:f1'}, f'{sorted(created)} / {sorted(replaced)}')

    # A rollback that removed everything it created, and changed the function it replaced.
    sql = "CREATE TABLE public.t1 (id int); CREATE OR REPLACE FUNCTION public.f1() RETURNS int LANGUAGE sql AS 'SELECT 1';"
    mig, rb = fixture(sql)
    # The rollback puts back the definition the migration replaced: present, different.
    db = FakeDb({'function:f1': 'CREATE OR REPLACE FUNCTION public.f1() RETURNS int AS SELECT 2'},
                after={'function:f1': 'CREATE OR REPLACE FUNCTION public.f1() RETURNS int AS SELECT 0'})
    problems = check([mig], db, fake_runner(db=db))
    report('a rollback that restores everything passes', problems == [], problems)
    cleanup(rb)

    # A created table the rollback left behind.
    mig, rb = fixture(sql)
    db = FakeDb({'table:t1': 't1', 'function:f1': 'x'},
                after={'table:t1': 't1', 'function:f1': 'y'})
    problems = check([mig], db, fake_runner(db=db))
    report('a created table left in place fails, and is named',
           len(problems) == 1 and 'table:t1' in problems[0], problems)
    cleanup(rb)

    # A replaced function the rollback did not touch: the 1432 shape, one layer down.
    mig, rb = fixture(sql)
    same = 'CREATE OR REPLACE FUNCTION public.f1() RETURNS int AS SELECT 1'
    db = FakeDb({'function:f1': same}, after={'function:f1': same})
    problems = check([mig], db, fake_runner(db=db))
    report('a replaced function left as the migration installed it fails',
           len(problems) == 1 and 'function:f1' in problems[0] and 'nothing it replaced is back' in problems[0],
           problems)
    cleanup(rb)

    # A replaced function the rollback dropped outright.
    mig, rb = fixture(sql)
    db = FakeDb({'function:f1': 'x'}, after={})
    problems = check([mig], db, fake_runner(db=db))
    report('a replaced function the rollback dropped fails',
           len(problems) == 1 and 'removed' in problems[0], problems)
    cleanup(rb)

    # The rollback itself failing, and the ERROR line with a zero exit.
    mig, rb = fixture(sql)
    problems = check([mig], FakeDb({'function:f1': 'x'}), fake_runner((False, '', 'the rollback exited 2')))
    report('a rollback that exits nonzero fails', len(problems) == 1 and 'exited 2' in problems[0], problems)
    cleanup(rb)
    mig, rb = fixture(sql)
    problems = check([mig], FakeDb({'function:f1': 'x'}),
                     fake_runner((False, 'ERROR: boom', 'the rollback printed 1 ERROR line(s)')))
    report('a rollback that prints ERROR fails even at exit 0',
           len(problems) == 1 and 'ERROR' in problems[0], problems)
    cleanup(rb)

    # A migration with no rollback file at all.
    tmp = Path(tempfile.mkdtemp())
    mig = tmp / '9998_norollback.sql'
    mig.write_text(sql, encoding='utf-8')
    problems = check([mig], FakeDb({}), fake_runner())
    report('a migration with no rollback file fails',
           len(problems) == 1 and 'no rollback file' in problems[0], problems)

    # A recorded deliberate gap is exempt, and the run says which register excused it.
    created, _ = plan("CREATE TABLE public.merchant_wallet_changes (id int);")
    exempt, reason = exemptions('533_merchant_commission_wallet')
    report('the register the static check uses is readable here',
           'table:merchant_wallet_changes' in exempt and 'money history' in reason,
           f'{sorted(exempt)[:3]} / {reason[:60]}')

    # Rollbacks run newest first.
    seen = []
    migs = []
    for stem in ('9991_a', '9992_b'):
        mig, rb = fixture(sql, stem=stem)
        migs.append(mig)
    def order_runner(path):
        seen.append(path.name)
        return True, '', ''
    check(migs, FakeDb({}), order_runner)
    report('rollbacks run newest first', seen == ['9992_b_rollback.sql', '9991_a_rollback.sql'], seen)
    for stem in ('9991_a', '9992_b'):
        cleanup(ROLLBACK_DIR / f'{stem}_rollback.sql')

    # An enum creates an object, and pglast names the field typeName: getting it wrong was a
    # traceback on 000_baseline.sql, not a missing assertion.
    created, _ = plan("CREATE TYPE public.mood AS ENUM ('a', 'b');")
    report('an enum is planned as a created type', set(created) == {'type:mood'}, sorted(created))

    # A grant-only migration: nothing created, but the ACL is an assertion.
    grant_sql = "GRANT SELECT ON TABLE public.t TO alice;"
    mig, rb = fixture(grant_sql)
    acls = plan_acls(grant_sql)
    report('a grant is planned as an ACL assertion',
           acls == [{'action': 'grant', 'kind': 'table', 'name': 't', 'priv': 'SELECT',
                     'grantee': 'alice'}], acls)
    db = FakeDb({}, acls={'t': False})
    lines = []
    problems = check([mig], db, fake_runner(db=db), out=lines.append)
    report('a grant the rollback removed passes, and is counted',
           problems == [] and any('1 ACL assertion' in l for l in lines), problems or lines)
    cleanup(rb)

    # The same grant left in place.
    mig, rb = fixture(grant_sql)
    db = FakeDb({}, acls={'t': True})
    problems = check([mig], db, fake_runner(db=db), out=lambda _l: None)
    report('a grant the rollback left in place fails, and names the grantee',
           len(problems) == 1 and 'alice' in problems[0] and 'SELECT' in problems[0], problems)
    cleanup(rb)

    # A revoke-only migration: the rollback must put the privilege back.
    revoke_sql = "REVOKE SELECT ON TABLE public.t FROM alice;"
    mig, rb = fixture(revoke_sql)
    db = FakeDb({}, acls={'t': True})
    problems = check([mig], db, fake_runner(db=db), out=lambda _l: None)
    report('a revoke the rollback restored passes', problems == [], problems)
    cleanup(rb)
    mig, rb = fixture(revoke_sql)
    db = FakeDb({}, acls={'t': False})
    problems = check([mig], db, fake_runner(db=db), out=lambda _l: None)
    report('a revoke the rollback did not restore fails', len(problems) == 1, problems)
    cleanup(rb)

    # A migration with nothing this check can see says so, in its own line.
    mig, rb = fixture("-- a comment, and nothing else\n")
    lines = []
    problems = check([mig], FakeDb({}), fake_runner(), out=lines.append)
    report('an execution-only migration is named as such and not counted as asserted',
           problems == [] and any(l.startswith('EXECUTION ONLY: 9999_selftest') for l in lines),
           lines)
    cleanup(rb)

    total = cases
    print(f'check_rollback_restores self-test: {total - failures} of {total} cases behaved as intended')
    return failures


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--db-url', help='a disposable database the migration chain is applied to')
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('migrations', nargs='*')
    args = ap.parse_args(argv[1:])
    if args.self_test:
        return 1 if self_test() else 0
    if not args.db_url:
        print('--db-url is required: this check runs rollbacks, and there is no default '
              'database to run them against', file=sys.stderr)
        return 2
    if not args.migrations:
        print('no migration files given: the caller passes the ones the diff touches, and '
              'an empty list here would assert nothing while reading as a pass', file=sys.stderr)
        return 2
    problems = check(args.migrations, Db(args.db_url), Runner(args.db_url))
    for p in problems:
        print(f'::error::{p}')
    if problems:
        print(f'rollback restore check: {len(problems)} problem(s)')
        return 1
    print('rollback restore check: every touched migration restored what it claimed, and every '
          'EXECUTION ONLY line above names a migration nothing was asserted about')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
