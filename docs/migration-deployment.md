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

## Applied state on prod (measured 2026-12-06)

All 20 migration files numbered 878 to 999 are unapplied, and the 17 never-landed
files below that band are all under the high-water mark, so "the registry says
applied" was never a safe assumption in either direction.

"20 files" counts files in `supabase/migrations/` whose version falls in 878 to
999 (879, 880, 885, 887, 892, 894, 896, 898, 900, 903, 905, 907, 909, 910, 917,
929, 941, 942, 945, 966). The range spans 122 version numbers, but most were never
used. 122 is not a number of files to apply. This count was taken from the tree on
2026-12-06, and master moved that same day - 929 landed, and 966 arrived renumbered
from 958 - so re-count with `git ls-tree origin/master --name-only
supabase/migrations/` instead of trusting this list to still be complete.

This section replaces the one dated 2026-11-25, which reported 338 applied
versions and listed 438 through 443 as the pending chain. Both claims were
measured on 2026-11-25 and neither holds on 2026-12-06. Every figure below
belongs to the 2026-12-06 measurement unless it carries its own date.

How it was measured (2026-12-06): read-only queries against prod's
`supabase_migrations.schema_migrations` (project `bttnlkmwhorjamzemwda`), then
every migration file on `master` reconciled against it by version, never by
maximum. Where a file pins an md5 of a live function body, the pin was checked
against the live body; otherwise the verdict rests on the registry version plus
the object the file creates. Nothing was applied to produce this.

Registry: 557 rows, `max(version::bigint)` = 877, nothing recorded between 878
and 999. `master` holds files up to 966.

That gap is the expected shape, not drift. The registry is written by whatever
applies a file to that database - the applier writes the row inside the same
transaction as the file - so a database only holds rows for files that were
applied to it. Prod's high-water is 877, so nothing numbered above 877 has ever
run there, and the 878-to-999 band being empty is the registry doing its job. It
also means the registry cannot tell you what master carries; only the tree can.

| Band | Files on master | Recorded | Not recorded |
|---|---|---|---|
| 0 to 720 | 362 | 334 | 28 |
| 721 to 876 | 35 | 7 | 28 |
| 878 to 999 | 20 | 0 | 20, all unapplied |

Versions 0 to 720: recorded means the registry holds the version. 438, 439, 440,
441, 442 and 443 are all recorded, so none is pending and 443 is not to be
applied again. The 28 not recorded are `000_baseline.sql`, the 26 geo seeds 301
to 326, and 588. All three are explained under "Not in the chain".

How prod got a schema without registry rows, from the tree: 212's header at
`supabase/migrations_archive/212_schema_migrations_backfill.sql` records that the
registry "was empty on production while 211 repo migrations had been applied by
hand", and it backfills one row per file applied that way. The registry is
therefore a later record of hand-applied work, not the log of how the schema was
built, and a missing row does not mean a missing change. The geo seed series
shows the seam: 301 to 326 are absent from the registry, 327 to 335 are present,
and 327's own header says the series was split from `032` "under the Management
API payload cap". `000_baseline.sql` is a dump, not a migration, and prod's
recorded history starts at `001_initial_schema`.

Versions 721 to 876: the maximum proves nothing here. The 28 not recorded split:

- 9 already effective by object probe, though the registry never recorded them:
  794, 797, 830, 835, 837, 858, 872, 873, 874.
- 17 never landed: 721, 788, 790, 791, 796, 798, 840, 851, 854, 855, 856, 860,
  861, 863, 865, 875, 876.
- 2 unapplied, handled on their own: 803 (prod is pre-803, its md5 pins match)
  and 864 (its write grants are still on prod).
- 0 partial.

851 is on the never-landed list by decision, not by omission. It is the read side
of the wallet screen; its own header says the writers wait for 881 and the
cancel-path seam, and nothing live calls it.

Not in the chain:

- `000_baseline.sql`: fresh-environment bootstrap only; never applied to prod
  (prod's history starts at `001_initial_schema`).
- `301_geo_seed_01` through `326_geo_seed_26`: idempotent (`ON CONFLICT DO
  NOTHING`) region seeds generated from live prod on 2026-11-21. Prod never
  recorded them but carried the data when checked on 2026-11-25 (`regions` =
  6157 rows); that count was not repeated on 2026-12-06. Applying them is a safe
  no-op; skipping them changes nothing.
- `434_whatsapp_otp_number.sql`: SUPERSEDED, archived at
  `supabase/superseded/`. Never apply; 443 is already recorded.
- `588_sweep_grants_destructive.sql`: unapplied, and its own header is the gate.
  It is the destructive half of the 587 sweep and says to apply it only after the
  combined build is published and adopted, on the owner's word. Measured on prod
  on 2026-12-06: no registry row matches 588 in any shape, and the three revokes
  it makes are absent - `has_table_privilege('anon', ...)` is still true for
  `public.order_items`, `public.service_reviews` and
  `public.restaurant_settings`. So it never ran, and it did not run under another
  version. 587 is recorded and 588 is not, which makes the pair half-applied on
  prod. This measurement did not check whether the combined build was adopted, so
  588 is not cleared for application here, and it is not an oversight either.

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
