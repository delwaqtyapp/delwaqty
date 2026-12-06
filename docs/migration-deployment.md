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

## Applying

1. Apply pending files from `supabase/migrations/` in version order,
   one at a time. `supabase/migrations/` never contains a superseded
   version; archived superseded files live in `supabase/superseded/`
   (see `SUPERSEDED.txt`).
2. Every migration is self-guarding: preconditions (pinned md5s of the
   live functions it replaces, column-absence checks) abort BEFORE any
   mutation when the live state drifted. An abort means stop and
   reconcile, never force.
3. After each apply, record the version in `schema_migrations` (the
   apply tool does this) and run that migration's harness locally
   against a fresh clone when one exists.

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
