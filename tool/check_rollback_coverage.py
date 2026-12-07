#!/usr/bin/env python3
"""Prove that a migration's rollback removes what the migration creates.

check_rollback_sql.py proves a rollback parses. It cannot prove the rollback is
*complete*, and 749 shipped a rollback that left a cron job pointing at a
dropped function and a trigger pointing at a dropped trigger function. After
that rollback the cron errored every ten minutes and every assignment of a
captain to a non-batch cash order failed: the emergency path broke the exact
flow it exists for.

The check sweeps every migration that ships a rollback: a migration with a
rollback file is checked, and one without is out of scope rather than a failure.
The ten migrations that were already incomplete when the sweep landed are named
in BASELINE with what their rollback does not cover. That list is a debt
register, not a permission slip: it holds the gaps that existed before the
sweep, each described, and a new migration cannot enter it without an edit here
that a reviewer sees.

What is compared, per migration:
  - every function it creates (CREATE [OR REPLACE] FUNCTION public.x)
  - every trigger it creates (CREATE TRIGGER t)
  - every table it creates (CREATE TABLE [IF NOT EXISTS] public.t)
  - every cron job it schedules (cron.schedule('name', ...))
Each name must appear in the rollback outside comments. Columns added to
pre-existing tables are deliberately not compared: their rollback is a DROP
COLUMN in a table that stays, and the noise from inherited defaults would hide
the real gaps.

A rollback that refuses unconditionally is not coverage. It has the shape of a
rollback and none of the effect: every name it mentions is a name it never
touches, because the first statement stops the file. Counting its names would
report a batch as complete while one of its files cannot run at all, which is
the same defect as asking has_function_privilege and reading the answer as a
grant. So a file whose DO block is a bare RAISE EXCEPTION is reported as
"rollback present but refuses", is not counted as complete, and fails the gate
until the thing it is waiting for lands. It is deliberately not excusable
through BASELINE: an excuse is for a gap someone decided to live with, and this
is a file that does nothing.

Usage:
    python3 tool/check_rollback_coverage.py [migration...]
Exit 1 on the first migration with a gap.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIG = ROOT / 'supabase' / 'migrations'
RB = ROOT / 'supabase' / 'rollback'

# Migrations whose rollback was already incomplete when the sweep landed. Each entry names
# what its rollback does not cover. These are debts with an owner and a ticket, not
# exemptions: a migration not listed here and not complete fails the gate, and nothing new
# may be added to this dict without a reviewer seeing the reason.
#
# Every line below was produced by this checker, not by reading a rollback and guessing:
# run `python3 tool/check_rollback_coverage.py <stem>` to see it again.
BASELINE = {
    # EVERY ENTRY NAMES THE EXACT GAPS IT EXCUSES, one object per line, and nothing else in that
    # migration is excused. A new gap in a listed migration - a table it starts creating that its
    # rollback does not drop - is not covered by the entry and fails the gate. That is the
    # difference between a debt register and a place where a defect goes to be forgotten.
    #
    # TWO KINDS:
    #   'deliberate' - the rollback is complete for its purpose; the named objects are meant to
    #                  outlive an uninstall. The reason is the one written in the rollback's own
    #                  header. Read that header before changing the entry.
    #   'open'       - a real, unfixed gap, listed so the gate does not block every PR in the
    #                  repository while it waits for its own fix, NOT because it is accepted.
    #                  Every run prints these by name.
    '533_merchant_commission_wallet': ('deliberate',
        'the rollback header says it "keeps the new tables and rows (money history stays)"; the seven tables and append-only triggers it creates are that money history',
        {
            'function:_mwallet_append_only',
            'table:direct_handoffs',
            'table:merchant_commission_accounts',
            'table:merchant_commission_ledger',
            'table:merchant_commission_topups',
            'table:merchant_wallet_changes',
            'table:merchant_wallet_limits',
            'table:merchant_wallet_notices',
            'table:merchant_wallet_settings',
            'trigger:mcl_append_only',
            'trigger:mcl_no_truncate',
            'trigger:mwc_append_only',
            'trigger:mwc_no_truncate',
        }),
    '537_delivery_proof_hardening': ('deliberate',
        'the rollback restores the 531 bodies and keeps the access log because "audit evidence is never dropped", so its append-only function and triggers stay with it',
        {
            'function:_delivery_proof_log_append_only',
            'table:delivery_proof_access_log',
            'trigger:dpal_no_truncate',
            'trigger:dpal_no_update_delete',
        }),
    '604_platform_top_vulns': ('open',
        'REAL GAP, not an exception: the rollback reverses only 604 section 6b and the section 7 index re-keying, and says so in its own header - four functions 604 creates are left behind. Tracker: OPEN-604-ROLLBACK',
        {
            'function:_direct_commission_post',
            'function:create_reservation',
            'function:deliveries_view_update',
            'function:verify_whatsapp_otp',
        }),
    '606_egp_only_sweep': ('deliberate',
        'currency_606_backup is a one-time audit backup written before the currency relabel; the rollback restores the defaults and checks and neither creates nor drops a backup',
        {
            'table:currency_606_backup',
        }),
    '855_insurance_owner_adjust': ('deliberate',
        'the rollback header keeps insurance_adjustments and its append-only guards on purpose, because the table is the only record binding a posted correction to its request key and dropping it would reopen double posting after a reinstall',
        {
            'function:_trg_insurance_adjustments_append_only',
            'function:_trg_insurance_adjustments_no_truncate',
            'function:_trg_insurance_ceiling_owner_only',
            'table:insurance_adjustments',
            'trigger:ia_append_only',
            'trigger:ia_no_truncate',
            'trigger:ps_insurance_ceiling_owner_only',
        }),
    '910_704_repair_align_prod': ('deliberate',
        'the rollback says in capitals that it does not drop the two 910 snapshot tables, because they hold the only copy of the pre-repair column values',
        {
            'table:product_selling_units_910_backup',
            'table:products_910_unit_columns_backup',
        }),
}


def sweep_targets() -> list:
    """Every migration that ships a rollback. A migration with no rollback file is out of
    scope: this checker answers "is the rollback complete", not "is there one"."""
    return sorted(p.stem for p in MIG.glob('*.sql') if (RB / f'{p.stem}_rollback.sql').exists())


CREATE_FN = re.compile(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([a-z0-9_]+)', re.I)
CREATE_TRG = re.compile(r'CREATE\s+TRIGGER\s+([a-z0-9_]+)[\s\S]{0,600}?\bON\s+public\.([a-z0-9_]+)', re.I)
CREATE_TBL = re.compile(r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?public\.([a-z0-9_]+)', re.I)
CREATE_CRON = re.compile(r"cron\.schedule\(\s*'([a-z0-9_-]+)'", re.I)
# Two forms unschedule a job. The literal call `cron.unschedule('name')` is the obvious one;
# the other is the row form, `PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname =
# 'name'`, which several rollbacks here use because it survives a job that was renamed or
# scheduled twice. The first version of this checker matched only the literal and reported
# three correct rollbacks as incomplete - a false GAP is as bad as a missed one, because it
# teaches the reader to edit the rollback until the regex is satisfied.
UNSCHEDULE = re.compile(
    r"cron\.unschedule\(\s*'([a-z0-9_-]+)'"
    r"|cron\.unschedule\(\s*jobid\s*\)[\s\S]{0,200}?jobname\s*=\s*'([a-z0-9_-]+)'",
    re.I,
)


def unscheduled_names(rb: str) -> set:
    out = set()
    for a, b in UNSCHEDULE.findall(rb):
        out.add(a or b)
    return out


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
                out.append(sql[i:])
                i = n
            else:
                # The body is kept, but its comments are stripped first: a
                # function name that appears only in a -- comment inside a DO
                # block is not coverage. Without this, a rollback whose whole
                # body is a commented-out name passed the gate.
                out.append(tag + strip_comments(sql[i + len(tag):j]) + tag)
                i = j + len(tag)
        else:
            out.append(sql[i])
            i += 1
    return ''.join(out)


DO_BLOCK = re.compile(r'\bDO\s+(\$[A-Za-z_0-9]*\$)([\s\S]*?)\1', re.I)
RAISE_MSG = re.compile(r"RAISE\s+EXCEPTION\s+'((?:[^']|'')*)'", re.I)


def words(body: str):
    """The keywords of a PL/pgSQL body with their offsets, skipping quoted text.

    Quoted text is skipped because it is not code: a message that says RAISE EXCEPTION is a
    message, and a dynamic statement is a string until it runs."""
    out = []
    i, n = 0, len(body)
    while i < n:
        ch = body[i]
        if ch == "'":
            j = i + 1
            while j < n:
                if body[j] == "'" and j + 1 < n and body[j + 1] == "'":
                    j += 2
                    continue
                if body[j] == "'":
                    break
                j += 1
            i = j + 1
            continue
        if ch == '$':
            m = re.match(r'\$[A-Za-z_0-9]*\$', body[i:])
            if m:
                tag = m.group(0)
                j = body.find(tag, i + len(tag))
                i = n if j < 0 else j + len(tag)
                continue
        m = re.match(r'[A-Za-z_][A-Za-z_0-9]*', body[i:])
        if m:
            out.append((m.group(0).upper(), i))
            i += m.end()
            continue
        i += 1
    return out


def unconditional_refusals(sql: str) -> list:
    """Every RAISE EXCEPTION in this rollback that nothing guards.

    A raise is guarded when it sits inside an IF, LOOP or CASE block, or inside an
    EXCEPTION WHEN handler - the handler only runs after an error, so it is a failure path,
    not a refusal. Everything else is a file that stops before its first real statement, and
    every name below the raise is a name the file never reaches.

    The detector errs toward silence on purpose. A CASE expression opens without a matching
    END CASE, which can only make a block look deeper than it is, and a false "refuses" would
    teach whoever hits it to delete the guard instead of fixing what it guards."""
    found = []
    for m in DO_BLOCK.finditer(sql):
        body = m.group(2)
        toks = words(body)
        if not any(w == 'BEGIN' for w, _ in toks):
            continue
        i = next(k for k, (w, _) in enumerate(toks) if w == 'BEGIN') + 1
        stack = ['BLOCK']
        handler = False
        while i < len(toks):
            w, pos = toks[i]
            nxt = toks[i + 1][0] if i + 1 < len(toks) else ''
            if w == 'END' and nxt in ('IF', 'LOOP', 'CASE'):
                if stack and stack[-1] == nxt:
                    stack.pop()
                i += 2
                continue
            if w == 'END':
                # A bare END closes whatever is open: a compound block, or a CASE expression,
                # which has no END CASE and would otherwise leave the detector believing it is
                # still inside a guard.
                if len(stack) > 1:
                    stack.pop()
            elif w == 'BEGIN':
                stack.append('BLOCK')
            elif w in ('IF', 'LOOP', 'CASE'):
                stack.append(w)
            elif w == 'EXCEPTION' and nxt == 'WHEN':
                handler = True
            elif w == 'RAISE' and nxt == 'EXCEPTION' and len(stack) == 1 and not handler:
                msg = RAISE_MSG.search(body[pos:pos + 600])
                found.append(msg.group(1).replace("''", "'") if msg
                             else 'RAISE EXCEPTION % (message in a variable)')
            i += 1
    return found


def rollback_refusal(stem: str):
    """The refusal message when this migration's rollback refuses unconditionally, else None."""
    rb_path = RB / f'{stem}_rollback.sql'
    if not rb_path.exists():
        return None
    found = unconditional_refusals(strip_comments(rb_path.read_text()))
    return found[0] if found else None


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
        if job not in unscheduled_names(rb):
            gaps.append(f'{stem}: cron job {job} is scheduled and never unscheduled')
    return gaps


def gap_key(line: str) -> str:
    """The identity of one gap: what kind of object, and its name. The baseline excuses exact
    identities, so a migration that starts leaking a new object cannot hide behind an entry."""
    msg = line.split(': ', 1)[1] if ': ' in line else line
    if msg.startswith('function '):
        return 'function:' + msg.split()[1]
    if msg.startswith('trigger '):
        return 'trigger:' + msg.split()[1]
    if msg.startswith('table '):
        return 'table:' + msg.split()[1]
    if msg.startswith('cron job '):
        return 'cron:' + msg.split()[2]
    return 'other:' + msg


def vanished_rollbacks(base_ref: str) -> list:
    """Rollbacks present at base_ref and absent here, whose migration is still here.

    This is the one thing a sweep loses that a hand-kept list caught by accident: delete a
    rollback, keep its migration, and the sweep simply stops checking that migration while the
    job stays green. The information needed to catch it is in the diff, not in a list, so the
    check is a diff and it cannot go stale."""
    import subprocess
    try:
        out = subprocess.run(['git', 'ls-tree', '--name-only', base_ref, 'supabase/rollback/'],
                             capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return [f'{base_ref}: could not list supabase/rollback at the base ref. That is not a pass - '
                f'the rollback-presence check did not run; check the checkout and the ref.']
    problems = []
    for path in out.split():
        name = Path(path).name
        if not name.endswith('_rollback.sql'):
            continue
        if (RB / name).exists():
            continue
        stem = name[:-len('_rollback.sql')]
        if (MIG / f'{stem}.sql').exists():
            problems.append(
                f'{path} existed at {base_ref} and is gone here, while supabase/migrations/{stem}.sql '
                f'is still in the tree. Deleting a rollback does not retire the migration it undoes - '
                f'delete the migration too, or restore the rollback.'
            )
    return problems


def self_test() -> int:
    """The two properties that are easy to get wrong, tested rather than argued."""
    failures = 0
    cases = [
        # A bare cron.unschedule(jobid) with no jobname predicate unschedules every job in the
        # database. It must NOT count as coverage for any named job.
        ('bare unschedule is not coverage',
         "DO $$ BEGIN PERFORM cron.unschedule(jobid) FROM cron.job; END $$;", set()),
        ('predicate form is coverage',
         "PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'x-sweep';", {'x-sweep'}),
        ('literal form is coverage', "SELECT cron.unschedule('x-sweep');", {'x-sweep'}),
    ]
    for label, sql, want in cases:
        got = unscheduled_names(sql)
        ok = got == want
        failures += 0 if ok else 1
        print('self-test %s: %s (want %r, got %r)' % ('ok' if ok else 'FAIL', label, want, got))
    key_cases = [
        ('function _f is created and never removed or restored', 'function:_f'),
        ('trigger t on public.x is created and never dropped, and its table survives', 'trigger:t'),
        ('table x is created and never dropped', 'table:x'),
        ('cron job j is scheduled and never unscheduled', 'cron:j'),
    ]
    for line, want in key_cases:
        got = gap_key('stem: ' + line)
        ok = got == want
        failures += 0 if ok else 1
        print('self-test %s: gap key %r -> %s' % ('ok' if ok else 'FAIL', line[:40], got))
    refusal_cases = [
        # A DO block whose body is one RAISE EXCEPTION refuses the file: every name below it
        # is dead, so the file must not be counted as coverage.
        ('bare DO raise refuses',
         "DO $u$ BEGIN RAISE EXCEPTION '1055 rollback: not usable yet'; END $u$;", True),
        # The same raise inside an IF is a condition, not a refusal: the file runs whenever the
        # condition holds, which is what a guarded rollback is for.
        ('IF-guarded raise is not a refusal',
         "DO $u$ BEGIN IF v_x <> 1 THEN RAISE EXCEPTION 'nope'; END IF; END $u$;", False),
        # Nested IFs: the first END IF closes the inner one, and the raise was never unguarded.
        ('nested IF guard is not a refusal',
         "DO $u$ BEGIN IF a THEN IF b THEN RAISE EXCEPTION 'x'; END IF; END IF; END $u$;", False),
        # A raise in a string is text, and a checker that reads text as code invents refusals.
        ("raise in a string is not a raise",
         "SELECT 'RAISE EXCEPTION ''nope''';", False),
        # A handler raise runs only after an error. 449 and 556 both raise this way inside a
        # loop, and calling that a refusal would have failed two correct rollbacks.
        ('raise in an EXCEPTION handler is not a refusal',
         "DO $u$ BEGIN BEGIN EXECUTE 'x'; EXCEPTION WHEN OTHERS THEN RAISE EXCEPTION 'failed: %', SQLERRM; END; END $u$;",
         False),
        # The raise after the guard's END IF is not guarded by it.
        ('raise after END IF refuses',
         "DO $u$ BEGIN IF v_x = 1 THEN NULL; END IF; RAISE EXCEPTION 'not usable'; END $u$;", True),
        # Nor is one after a loop.
        ('raise after END LOOP refuses',
         "DO $u$ BEGIN FOR r IN SELECT 1 LOOP NULL; END LOOP; RAISE EXCEPTION 'not usable'; END $u$;", True),
        # A CASE expression has no END CASE, so the detector must not read it as a block.
        ('raise after a CASE expression refuses',
         "DO $u$ BEGIN PERFORM CASE WHEN a THEN 1 ELSE 2 END; RAISE EXCEPTION 'nope'; END $u$;", True),
    ]
    for label, sql, want in refusal_cases:
        got = bool(unconditional_refusals(sql))
        ok = got == want
        failures += 0 if ok else 1
        print('self-test %s: %s (want refuses=%r)' % ('ok' if ok else 'FAIL', label, want))
    total = len(cases) + len(key_cases) + len(refusal_cases)
    print('self-test: %d of %d cases ok' % (total - failures, total))
    return 1 if failures else 0


def main(argv):
    import argparse
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('migration', nargs='*')
    ap.add_argument('--base-ref', default=None,
                    help='also fail when a rollback present at this ref is gone while its migration is not')
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args(argv[1:])
    if args.self_test:
        return self_test()

    targets = args.migration or sweep_targets()
    failures = []
    deliberate = []
    open_gaps = []
    for stem in targets:
        refusal = rollback_refusal(stem)
        if refusal is not None:
            print(f'{stem}: rollback present but refuses - {refusal}')
            failures.append(f'{stem}: rollback present but refuses: {refusal}')
            continue
        gaps = check(stem)
        if not gaps:
            print(f'{stem}: rollback covers every created object')
            continue
        entry = BASELINE.get(stem)
        if entry:
            kind, reason, excused = entry
            new_gaps = [g for g in gaps if gap_key(g) not in excused]
            if not new_gaps:
                (open_gaps if kind == 'open' else deliberate).append((stem, reason, len(gaps)))
                print(f'{stem}: {kind.upper()} - {reason} ({len(gaps)} named gap(s), no new ones)')
                continue
            failures.extend(new_gaps)
            print(f'{stem}: {kind.upper()} entry does not cover {len(new_gaps)} new gap(s) - '
                  f'the entry excuses {len(gaps) - len(new_gaps)} named object(s) and this is not one of them')
            continue
        failures.extend(gaps)

    if args.base_ref:
        failures.extend(vanished_rollbacks(args.base_ref))

    for line in failures:
        print('GAP ' + line, file=sys.stderr)
    checked = len(targets)
    refusing = sum(1 for f in failures if 'rollback present but refuses' in f)
    summary = (f'rollback coverage: {checked - len(deliberate) - len(open_gaps) - refusing} complete, '
               f'{len(deliberate)} deliberate, {len(open_gaps)} open gap(s)')
    if refusing:
        summary += f', {refusing} refusing'
    if open_gaps:
        summary += ' - open: ' + ', '.join(stem for stem, _, _ in open_gaps)
    print(summary, file=sys.stderr)
    if failures:
        print(f'{len(failures)} unexplained gap(s) - these are not covered by BASELINE and fail the gate',
              file=sys.stderr)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
