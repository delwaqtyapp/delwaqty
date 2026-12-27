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

- a number at or below the recorded high-water. Production's registry
  high-water is 1422 (measured 2026-12-26 over 731 rows, read-only) while master's top
  is 1425, so this is not a formality: it
  means a skipped migration cannot be slipped in under the current history.
  Both figures are copies: the high-water is stated with its source and its
  measuring read in `docs/MIGRATION_NUMBERS.md` (THE LINE), and the tree top is
  derived there by a command rather than typed. `tool/check_migration_numbers.py`
  fails when this line and that ledger disagree, because a number in a document
  no checker reads is how this one came to say 877 while production was at 1406 at the time. A repair for a skipped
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
   **Skip every version listed under "Deliberately deferred" below.** That
   list is part of this procedure, not a note about it: as of 2026-12-06 it
   holds `851_wallet_accounting.sql`, which stays unapplied until its second
   half exists. Do not apply it because it is present in the directory, and do
   not apply it because it is the next number in order.
   Under `supabase db push` the skip is the default and needs no flag: 851 sits
   below prod's highest applied version (877, read 2026-12-06), and `push` only
   reaches versions missing from `schema_migrations` when `--include-all` is
   passed - which nothing in this repository passes, and which must not be
   passed while a deferred version sits below the high-water mark. A hand-run
   apply skips it by not typing its filename. Either way, record the deferral
   in the deployment log, so the next operator can tell "skipped on purpose"
   from "forgotten".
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

## Deliberately deferred (2026-12-06)

`851_wallet_accounting.sql` is deferred on purpose. This is the decision, not an
omission: it is unapplied on prod and it stays unapplied until its second half
exists.

- It is the first half of the wallet screen: bucket tags on the five ledgers, and
  the read views and RPCs `my_wallet_summary`, `my_day_movement`,
  `_wallet_resolve_account` and `_pay_shop_cancel_compensation`. Its own header
  names the second half as waiting for 881 and the cancel-path seam: the
  compensation writers, and any change to `_record_order_settlement`,
  `_direct_commission_post`, `_749_post_remittance_commissions` and
  `_cashier_cancel_delivery_core`.
- **It is not views only, and the difference is money.** 851 also replaces
  `_cashier_cancel_delivery_core` with a body that calls
  `_pay_shop_cancel_compensation` (851:622-644; the call is inserted exactly
  once, guarded by a count assertion), and that function writes a
  `driver_earnings` row of type `cancellation_compensation`. It pays when the
  order is `cancelled` with a positive `delivery_fee`, the latest ride for the
  order exists and its `started_at IS NULL` (accepted, not started), and a
  driver is known from `ride.driver_id` or `delivery_batches.driver_id`
  (851:582-613), inserting `ON CONFLICT DO NOTHING`. Applying 851 therefore
  changes live cancel behaviour on the cashier path; the read objects being
  unread is not evidence that 851 is inert.
- **A rollback keeps that money.** 851's rollback header states it: rows of
  type `cancellation_compensation` "are real money movements and are NOT
  deleted". A rollback un-hooks the cancel path and leaves every compensation
  already paid, so it is not a refund and must not be described as one.
- Apart from that hook, nothing live calls the four read objects: they appear
  only in 851 itself, its rollback and its pgTAP test; no other migration and
  no app code in this repository references them. Applying the read side alone
  would add views nothing reads - which is why the hook and the read side ship
  together or not at all.
- It is self-contained: no other migration references the objects it creates, so
  leaving it unapplied holds nothing else back.

What reopens the decision: 881 landing, or the cancel-path seam being cut, which
is when the read side starts answering a screen a person can open.

## Staging

Staging (`adcgqoccrgauqdoplsgg`) has 434 applied (verified 2026-11-25;
its applied history is short and divergent — 22 versions). It is not a
mirror of prod. Until it is rebuilt from `000_baseline.sql` + the full
chain, it cannot take 442 or 443, and results from it do not represent
the prod apply path. Rebuild when a faithful staging mirror is needed;
there is no supported incremental repair for a 434-applied
environment.

## A postcheck must be able to fail

**Assert about the input, not the output: the output is the thing the file itself
writes.** One sentence, and the three rules below all follow from it.

A migration's postcheck exists to prove the migration did its work. A postcheck that
asserts a property already true of the body before the file ran cannot do that: it goes
green whether the file changed the body or did nothing at all, and a silent no-op then
looks exactly like a fix. Two mechanical rules follow.

1. **Assert a property your own change produces**, never one the pre-image already
   satisfies. If the assertion would pass against the body you are about to replace, it
   is not a postcheck.
2. **Count the line you are about to consume, not the line you are about to write.** A
   presence check on the after state goes green whether or not the surgery landed; a
   count of the before line refuses when the ground has moved under it. The 925 lane
   found this the hard way: its sixth surgery only failed safe because it counted the
   before line, and a presence check on the after state would have gone green and
   silently undone 1170.

**A file that creates the function outright has no pre-image, and its body token checks cannot be
attributed to the migration.** The weaker claim is the true one, and it is worth stating in full
because the stronger one is tempting: an assertion on text the file itself writes can still go red if
that text is wrong or missing, so it is not a check that cannot fail. What it cannot do is tell a
migration that changed something from a migration that changed nothing, because the only body in play
is the one the file writes - a green there says the file's own text contains the token, not that the
migration did its work. 789 was the tree's one finding of that class: five assertions about text the
file itself writes. The repair is to delete them and assert what the catalog decides - existence, the
grants, `prosecdef`, the pinned `search_path` - not to invent a pre-image the chain does not have. A
`pg_get_functiondef` capture inside the block does not help: the check resolves a pre-image from the
tree, so only a token some earlier file emits can make a body assertion attributable. **A missing
pre-image is a signal about what an assertion is reading. It is not a proof about whether the
assertion would catch a regression, and it must not be read as one.**

`tool/check_postcheck_tokens.py` is the first rule made mechanical: it resolves the
pre-image of every function body a postcheck reads, and reports each assertion as
detecting a change, checking the file's own output, satisfied before (a refusal), out of
reach (a question it cannot answer), or a precondition. `.github/workflows/postcheck-token-guard.yml`
blocks on exit 1 and warns on exit 2.

**Scope, stated here so the output and this page agree.** The guard considers a `DO` block that
names itself a postcheck, by the word "postcheck" or the tag `$postcheck$`. On master at
`698584352` that is 90 blocks, 62 of them among the 191 that fetch a function body, so 129 blocks
that fetch a body are **out of scope rather than clean**. The coverage line says so on every run:
how many blocks the tree has (683), how many fetch a body (191), how many were considered (90), how
many fetching blocks were not (129), and how many considered blocks yielded no assertion the tool
could read (23). **The first line of every run says the same thing before it says any finding** -
`scope: ... examined 62 of the 191 that fetch a function body. 129 block(s) that fetch a body were NOT
examined - nothing below is a statement about them; --discover all examines every one` - because a
census printed under the findings is technically complete and practically misleading. A block it
cannot read is counted as out of reach and exits 2, never as a block with nothing wrong in it.
**Every count in this paragraph is what the census printed at the head it names, before the widening
described under the guarantee below:** the census now reads one more way of fetching a body, so the
same heads report a larger population than these figures, and the current tree reports 251 blocks that
fetch a body rather than 191. The same run reports 301 assertions: 158 detect a change, 33 check the
file's own output, 0 are satisfied before, 82 are out of reach, 3 are preconditions, 25 are
idempotency checks and 0 are probes.

**Nothing was out of reach when this guard landed, and that zero was the defect.** At `6180cb92`,
the commit this guard arrived in, the same tree reports 158 assertions - 111 detecting a change, 31
own output, **0 out of reach**, 16 preconditions - and exit 0: blocks it could not read passed in
silence and nothing counted them. Out of reach rose to 122 at `bfaecedc`, where the guard began
counting what it could not answer for. From there, two changes moved it to 82, and they are different
mechanisms. Reading the third fetch shape - the subquery assignment `v_src := (SELECT prosrc FROM
pg_proc WHERE oid = to_regprocedure('public.fn(...)'))`, 28 blocks across 9 files, 17 of them in 985 -
takes 122 to 99, so 23 of the 40. The other 17 are the four classification fixes, which stopped
counting legitimate either/or preconditions, idempotency checks, probes and guards-before-the-emit as
unreadable. The `SELECT prosrc INTO` form was already read at `bfaecedc`: 1001 is that form, and it
yields six detecting assertions there. Do not quote the out-of-reach count as a measure of the tree
until the reader has been measured against it in the same run.

Widening discovery to every block that fetches a body considers 251 blocks and 650 assertions at this
head - 191 and 528 when the change that widened it was written, before the census read the subquery
form - and it refused **one file carrying five assertions of the weakest class**:
`789_nearby_merchants.sql`.
Five is not the same as "one real defect and nothing else", so say what 789 actually carries. Its
block also checks things that genuinely can fail: `to_regprocedure` existence for the function and for
`search_merchants_ar`, `has_function_privilege('anon', ...)` and `('authenticated', ...)`, an
`aclexplode` check that PUBLIC holds no EXECUTE, and a `proargnames` check that `reach_km` is not
published. The five, at :211, :214, :215, :218 and :223, are `position(...)` checks for strings the
same file writes into the body it re-emits. They are tautological only on the assumption that the
file's own `CREATE OR REPLACE` took effect, so they can fail, but only in the narrow case where the
file failed to do what it says it does. A count of one is a count of assertions of that class; it is
not evidence that the rest of the tree is clean. Everything the earlier count of eleven named has
since been classified correctly: the either/or preconditions in 607 and 616, the idempotency checks in
603, 861, 894, 896 and 1023, the probe in 861:306, and the guard at 603:475 that checks the body it is
about to replace.

**And the narrow rule does not look at 789 at all.** Its word "postchecks" is a comment on the line
above `DO $apply$`, and the rule's subject is a block that names itself from the inside, so the narrow
run never considers it: the finding appears under `--discover all`. Measured at this head, the narrow
run considers 95 blocks, 77 of the 251 that fetch a body; the finding this job was built for, 789, sat
outside the set it considers until the same change that wrote this paragraph fixed it. So the
narrow count is a statement about blocks that name themselves, not a verdict on the tree, and any run
that reports it without the coverage line beside it is measuring a subset and calling it the whole.

**The workflow runs both modes, and both gate.** The narrow one examines only the blocks that name
themselves a postcheck, so it cannot see the ones that do not. The whole-tree scan examines every
block that fetches a function body - and that is its population, not the tree.

**What that population leaves out, stated here rather than discovered later.** A block that asserts a
catalog property instead of a token in a body is outside both runs. 789 is one of those after its
repair: its postcheck now reads `prosecdef` and `proconfig` rather than `pg_get_functiondef`, so it
fetches no body. Measured at `7260992e7`, `--discover all --file 789_nearby_merchants.sql` prints
`examined 0 of the 1 DO block(s) here, and 0 of the 0 that fetch a function body`. The guarantee this
gate gives is **"no block that reads a function body through `pg_get_functiondef` or `SELECT prosrc`
goes unexamined"**, not "the tree is covered".

The narrow run does consider 789 - the block names itself a postcheck in its own
comment - and reports it as `OUT OF REACH`, a block it cannot read rather than a block with nothing
wrong in it.

**That sentence used to be wider than the scan behind it, and the gap was a real file.** The census
recognised `SELECT prosrc INTO v` but not the parenthesised subquery form, so 674 - which reads
`v_src := (SELECT prosrc FROM pg_proc WHERE oid = ...)` and then compares three `position(... in
v_src)` tokens in its postcheck - was counted as a block that fetches nothing: `--discover all --file
674_campaign_feed_optional_region.sql` printed `examined 0 of the 1 DO block(s) here, and 0 of the 0
that fetch a function body`, 0 assertions. The census now matches any `SELECT prosrc`, and the same
command prints `examined 1 of the 1 ... 1 of the 1 that fetch a function body` and 7 assertions. The
widening was not cosmetic: across the tree it moved the population from 212 blocks to 251 and the
assertion count from 574 to 650, so **39 blocks that fetch a body had been outside the guarantee while
the sentence claimed every one of them was inside it**. A guarantee is worth exactly the population
its census can see, which is why the two forms are now named here instead of summarised.

Both steps now read
the same way: exit 1 blocks, exit 2 warns and passes. The scan no longer carries
`continue-on-error`, because with it the step could not fail - it ends `set +e` with a trailing
echo, so its status was always zero and the flag was decoration on a step that could not go red.
At the head this paragraph was written against (`4263a7d6`) the scan sat at exit 2 with 574
assertions, 185 of them out of reach, which is why it warns today rather than blocking: the warning
is the scan saying it could not answer for those 185, not that it cleared them. With the widened
census the same run reports 650 assertions, 224 of them out of reach, and still exits 2 - the
population grew and the number it cannot answer for grew with it, which is the honest direction for
both to move.

## Migration numbers and the filename walk

Numbers are decimal and compared as numbers everywhere that applies a migration:
`tool/apply_migration_chain.py` sorts on the integer prefix and refuses a chain that is
not ascending, and `tool/apply_migration.py` takes its high-water from the digits of
`version` cast to bigint. There is no ceiling at 999. The next number is the highest on
master plus one, skipping numbers claimed by open PRs.

The same failure has a second shape, and the rule is the same for both: a value that is
correct when the file is written can be false by the time it is applied, so derive it at
apply time instead of baking it in. The worked example is `1239_pos_stock_batches.sql`,
which refreshes seven pins: `products` and `pos_stock_moves`, the two pinned tables it
widens, and `pos_stock_batches`, `pos_stock_levels`, `pos_stock_receipts`, `pos_stock_ops`
and `pos_alert_dismissals` - five of the six tables it creates, the sixth being
`pos_stock_backfill_log`, which the file does not pin. `_cashier_policy_set_md5` covers
column privileges including `REFERENCES`, and
`1236_references_trigger_client_surface.sql` revokes `REFERENCES, TRIGGER` on the relations
where a client role actually held them and sets the default ACL so new tables cannot
acquire them. 1236 is three numbers BELOW 1239 and still made the example: by the commit
dates in this repository, 1239 entered the tree at 05:22Z, 1236 merged at 06:25Z, and 1239
applied at 06:54Z - so a hash cut as a literal would have been right when written and wrong
when used. That the numbers were in the safe order is exactly why the example belongs here:
the order of the numbers is not the order of the events. It is safe only because 1239
writes `INSERT ... VALUES ('products',
public._cashier_policy_set_md5('products'))` and recomputes. When the value cannot be
derived, name the command that produced it and the head it was read against - the same
discipline R5 asks of a number in a report.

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

## Where a migration header has been overtaken

A header is text inside an applied file, so it cannot be corrected in place. When a later
migration completes or corrects what an earlier header claims, the correction is recorded here
as well, because a reader looking for the rule opens the file that states it and has no reason
to know a later file exists.

- `1408_fulfillment_change_cannot_strand_a_basket.sql` says "WHERE THE DOORS ARE, measured
  rather than assumed" and enumerates two: the combined merchant save and the type setter.
  There is a third - a direct admin PATCH through the table - because 673's
  `merchants_guard_sensitive_fields` refuses a `fulfillment_type` change only for a caller
  that is not an admin (`673_multi_store_cart.sql:116` opens that test, `:162` is the refusal
  inside it). 1408 guards the two RPCs and keeps that trap deliberately, at `1408:49-52`. The
  third door is closed by `1415_merchants_fulfillment_change_cannot_strand.sql`, which puts
  the check in a `BEFORE UPDATE OF fulfillment_type` trigger on `public.merchants` with no
  role test at all, so every path passes through it. That file landed on master on 2026-12-23, in
  the merge of PR #2082 (`702d033c4`), and this line is here so that a reader of 1408 knows the
  enumeration is short by one and where the third door is closed.
