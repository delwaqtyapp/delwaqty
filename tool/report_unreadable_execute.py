#!/usr/bin/env python3
"""List the rollback EXECUTE statements the coverage gate cannot read, by risk.

check_rollback_coverage.py fails a migration when a statement it cannot read
might remove something the migration created, but only for a file that has a gap
to carry the note. This tool reports the same statements across every rollback,
whether or not the file has a gap, and sorts them by what they could do to
objects:

  remove      a DROP, TRUNCATE, or ALTER ... DROP - it can take a schema object away
  create      a CREATE, or an ALTER ... ADD - it can put one there
  data        INSERT, UPDATE, DELETE - rows, not objects, but a reader may care
  neither     GRANT, REVOKE, SELECT ... INTO, a read of pg_get_functiondef, RAISE,
              SET: privileges and values, which cannot add or remove an object
  unknown     the text could not be recovered from the statement or the variable
              it executes, so it could be any of the above

Classification follows the statement where it names its verb, and otherwise the
variable it executes: the assignment is read, dollar-quoted bodies included, and
the verb in there decides. That is a reading of the file, not a proof - an
assignment it cannot follow lands in unknown rather than being guessed at.

It blocks nothing and changes no gate. It does fail its own run when a claim has
gone stale: a claim names a statement by its hash, so an edited or deleted
statement leaves the claim describing something that is no longer there, and a
report that printed that and exited 0 would let a claim outlive its statement. Its purpose is to size the decision, not
to make it: if the remove and create buckets are small, they are read one at a
time; if they are large, the claim-per-statement change gets a number first.

Usage:
    python3 tool/report_unreadable_execute.py [--all] [migration...]

By default only remove, create and unknown print; --all adds the data and
neither buckets.
"""

import importlib.util
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RB = ROOT / 'supabase' / 'rollback'


def coverage_module():
    path = ROOT / 'tool' / 'check_rollback_coverage.py'
    spec = importlib.util.spec_from_file_location('_coverage_for_report', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


COV = coverage_module()

REMOVE = re.compile(
    r'\b(?:DROP\s+(?:TABLE|FUNCTION|PROCEDURE|ROUTINE|TRIGGER|VIEW|MATERIALIZED\s+VIEW|'
    r'INDEX|SCHEMA|TYPE|POLICY|SEQUENCE|EXTENSION|COLUMN|CONSTRAINT)\b'
    r'|TRUNCATE\b|ALTER\s+TABLE\b[\s\S]{0,200}?\bDROP\b)', re.I)
CREATE = re.compile(
    r'\b(?:CREATE\s+(?:OR\s+REPLACE\s+)?(?:TABLE|FUNCTION|PROCEDURE|TRIGGER|VIEW|'
    r'MATERIALIZED\s+VIEW|INDEX|SCHEMA|TYPE|POLICY|SEQUENCE|EXTENSION|ROLE)\b'
    r'|ALTER\s+(?:TABLE|FUNCTION|POLICY|VIEW|INDEX|SCHEMA|TYPE)\b[\s\S]{0,200}?'
    r'\b(?:ADD|RENAME)\b)', re.I)
DATA = re.compile(r'\b(?:INSERT\s+INTO|UPDATE\s+\w|DELETE\s+FROM)\b', re.I)
NEITHER = re.compile(
    r'\b(?:GRANT|REVOKE|RAISE|SET|ANALYZE|COMMENT\s+ON|SELECT)\b'
    r'|\bALTER\s+(?:FUNCTION|TABLE|SCHEMA|TYPE)\b[\s\S]{0,120}?\bOWNER\s+TO\b'
    r'|\bALTER\s+POLICY\b', re.I)

# Statements that cannot be read statically and have been read by a person, with
# what the reading rests on. Keyed on (migration, statement hash) so an edited or
# replaced statement is not covered by an old claim, and a claim whose statement
# is gone is reported as stale rather than sitting there looking like coverage.
CLAIMS = {
    ('629_cashier_entitlements', '38028bf3f5'): (
        'constraint_rewrite',
        'drops the plan CHECK whose name is read from pg_constraint at run time '
        '(contype = c AND pg_get_constraintdef ILIKE %core_monthly% on '
        'cashier_plans). That predicate matches one constraint on that table, the '
        'one 629 replaced, and the replacement is added below it under the literal '
        'name cashier_plans_plan_check'),
    ('851_wallet_accounting', 'ca872bc7ed'): (
        'constraint_rewrite',
        'drops the kind CHECK whose name is read from pg_constraint at run time '
        '(contype = c AND pg_get_constraintdef LIKE %guarantee_payout% on '
        'merchant_cash_ledger). 851 creates that constraint as '
        'merchant_cash_ledger_kind_check (migration line 177) and it is the only '
        'CHECK on the table matching the predicate'),
    ('851_wallet_accounting', 'b7c4752686'): (
        'constraint_rewrite',
        're-adds that same constraint with the live kind list minus gift_cover. The '
        'list comes from the definition read just above and the name from the same '
        'catalogue row, so neither is a literal: reading them statically would mean '
        'retyping the list, which the file refuses to do because 749 payout and '
        'anything added since must survive'),
}

MONEY = re.compile(
    r'wallet|settlement|balance|payout|commission|cash|insurance|payment|ledger|'
    r'withdraw|remittance|earning|price|fee|dues', re.I)
ADMIN = re.compile(
    r'admin|permission|grant|role|acl|authority|privilege|delegation', re.I)


def assignment_chunk(rollback, var):
    """The text a variable is first assigned, dollar-quoted bodies included."""
    m = re.search(r'\b' + re.escape(var) + r'\b[^;=]{0,40}?:=\s*', rollback, re.I)
    if not m:
        return ''
    rest = rollback[m.end():]
    dm = re.match(r'\$([A-Za-z_0-9]*)\$', rest)
    if dm:
        tag = dm.group(0)
        end = rest.find(tag, len(tag))
        if end >= 0:
            return rest[:end + len(tag)]
    return rest.split(';')[0]


def statement_text(statement, rollback):
    """The SQL an EXECUTE would run, as far as the file lets it be read."""
    lits = re.findall(r"'((?:[^']|'')*)'", statement)
    if lits:
        return ' '.join(lits).replace("''", "'")
    m = re.search(r'\bEXECUTE\s+([A-Za-z_][A-Za-z_0-9]*)', statement, re.I)
    if not m:
        return ''
    return assignment_chunk(rollback, m.group(1)).replace("''", "'")


def executed_names(statement):
    """The identifiers an EXECUTE runs, so a variable's origin can be followed."""
    names = set()
    for m in re.finditer(r'\b([A-Za-z_][A-Za-z_0-9]*)\b', statement):
        names.add(m.group(1).lower())
    return names


def is_restore(statement, rollback):
    """True when the statement re-creates a function body it read from the catalogue.

    EXECUTE replace(v_def, ...) and EXECUTE v_def are the shape every one of these
    rollbacks uses to put a pre-migration body back: v_def came from
    pg_get_functiondef(...). That creates (or replaces) a function, so it is not
    unreadable in the way a DROP built from a value is: the reader checks the
    restore targets an existing function.
    """
    if re.search(r'pg_get_functiondef', statement, re.I):
        return True
    for name in executed_names(statement):
        chunk = assignment_chunk(rollback, name)
        if not chunk:
            continue
        if re.search(r'pg_get_functiondef|\bv_def\b', chunk, re.I):
            return True
        if re.search(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION', chunk, re.I):
            return True
    return False


def classify(text):
    if not text.strip():
        return 'unknown'
    if REMOVE.search(text):
        return 'remove'
    if CREATE.search(text):
        return 'create'
    if DATA.search(text):
        return 'data'
    if NEITHER.search(text):
        return 'neither'
    return 'unknown'


def reader_line(kind, text, statement, rollback):
    if kind == 'remove':
        loop = COV.catalogue_drop_loops(rollback)
        if loop:
            _line, names, predicate, _d = loop[0]
            return ('check the loop predicate selects only what this rollback is meant to '
                    'remove: it iterates pg_proc WHERE %s, over %d name(s)'
                    % (predicate, len(names)))
        if '%I' in statement or '%s' in statement:
            return ('check the values format() is given at run time name only objects this '
                    'rollback is meant to remove - the statement is built from a loop '
                    'variable, so the names are not in the text')
        m = re.search(r"'(?:DROP|TRUNCATE)\s+[^']*?([a-z0-9_]+)'", statement, re.I)
        target = m.group(1) if m else 'the object it names'
        return ('check %s is an object this migration created, and that the name is not '
                'built from a value that varies at run time' % target)
    if kind == 'create':
        return ('check every branch restores an object that existed before the migration, '
                'rather than adding one the rollback would leave behind')
    if kind == 'data':
        return ('check the predicate and the table: this changes rows, not objects, and on a '
                'money table that is its own question')
    if kind == 'restore':
        return ('check the body it writes back is the function that existed before this '
                'migration, and that the replacement is the only change: v_def came from '
                'pg_get_functiondef')
    if kind == 'unknown':
        return ('check by hand: the verb could not be recovered from the statement or from '
                'the variable it executes')
    return ''


def tags_for(stem, text):
    found = []
    if MONEY.search(stem) or MONEY.search(text):
        found.append('money')
    if ADMIN.search(stem) or ADMIN.search(text):
        found.append('admin')
    return found


def main(argv):
    show_all = '--all' in argv
    targets = [a for a in argv if not a.startswith('-')]
    if targets:
        stems = targets
    else:
        stems = sorted(p.name[: -len('_rollback.sql')] for p in RB.glob('*_rollback.sql'))
    rows = {'remove': [], 'create': [], 'restore': [], 'unknown': [], 'data': [], 'neither': [],
            'claimed': []}
    files = {k: set() for k in rows}
    for stem in stems:
        path = RB / ('%s_rollback.sql' % stem)
        if not path.exists():
            continue
        rollback = COV.strip_comments(path.read_text())
        _readable, unreadable = COV.dynamic_ddl(rollback)
        for line, statement, digest in unreadable:
            text = statement_text(statement, rollback)
            if (stem, digest) in CLAIMS:
                kind = 'claimed'
            else:
                kind = 'restore' if is_restore(statement, rollback) else classify(text)
            rows[kind].append((stem, line, statement, digest, text, tags_for(stem, text)))
            files[kind].add(stem)
    seen_claims = {(stem, digest) for kind in rows for stem, _l, _s, digest, _t, _g in rows[kind]}
    stale = sorted(set(CLAIMS) - seen_claims)
    for stem, digest in stale:
        print('STALE CLAIM %s [%s]: no unreadable statement in this rollback has that hash any '
              'more; delete the claim' % (stem, digest))
    total = sum(len(v) for v in rows.values())
    print('unreadable EXECUTE statements: %d in %d rollback(s)\n'
          % (total, len(set().union(*files.values()))))
    for kind in ('remove', 'create', 'restore', 'claimed', 'unknown', 'data', 'neither'):
        print('  %-8s %3d statement(s) in %2d rollback(s)%s'
              % (kind, len(rows[kind]), len(files[kind]),
                 '' if show_all or kind in ('remove', 'create', 'restore', 'claimed', 'unknown')
                 else '   (hidden, --all)'))
    print()
    order = ('remove', 'create', 'claimed', 'restore', 'unknown') + (
        ('data', 'neither') if show_all else ())
    for kind in order:
        if not rows[kind]:
            continue
        print('== %s (%d) ==' % (kind.upper(), len(rows[kind])))
        for stem, line, statement, digest, text, tags in sorted(rows[kind]):
            if kind == 'claimed':
                claim_kind, note = CLAIMS[(stem, digest)]
                print('  %s line %d  [%s]  claimed: %s' % (stem, line, digest, claim_kind))
                print('    %s' % (statement if len(statement) <= 150 else statement[:147] + '...'))
                print('    claim rests on: %s' % note)
                continue
            tag = ('  [%s]' % ', '.join(tags)) if tags else ''
            print('  %s%s line %d  [%s]' % (stem, tag, line, digest))
            print('    %s' % (statement if len(statement) <= 150 else statement[:147] + '...'))
            note = reader_line(kind, text, statement, COV.strip_comments(
                (RB / ('%s_rollback.sql' % stem)).read_text()))
            if note:
                print('    reader: %s' % note)
        print()
    # A claim outliving its statement is the failure this registry can have, so it
    # is the one thing here that changes the exit code.
    if stale:
        print('\n%d stale claim(s): a claim no longer names a statement in its rollback'
              % len(stale))
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
