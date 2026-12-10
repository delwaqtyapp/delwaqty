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

Worked examples, all measured on 2026-12-07.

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

Before writing a re-creator: name every function the file re-creates. For each, find the
highest migration below it that touches the same function and read what that file did - a pin,
an anchor replacement, a signature change. Re-apply what you find, then pin the body installed
at your own number. A re-creator that cannot say which earlier files touched its functions is
not ready to land.

A `DEPENDENCIES.txt` line is that claim in machine-readable form, and it claims a body, not a file.
Needing something a file installs is not the same as needing that file. 1056 declared 986 and then
withdrew it, and its own comment on the line records why: the string it needs is installed by 967
and preserved by 986, nothing in 1056 pins 986's body, and a line naming 986 would claim a pin the
file does not make. Write the number whose effect your file rests on, and say in the comment what
that effect is.

## An insertion between a statement and its GET DIAGNOSTICS disarms the capture

`GET DIAGNOSTICS v_rows = ROW_COUNT` reports the row count of the last command that ran in the
block, not of the statement you meant. Insert anything between the two - a PERFORM, a
`set_config` pair, a log line - and the capture reports your insertion, which is usually zero or
one, and the branch it feeds goes dead. Nothing raises. The source still reads correctly. A test
that checks the branch is present still passes.

Worked example, 2026-12-07. 983 replaces an existing reset line in `_pos_void_core` with a two-line
reset: it anchors on `PERFORM set_config('pos.stock_kind', '', true);` and appends
`PERFORM set_config('pos.stock_ledger', '', true);` after it (983 lines 64 and 72-73). In
production's body that pair sits between the products UPDATE and the capture, which is what makes
the placement dangerous: inserted there, the capture would read the PERFORM instead of the UPDATE,
and the zero/non-zero branch it feeds would never fire. The merchant app lane's file puts its
reset after the capture instead. 983 is harmless today only because 1001 rewrote both bodies from
its own text - 1001 at master carries the UPDATE and `GET DIAGNOSTICS v_rows = ROW_COUNT` two lines
apart with no `set_config` between them (lines 292-294) - which is the same accident as the
re-creator problem above, and it stops being harmless the moment someone stops overwriting.

Which parts of that this guide opened: the 983 anchor and its replacement text, and 1001's body at
master. That production's body has the reset pair between the UPDATE and the capture is the money
lane's reading of production, and it is the one fact in the paragraph this guide has not read
itself.

Before inserting anything into an existing body: find every `GET DIAGNOSTICS` in it, and place
the insertion after the capture rather than after the statement it captures. If the insertion has
to sit between them, capture the row count into a variable of your own first.

### A comment inside a replacement literal is installed body text

A migration that composes a body does it by string replacement, and the replacement text is a
dollar-quoted literal. Everything inside that literal is installed, comments included. A comment
there is not documentation about the migration: it is part of `prosrc`, and editing it moves every
pin that hashes the body the migration produces.

Measured, 2026-12-07, `1054_pos_void_restore_ledger.sql`, in the two states it held within the
hour. At `f8de70eb` the file was 5,697 bytes: the literal it appends opened at line 59 with `$n$`,
closed at line 70, and its first line was a comment naming 998, the number the file carried before
it was renumbered to 1054. The obvious fix for a stale number is to renumber it. That fix would
have changed `prosrc`, and the file's own post-state assert at line 90 pinned `889b4ee3` / 6115,
so the file would have refused every install of itself. The repair the lane made, and the one this
rule asks for, was to drop the number from the sentence rather than correct it: the comment now
opens "The restore above is this writer's". The file is 6,327 bytes, and the same instrument that
gave 889b4ee3 now gives `6292c85d` / 6110 for the composed body. That movement is the rule's whole
point: the documentation change was a pin change, and the pin had to move with it.

The test for the family is one question: is the text inside a literal that becomes `prosrc`? If
it is, a comment is code and a pin covers it. That is the same failure as the GET DIAGNOSTICS
trap above and the re-creator rule before it - a change that reads as documentation and lands as
code - and the same reason a pin has to be computed from an install rather than from file text.

For a reviewer it adds one obligation. A one-character comment edit inside a literal is a pin
change, and the diff has to say so. Otherwise the next person sees a comment naming a number the
file no longer uses, renumbers it in good faith, and the file refuses with a hash they cannot
explain.

## A test that pins an error code has to prove the code is in the body that answers

Asserting that a call returns `LEDGER_DEBIT_SHORT` proves the call returned that string. It does
not prove the string is in the migration head rather than in a body some later file re-emitted
without it. A behavioural pin passes against a body that never contained the code, because the
case raises on the wrong answer rather than on a missing string.

What proves it is two assertions on the same body, both read from `pg_get_functiondef`: the code
is present, and the construct it replaced is absent. Both, or the pin is a description of what
happened when the test ran.

Read the definition through one expression, named here so that nobody reinvents a slightly
different one:

    regexp_replace(pg_get_functiondef(<function>), '--[^\n]*', '', 'g')

Strip for both assertions, not only the presence one. On a presence check the stripping is what
stops a comment that mentions the code from satisfying the assertion. On an absence check it works
the other way round: a comment recording that the old code is gone would fail an absence check
that did not strip, so the file would be refused for being well documented. One expression, both
assertions, and neither failure can happen.

Measured on the money set at the heads named, 2026-12-07:

- `1052_commission_topup_two_decimals_test.sql` at `1ac73c4c` is the pattern done in full.
  `AMOUNT_NOT_TWO_DECIMALS` appears four times: twice behaviourally, in `is(...->>'code', ...)`,
  and once inside an `ok()` carrying three clauses on
  `pg_get_functiondef('public.merchant_request_commission_topup(numeric,text,text,uuid,text)')` -
  the code is present, the old rounding insert (`VALUES (v_m, round(p_amount, 2)`) is absent, and
  the refusal sits after the duplicate branch. Two of those clauses are what this rule asks for;
  the third is an ordering check against a different mutation, and it earns its place.
- `1051_revoke_client_cash_payout_test.sql` at `73469a6e` cannot drift this way, because it pins
  privilege rather than a body: six `has_function_privilege` assertions over the two functions,
  two `obj_description` position checks for the `1051 acl pre-image: ` record, and two
  `throws_ok` cases naming SQLSTATE `42501`, which the revoke itself produces. A later file that
  grants EXECUTE back breaks it loudly; no re-emit can make it pass for the wrong reason.
- `1055_payout_debit_on_paid_test.sql` is the live instance of the gap. It asserts
  `LEDGER_DEBIT_SHORT` behaviourally, `is(...->>'code', 'LEDGER_DEBIT_SHORT', 'short legacy debit:
  refused by name, with both figures')`, then a `count(*) = 1` on the debit rows, and nothing in
  the file reads `pg_get_functiondef` for that code. It is green today and it would be green
  against a body that never contained the string. This is the shape the rule exists to catch.
- `971_user_region_authority_test.sql` is worth reading twice, because it changes between refs.
  At master, 686 lines: a `DO` block reads `pg_get_functiondef` over `admin_mark_payout_paid` and
  `admin_reverse_payout` and raises if `LEDGER_NOT_RECONCILED` is missing from either body, and
  case (d) deletes a payout's debit row, drives mark-paid, and asserts the code comes back with
  the request still `approved`. That is the presence half without the absence half. At `dfb65077`,
  963 lines, it is the pattern done properly: the presence check is on
  `INSERT INTO public.merchant_ledger`, read through the comment-stripping `regexp_replace` above,
  with a comment saying a check for `LEDGER_NOT_RECONCILED` would pin a string the payout
  migration deletes; and case (d) asserts `LEDGER_DEBIT_SHORT`, then both figures (`debited` 20
  against a 50 request), then that the refused call wrote no second debit row. Cite the ref
  whenever you cite this file, and re-read it before you do.

Reach for this whenever the test's value depends on a specific refusal code being the one the
head returns. If the code is only the answer to a question the test asks, and the test fails on
any other answer, the two assertions are what turn it from a report on the last run into a pin
on the body.

## Reading a ref without a checkout

The GitHub contents endpoint answers over the same path used to fetch a single file, so a
directory at any ref can be enumerated without a clone:

    https://api.github.com/repos/<owner>/<repo>/contents/supabase/tests?ref=<branch or sha>

and a pull request's changed files, which is faster when the only question is what a branch adds:

    https://api.github.com/repos/<owner>/<repo>/pulls/<number>/files?per_page=5&page=N

Two limits are worth knowing before trusting either. The response carries patches as well as
names, so one page is large: ask for five files per page rather than a hundred, or the fetch is
cut off mid-patch and the names after the cut are simply absent, which reads exactly like files
that do not exist. And a listing answers for the ref you named, so name a ref and not "the
branch": a head that moved between two reads has two different answers.

On 2026-12-07 a keeper reported that this work could not list a branch's tree, and on the
strength of that guessed five filenames. All five were wrong and all three files existed. "I
cannot enumerate" was never true. The general form: before reporting a limit, try the limit.

## A rollback restores the state immediately before its own file

A rollback must restore the state immediately before its own file, not the state before the files
above it. The difference is invisible in a diff that shows a `DROP` and a `CREATE`: both read as
putting something back.

Measured on 1055's rollback, `supabase/rollback/1055_payout_debit_on_paid_rollback.sql` on branch
`mig/1013-payout-debit`, 577 lines when this was read:

- it drops `admin_mark_payout_paid(uuid, text, text)` at line 123 and re-creates the two-argument
  form at line 394, so the function comes back;
- the body it restores predicates on `_is_country_admin_uid(auth.uid())` at line 406, not on 1022's
  owner-only marker, and no `-- 1022: owner only` marker appears anywhere in the file. The same
  predicate returns at 299, 471 and 543, so four admin doors go back from owner-only to any country
  admin;
- `_merchant_payout_cap` is dropped at line 125 and the restored `merchant_request_payout` (417's
  body, line 139) calls no cap, so 1023's request and daily caps go with it.

Its own header says it restores 417's, 749's and 610's bodies "exactly as their own migrations
write them". That is the defect stated as a design: the baseline is each body's original
migration, not the body in place immediately before 1055. It is the same mistake as 985
overwriting `_pos_void_core` as though 983 did not exist, with the direction reversed, which is
why the diff reads as a restoration instead of an overwrite.

The file now says this about itself, and that is the correct end state for it. It opens with
`DO NOT RUN THIS FILE`, names the three regressions, and refuses unconditionally in a block whose
message ends "The pre-image captured from a target at the 1023 mark has not been embedded." No
edit to the file can supply that capture; it has to be taken from a target that holds the state
immediately before 1055, which is #1104 first, then a chain run to the 1023 mark, then the bytes.

Two consequences follow, and the second is why this survived review.

1. A rollback's postcheck has the same problem as a forward file's. "Refuses if the restored body
   lacks the marker" is a name check, and a body carrying the marker with the wrong predicate
   passes it. The postcheck should compare against the exact bytes the rollback installs, or
   against a hash of the body the chain actually held immediately before this file.
2. Direction changes legibility. A forward file that re-emits a body shows its own text in the
   diff and can be read for what it is. A rollback that re-emits a body shows a `DROP` and a
   `CREATE` and looks like it is putting something back. Same defect, opposite legibility.

The test for a rollback file is therefore whether every body it installs is the body the chain
held at its own number minus one. Where no file holds that body, the file cannot restore it, and
what it does instead is a forward change and should be described as one.

## A completeness check that counts files cannot tell a file that works from one that stops

1055's rollback now refuses unconditionally and says so in capitals, and `tool/check_rollback_coverage.py`
reports it as covering every object 1055 creates - that second half is the money lane's reading of
the tool's output, not a run this guide made. Taken together the two are worse than either alone:
the coverage number reads as "this rollback is complete" while the file's own first line reads "do
not run this".

The general form: when a check's answer is "all N present", ask what it read to reach that answer.
A check that counts files can tell you a file exists. It cannot tell you the file works, refuses,
or restores the wrong baseline, and a count reported next to a name that looks right is the shape
of a green that means nothing. Reading is more expensive and it is the only version that can fail.

## A claim about a system this lane cannot open

Where a document states a fact about a system nobody in the lane that wrote it can open -
production's live bodies, another team's harness, a target that does not exist yet - it says so in
the sentence that states the fact, not in a footnote and not nowhere. Two reasons, and the second
is the one that bit us. A reader cannot check the claim, so the claim has to carry its own
provenance. And the author, writing the sentence a second time, will otherwise promote a lane's
reading into a measurement, which is how a paragraph becomes wider than its evidence while every
individual word in it stays true.

## A pin on a body a stub schema cannot build cannot be verified

A pin on a body that a stub schema cannot build is a pin nothing can verify. The measurement has to
happen on a database where the body's own dependencies are installed, which means the chain run to
the mark, not the function in isolation.

Two instances, an hour apart, on 2026-12-07:

- `supabase/migrations/971_user_region_write_path.sql` line 314 pins `md5(prosrc)` of
  `_member_region_id` at `c90e20e242e6df18bd5fb661f4e4a237`, with a comment above it naming the
  convention and the 124-byte body it expects. On a stub schema that does not carry that body the
  block aborts before its payout edits run at all, so the edits are untested and the failure that
  surfaces belongs to the pin, not to them.
- 1022's own guard refuses the same bodies outright, at line 119 for `admin_review_payout` and
  lines 123 and 127 for the other two: `1022: admin_review_payout lost 971's approval-region
  recording`. That is the same fact arriving as a refusal rather than as an abort, which makes it
  easier to read and no less a statement that the environment is wrong.

The consequence for a rollback is direct. The bytes a rollback must restore are the body the chain
held immediately before its own file, so capturing them needs a target that holds that state. For
1055's rollback that target does not exist today: 1022 and 1023 are not on master, so nothing holds
the state immediately before 1055. The sequence is #1104 first, then a chain run to the 1023 mark,
then the bytes. Until then the rollback header's "not to be used" stands, and it should.

## A length pin is a character count on a UTF-8 database

A pin that carries a length is two claims, and only one of them is encoding-independent. `md5(prosrc)`
hashes bytes, so the same body gives the same hash on every database. `length(prosrc)` counts
characters on a UTF-8 database and bytes on a SQL_ASCII one, so the same body gives two different
numbers. A pin written from one and checked on the other is a confident, false sentence about a body
that is correct.

Measured by the cashier lane on 2026-12-07, and recorded here as they reported it - this guide has
not opened 1080's file. The lane pinned `length(prosrc) = 39405` for 1080's body. On a SQL_ASCII
cluster the same body measured 39439: the md5 matched and the length did not. A rollback would have
told a SQL_ASCII operator "this is not the body 1080 installed" about the body 1080 installed.

The same asymmetry sits in every body that carries a non-ASCII character, and the tree has them.
`_pos_void_core` as 1054 leaves it is 6,110 characters and 6,133 bytes, because one Arabic label,
inherited from 985's body at master, is 23 characters and 46 bytes. The pin at 1054 line 98 is the
character count: correct on every target we run, and a refusal on a SQL_ASCII cluster. The same
body's md5 is 6292c85d on both.

So the rule has two halves. A new pin that carries a length says, in the sentence that carries the
number, that it is a character count on UTF-8 - not in a footnote, because the reader who needs it
is the one looking at the refusal. And a harness that computes or checks one refuses to run on a
database that is not UTF-8, rather than producing a number that means something else. The test
cannot be "does the number look right": a byte count looks exactly as authoritative as a character
count, and the two differ by one per multi-byte character.

For a reviewer it adds nothing new to what the pins already need - reproduce the number from the
body - and one thing to say when doing it: which convention produced it. Where a body is pure ASCII
the two agree and the question does not arise. The moment one non-ASCII character enters the body,
it does.
