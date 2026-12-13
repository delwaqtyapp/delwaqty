# Production's schema has no source of truth in this repository

Written 2026-12-10 from read-only evidence. This is a record, not a plan and not a
recommendation. Every line carries its source so the next person to touch migrations can
check it instead of rediscovering it.

Two documents already in the repo cover the mechanics and are still correct about them:
`docs/migration-deployment.md` (the registry's shape, the applier's guarantees, how to run
it) and `docs/adr/ADR-187.md` (a documented case of production being advanced with text
that is not in this repo). This note records what those two do not: the count, the counter,
and the two tools behind them.

## 1. Two tools advanced production, and the first one is not here

`tool/apply_migration.py` is in the repo and is not the tool that built production. Its own
header says so:

> Production used to be advanced by `apply_one.py`, which was never in this repository. Its
> behaviour was reconstructed from the database it left behind: one row per migration in
> `supabase_migrations.schema_migrations`, `version` set to the leading number of the file
> (877), `name` set to the whole file stem (877_insurance_release_lock_order), `statements`
> empty.

(`tool/apply_migration.py`, module docstring.)

`apply_one.py` appears nowhere in the tree. So the only account of how production was
advanced is a reconstruction written from its output, and that reconstruction is the
repository's best description of a program nobody can read.

The two tools do not behave the same way, and the difference decides what is reachable:

- `apply_one.py` left `statements` empty. Nothing about a row it wrote can be checked
  against a file afterwards.
- `tool/apply_migration.py` writes the file text, refuses a version already recorded,
  refuses a file whose checksum differs from the recorded text, and refuses a file whose
  number is at or below the registry's high-water. That last refusal is a guard inside the
  transaction, not a warning: `RAISE EXCEPTION 'refused: version % is at or below the
  registry high-water %'`.

## 2. The registry holds two shapes of `version`, in one column

Read from production on 2026-12-06 and recorded in both `tool/apply_migration.py` and
`docs/migration-deployment.md`:

- 295 rows backfilled by migration 212 use `version` = the whole file stem
  (`001_initial_schema`) and `name` = the stem without its number.
- 262 rows from 357 upward use the CLI's shape: `version` = the number alone (`877`),
  `name` = the whole stem (`877_insurance_release_lock_order`).

`supabase/migrations_archive/212_schema_migrations_backfill.sql` line 3 states the
convention it was written to: `version` = full file stem, unique. Its rows carry
`statements` NULL.

**Open item.** That file lists 211 rows, all with NULL statements. The docstring and
`docs/migration-deployment.md` both say 295 rows were backfilled by 212. The file in the
tree does not account for the 84-row difference, and the copy that ran on production may not
be the copy in the tree. Until that is settled, the 295 figure is a claim about production
that the repository cannot support, and a number derived from it inherits the gap.

The practical consequence: a file that is absent when filenames are compared against
`version` text may still be recorded, under its stem. Absence by name is not absence.

## 3. Most rows kept no text, so most rows cannot be checked at all

Of production's 557 rows on 2026-12-06: 240 carry the applied file text in `statements`,
and 317 carry none - the 295 that 212 backfilled, plus 22 rows from 676 upward written by
something that stored no text. 240 + 317 = 557.

`tool/apply_migration.py --verify` reports those versions as "recorded, no text kept" rather
than as a match, and `docs/migration-deployment.md` lists 22 of them by number and says
plainly that for those "nobody can say" whether the file applied is the file in the tree.

The row count has moved since: a read-only read of production's registry on 2026-12-10
found 656 rows. How many of the current 656 carry no text has not been measured, and the
2026-12-06 figures should not be carried forward as if they had been.

## 4. The counter production sits at belongs to a file that has never been merged

- Production's registry high-water, measured 2026-12-10: **1285**.
- `supabase/migrations` contains **no file numbered 1285**. The numbers around it are
  absent too; the tree's next files are 1286, 1289, 1290 and 1296.
- The only file numbered 1285 anywhere is
  `supabase/migrations/1285_compensations_bucket_map_platform_coupon.sql`, and it lives on
  PR #1479 - open, unmerged, head `5292e075cbad6c449eb0d4bc66676f7d16232c8d`, titled
  "1285: 851's wallet accounting with a kind map that knows platform_coupon".
- The commit history for that path on master is empty: no 1285 file has ever been on
  master.

So production's counter is a number the repository cannot produce. Two readings fit, and
the evidence to separate them is the `name` and `statements` of the row whose version is
1285: either a file numbered 1285 was applied from somewhere other than master, or a row
carries that version for another reason. Which one it is has not been established.

There is a precedent for the first reading, recorded in the repo: ADR-187 says migration
704 was applied to production by a task that substituted two expressions before applying
it, so production's `product_selling_units` and `products` do not match the repo.

Settling it needs one read of that row - its `name` and its `statements`. When that read
exists, this section gets one line naming the reading the evidence chose and what the
evidence was. Nothing above that line changes.

## The repo's own headers are not evidence about production

Two headers contradicted production on 2026-12-10:

- The 212 discrepancy in section 2: a header and two documents say 295 rows, the file that
did the work lists 211.
- `1236_references_trigger_client_surface.sql` says production's registry figure is
"unresolved between 877 and 1023", citing `DEPENDENCIES.txt` and
`docs/migration-deployment.md`, which still states "Production is at 877" (line 103).
Production's high-water is 1285. The same header names eleven numbers as a "dead-number
list" (875, 876, 878, 885, 900, 903, 906, 919, 929, 941, 942); all eleven are files in
`supabase/migrations`, because "dead" there means no registry row and not a missing file.
A reader who takes the phrase the other way is misled by it.

A header is a claim by whoever wrote it, about a database they may never have read. Where a
header states a fact about production, it needs a date and a source, or it should not state
it.

## 5. Seven files whose content diverged

At seven numbers - 392, 393, 395, 397, 399, 400 and 674 - the tree has a file, and
production ran a text at that number that matches no commit in this repository. What is
missing is not a file at those numbers; it is the content production ran there.

The difference cannot be pinned by comparing function bodies. Six of the functions those
files define have live bodies matching no body in the tree at all: `cancel_order`,
`create_order`, `_finalize_order_cancel`, `_record_delivery_earnings`,
`_record_order_settlement` and `cashier_sync_push`. Every one of those six was redefined by
several later tree files, and those later bodies do not match production either. The drift
under those functions is older than the question, so no reading of the seven can say what
production runs now. What the registry's text for them can say is what they were.

674 is the case with no other evidence: its file creates nothing probeable at all - no
table, function, view, index, policy or type - so nothing but the registry's text for it can
ever speak for it.

## What follows from those four

These are consequences, not proposals.

1. **The repository cannot reproduce production.** Not from `000_baseline.sql`, which CI
   builds from, and not from the chain, which is applied by a tool production was not built
   with. Anything that claims a scratch database is "production-shaped" is claiming a
   resemblance, not an identity.

2. **A subtraction of filenames from the registry is not a list of missing migrations.**
   Because of the two version shapes it reports present migrations as absent, and because
   of the absent bodies it cannot use text to tell. Any such list has to be re-keyed on the
   number inside `version`, in both shapes, before it means anything.

3. **A migration numbered below the high-water and not recorded cannot be applied by
   anything in this repo.** `tool/apply_migration.py` refuses it by design, and the CLI
   reaches it only with `--include-all`, which ADR-187 notes nothing in this repo passes.
   Files above the high-water (1286, 1289, 1290, 1296 today) are reachable; files below it
   that never ran are not.

4. **The only check that needs no registry read is the objects themselves.** A file's own
   `CREATE` statements are evidence: an object that exists nowhere else in the tree, present
   in production, means the file ran; absent means it did not. It cannot settle a file that
   only replaces a function, only grants, or only inserts. For those, the live body against
   the tree's bodies is the remaining check.

## What is not known, and what would settle it

- Whether 851, 856 and 1190 ran on production. They are below the high-water and not named
  in the ledger. Their objects answer it; a read-only presence probe does that with no copy.
- How many of the current 656 rows carry no `statements`.
- Which shape each of the current rows uses, and therefore how many files are recorded
  under a stem rather than a number.
- What the `name` and `statements` are for the row whose version is 1285.
- Where the 84 rows between the 211 listed by 212 and the 295 claimed for it went.
