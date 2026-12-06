#!/usr/bin/env python3
"""Prove that a migration's rollback removes what the migration creates.

check_rollback_sql.py proves a rollback parses. It cannot prove the rollback is
*complete*, and 749 shipped a rollback that left a cron job pointing at a
dropped function and a trigger pointing at a dropped trigger function. After
that rollback the cron errored every ten minutes and every assignment of a
captain to a non-batch cash order failed: the emergency path broke the exact
flow it exists for.

The check is opt-in per migration through ENFORCED, because most of the applied
history predates the rule and a gate over all of it would block every DB
change. Add a migration here when its rollback is written, and this keeps it
honest from then on.

What opt-in must never mean is silent. Every migration not on ENFORCED is printed
as UNCHECKED, by name, with the reason, so a green run says what it did not look
at instead of implying it looked at everything. A check whose name promises
coverage and whose body covers four files is the same defect as a required check
satisfied by its own absence: the number is green and the world is unmeasured.

The rule to hold when writing any guard here, and the reason the UNCHECKED list
exists: a guard that depends on a function returning NULL to fail is a guard that
can stop failing without anyone noticing. Test the thing you mean to test, and if
you cannot test it, say so in the output rather than counting it as verified.

#867 replaces this opt-in list with automatic enforcement over every migration
that ships a rollback. Once it lands, the entries here are duplicates: delete
945's entry with the rest rather than keeping it as a second source of truth.

What is compared, per migration:
  - every function it creates (CREATE [OR REPLACE] FUNCTION public.x)
  - every trigger it creates (CREATE TRIGGER t)
  - every table it creates (CREATE TABLE [IF NOT EXISTS] public.t)
  - every cron job it schedules (cron.schedule('name', ...))
Each name must appear in the rollback outside comments. Columns added to
pre-existing tables are deliberately not compared: their rollback is a DROP
COLUMN in a table that stays, and the noise from inherited defaults would hide
the real gaps.

Usage:
    python3 tool/check_rollback_coverage.py [migration...]
Exit 1 on the first migration with a gap.
"""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIG = ROOT / 'supabase' / 'migrations'
RB = ROOT / 'supabase' / 'rollback'

# Migrations whose rollback must be complete. Extend as rollbacks are written.
ENFORCED = [
    '749_settlement_fix',
    '854_captain_open_obligations',
    '887_admin_review_withdrawal_region',
    '945_pos_sale_idempotent_race_lock',
]

CREATE_FN = re.compile(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([a-z0-9_]+)', re.I)
CREATE_TRG = re.compile(r'CREATE\s+TRIGGER\s+([a-z0-9_]+)[\s\S]{0,600}?\bON\s+public\.([a-z0-9_]+)', re.I)
CREATE_TBL = re.compile(r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?public\.([a-z0-9_]+)', re.I)
CREATE_CRON = re.compile(r"cron\.schedule\(\s*'([a-z0-9_-]+)'", re.I)
UNSCHEDULE = re.compile(r"cron\.unschedule\(\s*'([a-z0-9_-]+)'", re.I)


def strip_comments(sql: str) -> str:
    """Remove -- and /* */ comments, keeping dollar-quoted bodies intact."""
    out = []
    i, n = 0, len(sql)
    while i < n:
        if sql.startswith('--', i):
            j = sql.find('\n', i)
            i = n if j < 0 else j
        elif sql.startswith('/*', i):
            j = sql.find('*/', i + 2)
            i = n if j < 0 else j + 2
        elif sql[i] == "'":
            j = i + 1
            while j < n:
                if sql[j] == "'" and j + 1 < n and sql[j + 1] == "'":
                    j += 2
                    continue
                if sql[j] == "'":
                    break
                j += 1
            out.append(sql[i:j + 1])
            i = j + 1
        elif sql[i] == '$':
            m = re.match(r'\$[A-Za-z_0-9]*\$', sql[i:])
            if not m:
                out.append(sql[i])
                i += 1
                continue
            tag = m.group(0)
            j = sql.find(tag, i + len(tag))
            if j < 0:
                # A block opened with one tag and closed with another: `AS $function$ ...
                # END $$;` is a real pattern in this tree, and an extractor that stops
                # only at its opening tag runs past the close and swallows whatever comes
                # next - which is how a rollback came to redefine a function its migration
                # never touched. Accept a bare `$$` close, and fail loudly when there is
                # no close at all rather than treating end of file as the end of a block.
                close = sql.find('$$', i + len(tag))
                if close < 0:
                    raise Unterminated(tag, sql[i:i + 80])
                out.append(tag + strip_comments(sql[i + len(tag):close]) + '$$')
                i = close + 2
            else:
                # The body is kept, but its comments are stripped first: a
                # function name that appears only in a -- comment inside a DO
                # block is not coverage. Without this, a rollback whose whole
                # body is a commented-out name passed the gate.
                inner = sql[i + len(tag):j]
                try:
                    out.append(tag + strip_comments(inner) + tag)
                except Unterminated:
                    # A tag inside another quoted block is data, not a block: 749 builds
                    # function definitions in `$q$ ... AS $function$ ... $q$` strings,
                    # where the inner `$function$` never closes because it is text. The
                    # outer block is what has to close, and that is checked above.
                    out.append(tag + inner + tag)
                i = j + len(tag)
        else:
            out.append(sql[i])
            i += 1
    return ''.join(out)


class Unterminated(Exception):
    """A dollar-quoted block that never closes, which must not read as end of file."""

    def __init__(self, tag, where):
        super().__init__(f'unterminated {tag} block near: {where.splitlines()[0][:60]}')


SCOPE_FN = re.compile(r'create\s+(?:or\s+replace\s+)?function\s+(?:public\.)?([a-z0-9_]+)', re.I)
SCOPE_TBL = re.compile(r'create\s+table\s+(?:if\s+not\s+exists\s+)?(?:public\.)?([a-z0-9_]+)', re.I)
SCOPE_VW = re.compile(r'create\s+(?:or\s+replace\s+)?view\s+(?:public\.)?([a-z0-9_]+)', re.I)
SCOPE_ALT = re.compile(r'alter\s+table\s+(?:if\s+exists\s+)?(?:only\s+)?(?:public\.)?([a-z0-9_]+)', re.I)
SCOPE_CON = re.compile(r'(?:add|drop)\s+constraint\s+(?:if\s+exists\s+)?([a-z0-9_]+)', re.I)
SCOPE_DROP = re.compile(r'drop\s+(?:function|table|view|materialized\s+view)\s+(?:if\s+exists\s+)?(?:public\.)?([a-z0-9_]+)', re.I)
SKIP = {'pg_temp', 'temp'}


def migration_scope(sql: str) -> set:
    """Everything the migration itself creates, replaces or alters."""
    out = set()
    for rx in (SCOPE_FN, SCOPE_TBL, SCOPE_VW, SCOPE_ALT):
        for m in rx.findall(sql):
            if m.lower() not in SKIP:
                out.add(m.lower())
    for m in SCOPE_CON.findall(sql):
        out.add(m.lower())
    return out


def rollback_scope(sql: str) -> set:
    """Everything the rollback restores or drops."""
    out = set()
    for rx in (SCOPE_FN, SCOPE_TBL, SCOPE_VW, SCOPE_ALT, SCOPE_DROP):
        for m in rx.findall(sql):
            if m.lower() not in SKIP:
                out.add(m.lower())
    for m in SCOPE_CON.findall(sql):
        out.add(m.lower())
    return out


def scope_gaps(stem: str) -> list:
    """Objects the rollback touches that the migration never did.

    A check about scope, not equality. A rollback that redefines a function the
    migration never touched carries risk it does not need even when the body it writes
    is the right one: that body is a guess about a database the author was not looking
    at, and a pinned guess is how a rollback comes to restore a definition neither
    database has.
    """
    mig_path = MIG / f'{stem}.sql'
    rb_path = RB / f'{stem}_rollback.sql'
    if not mig_path.exists() or not rb_path.exists():
        return []
    try:
        mig = strip_comments(mig_path.read_text())
        rb = strip_comments(rb_path.read_text())
    except Unterminated as exc:
        return [f'{stem}: {exc}']
    extra = sorted(rollback_scope(rb) - migration_scope(mig))
    if not extra:
        return []
    return [f'{stem}: the rollback touches {name}, which the migration never creates, '
            f'replaces or alters' for name in extra]


def check(stem: str) -> list:
    mig_path = MIG / f'{stem}.sql'
    rb_path = RB / f'{stem}_rollback.sql'
    if not mig_path.exists():
        return [f'{stem}: migration file is missing']
    if not rb_path.exists():
        return [f'{stem}: no rollback file at {rb_path.relative_to(ROOT)}']
    mig = strip_comments(mig_path.read_text())
    rb = strip_comments(rb_path.read_text())
    gaps = []
    tables = set(CREATE_TBL.findall(mig))
    for name in sorted(set(CREATE_FN.findall(mig))):
        if not re.search(r'\b' + re.escape(name) + r'\b', rb):
            gaps.append(f'{stem}: function {name} is created and never removed or restored')
    for name, table in sorted(set(CREATE_TRG.findall(mig))):
        # A trigger on a table the rollback drops disappears with the table.
        if re.search(r'\b' + re.escape(name) + r'\b', rb):
            continue
        if table in tables and re.search(r'\b' + re.escape(table) + r'\b', rb):
            continue
        gaps.append(f'{stem}: trigger {name} on {table} is created and never dropped, and its table survives')
    for name in sorted(tables):
        if not re.search(r'\b' + re.escape(name) + r'\b', rb):
            gaps.append(f'{stem}: table {name} is created and never dropped')
    for job in sorted(set(CREATE_CRON.findall(mig))):
        if job not in set(UNSCHEDULE.findall(rb)):
            gaps.append(f'{stem}: cron job {job} is scheduled and never unscheduled')
    # Completeness is not enough: a rollback can remove every object the migration
    # created and still touch objects the migration never did, which is a guess about a
    # database nobody was looking at. Scope is checked for the same migrations.
    gaps.extend(scope_gaps(stem))
    return gaps


SHARED = re.compile(r'^(\d+)_(\d+)_.*_rollback\.sql$')


def shared_rollback(stem: str):
    """The rollback that covers this migration by a numeric range, if one does.

    505_geo_boundaries_villages_01 is covered by 505_512_geo_boundaries_villages_rollback.sql.
    A lookup that only tries the exact stem calls that file missing, and "no rollback
    exists" is a different fact from "a shared rollback exists". Try both before
    concluding absence: an empty lookup is a claim, not a finding.
    """
    m = re.match(r'^(\d+)_', stem)
    if not m:
        return None
    number = int(m.group(1))
    for path in sorted(RB.glob('*_rollback.sql')):
        sm = SHARED.match(path.name)
        if sm and int(sm.group(1)) <= number <= int(sm.group(2)):
            return path.name
    return None


def unchecked(stem: str) -> str:
    """Why this migration is not enforced, in words rather than by omission."""
    if (RB / f'{stem}_rollback.sql').exists():
        return 'a rollback ships, but this migration is not on ENFORCED'
    shared = shared_rollback(stem)
    if shared:
        return f'its rollback is the shared file {shared}, and this migration is not on ENFORCED'
    return 'no rollback file in supabase/rollback, so there is nothing to prove complete'


def changed_stems(base: str):
    """Migrations changed between the merge base and HEAD, or a refusal to answer.

    The range comes from the merge base against `base`, not from a two-dot diff: a
    two-dot diff against a moving branch reports every commit landed since the branch
    was cut as if the PR had made it, and a three-dot one without the merge base is
    the same guess in a nicer shape.

    A renamed file counts as both of its names. `--name-only` reports a rename once,
    under the new name, so a migration renamed out of the tree would look untouched
    and a migration renamed into it would look new with no history behind it.

    Every way this can fail to determine the range exits non-zero instead of
    returning an empty list. An empty set of changed migrations is indistinguishable
    from a clean PR, and it is the most dangerous thing this function could say.
    """
    def git(*args):
        return subprocess.run(('git', '-c', 'core.quotePath=false', *args),
                              cwd=ROOT, capture_output=True)

    base_ref = git('rev-parse', '--verify', '--quiet', f'{base}^{{commit}}')
    if base_ref.returncode != 0:
        print(f'FAIL-CLOSED: cannot resolve {base} to a commit, so the changed set is unknown. '
              f'Fetch the base branch (a shallow clone usually lacks it) and run again.',
              file=sys.stderr)
        return None, None
    mb = git('merge-base', base_ref.stdout.decode().strip(), 'HEAD')
    if mb.returncode != 0 or not mb.stdout.strip():
        print(f'FAIL-CLOSED: no merge base between {base} and HEAD. The changed set is unknown, '
              f'not empty.', file=sys.stderr)
        return None, None
    merge_base = mb.stdout.decode().strip()
    diff = git('diff', '--name-status', '-z', '--diff-filter=ACMR', merge_base, 'HEAD',
               '--', 'supabase/migrations', 'supabase/rollback')
    if diff.returncode != 0:
        print('FAIL-CLOSED: git diff failed, so the changed set is unknown, not empty.', file=sys.stderr)
        return None, None

    fields = [f for f in diff.stdout.decode('utf-8', 'surrogateescape').split('\0') if f]
    paths, i = [], 0
    while i < len(fields):
        status = fields[i]
        if status[:1] in ('R', 'C'):
            paths.extend([fields[i + 1], fields[i + 2]])
            i += 3
        else:
            paths.append(fields[i + 1])
            i += 2

    stems = []
    for path in paths:
        name = Path(path).name
        if path.startswith('supabase/migrations/') and name.endswith('.sql'):
            stems.append(name[:-4])
        elif path.startswith('supabase/rollback/') and name.endswith('_rollback.sql'):
            # A changed rollback puts its migration back in scope even when the
            # migration itself did not move: the pair is what has to stay honest.
            stem = name[:-len('_rollback.sql')]
            stems.append(stem)
            for m in sorted(MIG.glob('*.sql')):
                if shared_rollback(m.stem) == name:
                    stems.append(m.stem)
    return merge_base, sorted(dict.fromkeys(stems))


def main(argv):
    if '--changed' in argv[1:]:
        rest = [a for a in argv[1:] if a != '--changed']
        base = 'origin/master'
        if '--base' in rest:
            i = rest.index('--base')
            base = rest[i + 1]
            del rest[i:i + 2]
        merge_base, stems = changed_stems(base)
        if stems is None:
            return 2
        print(f'changed set from merge base {merge_base[:8]} against {base}: '
              f'{len(stems)} migration(s) in scope')
        if not stems:
            print('nothing to check: no migration or rollback changed in that range')
            return 0
        # Scoped mode reports what it could not check instead of failing on it: most of
        # the applied history has no rollback, and a PR that touches one of those is not
        # the moment to invent the rule. What it does not do is stay quiet - every
        # changed migration it did not check is printed with its reason, and a range it
        # could not determine has already exited above.
        for stem in stems:
            if (RB / f'{stem}_rollback.sql').exists():
                continue
            print(f'UNCHECKED {stem}: {unchecked(stem)}')
        stems = [st for st in stems if (RB / f'{st}_rollback.sql').exists()]
        if not stems:
            print('nothing further to check in that range')
            return 0
        argv = [argv[0]] + stems

    targets = argv[1:] or ENFORCED
    failures = []
    for stem in targets:
        gaps = check(stem)
        if gaps:
            failures.extend(gaps)
        else:
            print(f'{stem}: rollback covers every created object')
    if not argv[1:]:
        enforced = set(ENFORCED)
        scope_findings = 0
        for path in sorted(MIG.glob('*.sql')):
            if path.stem in enforced:
                continue
            print(f'UNCHECKED {path.stem}: {unchecked(path.stem)}')
            # Scope findings outside ENFORCED are printed and counted, not failed on:
            # ten rollbacks in the applied history touch objects their migration never
            # did, and turning all of them red on the day the rule lands is how a rule
            # gets deleted instead of followed. They are named so someone can judge
            # them, and any migration a PR touches is held to the rule by --changed.
            for gap in scope_gaps(path.stem):
                scope_findings += 1
                print(f'SCOPE {gap}')
        if scope_findings:
            print(f'SCOPE {scope_findings} out-of-scope object(s) in rollbacks outside ENFORCED; '
                  f'not failing on history, but a changed migration is held to this')
    for line in failures:
        print('GAP ' + line, file=sys.stderr)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
