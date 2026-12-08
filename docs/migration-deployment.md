# Migration deployment procedure

How migrations reach an environment, and how to keep the history honest.
All state claims below were verified read-only against the live
management API on 2026-11-25.

## Before applying anything: identify the environment

Run read-only:

    SELECT version FROM supabase_migrations.schema_migrations ORDER BY version;

and classify:

- **No `434` row** (prod: `bttnlkmwhorjamzemwda`): the standard pending
  chain below applies.
- **Has a `434` row** (staging: `adcgqoccrgauqdoplsgg`): 442 and 443
  both abort there by design (442 pins the 393-era guard body, which
  434 already replaced; 443 aborts on the existing
  `whatsapp_otp_number` column). Do NOT force. The supported repair is
  a rebuild from `000_baseline.sql` + the full chain (excluding
  SUPERSEDED versions), since a 434-applied environment has diverged
  from the canonical history anyway. See "Staging" below.

## The applier: `tool/apply_migration.py`

Production was advanced by `apply_one.py`, a file that was never in this
repository. What it did was reconstructed from the database on 2026-12-06;
`tool/apply_migration.py` is that behaviour with the guarantees the
reconstruction could not show.

### What the registry actually is

    supabase_migrations.schema_migrations
      version     text NOT NULL, PRIMARY KEY
      statements  text[]
      name        text

Read from production on 2026-12-06: 557 rows, no duplicate versions, the
primary key on `version`, and no column recording when or by whom a row was
written. Two conventions sit in it:

- the 295 rows backfilled by 212 use `version` = the whole file stem
  (`001_initial_schema`) and `name` = the stem without its number;
- the 262 rows from 357 upward use the CLI's shape: `version` = the number
  alone (`877`), `name` = the whole stem (`877_insurance_release_lock_order`).

240 rows carry the applied file text in `statements`, as a single element,
byte for byte minus the file's trailing newline: 675 is stored as 9746 bytes
with md5 `3934eac7e0e27642d9d6d57edc316225`, which is the repository file with
its final newline removed. The 22 rows from 676 upward carry no `statements`,
so for those there is nothing left to compare a file against.

That absence is not a passed check. A version with no recorded text cannot be
verified at all, and `--verify` says exactly that for it ("recorded, no text
kept") rather than reporting a match. Do not read a clean verify run over those
versions as evidence that the file is the one that was applied: for 357, 430,
431, 471, 676, 681, 687, 690, 691, 692, 693, 704, 706, 708, 726, 744, 749,
757, 789, 849, 853 and 877, nobody can say.

`max(version)` is not the high-water. As text, `877` sorts above `675` and
below `945_x`, so the high-water has to be computed from the digits.

### What it guarantees

- One file, one transaction, with the registry row written inside it. The
  INSERT is the last statement before COMMIT, so a schema change and its row
  cannot disagree: a failure anywhere rolls both back, and a commit leaves
  both. A half-applied migration is not a state this tool can produce.
- The high-water and the already-recorded check are repeated inside the
  transaction, not only before it, so two operators running at once cannot
  both apply one version.
- After any failure the tool asks the database whether the row landed instead
  of inferring it from an exit code, and names one of three states: nothing
  applied, applied and recorded, or outcome unknown because the database could
  not be asked.

### Usage

    # Plan only. Reads the registry, prints what would happen, writes nothing.
    tool/apply_migration.py --target postgresql://... supabase/migrations/878_x.sql

    # Apply, restating the versions on purpose.
    tool/apply_migration.py --target postgresql://... --apply --confirm 878 \
      supabase/migrations/878_x.sql

    # Same, through the management API, on a machine with no psql.
    SUPABASE_ACCESS_TOKEN=... tool/apply_migration.py --target project:bttnlkmwhorjamzemwda \
      --apply --confirm 878 supabase/migrations/878_x.sql

    # Do the files still match the text recorded for them? Read-only, and the
    # check that would have caught the substituted apply of 704.
    tool/apply_migration.py --target ... --verify supabase/migrations/*.sql

    tool/apply_migration.py --self-test

There is no default target, no fallback to `DATABASE_URL` or
`SUPABASE_DB_URL`, and no write without `--apply --confirm`. A run that ends
without `--apply` is a plan. `--print-sql` shows the exact transaction.

### What it refuses

- a number at or below the recorded high-water. Production is at 877 while
  master is at 945, so this is not a formality: it means a skipped migration
  cannot be slipped in under the current history. A repair for a skipped
  number is a new migration at the top, the way 910 is a renumbered 752;
- a version already in the registry;
- a file whose text differs from what is recorded for its version (`--verify`);
- a file that is not the one on `origin/master`, or that differs from it in the
  working tree, because applying an unmerged or edited file is how 704 reached
  production with two expressions substituted;
- a file with its own top-level BEGIN, COMMIT, ROLLBACK, END or ABORT, or with
  a psql meta-command;
- a target that does not name both a host and a database.

### Before the first real use

There is no restore point: the organisation is on the Free plan, the backups
page is empty and no dump exists, so anything applied to production today
cannot be undone. Take a dump first (`.github/workflows/nightly-pg-dump.yml` is
written and disabled until its secrets exist) and restore it into a scratch
database before applying anything.

Two gaps in the dump tool itself, recorded here so nobody plans a recovery on the assumption that a
restore from it is complete. `tool/shape_dump.py` emits no `GRANT` or `REVOKE` statements at all, so
a database built from its output has the objects and none of the table privileges for
`authenticated` or `anon`. And its auth schema is a six-column stub against production's
thirty-five, with no auth triggers, so `handle_new_user` never fires and a signup produces no
`public.users` row. Objects and function bodies come back; permissions and auth do not. That is
enough to rehearse a migration against production's shapes and not enough to recover from a loss,
and the tool has to close both before this section can stop saying there is no restore point.

## Applying

1. Apply pending files from `supabase/migrations/` in version order,
   one at a time. `supabase/migrations/` never contains a superseded
   version; archived superseded files live in `supabase/superseded/`
   (see `SUPERSEDED.txt`).
2. Every migration is self-guarding: preconditions (pinned md5s of the
   live functions it replaces, column-absence checks) abort BEFORE any
   mutation when the live state drifted. An abort means stop and
   reconcile, never force.

   A guard must ask whether the live object IS the body it is entitled to
   replace, and answer with the exact md5 and length. A guard written as "does
   the source mention X" answers a different question from the one it was asked,
   and it fails open - which is the only failure mode that matters in a
   migration. Two lines, in this order: exact md5 and length to skip, saying by
   name that the installed body is already this migration's; a mention without a
   match to refuse, naming the live hash and the expected one so an operator sees
   the drift; the apply path untouched.

   Three cases on 2026-12-08 produced this rule, and the third is the one that
   proves it rather than illustrating it:
   - 1160: a skip that tested the wallet trigger's source for `withdrawn_at`
     anywhere. A body that merely named the column would have been treated as
     already done, and the postcondition that verifies the installed md5 never
     runs on that path, because nothing was applied;
   - 1161: the same shape in the incremental pull's tombstone comparison;
   - 1135 replaces `products_stock_accounting` whole, and its pre-image gate
     skipped the entitlement assertion when the live body carried the new
     derivation anywhere - then went on to `CREATE OR REPLACE` it. A drifted body
     carrying that fragment would have been replaced with the entitlement never
     checked. A skip written to be careful became the thing that removed the
     check.

   A test that asserts a guard held is only a test if assertions are on:
   `ASSERT` in a plain psql file does nothing unless `plpgsql.check_asserts` is
   set, and the CI step forces it through `PGOPTIONS` for every file. A file of
   asserts that run nowhere is the same defect as a guard that answers the wrong
   question - it reports success having checked nothing.

   Every measured claim about database behaviour carries the server version it
   was measured on. Where CI and production differ, the measurement on the
   production version decides.

   Three cases on 2026-12-08 produced this rule, and in each one the missing
   version was what made the claim false rather than merely imprecise:
   - a preflight of the form `to_regclass(...) IS NOT NULL AND
     has_table_privilege(...)` was reported to raise 42P01 where the table was
     absent. On 16.2 it answers false. The unguarded call that does raise was a
     different one, one block away;
   - `DROP POLICY IF EXISTS ... ON <missing table>` emits a notice and skips on
     16.2, and raises 42P01 on 17.11 and 17.12. The guard around it is load-
     bearing on the servers the migration runs against and unnecessary on the
     CI database - so CI cannot verify that guard, and only the measurement does.
3. The apply tool records the version in `schema_migrations` in the same
   transaction as the file (see "The applier" above); run that migration's
   harness locally against a fresh clone when one exists.

## Rolling back a migration

Rollback files live in `supabase/rollback/`, one per migration. None of them
writes `supabase_migrations.schema_migrations`: that table belongs to the apply
tool, and a rollback that edited it would fight the tool for one migration while
every other rollback stayed silent.

The consequence is worth stating plainly. After a rollback the environment still
records the version as applied, so the pending-only procedure above will not
re-apply it, and the migration's effect never comes back on its own. The operator
removes the version row before the next deployment. 892's rollback prints that step
as an `ACTION REQUIRED` notice at the end, because a rollback that restores the
schema and leaves the ledger saying "applied" looks like success and behaves like
a silent reversal. The other rollback files print nothing, so their silence is not
a statement that no ledger action is needed.

That manual step has an order and a precondition, and both matter:

1. **The rollback must have finished clean.** Every file in `supabase/rollback/`
   verifies the state it restored before it ends. A run that raised, or that
   stopped on a verification, leaves the schema between the two shapes; removing
   the row then makes the next deployment apply a migration whose effects are
   partly still there, which is the half-applied state the applier exists to
   make impossible.
2. **Only then remove the row, as its own statement, and read the count:**

       DELETE FROM supabase_migrations.schema_migrations WHERE version = '892';

   `DELETE 1` is the only answer that means the operator changed something.
   `DELETE 0` means the row was already gone, and someone should ask why.
3. **Never remove a row to clear an unknown outcome from an apply.** Unknown
   means the COMMIT may have landed. The tool prints the query that answers it,
   and the answer is either a row (applied) or no row (not applied). Deleting a
   row an apply wrote separates a schema change from its registry entry in the
   other direction, and the tool cannot detect that from the file.

If the ledger should ever be the rollback's, it is one change across every
rollback plus a contract with the apply tool, never a special case inside one
file.

Two ways a rollback file does its work and then loses it, both found in 1150
while it was in review:

1. **A closing measurement that resolves a name the restore loop is written to
   tolerate.** 1150's loop skips a relation that is not there, and then its last
   statement called `has_table_privilege('anon', 'public.service_reviews',
   'select')` and cast `'public.restaurant_settings'::regclass` directly. On a
   database missing either relation the file raised 42P01 on that line, after the
   loop had made its restores. Read a name through `to_regclass` and report
   `absent`: a measurement that cannot run on the shape the loop exists to
   tolerate is not a measurement.
2. **Work that relies on the runner for its atomicity.** The raise above discarded
   1150's restores only because the whole file is one `DO` block. Written as
   separate top-level statements it would have committed the restore and then
   failed on the report, which is the half-restored state described above. The
   runner's single transaction with `ON_ERROR_STOP` makes a file safe under the
   runner; a `psql -f` by hand does not, and a file that is one block does not
   depend on either.

The same shape appears in a preflight: `A AND B` where `B` raises on exactly the
case `A` was meant to exclude. `to_regclass(x) IS NOT NULL AND
has_table_privilege('anon', x, 'select')` answered false in the one place it was
tested, so this is not a failure that reproduces on demand - but SQL does not
promise that `AND` short-circuits, and `has_table_privilege(text, ...)` does
raise 42P01 on a name that is not there. Read the privilege through `pg_class`
with the `to_regclass` check as its filter, so the guard is structural rather
than a property of one server's evaluation order.

## Verified unapplied set on prod (2026-11-25)

Reconciled version-by-version against `schema_migrations` (338 applied
versions), not by maximum, because history has skipped migrations
before (434 itself was skipped by prod).

Pending release chain, in dependency order:

    438 → 439 → 440 → 441 → 442 → 443

- 438 (`service_category_alias_canonicalization`): independent.
- 439 (`username_login_identifier`): case-insensitive username login.
- 440 (`auth_login_identifier`): depends on 439 — its server-side
  resolution replaces the client-side lookup flow 439 introduced.
- 441 (`login_identifier_no_email`): depends on 440 — it changes
  `auth_login_resolve_email`, which 440 creates.
- 442 (`shop_staff_core`): after 441 (numeric chain order; no shared
  objects). DARK, flag-gated; apply only on an explicit owner order.
- 443 (`whatsapp_otp_number_rebased`): strictly after 442 — it pins
  the 442 guard body and replaces it with one covering both
  `feature_flags` and `whatsapp_otp_number`.

Not in the chain:

- `000_baseline.sql`: fresh-environment bootstrap only; never applied
  to prod (prod's history starts at `001_initial_schema`).
- `301_geo_seed_01` … `326_geo_seed_26`: idempotent (`ON CONFLICT DO
  NOTHING`) region seeds generated FROM live prod (2026-11-21). Prod
  never recorded them in `schema_migrations` but already carries the
  data (`regions` = 6157 rows, verified 2026-11-25). Applying them is
  a safe no-op; skipping them changes nothing. Excluded from the
  release chain either way.
- `434_whatsapp_otp_number.sql`: SUPERSEDED, archived at
  `supabase/superseded/`. Never apply; apply 443 instead.

## Staging

Staging (`adcgqoccrgauqdoplsgg`) has 434 applied (verified 2026-11-25;
its applied history is short and divergent — 22 versions). It is not a
mirror of prod. Until it is rebuilt from `000_baseline.sql` + the full
chain, it cannot take 442 or 443, and results from it do not represent
the prod apply path. Rebuild when a faithful staging mirror is needed;
there is no supported incremental repair for a 434-applied
environment.

## Migration numbers and the filename walk

Numbers are decimal and compared as numbers everywhere that applies a migration:
`tool/apply_migration_chain.py` sorts on the integer prefix and refuses a chain that is
not ascending, and `tool/apply_migration.py` takes its high-water from the digits of
`version` cast to bigint. There is no ceiling at 999. The next number is the highest on
master plus one, skipping numbers claimed by open PRs.

The one place a migration number is read as text is the Supabase CLI's own walk:
`supabase db start` reads `supabase/migrations` in filename order, and in that order
`1000_x.sql` sits between `000_baseline.sql` and `215_y.sql`. `tool/start_local_db.sh`
keeps it away from the files - it moves every `*.sql` into a temp directory, starts the
CLI against an empty directory, puts the files back, and applies them with
`tool/apply_migration_chain.py`. `tool/check_migration_numbers.py` fails if a workflow
runs `supabase db start` itself, or if the start script stops invoking the chain tool.

That leaves one way to hit the walk: running `supabase db start` by hand in a checkout.
The guard reads workflows and the start script, not a terminal. If you need the local
stack, run `tool/start_local_db.sh`; do not run the CLI directly, because a four-digit
migration will be applied in the wrong place and the failure is silent - the schema
builds, with the newer migration's objects missing behind it.

Restoring the CLI walk would require either renumbering every four-digit migration or
replacing the walk, and neither is worth doing while the chain applier is the only path
that writes a database.
