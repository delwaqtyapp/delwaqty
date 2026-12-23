#!/usr/bin/env python3
"""Refuse a pull request whose migration work is dead on arrival.

Why this exists: the repository has five migration guards and not one of them
answers the question a migration PR actually has to answer - will this file ever
run, and does anything later overwrite it. `check_migration_numbers` refuses two
files sharing a number; `check_migration_filenames` refuses a name the chain
cannot order; `check_rollback_*` police the rollback; `check_blocked_migrations_guard`
and `superseded_migrations_guard` read their own lists. `tool/apply_migration.py`
does refuse a file at or below the registry mark - at apply time, in the deploy
tool, after the work has been written, reviewed and approved.

Three shapes have already cost us:

  * 727 sat below production's applied high-water and below master's, so no
    applier would ever select it. Nobody noticed until it was a PR.
  * #844 edited 749, which had almost certainly already run on production - and
    even on a fresh database 896 and 907 re-emit functions 749 defines, so the
    edit was overwritten there too.
  * 1402 pins six indexes by exact definition and runs after the files that
    create them, so a change to one of those files is refused by a pin it never
    saw. That is the mirror direction: a later file asserting about an object an
    earlier one changed.

What it checks, in the order it reports them:

  A. An ADDED migration numbered at or below the applied high-water. The applier
     refuses at or below the mark, so the file can never run. Message says the
     mark and the next free number.
  B. A MODIFIED, DELETED or RENAMED migration file. A delivered file is
     superseded, never swapped: editing it changes nothing on any database that
     has already run it. The message names the file, its number and the next free
     number, and then adds the two reasons it is dead even on a fresh database:
       B1. later files in the base tree re-emit functions this file defines, and
           are named;
       B2. later files pin an object this file defines by exact definition, and
           are named with what to do about it.

     B's one exception, and it is computed rather than declared: a MODIFIED file
     whose number is ABOVE the applied high-water has not been applied to the
     environment that high-water describes, so there is no database it has run on
     and swapping it swaps nothing. The edit is allowed and PRINTED, in the shape
     of the other counted exceptions here: "exempt: 1 - <file> (1419) edited in
     place, above the applied high-water of 1406". It is printed on every run,
     including "exempt: 0", so a silent exemption is not a thing this file can
     produce. The exemption does not survive B1 or B2: if a later file re-emits
     what this one defines, or pins an object it defines, the edit is dead on a
     fresh database whatever the mark is, and it is refused with those reasons.
     There is no list of blessed files: the moment production reaches the number,
     the exemption stops applying on its own.

     THE MARK ITSELF IS NOT PART OF A CHANGE. tool/data/prod_high_water.txt is a
     dated read of production, so it is read at the PR's base as well as at its
     head, the two must agree, and the exemption is computed from the BASE mark
     whatever the head says. Without that the exemption would be self-certifying:
     lower the mark in the same commit as the edit and a file production has run
     becomes exempt. A moved mark is therefore a finding, in both directions -
     moving it up is refused too, because a re-read belongs in its own change,
     where its date and provenance can be seen on their own.
  C. A modification whose every changed line sits inside a pin assertion is
     reported as PIN UPDATE and does NOT fail. That is the remedy B2 prescribes -
     "revisit the pin in the same change" - and a check that prescribed a fix and
     then refused it would be the reason it gets deleted.

What it does NOT do, stated so nobody reads more into a pass than is there:

  * It reads text, not a database. A function re-emitted by a file whose body is
    built with EXECUTE format(...) is invisible here; so is one re-emitted from a
    DO block.
  * Function identity is the NAME ONLY. Overloads are not told apart, so an edit
    to `f(text)` is reported as dead when a later file re-emits `f(uuid)`. That
    over-reports, which is the safe direction: the message names the later file
    and a reader can see the arity in one look.
  * The pin index is literal-based: a name counts as pinned when it appears as a
    string literal within two lines of a pin primitive (pg_get_indexdef,
    pg_get_constraintdef, pg_get_expr, prosrc, md5). A pin built from a variable,
    or one whose literal is spelled with a schema the regex does not expect, is
    missed. This half is a hint with a message, not a proof.
  * It says nothing about whether a new file above the high-water is correct, or
    whether its content duplicates an applied one. Those are review questions.
  * It cannot see a file's effect on production. A file at or below the mark is
    refused because the applier refuses it - not because this check read the
    registry.
  * The exemption is about ONE population: the database the high-water was read
    from. A file above that mark may still have been applied to another
    environment - staging, a customer database - and this check cannot see that.
    It allows the edit and prints it; whether the file has run elsewhere is a
    review question, and the dated read is what makes it answerable.

Where the high-water comes from, in order: --high-water, then
DELWAQTY_PROD_HIGH_WATER, then tool/data/prod_high_water.txt. That file is a
claim with a date, not a reading: this check cannot read production, so the file
carries the date it was read and the check REFUSES when the claim is older than
45 days rather than answering with a stale mark, and REFUSES separately when the
date is in the future, because a future date never ages and would pass that
limit for ever.

Stated because it is a hole a person can open by hand: --high-water and
DELWAQTY_PROD_HIGH_WATER both skip the age gate by design - a caller who supplies
the mark has stated its provenance - and no workflow sets either, so CI is gated
by the dated file. Passing one of them on a machine is a decision to be trusted
rather than aged. A stale mark would silently
under-report every file numbered between the real mark and the stale one, which is
the failure this whole file exists to catch, one layer down.

Usage:
    python3 tool/check_pr_migration_deadness.py [--base REF] [--high-water N]
                                                [--root DIR] [--json] [--self-test]

Exit codes:
    0  every changed migration can still run, and none of them is overwritten
    1  a finding: an added file below the mark, a delivered file edited, or a
       pin that refuses the change - each named with what to do
    2  the check cannot answer: no git, no base ref, no usable high-water
"""
import argparse
import datetime
import json
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MIGRATIONS = os.path.join('supabase', 'migrations')
HIGH_WATER_FILE = os.path.join('tool', 'data', 'prod_high_water.txt')
MAX_CLAIM_AGE_DAYS = 45

# The whole remedy, in the refusal itself. A refusal that blocks every PR has to be fixable in
# under a minute by someone who has never opened this file; a message that only diagnoses sends
# them to a person, and a check people ask about instead of fixing is one that gets bypassed.
REMEDY = (
    'To fix it in one step, read production\'s own registry high-water -\n'
    "    select max(substring(version::text from '^[0-9]+')::bigint) "
    'from supabase_migrations.schema_migrations;\n'
    '- then write the number and the date it was read on ONE line in %s, keeping the provenance '
    'header above it:\n'
    '    1412  # read 2026-12-22 09:53 EET\n'
    'The number and the date must be on the same line: a number without a date cannot be aged, '
    'and this check treats that as unreadable rather than as fresh.' % HIGH_WATER_FILE
)

PIN_PRIMITIVES = ('pg_get_indexdef', 'pg_get_constraintdef', 'pg_get_expr', 'prosrc', 'md5(',
                  'indexdef', 'pg_indexes', 'pg_constraint')

RE_IDENT = r'(?:"[^"]+"|[a-z_][a-z_0-9]*)'
RE_FUNCTION = re.compile(r'CREATE\s+OR\s+REPLACE\s+FUNCTION\s+(?:%s\s*\.\s*)?(%s)'
                         % (RE_IDENT, RE_IDENT), re.I)
RE_INDEX = re.compile(r'CREATE\s+(?:UNIQUE\s+)?INDEX\s+(?:CONCURRENTLY\s+)?(?:IF\s+NOT\s+EXISTS\s+)?(?:%s\s*\.\s*)?(%s)'
                      % (RE_IDENT, RE_IDENT), re.I)
RE_CONSTRAINT = re.compile(r'ADD\s+CONSTRAINT\s+(%s)' % RE_IDENT, re.I)
RE_TABLE = re.compile(r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(?:%s\s*\.\s*)?(%s)'
                      % (RE_IDENT, RE_IDENT), re.I)
RE_LITERAL = re.compile(r"'([a-z][a-z_0-9]{2,})'")
RE_MD5 = re.compile(r'\b[0-9a-f]{32}\b')
RE_NUMBER = re.compile(r'^(\d+)')


def run(cmd, cwd):
    return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)


def migration_number(path):
    m = RE_NUMBER.match(os.path.basename(path))
    return int(m.group(1)) if m else None


def migration_files(root):
    """(number, relative path) for every .sql file under supabase/migrations."""
    out = []
    base = os.path.join(root, MIGRATIONS)
    if not os.path.isdir(base):
        return out
    for name in sorted(os.listdir(base)):
        if not name.endswith('.sql'):
            continue
        n = migration_number(name)
        if n is not None:
            out.append((n, os.path.join(MIGRATIONS, name)))
    return out


def read(root, rel):
    try:
        with open(os.path.join(root, rel), encoding='utf-8', errors='replace') as fh:
            return fh.read()
    except OSError:
        return ''


def read_at(root, ref, rel):
    """The file as it stood at ref, or '' when it did not exist there."""
    proc = run(['git', 'show', '%s:%s' % (ref, rel)], root)
    return proc.stdout if proc.returncode == 0 else ''


def bare(name):
    """The identifier without its quotes: "public"."g" and public.g are the same function."""
    return name.strip().strip('"')


def defined_functions(text):
    return {bare(n) for n in RE_FUNCTION.findall(text)}


def defined_objects(text):
    return ({bare(n) for n in RE_FUNCTION.findall(text)}
            | {bare(n) for n in RE_INDEX.findall(text)}
            | {bare(n) for n in RE_CONSTRAINT.findall(text)}
            | {bare(n) for n in RE_TABLE.findall(text)})


def pinned_names(text):
    """Names this file pins: identifiers inside string literals within two lines of a primitive.

    The literal is usually a qualified name ('public.widgets_k_idx') or a whole definition
    ('CREATE INDEX widgets_k_idx ON public.widgets USING btree (k)'), so the identifiers are taken
    out of it rather than matched whole. Words like `index` and `using` come along as names; they
    only matter if some migration defines an object with that name, which none does.
    """
    names = set()
    lines = text.splitlines()
    for i, line in enumerate(lines):
        if not any(p in line for p in PIN_PRIMITIVES):
            continue
        window = '\n'.join(lines[max(0, i - 2): i + 3])
        for lit in re.findall(r"'([^']*)'", window):
            names.update(re.findall(r'[a-z_][a-z_0-9]{2,}', lit))
            if '.' in lit:
                names.add(lit.split('.')[-1].strip())
    # A pin can also be written as an expected definition held in a literal - 1402 keeps its six
    # index definitions in a VALUES list and compares pg_indexes.indexdef against them. A literal
    # that starts with CREATE or ALTER is such a definition, and the object it names is pinned by
    # this file whatever the statement around it looks like.
    for lit in re.findall(r"'((?:CREATE|ALTER)\s[^']*)'", text, re.I):
        names.update(re.findall(r'[a-z_][a-z_0-9]{2,}', lit))
    return names


def build_indexes(root):
    """(pins: name -> set(files), reemits: name -> set(files), numbers by file)."""
    files = migration_files(root)
    pins, reemits, numbers = {}, {}, {}
    for n, rel in files:
        text = read(root, rel)
        numbers[rel] = n
        for fn in defined_functions(text):
            reemits.setdefault(fn, set()).add(rel)
        for name in pinned_names(text):
            pins.setdefault(name, set()).add(rel)
    return pins, reemits, numbers, files


def parse_mark(text):
    """(number, date) from a high-water file's first data line, or (None, None) when absent."""
    for line in (text or '').splitlines():
        line = line.strip()
        if not line or line.startswith('#'):
            continue
        m = re.match(r'^(\d+)\b', line)
        if m:
            d = re.search(r'(\d{4}-\d{2}-\d{2})', line)
            return int(m.group(1)), (d.group(1) if d else None)
    return None, None


def resolve_high_water(root, flag, today=None):
    """(high_water, source) or raise ValueError with the reason it cannot answer."""
    if flag is not None:
        return int(flag), '--high-water'
    env = os.environ.get('DELWAQTY_PROD_HIGH_WATER')
    if env:
        try:
            return int(env), 'DELWAQTY_PROD_HIGH_WATER'
        except ValueError:
            raise ValueError('DELWAQTY_PROD_HIGH_WATER is not an integer: %r' % env)
    path = os.path.join(root, HIGH_WATER_FILE)
    if not os.path.isfile(path):
        raise ValueError('no high-water: %s is not there. %s' % (HIGH_WATER_FILE, REMEDY))
    text = open(path, encoding='utf-8').read()
    number, seen = parse_mark(text)
    if number is None:
        raise ValueError('%s carries no number, so the applied mark is unknown' % HIGH_WATER_FILE)
    if seen is None:
        raise ValueError('%s carries no read date, so the claim cannot be aged; add one '
                         'in the form # read YYYY-MM-DD' % HIGH_WATER_FILE)
    today = today or datetime.date.today()
    age = (today - datetime.date.fromisoformat(seen)).days
    if age < 0:
        # A future date never ages, so the limit below would never fire and the above-the-mark
        # exemption - which exists only because it expires by itself - would be switched off for
        # good. Refused separately from staleness because the two are different mistakes and an
        # operator needs to be told which one they made.
        raise ValueError(
            'the applied mark in %s is dated %s, which is %d day(s) in the FUTURE (today is %s). '
            'A future date never ages, so it would pass the %d-day limit for ever and switch off '
            'both the staleness refusal and the exemption for a file above the mark, which exists '
            'only because it expires by itself. Correct the date on that line. %s'
            % (HIGH_WATER_FILE, seen, -age, today.isoformat(), MAX_CLAIM_AGE_DAYS, REMEDY))
    if age > MAX_CLAIM_AGE_DAYS:
        raise ValueError(
            'the applied mark in %s was read %d days ago (limit %d), so it may already be wrong '
            'and a stale mark under-reports every migration numbered between the real mark and '
            'the stale one. %s' % (HIGH_WATER_FILE, age, MAX_CLAIM_AGE_DAYS, REMEDY))
    return number, '%s (read %s)' % (HIGH_WATER_FILE, seen)


def changed_migrations(root, base):
    """[(status, rel)] for changes under supabase/migrations between base and HEAD."""
    proc = run(['git', 'diff', '--name-status', '-M', '%s...HEAD' % base, '--', MIGRATIONS], root)
    if proc.returncode != 0:
        raise ValueError('git diff against %s failed: %s' % (base, proc.stderr.strip()[:300]))
    out = []
    for line in proc.stdout.splitlines():
        parts = line.split('\t')
        if len(parts) >= 2:
            out.append((parts[0][:1], parts[-1]))
    return out


def changed_lines_are_pins(root, base, rel, text=''):
    """True when every added/removed line of this file is part of a pin.

    A pin line mentions a pin primitive, carries an md5, or names one of the objects this file
    pins - the last because a pin's expected definition is written as a literal one line below the
    primitive, and editing that literal is exactly "revisiting the pin".
    """
    proc = run(['git', 'diff', '-U0', '%s...HEAD' % base, '--', rel], root)
    if proc.returncode != 0:
        return False
    saw = False
    for line in proc.stdout.splitlines():
        if line.startswith(('+++', '---', '@@', 'diff', 'index', 'new file', 'deleted file')):
            continue
        if not line.startswith(('+', '-')):
            continue
        saw = True
        if any(p in line for p in PIN_PRIMITIVES) or RE_MD5.search(line):
            continue
        if re.search(r'\bASSERT\b', line, re.I):
            continue
        return False
    return saw


def analyse(root, base, high_water):
    pins, reemits, numbers, files = build_indexes(root)
    base_top = max((n for n, _ in files), default=0)
    next_free = max(high_water, base_top) + 1
    findings, notes, exemptions = [], [], []

    # The mark is a dated read of production, not part of any change. A PR that can move it holds
    # the expiry of its own exemption - lower the mark and an applied file becomes exempt - so it is
    # read at the base as well as at the head, the two must agree, and the exemption is computed
    # from the BASE mark whatever the head says.
    head_mark = parse_mark(read(root, HIGH_WATER_FILE))
    base_mark = parse_mark(read_at(root, base, HIGH_WATER_FILE))
    exemption_mark = base_mark[0] if base_mark[0] is not None else high_water
    if head_mark != base_mark:
        findings.append(
            'this PR moves the applied mark in %s: %s at %s, %s at HEAD. That file is a dated read '
            'of production rather than part of a change, and a PR that can move it holds the expiry '
            'of its own exemption: lower the mark and a file production has run becomes exempt. '
            'Restore it, and if the mark is genuinely wrong, re-read production in its own change.'
            % (HIGH_WATER_FILE,
               ('%d read %s' % base_mark) if base_mark[0] is not None else 'absent',
               base,
               ('%d read %s' % head_mark) if head_mark[0] is not None else 'absent'))

    for status, rel in changed_migrations(root, base):
        n = migration_number(rel)
        if n is None:
            notes.append('%s carries no number; not a migration, not checked' % rel)
            continue

        if status == 'A':
            if n <= high_water:
                findings.append(
                    '%s adds migration %d, at or below production\'s applied high-water %d. '
                    'tool/apply_migration.py refuses a file at or below the mark, so this one can '
                    'never run. Renumber it above %d (next free number %d).'
                    % (rel, n, high_water, high_water, next_free))
            else:
                notes.append('%s adds migration %d, above the mark - it can run' % (rel, n))
            continue

        # M, R, D: a delivered file is being changed.
        text = read(root, rel)
        old_text = read_at(root, base, rel)
        objs = defined_objects(text) | defined_objects(old_text)
        fns = defined_functions(text) | defined_functions(old_text)

        dead_by = sorted({m for fn in fns for m in reemits.get(fn, set())
                          if numbers.get(m, 0) > n})
        pin_files = sorted({m for o in objs for m in pins.get(o, set())
                            if numbers.get(m, 0) > n})

        def brief(paths, limit=5):
            paths = sorted(set(paths))
            if len(paths) <= limit:
                return ', '.join(paths)
            return '%s and %d more' % (', '.join(paths[:limit]), len(paths) - limit)

        # B's one exception: a file above the applied mark has not been applied to the database
        # that mark describes, so editing it swaps nothing any database has run. Computed from the
        # mark read in this run rather than declared, and refused where B1 or B2 still holds.
        if status == 'M' and n > exemption_mark and not dead_by and not pin_files:
            exemptions.append((rel, n, exemption_mark))
            continue

        self_pins = bool(objs & pinned_names(text))
        if status == 'M' and (pin_files or self_pins) and changed_lines_are_pins(root, base, rel, text):
            notes.append(
                '%s edits a pin assertion (%s) - allowed: revisiting a pin in the same change is '
                'the remedy, not the defect' % (rel, ', '.join(sorted(objs & set(pins))[:4]) or 'pin lines only'))
            continue

        why = ['%s is already delivered on %s (migration %d), and a delivered version is '
               'superseded, never swapped: editing it changes nothing on any database that has '
               'run it. Cut a new migration numbered above %d (next free number %d).'
               % (rel, base, n, max(high_water, base_top), next_free)]
        if dead_by:
            dead_fns = sorted({fn for fn in fns
                               if any(numbers.get(m, 0) > n for m in reemits.get(fn, set()))})
            why.append('Dead even on a fresh database: %s re-emit %s, so those bodies win.'
                       % (brief(dead_by), ', '.join(dead_fns[:6])))
        if pin_files:
            why.append('%s pin %s by exact definition and run after %d: number your change above '
                       'them, or revisit the pin in the same change.'
                       % (brief(pin_files), ', '.join(sorted(objs & set(pins))[:4]), n))
        findings.append(' '.join(why))

    return findings, notes, exemptions, high_water, base_top, next_free


def self_test():
    """Build throwaway git repositories and prove the four answers, one per case."""
    import shutil

    def make_repo(tmp, files, base_files=None):
        def write(path, text):
            full = os.path.join(tmp, path)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with open(full, 'w', encoding='utf-8') as fh:
                fh.write(text)
        run(['git', 'init', '-q'], tmp)
        run(['git', 'config', 'user.email', 't@example.invalid'], tmp)
        run(['git', 'config', 'user.name', 'self test'], tmp)
        for path, text in (base_files or {}).items():
            write(path, text)
        if base_files:
            run(['git', 'add', '-A'], tmp)
            run(['git', 'commit', '-qm', 'base'], tmp)
        for path, text in files.items():
            write(path, text)
        run(['git', 'add', '-A'], tmp)
        run(['git', 'commit', '-qm', 'change'], tmp)

    cases = []

    # case 1: an added migration below the mark
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp, {'supabase/migrations/727_late.sql': 'select 1;\n'},
                  {'supabase/migrations/900_base.sql': 'select 1;\n'})
        rc, out = run([sys.executable, os.path.abspath(__file__), '--root', tmp,
                       '--base', 'HEAD~1', '--high-water', '1000'], tmp).returncode, None
        cases.append(('added below the mark', rc, 1))

    # case 2: a delivered file edited, with a later file re-emitting its function
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp,
                  {'supabase/migrations/100_early.sql': 'CREATE OR REPLACE FUNCTION public.f() RETURNS int LANGUAGE sql AS $$ select 2 $$;\n'},
                  {'supabase/migrations/100_early.sql': 'CREATE OR REPLACE FUNCTION public.f() RETURNS int LANGUAGE sql AS $$ select 1 $$;\n',
                   'supabase/migrations/200_late.sql': 'CREATE OR REPLACE FUNCTION public.f() RETURNS int LANGUAGE sql AS $$ select 3 $$;\n'})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp,
                    '--base', 'HEAD~1', '--high-water', '50'], tmp)
        cases.append(('delivered file edited', proc.returncode, 1))
        cases.append(('message names the winning file', 0 if '200_late.sql' in proc.stdout else 1, 0))

    # case 3: a legitimate new re-emit above the mark must pass
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp, {'supabase/migrations/300_new.sql': 'CREATE OR REPLACE FUNCTION public.f() RETURNS int LANGUAGE sql AS $$ select 4 $$;\n'},
                  {'supabase/migrations/100_early.sql': 'CREATE OR REPLACE FUNCTION public.f() RETURNS int LANGUAGE sql AS $$ select 1 $$;\n',
                   'supabase/migrations/200_late.sql': 'select 1;\n'})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp,
                    '--base', 'HEAD~1', '--high-water', '50'], tmp)
        cases.append(('new re-emit above the mark passes', proc.returncode, 0))

    # case 4: a pin edited in place is allowed; a pinned object changed elsewhere fails
    with tempfile.TemporaryDirectory() as tmp:
        pin_file = ("DO $pin$\nDECLARE v text;\nBEGIN\n"
                    "  SELECT pg_get_indexdef('public.widgets_k_idx'::regclass) INTO v;\n"
                    "  ASSERT v = 'CREATE INDEX widgets_k_idx ON public.widgets USING btree (k)', 'pin moved';\n"
                    "END\n$pin$;\n")
        make_repo(tmp, {'supabase/migrations/400_pin.sql': pin_file.replace('(k)', '(k, j)')},
                  {'supabase/migrations/300_widgets.sql': 'CREATE INDEX widgets_k_idx ON public.widgets (k);\n',
                   'supabase/migrations/400_pin.sql': pin_file})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp,
                    '--base', 'HEAD~1', '--high-water', '50'], tmp)
        cases.append(('pin revisited in place is allowed', proc.returncode, 0))
        cases.append(('pin update is named as such', 0 if 'pin' in proc.stdout.lower() else 1, 0))

    # case 5: no high-water anywhere must refuse, not pass
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp, {'supabase/migrations/500_x.sql': 'select 1;\n'}, {})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp, '--base', 'HEAD~1'], tmp)
        cases.append(('missing high-water refuses', proc.returncode, 2))

    # case 6: a file above the applied mark edited in place is allowed, and says so
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp, {'supabase/migrations/1419_fix.sql': 'select 2;\n'},
                  {'supabase/migrations/1406_old.sql': 'select 1;\n',
                   'supabase/migrations/1419_fix.sql': 'select 1;\n'})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp,
                    '--base', 'HEAD~1', '--high-water', '1406'], tmp)
        cases.append(('file above the mark edited in place passes', proc.returncode, 0))
        cases.append(('the exemption is printed', 0 if 'exempt: 1' in proc.stdout else 1, 0))

    # case 7: the same edit at or below the mark still refuses
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp, {'supabase/migrations/1400_old.sql': 'select 2;\n'},
                  {'supabase/migrations/1400_old.sql': 'select 1;\n',
                   'supabase/migrations/1419_fix.sql': 'select 1;\n'})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp,
                    '--base', 'HEAD~1', '--high-water', '1406'], tmp)
        cases.append(('file at or below the mark edited refuses', proc.returncode, 1))
        cases.append(('refusal keeps its reason',
                      0 if 'superseded, never swapped' in proc.stdout else 1, 0))

    # case 8: above the mark, but a later file re-emits it - the exemption does not cover that
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp,
                  {'supabase/migrations/1419_fix.sql': 'CREATE OR REPLACE FUNCTION public.g() RETURNS int LANGUAGE sql AS $$ select 2 $$;\n'},
                  {'supabase/migrations/1419_fix.sql': 'CREATE OR REPLACE FUNCTION public.g() RETURNS int LANGUAGE sql AS $$ select 1 $$;\n',
                   'supabase/migrations/1420_late.sql': 'CREATE OR REPLACE FUNCTION public.g() RETURNS int LANGUAGE sql AS $$ select 3 $$;\n'})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp,
                    '--base', 'HEAD~1', '--high-water', '1406'], tmp)
        cases.append(('exemption refused when a later file re-emits it', proc.returncode, 1))

    # case 9: a future-dated read refuses - a future date never ages, so the limit cannot fire
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp, {'supabase/migrations/1419_fix.sql': 'select 2;\n',
                        'tool/data/prod_high_water.txt': '1406  # read 2099-01-01\n'},
                  {'supabase/migrations/1419_fix.sql': 'select 1;\n'})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp, '--base', 'HEAD~1'], tmp)
        cases.append(('future-dated high-water refuses', proc.returncode, 2))
        cases.append(('future date applies no exemption',
                      0 if 'exempt: 1' not in proc.stdout else 1, 0))

    # case 11: the mark moved down in the same PR as the edit it would widen - refused
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp, {'supabase/migrations/1406_applied.sql': 'select 2;\n',
                        'tool/data/prod_high_water.txt': '1300  # read 2026-12-22\n'},
                  {'supabase/migrations/1406_applied.sql': 'select 1;\n',
                   'tool/data/prod_high_water.txt': '1406  # read 2026-12-22\n'})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp, '--base', 'HEAD~1'], tmp)
        cases.append(('a PR that lowers the mark is refused', proc.returncode, 1))
        cases.append(('a lowered mark exempts nothing',
                      0 if 'exempt: 1' not in proc.stdout else 1, 0))

    # case 12: the mark moved up in the same PR - refused too, the file is not part of a change
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp, {'supabase/migrations/1419_fix.sql': 'select 2;\n',
                        'tool/data/prod_high_water.txt': '1500  # read 2026-12-22\n'},
                  {'supabase/migrations/1419_fix.sql': 'select 1;\n',
                   'tool/data/prod_high_water.txt': '1406  # read 2026-12-22\n'})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp, '--base', 'HEAD~1'], tmp)
        cases.append(('a PR that raises the mark is refused', proc.returncode, 1))

    # case 13: a quoted identifier in a later file still counts as re-emitting the edited function
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp,
                  {'supabase/migrations/1419_fix.sql': 'CREATE OR REPLACE FUNCTION "public"."g"() RETURNS int LANGUAGE sql AS $$ select 2 $$;\n'},
                  {'supabase/migrations/1419_fix.sql': 'CREATE OR REPLACE FUNCTION "public"."g"() RETURNS int LANGUAGE sql AS $$ select 1 $$;\n',
                   'supabase/migrations/1420_late.sql': 'CREATE OR REPLACE FUNCTION "public"."g"() RETURNS int LANGUAGE sql AS $$ select 3 $$;\n'})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp,
                    '--base', 'HEAD~1', '--high-water', '1406'], tmp)
        cases.append(('quoted identifier counts as a re-emit', proc.returncode, 1))

    # case 10: a stale dated read refuses rather than exempting on a mark it cannot trust
    with tempfile.TemporaryDirectory() as tmp:
        make_repo(tmp, {'supabase/migrations/1419_fix.sql': 'select 2;\n',
                        'tool/data/prod_high_water.txt': '1406  # read 2020-01-01\n'},
                  {'supabase/migrations/1419_fix.sql': 'select 1;\n'})
        proc = run([sys.executable, os.path.abspath(__file__), '--root', tmp, '--base', 'HEAD~1'], tmp)
        cases.append(('stale high-water refuses', proc.returncode, 2))

    bad = [(name, got, want) for name, got, want in cases if got != want]
    for name, got, want in cases:
        print('%s %-40s got %s want %s' % ('ok  ' if got == want else 'FAIL', name, got, want))
    if bad:
        print('self-test: %d case(s) failed' % len(bad))
        return 1
    print('self-test: %d cases, all as expected' % len(cases))
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('--root', default=ROOT)
    ap.add_argument('--base', default=None,
                    help='ref to diff against (default: origin/main, then origin/master, then HEAD~1)')
    ap.add_argument('--high-water', default=None, type=int)
    ap.add_argument('--json', action='store_true')
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    root = os.path.abspath(args.root)
    if not os.path.isdir(os.path.join(root, MIGRATIONS)):
        print('cannot answer: %s holds no %s, so there is no migration tree to check'
              % (root, MIGRATIONS), file=sys.stderr)
        return 2
    if run(['git', 'rev-parse', '--is-inside-work-tree'], root).returncode != 0:
        print('cannot answer: %s is not a git checkout, so there is no PR diff to read' % root,
              file=sys.stderr)
        return 2

    base = args.base
    if base is None:
        for candidate in ('origin/main', 'origin/master', 'HEAD~1'):
            if run(['git', 'rev-parse', '--verify', '--quiet', candidate], root).returncode == 0:
                base = candidate
                break
    if base is None:
        print('cannot answer: no base ref (tried origin/main, origin/master, HEAD~1)',
              file=sys.stderr)
        return 2
    if run(['git', 'rev-parse', '--verify', '--quiet', base], root).returncode != 0:
        print('cannot answer: base ref %r does not resolve in %s' % (base, root), file=sys.stderr)
        return 2

    try:
        high_water, source = resolve_high_water(root, args.high_water)
    except ValueError as exc:
        print('cannot answer: %s' % exc, file=sys.stderr)
        return 2

    findings, notes, exemptions, high_water, base_top, next_free = analyse(root, base, high_water)

    if args.json:
        print(json.dumps({'base': base, 'high_water': high_water, 'high_water_source': source,
                          'base_top': base_top, 'next_free': next_free,
                          'exemptions': [{'file': rel, 'number': n, 'mark': mark}
                                         for rel, n, mark in exemptions],
                          'findings': findings, 'notes': notes}, indent=2))
    else:
        print('pr migration deadness: base %s, applied high-water %d (%s), base tree top %d, '
              'next free %d' % (base, high_water, source, base_top, next_free))
        print('exempt: %d%s' % (len(exemptions), '' if not exemptions else ' - ' + '; '.join(
            '%s (%d) edited in place, above the applied high-water of %d' % (rel, n, mark)
            for rel, n, mark in exemptions)))
        for note in notes:
            print('note: %s' % note)
        for f in findings:
            print('FINDING: %s' % f)
        if not findings:
            print('ok: every changed migration can still run, and none is overwritten')
    return 1 if findings else 0


if __name__ == '__main__':
    sys.exit(main())
