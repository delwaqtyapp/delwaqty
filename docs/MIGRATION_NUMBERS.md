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

State as of 2026-12-07 13:03 EET, master `15c29dae6`, read from every branch head at blob
level rather than from branch names.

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
| 1015 | - | released by #1052's move to 1039 | FREE, and still applicable: it is above the landed top 1014 |
| 1016 | `1016_wallet_checkout_rollout_flag.sql` | `fix/wallet-flag-clean-base`, PR #1062 | ALLOCATED, open, keeps 1016 |
| 1017 | `1017_admin_set_merchant_status.sql` | `mig/1017-admin-set-merchant-status`, PR #1058 | ALLOCATED, open |
| 1018 | - | reserved for `admin_upsert_product` widened to `numeric(12,3)` | RESERVED |
| 1019 | `1019_user_region_write_path.sql` | `fix/1019-user-region-write-path`, PR #1063 | ALLOCATED, PR closed |
| 1020 | `1020_pos_replay_before_eligibility.sql` | `pos/1020-replay-before-eligibility` | ALLOCATED, merchant integrity |
| 1021 | - | - | FREE, and it never held a file. One branch name claims it: `cashier/1021-pos-create-sale-stock-applied` carries `970_pos_create_sale_stamps_stock_applied.sql`, whose header says 970. The void core is 990, a different file on a different branch, PR #1056 |
| 1022 | `1022_admin_payout_owner_only.sql` | `fix/admin-payout-owner-only`, PR #1100, head `06265d32` | ALLOCATED, the admin panel's owner-only payout RPCs |
| 1023 | `1023_admin_payout_caps.sql` | admin panel lane, PR #1104 | ALLOCATED: caps `merchant_request_payout` and `admin_review_payout` at 5000 per request and 10000 per Cairo day |
| 1024 | - | money chain lane | RESERVED, the order refund path: `request_refund`, `admin_review_refund`, `_finalize_order_cancel` and the insurance settle all derive what is still refundable independently |
| 1025 | `1025_referral_revocation.sql` | money lane, PR #1118 | ALLOCATED: an admin can revoke a referral code |
| 1026 | `1026_commission_adjustment_settlement_link.sql` | `fix/1026-commission-adjustment-link` | ALLOCATED, never applied anywhere |
| 1027 | `1027_commission_settlement_foreign_key.sql` | `fix/1027-commission-settlement-fk` | ALLOCATED |
| 1028 | `1028_settlement_cannot_be_deleted.sql` | `fix/1028-settlement-cannot-be-deleted`, PR #1074 | ALLOCATED, open, creates `public.migration_grant_snapshots` |
| 1029 | `1029_payout_currency_grouping.sql` | `fix/payout-currency-grouping` | ALLOCATED |
| 1030 | `1030_merchant_ledger_append_only.sql` | `fix/1030-merchant-ledger-append-only`, PR #1076 | ALLOCATED, open, requires 1028 |
| 1031 | `1031_commission_buckets_partition.sql` | `fix/1031-commission-buckets-partition` | ALLOCATED |
| 1032 | `1032_merchant_amount_two_decimals.sql` | `fix/1032-merchant-amount-two-decimals` | ALLOCATED |
| 1033 | `1033_sync_push_foreign_product_guard.sql` | `mig/1033-sync-push-foreign-product` | ALLOCATED |
| 1034 | `1034_admin_scope_guard.sql` | `sec/1034-admin-scope-guard`, PR #1089 | ALLOCATED |
| 1035 | `1035_member_scope_guard.sql` | `sec/1035-member-scope-guard`, PR #1092, head `453d7960` | ALLOCATED, refuses to run without 1034 by name |
| 1036 | - | `fix/1036-price-cache-text`, cashier lane | RESERVED, filename to be recorded when cut |
| 1037 | `1037_pos_shift_close_override.sql` | `cashier/1037-daily-close-override`, head `3c6bf026` | ALLOCATED |
| 1038 | `1038_rollback_records.sql` (re-cut from 1015) | `feat/rollback-records`, PR #1091, head `8ab44db` | ALLOCATED |
| 1039 | re-cut from `1015_pos_return_commission_credit_when_settled.sql`; filename to be recorded when cut | `fix/pos-return-commission-credit`, PR #1052 | RESERVED, waits behind 1026 |
| 1040 | filename to be recorded when cut | money chain lane | RESERVED, must be built on 1029's body, not baseline's |
| 1041 | - | money chain lane | RESERVED, return defect A: a return counted as debt forgiveness instead of cash |
| 1042 | - | money chain lane | RESERVED, `cashier_return_undo` refuses `UNDO_SHIFT_CLOSED` across a shift boundary |
| 1043-1044 | - | - | FREE, released 12:12 EET. Reserved for merchant withdrawal caps and referral rules; both were cut under lower numbers, at 1023 and 1025, so neither reservation was used. See the allocation log |
| 1045 | `1045_wallet_funded_compensations.sql` | `wallet/1045-funded-compensations`, PR #1115 | ALLOCATED, open |
| 1046 | `1046_finalize_driver_earnings_boundary.sql` | `fix/1046-finalize-driver-earnings-boundary`, PR #1105 | ALLOCATED, open |
| 1047 | `1047_insurance_acceptances_policy.sql` | `merchant/1047-insurance-acceptances-policy`, PR #1106 | ALLOCATED, open |
| 1048 | `1048_withdrawal_caps.sql` | `fix/1048-withdrawal-caps-v2`, PR #1113 | ALLOCATED, open |
| 1049 | `1049_anon_grants_on_public_tables.sql` | `sec/1049-anon-grants`, PR #1109 | ALLOCATED, open |
| 1050 | - | - | FREE, withdrawn 12:12 EET: the change it was reserved for replaces a body that 1080 re-emits, so a number below 1080 loses it silently. See the allocation log |
| 1051 | filename to be recorded when cut | money lane, revoking EXECUTE on the cash-payout pair, PR #1128, branch `fix/1015-revoke-client-cash-payout` | RESERVED 2026-12-07 12:12 EET |
| 1052 | filename to be recorded when cut | money lane, the top-up rounding close on `merchant_request_commission_topup` | RESERVED 2026-12-07 12:12 EET |
| 1053 | `1053_pos_void_core_stock_and_deferred.sql`, renumbered from 990, and the file's header now says 1053 | pos-stock lane, on PR #983 branch `feat/pos-stock-batches`, blob `84f725bb`, 8,179 bytes; it was first cut on PR #1056's branch `mig/990-pos-void-core-stock-and-deferred` | ALLOCATED 2026-12-07 12:16 EET: 990 is below master's high-water 1001, so the file is refused on any target that has 1001. Above every number in the tree and every reservation. Moved from PR #1056 into #983's branch at 12:37 EET, so one PR carries the ascending set 983, 985, 1053, 1054; that branch's `DEPENDENCIES.txt` declares `1053 requires 985` |
| 1054 | `1054_pos_void_restore_ledger.sql`, renumbered from 998 | keeper, on PR #983 branch `feat/pos-stock-batches` | ALLOCATED 2026-12-07 12:50 EET, re-cut by the lane at 12:54 EET to 6,327 bytes, blob `97f1d65b`. The comment the file appends used to name 998, which is not a file in this chain; it now names nothing rather than 1054, because a comment inside the `$n$` literal is installed body text, so renumbering it would have moved `prosrc` and the file's own post-state assert would then have refused every install. The pin moved with the edit: `889b4ee3` / 6115 before, `6292c85d` / 6110 after. `DEPENDENCIES.txt` declares `1054 requires 1053`, the pin on the body 1053 composes |
| 1055 | `1055_payout_debit_on_paid.sql`, with `supabase/rollback/1055_payout_debit_on_paid_rollback.sql` and `supabase/tests/1055_payout_debit_on_paid_test.sql`, renumbered from 1013 | production/payout lane, PR #1080, branch `mig/1013-payout-debit` | ALLOCATED 2026-12-07 12:37 EET, and cut by the lane: the branch carries the 1055 files and its `DEPENDENCIES.txt` line reads `1055 requires 417 557 601 610 749 851 971 1022 1023`, with the comment naming why 1022 and 1023 are owed. The rollback now opens with DO NOT RUN THIS FILE and refuses unconditionally, because the pre-image at the 1023 mark has not been embedded. The branch name and the PR title still say 1013 |
| 1056 | `1056_pos_stock_ledger_ownership.sql`, 38,676 bytes, 616 lines | merchant app lane, on PR #983 branch `feat/pos-stock-batches`, blob `8871316d` | ALLOCATED 2026-12-07 12:37 EET: restores the stock-ledger ownership declaration on `cashier_return_sale` and `cashier_return_undo`, which 985, 999 and 1001 drop, plus a deferred tripwire that raises on a double. Cut. Its `DEPENDENCIES.txt` line reads `1056 requires 1001`; it named 986 when I first read the file and the lane withdrew it, with the comment recording that the string it needs is installed by 967 and preserved by 986 and that nothing in 1056 pins 986's body |
| 1057-1079, 1087, 1094 | - | - | FREE. 1094 was #1151, the renumber of 461, and 461 closed as superseded by `556_public_table_select_revokes.sql` on master, which is a port of the held 452 package - so there is nothing left to renumber and the number is free again |
| 1080 | `1080_pos_sync_refuses_non_positive_lines.sql` | `pos/837-non-positive-lines`, PR #1069 | ALLOCATED |
| 1081 | to be recorded when cut | single-root region constraint, branch `sec/1081-regions-single-root`, PR #1139 | ALLOCATED 2026-12-07 13:01 EET by the parent: exactly one root region, and the four payout bypasses say what they mean |
| 1082 | to be recorded when cut | cashier lane | ALLOCATED 2026-12-07 13:02 EET: align 796's `cashier_create_shop` type whitelist with `merchants_type_check`, and refuse an unknown non-empty type instead of rewriting it to 'general'. The two disagree today - the constraint accepts 'meat' and 'home' and 796 does not list them, so a legal type is silently filed as a different one at 796:73-75, and `merchants.type` is the key `get_commission_rate('merchant', type)` reads |
| 1083 | to be recorded when cut | cashier lane, offline path, block of four | ALLOCATED 2026-12-07 13:02 EET: the device-credential enrolment path, which has to exist before a claim can be made. Lowest of the block for that reason |
| 1084 | to be recorded when cut | cashier lane, offline path, block of four | ALLOCATED 2026-12-07 13:02 EET: the claim RPC. Above 1083, whose enrolment it depends on |
| 1085 | to be recorded when cut | cashier lane, offline path, block of four | ALLOCATED 2026-12-07 13:02 EET: the reset op, through the existing push. Above 1080, which is the highest file that re-emits `cashier_sync_push` |
| 1086 | to be recorded when cut | cashier lane, offline path, block of four | ALLOCATED 2026-12-07 13:02 EET: a staff pull that can carry a verifier set |
| 1087 | to be recorded when cut | money lane, held provisionally by the keeper | RELEASED 2026-12-07 13:10 EET: the CHECK it was reserved for is already inside `1023_admin_payout_caps.sql` on `fix/admin-payout-caps` (20,921 bytes, blob `f974e8a3`), lines 151-156: `ADD CONSTRAINT merchant_payout_requests_approved_reviewed CHECK (status <> 'approved' OR reviewed_at IS NOT NULL)`. Nothing needs 1087, so the number is free again and the row stays here as released rather than being deleted. If 1023 is abandoned rather than merged, the CHECK has no home and a number has to be asked for again |
| 1088 | `1088_obligation_cash_base.sql`, renumbered from 925, which was itself renumbered from 886 | cashier obligation lane, branch `w886-obligation-cash-base` | ALLOCATED 2026-12-07 13:06 EET: 925 is held by `925_money_refusals_stop_reporting_success.sql` on `fix/925-money-refusals`, and that file keeps it. The only place the migration file names its own number is its first line, and the branch carries no `DEPENDENCIES.txt` at all, so no dependency line names 925. The move also has to reach `supabase/rollback/925_obligation_cash_base_rollback.sql` and `supabase/tests/925_obligation_cash_base_test.sql`, whose header comments still say 886 from the first move |

| 1089 | `1089_wallet_accounting_restore.sql`, 44,376 bytes, 757 lines | keeper, the restore set for production | ALLOCATED 2026-12-07 13:22 EET: a carrier for 851, which production never got and which the applier will not run at its own number because it is below the high-water. 851's text with three changes, each named in the header: the temporary snapshot is dropped before it is created, the five `bucket_known` CHECKs are added only when absent because 851's plain `ADD CONSTRAINT` raises 42710 on a second apply and leaves the run half done, and `account_day_totals` is installed only where absent because 919 re-emits it with a sixth branch for direct payments. Resolves `919:43` and `919:81`. Not part of the chain: the restore pass runs first, by hand |
| 1090 | `1090_cashier_pull_available_restore.sql`, 6,223 bytes, 112 lines | keeper | ALLOCATED: a carrier for 858, and the least obvious of the five, because every name 858 creates is already present on production. The function exists and it is the wrong function: the live two-argument body is `9eaddd7d` / 1318, and `865:64` accepts only 858's `7a4d017e` / 1361 or its own `d1d3fa35` / 7144. A gap with no missing name is still a gap. Resolves `865:64` |
| 1091 | `1091_incremental_pull_restore.sql`, 14,531 bytes, 270 lines | keeper | ALLOCATED: a carrier for 865, twelve statements carried verbatim. It writes nothing where the four-argument pull already exists, because 900, 903 and 929 are numbered below it and each re-emits that body: installing 865's body there would undo the cursor cap, the single snapshot and the customer balances. Resolves `900:30`, `903:26` and `929:37` |
| 1092 | `1092_delivery_recipient_contact_restore.sql`, 27,669 bytes, 512 lines | keeper | ALLOCATED: a carrier for 788, which adds the twelve-parameter `create_order` and `order_recipient_phones`. 788 decides for itself - four DO blocks returning early on visible work, every DDL statement IF NOT EXISTS or drop-then-create - so the carrier is its text under a new header and needs no gate of its own. It carries the set's one destructive statement, `DROP COLUMN IF EXISTS orders.recipient_phone`, on a column no shipped migration creates; the header names the read that settles whether it exists on production before the drop runs. Resolves `941:85`, and 942 with it |
| 1093 | `1093_admin_default_permissions_by_level_restore.sql`, 14,738 bytes, 270 lines | keeper | ALLOCATED: a carrier for 875. The weakest evidence in the set: its guard needs six objects, five of them on the production load, the sixth `public.regions` whose CREATE TABLE fails there because its defaults call functions the dump defines later, so it applied only on a repaired load. Its correctness rests on production's inventory, which its own guard checks at run time. Resolves `885:88`. The merger had taken 1093 for a renumber and moves to 1094, so that renumbering shifts up one as a block |
| 1095 | `1095_platform_settings_write_guard.sql`, renumbered from 760 | PR #1152, branch `renumber/1094-platform-settings-guard`, head `1d7858cde`, carrying PR #525's file | ALLOCATED 2026-12-07 13:21 EET on the parent's instruction: the renumber block starts at 1094 and 1095 is the first number after the keeper's span, and #525's file is the one it was named for. A rename only - 760's body is unchanged, and the file declares `1095 requires 672 393` |
| 1096 | filename to be recorded from the lane's branch | money chain lane, allocated by the parent | ALLOCATED 2026-12-07 13:29 EET: the coupon-aware goods base, which closes the 9 EGP captain over-remittance - a captain remits 9 EGP more than the customer handed over. Written fresh against master's `749` rather than as a re-cut of a lower number, and the `v_mw` assignment is kept because it is read in the merchant notification block. Filename and blob are owed by the lane; the number sits above every file it depends on, 749 included |
| 1097 and up | - | - | FREE |

**Numbers deliberately not taken**, said so that a gap is not read as a missing allocation: #1153 changes a guard message inside `875_admin_default_permissions_by_level.sql` and #1154 is a Python tool under `tool/`. Neither carries a migration, so neither takes a number. A change to an existing migration does not need one - it needs that file's pin re-read, and 875 is one of the five carriers the keeper holds 1089 to 1093 for, so #1153 is a keeper question rather than a number question.

## Which copy of this list is live

This document is the ledger of record. `tool/open_allocations.txt` is the machine-readable
copy that `tool/check_apply_preflight.py` reads, and it is derived from this one, not the
other way round.

It has already drifted, which is why this section exists. At #1042's head `724df94f` it
states that master's highest migration is 1001 at `33f959f7`, calls 1002 free, and calls 1007
to 1013 free - while master carries 1014 and 1002, 1007, 1011, 1012 and 1013 are all
allocated to live branches. A lane that took its number from that file would read a stale
tree and pick a number somebody already holds.

So: the keeper allocates here, sends the line for `open_allocations.txt` to the lane that
carries that file - the keeper has no push credential - and the line comes out when the file
lands. A number is not allocated
until it is in this document, whatever the file says. When the two disagree, this document
is right and the file is stale - and that is a finding to report, not a licence to edit
either one quietly.

One more failure belongs here. The chain of patches that produces this file reproduces it byte
for byte from its base, and on 2026-12-07 a keeper tried to reproduce it from two filenames
recalled wrong. The run failed in a way that looked like a broken chain. It was a broken note.
Read a filename from the file on disk before putting it in a chain, and when a chain fails, check
the names before doubting the chain.

## Allocation log

| Date | Number | Asked by | What it is | Branch |
| --- | --- | --- | --- | --- |
| 2026-12-07 | 1034 | security lane | the admin scope guard: `_admin_scope_guard(p_region uuid)` and five `ALTER POLICY` statements, replacing the admin arm on the five policies whose region call is evaluated for non-admins | `sec/1034-admin-scope-guard`, PR #1089 |
| 2026-12-07 | 1035 | security lane | the same defect one call deeper, where the admin arm goes through `_admin_member_scope` and `_driver_visible_to_ride_party`: an unfiltered scan of `driver_obligations` raises inside the EXISTS subquery's read of `public.drivers` on a database with a second root. Wider than 1034, so it cannot ride inside 1034's file | `sec/1035-member-scope-guard` |
| 2026-12-07 | 1036 | cashier lane | `RetailCatalogCache` stores price as REAL and needs TEXT with a parse that cannot produce a non-finite decimal, plus a table rebuild for a till that already has the REAL column, because `CREATE TABLE IF NOT EXISTS` will not change an existing column. Client-only, can land on its own | `fix/1036-price-cache-text` |
| 2026-12-07 | 1037 | cashier lane | the server-side daily close records the refused sync ops left behind: count, op ids, the till's local total, the server's total, and the difference named. The override record for a shift that closes with sales the server never received | `cashier/1037-daily-close-override` |
| 2026-12-07 | 1039 | pos-return lane, reassigned by the keeper | the return-after-settlement commission credit, moved off 1015 because the file reads `platform_commissions.adjusts_settlement_id`, which 1026 creates. A number below a file it needs is a wrong number, not a chain problem | `fix/pos-return-commission-credit`, PR #1052 |
| 2026-12-07 | 1024 | money chain lane | the order refund path: `request_refund` allows any amount up to the order total, `admin_review_refund` caps at the total rather than the remaining refundable and only flips the order to `refunded` when the amount equals the total, and `_finalize_order_cancel` then refunds the full total because the order still reads `paid` - a 30 refund followed by a cancel pays 130 on a 100 invoice. The insurance settle has the same blindness | to be recorded when cut |
| 2026-12-07 | 1041-1044 | money chain lane | four files, contiguous: return defect A, `cashier_return_undo` across a closed shift, merchant withdrawal caps, referral rules. All sort above 1039 because 1039 re-points the returns chain | to be recorded as each is cut |
| 2026-12-07 | 1040 | money chain lane | `public.finalize_driver_earnings`: the SUM in the payout loop and the UPDATE that marks what it summed must agree on `settlement_id IS NULL`, or a second run inside one settlement counts already-marked rows and pays them again | to be recorded when cut |
| 2026-12-07 | 1050 | cashier lane | reserved at 12:10 EET for the server half of the replay reconciliation fix, withdrawn at 12:12 EET and the number left free: the change replaces a function body that 1080 re-emits, so any number below 1080 loses the change on apply order, silently. A number is not a claim about order of effect | - |
| 2026-12-07 | 1043-1044 | money chain lane, released by the keeper | reserved for merchant withdrawal caps and for referral rules, and never used: the work was cut under lower numbers, `1023_admin_payout_caps.sql` in PR #1104 and `1025_referral_revocation.sql` in PR #1118. This line is "reserved for work that was cut under a lower number", which is not the same entry as a renumbering | - |
| 2026-12-07 | 1051 | money lane | revoking EXECUTE on `merchant_request_cash_payout` and `owner_review_merchant_cash_payout`, the cash-balance pair 749 created. Not the RPCs 1023 caps, so no `requires` line is owed; 1013 re-grants `authenticated` and sorts below it | `fix/1015-revoke-client-cash-payout`, PR #1128. The branch name keeps 1015 because renaming a pushed branch means deleting it, so a scan of refs will see 1015 in a branch name and find no 1015 file |
| 2026-12-07 | 1052 | money lane | the top-up rounding close on `merchant_request_commission_topup`: the only migration in the tree that carries that body is 535, so nothing above 1052 re-emits it | to be recorded when cut |
| 2026-12-07 | 1053 | pos-stock lane, allocated by the keeper | the void core, cut as 990 in PR #1056, below master's high-water 1001 and therefore refused on any target that has 1001. Above every number in the tree; nothing above 1001 re-emits `_pos_void_core`, and the chain that pins it stops at 998 | `mig/990-pos-void-core-stock-and-deferred`, PR #1056, head `50512e0e`. The branch name keeps 990, the second branch today whose name is a stale number |
| 2026-12-07 | 1054 | keeper | the re-pin on the void core, cut as 998. A pin has to sit above the body it pins | to be recorded when cut |
| 2026-12-07 | 1021 | pos-stock lane, corrected by the keeper | recorded as the void core's new number on the strength of a branch name, and no 1021 file exists on any ref. The branch `cashier/1021-pos-create-sale-stock-applied` carries `970_pos_create_sale_stamps_stock_applied.sql`, whose header says 970, and the void core is 990, a different file on a different branch. The number is free | - |
| 2026-12-07 | 1055 | production/payout lane, on the parent's instruction | the 1013 renumber, and the re-cut exists on the branch: `1055_payout_debit_on_paid.sql` with its rollback and test, 14 files on PR #1080. 1013 defines eight functions and deletes strings 1022 asserts on two of them; 1023 requires 1022 and rebuilds `merchant_request_payout` from the 417 body, so the re-cut has to carry 1022's gate and 1023's caps forward - and the branch's `DEPENDENCIES.txt` line does declare both, with a comment saying why | `mig/1013-payout-debit`, PR #1080. The branch name and the PR title still say 1013, the fourth branch today whose name is a stale number |
| 2026-12-07 | 1056 | merchant app lane, allocated by the parent | restores the stock-ledger ownership declaration on `cashier_return_sale` and `cashier_return_undo` after 985, 999 and 1001 drop it, plus a deferred tripwire that raises on a double. Above 1001, 1053 and 1054 by requirement, so above every file it touches | to be recorded when cut |
| 2026-12-07 | 1053, 1054, 1056 | pos-stock lane, recorded by the keeper | the ascending set is on one branch: PR #983 carries 1053, 1054 and 1056 as files, and its `DEPENDENCIES.txt` carries the three lines that were owed - `1053 requires 985`, `1054 requires 1053`, `1056 requires 1001`, each with a comment naming what it pins. The 1056 line named 986 when I read it at `f8de70eb` and reads 1001 now; the lane withdrew 986 because the string 1056 needs is installed by 967 and preserved by 986, and a line naming it would claim a pin 1056 does not make. 1054 was re-cut at 12:54 EET to 6,327 bytes, blob `97f1d65b`, and its output pin moved from `889b4ee3` / 6115 to `6292c85d` / 6110 when the number left the comment | `feat/pos-stock-batches`, PR #983 |
| 2026-12-07 | 1087 | money lane, held by the keeper | a CHECK that an approved payout row cannot have a null `reviewed_at`. Provisional: if the lane folds it into 1023's unmerged file it needs no number of its own, and the reservation is released with a note here rather than deleted | to be recorded when cut |
| 2026-12-07 | 1083-1086 | cashier lane, allocated by the keeper | the offline path as one block rather than four asks: device-credential enrolment (1083), the claim RPC (1084), the reset op through the existing push (1085), and a staff pull that carries a verifier set (1086). The order inside the block is a dependency order, not a preference - a claim cannot run before enrolment exists, and the reset op re-emits `cashier_sync_push`, which 1080 is the highest file to touch | to be recorded when cut |
| 2026-12-07 | 1082 | cashier lane, allocated by the keeper on the parent's instruction | align 796's `cashier_create_shop` whitelist with `merchants_type_check` and refuse an unknown type rather than rewriting it to 'general'. 796 lists fourteen types and the constraint accepts 'meat' and 'home' as well, so a legal type is filed as a different one and `get_commission_rate('merchant', type)` reads the wrong key | to be recorded when cut |
| 2026-12-07 | 1081 | single-root lane, allocated by the parent | exactly one root region, and the four payout bypasses say what they mean. 1080 was the highest number any open PR named before this | `sec/1081-regions-single-root`, PR #1139 |
| 2026-12-07 | 1038 | production lane | `supabase_migrations.rollback_records`, written by the rollback file inside its own transaction and read by the applier on every run. Allocated because the lane had cut it at 1015, which was already held | `feat/rollback-records`, PR #1091 |
| 2026-12-07 | 1088 | keeper, on the parent's instruction | the cash obligation base, cut as 886 and then moved to 925: 886 is below master's high-water, and 925 is held by the money_refusals file. Above every number in the tree and every reservation | `w886-obligation-cash-base` |
| 2026-12-07 | 1087 | money lane, released by the keeper | the CHECK that an approved payout row cannot have a null `reviewed_at` is already in 1023 on `fix/admin-payout-caps`, lines 151-156, constraint `merchant_payout_requests_approved_reviewed`, so the provisional reservation is released rather than used and 1087 is free again | n/a |

| 2026-12-07 | 1089-1093 | keeper, on the parent's instruction | the restore set for production: carriers for 851, 858, 865, 788 and 875, applied in that order before the chain resumes. A carrier exists because production's high-water passed the original number and no route can apply a file at or below the high-water; each installs the same objects through a number the applier will run, and leaves alone any database where a later file already owns them. After the set and before the chain the database is production plus those five files' objects with the registry unchanged, and the one gap the set does not close is 837, which is not missing by name and is carried by 881 inside the chain rather than here. The set is deliberately not the chain's prerequisites either: after the five, the chain still has its own work to do, and the five refusals the money lane measured - 906, 985, 999, 1000 and 1001 - are expected rather than failures. A refusal that looks like a failure at three in the morning is how someone reruns something they should not | to be recorded when the branch is cut |
| 2026-12-07 | 1096 | money chain lane, allocated by the parent | the coupon defect: the goods base ignores the coupon, so a captain remits 9 EGP more than the customer handed over. Written fresh against master's 749; the v_mw assignment stays because the merchant notification block reads it | to be recorded when cut |

A reserved number is held for the work named against it. If the branch is renamed the
number follows the work, not the name, and the keeper records the new name.

## Renumberings

Every renumbering is recorded here, with the date and who decided it. A number that moves
and leaves no trace is worse than a number that is late, because the next reader sees a gap
and fills it. The allocation log above records the number a lane ends up with; this table
records the move, and it is filled from the lane's statement or the keeper's own decision,
never from a branch name that looks like it moved.

A reservation released because the work was cut under a lower number is a different entry
from a renumbering. The work moved before it had a file, so there is no old number to name
and nothing was renamed; the only fact is that the number was never used. Those entries say
so in that phrase rather than calling it a move.

| Date | From | To | Decided by | Why |
| --- | --- | --- | --- | --- |
| 2026-12-07 | 1015 | 1039 | keeper | the file reads `platform_commissions.adjusts_settlement_id`, which 1026 creates, so a number below 1026 is a wrong number rather than a chain problem. #1052 had held 1015 that morning and moved the same morning |
| 2026-12-07 | 1015 | 1038 | keeper | the production lane cut `1015_rollback_records.sql` without asking, and 1015 was already held. 1015 is free again and still above the landed top, 1014 |
| 2026-12-07 | 990 | 1053 | keeper | 990 sat below master's high-water once 1001 landed, so it could never have run on a target that has 1001. Nothing above 1001 re-emits `_pos_void_core` - 990's own header says 999, 1000 and 1001 do not pin it and the chain stops at 998 - and 1053 is above every number in the tree, so the requirement holds without naming each file |
| 2026-12-07 | 1013 | 1055 | keeper, on the parent's instruction | 1013 was cut before 1022 landed. 1022 asserts `LEDGER_NOT_RECONCILED` and `region_authority_id` in `admin_mark_payout_paid` and `admin_reverse_payout`, and 1013's bodies do not carry them, so 1013 at its own number removes the subject of a landed assertion. 1023 then requires 1022 and rebuilds `merchant_request_payout` from the 417 body, so this is not a rename: the file has to carry 1022's gate and 1023's caps forward |
| 2026-12-07 | 998 | 1054 | keeper | 998 pins the body 990 installs, so it has to sort above it. Moving the void core above 1001 without moving the pin would leave the pin below the body it pins |
| 2026-12-07 | 925 | 1088 | keeper, on the parent's instruction | `925_obligation_cash_base.sql` on `w886-obligation-cash-base` collided with `925_money_refusals_stop_reporting_success.sql` on `fix/925-money-refusals`. The parent ruled at 13:04 EET that the money_refusals file keeps 925, so the cash-base file moves above the highest landed number. It is a rename plus the file's own first line: nothing else in the file names 925, and the branch has no `DEPENDENCIES.txt` |

## A number must be higher than every file it depends on

A file's number is not just a queue position. If the file reads an object another migration
creates, its number must be higher than that migration's, or it runs first and fails. Two
numbers were claimed this morning by files that could not honour them, and this is the rule
that would have caught both:

- `1030` needs `1028`'s `public.migration_grant_snapshots` and is above it, so the number is
  right and only the landing order was in question.
- `1015` needed `1026`'s `platform_commissions.adjusts_settlement_id` and sat below it, so
  the number was wrong. It moved to 1039.

Dependencies are declared in `DEPENDENCIES.txt` (see below). The number is checked here: a
file whose dependency has a higher number is refused a number until it is re-cut.

## A number is not an order of effect

A number is a queue position for the file. It says nothing about which body wins. Two
migrations can both replace the same function, the higher number is applied second, and the
body it installs is the one left in the database: the lower-numbered change to that body is
not deferred, it is gone. That is the high-water rule one layer down, and this list has been
missing it.

1050 was allocated to the cashier lane at 12:10 EET and withdrawn at 12:12 EET for exactly
this. The change it was reserved for replaces a body that 1080 re-emits, so any number below
1080 loses the change on apply order, silently. The number is free again.

Two rules follow.

**Allocation reads the body.** A lane that asks for a number names the functions its file
replaces, and the number must sit above the highest migration that re-emits any of them. The
map from function to highest number is derivable - scan each ref's migrations for
`create or replace function <schema>.<name>(` and take the highest number per function - and
it is evidence, not a guard: it cannot see a holder who has not cut a file yet, a body
installed by EXECUTE or dynamic SQL, an `ALTER FUNCTION`, or a rename.

**The pin is the guard.** A migration that replaces a function body ships a pin of
`md5(prosrc)` of the body installed at its own number. Two properties make it work:

- The hash comes from an install, not from the file text. A hash computed from the file
  proves what the file says and not what the database has, which is the same defect as a
  test that copies the rule it tests.
- It names the body installed at that migration's own number, not the body in the first
  file that ever carried the function. 533 and 535 both carry
  `merchant_request_commission_topup`, and 533's body is history rather than truth.

A replacement is not applied on the strength of its own pin alone. Before it rewrites a function
it checks the body it is about to replace against the body the predecessor recorded, and refuses
when they differ: a pin on the way out is a claim about the result, and a check on the way in is
what stops that result being built on a body nobody expected. This is a required step, not
guidance - 1048 over 749, 1051 over 423 and 1054 over 985 were each a file written against a
body the chain no longer had.

The pin aborts with a message that names both hashes and tells the operator to patch the
body that is there rather than overwrite it. A migration that replaces a body with no pin
does not land. The checker can follow; the rule holds today.

A precondition that accepts a set of pre-images is a weaker pin, because it cannot tell a legitimately replayed body from a hand-edited one. 673 accepts three bodies of `create_order` - 12,798 characters for the live body, and 12,797 and 12,796 for a fresh-chain replay, which its own comment attributes to trailing-newline handling - and 858 accepts two for `cashier_sync_pull`, 1,318 and 1,361; in both, an alternative one character short of the live body is accepted for any reason at all, including a comment edited inside the literal that nobody re-measured.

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
| `supabase/migrations/1037_pos_shift_close_override.sql` | `3a0a7c058ff802de636b1794de9d91cb9bda654a1d7e3a31d2e88a7031d63b20` |
| `supabase/rollback/1037_pos_shift_close_override_rollback.sql` | `49acf86d9c9e96de79e009e6e1e0ad0f65d972b12c5a909ef28d8c0826672459` |
| `supabase/tests/1037_pos_shift_close_override_test.sql` | `5b0b43cbc6601dc48feba15124857aeda22974fef26a55139644abc391b6eff7` |
| `supabase/migrations/1022_admin_payout_owner_only.sql` | `4d713fcf53dcb3946412d503e8447884fdfcacf0dcff8f369d874d92a2e216e2` |
| `supabase/rollback/1022_admin_payout_owner_only_rollback.sql` | `c0ffbafa891b8a9d1fd4d4b8daf050bcda342b1ed8ac425a44fe4c6b7555beea` |
| `supabase/tests/1022_admin_payout_owner_only_test.sql` | `da14c3dad3496f3d22ca8d1014e88b683a481b69d820ac8c61a81878ef87500d` |

1035 was CLAIMED for about two minutes and is ALLOCATED now that `sec/1035-member-scope-guard`
carries it at head `453d796`; I hashed all three from the ref and they match what the lane
reported. 1038 and 1037 moved the same way, when a ref carried them. That is the transition
working in both directions: it waits for the ref, and it does not wait for anyone's word.

1034's hashes moved at 10:38 when the security lane revised the file after review, at head
`76515e5`. I verified the new three against the ref: they match what the lane reported. The
number did not move with them, which is the point of this section.

One caution about 1038 as it stands: its header comment names its own number. That is
harmless while nothing hashes the file, and it is the shape that strands a pin: a number
inside a body that something later hashes. If any pin is ever taken over this file's
functions, the number has to come out of the body first.

### A branch name is not a number

Renaming a pushed branch means deleting it, so a branch name keeps whatever number it was born
with, permanently. Two today: `fix/1015-revoke-client-cash-payout` carries migration 1051, and
`cashier/1021-pos-create-sale-stock-applied` carries
`970_pos_create_sale_stamps_stock_applied.sql`. Neither number says anything about the file.

A scan of refs will therefore report a number as held that no file holds, and this list was
wrong once that way: it recorded 990 as renumbered to 1021 on the strength of a branch name, and
no 1021 file exists on any ref. That false move was written twice, in the renumbering table and
again in the pin section, and the second copy is why it took a lane reading every ref to kill it:
a wrong fact recorded twice reads as corroboration, and it is worse than the same fact recorded
once. Branch-to-number mappings belong here as facts, and an
allocation is never inferred from a ref name. The same mistake has a second shape - a branch
name that outlives the file it was cut for - and the cure is the same: read the file, not the
ref.

## Which file a person opens: the baseline, not the migration

The baseline snapshot is the authority for what is deployed. Migration text is a record of
intent. Any comparison of a live function body compares against
`supabase/baseline/production_functions_2026_12_06.sql`, not against the migration that last
touched it.

That rule would have saved the 981 item entirely. `public.cashier_shortage_list` measures
identically in production and staging - `md5(prosrc)` `5f1548d4db39d7ba70c1097c1b0d7e9d`,
839 characters, `PRO_REQUIRED` present - and matches the baseline's extracted body exactly.
It does not match 378's own migration text, which is 833 characters and
`4ec8d8decca182a4bc1e7d69bb532a9a`. Six characters, formatting rather than behaviour, and a
diff against 378 would have called it drift and sent someone to restore a body that was
already there.

981 is not recorded here as a number anything can be applied from: there is no 981 file on
master and no PR of its own. The file `981_pos_stock_wrappers_and_board.sql` is readable on
seven branch heads, in two revisions, but no open PR carries it as its own change, so a
number cannot be assigned to a claimant.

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

The void-core batch owes three declarations, and they go in with the files, because a line
naming a file that is not in the directory is a refusal on every run: `1053` requires `985`
(its pre-image is the body 985 installs, and it does not require 983 because it re-applies
983's two pairs itself), `1054` requires `1053` (it pins 1053's output), and `1056` requires
`1001` (the two bodies it restores are 1001's, and 985 arrives through 1001).

Two shapes, one failure between them: the declaration exists and is not consulted. That is
a different problem from a missing dependency and should be named that way.

If the two files are ever merged, the cost is that `DEPENDENCIES.txt` is read by the
applier's tooling path and this file is read by people; merging means either the tool
learns to parse prose tables or the doc grows a machine format. Until someone decides
that, two files with one home each is cheaper than one file with two formats.

## Paired statements must agree on what they touched

A SUM and the UPDATE that marks what it summed are two statements, not one. The set the
UPDATE touches must be the set the SUM was paid for: captured, not re-derived.

A commission row committed by another session between the two statements is invisible to
the SUM and visible to the UPDATE, so it is marked settled and linked to a settlement that
never paid it, and it can never be paid afterwards. The advisory lock serialises other
finalize runs; it does not serialise the writers that create commissions.

The fix is to stop re-deriving the set: `array_agg` the ids in the SELECT and mark exactly
those with `id = ANY(v_ids)`, then postcheck that the marked count equals the captured count
and the marked sum equals the paid amount. A row arriving mid-window stays `computed` and
the next run pays it.

This is 1040's case, and the predicate is not the problem. Both `000_baseline.sql` and the
unlanded 1029 already carry `AND pc.settlement_id IS NULL` in the SUM and again in the
UPDATE; the hole is the boundary between the two statements. Read against the tree before
allocating the number, which is how the wrong description - a missing predicate - was
caught before anyone wrote a file for it.

**A derived figure gets one definition that every writer calls.** Three writers crediting a
refund against the same order, none of them asking what has already been refunded, is the
same shape as the SUM-and-UPDATE pair: a shared number derived independently in more than
one place. A stored copy of it is a bug waiting for a fourth writer. 1024 is that case.

**A file that re-emits a function must be built from the highest-numbered file that also
re-emits it.** 1029 and 1040 are the worked example: currency grouping in 1029, id capture in
1040, the same body, and whichever lands second must carry both. While both are unlanded that
is a chore; the moment one merges and the other is rebuilt from an older copy it is a silent
regression.

The same rule, applied to the returns chain as it now stands, with the numbers checked
rather than assumed: `1001` defines `cashier_return_sale` and `cashier_return_undo`; `1039`
rewrites both by string replacement so they call the five-argument `_pos_return_commission`
instead of the four-argument one, and it refuses to run if any other function calls the old
form; `1041` rewrites `cashier_return_sale` again, and `1042` rewrites `cashier_return_undo`. So
1041 and 1042 must be built on the bodies 1039 leaves, not on 1001's text - a body built on 1001's calls a four-argument function that 1039 has replaced.

1040 must be built on 1029's body, not on baseline's. 1029 re-emits
`public.finalize_driver_earnings` whole to add currency grouping, and it is the body that
will be deployed when 1040 lands, so a file built on baseline's body quietly drops the
currency grouping.

## Widening a function's signature

Prefer a new column plus a new function to a defaulted parameter on an existing one. A
defaulted parameter creates a second signature, which makes every existing call ambiguous
at the point where the till or the app passes six arguments and Postgres has to choose. The
cashier lane made that call on 1037 - the override went on `pos_shifts` as a column rather
than into `cashier_daily_close` - and it is the same reasoning that keeps the pins on that
body intact.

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
(PR #1010, closed). Resolved: #1052 kept 1015 that morning and moved to 1039 the same morning, when it turned
out to need 1026's column. #1010's work, if revived, takes the next free number above 1044.

**1002, two different migrations.** `1002_region_scoped_admin_everywhere.sql` on
`mig/1002-region-scoped-admin` (PR #1046, open) against
`1002_pos_numeric_and_pull_widening.sql` on `pos/1002-scratch` (no PR, and named scratch).
Resolved: #1046 keeps 1002. The scratch work, if it becomes real, takes the next free
number above 1044 - it was held at 1023 until the admin panel claimed that for real work.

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

## A dead number is three problems, not one

A sweep of the 412 open PRs found 175 whose only migration sits at or below the tree's
highest. That is one pile only at a distance. It is three, and each has a different
treatment:

- **Duplicated work, which closes.** The migration is already on master, often from another
  branch and sometimes under another number. #81 (452) and #120 (461) are both the revoke
  package that is on master as `556_public_table_select_revokes.sql`, described in its own
  header as the port of the held 452 package. #988 and #1014 are earlier drafts of 984 and
  999: same numbers, same subject lines, later and larger revisions on master.
- **Abandoned but wanted work, which renumbers.** Nothing on master does it.
- **A dead number riding on live code, which keeps its code.** The migration is already on
  master but the branch carries code that is not. #684's `796_cashier_create_shop.sql` is
  byte-identical to master's 796, while the branch carries unlanded receipt printing and
  catalog code whose `AccountContext.cs` calls `cashier_create_shop`. #636's 749 is an
  earlier draft of master's 749, while the branch carries `772_coupon_reconciliation.sql`
  and `778_cash_refund.sql`, neither of which is on master. Closing either of those would
  have looked exactly like housekeeping, and would have deleted work nobody had landed.

The item tag is not the key to this. #617's 750 carries `R5-OF-01` as the name of a finding,
and #607, #560 and #558 carry `R4-02` as the name of a review batch; neither means the work is
on master. A tag is a label people write about work, not an identity for it. Number plus
subject line is the objective key: two files with the same number and the same subject are
the same work by construction.

The high-water check in #1150 cannot catch the first kind, because a held file can be correct
and then be ported under a different number, which is what happened to 452. What catches it
is the subject line, and that is worth a comment on the PR rather than a required check: a
follow-up that legitimately extends the same work carries the same subject, and a required
context would block it for a reason its author cannot satisfy.

## How this list is checked

Every row above was read from a ref, not from a branch name and not from a log walk.
`git log --all` does not reach every ref, so it reports numbers free that a per-ref
`ls-tree` finds claimed. The check is: enumerate refs with `git for-each-ref` (or
`git ls-remote`), then `git ls-tree -r <ref> -- supabase/migrations` per ref, then compare
blobs. A check that covers less than the thing it appears to cover is worse than no check,
because it reports clean.

A scan of files cannot see a holder who has not cut one. An allocation is a promise, and a
promise has no file, which is why reservations are written down here before anything exists.
It is also why FREE means unheld and not safe: 1015 was free when the money lane numbered its
revoke there, and the number was still wrong, because 1023 re-emits the same bodies above it.

Two rules about the rows themselves. A row is written from a file that exists, and an
intention is recorded as an intention - the ALLOCATIONS block in DEPENDENCIES.txt carried
"1006 renumbered from 1003" for a move that never became a file. And a collision note or a
dependency names the function, not the family it belongs to: two pairs of payout RPCs with the
same cap figures, and two functions with "payout" in the name, were each taken for a match
once in one morning.

## What this list does not do

It does not move the registry mark, and it does not make a stranded number harmless.
Production's registry mark is 877, so nothing at 1002 and above is dead there yet. The
first pass whose top reaches 1015 kills every unlanded number below it,
which is what `tool/check_apply_preflight.py` and `tool/open_allocations.txt` exist to
refuse.

That makes ascending order a scheduling rule, not a preference: #1046 at 1002 and the 1003
to 1013 lanes land in ascending order rather than whenever they are ready, 1034 to 1038
land before 1080, and a lane that asks to jump the queue is told the consequence and held.
