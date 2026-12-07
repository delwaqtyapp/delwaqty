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
3. The apply tool records the version in `schema_migrations` in the same
   transaction as the file (see "The applier" above); run that migration's
   harness locally against a fresh clone when one exists.

## Rolling back a migration

Rollback files live in `supabase/rollback/`, one per migration. None of them
writes `supabase_migrations.schema_migrations`: that table belongs to the apply
tool, and a rollback that edited it would fight the tool for one migration while
every other rollback stayed silent.

The consequence is worth stating plainly. After a rollback the environment still
records the version as applied. That is correct and the row stays: it is the record
that this version ran on this database, and a rollback reverses the schema, not the
history. A rollback that restores the schema and leaves the ledger saying "applied"
looks like success and behaves like a silent reversal.

Nothing prints that at you today, and an earlier version of this section said it did.
`scripts/run_rollback.sh` commits the file and its last line is
`run_rollback: committed <file>`: it does not run `tool/apply_migration.py
--rollback-aftermath`, so no `ACTION REQUIRED` notice appears after a rollback. Two
files print their own notice as their last statement, 892's rollback and 984's, and
the other 205 print nothing - their silence is not a statement that no follow-up is
needed. Until the wrapper gains the notice, the follow-up below is manual, and that
change is its own work with its own test, because a notice nobody has watched fire
is not automation.

Deleting the version row is not a recovery step, and it never did what it claimed.
Once the row is gone the applier reads the file as pending and then refuses it for
being at or below the registry high-water, so the deletion left a file that could
not be applied and a record of what ran that no longer existed. It is worse after an
unknown outcome, which is the case the notice exists for: the row is the only
evidence of whether the work landed.

What to do instead, in this order:

1. **The rollback must have finished clean.** The wrapper runs the file in one
   transaction with `ON_ERROR_STOP`, so a file that raises commits nothing and the
   schema is exactly what it was before the run: a failed rollback costs you the
   rollback, not half a schema. The exception is a connection that died at COMMIT,
   which the wrapper reports as an unknown outcome rather than a failure, and that
   is the case to investigate before running anything else.
   A file that runs to completion and restores the wrong shape is the other case,
   and a postcheck is what catches it. 39 of the 207 files under `supabase/rollback/`
   contain an `ASSERT` or a `$post$` block and 168 contain neither, so for those 168
   the transaction is the whole guarantee; 530 is one of them. Check the shape by
   name before deciding what to do next.
2. **Record the rollback** in `supabase_migrations.rollback_records`, with the
   version, when it ran, why, and who ran it. That table is how the next run knows
   a rollback happened at all: the registry row cannot say it, because the row
   correctly still says applied. `--verify` prints the records it finds.
3. **Go forward, not back through the ledger.** A change that has to go back on is
   re-applied as a new migration numbered above the high-water. That is the only
   route the applier accepts, and it keeps one row per version that ran.
4. **Never remove a row to clear an unknown outcome from an apply.** Unknown
   means the COMMIT may have landed. The tool prints the query that answers it,
   and the answer is either a row (applied) or no row (not applied). Deleting a
   row an apply wrote separates a schema change from its registry entry in the
   other direction, and the tool cannot detect that from the file.

Where a rollback becomes visible rather than inferred is `--verify`: it probes the
objects a file creates and reports `matches the recorded text, but objects it
creates are MISSING` for a row whose text still matches while its objects are gone,
which is what a rollback leaves behind. That verdict arrives with #1075. Until it
lands, `--verify` compares text only, so a rolled-back row with recorded text reads
as a match.

The other obvious design is to have the applier verify the database rather than
trust the row, so a rolled-back migration shows up as pending because its objects
are gone. It is the wrong direction, and the reason is worth keeping: object
presence is not a function of the migration. Later migrations legitimately drop and
replace objects, so a migration whose object is gone has not necessarily been
rolled back, and the applier would read a superseded migration as pending and re-run
a file written for a pre-state the database no longer has. Failing toward
re-application is the wrong direction for a file that can drop a guard or rewrite a
policy. The registry row is the record of what ran; what the database holds right
now is a separate question, and `--verify` is where it is asked.

If the ledger should ever be the rollback's, it is one change across every
rollback plus a contract with the apply tool, never a special case inside one
file.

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

## A re-creator carries the earlier composition forward

Two rules. The first is enforced today by review; the second is the one that costs nothing
until it is missing.

**The pin.** A migration that replaces a function body ships a pin of `md5(prosrc)` of the
body installed at its own number, computed from an install rather than from the file text.
It names the body its own number sees, not the body in the first file that ever carried the
function. A migration that replaces a body with no pin does not land.

**Carry the composition forward.** A file that re-creates a function an earlier file had
already composed onto must re-apply that earlier composition, not overwrite it. If it
overwrites, the earlier effect is discarded at apply time and silently: the earlier migration
committed, its postcheck asserted the body it installed, and the later file installs a fresh
body that nothing compares against the earlier one. Every check is green and the fix is gone.

Worked examples, all measured on 2026-12-07. They name files that are not on master: 983, 984,
985 and 1053 live on `feat/pos-stock-batches` (head `f36e40cb1` on 2026-12-07), and the numbers
are cited here because that branch is where the composition problem is visible.

1053 does it right. 983 injects two `set_config` pairs into `_pos_void_core` by anchor
replacement. 985 then re-creates the same function from production's body, which discards
them. 1053 does not rebuild the function from scratch: it pins the body 985 installs
(5d9080e5 / 4959), re-applies 983's two anchors to that text, and pins its own output
(8372914b / 5435). Those pins were derived by performing the same string operation the
migration performs, and the result matches a value measured independently on a rehearsal
database before the file existed. That agreement is what makes the derivation trustworthy
rather than a second opinion.

985 and 984 do it wrong. 985 re-creates `_pos_void_core` and `cashier_return_sale` from
bodies it assumes, and its postcheck asserts the body it just installed, so two green checks
sit over a lost fix. 984 re-creates `cashier_return_sale` and `cashier_return_undo` the same
way. Neither carries 983's composition forward, and 983's pins do not catch it, because 983
runs before them and its pins are satisfied at their own position. That is the shape of the
failure: every file passes, and the effect is gone.

Before writing a re-creator: name every function the file re-creates. For each, find every
migration between the function's original definition and your own number that touches it, and
read what each one did - a pin, an anchor replacement, a signature change. Carry them forward in
order. The highest-numbered one is not the baseline; it is the most recent edit, and starting
from it drops every edit below it that it did not itself re-apply. Re-apply the composition in
the order it happened, then pin the body installed at your own number. A re-creator that cannot
say which earlier files touched its functions is not ready to land.

## An insertion between a statement and its GET DIAGNOSTICS disarms the capture

`GET DIAGNOSTICS v_rows = ROW_COUNT` reports the row count of the last command that ran in the
block, not of the statement you meant. Insert anything between the two - a PERFORM, a
`set_config` pair, a log line - and the capture reports your insertion, which is usually zero or
one, and the branch it feeds goes dead. Nothing raises. The source still reads correctly. A test
that checks the branch is present still passes.

Worked example, 2026-12-07. The capture lives in `cashier_return_sale` and `cashier_return_undo`:
`1001_return_stock_rowcount.sql` puts `GET DIAGNOSTICS v_rows = ROW_COUNT` on the line after each
body's products UPDATE, at :294 and :453. 983 does not touch either of them. It injects its
`set_config` resets into `_pos_void_core` and `_price_order_line`, and neither of those bodies
carries a capture, which is the only reason 983 is harmless here. The trap belongs to the next
file that inserts into one of the two return bodies, or into any body 1001 later re-creates: put
the reset directly after the products UPDATE and the capture reads the PERFORM instead, the
zero/non-zero branch it feeds never fires, and nothing raises.

Before inserting anything into an existing body: find every `GET DIAGNOSTICS` in it, and place
the insertion after the capture rather than after the statement it captures. If the insertion has
to sit between them, the capture moves with it: the read has to follow the statement whose rows
it counts, so it goes below the insertion and the assertion that consumes it goes with it. An
insertion that leaves the old read where it was has not preserved the capture, it has re-pointed
it at the insertion.
