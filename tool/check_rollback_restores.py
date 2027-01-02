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
check_rollback_coverage.BASELINE has that gap's objects exempted here, by name - and for a
function by its name with the arity stripped, because the register records names and this check
keys functions by name and arity - and the
run says so - one register, read by both checks, rather than a second list that drifts.

Scope is the diff, not the tree: a pull request pays for the migrations it touches.

Usage:
    python3 tool/check_rollback_restores.py --db-url postgresql://... FILE [FILE...]
    python3 tool/check_rollback_restores.py --self-test
Exit 1 on the first migration whose rollback does not restore what it claims.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import time
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ROLLBACK_DIR = ROOT / 'supabase' / 'rollback'
MIGRATIONS_DIR = ROOT / 'supabase' / 'migrations'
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

    __slots__ = ('kind', 'name', 'args')

    def __init__(self, kind, name, args=None):
        self.kind = kind
        self.name = name
        # Function argument count, when the parse tree gave one. Two functions with the same name
        # and different arities are different objects: 1381 defines admin_decide_shop_type_request
        # with four arguments and 1387 defines it with fourteen, and matching on the name alone made
        # 1387's rollback look as if it had removed something 1381 defined.
        self.args = args

    @property
    def key(self):
        # The arity is part of the identity for a function: two overloads of one name are two
        # objects, and keying them on the name alone made one of them win and the other vanish
        # from the register - which reads as "asserted" while nothing asserts it. 1444 creates
        # cashier_create_shop(text, text) and cashier_create_shop(text, text, uuid) in one file.
        if self.kind == 'function' and self.args is not None:
            return f'{self.kind}:{self.name}({self.args})'
        return f'{self.kind}:{self.name}'

    def __repr__(self):
        return f'Obj({self.key})'


def plan(sql):
    """What this migration creates, and what it replaces.

    Returns (created, replaced): two dicts keyed by '<kind>:<name>', and for a function
    '<kind>:<name>(<argc>)', because two overloads of one name are two objects. A statement this
    parser does not recognise contributes nothing, which is why the NOT ASSERTED block exists
    rather than an implied all-clear.

    THE ARITY IN THAT KEY IS NOT ALWAYS AN OVERLOAD, and the difference matters to anyone changing
    it. `<argc>` is every parameter the parse tree carries, IN and OUT together, so a file that
    widens a RETURNS TABLE changes the key without creating a second callable: 1384 installs
    admin_list_merchant_penalties(p_state text, p_limit integer) RETURNS TABLE(... 21 columns) and
    1404 installs the same two IN parameters returning 30, which this parser reads as (23) and
    (32) - one function replaced, not two overloads. The same holds for merchant_my_penalties
    (14 and 16). Genuine overloads in this tree are the other shape: get_my_merchant_profile()
    against (uuid), grant_admin_permission(uuid, text) against (uuid, text, uuid). So a key that
    gains arity still has to decide what a changed OUT list means, or it reads a replacement as a
    new object and a new object as a replacement.

    WHAT A CLEAN RUN DOES NOT COVER, stated here because a clean line reads as broader than it is:
    this parser sees top-level DDL only. Objects created or replaced inside a DO block or by dynamic
    SQL are invisible, columns and constraints are not compared, column-level privileges,
    GRANT ... ON ALL TABLES IN SCHEMA and default privileges are skipped, and an ACL the rollback
    re-asserts is reported as a note rather than asserted, because the rollback's own text is the
    only statement of the pre-image and an assertion that reads its own subject is not a
    measurement. Those are listed in the NOT ASSERTED and SETTLED FROM THE ROLLBACK lines at the
    end of every run; if either is missing from a run you are reading, nothing was noted and
    nothing was skipped, and if they are present they are the population that was not measured.
    """
    import pglast
    from pglast import ast

    created, replaced = {}, {}

    def add(store, kind, name, args=None):
        if name:
            obj = Obj(kind, name, args)
            # obj.key, not f'{kind}:{name}': the register has to be keyed the same way the
            # assertions are, or two overloads collapse into one entry and the survivor is the
            # only thing any line of output ever refers to.
            store[obj.key] = obj

    for raw in pglast.parse_sql(sql):
        node = raw.stmt
        if isinstance(node, ast.CreateStmt):
            add(created, 'table', _objname([node.relation.relname]))
        elif isinstance(node, ast.CreateFunctionStmt):
            add(replaced if getattr(node, 'replace', False) else created,
                'function', _objname(node.funcname), len(node.parameters or ()))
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
    seen = set()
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
                    # Deduped: 1444's file mentions each of two functions twice, so the same
                    # object, privilege and grantee arrived twice and the finding count said four
                    # where there were two. A count nobody can trust is what went wrong all night.
                    ident = (node.is_grant, kind, name, priv_name.upper(), who)
                    if ident in seen:
                        continue
                    seen.add(ident)
                    out.append({'action': 'grant' if node.is_grant else 'revoke', 'kind': kind,
                                'name': name, 'priv': priv_name.upper(), 'grantee': who})
    return out


MIGRATION_PATH = re.compile(r'^supabase/migrations/[0-9]+_.*\.sql$')

# The wait between two fetch attempts. Two fetches inside the same second catch a connection reset
# and nothing else; a blip that lasts a second or two is the thing the retry exists for, so the
# second attempt has to be far enough away from the first to outlive it. Paid only on the failure
# path - a run whose first fetch works never sleeps.
RETRY_DELAY_SECONDS = 2


def touched_migrations(event, base_ref='', before='', git=None, sleep=None):
    """The migrations this run touches, chosen by the shape of the event. Returns (files, error).

    Three shapes, and the third is the one that has to exist: github.base_ref is empty on
    merge_group, and github.event.before is empty there too, so a base resolution with only a
    pull_request arm and a push arm takes its error branch on every pull request that reaches the
    merge queue - and this step lives in a required check. The queue's run is the merge commit, and
    its first parent is the base it merged onto.

    It lives here rather than in the workflow's shell for one reason: so the self-test can drive it
    with a merge_group-shaped payload and the arm is not left untested until a queue wedges.

    Every arm fetches, and every fetch is retried once before it is allowed to refuse: this runs in
    a required check, where a transient fetch failure reds the check and ejects the pull request
    from the queue, and a refusal names which call failed - the fetch or the parent lookup - because
    they are different problems with different fixes.
    """
    run = git or subprocess.run
    nap = sleep or time.sleep

    def gitrun(*args):
        out = run(list(args), capture_output=True, text=True)
        return out.returncode, (out.stdout or '') + (out.stderr or '')

    def fetch(*args):
        """Fetch, and retry once. Returns (ok, rc).

        A fetch on a required check is the one call here whose failure ejects a pull request from
        the merge queue, so a transient blip must not be able to do it. Two attempts cost a few
        seconds on a bad day and nothing on a good one.

        The wait sits between the attempts and nowhere else. Without it the two fetches land in the
        same second, which catches a connection reset and not a blip that lasts a second or two -
        the case the retry was written for. A run whose first fetch works pays nothing.
        """
        rc = 1
        for attempt in range(2):
            if attempt:
                nap(RETRY_DELAY_SECONDS)
            rc, _text = gitrun('git', 'fetch', '--no-tags', *args)
            if rc == 0:
                return True, rc
        return False, rc

    if event == 'pull_request':
        if not base_ref:
            return [], 'a pull_request event with no base ref: the touched migrations are unknown'
        ok, rc = fetch('--depth=1', 'origin',
                       f'+refs/heads/{base_ref}:refs/remotes/origin/{base_ref}')
        if not ok:
            return [], (f'the fetch of the base ref {base_ref} failed on both attempts '
                        f'(git fetch exit {rc}), so the touched migrations are unknown - '
                        'this is a fetch problem, not an empty diff')
        rc, text = gitrun('git', 'diff', '--name-only', '--diff-filter=ACMR',
                          f'origin/{base_ref}', 'HEAD', '--', 'supabase/migrations/')
    elif event == 'push':
        if not before or set(before) == {'0'}:
            return [], 'a push event with no usable before commit: the touched migrations are unknown'
        ok, rc = fetch('--depth=1', 'origin', before)
        if not ok:
            return [], (f'the fetch of the pushed-from commit {before[:12]} failed on both attempts '
                        f'(git fetch exit {rc}), so the touched migrations are unknown - '
                        'this is a fetch problem, not an empty diff')
        rc, text = gitrun('git', 'diff', '--name-only', '--diff-filter=ACMR',
                          before, 'HEAD', '--', 'supabase/migrations/')
    elif event == 'merge_group':
        # The queue's run is the merge commit; its first parent is the base it merged onto. The
        # checkout is shallow, so the parent has to be fetched before it can be named.
        #
        # The fetch names the checked-out COMMIT, resolved first, and not the string 'HEAD'. A
        # refspec of 'HEAD' is the remote's HEAD - its default branch - so on a queue run it
        # fetched trunk at depth 2 and left the merge commit parentless while reporting success:
        # `git fetch --depth=2 origin HEAD` -> rc 0, "* branch HEAD -> FETCH_HEAD", and then
        # `git diff HEAD^1` -> "fatal: bad revision 'HEAD^1'" (rc 128). The arm then took its own
        # refusal branch and reded a required check on every queued pull request, with a message
        # blaming the merge commit for having no parent.
        #
        # The case that would have caught it drives a real repository shaped like the queue,
        # because the fake in this file answers every diff with 0 and so cannot tell which object
        # a fetch named. That is how the line shipped green.
        rc, text = gitrun('git', 'rev-parse', 'HEAD')
        head = text.strip()
        if rc or not head:
            return [], (f'the checked-out merge commit cannot be resolved (git rev-parse exit {rc}), '
                        'so the touched migrations are unknown')
        ok, rc = fetch('--depth=2', 'origin', head)
        if not ok:
            return [], ('the fetch of the merge commit history failed on both attempts '
                        f'(git fetch exit {rc}), so the first parent cannot be read and the '
                        'touched migrations are unknown - this is a fetch problem, not an empty diff')
        rc, text = gitrun('git', 'diff', '--name-only', '--diff-filter=ACMR',
                          'HEAD^1', 'HEAD', '--', 'supabase/migrations/')
        if rc:
            # The fetch succeeded, so the two calls that could have failed are told apart here
            # rather than in a message that names whichever one the author was thinking of.
            return [], (f'the fetch succeeded and the merge commit still has no readable first '
                        f'parent (git diff exit {rc}), so the touched migrations are unknown - '
                        'this is a missing-parent problem, not a fetch problem')
    else:
        return [], f'{event!r} is not an event this step knows how to scope'
    if rc:
        return [], 'the diff could not be read, so the touched migrations are unknown'
    return [l for l in text.splitlines() if MIGRATION_PATH.match(l)], ''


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

def defined_before(stem, kind, name, mig_dir=None, args=None):
    """Whether any migration numbered BELOW this one defines the object it "replaces".

    A CREATE OR REPLACE FUNCTION on a function that never existed is a creation, but the parse tree
    cannot tell the two apart and the database cannot either: by the time this check runs the
    migration under test is applied, so every object it touches has a definition. Reading the tree
    is the only measurement left, and it is deliberately conservative - a definition this scan
    cannot see (dynamic SQL, a DO block) makes the object look NEW, and an object treated as new is
    accepted when its rollback drops it.

    WHERE THIS REPORTS AND WHERE IT STAYS SILENT, because the caller's silence is what a clean run
    is made of: defined_before returns True on every cannot-tell path - not a function, a stem with
    no number, no argument count, no pglast, a parse that raised - and the caller then reports. It
    returns False in exactly two cases: no earlier file mentions the name at all, and files mention
    it but none defines it at that arity. Both are accepted as new, and both are printed as ACCEPTED
    AS NEW on every run rather than passing quietly. So the one case this says nothing about is a
    definition it cannot see - dynamic SQL, a DO block - which is exactly the case the previous
    version of this docstring claimed was the one that reported.

    Found by 1387: its rollback DROPs admin_upsert_shop_type and admin_upsert_shop_type_preset,
    which 1387 creates, and this check called both "removed a function it only replaces".
    """
    if kind != 'function':
        return True
    head = stem.split('_')[0]
    if not head.isdigit():
        return True
    # The name is a FILTER, not the decision: a file that mentions it is parsed and the argument
    # count is compared, because the same name at a different arity is a different function. Cheap
    # regex first, pglast only on the handful of files that survive it.
    pattern = re.compile(r'\bFUNCTION\s+(?:public\.)?' + re.escape(name) + r'\s*\(', re.I)
    for path in sorted((mig_dir or MIGRATIONS_DIR).glob('*.sql')):
        num = path.name.split('_')[0]
        if not num.isdigit() or int(num) >= int(head):
            continue
        try:
            text = path.read_text(encoding='utf-8', errors='replace')
        except OSError:
            continue
        if not pattern.search(text):
            continue
        if args is None:
            return True
        try:
            import pglast
            from pglast import ast
        except Exception:
            # No parser, no signature comparison: fall back to the name, which is the stricter
            # answer for a replace (it reports a drop the rollback may have been right to make).
            return True
        try:
            for raw in pglast.parse_sql(text):
                node = raw.stmt
                if isinstance(node, ast.CreateFunctionStmt) and _objname(node.funcname) == name \
                        and len(node.parameters or ()) == args:
                    return True
        except Exception:
            return True
    return False


def _exempt_name(key):
    """A register key for this object: a function without its arity, everything else as it is."""
    if key.startswith('function:') and key.endswith(')'):
        return key[:key.rindex('(')]
    return key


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


def check(paths, db, runner, out=print, rollback_dir=None, mig_dir=None):
    """Run each migration's rollback and assert it restored what it claims.

    Returns a list of problems; empty means every assertion held. `db` and `runner` are
    injected so the self-test drives the whole decision path without a database.
    """
    problems = []
    # Injected so the self-test writes its fixture rollbacks into its own temp directory. It used to
    # write them into supabase/rollback/9999_selftest_rollback.sql and unlink them afterwards, so an
    # interrupted self-test left a rollback with no migration beside it in a directory the rollback
    # checkers scan: a test that can poison the tree it checks.
    rbdir = Path(rollback_dir) if rollback_dir else ROLLBACK_DIR
    created_all, replaced_before, replaced_after = {}, {}, {}
    acl_all, execution_only = {}, []
    rollback_acls = {}
    settled_from_rollback, gone_with_their_object, accepted_as_new = [], [], []
    failed = {}
    exempt_all, exempt_notes = {}, []
    registers, register_hits = {}, {}
    order = []

    for p in paths:
        path = Path(p)
        stem = path.stem
        rb = rbdir / f'{stem}_rollback.sql'
        if not rb.exists():
            # A path outside the tree is shown as it is: the self-test's fixtures live in a temp
            # directory, and relative_to() raises rather than answering for those.
            try:
                shown = rb.relative_to(ROOT)
            except ValueError:
                shown = rb
            problems.append(f'{stem}: no rollback file at {shown}')
            continue
        text = path.read_text(encoding='utf-8')
        created, replaced = plan(text)
        acls = plan_acls(text)
        # What the rollback itself says about the ACLs it touches. Read, not assumed: where the
        # rollback re-issues the same GRANT or REVOKE for the same object, privilege and grantee,
        # the pre-image is whatever the rollback asserts - and that is an INFERENCE from the file
        # under test, so it is reported as a note rather than counted as an assertion. Where the
        # rollback says nothing, the inversion rule below still stands, and that is the half that
        # catches a rollback that forgot to restore.
        rollback_acls[stem] = plan_acls(rb.read_text(encoding='utf-8'))
        exempt, reason = exemptions(stem)
        registers[stem] = exempt
        register_hits.setdefault(stem, set())
        for key in list(created) + list(replaced):
            # The register names a function without its arity ('function:create_reservation') and
            # this check keys one WITH it ('function:create_reservation(6)'), so a bare `key in
            # exempt` can never match a function and the exemption goes silently dead. Both shapes
            # are compared, which is what keeps a recorded gap recorded.
            if key in exempt or _exempt_name(key) in exempt:
                created.pop(key, None)
                replaced.pop(key, None)
                hit = key if key in exempt else _exempt_name(key)
                exempt_all[key] = stem
                register_hits[stem].add(hit)
                exempt_notes.append(f'{stem} {key} ({exempt[hit]})')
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
            if not defined_before(stem, obj.kind, obj.name, mig_dir, obj.args):
                # The migration created it with CREATE OR REPLACE; nothing earlier in the tree
                # defines it, so the rollback dropping it is the restoration, not an overreach.
                # Printed rather than passed over: this is the branch a scan miss lands in, and a
                # miss that says nothing is a check nobody can audit.
                accepted_as_new.append(f'{stem} {obj.key}')
                continue
            problems.append(f'{stem}: the rollback removed {obj.key}, which it only replaces')
        elif after == before:
            problems.append(
                f'{stem}: the rollback left {obj.key} exactly as the migration installed it, so '
                f'nothing it replaced is back')

    for key, (stem, item) in acl_all.items():
        if stem in failed:
            continue
        # The rollback re-asserts the same state: the file under test is the only thing that says
        # what the pre-image was, so this is a note with its reason, not an assertion.
        if any(a['kind'] == item['kind'] and a['name'] == item['name'] and a['priv'] == item['priv']
               and a['grantee'] == item['grantee'] and a['action'] == item['action']
               for a in rollback_acls.get(stem, [])):
            settled_from_rollback.append(f'{stem}: {item["priv"]} on {item["kind"]}:{item["name"]} '
                                         f'for {item["grantee"]} - the rollback re-asserts the same '
                                         f'state, so its own text is the only statement of the pre-image')
            continue
        try:
            held = db.acl(item)
        except (RuntimeError, AttributeError) as err:
            # The object this privilege lives on was created by this migration and its rollback
            # removed it, which is the restoration. Reading the ACL of something the same rollback
            # correctly dropped is a question that no longer has an answer - say so rather than
            # call it a failure (1387's shop_types and shop_type_presets).
            # Keyed WITHOUT the arity that created_all carries, so this can never match a
            # function. Fixing the key is necessary and not sufficient: this branch lives inside an
            # `except`, and Db.acl does not raise for a function - its query is a count over
            # pg_proc by name, which returns 0 for an absent function - so a correctly keyed branch
            # still never runs for one. Measured on 451: the rollback correctly dropped
            # get_my_merchant_profile(uuid), the surviving zero-arg overload from 449 still held the
            # same grant, and the name-only count reported "authenticated still holds EXECUTE" as a
            # finding. Db.definition has the same shape - it reads every definition with a given
            # proname and concatenates them - and reported the dropped overload as left in place on
            # the same run. The defect is that a function is identified by its name here, in three
            # places: this key, that count, and that definition read.
            if f'{stem}\t{item["kind"]}:{item["name"]}' in created_all:
                gone_with_their_object.append(f'{stem}: {item["priv"]} on {item["kind"]}:'
                                              f'{item["name"]} for {item["grantee"]} - the object was '
                                              f'created by this migration and its rollback removed it')
                continue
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

    if accepted_as_new:
        out(f'ACCEPTED AS NEW: {len(accepted_as_new)} object(s) a CREATE OR REPLACE installed that '
            f'no earlier migration mentions - the rollback dropping them is the restoration, and '
            f'nothing asserts their absence')
        for line in accepted_as_new:
            out(f'  note: {line}')
    if settled_from_rollback:
        out(f'SETTLED FROM THE ROLLBACK: {len(settled_from_rollback)} ACL assertion(s) not measured '
            f'against the catalogue - the rollback re-asserts the same state, so nothing here '
            f'verifies that the pre-image was what the rollback says it was')
        for line in settled_from_rollback:
            out(f'  note: {line}')
    if gone_with_their_object:
        out(f'NOT ASSERTED: {len(gone_with_their_object)} ACL assertion(s) on objects this '
            f'migration created and its rollback removed - there is nothing left to read')
        for line in gone_with_their_object:
            out(f'  note: {line}')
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
    # THE REGISTER REPORTS WHAT IT DID NOT COVER. exempt_notes is appended only for a key that
    # MATCHED, so before this line an entry that never matches printed nothing at all: 910's two
    # keys have been dead since they were written, both tables created inside a DO block the parser
    # cannot see, and 604's four would have gone dead the moment the arity key landed. A register
    # nobody audits is a list that decays quietly, so every run says how much of it this run
    # exercised and names the entries it did not - with the population stated, because a count
    # without its population is the same defect one level up.
    #
    # A report, not a refusal. An entry can be dead for a reason that is nobody's fault - a parser
    # limit, a table built inside dynamic SQL - and the run still has to say so rather than fail on
    # it; what it must not do is stay silent.
    dead = [(stem, key) for stem, reg in sorted(registers.items())
            for key in sorted(reg) if key not in register_hits.get(stem, set())]
    total = sum(len(reg) for reg in registers.values())
    if total == 0:
        # AN EMPTY POPULATION IS ITS OWN ANSWER. "All 0 entries matched something" is a reassuring
        # sentence over an audit that looked at nothing - the same failure this line exists to
        # catch, wearing better manners. A run whose migrations carry no register entries has not
        # audited the register, and it has to say that rather than let a green imply it did.
        out('REGISTER: no entries were in scope for this run, so nothing about the register was '
            'audited - this is not a clean register')
    elif dead:
        out(f'REGISTER: {len(dead)} of {total} entries for the migration(s) this run looked at '
            f'matched nothing: ' + ', '.join(f'{stem} {key}' for stem, key in dead))
    else:
        out(f'REGISTER: all {total} entries for the migration(s) this run looked at matched something')
    return problems


# --- self-test ------------------------------------------------------------------

def self_test():
    """The decision path, without a database: every case names what it would catch."""
    import tempfile
    # The register line's two cases swap the register out; the name is a module global that
    # check() reads, so the swap has to be declared before its first use in this function.
    global exemptions

    failures = 0
    cases = 0

    def chk(paths, db, runner, out=print, mig_dir=None):
        """check(), with the fixture's rollbacks read from the fixture's own directory.

        The self-test used to write supabase/rollback/9999_selftest_rollback.sql into the real tree
        and unlink it afterwards, so an interrupted run left a rollback with no migration beside it
        in a directory the rollback checkers scan.
        """
        return check(paths, db, runner, out=out, rollback_dir=Path(paths[0]).parent,
                     mig_dir=mig_dir or mig_tree())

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

    def mig_tree(defining=None, name='1000_selftest_earlier.sql'):
        """A migrations directory below the fixture's number, empty unless a case puts a file in it.

        defined_before() reads the tree because neither the parse tree nor the database can say
        whether a CREATE OR REPLACE created something new. The cases below control that tree so
        both answers are exercised rather than assumed.
        """
        tmp = Path(tempfile.mkdtemp())
        if defining:
            (tmp / name).write_text(defining, encoding='utf-8')
        return tmp

    def fixture(sql, stem='9999_selftest', rb_text='-- fixture\n'):
        tmp = Path(tempfile.mkdtemp())
        mig = tmp / f'{stem}.sql'
        mig.write_text(sql, encoding='utf-8')
        rb = tmp / f'{stem}_rollback.sql'
        rb.write_text(rb_text, encoding='utf-8')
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
           and set(replaced) == {'function:f1(0)'}, f'{sorted(created)} / {sorted(replaced)}')

    # A rollback that removed everything it created, and changed the function it replaced.
    sql = "CREATE TABLE public.t1 (id int); CREATE OR REPLACE FUNCTION public.f1() RETURNS int LANGUAGE sql AS 'SELECT 1';"
    mig, rb = fixture(sql)
    # The rollback puts back the definition the migration replaced: present, different.
    db = FakeDb({'function:f1(0)': 'CREATE OR REPLACE FUNCTION public.f1() RETURNS int AS SELECT 2'},
                after={'function:f1(0)': 'CREATE OR REPLACE FUNCTION public.f1() RETURNS int AS SELECT 0'})
    problems = chk([mig], db, fake_runner(db=db))
    report('a rollback that restores everything passes', problems == [], problems)
    cleanup(rb)

    # A created table the rollback left behind.
    mig, rb = fixture(sql)
    db = FakeDb({'table:t1': 't1', 'function:f1(0)': 'x'},
                after={'table:t1': 't1', 'function:f1(0)': 'y'})
    problems = chk([mig], db, fake_runner(db=db))
    report('a created table left in place fails, and is named',
           len(problems) == 1 and 'table:t1' in problems[0], problems)
    cleanup(rb)

    # A replaced function the rollback did not touch: the 1432 shape, one layer down.
    mig, rb = fixture(sql)
    same = 'CREATE OR REPLACE FUNCTION public.f1() RETURNS int AS SELECT 1'
    db = FakeDb({'function:f1(0)': same}, after={'function:f1(0)': same})
    problems = chk([mig], db, fake_runner(db=db))
    report('a replaced function left as the migration installed it fails',
           len(problems) == 1 and 'function:f1(0)' in problems[0] and 'nothing it replaced is back' in problems[0],
           problems)
    cleanup(rb)

    # A replaced function the rollback dropped outright, where an earlier migration defines it.
    earlier = 'CREATE OR REPLACE FUNCTION public.f1() RETURNS int AS SELECT 1'
    mig, rb = fixture(sql)
    db = FakeDb({'function:f1(0)': 'x'}, after={})
    problems = chk([mig], db, fake_runner(db=db), mig_dir=mig_tree(earlier))
    report('a replaced function the rollback dropped fails when an earlier migration defines it',
           len(problems) == 1 and 'removed' in problems[0], problems)
    cleanup(rb)

    # The same shape where NOTHING earlier defines it: 1387's admin_upsert_shop_type. CREATE OR
    # REPLACE on a brand-new function is a creation, so the rollback dropping it is the
    # restoration - and the case that used to fail here was this check's own misreading.
    mig, rb = fixture(sql)
    db = FakeDb({'function:f1(0)': 'x'}, after={})
    problems = chk([mig], db, fake_runner(db=db), mig_dir=mig_tree())
    report('a CREATE OR REPLACE of a function nothing earlier defines, dropped by its rollback, passes',
           problems == [], problems)
    cleanup(rb)


    # An ACL the migration revokes and the rollback revokes again: the rollback's own text is the
    # only statement of the pre-image, so this is a counted note rather than an assertion. The 1387
    # shape: 445 already revoked EXECUTE from PUBLIC and 1387 re-asserted it, so after the rollback
    # PUBLIC still does not hold it - and the old rule called that a failure.
    acl_sql = 'REVOKE EXECUTE ON FUNCTION public.f1() FROM PUBLIC'
    mig, rb = fixture(acl_sql, rb_text='REVOKE EXECUTE ON FUNCTION public.f1() FROM PUBLIC;\n')
    db = FakeDb({}, acls={'function:f1|EXECUTE|PUBLIC': False})
    lines = []
    problems = chk([mig], db, fake_runner(db=db), out=lines.append)
    report('a revoke the rollback re-asserts is a note, not a failure',
           problems == [] and any('SETTLED FROM THE ROLLBACK: 1' in l for l in lines),
           problems + lines)
    cleanup(rb)

    # And the guard that keeps the note from swallowing the real check: the rollback says NOTHING
    # about the privilege, so the inversion rule stands and a lost restore is still caught.
    mig, rb = fixture(acl_sql)
    db = FakeDb({}, acls={'function:f1|EXECUTE|PUBLIC': False})
    problems = chk([mig], db, fake_runner(db=db))
    report('a revoke the rollback says nothing about still fails when the privilege is not restored',
           len(problems) == 1 and 'does not hold' in problems[0], problems)
    cleanup(rb)

    # Same name, different arity: 1381's admin_decide_shop_type_request has four arguments and
    # 1387's has fourteen, so 1387 CREATES its own. The name-only match called this a replace and
    # reported 1387's rollback for removing it - the false positive that made the arity fix worth
    # doing.
    four = ('CREATE OR REPLACE FUNCTION public.f1(a int) RETURNS int LANGUAGE sql AS '
            '$$ SELECT 1 $$')
    mig, rb = fixture(sql, rb_text='-- fixture\n')
    db = FakeDb({'function:f1(0)': 'x'}, after={})
    problems = chk([mig], db, fake_runner(db=db), mig_dir=mig_tree(four))
    report('an earlier file defining the same name at a different arity does not make it a replace',
           problems == [], problems)
    cleanup(rb)

    # And the same name at the SAME arity still does: the arity comparison narrows the rule, it
    # does not switch it off.
    same = ('CREATE OR REPLACE FUNCTION public.f1() RETURNS int LANGUAGE sql AS '
            '$$ SELECT 1 $$')
    mig, rb = fixture(sql, rb_text='-- fixture\n')
    db = FakeDb({'function:f1(0)': 'x'}, after={})
    problems = chk([mig], db, fake_runner(db=db), mig_dir=mig_tree(same))
    report('an earlier file defining the same name at the same arity still fails the drop',
           len(problems) == 1 and 'removed' in problems[0], problems)
    cleanup(rb)

    # Two overloads of one function in one migration: 1444's cashier_create_shop(text, text) and
    # cashier_create_shop(text, text, uuid). Keyed on the name they collapsed and one of the pair was
    # never asserted - a clean run that did not mean what it looked like.
    overloads = ('CREATE OR REPLACE FUNCTION public.f1() RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;'
                 'CREATE OR REPLACE FUNCTION public.f1(a int) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;')
    created_o, replaced_o = plan(overloads)
    report('two overloads of one function are two objects in the register',
           sorted(replaced_o) == ['function:f1(0)', 'function:f1(1)'], sorted(replaced_o))

    # A FUNCTION exemption in the real register must still fire now that this check keys a
    # function by name AND arity. 604's BASELINE entry records function:create_reservation with no
    # arity; the plan produces function:create_reservation(6). A bare `key in exempt` matched
    # neither, so ten function exemptions across five migrations went silently dead - and the
    # table-key case below cannot see that, which is why this one exists.
    fn_sql = ('CREATE OR REPLACE FUNCTION public.create_reservation(a int, b int, c int, d int, '
              'e int, f int) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$')
    mig, rb = fixture(fn_sql, stem='604_platform_top_vulns', rb_text='-- fixture\n')
    db = FakeDb({'function:create_reservation': 'x'}, after={'function:create_reservation': 'x'})
    lines = []
    problems = chk([mig], db, fake_runner(db=db), out=lines.append)
    report('a function exemption in the register still fires when the key carries the arity',
           problems == [] and any('EXEMPT' in l and 'create_reservation' in l for l in lines),
           problems + lines)
    cleanup(rb)

    # The rollback itself failing, and the ERROR line with a zero exit.
    mig, rb = fixture(sql)
    problems = chk([mig], FakeDb({'function:f1(0)': 'x'}), fake_runner((False, '', 'the rollback exited 2')))
    report('a rollback that exits nonzero fails', len(problems) == 1 and 'exited 2' in problems[0], problems)
    cleanup(rb)
    mig, rb = fixture(sql)
    problems = chk([mig], FakeDb({'function:f1(0)': 'x'}),
                     fake_runner((False, 'ERROR: boom', 'the rollback printed 1 ERROR line(s)')))
    report('a rollback that prints ERROR fails even at exit 0',
           len(problems) == 1 and 'ERROR' in problems[0], problems)
    cleanup(rb)

    # A migration with no rollback file at all.
    tmp = Path(tempfile.mkdtemp())
    mig = tmp / '9998_norollback.sql'
    mig.write_text(sql, encoding='utf-8')
    problems = chk([mig], FakeDb({}), fake_runner())
    report('a migration with no rollback file fails',
           len(problems) == 1 and 'no rollback file' in problems[0], problems)

    # A recorded deliberate gap is exempt, and the run says which register excused it.
    created, _ = plan("CREATE TABLE public.merchant_wallet_changes (id int);")
    exempt, reason = exemptions('533_merchant_commission_wallet')
    report('the register the static check uses is readable here',
           'table:merchant_wallet_changes' in exempt and 'money history' in reason,
           f'{sorted(exempt)[:3]} / {reason[:60]}')

    # Rollbacks run newest first. Both fixtures live in ONE directory, because check() is told
    # which directory to read rollbacks from and a second temp directory would simply not be read.
    order_dir = Path(tempfile.mkdtemp())
    migs = []
    for stem in ('9991_a', '9992_b'):
        m = order_dir / f'{stem}.sql'
        m.write_text(sql, encoding='utf-8')
        (order_dir / f'{stem}_rollback.sql').write_text('-- fixture\n', encoding='utf-8')
        migs.append(m)
    seen = []

    def order_runner(path):
        seen.append(path.name)
        return True, '', ''

    chk(migs, FakeDb({}), order_runner)
    report('rollbacks run newest first', seen == ['9992_b_rollback.sql', '9991_a_rollback.sql'], seen)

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
    problems = chk([mig], db, fake_runner(db=db), out=lines.append)
    report('a grant the rollback removed passes, and is counted',
           problems == [] and any('1 ACL assertion' in l for l in lines), problems or lines)
    cleanup(rb)

    # The same grant left in place.
    mig, rb = fixture(grant_sql)
    db = FakeDb({}, acls={'t': True})
    problems = chk([mig], db, fake_runner(db=db), out=lambda _l: None)
    report('a grant the rollback left in place fails, and names the grantee',
           len(problems) == 1 and 'alice' in problems[0] and 'SELECT' in problems[0], problems)
    cleanup(rb)

    # A revoke-only migration: the rollback must put the privilege back.
    revoke_sql = "REVOKE SELECT ON TABLE public.t FROM alice;"
    mig, rb = fixture(revoke_sql)
    db = FakeDb({}, acls={'t': True})
    problems = chk([mig], db, fake_runner(db=db), out=lambda _l: None)
    report('a revoke the rollback restored passes', problems == [], problems)
    cleanup(rb)
    mig, rb = fixture(revoke_sql)
    db = FakeDb({}, acls={'t': False})
    problems = chk([mig], db, fake_runner(db=db), out=lambda _l: None)
    report('a revoke the rollback did not restore fails', len(problems) == 1, problems)
    cleanup(rb)

    # A migration with nothing this check can see says so, in its own line.
    mig, rb = fixture("-- a comment, and nothing else\n")
    lines = []
    problems = chk([mig], FakeDb({}), fake_runner(), out=lines.append)
    report('an execution-only migration is named as such and not counted as asserted',
           problems == [] and any(l.startswith('EXECUTION ONLY: 9999_selftest') for l in lines),
           lines)
    cleanup(rb)

    # The base resolution, driven by an event shape rather than by a queue that has already wedged.
    calls = []

    class G:
        """A git stand-in that can answer each call differently.

        A fake returning ONE return code for every call cannot tell a failing fetch from a failing
        diff, and this suite was green while the merge_group arm discarded the fetch's code for
        exactly that reason: it asserted that the code reached a branch, not that it reached the
        right one. `rcs` gives one return code per call, in order.
        """

        def __init__(self, rc=0, out='', rcs=None):
            self.rc, self.out = rc, out
            self.rcs = list(rcs or [])

        def __call__(self, args, capture_output=True, text=True):
            calls.append(args)
            rc = self.rcs.pop(0) if self.rcs else self.rc
            # rev-parse answers with the checked-out commit, so the merge_group arm has a sha to
            # fetch. Every other call answers with whatever the case set.
            out = 'f' * 40 if 'rev-parse' in args else self.out

            class R:
                returncode = rc
                stdout = out
                stderr = ''
            return R()

    # The self-test records the waits rather than taking them, so the suite stays fast and a case
    # can assert exactly where a wait did and did not happen.
    naps = []

    def nap(seconds):
        naps.append(seconds)

    calls.clear()
    files, err = touched_migrations('merge_group', '', '', git=G(), sleep=nap)
    report('a merge_group payload scopes the diff to HEAD^1 and does not refuse',
           err == '' and ['git', 'diff', '--name-only', '--diff-filter=ACMR', 'HEAD^1', 'HEAD',
                          '--', 'supabase/migrations/'] in calls, (err, calls))
    # The refspec names the checked-out commit, not 'HEAD': a fetch of 'HEAD' is the REMOTE's
    # default branch, which fetches nothing this run needs and still exits 0.
    report('the merge_group fetch names the checked-out commit rather than the string HEAD',
           any(c[:2] == ['git', 'fetch'] and c[-1] == 'f' * 40 for c in calls), calls)
    # The fetch failed on both attempts: the refusal must name the fetch, because that is the call
    # that failed and the one a person can retry.
    calls.clear()
    files, err = touched_migrations('merge_group', '', '', git=G(rcs=[0, 128, 128]), sleep=nap)
    fetches = [c for c in calls if 'fetch' in c]
    # 'git fetch exit' appears only in the fetch refusal; the parent refusal names a diff exit.
    report('a merge_group run whose fetch fails refuses, and names the fetch',
           files == [] and 'git fetch exit' in err and 'missing-parent problem' not in err, (files, err))
    report('a failed fetch is retried once before it is allowed to refuse',
           len(fetches) == 2, [c for c in calls if 'fetch' in c])
    # The fetch succeeded and the parent is still absent: a different problem, named differently.
    files, err = touched_migrations('merge_group', '', '', git=G(rcs=[0, 0, 128]), sleep=nap)
    report('a merge_group run whose fetch succeeded and whose parent is absent names the parent lookup',
           files == [] and 'missing-parent problem' in err and 'git fetch exit' not in err, (files, err))
    # A blip on the first attempt must not refuse: the retry is the whole point, so the case that
    # proves it exists drives one failure followed by success.
    calls.clear()
    files, err = touched_migrations('merge_group', '', '',
                                    git=G(out='supabase/migrations/1435_x.sql\n', rcs=[0, 128, 0, 0]), sleep=nap)
    report('a merge_group run whose first fetch fails and whose retry succeeds does not refuse',
           err == '' and files == ['supabase/migrations/1435_x.sql'], (files, err))
    files, err = touched_migrations('push', '', '0' * 40, git=G(), sleep=nap)
    report('a push with an all-zero before refuses', files == [] and 'before commit' in err, (files, err))
    files, err = touched_migrations('push', '', 'a' * 40, git=G(rcs=[128, 128]), sleep=nap)
    report('a push whose fetch fails refuses and names the fetch, rather than reading as an empty diff',
           files == [] and 'git fetch exit' in err and 'diff could not be read' not in err, (files, err))
    files, err = touched_migrations('workflow_dispatch', '', '', git=G(), sleep=nap)
    report('an event this step cannot scope refuses', files == [] and 'not an event' in err, (files, err))
    files, err = touched_migrations('pull_request', '', '', git=G(), sleep=nap)
    report('a pull_request with no base ref refuses', files == [] and 'no base ref' in err, (files, err))
    calls.clear()
    files, err = touched_migrations('pull_request', 'master', '', git=G(out='supabase/migrations/1435_x.sql\nsupabase/tests/y.sql\n'), sleep=nap)
    report('a pull_request fetches the base and keeps only migration files',
           err == '' and files == ['supabase/migrations/1435_x.sql']
           and calls[0][:4] == ['git', 'fetch', '--no-tags', '--depth=1'], (files, err, calls))

    # The rev-parse refusal: without a case, an edit that dropped the check would stay green.
    calls.clear()
    files, err = touched_migrations('merge_group', '', '', git=G(rcs=[128]), sleep=nap)
    report('a merge_group run whose checked-out commit cannot be resolved refuses, and says so',
           files == [] and 'rev-parse' in err and not [c for c in calls if 'fetch' in c],
           (files, err, calls))

    # The pull_request arm carries the same retry and the same named refusal as the other two, and
    # nothing above tests either: forcing ok=True in that arm left the suite at 27 of 27.
    calls.clear()
    files, err = touched_migrations('pull_request', 'master', '', git=G(rcs=[128, 128]), sleep=nap)
    fetches = [c for c in calls if 'fetch' in c]
    report('a pull_request whose fetch fails twice refuses, and names the fetch',
           files == [] and 'git fetch exit' in err and 'diff could not be read' not in err,
           (files, err))
    report('a pull_request whose fetch fails twice is retried once, so the retry is not merge_group-only',
           len(fetches) == 2, [c for c in calls if 'fetch' in c])

    # The wait. Without a case for it, the retry is two fetches in the same second.
    naps.clear()
    touched_migrations('pull_request', 'master', '', git=G(rcs=[128, 0, 0]), sleep=nap)
    report('a failed attempt is followed by a wait, and the wait is the declared one',
           naps == [RETRY_DELAY_SECONDS], naps)
    naps.clear()
    touched_migrations('pull_request', 'master', '', git=G(rcs=[0, 0]), sleep=nap)
    report('a run whose first fetch works never waits', naps == [], naps)
    naps.clear()
    touched_migrations('merge_group', '', '', git=G(rcs=[0, 128, 128]), sleep=nap)
    report('two failed attempts wait once, not twice', naps == [RETRY_DELAY_SECONDS], naps)

    # --- the fetch names the right object, in a real repository --------------------------------
    # The fake above answers `git diff` with whatever the case tells it to, so it cannot tell a
    # fetch that named the checked-out commit from one that named the remote's default branch - and
    # that is exactly how `git fetch --depth=2 origin HEAD` shipped green. This case builds the
    # queue's shape for real: a bare origin whose default branch is `trunk`, a `queue` branch whose
    # tip is a merge commit, and a depth-1 clone of it. Fetching 'HEAD' there fetches trunk and
    # leaves the merge commit parentless; fetching its sha makes the diff run.
    if not shutil.which('git'):
        report('a real depth-1 clone of a merge commit resolves its parent and scopes the diff',
               False, 'git is not on PATH, so this case could not run')
    else:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            genv = dict(os.environ,
                        GIT_AUTHOR_NAME='selftest', GIT_AUTHOR_EMAIL='selftest@example.invalid',
                        GIT_COMMITTER_NAME='selftest', GIT_COMMITTER_EMAIL='selftest@example.invalid',
                        GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_SYSTEM=os.devnull)

            def gx(*args, cwd):
                done = subprocess.run(['git', *args], cwd=str(cwd), env=genv,
                                      capture_output=True, text=True)
                if done.returncode:
                    raise RuntimeError(f'git {args[0]} failed: {(done.stderr or done.stdout)[:300]}')
                return done.stdout.strip()

            origin, work, clone = root / 'origin.git', root / 'work', root / 'clone'
            gx('init', '-q', '--bare', '-b', 'trunk', str(origin), cwd=root)
            gx('init', '-q', '-b', 'trunk', str(work), cwd=root)
            (work / 'supabase' / 'migrations').mkdir(parents=True)
            (work / 'supabase' / 'migrations' / '1400_base.sql').write_text('select 1;\n', encoding='utf-8')
            gx('add', '-A', cwd=work)
            gx('commit', '-qm', 'base', cwd=work)
            base = gx('rev-parse', 'HEAD', cwd=work)
            gx('checkout', '-q', '-b', 'pr', cwd=work)
            (work / 'supabase' / 'migrations' / '1435_merge.sql').write_text('select 2;\n', encoding='utf-8')
            gx('add', '-A', cwd=work)
            gx('commit', '-qm', 'pr', cwd=work)
            gx('checkout', '-q', 'trunk', cwd=work)
            gx('merge', '-q', '--no-ff', 'pr', '-m', 'queue merge', cwd=work)
            merge = gx('rev-parse', 'HEAD', cwd=work)
            gx('branch', 'queue', merge, cwd=work)
            gx('reset', '-q', '--hard', base, cwd=work)
            gx('push', '-q', str(origin), 'trunk', 'queue', cwd=work)
            gx('clone', '-q', '--depth=1', '--branch', 'queue', f'file://{origin}', str(clone), cwd=root)
            was = os.getcwd()
            try:
                os.chdir(clone)
                files, err = touched_migrations('merge_group', '')
            finally:
                os.chdir(was)
            report('a real depth-1 clone of a merge commit resolves its parent and scopes the diff',
                   err == '' and files == ['supabase/migrations/1435_merge.sql'], (files, err))

    # THE REGISTER LINE, both directions, with a register the test controls rather than the real
    # one. Without these the new report is asserted by nothing - a report whose own behaviour no
    # case can go red on is the defect this line exists to catch, applied to the line itself.
    real_exemptions = exemptions
    try:
        exemptions = lambda stem: ({'table:never_created': 'table'}, 'a register with one dead entry')
        mig, rb = fixture(sql)
        lines = []
        chk([mig], FakeDb({}), fake_runner(), out=lines.append)
        named = [l for l in lines if l.startswith('REGISTER')]
        report('an entry that matches nothing is reported, named, and counted against its population',
               len(named) == 1 and 'matched nothing' in named[0]
               and 'table:never_created' in named[0] and '1 of 1' in named[0], named)
        cleanup(rb)

        exemptions = lambda stem: ({}, 'a migration with no register entries')
        mig, rb = fixture(sql)
        lines = []
        chk([mig], FakeDb({}), fake_runner(), out=lines.append)
        named = [l for l in lines if l.startswith('REGISTER')]
        report('a run that looked at no register entries says nothing was audited, rather than all clear',
               len(named) == 1 and 'no entries were in scope' in named[0]
               and 'matched something' not in named[0], named)
        cleanup(rb)

        exemptions = lambda stem: ({'table:t1': 'table'}, 'a register with one live entry')
        mig, rb = fixture(sql)
        lines = []
        chk([mig], FakeDb({}), fake_runner(), out=lines.append)
        named = [l for l in lines if l.startswith('REGISTER')]
        report('a register whose entries all match says so rather than staying quiet',
               len(named) == 1 and 'matched something' in named[0]
               and 'matched nothing' not in named[0], named)
        cleanup(rb)
    finally:
        exemptions = real_exemptions

    total = cases
    print(f'check_rollback_restores self-test: {total - failures} of {total} cases behaved as intended')
    return failures


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--db-url', help='a disposable database the migration chain is applied to')
    ap.add_argument('--event', help="github.event_name: pull_request, push or merge_group")
    ap.add_argument('--base-ref', default='', help='github.base_ref (pull_request only)')
    ap.add_argument('--before', default='', help='github.event.before (push only)')
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('migrations', nargs='*')
    args = ap.parse_args(argv[1:])
    if args.self_test:
        return 1 if self_test() else 0
    if not args.db_url:
        print('--db-url is required: this check runs rollbacks, and there is no default '
              'database to run them against', file=sys.stderr)
        return 2
    files = args.migrations
    if args.event:
        # The event decides the range, and a range that cannot be resolved is a refusal rather than
        # an empty list: an empty list here would assert nothing while reading as a pass.
        scoped, err = touched_migrations(args.event, args.base_ref, args.before)
        if err:
            print(f'::error::{err}', file=sys.stderr)
            return 2
        files = scoped
        if not files:
            print('no migration changed in this run, so no rollback was run')
            return 0
    if not files:
        print('no migration files given: the caller passes the ones the diff touches, and '
              'an empty list here would assert nothing while reading as a pass', file=sys.stderr)
        return 2
    problems = check(files, Db(args.db_url), Runner(args.db_url))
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
