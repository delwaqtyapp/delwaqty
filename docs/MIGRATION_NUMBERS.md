# Migration numbers: who holds what, from 1002 up

Read this before you cut a migration file above 1001. A number is allocated here, not
discovered in a branch name. If your number is not on this list, it is not allocated.

**The rule, in one line:** the applier refuses a file at or below the target's registry
high-water and writes nothing, so a number below a pass top that has not landed is not
deferred - it is dead. That is why numbers are allocated centrally and merged in ascending
order.

## Who allocates

The migration keeper allocates. A lane asks for a number before it cuts the file; the
keeper records the number, the branch and the filename here. A lane that cuts a number
without asking is told to renumber at review, not at merge, because at merge the cost is a
stranded file rather than an edit.

A number is claimed by a file, not by an intention or a branch name. A file that exists
only in a lane's working tree is still a claim on the number - it is recorded here as
CLAIMED, and it is a claim rather than a fact until the file is pushed where it can be
read.

## The states

| State | Means |
| --- | --- |
| LANDED | on master, applied or waiting to be applied by number |
| ALLOCATED | number held, file readable on a pushed branch; for anything that was CLAIMED, the readable file hashes to what the lane reported |
| CLAIMED | a lane reports the file cut and proven, and it exists only in that lane's working tree; recorded on the lane's word until the file is readable |
| RESERVED | number held for named work, no file yet |
| ROLLED BACK | the file ran and was rolled back on a target. Not in use yet: no rollback is recorded anywhere today, because none of the 207 `.sql` files under `supabase/rollback` on master writes a record that it ran (counted at 10:41). The state is here so it does not have to be retrofitted when the rollback record table lands |
| FREE | nobody holds it; ask before you take it |
| SPENT | landed or rolled back already, so a second file on that number can neither land nor apply |

## The list

State as of 2026-12-07 10:40 EET, master `32332a0`, read from all 1070 branch heads at
blob level rather than from branch names.

| Number | File | Held by | State |
| --- | --- | --- | --- |
| 1000 | `1000_pos_create_sale_stamps_stock_applied.sql` | master | LANDED |
| 1001 | `1001_return_stock_rowcount.sql` | master | LANDED |
| 1002 | `1002_region_scoped_admin_everywhere.sql` | `mig/1002-region-scoped-admin`, PR #1046 | ALLOCATED, open, keeps 1002 |
| 1003 | `1003_cash_settlement.sql` | `fix/1003-cash-settlement` | ALLOCATED |
| 1004 | `1004_admin_upsert_product_nullable_stock.sql` | `1004/nullable-stock-on-master`, `1004/nullable-stock-on-stack-tip`, `feat/admin-upsert-product-nullable-stock`, `merchant/1004-nullable-stock-preflight` | ALLOCATED, merchant lane |
| 1005 | `1005_platform_obligation_cannot_be_rejected.sql` | `fix/1005-platform-obligation-no-reject`, `wallet/1005-platform-obligation-cannot-be-rejected` | ALLOCATED, wallet lane |
| 1006 | `1006_insurance_ledger_payment_state.sql` | `wallet/1006-insurance-ledger-payment-state` | ALLOCATED, wallet lane |
| 1007 | `1007_ops_scope_region_single_root.sql` | `sec/1007-ops-scope-single-root` | ALLOCATED |
| 1008-1010 | - | - | FREE |
| 1011 | `1011_r2_image_gate_cdn_origin.sql` | `feature/r2-public-images` | ALLOCATED |
| 1012 | `1012_checkout_expected_total.sql` | `fix/checkout-expected-total` | ALLOCATED |
| 1013 | `1013_payout_debit_on_paid.sql` | `mig/1013-payout-debit`, `wallet/1013-payout-debit-on-paid` | ALLOCATED |
| 1014 | `1014_admin_clear_merchant_delivery_policy_fields.sql` | master | LANDED 2026-12-07 08:48, `00f8a8ed1` |
| 1015 | `1015_pos_return_commission_credit_when_settled.sql` | `fix/pos-return-commission-credit`, PR #1052 | ALLOCATED, open, keeps 1015 |
| 1016 | `1016_wallet_checkout_rollout_flag.sql` | `fix/wallet-flag-clean-base`, PR #1062 | ALLOCATED, open, keeps 1016 |
| 1017 | `1017_admin_set_merchant_status.sql` | `mig/1017-admin-set-merchant-status`, PR #1058 | ALLOCATED, open |
| 1018 | - | reserved for `admin_upsert_product` widened to `numeric(12,3)` | RESERVED |
| 1019 | `1019_user_region_write_path.sql` | `fix/1019-user-region-write-path`, PR #1063 | ALLOCATED, PR closed |
| 1020 | `1020_pos_replay_before_eligibility.sql` | `pos/1020-replay-before-eligibility` | ALLOCATED, merchant integrity |
| 1021 | `1021_pos_void_core_stock_and_deferred.sql` | pos-stock lane, #1056 | ALLOCATED |
| 1022 | - | held for the closed #1010 if that work returns | RESERVED |
| 1023 | - | held for `pos/1002-scratch` if that work becomes real | RESERVED |
| 1024-1025 | - | - | FREE |
| 1026 | `1026_commission_adjustment_settlement_link.sql` | `fix/1026-commission-adjustment-link` | ALLOCATED, never applied anywhere |
| 1027 | `1027_commission_settlement_foreign_key.sql` | `fix/1027-commission-settlement-fk` | ALLOCATED |
| 1028 | `1028_settlement_cannot_be_deleted.sql` | `fix/1028-settlement-cannot-be-deleted`, PR #1074 | ALLOCATED, open, creates `public.migration_grant_snapshots` |
| 1029 | `1029_payout_currency_grouping.sql` | `fix/payout-currency-grouping` | ALLOCATED |
| 1030 | `1030_merchant_ledger_append_only.sql` | `fix/1030-merchant-ledger-append-only`, PR #1076 | ALLOCATED, open, requires 1028 |
| 1031 | `1031_commission_buckets_partition.sql` | `fix/1031-commission-buckets-partition` | ALLOCATED |
| 1032 | `1032_merchant_amount_two_decimals.sql` | `fix/1032-merchant-amount-two-decimals` | ALLOCATED |
| 1033 | `1033_sync_push_foreign_product_guard.sql` | `mig/1033-sync-push-foreign-product` | ALLOCATED |
| 1034 | `1034_admin_scope_guard.sql` | `sec/1034-admin-scope-guard`, PR #1089 | ALLOCATED |
| 1035 | `1035_member_scope_guard.sql` | `sec/1035-member-scope-guard`, not yet pushed | CLAIMED, refuses to run without 1034 by name |
| 1036 | - | `fix/1036-price-cache-text`, cashier lane | RESERVED, filename to be recorded when cut |
| 1037 | - | `cashier/1037-daily-close-override`, cashier lane | RESERVED, filename to be recorded when cut |
| 1038 | `1038_rollback_records.sql` (re-cut from 1015) | `feat/rollback-records`, PR #1091, head `8ab44db` | ALLOCATED |
| 1039-1079 | - | - | FREE |
| 1080 | `1080_pos_sync_refuses_non_positive_lines.sql` | `pos/837-non-positive-lines`, PR #1069 | ALLOCATED |

## Allocation log

| Date | Number | Asked by | What it is | Branch |
| --- | --- | --- | --- | --- |
| 2026-12-07 | 1034 | security lane | the admin scope guard: `_admin_scope_guard(p_region uuid)` and five `ALTER POLICY` statements, replacing the admin arm on the five policies whose region call is evaluated for non-admins | `sec/1034-admin-scope-guard`, PR #1089 |
| 2026-12-07 | 1035 | security lane | the same defect one call deeper, where the admin arm goes through `_admin_member_scope` and `_driver_visible_to_ride_party`: an unfiltered scan of `driver_obligations` raises inside the EXISTS subquery's read of `public.drivers` on a database with a second root. Wider than 1034, so it cannot ride inside 1034's file | `sec/1035-member-scope-guard` |
| 2026-12-07 | 1036 | cashier lane | `RetailCatalogCache` stores price as REAL and needs TEXT with a parse that cannot produce a non-finite decimal, plus a table rebuild for a till that already has the REAL column, because `CREATE TABLE IF NOT EXISTS` will not change an existing column. Client-only, can land on its own | `fix/1036-price-cache-text` |
| 2026-12-07 | 1037 | cashier lane | the server-side daily close records the refused sync ops left behind: count, op ids, the till's local total, the server's total, and the difference named. The override record for a shift that closes with sales the server never received | `cashier/1037-daily-close-override` |
| 2026-12-07 | 1038 | production lane | `supabase_migrations.rollback_records`, written by the rollback file inside its own transaction and read by the applier on every run. Allocated because the lane had cut it at 1015, which was already held | `feat/rollback-records`, PR #1091 |

A reserved number is held for the work named against it. If the branch is renamed the
number follows the work, not the name, and the keeper records the new name.

## Numbers and rollbacks

Three rules, and the third is the one that matters:

1. A number is never reused, including after a rollback. A rolled-back file's number is
   spent.
2. A rolled-back fix comes back as the next free number, with its own pre-image guard.
   Do not re-run the old file at its old number.
3. Deleting a migration's ledger row frees nothing and makes nothing applicable. It is
   useless and destructive. Two rollback notices in the tree currently tell an operator to
   delete the row; the production lane is correcting them. Nothing in this document or in
   any template it points at says to delete a ledger row.

Why a rollback is a dead end at its own number: `plan()` refuses any version at or below
the high-water, the high-water is the maximum recorded digits, and rolling back an older
migration never lowers it. So a rolled-back file is neither recorded nor applicable.

## A number is claimed by a file, not by its contents

A file revised before it lands stays ALLOCATED and only its hashes change. If a hash were
part of what claims a number, every review comment would un-claim it and this record would
be rewritten four times a morning.

What does un-claim a number: the file is deleted, or it is renamed to a different number -
and a lane reports that. Not a hash mismatch.

Current hashes for the two files that have been revised:

| File | sha256 |
| --- | --- |
| `supabase/migrations/1034_admin_scope_guard.sql` | `7f5b907b32c7a9f43aebfc6ff5868f4986ba096d0c807b1e82aa447fcc850ce7` |
| `supabase/rollback/1034_admin_scope_guard_rollback.sql` | `dcc1fec2d2b52ac4bface69a16d6eb3b3c5c82c7f8f14be808a94e35ae2197e0` |
| `supabase/tests/1034_admin_scope_guard_test.sql` | `4894228a32cacc36398a6bd2ff9b9a88dd3d7ae43186770583efaa22d7884e40` |
| `supabase/migrations/1035_member_scope_guard.sql` | `148154a2679fdf5ca6b5696be5ee7d9e2755648e7d3b58ff39f990efdef67095` |
| `supabase/rollback/1035_member_scope_guard_rollback.sql` | `ebaa965342e726ba44efb916633cc1f35f8142a225d2cb749bedbcdc6e152a3d` |
| `supabase/tests/1035_member_scope_guard_test.sql` | `9fee8a123f7287d83ab394cb14cbcf920d6634ace56e390e1bedd89ebdb69449` |
| `supabase/migrations/1038_rollback_records.sql` | `9454932c9dacaa5fee031478dcd11f8e6d8a46ea19c1b69bc7bdbd4c3c5654c0` |
| `supabase/rollback/1038_rollback_records_rollback.sql` | `70ffa038e741e9525fa5f9042c3836213b3ee92f4262209aa2294303ecb36e4b` |

1035 is CLAIMED rather than ALLOCATED for the reason the states exist: the lane reports the
three files cut and hashed, and no ref carries them yet. It moves when a ref does. 1038 was
the same case one minute earlier and moved when `feat/rollback-records` pushed it.

1034's hashes moved at 10:38 when the security lane revised the file after review, at head
`76515e5`. I verified the new three against the ref: they match what the lane reported. The
number did not move with them, which is the point of this section.

One caution about 1038 as it stands: its header comment names its own number. That is
harmless while nothing hashes the file, and it is exactly the shape that stranded 970's
pin when 1021 was renamed - a number inside a body that something later hashes. If any pin
is ever taken over this file's functions, the number has to come out of the body first.

## Dependencies do not live in this file

Numbers and states are here. Dependencies live in `supabase/migrations/DEPENDENCIES.txt`,
and that is the one place they are recorded. This document references them and does not
copy them, so there is one home for each fact.

The shape of a dependency today, and why the record was right while the chain still broke:

- `1030` requires `1028`, and it was declared - `DEPENDENCIES.txt` line 137, with the
  reason above it - and 1030 refuses by name at its own line 165: `public.migration_grant_snapshots`
  is absent, so the file cannot record the grants it is about to change. 1028 creates it.
  Nothing reads `DEPENDENCIES.txt` and nothing makes it block, so a fresh chain aborted
  anyway while the declaration sat there being correct.
- `1035` requires `1034`, and the refusal is the declaration: 1035 does not run without
  1034 and says so by name.

Two shapes, one failure between them: the declaration exists and is not consulted. That is
a different problem from a missing dependency and should be named that way.

If the two files are ever merged, the cost is that `DEPENDENCIES.txt` is read by the
applier's tooling path and this file is read by people; merging means either the tool
learns to parse prose tables or the doc grows a machine format. Until someone decides
that, two files with one home each is cheaper than one file with two formats.

## The filename gate, if it ever reads the tests

Measured on master at 10:39, not turned on:

- 312 files in `supabase/tests`, 263 of them carrying a leading number.
- 4 numbered tests whose number matches no migration on master: `424`, `434`, `805`,
  `904`. None of the four is in `supabase/migrations_archive` either. `424` is the known
  `424a`/`424b` case, files the CLI silently skips.
- 42 numbered tests whose stem differs from the migration's stem, for example
  `389_approved_app_invitations` against `389_app_invitations`, or
  `910_704_repair_align_prod` against `910_704_repair_align_prod_rehearsal`.

So a gate on the number flags 4 files today, and a gate on the stem flags 46. The stems
differ on purpose in most of the 42 - a test is named for the behaviour it proves, not for
the file it proves it about - which makes stem equality a rule the tree has never followed.

## Collisions found, and how each is resolved

The rule used for every one: the branch closest to merging keeps the number, the others
renumber above the highest landed number (1014). Closest to merging means an open PR
beats a closed one, and a closed PR beats a branch with no PR at all.

**1016, two files in one tree.** `fix/wallet-checkout-rollout-flag` carried both
`1016_user_region_write_path.sql` (blob `061d5c88`) and `1016_wallet_checkout_rollout_flag.sql`
(blob `fc431e6b`). That is the version of this that fails its own author's CI, and it was
found at merge time. Resolved: the wallet switch keeps 1016 and is already carried clean by
PR #1062 on `fix/wallet-flag-clean-base`, which has only the one 1016 file. The
`1016_user_region_write_path.sql` copy sits on #1057's branch, which is closed, and it is an
older revision of the work that now lives at 1019 (blob `d9914672` on
`fix/1019-user-region-write-path`). Nothing needs deleting on any open branch; the stale
copy dies with the closed branch.

**1015, two different migrations.** `1015_pos_return_commission_credit_when_settled.sql`
on `fix/pos-return-commission-credit` (PR #1052, open) against
`1015_zero_value_return_records_the_goods.sql` on `pos/1015-zero-value-return`
(PR #1010, closed). Resolved: #1052 keeps 1015. #1010's work, if revived, takes **1022**.

**1002, two different migrations.** `1002_region_scoped_admin_everywhere.sql` on
`mig/1002-region-scoped-admin` (PR #1046, open) against
`1002_pos_numeric_and_pull_widening.sql` on `pos/1002-scratch` (no PR, and named scratch).
Resolved: #1046 keeps 1002. The scratch work, if it becomes real, takes **1023**.

**1000, a second file on a spent number.** `muse/stock-path-one-truth` carries
`1000_stock_writers_through_pos_stock_apply.sql`, a different file from master's landed
`1000_pos_create_sale_stamps_stock_applied.sql`. 1000 is spent, so that file can neither
land nor apply. It is not a rank question to resolve; if the work is wanted it asks for a
free number like any other lane.

**1015, cut a second time by a lane that did not ask.** The production lane cut
`1015_rollback_records.sql` on `feat/rollback-records`, PR #1091, because 1015 was the next
number above the highest file in the tree. 1015 was already held. Reassigned to **1038**,
with the filename, the version string and the notice re-cut to match.

**Not collisions, said so that nobody "fixes" them:** 1004 appears on four branches and
1013 on two, each with the same filename and different revisions - one migration moving
forward, not two migrations. 1014 appears on eleven branches because master's 1014 came in
with the merge base.

## How this list is checked

Every row above was read from a ref, not from a branch name and not from a log walk.
`git log --all` does not reach every ref, so it reports numbers free that a per-ref
`ls-tree` finds claimed. The check is: enumerate refs with `git for-each-ref` (or
`git ls-remote`), then `git ls-tree -r <ref> -- supabase/migrations` per ref, then compare
blobs. A check that covers less than the thing it appears to cover is worse than no check,
because it reports clean.

## What this list does not do

It does not move the registry mark, and it does not make a stranded number harmless.
Production's registry mark is 877, so nothing at 1002 and above is dead there yet. The
first pass whose top reaches 1015 kills every unlanded number below it,
which is what `tool/check_apply_preflight.py` and `tool/open_allocations.txt` exist to
refuse.

That makes ascending order a scheduling rule, not a preference: #1046 at 1002 and the 1003
to 1013 lanes land in ascending order rather than whenever they are ready, 1034 to 1038
land before 1080, and a lane that asks to jump the queue is told the consequence and held.
