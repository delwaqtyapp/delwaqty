# MIGRATION NUMBERS - the reserved list, from 1002 up

Version v239. Cut 2026-12-20 09:52 EET by the keeper. Supersedes v238 and every docs patch handed over
before it. What changed: the 09:00 production read of 2026-12-20 replaced the 1290 anchor - production's numeric
high-water is 1405, which is also the tree's top, so the line is 0 rather than 57 (see THE LINE); section 4b
gained the registry answer for 749 (the row kept no statement text, so no strict verify can compare it and
VERIFY_EXCEPTIONS.txt takes no entry); the collision total is now printed once, as 15 in three parts (section 5);
and the parity line is re-anchored to 1405 instead of 1291.

Version v238. Cut 2026-12-20 02:49 EET by the keeper. Supersedes v237 and every docs patch handed over
before it. What changed: a new section 4b records the one applied file edited in place under R17 (749,
2026-12-19); 1407 was pushed by the pharmacy lane and moved from section 3b to section 2; and the tree moved
to the head named below with no migration file in the diff, so section 1 is unchanged. Supersedes v235, v234 and every docs
patch handed over tonight: this file is the replacement, not a delta to stack. Three rulings moved into it -
1344 stays with the money chain, 1369 is unblocked, and 1408 is issued to the money chain lane.
What changed in v236: 1408 is issued to the money chain lane for the fulfillment-change guard, held as a patch,
and 1409 and up are held clear (section 5c).

What changed in v235: 1344 keeps the money chain and 1369 is unblocked, both ruled at 21:57 (section 5d).

What changed in v234: main ruled the four open collision decisions at 21:52 (section 5d). 1346 goes to the
money chain and the selling-units drop retires, because production dropped that check in 1403 and he verified
it with two rolled-back probes; 1016, 1120 and 1347 stand as the tie rule landed them; 1314 and 1354 stay with
master's file.

What changed in v233: 1016 joins the collision list (v231 and v232 both missed it - the scan paired the wrong file
with a ref, and the rewritten checker found it on its first run); 1406 is pushed as #2007 and moves to the
claim table; 1407 is allocated to the pharmacy lane after the double-booking main found at 21:46; and the
ledger now carries a section for numbers issued but not yet on any ref, which is the class that collided.

Read back from origin/master `edbe6565fbd6060266f06deb6f54a908a75a0393` (2026-12-20 10:28, after a fetch) and every pushed ref. The previous base was `6cc62cf3a99c0d3b8b0082f05801e121c9602678`; no migration file differs between the two.
A number is allocated by a person, not by an absence in the tree - and not by an absence from the refs either:
a patch sitting in a lane's /downloads is invisible to every scan of this repository. See section 3b.

## THE LINE, ON ONE LINE

**0 migrations in the tree above production's high-water of 1405, measured 2026-12-20 09:41 EET.**

Both halves, with their sources. The 1405 is read from production's own registry in the 09:00 session (config-h
lease, 720 rows, `max(substring(version::text from '^[0-9]+')::bigint)`, never `max(version)`; 851 is still
absent). The 0 is exact against origin/master edbe6565f: the tree's highest number is 1405 and production carries
it. This replaces the 57-above-1290 line measured on 2026-12-11, which was eight days stale and wrong in the
direction that flattered the gap.

The consequence belongs on this line rather than in a footnote. **181 of the 184 pushed-ref claims in the table
below are numbers at or below 1405**, and `tool/apply_migration.py` refuses a file at or below the registry
high-water (its header, and the guard that raises "refused: version % is at or below the registry high-water").
A branch holding one of those numbers cannot apply to production as numbered: it renumbers above 1405 or it
never runs there. Only 1406, 1407 and 1408 sit above the mark today.

## Parity, second half

**184** numbers at or above 1002 exist only on pushed refs and never on master. **3** of them are above
production's high-water of 1405 - 1406, 1407, 1408 - and the remaining **181** are at or below it, which is the
consequence stated under THE LINE. v238 printed 41 as the count at or above 1291; 1291 is no longer the anchor,
and that figure is kept here only as history.
Pushed branches are the closest thing to PR heads a clone can see. A PR whose branch was deleted, or never
pushed, is invisible here. So is a patch in a lane's /downloads.

## 1. LANDED on master (108 numbers at or above 1002)

| # | file on origin/master | state |
|---|---|---|
| 1014 | 1014_admin_clear_merchant_delivery_policy_fields.sql | LANDED |
| 1022 | 1022_admin_payout_owner_only.sql | LANDED |
| 1023 | 1023_admin_payout_caps.sql | LANDED |
| 1035 | 1035_admin_set_merchant_status.sql | LANDED |
| 1057 | 1057_merchant_receipts.sql | LANDED |
| 1115 | 1115_cashier_sync_push_shift_resolution.sql | LANDED |
| 1150 | 1150_anon_grant_tightening.sql | LANDED |
| 1160 | 1160_locked_wallet_can_still_sell.sql | LANDED |
| 1161 | 1161_pull_tombstone_strictly_after_cursor.sql | LANDED |
| 1166 | 1166_wallet_credit_requires_reference.sql | LANDED |
| 1168 | 1168_coupon_remittance_bases.sql | LANDED |
| 1169 | 1169_coupon_funder_frozen.sql | LANDED |
| 1171 | 1171_money_refusals_stop_reporting_success.sql | LANDED |
| 1174 | 1174_cash_settlement_admin_and_dispute.sql | LANDED |
| 1175 | 1175_captain_accept_gate.sql | LANDED |
| 1190 | 1190_cashier_refusal_clearing.sql | LANDED |
| 1207 | 1207_pharmacy_merchant_type.sql | LANDED |
| 1208 | 1208_deliveries_view_party_mask.sql | LANDED |
| 1227 | 1227_two_insurance_switches.sql | LANDED |
| 1228 | 1228_settle_credits_the_customer.sql | LANDED |
| 1230 | 1230_verification_reversal_reason.sql | LANDED |
| 1234 | 1234_order_refund_invariant.sql | LANDED |
| 1235 | 1235_merchant_insurance_refusals_report_failure.sql | LANDED |
| 1236 | 1236_references_trigger_client_surface.sql | LANDED |
| 1237 | 1237_obligation_reminder_sweep_scheduled.sql | LANDED |
| 1239 | 1239_pos_stock_batches.sql | LANDED |
| 1240 | 1240_pos_stock_wrappers_and_board.sql | LANDED |
| 1241 | 1241_pos_stock_drop_second_writer.sql | LANDED |
| 1242 | 1242_pos_stock_exact_kinds.sql | LANDED |
| 1243 | 1243_pos_stock_availability_expiry_and_scope.sql | LANDED |
| 1244 | 1244_pos_stock_drop_product_inventory.sql | LANDED |
| 1245 | 1245_pos_void_core_stock_and_deferred.sql | LANDED |
| 1246 | 1246_pos_void_restore_ledger.sql | LANDED |
| 1247 | 1247_pos_stock_ledger_ownership.sql | LANDED |
| 1248 | 1248_pos_stock_consume_named_batch.sql | LANDED |
| 1249 | 1249_pos_stock_unbatched_sale.sql | LANDED |
| 1250 | 1250_pos_stock_records_incomplete_refusal.sql | LANDED |
| 1251 | 1251_pos_stock_till_records_incomplete.sql | LANDED |
| 1252 | 1252_pos_sync_payment_sum.sql | LANDED |
| 1256 | 1256_qr_shortfall_insurance_closed.sql | LANDED |
| 1258 | 1258_cancel_remainder_claimable.sql | LANDED |
| 1260 | 1260_backup_roles_sequence_select.sql | LANDED |
| 1264 | 1264_pos_catalog_unit_and_sku_and_widened_pull.sql | LANDED |
| 1265 | 1265_wallet_topup_execute_revoke.sql | LANDED |
| 1266 | 1266_create_topup_request_rejects_nan_and_infinity.sql | LANDED |
| 1273 | 1273_rls_admin_branch_gate_and_settlement_scope.sql | LANDED |
| 1285 | 1285_compensations_bucket_map_platform_coupon.sql | LANDED |
| 1286 | 1286_carried_shortfall_not_payable_by_code.sql | LANDED |
| 1287 | 1287_references_trigger_per_schema.sql | LANDED |
| 1289 | 1289_obligation_closure_attribution.sql | LANDED |
| 1290 | 1290_my_merchant_profile_active_shop.sql | LANDED |
| 1293 | 1293_cashier_plan_prices_6_and_12_months_840.sql | LANDED |
| 1294 | 1294_table_default_acl_guard.sql | LANDED |
| 1296 | 1296_sequence_client_privilege_scope.sql | LANDED |
| 1304 | 1304_revoke_dead_admin_rpcs.sql | LANDED |
| 1311 | 1311_admin_upsert_product_keeps_stock.sql | LANDED |
| 1314 | 1314_revoke_driver_application_documents_ready.sql | LANDED |
| 1317 | 1317_captain_id_only_documents.sql | LANDED |
| 1320 | 1320_money_funnels_reject_nan.sql | LANDED |
| 1324 | 1324_queue_cannot_settle_a_carry.sql | LANDED |
| 1328 | 1328_waive_cannot_write_off_a_carry.sql | LANDED |
| 1338 | 1338_arrival_penalty_and_door_refusal.sql | LANDED |
| 1339 | 1339_merchant_penalty_collection_and_refusal_earning_type.sql | LANDED |
| 1343 | 1343_anon_admin_users_and_obligations_shut.sql | LANDED |
| 1352 | 1352_commission_single_source.sql | LANDED |
| 1353 | 1353_insurance_fail_closed_and_owner_only_grants.sql | LANDED |
| 1354 | 1354_grace_starts_at_zero.sql | LANDED |
| 1355 | 1355_pharmacy_license_gate.sql | LANDED |
| 1356 | 1356_pharmacy_license_admin_list.sql | LANDED |
| 1361 | 1361_notification_audience_role_map.sql | LANDED |
| 1363 | 1363_cashier_sync_push_rejects_negative_lines.sql | LANDED |
| 1364 | 1364_auth_methods_default_to_false.sql | LANDED |
| 1365 | 1365_storefront_views_agree_on_hidden.sql | LANDED |
| 1366 | 1366_pharmacy_license_gaps.sql | LANDED |
| 1367 | 1367_referral_rpcs_revoke_authenticated.sql | LANDED |
| 1372 | 1372_tip_recording_server_closure.sql | LANDED |
| 1374 | 1374_create_order_merchant_location_refusal.sql | LANDED |
| 1375 | 1375_cashier_order_status_authority.sql | LANDED |
| 1376 | 1376_invoker_plpgsql_search_path.sql | LANDED |
| 1377 | 1377_order_payment_methods_switch.sql | LANDED |
| 1378 | 1378_order_payment_methods_owner_only.sql | LANDED |
| 1379 | 1379_merchant_app_pickup_scan.sql | LANDED |
| 1380 | 1380_create_topup_request_customer_gate.sql | LANDED |
| 1381 | 1381_shop_types_alignment.sql | LANDED |
| 1382 | 1382_pharmacy_license_remaining_deltas.sql | LANDED |
| 1383 | 1383_platform_delivery_fee_single_source.sql | LANDED |
| 1384 | 1384_merchant_penalty_ack_timeout_escalation.sql | LANDED |
| 1385 | 1385_cashier_keys_default_qualified.sql | LANDED |
| 1386 | 1386_captain_fee_server_flags.sql | LANDED |
| 1387 | 1387_shop_types_registry.sql | LANDED |
| 1388 | 1388_carried_shortfall_and_closure_attribution.sql | LANDED |
| 1389 | 1389_create_topup_request_rejects_nan_and_infinity.sql | LANDED |
| 1390 | 1390_wallet_accounting.sql | LANDED |
| 1391 | 1391_cashier_refusal_clearing.sql | LANDED |
| 1392 | 1392_references_trigger_client_surface.sql | LANDED |
| 1393 | 1393_delivery_recipient_contact_gate.sql | LANDED |
| 1394 | 1394_approve_topup_request_customer_gate.sql | LANDED |
| 1395 | 1395_handoff_followup_recut.sql | LANDED |
| 1396 | 1396_medicine_brand_terms_server_mirror.sql | LANDED |
| 1397 | 1397_null_comparison_guard.sql | LANDED |
| 1398 | 1398_refusal_debt_and_reversal.sql | LANDED |
| 1399 | 1399_pay_my_delivery_debt.sql | LANDED |
| 1400 | 1400_refusal_collection_required_and_fee_held.sql | LANDED |
| 1401 | 1401_order_refund_credited_counts_remainders.sql | LANDED |
| 1402 | 1402_drop_product_selling_units_product_kind_unique.sql | LANDED |
| 1403 | 1403_drop_product_selling_units_narrow_kind_check.sql | LANDED |
| 1404 | 1404_merchant_penalty_appeal_and_waiver.sql | LANDED |
| 1405 | 1405_lock_order_obligation_before_queue.sql | LANDED |

## 2. CLAIMED on pushed refs, not on master (184 numbers)

The resolution column is section 5's outcome. "claim stands" means no other ref claims that number.

| # | file(s) | ref(s) | resolution |
|---|---|---|---|
| 1002 | 1002_pos_numeric_and_pull_widening.sql<br>1002_region_scoped_admin_everywhere.sql | mig/1002-region-scoped-admin<br>pos/1002-scratch | HOLDS - 1002_region_scoped_admin_everywhere.sql |
| 1003 | 1003_cash_settlement.sql | fix/1003-cash-settlement | claim stands |
| 1004 | 1004_admin_upsert_product_nullable_stock.sql | 1004/nullable-stock-on-master<br>1004/nullable-stock-on-stack-tip<br>feat/admin-upsert-product-nullable-stock<br>merchant/1004-nullable-stock-preflight | claim stands |
| 1005 | 1005_platform_obligation_cannot_be_rejected.sql | fix/1005-platform-obligation-no-reject<br>wallet/1005-platform-obligation-cannot-be-rejected | claim stands |
| 1006 | 1006_insurance_ledger_payment_state.sql | wallet/1006-insurance-ledger-payment-state | claim stands |
| 1007 | 1007_ops_scope_region_single_root.sql | sec/1007-ops-scope-single-root<br>sec/1081-regions-single-root | claim stands |
| 1012 | 1012_checkout_expected_total.sql | fix/checkout-expected-total | claim stands |
| 1013 | 1013_payout_debit_on_paid.sql | wallet/1013-payout-debit-on-paid | claim stands |
| 1015 | 1015_zero_value_return_records_the_goods.sql | pos/1015-zero-value-return | claim stands |
| 1016 | 1016_user_region_write_path.sql<br>1016_wallet_checkout_rollout_flag.sql | fix/wallet-checkout-rollout-flag<br>fix/wallet-flag-clean-base | HOLDS - 1016_user_region_write_path.sql |
| 1017 | 1017_admin_set_merchant_status.sql | mig/1017-admin-set-merchant-status | claim stands |
| 1019 | 1019_user_region_write_path.sql | fix/1019-user-region-write-path | claim stands |
| 1020 | 1020_pos_replay_before_eligibility.sql | pos/1020-replay-before-eligibility | claim stands |
| 1024 | 1024_refund_cap_is_what_is_left_of_the_invoice.sql | fix/1024-refund-cap-is-what-is-left<br>fix/1036-insurance-debit-gating | claim stands |
| 1025 | 1025_referral_revocation.sql | feat/admin-scope-header<br>feat/referral-revocation | claim stands |
| 1026 | 1026_commission_adjustment_settlement_link.sql | fix/1026-commission-adjustment-link | claim stands |
| 1027 | 1027_commission_settlement_foreign_key.sql | fix/1027-commission-settlement-fk | claim stands |
| 1028 | 1028_settlement_cannot_be_deleted.sql | fix/1028-settlement-cannot-be-deleted | claim stands |
| 1029 | 1029_payout_currency_grouping.sql | fix/payout-currency-grouping | claim stands |
| 1030 | 1030_merchant_ledger_append_only.sql | fix/1030-merchant-ledger-append-only | claim stands |
| 1031 | 1031_commission_buckets_partition.sql | fix/1031-commission-buckets-partition | claim stands |
| 1032 | 1032_merchant_amount_two_decimals.sql | fix/1032-merchant-amount-two-decimals | claim stands |
| 1033 | 1033_sync_push_foreign_product_guard.sql | mig/1033-sync-push-foreign-product | claim stands |
| 1034 | 1034_drop_product_inventory_trigger.sql<br>1034_product_inventory_no_invented_stock.sql | db/1034-inventory-no-invented-stock<br>db/1034-product-inventory<br>migration/1034-product-inventory-no-invented-stock | HOLDS - 1034_product_inventory_no_invented_stock.sql |
| 1036 | 1036_insurance_debit_is_gated_by_its_own_ledger_row.sql | fix/1036-insurance-debit-gating | claim stands |
| 1037 | 1037_pos_shift_close_override.sql | cashier/1037-daily-close-override | claim stands |
| 1038 | 1038_rollback_records.sql | feat/rollback-records | claim stands |
| 1039 | 1039_pos_return_commission_credit_when_settled.sql | fix/pos-return-commission-credit | claim stands |
| 1040 | 1040_admin_default_permissions_by_level.sql | migration/1040-default-permissions-by-level<br>migration/1040-permissions-by-level-only | claim stands |
| 1041 | 1041_pos_return_debt_relief_is_the_customers.sql | fix/pos-return-commission-credit | claim stands |
| 1045 | 1045_wallet_funded_compensations.sql | wallet/1045-funded-compensations | claim stands |
| 1046 | 1046_finalize_driver_earnings_boundary.sql | fix/1046-finalize-driver-earnings-boundary<br>fix/1048-withdrawal-caps | claim stands |
| 1047 | 1047_insurance_acceptances_policy.sql | merchant/1047-insurance-acceptances-policy | claim stands |
| 1048 | 1048_withdrawal_caps.sql | fix/1048-withdrawal-caps<br>fix/1048-withdrawal-caps-v2 | claim stands |
| 1049 | 1049_anon_grants_on_public_tables.sql | sec/1049-anon-grants | claim stands |
| 1050 | 1050_scope_unresolved_token.sql | sec/1050-scope-token | claim stands |
| 1051 | 1051_revoke_client_cash_payout.sql | fix/1015-revoke-client-cash-payout | claim stands |
| 1052 | 1052_commission_topup_two_decimals.sql | fix/1052-commission-topup-two-decimals | claim stands |
| 1053 | 1053_pos_void_core_stock_and_deferred.sql | feat/pos-stock-batches<br>mig/990-pos-void-core-stock-and-deferred | claim stands |
| 1054 | 1054_pos_void_restore_ledger.sql | feat/pos-stock-batches | claim stands |
| 1055 | 1055_payout_debit_on_paid.sql | lane/1080-payout-fixture<br>lane/payout-cap-on-row<br>mig/1013-payout-debit | claim stands |
| 1056 | 1056_pos_stock_ledger_ownership.sql | feat/pos-stock-batches | claim stands |
| 1058 | 1058_exec_grant_and_write_gates.sql | chore/renumber-never-landed | claim stands |
| 1059 | 1059_admin_default_permissions_by_level_restore.sql | chore/renumber-never-landed | claim stands |
| 1060 | 1060_admin_multi_role_and_denials.sql | chore/renumber-never-landed | claim stands |
| 1061 | 1061_admin_appointment_hierarchy.sql | chore/renumber-never-landed | claim stands |
| 1062 | 1062_captain_onboarding_trust.sql | chore/renumber-never-landed | claim stands |
| 1063 | 1063_captain_expiry_and_holds.sql | chore/renumber-never-landed | claim stands |
| 1064 | 1064_incremental_pull.sql | chore/renumber-never-landed | claim stands |
| 1065 | 1065_pos_customer_balances.sql | chore/renumber-never-landed | claim stands |
| 1066 | 1066_wallet_accounting.sql | chore/renumber-never-landed | claim stands |
| 1067 | 1067_direct_payments_day_totals.sql | chore/renumber-never-landed | claim stands |
| 1068 | 1068_invite_code_referral.sql | chore/renumber-never-landed | claim stands |
| 1069 | 1069_referral_free_delivery_week_unique.sql | chore/renumber-never-landed | claim stands |
| 1070 | 1070_driver_block_reason.sql | chore/renumber-never-landed | claim stands |
| 1071 | 1071_cashier_create_shop.sql | chore/renumber-never-landed | claim stands |
| 1072 | 1072_insurance_owner_adjust.sql | chore/renumber-never-landed | claim stands |
| 1073 | 1073_delivery_recipient_contact.sql | chore/renumber-never-landed | claim stands |
| 1074 | 1074_products_category_from_merchant_type.sql | chore/renumber-never-landed | claim stands |
| 1075 | 1075_captain_open_obligations.sql | chore/renumber-never-landed | claim stands |
| 1080 | 1080_pos_sync_refuses_non_positive_lines.sql | pos/1069-lock-key-match | claim stands |
| 1081 | 1081_regions_single_root.sql | sec/1081-regions-single-root | claim stands |
| 1082 | 1082_cashier_create_shop_type_list_from_constraint.sql | cashier/1082-shop-type-list | claim stands |
| 1083 | 1083_cashier_enrol_device_for_unclaimed_shop.sql | cashier/1083-pending-device-credential | claim stands |
| 1084 | 1084_cashier_claim_local_shop.sql | cashier/1083-pending-device-credential | claim stands |
| 1088 | 1088_obligation_cash_base.sql | w886-obligation-cash-base | claim stands |
| 1092 | 1092_delivery_recipient_contact_restore.sql | db/1092-1093-carriers-v2<br>db/1092-delivery-recipient-contact-carrier | claim stands |
| 1093 | 1093_admin_default_permissions_by_level_restore.sql | db/1092-1093-carriers-v2 | claim stands |
| 1094 | 1094_public_table_select_revokes.sql | renumber/1093-select-revokes<br>renumber/1094-select-revokes | claim stands |
| 1095 | 1095_platform_settings_write_guard.sql | renumber/1094-platform-settings-guard | claim stands |
| 1096 | 1096_coupon_remittance_bases.sql | fix/1096-coupon-remittance-bases | claim stands |
| 1097 | 1097_captain_withdrawal_financial_admin.sql | fix/1097-captain-withdrawal-financial-admin | claim stands |
| 1098 | 1098_drivers_user_id_not_null.sql | fix/1098-drivers-user-id-not-null | claim stands |
| 1116 | 1116_admin_scope_guard.sql<br>1116_refusal_compensation.sql | lane/1116-refusal-compensation<br>sec/1034-admin-scope-guard | HOLDS - 1116_refusal_compensation.sql |
| 1119 | 1119_refusal_goods_return_and_redelivery.sql | lane/1119-goods-return | claim stands |
| 1120 | 1120_cancel_refund_obligation.sql<br>1120_pos_sync_payment_sum.sql | lane/1120-cancel-obligation<br>mutation/1120-weight-cases | HOLDS - 1120_pos_sync_payment_sum.sql |
| 1121 | 1121_insurance_payout_settles_obligation.sql | lane/1121-insurance-payout | claim stands |
| 1122 | 1122_handoff_deadlock_complaint_and_followup.sql | app-half-1122<br>feat/handoff-deadlock-1122<br>fix/handoff-followup-cron-schedule | claim stands |
| 1123 | 1123_pos_replay_before_eligibility.sql | mig/1123-pos-replay-before-eligibility | claim stands |
| 1124 | 1124_no_customer_return_after_handoff.sql | fix/1124-no-return-after-handoff | claim stands |
| 1127 | 1127_cancel_refund_obligation.sql | lane/1127-cancel-obligation | claim stands |
| 1128 | 1128_referral_waiver_captain_pay.sql | fix/979-referral-waiver-captain-pay | claim stands |
| 1129 | 1129_cashier_sync_debt_instrument.sql | cashier/1129-debt-instrument-recut | claim stands |
| 1131 | 1131_pos_stock_batches.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1132 | 1132_pos_stock_wrappers_and_board.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1133 | 1133_pos_stock_drop_second_writer.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1134 | 1134_pos_stock_exact_kinds.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1135 | 1135_pos_stock_availability_expiry_and_scope.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1136 | 1136_pos_stock_drop_product_inventory.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1137 | 1137_pos_void_core_stock_and_deferred.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1138 | 1138_pos_void_restore_ledger.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1139 | 1139_pos_stock_ledger_ownership.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1141 | 1141_cashier_pharmacy_merchant_type.sql | cashier/pharmacy-server-half | claim stands |
| 1142 | 1142_cashier_weight_stock_grams.sql | cashier/stock-grams | claim stands |
| 1151 | 1151_pos_sync_refuses_non_positive_lines.sql | pos/837-non-positive-lines | claim stands |
| 1154 | 1154_member_scope_guard.sql | sec/1035-member-scope-guard | claim stands |
| 1159 | 1159_refusal_debt_and_reversal.sql | w912-refusal-debt-and-reversal | claim stands |
| 1162 | 1162_pay_my_delivery_debt.sql | w912-refusal-debt-and-reversal | claim stands |
| 1163 | 1163_refusal_compensation.sql | w912-refusal-debt-and-reversal | claim stands |
| 1172 | 1172_merchant_refund_refusal_reports_failure.sql | fix/1172-merchant-refund-refusal | claim stands |
| 1173 | 1173_merchant_receipts_waived_is_not_held.sql | fix/1173-merchant-receipts-waived | claim stands |
| 1176 | 1176_cashier_refusal_clearing.sql<br>1176_pos_stock_consume_named_batch.sql | rules/section-0-thirteen-rows<br>scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1177 | 1177_pos_stock_unbatched_sale.sql | scratch/red-1131-grants-in-place<br>scratch/red-1140-via-1179 | claim stands |
| 1179 | 1179_pos_stock_dead_raise_scratch.sql | scratch/red-1140-via-1179 | claim stands |
| 1181 | 1181_verification_reversal_reason.sql | admin/1233-admin-payout-usage | claim stands |
| 1206 | 1206_public_references_grants_revoked.sql | fix/1206-public-references-revoked | claim stands |
| 1211 | 1211_pos_stock_batches.sql | lane/1131-1139-pos-stock | claim stands |
| 1212 | 1212_pos_stock_wrappers_and_board.sql | lane/1131-1139-pos-stock | claim stands |
| 1213 | 1213_pos_stock_drop_second_writer.sql | lane/1131-1139-pos-stock | claim stands |
| 1214 | 1214_pos_stock_exact_kinds.sql | lane/1131-1139-pos-stock | claim stands |
| 1215 | 1215_pos_stock_availability_expiry_and_scope.sql | lane/1131-1139-pos-stock | claim stands |
| 1216 | 1216_pos_stock_drop_product_inventory.sql | lane/1131-1139-pos-stock | claim stands |
| 1217 | 1217_pos_void_core_stock_and_deferred.sql | lane/1131-1139-pos-stock | claim stands |
| 1218 | 1218_pos_void_restore_ledger.sql | lane/1131-1139-pos-stock | claim stands |
| 1219 | 1219_pos_stock_ledger_ownership.sql | lane/1131-1139-pos-stock | claim stands |
| 1220 | 1220_pos_stock_consume_named_batch.sql | lane/1131-1139-pos-stock | claim stands |
| 1221 | 1221_pos_stock_unbatched_sale.sql | lane/1131-1139-pos-stock | claim stands |
| 1222 | 1222_pos_stock_records_incomplete_refusal.sql | lane/1131-1139-pos-stock | claim stands |
| 1223 | 1223_pos_stock_till_records_incomplete.sql | lane/1131-1139-pos-stock | claim stands |
| 1226 | 1226_pos_sync_payment_sum.sql | cashier/1120-payment-sum | claim stands |
| 1233 | 1233_admin_payout_usage.sql | admin/1233-admin-payout-usage | claim stands |
| 1257 | 1257_money_table_client_doors_shut.sql | fix/1257-money-table-doors | claim stands |
| 1259 | 1259_cashier_keys_default_qualified.sql | ci/1259-cashier-keys-default | claim stands |
| 1261 | 1261_anon_admin_users_driver_obligations_shut.sql | ci/1261-anon-revoke | claim stands |
| 1262 | 1262_insurance_zero_hold_release.sql | lane/1262-insurance-zero-hold-release | claim stands |
| 1263 | 1263_default_acl_client_writes_postcheck.sql | ci/1263-default-acl-postcheck | claim stands |
| 1267 | 1267_remittance_scan_lock_order.sql | wlock-remittance-scan-lock-order | claim stands |
| 1268 | 1268_checkout_expected_total.sql | fix/1054-checkout-expected-total | claim stands |
| 1269 | 1269_r2_image_gate_cdn_origin.sql | feature/r2-public-images<br>feature/r2-public-images-rebased | claim stands |
| 1270 | 1270_default_privileges_stop_granting_client_writes.sql | ci/1270-default-privileges | claim stands |
| 1271 | 1271_insurance_switch_missing_row.sql | fix/1267-insurance-switch-missing-row | claim stands |
| 1272 | 1272_obligation_cause_and_refund_outcome.sql | fix/1272-obligation-cause | claim stands |
| 1274 | 1274_arrival_penalty_and_door_refusal.sql | cashier/returns-window-till<br>fix/1274-arrival-penalty-and-door-refusal | claim stands |
| 1275 | 1275_admin_upsert_product_nullable_stock.sql<br>1275_merchant_penalty_collection_and_refusal_earning_type.sql | cashier/returns-window-till<br>feature/admin-upsert-nullable-stock-1275 | HOLDS - 1275_admin_upsert_product_nullable_stock.sql |
| 1276 | 1276_default_acl_anon_write_assert.sql | fix/1276-default-acl-assert | claim stands |
| 1277 | 1277_drop_msr_4arg_wrapper.sql | fix/1277-drop-msr-4arg-wrapper | claim stands |
| 1278 | 1278_pos_stock_admin_region_scope.sql | fix/1278-pos-stock-admin-region-scope<br>fix/1279-pos-stock-remaining-admin-doors<br>fix/1281-pos-customer-set-active<br>fix/1282-customer-inactive-sale-refusal | claim stands |
| 1279 | 1279_pos_stock_remaining_admin_doors.sql | fix/1279-pos-stock-remaining-admin-doors<br>fix/1281-pos-customer-set-active<br>fix/1282-customer-inactive-sale-refusal | claim stands |
| 1280 | 1280_refusal_reason_code_and_merchant_charge.sql | check/substitution-patches-carried | claim stands |
| 1281 | 1281_pos_customer_set_active.sql | fix/1281-pos-customer-set-active<br>fix/1282-customer-inactive-sale-refusal | claim stands |
| 1283 | 1283_pos_purge_clears_pos_sale_commissions.sql | fix/1283-pos-purge-clears-pos-sale-commissions | claim stands |
| 1284 | 1284_references_trigger_per_schema.sql | fix/1284-references-trigger-per-schema | claim stands |
| 1288 | 1288_retire_delivery_commission_pct.sql | fix/1288-retire-delivery-commission-pct | claim stands |
| 1291 | 1291_compensations_bucket_map_platform_coupon.sql | fix/1291-compensations-bucket-map-rerunnable | claim stands |
| 1292 | 1292_refusal_reason_code_and_merchant_charge.sql | fix/1280-refusal-reason-code | claim stands |
| 1295 | 1295_revoke_applier_client_table_defaults.sql | db/1295-revoke-applier-client-table-defaults | claim stands |
| 1297 | 1297_revoke_privileged_user_columns_from_authenticated.sql | security/1297-revoke-privileged-user-columns | claim stands |
| 1298 | 1298_product_selling_units_one_default_per_product.sql | db/1298-one-default-per-product | claim stands |
| 1299 | 1299_drop_product_selling_units_product_id_unit_kind_key.sql | db/1299-drop-psu-product-id-unit-kind-key | claim stands |
| 1300 | 1300_insurance_switch_off_moves_no_money_in.sql | fix/1300-insurance-switch-off | claim stands |
| 1301 | 1301_topup_amounts_must_be_numbers.sql | fix/1301-topup-amounts-must-be-numbers | claim stands |
| 1302 | 1302_admin_tables_owner_only_writes.sql | security/1302-admin-tables-owner-only-writes | claim stands |
| 1303 | 1303_admin_region_scope_and_promotion.sql | proof/1303f-forward-rollback<br>security/1303-admin-region-scope-and-promotion<br>security/1303h-strip-helper-and-control | claim stands |
| 1305 | 1305_appointment_gate_stops_auditing.sql | security/1305-appointment-gate-audit | claim stands |
| 1306 | 1306_drop_product_selling_units_unit_kind_check.sql | db/1306-drop-narrow-unit-kind-check | claim stands |
| 1308 | 1308_applied_below_high_water_record.sql | keeper/applier-gap-fill-1308 | claim stands |
| 1309 | 1309_sequence_update_default_revoke.sql | keeper/applier-gap-fill-1308 | claim stands |
| 1310 | 1310_merchant_inventory_page.sql | feat/merchant-stock-search | claim stands |
| 1312 | 1312_admin_promote_named_arguments.sql | security/1303-admin-region-scope-and-promotion | claim stands |
| 1313 | 1313_public_default_acl_client_writes.sql | keeper/applier-gap-fill-1308 | claim stands |
| 1315 | 1315_money_rpcs_reject_nan_and_infinity.sql | security/1315-money-rpcs-reject-nan | claim stands |
| 1316 | 1316_carried_shortfall_not_payable_by_handoff.sql | fix/1316-carried-shortfall-not-payable-by-handoff<br>mutant/1316-guard-never-fires | claim stands |
| 1321 | 1321_driver_code_refuses_carried_shortfall.sql | fix/1321-driver-code-refuses-carried-shortfall | claim stands |
| 1325 | 1325_dispute_cannot_write_off_a_carry.sql | fix/1325-dispute-cannot-write-off-a-carry<br>fix/reopen-records-only-a-closure | claim stands |
| 1332 | 1332_reopen_records_only_a_closure.sql | fix/1325-dispute-cannot-write-off-a-carry<br>fix/reopen-records-only-a-closure | claim stands |
| 1333 | 1333_lock_order_obligation_before_queue.sql | fix/1333-race-harness-identifies-loser<br>lane/1333-lock-order-obligation-before-queue | claim stands |
| 1340 | 1340_merchant_inventory_page.sql | lane/1340-merchant-inventory-page<br>merchant/1340-inventory-page | claim stands |
| 1342 | 1342_insurance_guard_zero_rows.sql | fix/1342-insurance-guard-zero-rows | claim stands |
| 1344 | 1344_null_comparison_guard.sql<br>1344_refusal_debt_and_reversal.sql | fix/null-comparison-guard<br>lane/1344-refusal-reason-model<br>lane/1345-pay-delivery-debt-recut<br>money/1351-chain-proof<br>money/1351-chain-proof-r2<br>money/1370-refund-credited-remainder | HOLDS - 1344_refusal_debt_and_reversal.sql |
| 1345 | 1345_carried_shortfall_and_closure_attribution.sql<br>1345_pay_my_delivery_debt.sql | fix/money-path-carriers<br>lane/1344-refusal-reason-model<br>lane/1345-pay-delivery-debt-recut<br>money/1351-chain-proof-r2<br>money/1370-refund-credited-remainder | HOLDS - 1345_carried_shortfall_and_closure_attribution.sql |
| 1346 | 1346_create_topup_request_rejects_nan_and_infinity.sql<br>1346_selling_units_leftover_unit_kind_check_drop.sql | db/1346-selling-units-check-drop<br>fix/money-path-carriers | HOLDS - 1346_create_topup_request_rejects_nan_and_infinity.sql |
| 1347 | 1347_confirm_handoff_lock_order_and_carried_shortfall.sql<br>1347_wallet_accounting.sql | fix/money-path-carriers<br>lane/1347-carry-mutant-proof<br>lane/1347-confirm-handoff-lock-order | HOLDS - 1347_wallet_accounting.sql |
| 1348 | 1348_references_trigger_client_surface.sql | fix/money-path-carriers | claim stands |
| 1349 | 1349_cashier_refusal_clearing.sql | fix/money-path-carriers | claim stands |
| 1350 | 1350_merchant_penalty_appeal_and_waiver.sql | lane/1350-merchant-penalty-appeal | claim stands |
| 1351 | 1351_refusal_collection_required_and_fee_held.sql | lane/1345-pay-delivery-debt-recut<br>money/1351-chain-proof<br>money/1351-chain-proof-r2<br>money/1370-refund-credited-remainder | claim stands |
| 1357 | 1357_users_guard_client_branch_without_subject.sql | security/1357-users-role-guard | claim stands |
| 1360 | 1360_work_request_why_text.sql | ui/area-admin-fourth-option<br>ui/area-admin-fourth-option-v2 | claim stands |
| 1362 | 1362_new_product_starts_untracked.sql | 1362-new-product-untracked | claim stands |
| 1369 | 1369_label_ar_normalise_dedupe_constrain.sql | fix/1369-label-ar-normalise | claim stands |
| 1370 | 1370_order_refund_credited_counts_remainders.sql | lane/1345-pay-delivery-debt-recut<br>money/1351-chain-proof-r2<br>money/1370-refund-credited-remainder | claim stands |
| 1406 | 1406_revoke_anon_execute_on_request_whatsapp_otp.sql | security/revoke-anon-whatsapp-otp | HOLDS - pushed as #2007, keeper revoke |
| 1407 | 1407_pharmacies_public_directory.sql | db/pharmacies-public-directory | HOLDS - pushed on db/pharmacies-public-directory, pharmacy lane |
| 1408 | 1408_fulfillment_change_cannot_strand_a_basket.sql | db/fulfillment-change-guard | claim stands |

## 3. ALLOCATED, no file on any ref (1)

| # | lane | allocated | subject |
|---|---|---|---|
| 1371 | money lane | 2026-12-11 14:09 | `captain_confirm_remittance_qr` zero-settlement fix. No file on any pushed ref. |

## 3b. ISSUED, NOT ON ANY REF - the held patches (read from main, not from the tree)

This is the class that collided on 2026-12-19. A lane can hold a number and a written patch in its own
/downloads without pushing: no ref carries it, no scan of this repository can see it, and the number is
allocated all the same. **Before every allocation the keeper reads this list back from main. It is not
derivable from the tree, and this section is the record that it was asked for.**

| # | lane | allocated | subject | state |
|---|---|---|---|---|

**1408 graduated at 2026-12-19 22:12** - the money chain lane pushed
`1408_fulfillment_change_cannot_strand_a_basket.sql` on `db/fulfillment-change-guard` - and **1369 graduated at
2026-12-20 00:52**, pushed on `fix/1369-label-ar-normalise`. Both are claims in section 2 now; the numbers did
not change.

**1407 graduated out of this section at 2026-12-19 22:00.** The pharmacy lane pushed it:
`1407_pharmacies_public_directory.sql` now sits on `db/pharmacies-public-directory`, so it is a claim in
section 2 rather than a held patch. The row moved; nothing about the number changed.

The window that produced the collision, stated plainly because it will produce another one: 1406 was issued
to the keeper at 21:30 and its patch sat in /downloads until the write path pushed it as #2007 around 21:40.
For those ten minutes 1406 was exactly the kind of number this section exists for, and the keeper did not ask.

## 4. VACATED (3)

| # | vacated | why |
|---|---|---|
| 1341 | 2026-12-11 13:39 | released by main (13:39:12: "1341 is released - vacate the row."); its subject split into the label_ar data migration (1369) and the bundle-piece check drop (1346). No file ever existed on any ref. |
| 1368 | 2026-12-11 13:51 | vacated as a migration number: `supabase/tests/1368_shelf_qty_guard_refuses_a_privileged_writer_test.sql` already held it. The refund-helper fix moved to 1370. |
| 1176 | dd84afaa1 | vacated on master: the cashier refusal clearing migration was renamed off 1176 to 1190. The only other claims are two scratch harness refs carrying `1176_pos_stock_consume_named_batch.sql`; scratch refs hold nothing. Not available for reuse without main's word. |

## 4b. APPLIED FILES EDITED IN PLACE - named exceptions (R17)

An applied file is never edited; a delivered version is superseded, never swapped. R17 carries one closed
exception - a credential, or a personal identifier that should not be public - and this table is its record:
what was edited, when, what changed, why it was allowed, and what it leaves behind.

| file | edit | when | what it changed | why it was allowed | what it leaves behind |
|---|---|---|---|---|---|
| `supabase/migrations/749_settlement_fix.sql` | named exception, R17 | 2026-12-19, commit e010aa263 via #2005 | real WhatsApp message ids removed from comments; 13 insertions, 11 deletions, 0 non-comment lines changed; shipped behaviour unchanged | the alternative was reverting and re-emitting the bodies in a new migration, which re-publishes real message ids in a public repository | one real wamid remains in `v_r1` because it is passed to `replace()` and becomes the installed prosrc; removing it would change what 749 ships. Any body-identity pin over a 749 function must be measured on the chain build - production and the tree differ by comments, and that difference is not drift |

The registry answer for 749, read from production in the 09:00 session of 2026-12-20, and the sentence a reader
will misread: **the absence of a DIFFERS verdict is not evidence that the file matches what ran.** It is evidence
that production recorded nothing to compare against, and only one of those two facts is reassuring. The row kept
no statement text - `statements IS NULL`, zero statements, no digest and no length to compare. So `tool/apply_migration.py
--verify` has nothing to compare the file against, `verdict_for` cannot return DIFFERS for this row, and no entry
goes into `supabase/migrations/VERIFY_EXCEPTIONS.txt`: a disagreement cannot arise from a row that kept nothing.
That is a statement about the registry, not about the database. The edit did change the body the chain installs,
and no pin over a 749 function exists to see it, so the residue sentence in the table stands - anyone comparing
production's 749 bodies to the tree will see a difference that is not drift.

## 5. Collisions, resolved by main's rule of 2026-12-19 21:39

The rule, in his words: "The number goes to the branch that is still open and being worked. A branch that is
dead, superseded or abandoned renumbers above the current top or dies, and I do not care which as long as the
ledger says. Where both are live, the one closer to master keeps the number and the other renumbers."

The total, printed once so that a reader does not have to add three sections: **15 collisions**, in three
parts - **10** resolved by the rule in this section (1002, 1016, 1034, 1116, 1120, 1275, 1344, 1345, 1346, 1347),
**3** that master already holds under a different name in 5b (1286, 1314, 1354), and **2** in 5c (1406, 1407).

How each limb was measured, so the rule can be checked rather than believed: liveness and deadness by branch
name (scratch/, attic/ hold nothing) and by whether a later re-cut of the same file exists; closeness to master
by `git rev-list --count origin/master..<ref>`, taking the best ref for each file. A renumbered file takes its
new number from the keeper above 1409 when its lane asks - no number is handed out by a row in this table.

**1002** - HOLDS: `1002_region_scoped_admin_everywhere.sql` on `mig/1002-region-scoped-admin` (3 commits ahead of master).
  - RENUMBERS or dies: `1002_pos_numeric_and_pull_widening.sql` on `pos/1002-scratch` - scratch branch, holds nothing.

**1016** - HOLDS: `1016_user_region_write_path.sql` on `fix/wallet-checkout-rollout-flag` (3 commits ahead of master).
  - RENUMBERS or dies: `1016_wallet_checkout_rollout_flag.sql` on `fix/wallet-checkout-rollout-flag, fix/wallet-flag-clean-base` - 3 commits ahead.
  - **RULED BY MAIN 21:52: the tie rule stands where it landed.** He is not reopening a number on a
    coin-flip, and each of these has a file behind it on the ref it was given to.

**1034** - HOLDS: `1034_product_inventory_no_invented_stock.sql` on `db/1034-inventory-no-invented-stock, migration/1034-product-inventory-no-invented-stock` (1 commit ahead of master).
  - RENUMBERS or dies: `1034_drop_product_inventory_trigger.sql` on `db/1034-product-inventory` - 3 commits ahead.

**1116** - HOLDS: `1116_refusal_compensation.sql` on `lane/1116-refusal-compensation` (1 commit ahead of master).
  - RENUMBERS or dies: `1116_admin_scope_guard.sql` on `sec/1034-admin-scope-guard` - 8 commits ahead.

**1120** - HOLDS: `1120_pos_sync_payment_sum.sql` on `mutation/1120-weight-cases` (3 commits ahead of master).
  - RENUMBERS or dies: `1120_cancel_refund_obligation.sql` on `lane/1120-cancel-obligation` - 4 commits ahead.
  - **RULED BY MAIN 21:52: the tie rule stands where it landed.** He is not reopening a number on a
    coin-flip, and each of these has a file behind it on the ref it was given to.

**1275** - HOLDS: `1275_admin_upsert_product_nullable_stock.sql` on `feature/admin-upsert-nullable-stock-1275` (4 commits ahead of master).
  - RENUMBERS or dies: `1275_merchant_penalty_collection_and_refusal_earning_type.sql` on `cashier/returns-window-till` - 9 commits ahead.

**1344** - HOLDS: `1344_refusal_debt_and_reversal.sql` on `lane/1344-refusal-reason-model, lane/1345-pay-delivery-debt-recut, money/1351-chain-proof, money/1351-chain-proof-r2 +1 more` (8 commits ahead of master).
  - RENUMBERS or dies: `1344_null_comparison_guard.sql` on `fix/null-comparison-guard` - 4 commits ahead.
  - **FLAGGED FOR MAIN: NEAR-TIE.** the loser is within one commit of the winner, both live.
  - **RULED BY MAIN 21:57. The chain does not get split, and leaving 1344 with `fix/null-comparison-guard` would split it exactly as the other three would have. `1344_refusal_debt_and_reversal.sql` keeps 1344; `1344_null_comparison_guard.sql` renumbers above 1409 the next time it needs a number.**

**1345** - HOLDS: `1345_carried_shortfall_and_closure_attribution.sql` on `fix/money-path-carriers` (6 commits ahead of master).
  - RENUMBERS or dies: `1345_pay_my_delivery_debt.sql` on `lane/1344-refusal-reason-model, lane/1345-pay-delivery-debt-recut, money/1351-chain-proof-r2, money/1370-refund-credited-remainder` - 13 commits ahead.

**1346** - HOLDS: `1346_create_topup_request_rejects_nan_and_infinity.sql` on `fix/money-path-carriers` (6 commits ahead of master).
  - RENUMBERS or dies: `1346_selling_units_leftover_unit_kind_check_drop.sql` on `db/1346-selling-units-check-drop` - 3 commits ahead.
  - **FLAGGED FOR MAIN: NEAR-TIE.** the loser is within one commit of the winner, both live.
  - **RULED BY MAIN 21:52. The selling-units drop has no subject left: production dropped the leftover `unit_kind_check` in 1403, verified on production at 21:34 with two rolled-back probes (`bundle` and `weight` both insert now). The number goes to the topup subject the money chain is carrying, and `1346_selling_units_leftover_unit_kind_check_drop.sql` RETIRES rather than renumbering.**

**1347** - HOLDS: `1347_wallet_accounting.sql` on `fix/money-path-carriers` (6 commits ahead of master).
  - RENUMBERS or dies: `1347_confirm_handoff_lock_order_and_carried_shortfall.sql` on `lane/1347-carry-mutant-proof, lane/1347-confirm-handoff-lock-order` - 7 commits ahead.
  - **RULED BY MAIN 21:52: the tie rule stands where it landed.** He is not reopening a number on a
    coin-flip, and each of these has a file behind it on the ref it was given to.

### 5b. Three numbers master already holds under a different name

Not unmerged collisions: master carries a file at that number and another ref claims the number with a
different file. "Do not renumber anything already on master" settles them.

- **1286** - master `1286_carried_shortfall_not_payable_by_code.sql`; `1286_references_trigger_per_schema.sql` on `attic/1286-references-trigger-first-cut` RETIRES or renumbers above 1409.
- **1314** - master `1314_revoke_driver_application_documents_ready.sql`; `1314_identity_only_captain_documents.sql` on `captain/1314-identity-only-documents` RETIRES or renumbers above 1409.
- **1354** - master `1354_grace_starts_at_zero.sql`; `1354_identity_only_captain_documents.sql` on `captain/1354-identity-only-documents` RETIRES or renumbers above 1409.
- **One file, two numbers, ruled 2026-12-19 21:52: master keeps its file at both 1314 and 1354.** The captain
  lane carries the same document under two numbers; main ruled it is that lane's to clean up when it next
  touches the file, and not worth a renumber tonight.

### 5c. 1406 / 1407 - resolved 2026-12-19 21:46, and how it happened

The pharmacy lane allocated 1406 at 20:06 for a `pharmacies_public` migration and held the patch unpushed.
The keeper allocated 1406 at 21:30 for the WhatsApp revoke, read the tree, found no pushed ref above 1405, and
was right about the tree and wrong about the allocation. **1406 stays with the keeper (pushed as #2007); the
pharmacy migration takes 1407; next free is 1408.** The rule that settles it is main's of 21:46: the number
already pushed keeps it, and the held patch moves. The durable fix is section 3b: the held-patch list is read
from main before every allocation, because no scan of this repository can see it.

**NEXT FREE IS 1409, and 1409 and above stay clear until main says otherwise.** His words at 21:57: "Keep 1409
and up clear until I say otherwise - the queue is saturated tonight and I would rather allocate one at a time
than hand out a block." So a lane that asks for a number tonight waits, and this ledger does not promise one.

### 5d. Main's four decisions, 2026-12-19 21:52, and what is still open

1. **1346 goes to the money chain**, not to the selling-units drop, on the measurement in section 5: production
   dropped the leftover `unit_kind_check` in 1403, verified at 21:34 with two rolled-back probes.
2. **1016, 1120, 1347 stand as the tie rule landed them.** Not reopened.
3. **The money chain is not split.** It keeps 1345, 1346 and 1347, which is the outcome the per-number rule
   would have reached by fragmenting the lane, without fragmenting it.
4. **1314 and 1354 stay with master's file**; the captain lane cleans its own file up.

**1369 IS UNBLOCKED, ruled 2026-12-19 21:57, and it is urgent.** Its sequencing condition was "after 1346 lands",
where 1346 was the bundle-piece check drop; that drop retires because production dropped the leftover
`unit_kind_check` in 1403. The narrow check was the only thing stopping a `bundle` row from existing, and main
verified tonight that a bundle inserts now - so the hole 1369 closes, a blank `label_ar` walking past
`uq_product_selling_units_bundle_piece`'s `label_ar IS NULL` predicate, went from theoretical to reachable on
the same afternoon the guard came off. 1369 is the next thing the keeper builds, not a row without a file.

5. **1344 stays with the money chain**, ruled 2026-12-19 21:57: leaving it with `fix/null-comparison-guard` would
   split the chain exactly as the other three would have. `1344_refusal_debt_and_reversal.sql` keeps 1344 and
   `1344_null_comparison_guard.sql` renumbers above 1409 when it next needs a number. The row above records the
   rule's outcome; this line records that main overruled it, and why.

## 6. Proof: allocations carried by the transcript, not by the tree

- **1341 VACATED** - main, 2026-12-11 13:39:12: "**1341 is released - vacate the row.**" Cut as v227.
- **1368 ALLOCATED, then VACATED** - main, 2026-12-11 13:38:07: "**1368 goes to the `_order_refund_credited` fix**",
  confirmed 13:38:34. Vacated 13:51 on the test-file collision; the fix moved to 1370. Cut as v228.
- **1369 ALLOCATED** - main, 2026-12-11 13:39:12: "**So: allocate 1369 to that label_ar data migration, and I want
  it owned by you rather than by the merchant lane.**" No file on any pushed ref.
- **1370** - the 1368 subject, renumbered 13:51; `1370_order_refund_credited_counts_remainders.sql` on three refs.
- **1371 ALLOCATED** - main asked at 14:07:00 for the next free after 1370; the keeper answered 1371 and cut v229
  at 14:09. No file since.
- **1406 ALLOCATED** - main, 2026-12-19 21:30. Patch handed over 21:34:43 and pushed by the write path as #2007;
  the file on `origin/security/revoke-anon-whatsapp-otp` is byte-identical to the one delivered
  (sha256 e1c66dc1e50e7508d66ad2e29c7c42ec7a8ce59968a794f14e3916fa2091de6a).
- **1407 ALLOCATED** - the pharmacy lane, 2026-12-19 20:06 as 1406, renumbered to 1407 by main at 21:46.

Dating check, so that "no number was issued during the stop" is a proof and not an assumption: the newest
commit touching a file at or above 1291 on any of the 1963 refs is 2026-12-11 13:53:22 +0200 (1370). No number at
or above 1291 has a commit dated after 2026-12-11 14:12 on any ref. The one allocation after the stop, 1407,
has no commit at all: it is a held patch, which is exactly why section 3b exists.

## 7. What this ledger does not carry, and what reads it

- A number held as an unpushed patch is only in this file because main said so. Section 3b is that list and
  nothing else on disk corroborates it.
- The checkers that read the old format died with the 2026-12-14 reset. Rewritten against this format
  (v231 and later): `check_ledger_state.py` and `check_duplicate_migration_numbers.py`. They are held by the
  keeper and are not in the repository yet; they read sections 1-5 by their headings, so a new section must not
  rename those. Each was proven to fire on a seeded fault before it was trusted: wrong landed filename, deleted
  row, unbacked claim, allocation that has since acquired a file, vacated number present on master, and a
  collision missing from section 5.
- Production is read here exactly where a line says so, and every such line carries its date: the 2026-12-20
  09:41 read of the registry (720 rows, high-water 1405) behind THE LINE, and the 2026-12-20 09:41 read of the
  749 row behind section 4b. Nothing else in this file asserts what production carries; the 2026-12-11 13:50 read
  of 1290 is history.
- A row in section 2 is a claim read from a ref. It is not evidence that a person allocated the number, and it
  is not evidence the branch is open: liveness is measured only where section 5 needed it.

## 8. A NUMBER IS SPENT BY WHOEVER LANDS FIRST - ruled 2026-12-20 10:50

Main's rule, in his words: "A migration number is allocated at cut time, immediately before the push, never at
branch creation, and any branch whose number is at or below the registry high-water is renumbered as part of its
merge-up rather than discovered by the applier."

The measurement that forced it is the one in THE LINE: of the 184 numbers section 2 claims, 181 are at or below
production's high-water of 1405. They were numbered while 1405 was still ahead of them, and the number was spent
by someone else before they were pushed. A number allocated at branch creation is not a reservation; it is a
claim that expires. It is the migration equivalent of a stale base: under strict protection a stale base does
not delay a pull request, it hides it, and under a monotonic registry a stale number does not delay a migration,
it voids it.

What this changes in practice, for every lane: cut the number when the patch is ready to push, not when the
branch is opened; and when merging up, renumber anything at or below the registry's high-water as part of that
merge-up, rather than letting the applier discover it by refusing or skipping the file.

Program view, grouped by lane, from section 2: the count of distinct numbers the lane holds at or below 1405 and
the highest of them. The family is the first path segment of the ref, so a lane that pushes under more than one
prefix appears more than once - grouped rather than enumerated, as main asked on 2026-12-20 10:50.

| lane family | numbers at or below 1405 | highest it holds |
|---|---|---|
| `fix` | 59 | 1369 |
| `lane` | 28 | 1370 |
| `chore` | 18 | 1075 |
| `scratch` | 12 | 1179 |
| `cashier` | 10 | 1275 |
| `db` | 8 | 1346 |
| `feat` | 8 | 1310 |
| `security` | 7 | 1357 |
| `mig` | 6 | 1123 |
| `sec` | 6 | 1154 |
| `pos` | 5 | 1151 |
| `ci` | 4 | 1270 |
| `money` | 4 | 1370 |
| `wallet` | 4 | 1045 |
| `keeper` | 3 | 1313 |
| `merchant` | 3 | 1340 |
| `w912-refusal-debt-and-reversal` | 3 | 1163 |
| `admin` | 2 | 1233 |
| `feature` | 2 | 1275 |
| `migration` | 2 | 1040 |
| `renumber` | 2 | 1095 |
| `1004` | 1 | 1004 |
| `1362-new-product-untracked` | 1 | 1362 |
| `app-half-1122` | 1 | 1122 |
| `check` | 1 | 1280 |
| `mutant` | 1 | 1316 |
| `mutation` | 1 | 1120 |
| `proof` | 1 | 1303 |
| `rules` | 1 | 1176 |
| `ui` | 1 | 1360 |
| `w886-obligation-cash-base` | 1 | 1088 |
| `wlock-remittance-scan-lock-order` | 1 | 1267 |

Total: 181 distinct numbers across 32 lane families, every one of them at or below 1405. The only claims above the
mark are 1406, 1407 and 1408.
