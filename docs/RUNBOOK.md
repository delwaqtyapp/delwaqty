# Migration run book

Facts about applying migrations to this database, each one measured rather than
assumed. Add a line when a measurement changes a decision; do not add history.

## A cron job's run history is not evidence it has been running

The only proof a job runs is a recent `succeeded` row in `cron.job_run_details`
for its jobid. A job row that exists, is `active`, and carries the right schedule
and command proves nothing: on 2026-12-06 jobid 159 had exactly that shape and had
never fired, while jobid 160, created by hand from the same schedule and command
minutes later, ran on both ticks.

The shape that hides this: a migration that unschedules a job by name and
schedules the same name again. Every re-apply gives the job a new jobid and an
empty history. `tool/check_cron_reschedule.py` refuses a new migration that does
it, in the same file or across files.

## Known debt: the four reschedule sites

Applied migrations, left as they are. Allowlisted by statement content in
`tool/check_cron_reschedule_allowlist.txt`.

| File | Line | Job name |
| --- | --- | --- |
| supabase/migrations/521_order_chats.sql | 739 | order-chats-close-due |
| supabase/migrations/525_area_admin.sql | 720 | area-admin-request-purge |
| supabase/migrations/530_settlement_sweep_cron.sql | 20 | direct-and-warning-sweep |
| supabase/migrations/749_settlement_fix.sql | 4268 | driver-wallet-notify-sweep |

## Reading the registry

A high-water mark is not coverage. Production's `supabase_migrations.schema_migrations`
has 877 applied and 851 absent, so "everything below the max version is applied"
is false there. Count rows, do not infer them.

The registry carries two version shapes: bare numbers (`517`) and full filename
stems (`001_initial_schema`). Any "is this applied" check must match both, with
`LIKE` and no cast.

## Backups

The dump covers `public` and `supabase_migrations` only. Anything in another
schema is not in it.

Never trust "Success. No rows returned" from the SQL editor. It reports success
for a statement that did not take effect, for example a grant on a schema owned by
`supabase_admin`. Verify in the same batch, with `has_schema_privilege`.

## docs/HANDOFF/03_DATABASE.md is stale

It describes 15 tables; production has 251 in `public`. Do not use it as the
schema inventory. It is left in place rather than deleted here, because nothing
in the tree links to it and removing another lane's document is not this patch's
call.

## Rollback order is not merge order

Reverse a chain by number and it breaks at 894. 894 inserted a block that 896 and 907 then spliced text into, so restoring 894's body from a pre-894 copy deletes both later fixes and still reports success. The order that reverses this chain correctly is **913, then 907, then 896, then 894**.

Descending-number order is wrong for a reason worth stating once: a migration's rollback has to run *after* the rollbacks of every later migration that edited what it inserted. Any plan that reverses a chain by descending number will silently undo two security fixes and say it worked.

Before running any chain rollback: for each file, ask whether a later migration spliced into or replaced text this one inserted. If it did, that later file's rollback goes first, whatever its number.

## The deploy is two steps, and the second one is the chain

`supabase/migrations/DEPENDENCIES.txt` is a gate in `tool/apply_migration.py`, never an
ordering. The chain (`tool/apply_migration_chain.py`, `chain_files()`) sorts by number and then
by name, and nothing else. A declaration that points upward is refused when the dependent is
the file being applied - "A dependency has to be a lower number, or the chain cannot be applied
in order at all" - so a file that has to take effect before a lower-numbered one cannot be
declared into place. The deploy is permanently two steps: the restore pass, then the chain.

The restore pass is 1089, 1090, 1091, 1092, 1093, applied by name, in that order. Each is a
carrier for a file production never got, each re-reads `prosrc` and decides for itself, and each
leaves alone a database where a later file already owns the object. On a database the chain
built, all five are no-ops.

Five refusals in the chain that follows are expected, not failures: 906, 985, 999, 1000 and
1001. They are instrument limits on a dump-built load - a dump gap, a missing `INSERT` and its
cascades - and none of them is about the restore set.

The rule for any refusal, and it is the one thing to get right at three in the morning: **a
refusal naming a missing object is never resolved by rerunning the file.** It is resolved by
applying the file that owes the object, and the guard names it. Rerunning is the one action that
can turn a clean stop into a half-applied database.

## A registry that records nothing is not evidence that nothing happened

Production has no 837 row. That is silence, not proof: a registry that records nothing says
nothing. The proof is the body. `cashier_sync_push(uuid,jsonb,uuid,text)` reads `badfe8fa` /
31984, which is 837's pre-image, and the five-argument `cashier_daily_close` is still there at
`cdf65031` / 4504. A database where 837 had run would carry `9eefe3f5` / 32534 and the
six-argument close, because 881 installs both. Measure the body first, and let the registry
confirm it.

The same reading applies to a gap with no missing name. 858's gap on production is not an absent
function: the two-argument `cashier_sync_pull` is there, carrying `9eaddd7d` / 1318, which is the
body 858 replaces. Nothing is missing by name and the fix has never run.
