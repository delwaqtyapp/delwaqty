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
