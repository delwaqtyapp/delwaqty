# Migration numbers: who holds what, from 1002 up

*This file is the current ledger and its name does not change. The version is in the header below; superseded versions are kept **outside this repository** by the keeper, in `migration-numbers-history/` in the keeper's own workspace, and are not authoritative. **Two unmerged branches carry earlier drafts at this same path, and a reader can open both:** `origin/docs/migration-numbers` (`2e5ff78d38b4ad295c1125206c5c0d2657a614f6`, 247 lines, 17,524 bytes) and `origin/docs/migration-numbers-v2` (`b478a6716e809c1bc5d408cb0c577dd246e68c86`, 562 lines, 57,704 bytes). They are earlier drafts, not earlier numbered versions: **v109 was the first numbered version of this file, and master carries no copy of it at all** (master carries only `tool/check_migration_numbers.py`). The archive reference in earlier drafts pointed at a directory a reader in this repository cannot open, and this sentence replaces it. A new version replaces this file in place and names what it supersedes in its first line, so there is only ever one ledger to read.*

**THE OWNERSHIP RULE, from main's 13:25 ruling on 2026-12-09, and it is the fix for a morning of collisions: the first PR opened with a number owns it.** Not the first file written, not the first branch, and not the oldest PR - the first PR that *carries* the number, because opening a PR is the moment the claim becomes visible to every other lane. Any later PR carrying the same number renumbers before it merges. This file records, for every open number, the PR that owns it and the minute that PR opened; where a PR's number has changed since it opened, its row says which numbers it carried and when. The rule decides, the CI lane's pre-merge duplicate check enforces, this file records. Without the check the rule is a convention, and conventions are what produced two 1262s. **Main is not hand-allocating the next free number any more** (13:25): a lane takes whatever is free when it opens its PR, and the ledger records who took it and when, rather than a number being set aside in advance. The two numbers main did set aside by name at 13:25 are recorded in their own rows. **THE ALLOCATOR CHANGED AT 17:34 EET ON 2026-12-09, because 1286 was claimed twice inside six minutes: a number is reserved when it is recorded in this file, and no file is cut without a reservation.** The sentence above - a lane takes whatever is free when it opens its PR - is what produced the collision it was meant to prevent. The money chain lane opened PR #1490 carrying 1286 at 15:27:11Z; the keeper cut a 1286 at 17:29 EET with no reservation, reading the open PR list as a snapshot; and neither could see the other in the same minute. From 17:34 the allocator is this file. A lane asks the keeper for a number; the keeper records the reservation here with the minute and the requester; only then is a file cut. A file cut without a reservation is not allocated, and it renumbers - whichever lane wrote it, and whatever it cost. The ownership rule above still decides what happens when two PRs carry the same number; the reservation decides whether that can happen at all.

**HOW A LANE RESERVES, and this is the whole procedure, because a rule nobody can follow is a rule that produces the next collision:** ask the keeper for a number, in any channel main can see, and say what the file is for. The keeper appends one line to the block below and replies with the number and the minute it was recorded. Then, and only then, cut the file. Do not read the open PR list and take the next free integer: that is the exact method that produced two 1286s six minutes apart, because two lanes can read the same list in the same minute and both see nothing. **And the rule is enforced now, not only written down.** `tool/check_number_free.py --owner <your-lane>` reads the block below and exits 1 naming every number in `supabase/migrations/` that has no RESERVED or APPLIED line, that is reserved to a different lane, or that is VACATED; run it on your branch before you push. It exits 2, never 0, when it cannot read this file or finds no block in it, because a clean result from a check that read nothing is worse than no check. It does not replace `tool/check_migration_numbers.py`, which compares the files inside one tree; it closes the window that check cannot see, which is a number another branch is about to open.

<!-- RESERVATIONS: the machine-readable part of this file. One line per number, `number state owner at source`,
     read by `tool/check_number_free.py --owner <lane>` instead of the 500 KB of narrative below it. `state` is
     RESERVED, APPLIED or VACATED; `at` is when the reservation was recorded, with its offset; `source` is the PR
     or branch that carries it. A number in supabase/migrations/ that has no RESERVED or APPLIED line here is not
     allocated, and a number whose line says VACATED or names another lane is not available to you either.
     APPEND ONLY: a new reservation is a new line, and no line here is ever rewritten, for the same reason no
     applied migration file is edited. The APPLIED lines below are generated from the tree and are not
     hand-written; a hand-written reservation goes above them, where the live ones are. -->
```
1286  VACATED   money-chain-lane  2026-12-09T15:27:11Z  PR #1490  (PR opened before the keeper cut the same number; the keeper moved to 1287)
1287  RESERVED  keeper            2026-12-09T17:34+02:00  fix/1287-references-trigger-per-schema
1288  RESERVED  money-chain-lane  2026-12-09T17:34+02:00  PR #1494  (self-taken at 17:34, confirmed by the keeper at 17:36 because the number was free)
1238  UNUSED    keeper            2026-12-09T10:00+02:00  row above  (a hole, not to be given to anything: 1206 was the intended file and is closed as superseded)
1253  UNUSED    keeper            2026-12-09T10:36+02:00  row above  (dead: below the high-water 1256 read at 661cb9873, and it contradicts 1241's drop)
1254  UNUSED    keeper            2026-12-09T10:36+02:00  row above  (dead: below the high-water 1256, and it contradicts 1239:30)
1284  VACATED   keeper            2026-12-09T17:30+02:00  row above  (the registry high-water passed it; the work moved to 1286 and then 1287)
1285  APPLIED   deploy-lane       2026-12-09T16:59+02:00  production registry  (no file on master at 1240a1b42; applied in the deploy lane's own transaction, with its own row)
# --- APPLIED seed. Generated, not hand-written: `git ls-tree --name-only 1240a1b42 supabase/migrations` = 477 .sql files,
#     read on 2026-12-09T17:40+02:00. Every number that has a file on master is APPLIED here, because the
#     registry is the authority for what ran. Append only: a landed number keeps its line, no line is rewritten.
#     If this seed and the tree disagree, the tree is right and the seed is stale - regenerate by appending.
000  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (000_baseline.sql)
215  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (215_accept_order_ride_propagation.sql)
216  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (216_deliveries_view_fleet_types.sql)
217  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (217_dispatch_lifecycle_fixes.sql)
218  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (218_rpc_grant_lockdown.sql)
219  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (219_cron_jobs.sql)
220  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (220_reject_ride_lock_order.sql)
221  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (221_canonical_create_order.sql)
222  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (222_redispatch_stuck_rides.sql)
223  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (223_review_driver_application_approves_all_docs.sql)
224  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (224_driver_order_contacts.sql)
225  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (225_driver_stats_ledger_truth.sql)
226  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (226_create_order_modifier_pricing.sql)
227  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (227_platform_commissions_currency_default.sql)
228  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (228_whatsapp_webhook_mark_verified.sql)
229  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (229_create_order_modifier_group_rules.sql)
230  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (230_order_lifecycle_guards.sql)
231  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (231_driver_stats_cairo_timezone.sql)
232  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (232_hide_owner_stores_from_customers.sql)
233  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (233_redispatch_give_up.sql)
234  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (234_shared_pricing_helper.sql)
301  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (301_geo_seed_01.sql)
302  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (302_geo_seed_02.sql)
303  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (303_geo_seed_03.sql)
304  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (304_geo_seed_04.sql)
305  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (305_geo_seed_05.sql)
306  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (306_geo_seed_06.sql)
307  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (307_geo_seed_07.sql)
308  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (308_geo_seed_08.sql)
309  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (309_geo_seed_09.sql)
310  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (310_geo_seed_10.sql)
311  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (311_geo_seed_11.sql)
312  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (312_geo_seed_12.sql)
313  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (313_geo_seed_13.sql)
314  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (314_geo_seed_14.sql)
315  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (315_geo_seed_15.sql)
316  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (316_geo_seed_16.sql)
317  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (317_geo_seed_17.sql)
318  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (318_geo_seed_18.sql)
319  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (319_geo_seed_19.sql)
320  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (320_geo_seed_20.sql)
321  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (321_geo_seed_21.sql)
322  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (322_geo_seed_22.sql)
323  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (323_geo_seed_23.sql)
324  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (324_geo_seed_24.sql)
325  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (325_geo_seed_25.sql)
326  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (326_geo_seed_26.sql)
327  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (327_geo_seed_28.sql)
328  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (328_geo_seed_29.sql)
329  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (329_geo_seed_30.sql)
330  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (330_geo_seed_31.sql)
331  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (331_geo_seed_32.sql)
332  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (332_geo_seed_33.sql)
333  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (333_geo_seed_34.sql)
334  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (334_geo_seed_35.sql)
335  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (335_dispatch_hardening.sql)
336  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (336_drug_catalog_arabic_cleanup.sql)
337  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (337_drug_catalog_search_normalize.sql)
338  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (338_fix_search_normalize.sql)
339  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (339_drug_search_word_similarity.sql)
340  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (340_cashier_core.sql)
341  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (341_pharmacy_network.sql)
342  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (342_settlement_notification_dedupe.sql)
343  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (343_cashier_pro.sql)
344  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (344_cashier_pro_table_grants.sql)
345  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (345_cashier_license_key_single_line.sql)
346  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (346_cashier_review_fixes.sql)
347  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (347_pos_sales_payment_methods.sql)
348  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (348_pharmacy_network_hardening.sql)
349  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (349_create_order_delivery_zone_check.sql)
350  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (350_create_order_zone_check_fixup.sql)
351  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (351_client_priced_signal.sql)
352  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (352_client_priced_ratio_numeric.sql)
353  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (353_insurance_sale_validation.sql)
354  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (354_admin_manage_policies.sql)
355  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (355_admin_manage_scope_tightening.sql)
356  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (356_admin_region_scope_enforcement.sql)
357  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (357_audit_dual_write.sql)
358  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (358_region_scope_depth_and_orders.sql)
359  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (359_close_admin_passthroughs.sql)
360  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (360_audit_trigger_pk_fix.sql)
361  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (361_lab_f06_f07_f08_regional_isolation.sql)
362  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (362_campaign_trigger_and_member_pii_policy_scope.sql)
363  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (363_sweep_duplicate_admin_policies_drivers.sql)
364  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (364_modifier_group_write_policies.sql)
365  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (365_admin_rpc_and_pos_stock_review_fixes.sql)
366  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (366_assign_admin_region_lookup_restore.sql)
367  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (367_admin_policy_sweep_stage2.sql)
368  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (368_zero_target_campaign_scope.sql)
369  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (369_tamper_alert_rpc_scoped_empty.sql)
370  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (370_admin_scope_self_read.sql)
371  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (371_admin_list_merchants_scoped.sql)
372  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (372_admin_dashboard_metrics_scoped.sql)
373  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (373_admin_my_scope_region_ids.sql)
374  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (374_command_center_scope.sql)
375  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (375_command_center_scope_part2.sql)
376  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (376_chat_purge_scheduling.sql)
377  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (377_service_bookings_update_scope.sql)
378  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (378_cashier_pro_enforcement.sql)
379  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (379_cashier_pro_trial_backfill.sql)
380  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (380_cashier_license_trial_guard.sql)
381  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (381_cashier_trial_lock.sql)
382  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (382_cashier_trial_days_fix.sql)
383  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (383_analytics_completed_to_delivered.sql)
384  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (384_product_inventory_fks.sql)
385  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (385_assign_admin_role_scoped_create.sql)
386  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (386_whatsapp_otp_cutover.sql)
387  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (387_whatsapp_otp_challenge_and_reset.sql)
388  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (388_signup_phone_guard_and_review_fixes.sql)
389  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (389_approved_app_invitations.sql)
390  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (390_checkout_availability_and_order_transitions.sql)
391  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (391_provider_category_provisioning.sql)
392  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (392_cash_handoff_collection_gate.sql)
393  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (393_cancel_suspension_duration_config.sql)
394  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (394_driver_review_member_approval.sql)
395  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (395_delay_apology_platform_credit.sql)
397  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (397_admin_provider_pricing.sql)
398  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (398_working_hours_overnight.sql)
399  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (399_service_category_vocabulary.sql)
400  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (400_pos_barcode_uniqueness.sql)
403  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (403_integrate_checkout_credit_hours.sql)
404  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (404_internal_helper_acl_lockdown.sql)
405  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (405_storage_region_scope_hardening.sql)
406  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (406_explicit_merchant_ownership.sql)
407  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (407_service_provider_creation_lockdown.sql)
408  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (408_grace_financial_permission_scope.sql)
409  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (409_service_provider_identity_lock.sql)
410  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (410_wallet_balance_ledger_guard.sql)
411  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (411_chat_complaints_profiles_storage_scope.sql)
412  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (412_provider_documents_bucket_and_policies.sql)
413  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (413_redteam_r1_function_and_field_guards.sql)
414  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (414_otp_ip_cap_and_promo_read_lockdown.sql)
415  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (415_coupon_usage_race_and_wallet_checkout_guard.sql)
416  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (416_driver_delivery_capability_lifecycle.sql)
417  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (417_merchant_payout_race.sql)
418  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (418_product_featured_admin_only.sql)
419  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (419_cashier_license_gate.sql)
420  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (420_cashier_offline_customer_resolution.sql)
421  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (421_realtime_delete_pk_leak_lockdown.sql)
422  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (422_chat_replica_identity_default.sql)
423  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (423_request_withdrawal_idempotency.sql)
424a  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (424a_hardening_acl_and_helpers.sql)
424b  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (424b_prod_backports.sql)
425  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (425_driver_locations_post_delivery_privacy.sql)
426  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (426_rls_wrap_merge.sql)
427  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (427_drivers_service_types_default.sql)
428  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (428_suggestions.sql)
429  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (429_suggestions_triage_link.sql)
430  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (430_rides_insert_guard.sql)
431  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (431_pharmacy_retirement.sql)
435  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (435_pharmacy_purge.sql)
438  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (438_service_category_alias_canonicalization.sql)
439  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (439_username_login_identifier.sql)
440  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (440_auth_login_identifier.sql)
441  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (441_login_identifier_no_email.sql)
442  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (442_shop_staff_core.sql)
443  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (443_whatsapp_otp_number_rebased.sql)
444  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (444_staff_admin_exec.sql)
445  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (445_cashier_type_gates.sql)
446  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (446_product_presets.sql)
447  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (447_pos_sanity_caps.sql)
448  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (448_db_hardening_anon_surface.sql)
449  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (449_customer_surface_hardening.sql)
451  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (451_owner_surface_followups.sql)
453  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (453_staff_tables_rls_pin.sql)
454  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (454_cashier_short_license_keys.sql)
455  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (455_cashier_retire_long_keys.sql)
456  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (456_category_images_owner_storage.sql)
457  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (457_refund_requests.sql)
458  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (458_admin_list_payout_requests.sql)
459  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (459_review_integrity.sql)
460  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (460_remove_sos.sql)
462  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (462_storage_leftovers.sql)
463  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (463_ride_ratings_read.sql)
464  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (464_courier_fare_server_side.sql)
465  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (465_delivery_pricing_bounds.sql)
467  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (467_email_facebook_signup.sql)
468  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (468_auth_email_change_sync.sql)
469  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (469_signup_role_allowlist.sql)
470  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (470_spatial_ref_sys_readonly_and_merchant_pins.sql)
471  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (471_cashier_actor_foundation.sql)
472  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (472_contact_phone_verified_login.sql)
473  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (473_whatsapp_otp_request_limits.sql)
474  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (474_work_with_us_requests.sql)
475  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (475_signup_customer_only.sql)
476  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (476_email_signup_cap_counts_confirmed.sql)
477  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (477_verified_badge.sql)
478  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (478_identity_documents_policies.sql)
479  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (479_storefront_guarded_fields.sql)
480  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (480_badge_auto_clear.sql)
481  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (481_document_locks_and_badge_status.sql)
482  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (482_chat_notify_owner.sql)
483  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (483_advertising_merchant_type.sql)
484  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (484_notifications_arabic_text.sql)
485  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (485_my_unread_support_count.sql)
486  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (486_order_payments.sql)
487  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (487_payments_followups.sql)
488  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (488_commission_summary_status_fix.sql)
489  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (489_notify_money.sql)
490  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (490_notify_delivery_incident.sql)
492  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (492_notify_bookings.sql)
493  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (493_notify_password_added.sql)
494  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (494_chat_notifications_i18n.sql)
495  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (495_order_notifications_i18n.sql)
496  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (496_account_notifications_i18n.sql)
497  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (497_review_suggestion_notifications_i18n.sql)
498  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (498_campaign_notifications_i18n.sql)
499  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (499_commission_pricing_notifications_i18n.sql)
500  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (500_currency_egp_labels.sql)
501  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (501_notification_followups.sql)
502  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (502_admin_order_status_counts.sql)
503  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (503_admin_order_hardening.sql)
504  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (504_regions_names_sortkey.sql)
505  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (505_geo_boundaries_villages_01.sql)
506  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (506_geo_boundaries_villages_02.sql)
507  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (507_geo_boundaries_villages_03.sql)
508  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (508_geo_boundaries_villages_04.sql)
509  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (509_geo_boundaries_villages_05.sql)
510  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (510_geo_boundaries_villages_06.sql)
511  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (511_geo_boundaries_villages_07.sql)
512  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (512_geo_boundaries_villages_08.sql)
513  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (513_geo_region_for_point_villages.sql)
514  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (514_kom_el_nour_single_unit.sql)
515  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (515_regions_names_geonames.sql)
516  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (516_regions_english_names.sql)
517  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (517_geo_places_osm_hotels.sql)
519  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (519_commerce_b3.sql)
520  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (520_chat_rpc_fixes.sql)
521  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (521_order_chats.sql)
522  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (522_cashier_audit_log.sql)
523  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (523_admin_write_permissions.sql)
525  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (525_area_admin.sql)
526  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (526_busy_for_now_auto_accept.sql)
527  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (527_problem_radar.sql)
528  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (528_merchant_direct_payment.sql)
529  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (529_direct_dues_and_cash_warning.sql)
530  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (530_settlement_sweep_cron.sql)
531  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (531_delivery_proof_fallback.sql)
532  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (532_direct_client_reads.sql)
533  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (533_merchant_commission_wallet.sql)
534  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (534_admin_delegation_lockdown.sql)
535  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (535_wallet_followup.sql)
537  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (537_delivery_proof_hardening.sql)
539  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (539_handoff_shop_context.sql)
544  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (544_topup_manual_review.sql)
545  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (545_ratings_favorites_integrity.sql)
546  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (546_complaint_delete_notification_cleanup.sql)
547  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (547_complaint_kpi_status.sql)
548  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (548_radar_push_failed_no_tokens.sql)
549  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (549_verification_count_matches_list.sql)
550  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (550_definer_search_path_pg_temp.sql)
551  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (551_lookup_email_revoke_anon.sql)
552  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (552_discovery_radius_setting.sql)
553  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (553_demote_clears_permission_grants.sql)
554  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (554_user_roles_and_delegation.sql)
555  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (555_work_request_inbox.sql)
556  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (556_public_table_select_revokes.sql)
557  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (557_admin_review_payout_permission.sql)
558  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (558_wallet_topup_idempotency.sql)
559  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (559_wallet_pay_idempotency.sql)
560  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (560_driver_earnings_ride_unique.sql)
561  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (561_financial_helpers_caller_gate.sql)
562  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (562_receiving_accounts_policy_split.sql)
563  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (563_product_inventory_select_scoped.sql)
564  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (564_platform_public_config.sql)
565  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (565_fk_covering_indexes.sql)
566  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (566_create_order_key_required.sql)
567  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (567_submit_order_payment_dup_replay.sql)
568  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (568_reject_settlement_audit.sql)
569  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (569_merchant_settlement_model_per_merchant.sql)
570  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (570_driver_confirm_settlement_lockout.sql)
572  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (572_role_change_clears_extra_roles.sql)
573  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (573_role_change_row_lock.sql)
574  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (574_user_active_role_check.sql)
575  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (575_revoke_validates_permission.sql)
577  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (577_deliveries_offer_masking.sql)
578  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (578_customer_id_verification.sql)
581  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (581_offered_ride_fields_lockdown.sql)
583  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (583_delete_user_data_id_verifications.sql)
584  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (584_admin_create_notification_text.sql)
587  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (587_sweep_grants_and_review_view.sql)
588  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (588_sweep_grants_destructive.sql)
589  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (589_cashier_money_owner_only_and_rides_admin_select.sql)
590  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (590_commission_single_source.sql)
591  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (591_revoke_legacy_money_surface.sql)
592  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (592_admin_update_merchant_delivery_policy.sql)
593  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (593_profile_photos_owner_write.sql)
594  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (594_my_order_commission_ride_rows.sql)
595  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (595_settlement_fail_loud.sql)
596  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (596_settlement_fail_loud_rest.sql)
597  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (597_users_reference_guard.sql)
598  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (598_coupon_value_checks.sql)
601  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (601_admin_money_fixes.sql)
602  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (602_admin_update_delivery_status.sql)
603  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (603_admin_permissions_hardening.sql)
604  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (604_platform_top_vulns.sql)
605  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (605_admin_list_withdrawal_requests.sql)
606  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (606_egp_only_sweep.sql)
607  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (607_commission_residuals.sql)
609  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (609_platform_review_residuals.sql)
610  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (610_admin_sweep_leftovers.sql)
611  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (611_badge_owner_docless_grant.sql)
612  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (612_cashier_platform_owner_exemption.sql)
613  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (613_merchant_order_permission_gates.sql)
614  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (614_driver_operational_gates.sql)
615  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (615_bulk_price_pct_dedupe.sql)
616  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (616_commission_silent_rates.sql)
617  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (617_platform_discovery_8_25.sql)
618  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (618_product_review_one_per_customer.sql)
619  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (619_chat_notify_collapse.sql)
620  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (620_chat_sender_role_clamp.sql)
621  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (621_admin_delete_chat_scope.sql)
622  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (622_review_reviewer_avatar.sql)
623  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (623_wallet_order_payment.sql)
624  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (624_cashier_accounts_subscriptions.sql)
625  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (625_cashier_set_username.sql)
626  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (626_cashier_owner_resolve.sql)
627  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (627_cashier_license_issue_plan_catalog.sql)
629  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (629_cashier_entitlements.sql)
630  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (630_cashier_device_registration.sql)
631  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (631_cashier_sync_per_op_flags.sql)
632  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (632_cashier_platform_actions.sql)
633  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (633_cashier_cancel_delivery.sql)
635  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (635_cashier_license_issue_trial_first.sql)
636  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (636_cashier_plans_active_months_guard.sql)
637  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (637_cashier_plans_term_and_price_guards.sql)
638  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (638_cashier_plan_prices_6_and_12_months.sql)
640  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (640_number_sharing_opt_in.sql)
641  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (641_product_images.sql)
643  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (643_cashier_staff_pull.sql)
644  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (644_number_sharing_captain.sql)
648  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (648_admin_permission_region_and_owner_set.sql)
649  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (649_admin_create_requires_grant.sql)
650  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (650_cashier_staff_login_resolve.sql)
651  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (651_default_admin_permissions_single_source.sql)
652  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (652_thread_region_into_permission_checks.sql)
653  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (653_deliveries_view_recipient_phone_identity_mask.sql)
654  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (654_backfill_user_region_from_location.sql)
655  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (655_row_permission_requires_unscoped_grant.sql)
658  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (658_approval_exec_requires_grant.sql)
659  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (659_get_merchant_deliveries_safe_columns.sql)
661  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (661_sanction_revoke_requires_grant.sql)
662  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (662_cashier_staff_login_first_password.sql)
665  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (665_delivery_status_scopes_ride_region.sql)
666  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (666_sanctions_write_lockdown.sql)
667  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (667_default_privileges_and_write_sweep.sql)
669  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (669_cashier_receipt_profile.sql)
670  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (670_cashier_payment_ref_proof.sql)
671  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (671_cashier_receipt_logo_mode.sql)
672  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (672_platform_default_delivery_radius.sql)
673  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (673_multi_store_cart.sql)
674  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (674_campaign_feed_optional_region.sql)
675  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (675_admin_authority_requires_active_account.sql)
676  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (676_offer_approval_exec.sql)
681  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (681_chat_support_reopen_guard.sql)
687  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (687_money_approvals_delegated.sql)
690  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (690_pos_suspended_merchant_cannot_sell.sql)
691  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (691_pos_requires_cashier_license.sql)
692  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (692_pos_cash_tendered_change.sql)
693  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (693_pos_transfer_reference.sql)
704  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (704_product_selling_units.sql)
706  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (706_merchant_captain_chat.sql)
708  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (708_cash_settlement_after_collection.sql)
721  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (721_products_category_from_merchant_type.sql)
726  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (726_demo_shop_removal.sql)
744  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (744_admin_appointment_grants.sql)
749  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (749_settlement_fix.sql)
757  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (757_products_pin_repin.sql)
788  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (788_delivery_recipient_contact.sql)
789  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (789_nearby_merchants.sql)
790  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (790_captain_onboarding_trust.sql)
791  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (791_captain_expiry_and_holds.sql)
794  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (794_receiver_resolver_role_gate.sql)
796  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (796_cashier_create_shop.sql)
797  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (797_users_insert_guard.sql)
798  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (798_audit_tail.sql)
803  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (803_exec_grant_and_write_gates.sql)
830  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (830_settlement_sweep_exclude_merchant_owed.sql)
835  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (835_resolve_merchant_shop_lock.sql)
837  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (837_shift_float_correction.sql)
840  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (840_search_path_hardening.sql)
849  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (849_captain_customer_refused.sql)
851  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (851_wallet_accounting.sql)
853  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (853_platform_switches_and_insurance_complete.sql)
854  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (854_captain_open_obligations.sql)
855  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (855_insurance_owner_adjust.sql)
856  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (856_cashier_returns.sql)
858  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (858_cashier_pull_available_only.sql)
860  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (860_admin_region_assignments_scope_default_self.sql)
861  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (861_driver_block_reason.sql)
863  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (863_driver_documents_bucket.sql)
864  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (864_postgis_view_grants.sql)
865  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (865_incremental_pull.sql)
872  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (872_id_card_approval_grants_badge.sql)
873  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (873_id_verification_customer_only.sql)
874  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (874_work_request_region_fail_closed.sql)
875  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (875_admin_default_permissions_by_level.sql)
876  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (876_admin_multi_role_and_denials.sql)
877  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (877_insurance_release_lock_order.sql)
878  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (878_admin_default_permissions_by_level_restore.sql)
879  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (879_driver_obligations_code_hidden.sql)
880  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (880_acl_tightening.sql)
881  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (881_carries_837_shift_float_correction.sql)
885  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (885_admin_appointment_hierarchy.sql)
887  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (887_admin_review_withdrawal_region.sql)
892  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (892_service_reviews_public_grants.sql)
894  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (894_handoff_settlement.sql)
896  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (896_delivery_code_settlement.sql)
898  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (898_products_updated_at_trigger.sql)
900  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (900_incremental_pull_cursor_cap.sql)
903  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (903_incremental_pull_one_snapshot.sql)
905  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (905_cashier_guard_revoke_parity.sql)
906  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (906_references_trigger_client_surface.sql)
907  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (907_insurance_reassign_ledger_and_release.sql)
908  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (908_insurance_consume_charges_holder.sql)
909  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (909_direct_handoff_follows_order.sql)
910  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (910_704_repair_align_prod.sql)
917  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (917_appointment_right_revoke_version.sql)
919  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (919_direct_payments_day_totals.sql)
924  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (924_drop_duplicate_indexes.sql)
929  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (929_pos_customer_balances.sql)
941  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (941_invite_code_referral.sql)
942  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (942_referral_free_delivery_week_unique.sql)
945  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (945_pos_sale_idempotent_race_lock.sql)
958  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (958_revenue_view_commission_status.sql)
966  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (966_deliveries_view_update_revoke.sql)
969  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (969_admin_save_merchant_delivery_policy.sql)
971  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (971_user_region_write_path.sql)
984  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (984_cashier_returns_gap_restore.sql)
985  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (985_pos_credit_sale.sql)
999  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (999_zero_value_return_records_the_goods.sql)
1000  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1000_pos_create_sale_stamps_stock_applied.sql)
1001  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1001_return_stock_rowcount.sql)
1014  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1014_admin_clear_merchant_delivery_policy_fields.sql)
1022  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1022_admin_payout_owner_only.sql)
1023  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1023_admin_payout_caps.sql)
1035  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1035_admin_set_merchant_status.sql)
1057  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1057_merchant_receipts.sql)
1115  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1115_cashier_sync_push_shift_resolution.sql)
1150  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1150_anon_grant_tightening.sql)
1160  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1160_locked_wallet_can_still_sell.sql)
1161  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1161_pull_tombstone_strictly_after_cursor.sql)
1166  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1166_wallet_credit_requires_reference.sql)
1168  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1168_coupon_remittance_bases.sql)
1169  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1169_coupon_funder_frozen.sql)
1171  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1171_money_refusals_stop_reporting_success.sql)
1174  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1174_cash_settlement_admin_and_dispute.sql)
1175  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1175_captain_accept_gate.sql)
1190  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1190_cashier_refusal_clearing.sql)
1207  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1207_pharmacy_merchant_type.sql)
1208  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1208_deliveries_view_party_mask.sql)
1227  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1227_two_insurance_switches.sql)
1228  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1228_settle_credits_the_customer.sql)
1230  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1230_verification_reversal_reason.sql)
1234  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1234_order_refund_invariant.sql)
1235  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1235_merchant_insurance_refusals_report_failure.sql)
1236  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1236_references_trigger_client_surface.sql)
1237  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1237_obligation_reminder_sweep_scheduled.sql)
1239  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1239_pos_stock_batches.sql)
1240  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1240_pos_stock_wrappers_and_board.sql)
1241  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1241_pos_stock_drop_second_writer.sql)
1242  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1242_pos_stock_exact_kinds.sql)
1243  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1243_pos_stock_availability_expiry_and_scope.sql)
1244  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1244_pos_stock_drop_product_inventory.sql)
1245  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1245_pos_void_core_stock_and_deferred.sql)
1246  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1246_pos_void_restore_ledger.sql)
1247  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1247_pos_stock_ledger_ownership.sql)
1248  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1248_pos_stock_consume_named_batch.sql)
1249  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1249_pos_stock_unbatched_sale.sql)
1250  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1250_pos_stock_records_incomplete_refusal.sql)
1251  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1251_pos_stock_till_records_incomplete.sql)
1252  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1252_pos_sync_payment_sum.sql)
1256  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1256_qr_shortfall_insurance_closed.sql)
1258  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1258_cancel_remainder_claimable.sql)
1260  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1260_backup_roles_sequence_select.sql)
1266  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1266_create_topup_request_rejects_nan_and_infinity.sql)
1273  APPLIED  registry-seed  2026-12-09T17:40+02:00  supabase/migrations@1240a1b42  (1273_rls_admin_branch_gate_and_settlement_scope.sql)
```

*v149, 2026-12-09 17:41 EET. Supersedes v148, which is delivered and is not amended. **This is the first version of this file a machine reads, and it lands with the checker that reads it.** v148 introduced the fenced reservation block with three lines in it; three lines cannot answer the question the block exists to answer, because the tree carries 477 numbers and every one of them needs a line saying what it is. So the block now carries the registry: 477 `APPLIED` lines, generated rather than typed, from `git ls-tree --name-only 1240a1b42 supabase/migrations` - 477 `.sql` files, 477 distinct numbers, no duplicate number in the tree - and eight hand-written lines above them: the three live reservations, two dead numbers, one vacated number, and one applied number that has no file on master. **The seed is generated and says so in the block:** it names the tree sha it was read from, the minute it was read, and that it is append-only, because a hand-typed seed is a second registry that drifts from the first. **And `tool/check_number_free.py` lands with it**, on the same branch, because a ledger a lane cannot check is the same as no ledger: it reads this block and exits 1 naming any number in the tree with no RESERVED or APPLIED line, any number reserved to another lane, and any VACATED number, and exits 2 when it cannot read the ledger at all. **Proved before it was reported, on the real tree rather than on a fixture only:** `--self-test` 13 cases green; on the tree at `1240a1b42` unseeded it refuses all 477 by number and names the first one; seeded it is green at 477 numbers against 485 lines; and three mutants each go red for their own reason and only their own - a file at 1289 reads "not reserved at all", a file at 1288 reads "reserved to money-chain-lane at 2026-12-09T17:34+02:00, not to keeper", a file at 1286 reads "its state is VACATED, so it is not available" - and removing each mutant returns it to green. **And one hole in the check, stated here rather than found later:** 1285 is `APPLIED` in the block with no file on master, because it ran in the deploy lane's own transaction without one, and the check cannot tell an applied number that has a file from an applied number that has none - a lane that cut a 1285 would pass it and be refused by the applier's high-water rule instead. The state words that do stop a file are `UNUSED`, `VACATED` and a reservation in another lane's name, and 1238, 1253, 1254, 1284 and 1286 all carry one. **What this does not do:** it does not allocate a number, it does not read production, and it does not tell a lane which number to take next. It answers one question, whether the number in front of you is yours, and it answers it from this file rather than from a snapshot of a PR list. v148 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v148.md` before this edit.*
*v148, 2026-12-09 17:37 EET. Supersedes v147, which is delivered and is not amended. **1288 is reserved to the money chain lane, and the reservations are now a machine-readable block rather than only prose.** 1288 was cut without a reservation: the money chain lane opened PR #1494 at `8da978f2e` for the 5% retirement, renumbered from 1287 to 1288 at 17:34 when it saw the keeper take 1287, and said in its own PR body that 1288 was its reading of the next number rather than the ledger's allocation. **The keeper checked and recorded rather than refused:** 1288 is in no file on master, in no row of this file, and on no branch by that name, so the number was free and a fourth renumber for that lane would have bought nothing but a delay. The reservation is recorded with the minute it was confirmed and the note that it was self-taken, because the record should say how the number was obtained and not only that it was. **And the reservations are now a fenced block under the ownership rule, one line per number - `number state owner at source` - because the next step is a checker that reads it and the alternative is a checker that parses 500 KB of narrative on every run.** The block is the seed of that change, not the change: the checker itself is proposed separately, and nothing about it lands tonight. v147 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v147.md` before this edit.*
*v147, 2026-12-09 17:35 EET. Supersedes v146, which is delivered and is not amended. **1286 was claimed twice and the keeper moved: 1287 is the file's third number in an hour, and the allocator changes with it.** The collision: the keeper cut `1286_references_trigger_per_schema.sql` at 17:29 EET on branch `fix/1286-references-trigger-per-schema`, and the money chain lane had opened PR #1490 for `1286_carried_shortfall_not_payable_by_code` at 15:27:11Z - six minutes earlier - mergeable, with a reviewer and a wake on it. Production's registry holds 1285 and nothing at 1286, so both were unapplied and the collision was live: whichever applied first would write the 1286 row and the other would be refused for good with "already recorded as 1286 with different text". **The keeper moved rather than argue, and the reason is cost rather than deference:** its file had no PR, no reviewer and no verdict; theirs had all three. Moving costs one number, moving theirs costs a review. **The file's number has now moved twice and the header records both collisions** - written as 1284, vacated because 1285 was applied and the registry's high-water passed it; cut as 1286, vacated because another lane held it. Nothing about the work changed either time. **And the allocator changed, because this was the third number tonight taken rather than assigned.** A number is reserved when it is recorded in this file, and no file is cut without a reservation: a lane asks the keeper, the keeper records the reservation with the minute and the requester, and only then is a file cut. Reading the open PR list as a snapshot is what failed - two lanes can read it in the same minute. v146 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v146.md` before this edit.*
*v146, 2026-12-09 17:33 EET. Supersedes v145, which is delivered and is not amended. **1286 now has the rollback round trip, on the same substituted applier, and it is proved by the end state rather than by the rollback's own output.** The relation the apply revoked on - `public.zz_app_owned`, owned by the applier, granted REFERENCES and TRIGGER to anon and authenticated - reads after the apply as `TRIGGER:service_role, REFERENCES:service_role, TRIGGER:applier, REFERENCES:applier`: the four client rows gone, the applier's and service_role's untouched, which is what the revoke is supposed to do and nothing more. The rollback then runs as the same non-superuser applier, rc=0, and the relation reads `TRIGGER:anon, REFERENCES:anon, TRIGGER:authenticated, REFERENCES:authenticated, TRIGGER:service_role, REFERENCES:service_role, TRIGGER:applier, REFERENCES:applier`: the four rows back and no others. The six `_1286_*` record tables go from six to zero. **Proved on a substituted applier** - a role created for the purpose, with production's privilege level, not production itself. What that does not prove is that the rollback restores exactly what production's grants were; it proves the rollback puts back what the revoke took, on a database whose pre-state I built. v145 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v145.md` before this edit.*
*v145, 2026-12-09 17:31 EET. Supersedes v144, which is delivered and is not amended. **1286 now has a whole-file apply, and the reason it did not before is a fact about the fixture worth keeping.** The stop at 906's residue assertion was the applier's privilege level, not the file and not the data. A superuser is a member of every role, so `pg_has_role(current_user, relowner, 'MEMBER')` is true for supabase_admin's relations too, the revoke loop takes the grants off the five residue relations, and the assertion that requires them to still carry the grants then refuses. Production's applier is not a superuser - the 42501 is the proof - so the assertion is reachable there and was never the file's defect. **And the conclusion that follows from that is not the one I was about to write down.** It is not that the chain can only be proved on a production restore. It is that the fixture has to give the applier production's privilege level: one role (`create role applier login nosuperuser`, `rolsuper = f`, `pg_has_role('applier','supabase_admin','MEMBER') = f`), one `reassign owned by postgres to applier`, one `alter schema public owner to applier`. With that, `1286` applies end to end on a copy of a chain database, rc=0, and the run says what it did: pre-image `set {graphql,graphql_public,public}, counts graphql=4, graphql_public=4, public=4`; `revoked REFERENCES/TRIGGER on 1 relation(s); 4 of the 4 grant row(s) held before it were newly recorded`; the residue assertion passed; the postcheck passed. **The rule for every future whole-file proof in this lane: a superuser applier proves nothing about a file whose assertions are about what the applier cannot touch.** It does not fail loudly as a fixture problem - it fails as a file problem, which is how two hours can go into a patch that was right. v144 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v144.md` before this edit.*
*v144, 2026-12-09 17:30 EET. Supersedes v143, which is delivered and is not amended. **1284 is VACATED and 1286 takes its work; the file gains one assertion, and it is the one that makes a new schema loud.** Two blockers, both measured by the deploy lane on production itself. **The number:** production's registry high-water is 1285, read with the applier's own query, and `plan()` refuses a file at or below it - run for real against applier_proof it returned `REFUSED: at or below the registry high-water 1285`. 1285 was allocated at 16:59 EET for the wallet work and applied the same night, so 1284's header sentence "1284 is above the line and is the only file in the tree that can deliver the revoke" was true while the line was 1273 and expired at 16:59. The work moves to 1286; 1284 is recorded as VACATED rather than reused. **The assertion:** a set compared only against itself finds a seventh schema, counts it, and passes - which is the opposite of what this file claims to deliver. So the measured set must also be a subset of the schemas the platform provisions, `public`, `graphql`, `graphql_public`, `supabase_functions`; a schema outside those four carrying client-facing rows refuses. Those four are a list because they are a fact about the platform and not a census of a database: production has three, a build has four, a restore has none, and the subset check is true of all three. The counts are still measured; only membership is named. **Red first, measured on the same fixture:** the third cut (`e2a5527f6`) on a world with a seventh schema carrying four rows passes - `set {custom,graphql,graphql_public,public}, counts custom=4, ...` - and 1286 refuses it by name. **And the deploy lane's second blocker does not reproduce on the current cut, which is worth recording because it was reported twice:** the loop it describes walks every schema where supabase_admin holds a default ACL and asserts 4 in each; that is the FIRST cut's loop (`91769b83`, blob `2e0a2c10`). From `e2a5527f6` onward the outer query filters on privilege and grantee, so `cron`, `extensions` and `realtime` never enter the set - and the production-shape fixture used for the proof already holds those three schemas with supabase_admin default ACLs and zero client-facing rows, which is exactly production's six-schema census, and the file measures three. v143 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v143.md` before this edit.*
*v143, 2026-12-09 17:25 EET. Supersedes v142, which is delivered and is not amended. **One row changes: 1236's.** It records that 1236's own test cannot run on production, and that the test would not have passed there even after 1236 applies, because its default-ACL check carried the same fixed four-schema list that refused 906 and 1236 themselves. Measured 2026-12-09 on three fixtures built for the purpose: with the set empty the landed check counts 0 rows, on production's shape 12, on a built database 16 - and the landed assertion is green only on the third. That is the census defect reproduced inside the test that was meant to catch it, which is worth more than the sentence it replaces: a test that can only pass on the shape that never needed it is not coverage. A fix is proposed and not applied: `906-test-default-acl-shape.patch`, 5,299 bytes, sha256 `8b29c7028023c9c0a0a43448fbeded7929205e09002db7ab85cfd23371d464b5`, blob `09e9df17`, which replaces the count and the schema-name list with the measured-set shape, proved green on all three worlds and red on a member at three and on a PUBLIC grantee. **What it would take for 1236 to be verified on production is two things and no third: 1236 applies there - its number clears every reading of the registry - and this patch lands, so that the test can be run against production afterwards and mean something.** v142 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v142.md` before this edit.*
*v142, 2026-12-09 17:23 EET. Supersedes v141, which is delivered and is not amended. **1284 is re-cut a third time, and this one changes the pre-image rather than the number in it.** The third refusal was a superseded cut: #1478's pgTAP ran `91769b83`, whose migration blob is `2e0a2c10` and whose pre-image loops every schema where supabase_admin holds a default ACL and asserts 4 in each - the six-schema loop, which reaches `cron` and `extensions` at 0. The cut that was current at the time, `11a6bd42b` (blob `affa2816`), asserts a measured set and cannot produce that message. Two refusals for two different reasons, not three for three. **And then the third reason turned out to be a claim rather than a number.** A set can be measured, but a shape cannot promise what a list was being read as promising: if a member loses its four rows before the file runs, it has left the set, and "every member carries its four" stays true of what remains. The same is true of a fixed list of three - it refuses on a restore of production, where the restoring role cannot execute `ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin` and the rows are absent altogether. **So the file now measures and asserts a shape, and says which of two claims it makes: the migration proves the invariant during the run, and the census proves what was true before it, and it carries a date.** The pre-image measures the set, asserts all four rows inside every member with the counts printed for all of them, refuses a PUBLIC grantee (grantee 0, which a join to pg_roles cannot see), records the set in `_1284_acl_set_before`, and the postcheck re-measures it and refuses unless it is identical. It passes on production's three schemas at four, on a restore's empty set, and on a built database's four schemas - each proved - and it refuses a member at three, a PUBLIC grant, and a member leaving during the run. **Proof, and its limits: the four blocks were run as the file's own text against a fixture in each world - green in all three, red for the named reason in each of the three mutants, and the superseded cut red on the empty-set world with "Expected {graphql, graphql_public, public}, found {}". The whole file was also run end to end on a copy of a chain database, where it refused at 906's residue assertion because the local applier is a superuser and therefore a member of supabase_admin; the superseded cut refuses at exactly the same line on the same fixture, so that refusal is the fixture, not this file.** v141 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v141.md` before this edit.*
*v141, 2026-12-09 17:11 EET. Supersedes v140, cut at 17:10, which is delivered and is not amended - the same rule that stopped v137 being rewritten. **One line lands in the 1284 row, and it is the whole of this version: the divergence is already measured by a detector that has a name for it, and nobody should build a second thing that measures it.** The security lane's detector carries `default_acl_changed`, `default_acl_schema_entered` and `default_acl_schema_left`, and the deploy lane's run against staging produced, verbatim: `default_acl_changed  public  anon, authenticated  REFERENCES, TRIGGER  expected 4 rows, found 0` and `default_acl_schema_left  public  -  -  measured set names this schema and supabase_admin no longer holds a default ACL in it`. So the divergence is reported by schema with the expected and found counts, and it fired on the first database that had it, before anyone asked it to. **Three facts, and no invitation to build a tool:** the divergence is reported by the detector's `default_acl_*` kinds; the cause is the 48 swallowed statements in `000_baseline.sql`; and the source can only change in a baseline regeneration, because removing those rows needs supabase_admin and fails 42501 for the applier. **And a third closure argument for the origin question, which costs nothing:** if `postgres` had been a member of `supabase_admin` at bootstrap it would very likely still be one - role membership is not something anyone goes back and revokes - and 1284's revoke would succeed today. It does not. Either the membership never existed, or it existed and was deliberately removed, which is the stranger story of the two. Nothing else in this file changes, and v140 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v140.md` before this edit.*
*v140, 2026-12-09 17:10 EET. Supersedes v139, cut at 17:07, whose 1284 row names a patch that is now dead. **1284 gains two paragraphs in its header and nothing in its body, and the reason is worth this file's space: where production's four public default-ACL rows come from is not decidable from the database, and the next reader should not spend an hour on it.** `000_baseline.sql` carries 48 `ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public` statements, four of which are exactly the four public rows 1284 counts - REFERENCES and TRIGGER, to anon and to authenticated - each wrapped in `EXCEPTION WHEN insufficient_privilege THEN NULL`. Altering another role's default privileges needs membership in that role or superuser; the applier is `postgres`; and `postgres` cannot do it, which is the 42501 1284's own revoke hits and the reason the residue exists at all. So those 48 statements are dead code wherever the applier is not a superuser, and production's four public rows are the platform's - like the eight in `graphql` and `graphql_public`, which no statement in the tree names. **Two rows cannot remember which statement made them**, which is why this was settled by reasoning rather than by a read: a read of the database returns the same four rows either way, and the bootstrap record would only say when the project was created. **And the consequence for the file is that the set-based pre-image survives both shapes.** It was written as a correctness property for production; it turns out to be the property that lets a restore of production and a platform-provisioned build both pass, because they agree on which schemas carry a client grant and on the count inside each, and can disagree on how many other schemas hold a default ACL that grants a client role nothing. A constant per schema would refuse on whichever of the two had the other's census. A bare from-empty PostgreSQL has neither the schemas nor the rows and the file refuses there by naming what it found, which is correct. Nothing else in this file changes, and v139 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v139.md` before this edit.*
*v139, 2026-12-09 17:07 EET. Supersedes v138, cut at 17:10 - and the 1284 row in it said NOT READY TO LAND, which was true when it was written and is not true of this cut. **1284 is re-cut with the four requirements the deploy lane's second measurement added, and every one of them changed the body, not only the header.**

1. **The grantee join is no longer an inner join anywhere it decides something.** `aclexplode` returns grantee 0 for PUBLIC and there is no role with oid 0, so `JOIN pg_roles` silently drops those rows - four real grants on production are to PUBLIC, on `net._http_response` and `net.http_request_queue`, and the form that looked stricter was the one that saw less. Fixed in five places: `_1284_live_grants` (both the table and column halves), the postcheck's `v_left` and `v_leftcol` sweeps, and the applier's own default-ACL count `v_after`. Proved both ways on a scratch relation whose only client grant is to PUBLIC: the old form counts 0, the new form counts 1.
2. **The residue is defined by owner, not by a count.** `AND pg_get_userbyid(c.relowner) <> 'postgres'`, with the five un-revokable relations still named: `net._http_response`, `net.http_request_queue`, `public.geography_columns`, `public.geometry_columns`, `public.spatial_ref_sys`. The pre-revoke state - 235 privilege rows over 115 distinct relations in public, 112 of them postgres-owned - is recorded in the header as a measurement and pinned nowhere, because a postcheck pinning 235 or 115 would be pinned to the state the revoke destroys.
3. **The header now says the hole is unreachable today, measured.** `has_schema_privilege` is false for `anon` and `authenticated` on all six schemas; REFERENCES needs a table to put a key on and TRIGGER needs a function to attach, so neither role can create either. The residual is inert until something grants CREATE, and that grant is the event to watch.
4. **The header no longer says the pin is loud, because it is not.** A table created by supabase_admin changes nothing in `pg_default_acl`, the postcheck would pass, and it would not run again anyway - the replay guard stops a second application, so a postcheck inside a migration is a snapshot, not a detector. The hole is silent by construction. The fix path is named with its side effect: `ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA <s> REVOKE REFERENCES, TRIGGER ON TABLES FROM anon, authenticated`, runnable only by supabase_admin or the dashboard owner, and **after it runs this file's pre-image refuses**, because it expects 4 in each schema and a correct fix leaves 0. The fix and the re-pin are one change.

**The pre-image itself is now the measured set rather than a constant per schema.** It asserts that the schemas carrying an anon/authenticated REFERENCES/TRIGGER default ACL are exactly `public`, `graphql`, `graphql_public`, refusing both on a changed count inside the set and on a schema entering or leaving it, and it refuses separately if any default ACL reaches PUBLIC - the wider audience, which no statement in this file revokes from. That is the second refusal of the same kind in one night: a constant total (906's 16) and a constant per schema (1284's first cut) are the same error from opposite sides.

**Proved on a scratch database built to the measured shape** - six schemas with supabase_admin default ACLs, 4 anon/authenticated rows in each of the three client schemas and 0 in the other three, the five un-revokable relations owned by supabase_admin, and one postgres-owned relation holding the same grants. The three assertions pass on that shape, and four mutants each refuse for the reason named: a schema entering the set (`cron` gaining an anon grant) refuses naming the set; a count changing (4 to 3 in `graphql`) refuses with `expected 4, found 3`; a default ACL reaching PUBLIC refuses naming the schema; and a sixth un-revokable relation refuses with `the measured residue changed`. The postgres-owned relation with the same grants is not residue, which is the owner predicate doing its work.

**One gate needs a sentence rather than a number:** `check_postcheck_tokens --tree .` exits 2 on this tree, and it exits 2 on master as well - it is the tool refusing to answer, not a failure of this file: under named discovery it examined 106 of 795 DO blocks and says so in its first line. It is not claimed as a pass. The six gates that are exit codes here are 0: filenames, rollback file, rollback SQL, SQL parse, the number guard and rollback coverage.

**1276 is closed as main ruled**, and the sentence matters: the predicate moves to the detector, the migration does not run. It is not "superseded" - a superseded file has a successor, and this one has none. Its predicate is a property that must never hold rather than a count that must equal a number, which is what a detector needs, and it already handles grantee 0; it moves into the scheduled check widened from `public` to the app schemas, and the check calls the query rather than the migration.

Nothing else in this file changes, and v138 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v138.md` before this edit.*
*v138, 2026-12-09 17:10 EET. Supersedes v137, cut at 17:06. **1284 is not ready to land, and its pre-image has to be rewritten before it is.** Production was measured again tonight and **three units are three correct counts of three different sets** - the ambiguity between them is what made a correct census read as a contradiction, and it is written out here in full because this file is where the next reader goes when the tree does not behave as described:

* **18 `pg_default_acl` entries** - one per role, object type and schema, three per schema across six schemas.
* **12 exploded REFERENCES/TRIGGER privileges for `anon` and `authenticated`** - `public` 4, `graphql` 4, `graphql_public` 4. Three schemas, every one exactly 4, nothing in `cron` or `extensions`.
* **32 exploded privileges for every grantee** - `public` 8, `graphql` 8, `graphql_public` 8, `realtime` 4, `cron` 2, `extensions` 2.

**What that does to 1284.** Its pre-image iterates every schema in which supabase_admin holds a default ACL and asserts 4 rows in each. On production that loop reaches six schemas, and against anon and authenticated the count in `cron` and `extensions` is 0, not 4, so the file refuses there and the revoke never lands - the third refusal for the third different reason, after 906's fixed four-schema list and 1236's copy of it. **A constant "4 per schema" cannot be true on this database.** The pre-image has to assert the measured set instead: the schemas carrying anon/authenticated REFERENCES/TRIGGER default-ACL rows are exactly `public`, `graphql` and `graphql_public`, 4 each, refusing both on a changed count and on a schema entering or leaving that set. A pre-image that cannot be true is a file that refuses forever, which is 906's error arrived at from the other side. **The header on the branch still carries the now-false sentence** - "every schema in which supabase_admin holds a default ACL is asserted at 4 rows" - and it is deliberately not corrected here: header and pre-image are one change and are cut together, so the file is not pushed in the meantime.

**1263: the decision is that it stays dead, documented, and the number is not reused.** #1391 is closed as superseded - the outcome, not an intention. The invariant's ownership is settled in three parts and each part is a different thing:

* **1284's pre-image is the guard.** It asserts the census so the file refuses rather than proceeding on a wrong premise. That is what a pre-image is for and it stays, once it asserts the measured set above.
* **The detector lives outside the applier path:** a scheduled check against production doing two queries - the per-schema census, and the outcome invariant that no relation in the app schemas grants REFERENCES or TRIGGER to anon or authenticated. The second is the one that matters, because it catches a table created by supabase_admin even when its default ACLs are unchanged.
* **1263 is neither.** It was written before that split existed, it is below the line, and it stays below it with its reason recorded.

**Why it is not renumbered:** a postcheck inside a migration runs once, when the file is applied, and its own replay guard stops it running again, so it cannot be a detector - it is a snapshot wearing a detector's name. 1263 also reads `public` only while the measured census spans six schemas, and 1284's pre-image already asserts the wider set at apply time. Renumbering it would buy a third copy of one assertion, in a narrower scope, in the one place that cannot run again. **And 1276 is in the same position** - 1276 is below 1285 too, so it can never apply as a migration, and its predicate is a different one: anon table-write bits on default ACLs for any owner role, in `public` and global scope, where 1284 asserts the REFERENCES/TRIGGER census per schema. If that predicate is wanted it belongs in the scheduled check, whose first query its function body already is.

Nothing else in this file changes, and v137 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v137.md` before this edit.*
*v137, 2026-12-09 17:06 EET. Supersedes v136, cut at 17:00, whose 1285 row says allocated and not cut and is now false in the most expensive way a ledger can be false - it describes a file as pending that has already run on production. **1285 was applied on production tonight in the deploy lane's own transaction, and 919 with it.** Measured on production from the catalogue on 2026-12-09, not counted from the registry, and read back over a different credential and session than the one that wrote: registry **656 rows**, high-water **1285**; `1285_compensations_bucket_map_platform_coupon` has its own row, md5 of the recorded statements `dc8ac19bb9b62927ab2561bfdaf8ef1c`; `919_direct_payments_day_totals` has its own row, md5 `b77f7eed3c7037033aaa4a3707de7b98`; five `bucket` columns, all generated and stored - `merchant_ledger` `'earnings'`, `merchant_cash_ledger` `'compensations'`, `merchant_commission_ledger` `'dues'`, `driver_earnings` `CASE WHEN type = 'cancellation_compensation' THEN 'compensations' ELSE 'earnings' END`, `driver_commission_ledger` `'dues'`; `merchant_cash_ledger`'s kind CHECK carries both `gift_cover` and `platform_coupon`; `public.account_day_totals` carries the `order_direct_payments` branch; policies still **361**. **The bound on that claim, stated by the lane that made it, because a read-back described as stronger than it was is the same defect as a pin that measures two texts:** the write went through the management API as `postgres` and the read-back was a separate read-only connection as `backup_ro` with a different credential, but supavisor pools connections, so the read may have landed on a backend the writer also used at some earlier moment. What it cannot have been is the writing transaction, which had committed and closed. So the read-back was a different credential and session; it was **not** a different backend, and this file does not say it was. **The night cannot be reproduced from master.** Every below-high-water file applied tonight went in because the working tree carried #1460's `tool/apply_migration.py`; master's `build_batch` still embeds the in-transaction high-water arm, so the same file applied from master today refuses and writes nothing. Until #1460 merges, the repository cannot rebuild the state production reached on 2026-12-09, and that is a fact about the tool, not about any file in the batch. **1263 is dead and it never reached the tree.** The default-ACL postcheck exists only as PR #1391, branch `ci/1263-default-acl-postcheck`, head `e230eb873`, base master, opened 13:12:08 EET and last touched 13:20 EET, still open and unmerged; master carries no 1263 file and no local ref carries one. At a high-water of 1285 the applier refuses 1263 for good - a number below the mark is a claim that the file will never run, and for this one the claim has come true. It is therefore either renumbered above the line or documented as permanently below it with its reason, and it must not sit in a branch looking like work that will run. **Not decided here:** the row records the state and the two options, and the choice is main's. Worth naming while the choice is open: 1276 (#1456) and 1284 both assert the default-ACL invariant as well, so whoever renumbers 1263 should say which of the three is the postcheck and which two are the assertions, or the tree ends up with three files testing one thing. Nothing else in this file changes, and v136 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v136.md` before this edit.*
*v136, 2026-12-09 17:00 EET. Supersedes v135, cut at 16:51. **1284 supersedes 1236 as well as 906, and 1236 is the file that actually refused on production.** 1236 is 906 renumbered - same body, same four-schema pre-image, same 16-row assertion - with a new header, a replay guard that no-ops where 906 completed instead of refusing, and a no-op flag threaded through its later statements. Diffed against 906 in the tree the whole difference is eleven hunks, all of them in the header, the guard or the flag: every revoke statement, every relation, the pin rules, the residue assertion and the 16-row default-ACL assert are byte-identical. So the four-schema list did not die with the file that was rejected; it is in the file that replaced it on master, and that is what the tree says today. 1236 refused with 906's own message - `supabase_admin default ACL rows for REFERENCES/TRIGGER changed, expected 16, found 12`. **And 1236 can never deliver the revoke now:** the deploy lane applied 57 files on the night of 2026-12-09, the registry went from 585 to 654 rows with its high-water at 1273, so 1236 and 906 are both permanently below the line and 1284 is the only file in the tree that can carry the revoke onto production. 1284's header now says that in its own words, because the next person reads the migration and not this message. **1285 is allocated** to the 851 fix, the only file of the four the deploy lane asked for that is actually needed. **And 837, 856 and 919 need no file of their own**, recorded in their own section below rather than as rows: the registry records what executed, this file records why a file that never executed is nonetheless live, and a row for a file that did not run in order is the false record 984's header warned about. Nothing else in this file changes, and v135 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v135.md` before this edit.*
*v135, 2026-12-09 16:51 EET. Supersedes v134, cut at 16:46. **1284 is cut and 906 is superseded by it, and 906 has no row in this file to say so: this ledger starts at 1002, so 906 is below its floor and the relationship is recorded here instead.** 906 refused on production at its own postcheck: it counts supabase_admin's default ACL rows for REFERENCES and TRIGGER across four schemas and asserts 16, production has 12 because `supabase_functions` does not exist there - it is the schema Supabase provisions for database webhooks and none was ever configured - and the schemas that do exist match exactly. So the pin was wrong and the privileges were not. 906 stays unapplied on production and unedited: a file that changes after it is applied is the class this lane spent the night removing. **1284 carries its work, and the pre-image is measured rather than listed:** every schema in which supabase_admin holds a default ACL is asserted at 4 rows, so a database with seven of them is checked on seven, not on whichever four a file copied from an image happened to name. Proved on a scratch database three ways - four schemas at 4 each pass, one grant removed in a schema the old list never named refuses naming that schema and "found 3", restore passes. **The hole it does not close is in its header, not hidden:** `ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin` fails 42501 for the applier, so neither file removes supabase_admin's own default ACLs, and a table created tomorrow by that role inherits REFERENCES and TRIGGER for anon and authenticated in every schema of that census. 1284 asserts those rows rather than closing them, and says so. 1284 is local, not pushed, and not ready until a lane that can run it against a real supabase_admin database has run it.

*v132, 2026-12-09 15:44 EET. Supersedes v131, cut at 15:43. **1266's post-image is re-measured, and the third spelling of today's error gets a rule of its own.** The post-image is now `md5(rtrim(prosrc,E'\n'))` `0a048a545c7ef0b2547711941024eec5` at stripped length 4589 (raw 4590); the old `da661b39` / 4500 pair measured a body that still carried a false comment inside it, which the zero-amount lane removed when it re-ran and found three more instances of the defect. **Rule 9: a pin states one shape, and every part of it - the length and the digest - comes from that same text.** A length from one body and a digest from another is not a half-wrong pin, it is a pin that can never be satisfied, and it is the third spelling of today's error after the raw-pin-against-rtrim-comparison (1266) and the shape-neutral pin that is right by accident (12 of them). One of the three new instances is exactly this: a post-image that measured a raw length against a rtrimmed digest, the pre-image bug reproduced one line below the fix for it. **The third new instance is worse and is recorded because it is a class, not an instance:** that rollback pinned nothing at all, so it would have overwritten whatever body was installed on any database at any time - an undo with no precondition is not an undo. **And a fact worth having on its own: `CREATE OR REPLACE FUNCTION` preserves the ACL**, which is why 558 is irrelevant to the `wallet_topup` grant question and why a body change can never be used to argue anything about grants. Nothing else in this file changes, and v131 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v131.md` before this edit.

*v131, 2026-12-09 15:43 EET. Supersedes v130, cut at 15:42. **Rule 8, and the 12 neutral pins are named rather than counted.** **Rule 8: a sweep that finds nothing has to say what it looked for and how, or "none" means "none of the files I could see".** The guard sweep's zero is only worth what its detector was: the first pass looked for `md5(prosrc)` and `md5(v_prosrc)` written directly, found 44 files, and missed 27 that hash a variable holding `prosrc`. Every "no instances found" written before this line should be re-read against it. (It is rule 8 and not rule 7 because the tolerance window took that number three minutes earlier in v130; the numbers are a reading order, not a ranking.) **And the 12 shape-neutral pins are now a list, not a count:** they are neutral because those bodies carry no trailing newline, so `md5(prosrc)` and `md5(rtrim(prosrc, chr(10)))` agree, which means they are the only pins in the tree whose correctness does not depend on the shape rule - and therefore the ones a future `CREATE OR REPLACE` that touches only trailing whitespace can move from neutral to wrong. Eight distinct functions across seven files: `admin_review_refund`, `request_refund` (1234 and 1258), `complete_driver_onboarding` and `driver_capability_bounds_guard` (431 and 435), `admin_list_payout_requests` (557 and 601), `complete_delivery`, `notify_chat_message_reply`; the full table with each pin is in `shape-neutral-pins.md` in the keeper's workspace. Nothing else in this file changes, and v130 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v130.md` before this edit.

*v130, 2026-12-09 15:42 EET. Supersedes v129, cut at 15:39. **Two more rules and one sweep, all measured.** **Rule 6: a snapshot is evidence of a state, not of a current state.** Any claim of the form "production does not have X" needs a live read, and the age of a capture must be stated whenever a capture is cited - the same way a pin states its shape. The 218 claim was withdrawn on this ground: the 21 November snapshot carried the `wallet_topup` grant, but that capture predates both 218 and 558, so it is a photograph of a state before the revoke, not evidence the revoke is absent. **Rule 7: a tolerance window in a guard can forgive the very difference the guard exists to detect.** 1266's length test is `v_len NOT BETWEEN 4069 AND 4071`; the raw body is 4069 and the rtrimmed one is 4068, so the window passes the raw and rejects the rtrimmed - a tolerance that absorbs trailing whitespace, which is exactly the one byte that separates the two digests, leaving the digest comparison as the only thing that could fail. **The sweep that followed:** before each guard file is applied to a chain built to 1265, every public function's raw and rtrimmed digests are snapshotted, and every 32-hex literal in the guard is matched against that snapshot. 93 guard files, 177 body pins, 12 shape-neutral, 165 raw-only, **0 rtrim-only, 0 mismatches** - no guard on master hashes a rtrimmed body, and the only rtrim-shaped guard in the repository is 1266 on an unmerged branch. **The instrument caveat matters as much as the result:** the first detector looked for `md5(prosrc)` and `md5(v_prosrc)` written directly and found 44 files; it missed 27 that read `prosrc` into a variable and hash the variable, which is how this keeper's own rollbacks are written. A detector that recognises one spelling of a pattern reports a clean tree. **And the five rollback headers now name their pin shape** - 1239, 1240, 1241, 1242, 1247 each state that every digest is raw `md5(prosrc)` and every length is on the same raw text; new shas 1239 `bb2142e2`, 1240 `7c1c678c`, 1241 `5ecff729`, 1242 `0b8de1c1`, 1247 `c831baf2`. Nothing else in this file changes, and v129 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v129.md` before this edit.

*v129, 2026-12-09 15:39 EET. Supersedes v128, cut at 15:28. **One row gains its pins, and the file gains a rule about pins.** 1266 carries two digests of two different shapes - pre-image `md5(rtrim(prosrc,E'\n'))` `1f92b330` / 4069, post-image `md5(prosrc)` `da661b39` / 4500 - because its guard compares a rtrimmed digest and the earlier pin was a raw one, which made it raise on the body it was written for and turned both database-building CI jobs red. I measured the pre-image rather than repeating the figures: on a chain built to 1265 the body is 4069 raw, `ae812823` raw, `1f92b330` rtrimmed, 4068 rtrimmed - one trailing newline, which is the entire gap. **THE RULE, and it is the fifth: a pin without its shape is not checkable, so record whether a digest hashes `prosrc` or `rtrim(prosrc,E'\n')`, and record the length the same way.** Two migrations can print two different digests for one body and both be right; the next person cannot tell a stale pin from a correct one without the shape, which is exactly how this one was nearly re-pinned into permanence. Nothing else in this file changes, and v128 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v128.md` before this edit.

*v128, 2026-12-09 15:28 EET. Supersedes v127, cut at 15:25. **1274 is claimed again, three minutes after it was released**, and the row now carries both events rather than only the later one: reserved at 15:06, released at 15:24 when the branch it was held for turned out to be superseded by #1387, and allocated at 15:27 to the cashier inventory lane for `1274_cashier_stock_ledger_and_batches.sql`. **The state is CUT AND HELD, not in flight** - the migration is written and tested before Elsayed approves the screens it serves and is not pushed until he does, and a ledger that called that in flight would be optimistic about a file that may never merge. The name was set by the keeper at the lane's request, and the row carries the two dependency edges the file needs - 1239 for the tables the reads walk, 1240 for the board function the comment lands on - so the lane does not have to work them out. Nothing else in this file changes, and v127 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v127.md` before this edit.

*v127, 2026-12-09 15:25 EET. Supersedes v126, cut at 15:24. **1274 is released, not reserved, and the reservation's reason is gone.** The number was held at 15:06 for `fix/1271-zero-amount-hold-release`; that branch is superseded by #1387 and gets no number, so 1274 is free for the next file that claims it. The row is kept rather than deleted, with the reason in it, so a reader at 1274 learns that the number is free and why rather than finding a hole. **What makes this better than the renumber it replaces:** #1387's `1262_insurance_zero_hold_release.sql` is signed at both lanes and collides with nothing, while the branch the ruling named has no open PR and carries a second independent implementation of the same fix that pins the same 907 body - `d5323c5a` / 2155 at `1271_zero_amount_hold_release.sql:61`. Had it been renumbered and merged, it would have been a migration that cannot apply anywhere #1387 has been applied, and the second of the two to run would have aborted on its own pin. A number is cheaper to give back than a migration is to unmerge. Nothing else in this file changes, and v126 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v126.md` before this edit.

*v126, 2026-12-09 15:24 EET. Supersedes v125, cut at 15:23. **Two row corrections, no number moves.** 1272's row now carries **PR #1427**, confirmed by main at 15:22 EET rather than inferred from commit `b029ec390`; and the 1275 row is corrected on a point where v125's wording would have become false - it said the condition had reached main and not the lane, and main relayed it at 15:21 and the merchant lane is cutting against 1275 with it attached, so the row now says the relay happened and when, not that the condition exists somewhere. Nothing else in this file changes, and v125 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v125.md` before this edit.

*v125, 2026-12-09 15:23 EET. Supersedes v124, cut at 15:21. **One row is amended and no number moves.** The 1275 row now records where its condition went: to main at 15:21 EET for relay to the merchant lane, since a task agent's messages reach its parent and no further, so the ledger row is the only written copy of the condition until main relays it. **And the 1271 collision needs no new decision, because main ruled it at 15:08:59 and this file already carries that ruling in two rows:** #1423 keeps 1271 (`fix/1267-insurance-switch-missing-row`, both lanes signed at `a4f559af`, merging) and `fix/1271-zero-amount-hold-release` renumbers to 1274 when it is next touched, dropping the stale `1267_insurance_switch_missing_row.sql` it carries. Re-read at 15:22 EET: that branch's tip is `4dcb79908` from 14:49:56, which is before the ruling, so it has not moved and nothing has landed at a number #1423 holds; it still carries both files. No ref carries 1274 or 1275 yet. Nothing else in this file changes, and v124 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v124.md` before this edit.

*v124, 2026-12-09 15:21 EET. Supersedes v123, cut at 15:20. **Eight numbers above 1267 get rows, because the file had none and a number that is not written down is not allocated.** 1268, 1269, 1270, 1271, 1272 and 1273 are carried by files on refs and are recorded as such; 1274 is reserved by main's 15:06 ruling for `fix/1271-zero-amount-hold-release`, which still carries a 1271 file that #1423 owns; and **1275 is allocated to the merchant lane's #1081 re-cut**, the first number above 1260 that no ref carries - 1261-1267 are held by files in flight, 1268-1273 are on refs, 1274 is reserved, and 1270 is the default-privileges file. Read at master `a02d4477b` 15:20 EET, where the tree top is 1260 and none of 1261-1275 is merged. **The 1275 row carries the condition the re-cut must meet**, because the number and the requirement are one decision: assert the body at `6665b8d8` / 2175 before replacing it, change the default and the COALESCE line, and postcheck that 1242's stock_kind lines and 1243's availability line are still in the body it wrote - #1081's original replaced the body wholesale and reverted both. Nothing else in this file changes, and v123 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v123.md` before this edit.

*v123, 2026-12-09 15:20 EET. Supersedes v122, cut at 13:37. **One rollback status changes: 1247 has a rollback**, so the five v120 listed (1239, 1240, 1241, 1242, 1247) all have one and the pos_stock series is no longer rollback-less. File `supabase/rollback/1247_pos_stock_ledger_ownership_rollback.sql`, 544 lines, sha256 `4399492c95a139404edcac410fc92cd0d937759b9574be8952a1d89df1244330`; patch `1247-rollback.patch`, sha256 `16d1c183b521edf1a0c164b45841d5b3282a4429ec45418ab40193381d2e5571`; cut on master `a02d4477b`, local, not pushed. It restores 1242's composed bodies (cashier_return_sale `46df094b` / 18110, cashier_return_undo `a194bbeb` / 8366) and drops the deferred constraint trigger `trg_pos_stock_moves_no_double` and `_pos_stock_moves_no_double()` (`fdc7de2b` / 1360). **The judgement call is recorded because 1247's own header says the opposite:** that header states it ships without a rollback deliberately, because "the state before this file is the defect: a rollback here would restore bodies that double-count the ledger". That is true of a chain where 1247 runs without 1242, whose pre-image is 1001's undeclared bodies (`b17ac9a0` / 17878 and `4d062d63` / 8129). It is false on master, where 1242 is below 1247 and its composed bodies declare `pos.stock_ledger`, so the pre-1247 state is the declaring one and this file restores it rather than the double. Proved on a substituted chain: end-state diff against the same chain built to 1246 empty, with and without privileges; refusal proved under one transaction with ON_ERROR_STOP (exit 3, no state change, both bodies and both objects still live); second application three NOTICEs and exit 0; seven gates 0, and `check_rollback_coverage` prints the `1247_pos_stock_ledger_ownership: rollback covers every created object` line. **And 1247's own header is corrected in the same change set**, on main's 15:14 instruction: the paragraph that said no rollback ships deliberately now says one ships, names the two bodies it restores, and keeps the double-count fear attributed to the chain where 1247 is applied without 1242 - the reasoning is relocated, not deleted. Patch `1247-header-correction.patch`, sha256 `5fae0dd4ebde76010bb50d20593a0de4531988314a6299cc926b751fc864f1b1`, 11 insertions and 4 deletions in `supabase/migrations/1247_pos_stock_ledger_ownership.sql`, cut on the same master `a02d4477b`, local, not pushed. **Editing a landed migration is safe here and only here:** the applier records md5 of the text it ran and refuses a version whose file text no longer matches, so a comment-only edit to an applied file is a refusal waiting to happen; 1247 is above both registries - staging 877, production 1023 - so it has been applied nowhere, and this change must land before it ever is. **Two measurement rules, both paid for today, and the third is a comparison rule.** (1) Identical md5 means identical bytes, so a length that disagrees with an equal digest is a measurement fault and never a body difference: `_pos_void_core` at 4959 characters against 4982 bytes was UTF-8 string literals, one body, and it cost a wrong finding reported to main before it was caught. (2) A from-empty build must be created UTF8, because a SQL_ASCII database makes `length(prosrc)` count bytes and every migration that pins a character length then reports a failure that is not there - 985's postcheck was one, and a harness that continues past it is how the wrong finding reached main. (3) Never compare a single migration's output to a chain's output: `pos_create_sale` at 985's `ec0a714e` / 14523 against production's `d4bd3e12` / 14953 was 985 applied alone against a chain that had also run 1000, which emits the ten-argument body. (4) **The only safe moment to edit a migration's text is before it is applied anywhere** - the applier records the md5 of the text it ran for each version and refuses a file whose text no longer matches, so a comment-only edit to an applied migration is a refusal waiting to happen, and a correction to a landed file is safe only when the registries are both below it. **1122's row is corrected:** tip `57cedc68e`, with the Carriers lane's verified commit `5e3d9f28f` (tree `904e6424`) on top, read at master `a02d4477b` 15:12 EET. The number stays with #1220; the only refs carrying a 1122 file are that lane's own three, master carries none, and the merge resolution is master's 226 lines plus the branch's 13-line 1122 block appended - the branch's first 164 lines are byte-identical to master's. Nothing else in this file changes, and v122 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v122.md` before this edit.

*v122, 2026-12-09 13:37 EET. Supersedes v121, cut at 13:36. **One addition, its own section: a clean reading on the pos_stock bodies** - 1242's nine declared pre-image digests all match a scratch chain that stops before it, so none of those nine functions was hand-changed in a database, and 1242's rollback can be written as an anchor reversal checked by the file's own pins. Nothing else in this file changes. v121 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v121.md` before this edit.

*v121, 2026-12-09 13:36 EET. Supersedes v120, cut at 13:35. **One addition, in "Environment notes for the next lane": archiving is the first step of a cut, not the last**, with the v119 slip and the 403,847-byte check that made its recovery a fact. Nothing else in this file changes, and v120 is archived at `migration-numbers-history/MIGRATION_NUMBERS-v120.md` before this edit rather than after it, which is the rule being applied to itself. **Also recorded here so the header is not stale: the 1264 proof ran green at `ci/1264-guard` head `42106eaf8f3b88f64ed9f38d68c97440a5788abd`** - byte-identical to the chain without 1264, postcheck green on the rollback and red on the widened body, reference `ref1264` passed as a database rather than a dump file.

*v120, 2026-12-09 13:35 EET. Supersedes v119, cut at 13:32. **One row changes: 1246 has a rollback**, written and proved in both directions, so the header's six become five (1239, 1240, 1241, 1242, 1247). Patch `1246-rollback.patch`, sha256 `6927f4ddbadb83b32faf26e851982bdc42f9284cef089bb289ff649aa5b1b459`, one new file `supabase/rollback/1246_pos_void_restore_ledger_rollback.sql`, 77 lines, cut on master `05c08da3c`, local, not pushed. **And a finding that outlives the row: `check_rollback_coverage` cannot see the defect it is named after.** It builds its population from `supabase/rollback`, so a migration with no rollback file is never in it. 1246 is the live example: the checker printed no line for 1246 before the file existed and prints `1246_pos_void_restore_ledger: rollback covers every created object` after it, which means coverage has been green over every migration that ships no rollback - the whole class it exists to catch. The question to ask is "which migrations create objects and have no rollback file", walked from `supabase/migrations`. **Two more checks narrow the same way and I hit it on this file:** `check_rollback_file` and `check_rollback_sql` scan `supabase/rollback` only, and all three exited 0 on this rollback while it sat in `supabase/migrations/rollback/`, a directory that exists nowhere on master. I put it there from memory instead of asking the repository. The CI lane owns `tool/` and main is routing the fix there. **One more rule, from main, and it is the reason 1246's undo was mechanical:** a migration that rewrites a function body and declares its pre-image digest has already handed the next person everything needed to undo it; one that does not is a migration whose undo is an argument. 1246 declares both digests and is the only one of the six that does.

*v119, 2026-12-09 13:32 EET. Supersedes v118, cut at 13:31. **One row changes: 1261 has a rollback.** v118 recorded it as "no rollback file" and that is no longer true - the file is written, measured against a chain without 1261 rather than derived from the migration's own header, round-tripped, and its refusal proved. Patch `1261-rollback.patch`, sha256 `38c6666186d4543304a70a1b6c4077bed1e1a69842237db36e2cc4f94dddf52c`, against `ci/1261-anon-revoke` head `c26a32026`, local, not pushed. **The six rollback-less decisions (1239, 1240, 1241, 1242, 1246, 1247) are still not made**, and the note about them is unchanged: a count of creates and drops is a read, not a decision, and it will not go in as one.*

*v118, 2026-12-09 13:31 EET. Supersedes v117, cut at 13:28. **Two corrections, both mine.** **1. 1266 has a PR and v117 said it had none:** #1398, `fix/create-topup-request-nan`, **opened 2026-12-09 13:27:44 EET** (11:27:44Z, read from the GitHub listing at 13:30), "1266: create_topup_request refuses a NaN or infinite amount". v117's listing was read at 13:25 and could not see a PR opened at 13:27; the row now carries it. **2. The 1267 patch sha in v117 is withdrawn: `6c1eb1898c07d9e254144745b0991fdfe711db948ca33e55761e0a964dca1858` was cut against `3a0616d03`, three commits behind the head, and it does not apply there** - it carried my own copy of the `_904_handoff_refusal` drop as if the branch did not already have one, and it died at line 2 of the rollback because the headers differ. The patch is re-cut against the head and verified there: `807-renumber-1267.patch`, sha256 `68732fea1d6bbddb5f1f8502ba01bea9c9e0532eb856baa99de37d00189e5d6e`, applied to a clean worktree of **`547729ab19322106ed35bcfd11de33d056b82bf`**, three files, 2 insertions, 2 deletions, renames only, and the six gates all exit 0 at that head. **The branch's rollback is the version I ended with, not the one I started with:** the body check is a precondition at line 24 before anything is changed, the drop is at line 159 after the restores, 167 lines - so the branch is right and my first patch was wrong. Nothing else in this file changes.*

*v117, 2026-12-09 13:28 EET. Supersedes v116, cut at 13:24. **The allocation changed twice in four minutes and this version carries the second one.** 1265 is the money lane's (#1397, opened 13:24:35 EET), 1266 is the money lane's for the `create_topup_request` predicate with no PR yet, **1267 is #807's renumber**, and the reconciliation_evidence table is no longer hand-allocated at all - it takes whatever is free when the deploy lane opens its PR. **The ownership rule is in this file's header**, above the version chain, and every open row now carries the PR that owns it and the minute it opened, read from the GitHub listing at 13:25 EET: 1257 #1373 10:50:46, 1259 #1376 11:03:10, 1261 #1384 12:03:34, 1262 #1387 12:46:09, 1263 #1391 13:12:08, 1264 #1393 13:14:59, 1265 #1397 13:24:35, 1267 #807 (opened before 2026-12-08 01:17:50 EET, the oldest PR the listing reaches at 100). **One thing the rule would get wrong if it were read as PR age:** #807's PR is older than #1397's, so "first PR opened owns it" would hand #807 a number it never carried. It does not own 1265, and its row records the numbers it did carry: 1260, then 1262 from 13:11:20, then 1267 from 13:28. **Also in this version:** the 1262 row is rewritten as the cashier's alone and the collision is closed; #807's renumber to 1267 is cut and verified (`807-renumber-1267-with-drop.patch`, sha256 `6c1eb1898c07d9e254144745b0991fdfe711db948ca33e55761e0a964dca1858`, applies clean to `3a0616d03`, six gates green); and the 1264 harness guard is fixed in `1264-guard-scope.patch`, sha256 `fb9e777b262c4ea0a4e13d6b7df14d0885b5b64c73e75cc17a47b8d67feda6f8`, with a green run behind it and the refusal proved in the other direction.*

*v116, 2026-12-09 13:24 EET. Supersedes v115, which was cut at 10:43. **Two landings, one number held by two branches, and one number above the tree that I did not allocate.** Read at the moment of cutting: master `05c08da3c` ("Merge pull request #1389 from delwaqtyapp/ci/877-harness-exact-signature", 13:16:07 EET), numeric top **1260**. **Landed since v115:** 1258 by `3d767630e` (11:19:58 EET) and 1260 by `e30b62a0e` (12:02:07 EET); 1256 had already landed at `661cb9873` and its row is unchanged. **1262 is carried by two unmerged branches and the collision is unresolved:** `lane/1262-insurance-zero-hold-release` added `1262_insurance_zero_hold_release.sql` at 12:45:52 (`a48e87615`), and `wlock-remittance-scan-lock-order` renamed its file into 1262 at 13:11:20 (`3a0616d03`) on main's 13:06 ruling. Master carries neither. Two files at one number both sit above production's high-water, so both would run and the applier's guard compares against the registry, not against the other file; the loser renumbers before either merge, and the choice is main's. **Next free is not settled for the same reason:** the highest number any open branch holds is 1264, so 1265 would be next, and I have not allocated it - the standing instruction is to ask before any number above 1252. **1264 was taken without an allocation from me** (`feat/pos-catalog-model-and-pull`, head `4f6879fdf`) and is recorded here as a tree fact. **Nothing else in this file changes:** 1253, 1254 and 1255 are still dead below the top, 1238 still unused, and every production figure still cites R1-R7.*

*v115, 2026-12-09 10:43 EET. Supersedes v114, which was cut at 10:40 and never landed. Three edits, and nothing else. **1. The 1256 row's test figure was wrong: it said +178/-13, and 178 is the total the diffstat prints, not the insertions.** Measured here: `3ac1be473..661cb987` is **+165/-13**, `e62e9920..661cb987` (PR #1367's own base) is +165/-13, `c1e497203^..661cb987` is +165/-13, and `c1e497203` against its own parent is +164/-13. The row now names the range it was measured over instead of a bare number. **2. The rule about tree figures is widened to diff stats**, because this is the second figure in this file to arrive with a confident shape and a wrong edge, and a diff stat is the same kind of claim: it is a fact about a range, not about a file. **3. The archived backfill claim now carries the commit it can be checked at:** `supabase/migrations_archive` is not in the tree, so `0e109f7f8`, the last commit that carries it, is the only way a reader can verify the 215 files and the 211 tuples. Both re-counted here at that commit.*
*v114, 2026-12-09 10:40 EET. Supersedes v113, which was cut at 10:37 and added 1256's row. **v114 closes the gap my own sweep missed: 1190 had no row.** `1190_cashier_refusal_clearing.sql` is on master - blob `1ef3435f3`, 150 lines, with a 13-line rollback and a 509-line test - and the number appeared in this file only in prose, in the Updated list and two history paragraphs. **My method was wrong and the CI lane's was right: I swept the numbers added in the last 24 hours, then 36, and 1190 is older than both.** The question this file has to answer is not what landed recently, it is whether every number on master has a row, so that is the sweep in this paragraph rather than a window. **The exhaustive sweep, at master `661cb9873`: the tree carries 42 distinct numbers, 40 of them at or above 1002, and all 40 now have a row, singly or through one of the five range rows.** Before this version it was 39 of 40, and 1190 was the one. **And one wording fix the CI lane flagged: the design paragraph for `supabase/migrations/ALLOCATIONS.md` read as a claim that the file exists.** It does not exist; the paragraph now says where it will live, and the sentence that followed it is in the future tense for the same reason.*
*v113, 2026-12-09 10:37 EET. Supersedes v112, which was cut at 10:36 and passed the reviewer's seven checks at head `b1fc88c3`. **v113 adds one row and changes nothing else: 1256 had no row.** It appeared only in the Updated line, with its blob and line count, while 1253, 1254 and 1255 all had rows and 1239-1252 all had a row. A landed number inside the range this file tracks, with no row, is the drift this file exists to stop: a reader cannot tell whether it was forgotten or never allocated, and the next lane that reads "next free 1257" has nothing explaining how 1256 was taken. **The sweep: every number added to master in the last 24 hours was checked against the table - 1181, 1208, 1209, 1210, 1225, 1229, 1252, 1256 - and 1256 was the only one without a row.** The same check over 36 hours, back to 1131, found no second gap: 1131-1139 are covered by their range row and every later addition has its own. **What the row says about 1256's rollback and test, checked in the tree rather than taken on report: the rollback is its own file (214 lines, blob `77fee7660`) and there is no `tests/1256_*` file at all** - the settlement coverage is 178 added lines inside `tests/749_settlement_fix_test.sql`, which is a different shape from every neighbour in this block and is what the row records.*
*v112, 2026-12-09 10:36 EET. Supersedes v111, which was cut at 10:33 and held in review. **The defect v111 carried, stated plainly rather than smoothed over: its header said master was `3ac1be47` with top 1252 and 1256 free, and 1256 had landed at `661cb987` thirty-two seconds before the file was stamped.** A tree figure is a current-state claim, and a date on the sentence is not evidence that anything was read. **Read at the moment of cutting this version:** master `661cb98739f0ff925b62b106c65b662f9572a098` ("Merged by Delwaqty CI lane", 10:32:28 EET), numeric top **1256** - `1256_qr_shortfall_insurance_closed.sql`, blob `1724a85288be1ca1f52772e55684fd5c8e916dfe`, 299 lines, added by `c1e497203` (10:03:08 EET). **Next free is 1257.** **1253, 1254 and 1255 are below that top and dead** - their rows say so - and any earlier paragraph that calls 1256 the next free number is history, not a current figure. Everything else is v111 as the reviewer confirmed it.

*v111, 2026-12-09 10:33 EET. Supersedes v110, which was cut at 10:29 and never landed. **v111 differs from v110 in exactly two sentences:** the archive sentence claimed there was no earlier version to consult, which is false - two unmerged branches carry earlier drafts at this same path - and the reads rule did not say where it applies. Both are corrected below and nothing else is touched. *v110, 2026-12-09 10:29 EET. Supersedes v109, which was cut at 09:27 and never landed. **v110 differs from v109 in exactly three places, all of them defects review caught:** the archive sentence pointed at a directory this repository does not contain; three production figures carried no read id; and R6 and R7 carried figures without the statement that produced them. Everything else is v109 as written, and v109's own first line follows this one. **#1251's thirteen landed, and 1252 landed with them.** Master is `3ac1be473` ("Merged by Delwaqty CI lane", 09:18:35 EET = 07:18:35Z) and the numeric top measured off the tree is **1252**. The thirteen came in one commit, `be8fafd6d` ("Renumber the pos_stock block 1211-1223 to 1239-1251, and re-pin 1242 against 1234's body", 07:22:33 EET), carried onto master by that merge; 1252 came in `559f9658c` ("1252: the payment-sum guard, renumbered from 1226", 07:18:44 EET). **The block, blobs and lines:** 1239 `56b8715f0` 1006 + test `4689c378f` 204; 1240 `f81358f04` 265; 1241 `ed910e1a5` 116; 1242 `42aa2897b` 894; 1243 `c1a44b81b` 1067 + rollback `86ad90ebf` 730 + tests `e6610958f` 36 and `6a0290e26` 153; 1244 `28b52841c` 433 + rollback `3d0a5d656` 66; 1245 `555320956` 133 + rollback `a4b1ddf1d` 142; 1246 `40db9dda4` 127; 1247 `c5a85f946` 641; 1248 `48e3db708` 242 + rollback `3168d405a` 151 + test `8a8e6bb9f` 89; 1249 `eb97b301b` 257 + rollback `9dc672ae3` 170; 1250 `05f0de7cb` 92 + rollback `ed51ff52c` 61; 1251 `499cc6c4c` 98 + rollback `bc2d035c6` 71. **1252:** `09d88cba0` 246, rollback `1e240855a` 323, test `568481e68` 274. **Noted, not judged:** six of the thirteen carry no rollback file (1239, 1240, 1241, 1242, 1246, 1247) and ten carry no test (all but 1239, 1243 and 1248). **Still alive above 1252:** 1253 and 1254 (mine) and 1255 (the admin lane's). 1238 stays unused; next free is 1256. **Both of mine are now held and neither lands:** 1254 contradicts `1239:30` - "stock_quantity NULL keeps its existing meaning: the product is not stock-tracked" - because its backfill and trigger would make the merchant's untracked switch unreachable; 1253 is superseded by 1241, which drops `trg_auto_sync_product_inventory` and `auto_sync_product_inventory()` at `1241:96-97`, so cutting it would put back what the file before it removed. The numbers stay allocated and unused, on main's word. **Landing is not running:** production's registry top is 1023 (R1) and nothing in 1239-1252 has executed there. **Amended 2026-12-09 10:26 EET, before landing, on main's instruction:** every production figure in this file now cites a read in the block immediately below (R1-R7), and every row with no rollback file states its reason - one deliberate (1247), five gaps (1239, 1240, 1241, 1242, 1246).

**Production reads: every production figure in this file cites one of these and nothing else.** The ledger describes the tree; the tree is not the database. A figure with no read behind it is a guess with a date on it, and the 56-versus-65 confusion is what happens when the two get written in the same voice.

- **R1** - 2026-12-09 09:03-09:09 EET, production `bttnlkmwhorjamzemwda`, SQL editor: `select jsonb_build_object('n',(select count(*) from supabase_migrations.schema_migrations),'versions',(select jsonb_agg(version::text order by version::text) from supabase_migrations.schema_migrations)) as r;` -> **585 rows, 581 distinct numbers, high-water 1023**; versions at or above 1000 present: 1000, 1001, 1014, 1022, 1023; `906` has no row at all.
- **R2** - 2026-12-09 09:10:48 EET, same project: `select jsonb_build_object('pos_sales_total',(select count(*) from public.pos_sales),'pos_sales_by_status',(...),'platform_commissions_total',(select count(*) from public.platform_commissions),'pc_by_reference_type',(...)) as r;` -> `platform_commissions` **54** (ride 1, order 17, order_driver 15, pos_sale 21); `pos_sales` **20**, every one `voided`.
- **R3** - 2026-12-09 09:17:58 EET: `select jsonb_build_object('total',(select count(*) from public.products),'null_stock',(...),'zero',(...),'above',(...),'col_nullable',(...),'col_default',(...)) as r;` -> **15 products: NULL 0, zero 3, above 12**; `stock_quantity` nullable YES, default `0`.
- **R4** - 2026-12-09 09:20:12 and 09:20:58 EET: the generated 38-hole presence check. **The statement is reproduced in full in Appendix A at the end of this file** (md5 `55199bc7a90bf9af67aa3987f437585e`, 195 lines) so it can be re-run without the keeper's workspace -> **38 holes, 22 all objects present, 11 nothing present, 5 partial, 174 objects checked**; per-hole `721:0/2 788:0/3 790:1/33 791:3/17 794:1/1 796:0/1 797:2/2 798:2/3 803:15/17 830:2/2 835:1/1 837:2/2 851:0/4 854:0/3 855:0/10 856:13/13 858:1/1 861:0/2 864:0/1 865:1/4 872:1/1 873:1/1 874:1/1 875:0/2 876:0/12 879:2/2 880:1/1 885:0/3 887:2/2 892:4/4 894:2/2 896:2/2 898:2/2 900:1/1 903:1/1 907:9/9 910:5/5 917:1/1`. Part 2, 09:22:27 and 09:22:57 EET: 19 checks, 18 present, the one absent being 860's `admin_region_assignments.scope` default.
- **R5** - 2026-12-09 10:23:27 EET: `select jsonb_build_object('exists', to_regprocedure('public.wallet_refund(uuid,numeric,text,text,uuid)') is not null, 'any_function_named_wallet_refund',(...),'owner',(...),'proacl_is_null',(...),'acl',(...aclexplode...),'wallet_credit_acl',(...aclexplode...)) as r;` -> **`wallet_refund` does not exist** - no function of that name at any signature; `_wallet_credit` ACL = `postgres` EXECUTE, `service_role` EXECUTE, nothing else.
- **R6** - staging `adcgqoccrgauqdoplsgg`, 2026-12-07 14:46 EET and re-read 2026-12-09 09:13 EET, identical. Statement, verbatim:
  ```sql
  select jsonb_build_object(
   'n',(select count(*) from supabase_migrations.schema_migrations),
   'versions',(select jsonb_agg(version::text order by version::text) from supabase_migrations.schema_migrations),
   'probe_757',(select count(*) from supabase_migrations.schema_migrations where version::text like '757%'),
   'probe_789',(select count(*) from supabase_migrations.schema_migrations where version::text like '789%'),
   'probe_803',(select count(*) from supabase_migrations.schema_migrations where version::text like '803%'),
   'probe_849',(select count(*) from supabase_migrations.schema_migrations where version::text like '849%'),
   'probe_851',(select count(*) from supabase_migrations.schema_migrations where version::text like '851%'),
   'probe_1000',(select count(*) from supabase_migrations.schema_migrations where version::text like '1000%'),
   'probe_1023',(select count(*) from supabase_migrations.schema_migrations where version::text like '1023%')
  ) as r;
  ```
  -> **263 rows, 262 distinct, top 877**; 803 present; 757, 789, 849, 851, 1000 and 1023 absent.
- **R7** - 2026-12-09 09:09 EET: 11 active cron jobs, all `succeeded`; `driver_commission_accounts` 0, `driver_wallet_notices` 0. **The statement text was not retained**, so R7 is a recorded figure and not a re-runnable read - flagged rather than dressed as one. It will be replaced by a fresh read carrying its own statement on the next production lease, and until then a row citing R7 is citing a number nobody can re-derive.
- **R8** - 2026-12-07/08 EET, the 749 marker sweep: **figures only** - 19 function bodies on production and 15 on staging carry the `749:` marker. **The statement text was not retained**, so R8 is a recorded figure and not a re-runnable read, and it is listed here rather than stretched over R1-R7, none of which produced it.

**The rule, and what it covers.** A row, and any claim about the current state of production, cites the read that produced it. A dated figure in the narrative is a historical observation: it must carry its date, and it may stand without an R id, because the date is its provenance. A figure with neither an R id nor a date is the defect in this file - not a fact about production. **And a tree figure is a current-state claim of the same kind as a row:** master's sha, the numeric top and the next free number are re-read at the moment of cutting, and the sha they were read at is printed next to them. A date is the author's word for when a line was written; it is not evidence that anything was read. **And a diff stat is a current-state claim of the same kind:** an insertion or deletion count is a fact about a range, so the row carries the range it was measured over. The same change reports +164/-13 against its own parent, +165/-13 against the base it merged from, and 178 as the total-changed column the diffstat prints - three numbers for one edit, and only one of them means what a row needs it to mean.

*Previously: v108, 2026-12-09 08:11 EET. Supersedes v107. **1237 landed, with its test.** Master is `a99a6477` ("Merged by Delwaqty CI lane", 08:10:20 EET = 06:10:20Z) and the numeric top measured off the tree is **1237**. Landed: `1237_obligation_reminder_sweep_scheduled.sql` (blob `7ae61d1a2`, 173 lines), `rollback/1237_obligation_reminder_sweep_scheduled_rollback.sql` (`8980d0671`, 105) and `tests/1237_obligation_reminder_sweep_scheduled_test.sql` (`017b8f5c3`, 112) - **the one of the three tonight that came with a test**, which is worth noting beside 1235 and 1236 having none. The merge added nothing else. **Still alive above 1237:** 1239-1251 (#1251's block), 1252 (1226), 1253 and 1254 (mine). 1238 stays unused; next free is 1256. **The top has moved twice in the last half hour** (1234 -> 1236 -> 1237), which is why the rule is to read it at the moment of cutting and name the sha and the top in the answer rather than carrying a line forward.

*Previously: v107, 2026-12-09 08:03 EET. Supersedes v106. **v106 recorded 1237 as dead. That was my arithmetic error, and this version corrects it.** The numbers on the page: master `6ef5429ee`, numeric top **1236**; the file is **`1237_obligation_reminder_sweep_scheduled.sql`**; **1237 > 1236**, so it sits one above the top and the applier accepts it - a number dies when it is at or below the top, and 1237 is not. The file is on `cron/1225-obligation-reminder-sweep` at `9112704c` ("Merge master (6ef5429ee...) into 1225: re-read against the new top before the verdict", 07:56:28 EET), and #1346 is green on everything except Test and waiting on that verdict. **1237 is ALIVE, held by #1346, and is the number that lands next.** It is not allocated to anything else and 1256 is not its replacement. What went wrong in v106, stated so it is not repeated: I compared the number against the merge that *followed* it (1236 landing) instead of against the top, and then wrote the conclusion without the subtraction. **Two facts to keep from v106 that were right:** 1235 and 1236 both landed with **no test file**, and a grants-and-revokes migration with no test asserting the grants are gone is a change that reports a state nothing checks - noted, not acted on. And 1236 is the 906 carry, so **the revoke exists as a file and not yet as an executed state**; 1236 landing does not change production until 1236 runs.

*Previously: v106, 2026-12-09 08:02 EET. Supersedes v105. **v106 is superseded in one respect only: its 1237 entry is wrong.** **1235 and 1236 landed, and 1237 died under them.** Master is `6ef5429ee`; 1235 landed first (`b94b50495`) and 1236 second (`6ef5429ee`), so **the numeric top is now 1236**. Landed: `1235_merchant_insurance_refusals_report_failure.sql` (blob `d8a2ffc68`, 159 lines) with `rollback/..._rollback.sql` (`fc05ae135`, 67), and `1236_references_trigger_client_surface.sql` (`d576b2d4d`, 748) with `rollback/..._rollback.sql` (`504fa709f`, 416) - no test file came with either. **1237 is VACATED: it was allocated to #1346's file (the 1225 reminder sweep) at 07:13 and is now below the top, so it can never apply.** The file is re-cut above 1252 and the number is a dead hole. **What survives:** 1239-1251 (#1251's block), 1252 (1226), 1253 and 1254 (mine), all above 1236; **next free is 1256.** **And the 906 story moved:** 1236 is the 906 carry, so the REFERENCES and TRIGGER revoke that 906 could never deliver now exists under a number that can apply - but it has not run on production, so the grants are still live there until it does. That is the fact to keep, not the file's existence.

*Previously: v105, 2026-12-09 07:20 EET. Supersedes v104. **1206 is superseded, not revived, so 1238 is not used and the block is 1239-1252.** Master's 906 already carries the revoke: `906_references_trigger_client_surface.sql:383` runs `REVOKE REFERENCES, TRIGGER ON TABLE %I.%I FROM anon, authenticated` across the public surface and the file also handles the default ACLs, so 1206 would deliver nothing - and 1206's own postcheck asserts zero remaining, which cannot pass on a tree where 906 has run. So **1206 is VACATED as superseded**, **1238 is unused and is not allocated to anything**, and the block stays **1239-1251 for #1251's thirteen** and **1252 for 1226**. **And the fact a later reader needs about 906:** it is on master and **has never run on production**, so the REFERENCES and TRIGGER grants it revokes are still live there. That is now the only remaining reason to care about 906, since 1206 is gone - the revoke exists as a file and not as an executed state. **Confirmed at cut time, per the rule:** 1239-1252 measured against master `e42e0505d` (top 1234), read at 07:20 EET; nothing in that block is at or below the top, so nothing died.

*Previously: v104, 2026-12-09 07:18 EET. Supersedes v103. **The three dead allocations are re-cut, and the rule that killed them is now a rule.** Main allocated, at 07:17: **1253 <- 1231** (inventory-trigger, mine), **1254 <- 1232** (NULL-stock, mine), **1255 <- 1233** (the admin lane's payout-usage file; that lane is stood down and its branch parked, so nothing is cutting it and the number is recorded here rather than held open). Order kept: the trigger that opens an uncounted product at zero before the constraint that stops NULL arriving at all. **Next free is 1256.** **And the standing rule, adopted from this ledger's own argument:** **a number is confirmed at the moment of cutting, not at the moment of agreeing** - a lane asking for a number gets an answer read from master's top at that moment, with the sha and the top named in the answer, and any number agreed earlier is re-checked at cut time and reported dead before the file is written rather than after. **Second rule, which keeps the block alive:** **merges land in ascending number order** - nothing lands above a lower number still in flight, because the higher merge kills the lower one. 1235-1252 stay as allocated: all of it is above 1234, and it survives as long as the merges go up in order.

*Previously: v103, 2026-12-09 07:17 EET. Supersedes v102. **1234 landed, and three allocations died with it.** Master moved again, to `e42e0505d` ("Merged by Delwaqty CI lane", 07:15:44 EET), carrying the money-chain file renumbered from 1229 at merge: `1234_order_refund_invariant.sql` (blob `3f7ec4f26`), `rollback/1234_order_refund_invariant_rollback.sql` (`9e714b582`) and `tests/1234_order_refund_invariant_test.sql` (`d4c2948af`) - the same three blobs the branch carries, so the renumber moved the names and nothing else. **Master's numeric top is now 1234.** That kills three allocations made in the previous twenty minutes: **1231 and 1232 (mine, allocated 06:02) and 1233 (the admin lane's, allocated 06:05) are all below the top and VACATED** - a file at any of them would be refused by the applier while it reported success. They are re-cut above 1252, and no number is allocated for that until main names it. **1235-1252 stay alive**, because all of them are above 1234: 1235-1237 the three renumbered PRs, 1238 the 1206 security fix, 1239-1251 #1251's ordered block, 1252 the 1226 fix. Also in the merge, and not mine to judge: `supabase/tests/1166_wallet_credit_requires_reference_test.sql` was edited (+32/-11) inside it.

*Previously: v102, 2026-12-09 07:14 EET. Supersedes v101. **The whole nineteen are revived, not three.** Main allocated the remainder at 07:13: **1235 <- 1209, 1236 <- 1210, 1237 <- 1225, 1238 <- 1206** (public references revoked; security, so it goes first of the remainder), **1239-1251 <- 1211-1223 in order and contiguous, one block, on #1251**, and **1252 <- 1226**. **No ref in this clone claims any of 1238-1252**: the scan of every pushed ref at 07:12 EET (`git for-each-ref refs/remotes/origin`, fetched `--all --prune`) found exactly one migration numbered 1231 or above anywhere off master, the admin lane's `1233_admin_payout_usage.sql`. The limit is the same one that applies to 1235-1237 and is stated rather than buried: a branch deleted on the remote, or a fork, does not appear as a ref here, so the claim is about this clone and not about the world. **The nineteen, counted:** fifteen files still need numbers after 1235-1237 and 1234 are taken - 1206, the thirteen, and 1226 - and they are exactly 1238 through 1252, which is why the block is contiguous. **Nothing above 1252 is allocated and nothing further is allocated without main's word.** The block's ordering is the property that matters: the thirteen are an ordered set, so they take contiguous numbers in order or the order the block depends on is lost.

*Previously: v101, 2026-12-09 07:13 EET. Supersedes v100. **Three numbers allocated above the top, three numbers vacated, and a dead set that is larger than the three.** **1235, 1236 and 1237 are allocated** to the three stranded PRs - #1344 at 1209, #1347 at 1210, #1346 at 1225 - each of which sits below master's top of 1230 and would be refused by the applier while it reported success. All three numbers are free: a scan of every pushed ref in this clone (`git for-each-ref refs/remotes/origin`, fetched `--all --prune` at 07:12 EET) finds exactly **one** migration file numbered 1231 or above anywhere off master - the admin lane's `1233_admin_payout_usage.sql` - and 1231, 1232 (mine) and 1234 (the money chain's, not yet on a ref) are already spoken for. Nothing in this ledger and nothing on any ref claims 1235-1237. The pairing above is the ascending one; the parent names the final pairing and this file records it. **1209, 1210 and 1225 are VACATED, not filled** - dead holes, not unbuilt work. **And the same scan says the dead set is nineteen files, not three:** every file numbered 1200-1229 that is not on master is a number production would refuse today - 1206 (`fix/1206-public-references-revoked`), 1209, 1210, 1211-1223 (`lane/1131-1139-pos-stock`, #1251's thirteen, now dead for the third time), 1225, 1226 (`cashier/1120-payment-sum`) and 1229 (`lane/1229-refund-invariant`, becoming 1234). Renumbering three of them does not revive the other sixteen, and that is the fact to carry into whatever is decided next.

*Previously: v100, 2026-12-09 07:02 EET. Supersedes v99. **1234 is allocated to the money-chain lane, and 1229 is dead.** The refund-findings migration was cut as 1229 at 05:15, when master's top was 1208; 1230 landed at `5133fc71d`, so 1229 now sits below the top and is a number production could never apply once 1230 deploys - the applier refuses at or below the registry high-water and reports success. It is renumbered to **1234**, above my 1231 and 1232, above the admin lane's parked 1233, and it takes nothing anyone is holding. **1229 is not recycled:** the gap stays, per the rule this file carries, and 1229 is not to be given to anything. **1235 upward is free** and is where my lanes ask next. **And the attribution sentence, recorded because it will be needed later:** merge `5133fc71d` is **#1348**, carrying the 1230 migration, its rollback, its test and six dart/l10n files for the member drawer; the money-path suite's harness permission failures were **not** in it - they are in **#1360**, a different branch, not merged. Nothing in this version moves 1231, 1232 or 1233.

*Previously: v99, 2026-12-09 07:00 EET. Supersedes v98. **1230 landed.** Master moved from `bd37fedf0` to `5133fc71d` ("Merged by Delwaqty CI lane") and the admin lane's `1230_verification_reversal_reason.sql` came with it, plus its rollback and its test - blobs `4e2634311` (migration, 199 lines), `c8e27e5ca` (rollback, 112), `d7ec1fdfb` (test, 307). Master's numeric top is now **1230** and the lowest allocatable number is **1231**; my 1231 (inventory-trigger) and 1232 (NULL-stock) are unchanged, both still above it, and nothing else in the 1231-1233 block moved. **The two defects that held this file in CI are in its own commits, which is the part worth recording:** `5a3b10f8e` "1230 test: cast every uuid literal, and the NULL in the grants union" and `8bc8953db` "1230 test: max(jsonb) does not exist; take the value from the one row" - a uuid/text cast inside a fixture and `max()` over jsonb, both execution errors no parser can see, each found by a database in one run. Recorded here because the question "where could a lane have run this before opening a pull request" was asked in the same hour, and any answer has to explain why a parse-based check would not have caught either.

*Previously: v98, 2026-12-09 06:05 EET. Supersedes v97. **1233 allocated to the admin lane by main's decision at 06:05**, for `1233_admin_payout_usage`: `admin_list_payout_requests` gains `used_today`, `daily_limit`, `per_request_limit` and `remaining_today`, computed from 1023's `_payout_daily_used` and its limit functions rather than copied. Confirmed free across every ref before recording - no commit on any ref adds a file at 1233 - and the bundle is with CI, so if the read ever shows it taken the lane is told the same day rather than the number being moved. **And the 1055 answer, recorded because three assertions are about to be judged on it:** no `1055_*` file exists on master, and master's numeric top is 1228, so one could never run; three refs carry one - `lane/payout-cap-on-row` at `d24df1f12` (2026-12-08 10:05, blob `72766f30`), and `lane/1080-payout-fixture` and `mig/1013-payout-debit`, whose heads are now master merge commit `698584352` and carry the older blob `8593c706`. That file re-emits `admin_list_payout_requests` with a per-row `daily_remaining` derived from `_payout_daily_limit()` minus `_payout_daily_used(merchant, request)`. **On master today the keys `used_today`, `per_request_limit` and `remaining_today` exist nowhere** - the RPC still returns jsonb with `ok`/`code`/`requests` - while 1023 does create both cap functions, so the machinery is there and the per-row usage keys are not.

*Previously: v97, 2026-12-09 06:05 EET. Supersedes v96. **1230 is not mine and never was.** `origin/admin/1230-verification-reversal-reason` has held `1230_verification_reversal_reason.sql` with its rollback and test since `0f0758f31`, 2026-12-08 11:20:53 (head `978b166f9`) - eighteen hours before it was allocated to me. **Earlier is the whole of the claim a number needs**, so the admin branch keeps it and the allocation was the error, not its file. My two files move to **1231 (inventory-trigger) and 1232 (NULL-stock)**, allocated by main's decision at 06:02, designed order kept. **If the admin branch is later abandoned the numbers are not recycled and the gap stays: a hole in the sequence costs nothing, a reused number costs a production migration.**

*Previously: v96, 2026-12-09 05:15 EET. Supersedes v95. **Three numbers allocated by decision, so that no lane picks by arriving first:** **1229** to the money chain lane, one migration covering the two refund findings on todo-01M9CCPRV0TDCMMBQJ2MWHN2A2 and todo-01M9CCPSWSVF197TABR8R1ZPWQ, editing `_finalize_order_cancel`, `admin_review_refund` and 849 in one file because two migrations editing one body is the defect of the night; **1230 and 1231** to my two pending files, both above 1229, **inventory-trigger at 1230 and NULL-stock at 1231**, which keeps the order they were designed in - the trigger that opens an uncounted product at zero before the constraint that stops NULL arriving at all. All three are subject to the floor rule at write time: if the 09:00 registry read shows any of them taken, the lane reports it rather than taking the next free integer. Nothing is cut before that read.

*Previously: v95, 2026-12-09 05:02 EET. Supersedes v94. **The floor is a rule now, not a note about tonight.** Choosing a number is `floor = max(the registry high-water, master's numeric top, the highest number held by any open branch that is expected to land) + 1`, and a number is not yours until it is on master. Master's top alone is not enough and the registry high-water alone is not enough, because a number held on an open branch is spoken for the moment that branch merges - which is how 1170 became 1227 at `b5445d997` and how my 1228 became contested within the hour, since `origin/lane/settle-credits-the-customer` holds `1228_settle_credits_the_customer.sql` (`32a03229e`, #1352) while my NULL-stock fix holds 1228 too. If a branch holding a number is closed or parked rather than merged, the floor is re-derived then, never assumed lower. **Consequence recorded for my own two files:** they are cut above 1228 whether or not #1352 lands, because 1228 is #1352's number until it merges or closes.

*Previously: v94, 2026-12-09 05:01 EET. Supersedes v93. **1227 was taken out from under my own patch.** Master moved to `b5445d997` carrying `1227_two_insurance_switches.sql` (`5b89ce0e5`, "1227: renumber 1170 above master's high-water"), which is the CI lane renumbering 1170. My inventory fix had already been cut, checked and sent as 1227, so **it must not merge as 1227**, and it takes the lowest free number above the top when it is re-cut - 1229 is the candidate and the duplicate detector reports nothing claiming it across all refs. **My 1228 is untouched and still correct**: master's numeric top is now 1227, so 1228 sits above it. The two files therefore stop being adjacent, and the NULL-stock fix (1228) would land *before* the trigger fix (1229); that ordering is safe but is now stated rather than implied by adjacency.

*Previously: v93, 2026-12-09 02:57 EET. Supersedes v92. **Two entries from the CI lane are in, the run rule is written as a paragraph rather than a sentence, and the landed rollback set is counted.** 1207's row now carries the lane's finding: its rollback takes no advisory lock, so an apply can commit between the rollback's body read and its drop - and the file is landed, so it cannot be edited; the fix is forward-only and is todo-01M9C4NAHJPS750FR58FJZJSPM. The count of the landed set: 225 rollback files, exactly one takes the applier's own key (881, line 65), two take a rollback-scoped key that excludes only another run of themselves and still races the applier (1160, 1161), and 222 carry no guard of their own. The run rule now names the target's recorded registry high-water as the thing that decides, and it cites **877** with its date and source (`docs/migration-deployment.md`, verified read-only 2026-11-25) because the lane could not find a source for 1023 as a registry reading. **This ledger does hold a later one**: a production registry read at 2026-12-08 00:27 EET returned versions 1000, 1001, 1014, 1022 and 1023, high-water 1023 - it is recorded here with that date, and the 09:00 read re-measures it before anyone quotes it again.

*Previously: v92, 2026-12-09 02:47 EET. Supersedes v91. **The top moved and 1208 is no longer mine.** Master is `b5ce1af80`, its numeric high-water is **1208**, and that 1208 is `1208_deliveries_view_party_mask.sql`, landed by the CI lane (`fd8d3c000`), not the 1208 I had parked for the #1174 ride. **A number is a claim about when a file runs, so a number another lane has landed is theirs** - my parked file needs the lowest free number above 1208 when it is re-cut, and it must not be 1208. #1251's thirteen (1211-1223) are still **not** on master: 0 files in that block at this head. 749 is in the tree, which is what the 09:00 read tests against production. 1207 is LANDED and unrun, as v91 recorded.

*Previously: v91, 2026-12-08 11:34 EET. Supersedes v90. **1207 is LANDED and still unrun.** #1330 merged as `9faa2c64`; master is `1d1186f3` and its numeric high-water is 1207, which is #1330's pharmacy merchant-type migration. The row's landed column was wrong for eleven minutes and is corrected here, and the deploy backlog keeps 1207 in its list, because a file in the tree that has not run on production is a different and more useful fact than a file that has not landed - the block's own sentence, "a merge on master moves the tree top and moves nothing else", was right while the row had not caught up with it. **#1251 renumbered a second time and sits at 1211-1223 at head `28c22f2f`**; the range is unchanged, the head moved, and the security lane verified the three REVOKEs at `1211:241-243` and that the only ACL-adjacent change is comment text naming the new numbers. **And 1225 no longer only schedules the sweep: it fixes it** - the 879 body selected an open obligation, wrote the reminder from that snapshot and stamped by id with no lock between, so a settlement committing in the middle reminded a captain about money already paid. 1225 now replaces the body WHOLE (879 defines the function once, plainly, no `EXECUTE replace()`) under a three-anchor count guard, locking each row `FOR UPDATE OF o SKIP LOCKED` before the insert and rechecking `status = 'open'` at the stamp, counting only rows it actually stamped; its rollback restores 879's body verbatim and only when the locking version is what is live.

*Previously: v90, 2026-12-08 11:31 EET. Supersedes v89. **1227 is re-cut with the zero row and 1228 is cut, and between them they close a money hole that was not in either original brief.** The order path's stock guard skips entirely when `products.stock_quantity` is NULL, so an uncounted product was sellable without limit - the invented fifty in `product_inventory` was never the gate, because the order path does not read that table. 1227 opens an uncounted product at zero rather than at fifty or at nothing (zero is visible, countable and false on the badge; absent removes the only screen where a merchant could count it). 1228 backfills every NULL to 0 and adds a BEFORE INSERT OR UPDATE trigger that turns a NULL into 0, so the state the guard misreads cannot arrive from any writer. Neither file edits the guard's text: `create_order` has been re-emitted by sixteen files and 788 composes its body with `EXECUTE replace()` over runtime text, so the applied body is not any single file's text and a one-line replace against a guess is the failure this ledger records twice.

*Previously: v89, 2026-12-08 11:28 EET. Supersedes v88. **The 1034 inventory half is carried as 1227, and the withdrawal rule is written down.** Number 1227 was chosen as the lowest free number above 1207 after ruling out 1208-1210 (my own, unlanded), 1211-1223 (#1251's rename), 1224 (shift-identity), 1225 (obligation sweep), 1226 (#1216) and 1230 (#1348); 1227, 1228, 1229 and 1231-1233 were each checked against every local ref and against the head trees of the 98 readable open pull requests, and 1227 is the lowest of those with no claim on it.

## A WITHDRAWAL IS A CLAIM ABOUT EVERY LINE OF THE FILE IT WITHDRAWS

`1741ddf4d` withdrew 1034 because "1089's 1116 carries it". That sentence was true of the admin-scope half and silently false of the inventory half, which is why the defect below is live on master today. **A commit message only has to be right about one line of the file it removes, so a withdrawal that is right about one half reads exactly like a withdrawal that is right about all of it.** The check that would have caught it is the one this ledger is for: the number a file carried does not die with the file, and the work it did has to be findable afterwards.

*Previously: v88, 2026-12-08 11:26 EET. Supersedes v87.

## PINS - WHAT THEY ACTUALLY COMPARE

Asked because renaming 1120 to 1226 inside a function body's comments left the body the same length (44315) while its md5 moved from `fa844efa` to `1a907afd`: a length-only check would have certified a changed body. Scanned the whole tree on master `1d1186f31`.

**Every body pin compares a digest.** 64 files under `supabase/migrations` carry at least one pin, and each compares `md5(prosrc)`, `md5(pg_get_functiondef(...))` or `md5(pg_get_viewdef(...))` - a digest of the thing being claimed. Rollback files do the same. **No pin in this tree compares length alone**, and none compares `md5 = X OR length = N`, which is the shape that would let a right-length wrong-content body pass; that search was run explicitly and returned nothing in `supabase/`.

**Three sites carry a digest and a length together, and all three require both**: 1115, 1115's rollback, and 1169's rollback (`md5(prosrc), length(prosrc)`; 1169 refuses on `md5 <> '2cfecb8e...' OR length <> 158`, a conjunction of refusals). 1115 goes further: it refuses to pin at all on a non-UTF8 database, because `length(prosrc)` is a character count only on UTF8 and its body carries 68 non-ASCII bytes of Arabic in its error text. A pin checked on the wrong encoding fails for the wrong reason, and that guard is a checker knowing something its author might not.

**The `(length(v_def) - length(replace(v_def, anchor, ''))) / length(anchor)` family is an occurrence count, not a length pin** - 566, 569, 573, 603, 617, 872, 875, 878, 909, 1175 and my own 1209 and 1225. It answers "does this text appear exactly once", which is content, and it is the reason a one-line `replace()` rewrite is safe: the count is what stops a rewrite that matches twice or not at all.

## CARRIES AND REPLAY GUARDS - THE RULE

**A replay guard is a no-op only where the earlier number did not run. Where it did run, the guard refuses - correctly, for its own file - so a carried body inherits a refusal it did not intend.** Every carry has this shape and the next one will too.

The premise that needed narrowing: 906 has never run on a production-shaped database where it sits below the registry high-water, but **it runs in every CI chain build** - the chain builds in numeric order from the tree, applies 906 itself hundreds of files before 1210, and 906 completes. That pass is the first real evidence the revoke works, and it is worth more than the red it produced. Ruling on 1210, from the parent: **a completed 906 marker becomes a no-op with a line saying so; a half-finished marker still refuses.** 1210 has never applied anywhere, so the edit is safe there.

## 1034 - THE WORK MERGED AND IS ON NO FILE

Not bookkeeping. #1034's head `3e9781505` **is an ancestor of master** (`git merge-base --is-ancestor` rc 0), so the PR merged; its migration was then renumbered 1034 to 1116 (`7d3378630`, "#1202 keeps 1034") and the file was withdrawn from master by `1741ddf4d` ("sec: withdraw 1034, the admin scope guard, because 1089's 1116 carries it"). The admin-scope half is carried elsewhere. **The other half is carried nowhere**: master's `auto_sync_product_inventory()` exists only in `000_baseline.sql`, no migration replaces it, the trigger `trg_auto_sync_product_inventory` is never dropped, and the baseline body still runs `COALESCE(NEW.stock_quantity, 50)` - a product opening with fifty units nobody counted. #1034's fix (refuse the row when `merchant_id` or `stock_quantity` is NULL) is on no file under `supabase/migrations`, `supabase/rollback` or `supabase/tests`. A live defect whose fix merged and then left with the withdrawal. **Carried as 1227** (`1227_auto_sync_product_inventory_no_invented_stock.sql` + rollback + test, patch sha256 `c8181d3ded0c91927dbecc23531de1c10e229a904f0d2bae8c9fe2f1a00b50c5`, local, not pushed).

## THE DEPLOY BACKLOG - the honest answer to "is it live"

**Eighteen numeric migrations are on master and have certainly never run on production**, re-read at 2026-12-09 07:00 EET on master `5133fc71d` (`git ls-tree -r --name-only origin/master supabase/migrations`: 457 files, 23 numeric) against production's recorded registry top of 1023:

    1035, 1057, 1115, 1150, 1160, 1161, 1166, 1168, 1169, 1171, 1174, 1175, 1190, 1207, 1208, 1227, 1228, 1230

The earlier read of this block, at 2026-12-08 11:19 EET, held fourteen and stopped at 1207; 1208, 1227, 1228 and 1230 have landed since. **The 1023 here is this file's own production read at 2026-12-08 00:27 EET, not a measurement taken now**: if the 09:00 read returns a higher high-water, this list shrinks to the numbers above that figure and nothing else in the entry changes.

That list, not the high-water, is the number to quote when someone asks whether the money-path work merged overnight is live. It is not: none of it has run anywhere production has run. A merge on master moves the tree top and moves nothing else.

**The other 434 files are outside this question and this sweep did not cover them.** Master has 457 migration files and only 23 carry a numeric version; the rest are versioned by file stem, so "at or below the high-water" is not a predicate that applies to them at all. Their state is answerable only from the registry's row names, which this file records as a count (295 non-numeric rows) and not as a list. Nobody should read the backlog block above as covering them.

**The 877-versus-1023 question changes no verdict at either end.** A file at or below 877 is refused under both readings and a file at or above 1024 is above both; only the 878-1023 band is decided by that read, and master has no numeric file in it. The read still matters for the registry's rows, not for the high-water.

## DEAD ON ARRIVAL - open PRs carrying a migration at or below the tree top

Read 2026-12-08 11:19 EET from the pull request listing, then **corrected at 11:22 on the merger's live read**: #1020, #1034 and #1040 had already merged (12-07 at 00:43, 04:08 and 06:21) and the listing showed them as open. Eleven remain, and the method rule that came out of it is now this file's: **a merge state comes from the pull request record for the number being acted on, never from a listing.**

    #1335 1055   #1240 1119   #1216 1120   #1242 1121   #1220 1122   #1243 1127
    #1244 1129   #1269 1141   #1271 1142   #1284 1150   #1323 1173

Nothing numbered above 1207 merges until these are in, because #1251 raising the top to 1223 kills all eleven at once.

## THE LANDED ROLLBACK SET - 225 files, one guard

Counted 2026-12-09 against master `b5ce1af80`: 225 files under `supabase/rollback/`. Exactly one takes the applier's key as
its own guard, `881_carries_837_shift_float_correction_rollback.sql` line 65. Two take a lock as their own guard but on a
rollback-scoped key - `hashtextextended('rollback:1160_locked_wallet_can_still_sell', 1160001)` and
`hashtextextended('rollback:1161_pull_tombstone_strictly_after_cursor', 1161001)` - which excludes only another run of the
same rollback and still races the applier, and is worse than no lock because it looks like ordering. The other 222 carry no
guard of their own; where they contain advisory locks those are inside function bodies they re-emit, on application keys
(merchant id, merchant plus idempotency, uid plus idempotency, checkout_group, referral_free, submit_suggestion, staff_id),
and none of those keys is the applier's. All 225 are landed, so none can be edited. **This is a known weakness of the landed
set, counted, not a repair list.** Method: text scan of the files on master, so a lock taken through a variable would be
missed - it undercounts rather than overcounts.

## THE FLOOR - how a number is chosen

**`floor = max(the registry high-water, master's numeric top, the highest number held by any open branch that is expected to
land) + 1`.** All three terms, every time. A number is not yours until it is on master: a branch that holds one has spoken
for it from the moment it merges, and the merge can happen between the moment you choose and the moment yours lands. Two
things this rule exists to stop, both observed on 2026-12-09: 1170 was renumbered into 1227 at `b5445d997` while 1227 was
already allocated to another lane's patch, and 1228 was held by both `origin/lane/settle-credits-the-customer` (#1352) and a
NULL-stock fix cut the same night. A branch that is closed or parked rather than merged does not lower the floor
retroactively; the floor is re-derived at that point and said out loud.

**A number is confirmed at the moment of cutting, not at the moment of agreeing.** Adopted 2026-12-09 07:18 EET after the fourth number in one night died under a lane within an hour of being allocated - 1227, 1228, 1230, then 1231/1232/1233 together when 1234 landed at 07:15:44. So: a lane asking for a number gets an answer read from master's top at that moment, with the sha and the top named in the answer; and any number agreed earlier is re-checked at cut time and reported dead *before* the file is written, not after. **And merges land in ascending number order** - nothing lands above a lower number still in flight, because the higher merge kills the lower one.

## DO NOT ALLOCATE BELOW 1208

**1208** - master's highest numeric migration version at `b5ce1af80` (2026-12-09 02:47 EET): `1208_deliveries_view_party_mask.sql`, the CI lane's, landed in `fd8d3c000`. A lane picking a number reads this and beats it.

**Updated 2026-12-09 10:36 EET: the top is 1256** (`1256_qr_shortfall_insurance_closed.sql`, blob `1724a8528`, 299 lines, added by `c1e497203` 10:03:08 EET, landed on master `661cb9873` at 10:32:28 EET). **Allocatable now is 1257 and up, and only on main's word.** 1253, 1254 and 1255 are dead holes; 1238 is unused. _Superseded figures: the top was 1252 at 09:27 EET, and 1237 at 08:11 EET._ **Updated 2026-12-09 09:27 EET: the top is 1252** (`1252_pos_sync_payment_sum.sql`, landed at `3ac1be473`, and 1239-1251 landed in the same merge). **Allocatable now is 1256 and up, and only on main's word.** 1239-1251 and 1252 are LANDED; 1253 and 1254 are mine, above the top and held - neither lands; 1255 is the admin lane's and above the top. _Superseded figures: the top was 1237 at 08:11 EET._ **Updated 2026-12-09 08:11 EET: the top is 1237** (`1237_obligation_reminder_sweep_scheduled.sql`, landed at `a99a6477`). **Allocatable now is 1256 and up, and only on main's word.** 1231-1233 died at 07:15:44 and are re-cut at 1253, 1254 and 1255; 1234, 1235, 1236 and 1237 are landed; 1238 is unused; 1239-1251 are #1251's ordered block; 1252 is the 1226 fix; 1253 and 1254 are mine; 1255 is the admin lane's; and 1206-1233 are dead holes that are not to be reused. **A number dies at or below the top, not when a merge lands above it** - 1237 above 1236 was the worked example, and it has now landed. _Superseded figures: 1236 at 08:03 EET._ (`1236_references_trigger_client_surface.sql`, landed at `6ef5429ee`; 1235 landed at `b94b50495`). **Allocatable now is 1256 and up, and only on main's word.** 1231-1233 died at 07:15:44 and are re-cut at 1253, 1254 and 1255; 1234, 1235 and 1236 are landed; **1237 is alive at one above the top and is held by #1346**; 1238 is unused; 1239-1251 are #1251's ordered block; 1252 is the 1226 fix; 1253 and 1254 are mine; 1255 is the admin lane's; and 1206-1233 are dead holes that are not to be reused. **A number dies at or below the top, not when a merge lands above it** - 1237 above 1236 is the worked example. The 1208 in this heading is history; the rule it states is not.

**The run rule is the target database's recorded registry high-water, not master's newest file.** `tool/apply_migration.py` refuses a version at or below the high-water it reads from `supabase_migrations.schema_migrations`, so a file numbered above every open head but at or below the target's own record merges, reports success and never runs; that is how 906 and the other ten dead migrations came to exist. The production registry figure this tree records is 877, verified read-only against the live management API on 2026-11-25 (`docs/migration-deployment.md`), while master was at 945 on that date and at 1208 on 2026-12-09. A later production read at 2026-12-08 00:27 EET returned 1000, 1001, 1014, 1022 and 1023, high-water 1023; that is this ledger's own reading, dated here, and the 09:00 read re-measures it before it is quoted again.

**This figure goes stale the moment a PR merges.** It is a read with a timestamp, not a guarantee: the tree top moved three times this morning (1190, then 1207). If the date above is older than the last merge you know about, read the tree again - `git ls-tree --name-only origin/master supabase/migrations | sed 's#.*/##' | grep -E '^[0-9]{4}_' | cut -d_ -f1 | sort -n | tail -1` - and correct this line in the same breath.

**1225 stands for the reminder sweep** (`1225_obligation_reminder_sweep_scheduled.sql` + rollback + test, patch sha256 `938547c64dea71181d3c4e042360c22a1a6fc09db678f114f43da38bc1a1ba14`, cut at 11:17 and byte-identical after a round trip through 1226 and back). **#1216 takes 1226** - its migration is `1120_pos_sync_payment_sum.sql` and 1120 is below the top, so it cannot install on production as it stands; the renumber is the parent's allocation after 1225 was already cut here.

**1181 is a LOCAL HANDLE, not an allocation.** The admin panel lane's `1181_verification_reversal_reason.sql` carries the provisional-number note in all three files and is re-cut above the top at merge, so the number it ships as is the merger's to assign at that moment. This file records the handle and nothing more; a row here is not a claim on 1181 as a shipped number, and 1181 must not be treated as reserved.

*Previously: v85, 2026-12-08 11:17 EET. Supersedes v84. **#1251's thirteen are renamed 1211-1223, and 1224 and 1225 are allocated, because 1207 landing made every one of them a claim that it will never run.** 1193-1205 sat above 1190 and below 1207 was not there yet; #1330's 1207 merged and the tree top moved past all thirteen. A number below the top is not a smaller number, it is a statement about the future that is false: the applier reads the target registry's high-water, refuses anything at or below it, and reports success. The thirteen keep their order and their files, offset by 18. **1224** is the shift-identity fix on 1142's body. **1225** is the captain obligation reminder sweep - 879:75 defines `_obligation_reminder_sweep()` and nothing has ever called it, so a captain is never warned before his cash window closes and never told it has passed.

**The rule this file exists to make impossible, stated where it will be read:** *a migration's number is a claim about when it runs, so a number below the current top is a claim that it will never run.* Every row below is either above the top or marked RELEASED; a number in the window between the registry's high-water and the tree's top is the one place a file can look scheduled and be dead.

**And the consequence for three of my own numbers, recorded rather than left to be discovered:** 1208, 1209 and 1210 now sit below 1211-1223. If #1251 lands before them, all three are refused and report success. They land first, or they are re-cut above 1223 at merge - the same treatment 1207 itself got.

*Previously: v84, 2026-12-08 11:14 EET. Supersedes v83. **1181 is reserved, and the reservation is not a filename.** The admin panel lane takes 1181 for `decide_user_verification` - a reason required when a rejection is overturned, and `prior_status`, `prior_rejection_reason` and `reversal_reason` in the `VERIFICATION_DECIDED` audit payload - after checking 1,310 remote refs and finding no tree claiming it. The row says the thing that matters more than the reservation: **master's top is 1207, so a file that lands as 1181 is below the high-water and will never run on any database already at 1207.** The reservation holds the number; the file is re-cut above the high-water at merge, which is how 1207 itself arrived. **Two numbers the parent believed were on this list were not on it**: 1178 has no row anywhere in v83 - it was renumbered to 1207 at merge and the ledger was never told - and 1179 has no row either. Both now do, as facts with a date, not as allocations. Also recorded: 1207 LANDED at `1d1186f31`, and 1208, 1209 and 1210 as ALLOCATED with their patches local and not pushed. Nothing is claimed here that a tree does not carry.

*Previously: v83, 2026-12-08 09:39 EET. Supersedes v82. **The pos_stock series is renumbered above 1190, and four of the numbers it moves were never on this list.** #1251's head `14e8ac4f` now carries 1131-1139, 1176, 1177, 1191 and 1192 as **1193-1205**; the old files are gone from that tree (24 files present, 0 remaining). The patch was cut from `4929c06f4`, sha256 `02eb1ed46dbe6cd85680afa0787d568604ee83310d6decdd4a77938ffab5debb`, 28 files, +517/-517, applied by the merger after a clean `git apply --check` and eight checks.

**Why the move.** Master's tree already carries ten files above 1139 that production has not applied (1150, 1160, 1161, 1166, 1168, 1169, 1171, 1174, 1175, 1190), so the next deploy of master takes production's high-water from 1023 to 1190 in one step and the applier then refuses every file at or below that line. 1191 and 1192 could not stay where they were: both declare `requires 1177`, which became 1203, and a file numbered 1191 would be applied against bodies that are not there.

**Which of the thirteen were allocations and which are facts I am only now recording.** Nine of them - 1131 to 1139 - had rows in this list and are marked SUPERSEDED below. **Four - 1176, 1177, 1191 and 1192 - had no row anywhere in this file**: no allocation, no log entry, no renumbering record. They were allocated by the tree, not by this ledger, which is exactly what the rule "a number not on the list is not allocated" is supposed to prevent and what this list cannot enforce on its own. They are recorded here as tree facts, dated, not as allocations.

**The key of a row is the number, not the filename.** Three rows - 1134, 1135 and 1136 - named files that no longer existed, because the series was renamed under numbers that stayed right. A row keyed by filename goes stale silently; a row keyed by number does not. From this version the filename is recorded as a fact with a date, and the number is the identity.

**The four numbers the CI lane named as missing rows already had them.** Its argument that the
list "failed in the unsafe direction" cited 1000, 1001, 1014 and 1115 as numbers master carried
with no row. In this file they are rows: 1000 and 1001 LANDED, 1014 LANDED at `00f8a8ed1`, 1115
LANDED and added by `4faac6e8`. The claim it quoted was the header of `tool/open_allocations.txt`,
the file it was deleting - a second copy that had drifted, not this one. **That is the case for one
list and against two, and it is why this file now says what it is rather than what it enforces.**

**Two files outside the migration tree moved with the rename and had to**, both number- or filename-keyed: `tool/check_rollback_coverage.py:111` keys its BASELINE exemption by filename (`1136_pos_stock_drop_product_inventory`), and without the re-key the gate went red with `GAP 1198: function admin_purge_demo_merchant is created and never removed` - the check refusing rather than dropping a known-deliberate gap; and `tool/test_chain_holdout_assertions.py` named five of the files by filename. Proof of the substitution: reverse substitution reproduces every original byte in 27 of 28 files, the 28th being a pre-existing fictional fixture (`1199_unregistered_derived.sql`) that the forward pass never touched.

**Staging is not a rehearsal of production any more, and that belongs here rather than in a deploy note.** Staging's registry top is 877 and production's is 1023 (measured 2026-12-08 09:00 EET: production 585 rows, digit high-water 1023; staging 263 rows, high-water 877, and staging has never carried 1023, 1022, 1014, 1001 or 1000. **Both figures were re-measured today as R1 and R6 and came back identical; the 12-08 read that first produced them is not retained as a statement and is not re-runnable.**). Master's next deploy takes production to 1190, which widens the gap to more than three hundred numbers. **The consequence is not that staging is behind - it is that staging is now a second, older database whose data has diverged too** (orders 51 on production against 15 on staging, products 15 against 54, notifications 455 against 135, pos_sales 20 against 11, all measured the same morning). A migration that behaves differently on the two will be discovered on the first one that does, and nothing currently checks for that.

*Previously: v82, 2026-12-08 09:33 EET. Supersedes v81. **The coupon pair landed and the stale reservation is released.** `1168_coupon_remittance_bases.sql` and `1169_coupon_funder_frozen.sql`, each with its rollback and its test, are on master at `ac74b9d99`, brought in by `58a8a2393`; both numbers are spent and both rows are closed. **1148 is RELEASED and free.** It was reserved at 02:56 EET for the coupon funder freeze, the work was renumbered to 1169 before 1148 was ever cut, so 1148 never held a file and never will. Checked at release, not assumed: master carries no file numbered 1148 in `supabase/migrations`, `supabase/rollback` or `supabase/tests`, and `git ls-tree -r origin/master | grep -cE '/(1148|1096)_'` returns 0. **1096 stays claimed** by the superseded `fix/1096-coupon-remittance-bases` branch (PR #1169), which has to be closed rather than merged beside 1168, and 1096 can never run forward in any case because it sits below master's high-water. The renumber-at-merge convention is what made this cheap: the number moved and the work did not have to. Supersedes v81.*

*Previously: v81, 2026-12-08 06:22 EET. **The four checker fixes are cut and the high-water gate is built, and the decision is that
the applier is not touched.** The parent withdrew the earlier direction ("a migration that lands late is applied, not
refused by the high-water gate"): a file numbered 926 landing when the registry is at 1166 genuinely is out of order, and
applying it regardless replaces a refusal we can explain with an assumption we cannot check. The repair is a **CI gate at
authoring time**, which is the same rule stated earlier, not a relaxation of it. Three patches, all local:

| Patch | Bytes | sha256 | Base | Proof |
| --- | --- | --- | --- | --- |
| `rollback-check-two-fixes.patch` | 5,488 | `5ba46503...` | `b2a1e34af` (#1315 head) | dash-pair notice rc 0 to rc 2; row count rc 2 to rc 0; both planted in the tool's own self-test, 32 cases ok; 218 rollback files unchanged at rc 0 |
| `holdout-label-two-fixes.patch` | 2,415 | `db1cad73...` | `ecc66895d` (#1317 head) | symlinked input: revision printed before, "outside the work tree" after; ignored input: revision before, "not tracked at HEAD" after; green path byte-identical |
| `new-migration-number-gate.patch` | 6,056 | `f4e9d3ed...` | `3a1524823` (master) | red on #743 (`926` vs `1166`) and #699 (`833` vs `1166`), rc 1 each; master rc 0; missing base rc 2 |

**Two defects of mine that the proofs caught, both the same shape:** the first green-path comparison ran the original tool from
`/tmp`, where `ROLLBACK_DIR` resolves from `__file__`, so a run that found no files "agreed" with a run that found 218 - a
fixture that cannot see the tree is indistinguishable from a clean tree; and my first cut of fix 3 resolved the work tree from
the resolved path, so a symlinked input reported "not a git work tree" - right verdict, wrong reason, containment test never
run. Also removed a "version N" pattern I had added, which refused `1150_anon_grant_tightening_rollback.sql` over a notice about
`object_snapshot`: **narrow the check to what it knows, never broaden the tolerance.** Supersedes v80.
*Previously: v80, 2026-12-08 06:20 EET. **Two conditional allocations and the systemic count.** **1174 for #743** and
**1175 for #699**, both conditional on a registry read at the 09:00 session: if `926` or `833` is already a
row in staging's or production's registry, a rename creates a second row for one migration and the repair
is a rename plus a reconciliation. **And the failure is not two branches.** Enumerated from the refs at
06:19-06:20 EET over 1,299 `refs/pull/*/head`, `git diff --diff-filter=A origin/master <ref> --
'supabase/migrations/*'`, keeping files whose leading digits are <= 1023: **186 PR heads, 309 files, 298
distinct numbers**, of which **135 branches added the file within the last 72 hours** (11 within 24h).
Confirmed open among the 100 newest open PRs: #1208 (1020) and #1240 (967), plus #743 (926) and #699
(833). The PR list caps at 100 with no cursor, so the open subset is at least 4 and at most 186; the branch
population is the number that stands. **The gate is the fix, not the renames** - 298 numbers on a
renumber-before-you-open treadmill is the same defect as a postcheck that refuses legitimate work. Also
in this version: the reservation row format, and the lesson it produced. Supersedes v79.
*Previously: v79, 2026-12-08 06:19 EET. **A hold is a reservation, never a claim about a branch, and I passed one to the parent
as a fact.** The rows for 1165 and 1167 read "HELD for PR #743" and "HELD for PR #699", and that wording let
the parent carry "743 holds 1165" to the merger. The branches say otherwise, read at 06:18:43 EET:
`refs/pull/743/head` = `5357ef4b7` adds **926** (`926_cash_settlement_admin_and_dispute.sql` plus its test),
`refs/pull/699/head` = `634066f7c` adds **833** (`833_captain_accept_gate.sql`, rollback and test). No file
numbered 1165 or 1167 exists on any ref. The wording of those rows is corrected below. **And the applier's
rule is recorded in the tool's own words** rather than in my paraphrase, because it is the rule the whole
numbering scheme rests on. Supersedes v78.
*Previously: v78, 2026-12-08 06:18 EET. **Two numbers allocated, and one stale claim corrected.** **1172** for the
sixth function from 1170 and **1173** for the 1057 waived-obligation fix, both free on all three
sources at 06:17:26 EET over 3,108 refs, fingerprint `c131d2a6`, `origin/master` = `3a1524823` - master
has moved and **1166 has landed**. That voids the "next new allocation is 1164" line: with 1166 on
master, a file numbered 1164 sorts below the high-water and a high-water applier never runs it, so the
hole can only be filled by a file that has never applied anywhere - the deliveries-mask proposal at
`pr/1174`. The same now applies to the 1165 and 1167 holds, and whoever lands those two needs to know
it before their files run on nothing. Supersedes v77.
*Previously: v77, 2026-12-08 06:16 EET. **A size and a hash must come out of the same read, and a one-byte disagreement is a newline until proven otherwise.** The cashier lane reported a pre-image hash twice as "verified" that was 1,373 bytes and 40 lines where master's blob is 1,372 and 39: it had hashed `jq -r '.content'`, which appends a newline to the string it prints, so the hash was of the blob plus one byte. Two rules from it, in the methods section below. **Audited here in response**: nothing in this ledger was produced by piping API JSON into a hash - no `jq -r` or `.content` anywhere in it - and the live claims were re-derived from files on disk in a single read each at 06:15 EET: this document 263,336 B / `05586e97`, the #1320 delta 15,402 B / `a276f31a`, the tool 25,570 B / `9407b9d5`, all matching what was reported. The hash table under "Numbers and rollbacks" carries hashes and no byte counts; four of its rows were spot-checked against the refs they name (`76515e5` for 1034's three, `453d796` for 1035's migration) and all four match exactly, so that table was taken from file bytes, not from an API string.
*Previously: v76, 2026-12-08 06:14 EET. **The fetch-shape story was the fourth claim the tool does not print.** The page
said three shapes were unreadable when the guard landed and that reading them moved out of reach from
122 to 82. Both halves were false. At `6180cb92`, the commit the guard arrived in, the same tree
reports 158 assertions - 111 detecting a change, 31 own output, **0 out of reach**, 16 preconditions -
and exit 0, because unreadable blocks passed in silence and nothing counted them; out of reach rose to
122 at `bfaecedc` as the guard began counting what it could not answer for; the subquery shape alone
takes 122 to 99, so 23 of the 40; the other 17 are the four classification fixes. The `SELECT prosrc
INTO` form was already read at `bfaecedc` (1001 gives six detecting assertions there), so it moved
nothing. Every number re-derived with the tool at each commit, not recalled. **Rule for this page and
every page like it: state only what the tool prints, in the numbers it prints, and when a number moved
say which change moved how much - never a narrative of improvement, because a list can be checked and
a narrative cannot.** Also in this version: two sentences that the new CI step made false are fixed
(the finding no longer appears "only under `--discover all`, which CI does not run"; running both modes
is no longer "an open question ... not made here"), the delta is re-cut as `a276f31a`, and the final
cut is posted on PR #1320 with the numbers above.
*Previously: v75, 2026-12-08 06:12 EET. **The scope line is now the first line of every run.** The census under the
findings was technically complete and practically misleading: a run could exit 2 with zero findings
while a real defect sat in the 129 blocks it never looked at, and nothing above the fold said so.
Every run now opens with `scope: ... examined 62 of the 191 that fetch a function body. 129 block(s)
that fetch a body were NOT examined - nothing below is a statement about them; --discover all examines
every one`, and `--discover all` opens with 191 of 191 and no caveat. **And the CI change is made, in
the order the parent set**: `--discover all` now runs on every PR as a **reporting-only** step
(`continue-on-error: true`), so the one known finding and the skipped-block count are visible in every
run without turning the build red on a defect everyone already knows about. It becomes the second gate
in the commit that fixes 789, by removing `continue-on-error`. A gate that fails on a known finding is
a red light people learn to drive through. Patch re-cut as a result: `125b72f5`, three files.*
*Previously: v74, 2026-12-08 06:11 EET. **The narrow rule does not look at the tree's only finding.** Its subject is a `DO` block that names itself a postcheck from the inside; 789's word "postchecks" is a comment on the line above its `DO $apply$`, so the narrow run never considers that block and 789 appears only under `--discover all`, which CI does not run. Narrow considers 90 blocks, 62 of the 191 that fetch a body; the finding sits in the 129 it does not consider. The narrow count is a statement about blocks that name themselves, not a verdict on the tree. Also in this version: 789 stated honestly as **one file carrying five assertions of the weakest class**, with the checks in the same block that genuinely can fail named beside it, and the delta's hash corrected to `08a3210` after the first cut of the patch duplicated the old paragraph instead of replacing it.*
*Previously: v73, 2026-12-08 06:09 EET. **The "ten findings" was an artefact of four parser misreadings, and the count is now one.** Fixed in the tool, each class named in the code: an **either/or precondition** (an `IF` whose condition ANDs two or more `position() = 0` raises only when neither known shape is present - 607 x3, 616 x1), an **idempotency check** (`RAISE NOTICE ... RETURN` on presence - 861:290, 603 H6, 894 x2, 896 x3, 1023 x3), a **probe assignment** (`v_goods := position(...) > 0` - 861:306), and a **guard that sits before the file's own `CREATE OR REPLACE`** of the function it checks (603:475, in `$m603_m6g$`, checking the baseline `LIMIT 1` fingerprint before replacing the body at :483). **And the third fetch shape is read**: the subquery assignment `v_src := (SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure(...))`, 28 blocks across 9 files, 17 of them 985, which is now clean. Out of reach 122 to 82, satisfied before 0, and the only file the wider rule refuses is **789_nearby_merchants.sql**. Supersedes v72.*
*Previously: v72, 2026-12-08 06:05 EET. **The reviewer found the check reporting clean for a postcheck it could not read, and that is the third time tonight the same defect appeared one level up.** `1001_return_stock_rowcount.sql` has a `$postcheck$` block with six assertions; the tool printed `0 assertion(s) ... exit=0`. Two causes, both fixed: it only knew the `v_x := pg_get_functiondef(...)` fetch form, not the house style `SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(...)`; and an assertion it could not resolve was dropped in silence. **Now: the `prosrc INTO` and two-hop `v_oid` forms are read, any assertion it cannot resolve counts as out of reach, any considered block that yields no assertion counts as out of reach, and every run prints a coverage line** - 683 DO blocks on master, 191 fetch a body, 90 considered, 129 fetching blocks not considered, 23 considered blocks with no assertion. **The cost of honesty is that master now exits 2** (301 assertions, 122 out of reach) instead of a clean 0 it did not earn. **And the number the parent asked for before widening discovery**: the wider rule considers 191 blocks and 528 assertions and refuses **10 findings across 7 files**, with out-of-reach noise doubling to 223. Supersedes v71.*
*Previously: v71, 2026-12-08 06:02 EET. **The fixture now proves all three classes separately, because the merger found the hole**: the bad fixture migration asserted a token that was already true of a body the file rewrote, which is own output, not satisfied before - so the class that would have refused 925 had never been seen to fire. `1005_satisfied_before.sql` is that class now (it does real work on `f_demo` and guards `k_demo`, a body it never touches), `1006_out_of_reach.sql` proves exit 2, and the CI step requires each file to be named rather than just a non-zero exit. **And the tool had a real defect the fixture exposed**: a file whose only assertion was out of reach was reported as CANNOT FAIL and exited 1, when a file the check cannot read must exit 2. Fixed, and the fixture is why it was found. **#1320 is up at `6180cb92`** with the first version; the delta is `postcheck-fixture-delta.patch`. Supersedes v70.*
*Previously: v70, 2026-12-08 06:00 EET. **The 1165 and 1167 holds stand, and the fill-holes rule does not conflict with them**: PR #743 takes 1165 and PR #699 takes 1167, which is filling the holes, so a hold and a hole-fill are the same claim when the hole is the held number. The next new allocation is **1164**, and the space then runs **1172 upward**. **1171 changed under it**: #1319 is now `39953f8c`, five surgeries, five function bodies, and it no longer depends on 1170 - 1170 owns the merchant-refund surgery and carries a drift guard that refuses when the installed body already reads `_merchant_insurance_enabled`. **The 925 correction is recorded in the form the parent asked for**, because the wrong version would have had a lane rewriting seven sound assertions. **The check grew the class the parent added**: a file whose only postcheck asserts a property the file itself produces cannot fail, so it is refused - proved with a fixture in the tree, not with an absence, and master has none of them. **And it is a patch now**: `tool/check_postcheck_tokens.py`, a CI job that blocks on exit 1 and warns on exit 2, the fixture, and one sentence in `docs/migration-deployment.md` above the two mechanical rules. Supersedes v69.*
*Previously: v69, 2026-12-08 05:58 EET. **1171 is ALLOCATED**: PR #1319, `fix/925-money-refusals-rewrite`, commit `649d1fc8`, blocked on 1170 reaching master. **And my own 1170 cut is void, because the merger made it first**: `3008d1147` on `fix/921-two-insurance-switches` (PR #836) renames 921 to 1170 across six files and the rename is complete - 0 lines in the migration and rollback still say 921, and the one remaining `921` in the test is the phone prefix `'+2010921'`, not a number. **A new allocation rule from the parent: fill the holes first** - 1164, 1165, 1167, then 1172 upward - which supersedes the two holds on 1165 and 1167, and the number space is measured below over 2,596 refs. **The postcheck-token check is built and has now run in both directions**: it refuses 925 (exit 1, naming lines 520 and 523) and is silent on master (exit 0 over 158 assertions), and it corrects the earlier reading of 925 in one detail. Supersedes v68.*
*Previously: v68, 2026-12-08 05:54 EET. **The 1168/1169 hold is released**: the deploy lane queried staging and production for both files' markers and found neither, with a positive control that proves the query can see a marker when one is there, so the pair is released to the merger. **And two facts from that report that bear on every "did it land" question**: staging is not simply behind production - its `merchant_cash_ledger_kind_check` carries `gift_cover` and production's does not, so the two registries are not one linear history and the safe claim is per-migration, never "staging is N behind"; and by registry staging stops at 877 against production's 1,023 (R1 for production, R6 for staging), so it cannot validate anything near 1168. Also recorded: the branch count behind the merger's merge-time body-duplicate refusal, and where the postcheck rule belongs outside this ledger. Supersedes v67.*
*Previously: v67, 2026-12-08 05:52 EET. **Two allocations from one decision**: `921_two_insurance_switches` becomes **1170**, its own PR, and **1171 is RESERVED** for the rewritten `925_money_refusals_stop_reporting_success` and allocated only when the rewrite exists - the number is for the rewritten file, not for the 925 copy that reverts two landed fixes. Free on all three sources at 05:51:49 over 2,592 refs. **A hazard recorded with them**: 921 and 925 sit on at least six refs including #865's branch, so the numbers are half the job - the files have to come off the other branches or the same body lands under two numbers. And a third entry for the generalisable section: **a postcheck that asserts flags can pass while the body it wrote has reverted something else** - 925 looked for `insurance_disabled` and two flag shapes that master already carries, so a file that put back a pre-908 authorization hole reported success. Supersedes v66.*
*Previously: v66, 2026-12-08 05:51 EET. **The precondition is answered with one hole.** Neither file is on master; the money-chain lane applied both in 28 throwaway local scratch databases and says so by artifact rather than registry, and it has no route to staging at all, so staging is being asked of the deploy lane and the patch stays held until that answers. **1096 stays claimed** by `origin/fix/1096-coupon-remittance-bases` (PR #1169), whose migration and test are byte-identical to the files renamed here: if that branch ever lands it is superseded by 1168, not merged beside it. And a rule from the same answer: a renamed migration invalidates any database built by direct file application, because the file's own markers are then the only record and they carry the old number. Supersedes v65.*
*Previously: v65, 2026-12-08 05:50 EET. **The #1282 pair is cut**: 1168 and 1169 as one commit `7ef260771` on `78a69b2d`, six renames, 349 insertions and 349 deletions, patch `1282-renumber-1168-1169.patch` sha256 `dc9496f7...`, `git apply --check` exit 0 on a clean head and the number guard exit 0. Numbers only, proved by round trip: reverse-substituting the two tokens reproduces all six originals byte for byte. 428 occurrences in four categories, listed per line. Ready, not approved - held on whether either file was ever applied anywhere. Supersedes v64.*
*Previously: v64, 2026-12-08 05:49 EET. **Two numbers allocated for #1282**: 1096 becomes **1168** and 1148 becomes **1169**, six files, because both authored numbers sit below master's high-water 1161 and could never run. Ruled out by the ledger and not by arithmetic: 1159, 1162 and 1163 are pr/828's, 1164 is a proposal, 1165 and 1167 are held, 1166 is the wallet allocation. Free on all three sources at 05:48:17 over 2,592 refs. Not cut yet: held on whether 1096 was ever applied anywhere, because its already-applied marker string carries the number. Supersedes v63.*
*Previously: v63, 2026-12-08 05:48 EET. **No manifest rule - decided, with the reason recorded**: a declaration that nothing reads is a comment, and the applier refuses bad declarations but does not require them, so a convention there would be a gate that cannot fire. What caught 1166 was the file's own pin guard, which is the system working. The check worth having is a different one: that the harness which ran is master's harness, not a branch's stale one. CI owns that. Supersedes v62.*
*Previously: v62, 2026-12-08 05:47 EET. **The generalisable part of the 1166 red, written down while it is fresh**: a migration's number is its execution position wherever anything sorts filenames as text, so a renumber is an ordering change - and this is the second recorded instance tonight of a number being treated as a label by a mechanism that sorts by it. Plus the direct answer to whether a check exists that a four-digit file cannot run before the three-digit files it depends on: it does, for **declared** dependencies, in `tool/apply_migration.py` against `supabase/migrations/DEPENDENCIES.txt`; 1166 declares nothing, and what caught it was its own precondition. Collision set re-measured at 05:46: four numbers, and 1035 has dropped off as resolved. Supersedes v61.*
*Previously: v61, 2026-12-08 05:45 EET. **1166 is red on #865 for a reason that is not the migration**: the branch builds the database with `supabase db start`, whose walk is filename text, and 1166 is the only four-digit file on the branch, so it is applied second, right after the baseline and before 601 and 610 - the guard at `1166:90` is then correct to refuse a body that is not 601's. Master already fixed this with `tool/apply_migration_chain.py` and `tool/start_local_db.sh`; the branch has neither. No re-pin, and a re-pin would produce a green build with the change silently overwritten by 601. Supersedes v60.*
*Previously: v60, 2026-12-08 05:33 EET. **The rule this version adopts: a sentence that names a file or a commit is re-derived on every version, or marked carried with the version it was last checked** - because the sentence v59 caught, true in v2 and carried verbatim through 57 versions, was false for ten hours inside the document used to check everything else. **The two-way check is written and run for the first time, and it found two rows that are wrong**: 1022 and 1023 are marked ALLOCATED here and both files have been in master's tree since 2026-12-07 10:51 and 10:55, including in `e43453b9`, the commit the list's own header claims to describe. The allocation list comes back as a proposal with a measured cost. The wallet patch has no lane; main routes it to the merger. Supersedes v59.*
*Previously: v59, 2026-12-08 05:35 EET. **The rule the merge tool states is the one a lane reads before it picks a number, and it cannot be followed**: `tool/check_migration_numbers.py` says numbers are assigned at merge time by whoever merges, skipping numbers claimed by open PRs, and a lane cannot see another branch's claim. The proposed one-line replacement, and what it would need to know, are below. **And a correction in this document's own opening paragraph**: it names `tool/open_allocations.txt` and `tool/check_apply_preflight.py` as live, and neither is in master's tree - the list was deleted at 2026-12-07 19:48:03. The keeper's reference check is queued, not built. Dependency ledger re-measured clean at `698584352`. Supersedes v58.*
*Previously: v58, 2026-12-08 05:45 EET. **The wallet file's renumber is cut**: 926 becomes 1166, one commit, `0246e6f7`, patch `1166-wallet-credit-renumber.patch`, number and every text that carries it moved together. Three checks are recorded and not fixed, each with a file:line: 435's Gate B has an arm nothing can reach, the 913 harness arm measures a copy of a file that does not exist, and the repo's own merge rule disagrees with this list about who assigns a number. And the dependency ledger is clean as a measured result: 22 `requires` rows, 0 targets without a file, at `698584352`. Supersedes v57.*
*Previously: v57, 2026-12-08 05:35 EET. **1009 is FREE, was never written, and eleven lines in nine files name it as though it landed** - a section of its own below, with the file:line list, because a number fact belongs in the ledger and not in a run book. 1161 is LANDED at `698584352` (it sat as RESERVED here for two hours after the merge), and how a row becomes LANDED is now written down. The 833 collision the sweep found is already closed - the settlement lane renumbered itself to 926 on 2026-12-06 08:15:16 - but that move created a second collision at 926 twenty-eight minutes later, and both 833 and 926 are below master's high-water 1161, so neither file can land as numbered: 1165, 1166 and 1167 are held for the three files below. Supersedes v56.*
*Previously: v56, 2026-12-08 05:15 EET. **Two of my numbers landed on master at 05:12** (`5ebce432`): 1150 and 1160. 1160's pin is in the file exactly as recorded here (`fba2b692a6430f2681c3ff31c04a9c1b`, 2019 characters, at :72), and the ordering constraint recorded at 03:35 is answered by the file rather than by a rule: the exemption is a `to_jsonb` key subtraction, so it is harmless before 1135, which is still not on master. Supersedes v55.*
*Previously: v55, 2026-12-08 04:50 EET. Two defects in `check_rollback_file.py` at #1315's head `df8ff220`, **both reproduced**, one letting a false ledger claim through and one refusing a true file; and two more in the label this lane just added to `derive_chain_holdout.py` at `ecc66895`, **both reproduced**, where a symlink out of the work tree and a gitignored input each still earn a revision. Recorded, not fixed: #1315 lands first, then the four together. Supersedes v54.*
*Previously: v54, 2026-12-08 04:37 EET. **A remote-tracking ref is not a remote.** This clone's fetch refspec is master-only, so the 2,509 `refs/remotes/origin/*` entries were an undated cache and `origin/pr/1092` was never a name GitHub serves; `git ls-remote` says the remote advertises **3,099** refs and that #1092's head is `e2e66eac`, which declares `1154 requires 1116` at line 167 and refuses on it (exit 1). The 14-refusing-refs count is withdrawn: over 1,293 real heads it is 8. And the refusal branch moved to `4d3f8561`, which renumbers 1116-1118 to 1159/1162/1163 itself, byte-identically to the patch here, so that patch is withdrawn as a landing proposal. Supersedes v53.*
*Previously: v53, 2026-12-08 04:36 EET. Three shas for one branch, and only one of them exists: at 04:34:30 EET origin's `pr/1092` and `sec/1035-member-scope-guard` both point at `1741ddf4`, and neither `e2e66eac` nor `ddc01491` is an object in anything fetched, so neither is reachable from any of the 2,562 refs. The 1164 row now says it replaced a stale proposal. Supersedes v52.*
*Previously: v52, 2026-12-08 04:34 EET. The 1116 refusal that reds #1092 is not on master and never was: measured green at `6aa9aad8`, `52cda668` and `9fae2e0d`, 14 of 2,509 refs refuse and none of them is missing 1116, and the only commit that ever declares a target of 1116 carries the file. The dependency is real but it is 1035's on 1034, and 1116 is 1034 renumbered, so the merge order is 1007, then 1116, then #1092. The refusal group moves as a group: 1159, 1162, 1163 allocated, with every edge and every in-file number moved in one patch, and the derive tool's refusal now names the declaring line and the tree it measured. Supersedes v51.*
*Previously: v51, 2026-12-08 04:18 EET. The rollback's exclusion is proven on a real server: 7.53 s blocked against 0.09 s unblocked, and `pg_locks` shows the blocked session waiting on the applier's own key. The statement the patch ships is byte-identical to `apply_migration.py:896`. Supersedes v50.*
*Previously: v50, 2026-12-08 04:16 EET. The rollback takes the applier's advisory lock, with the key reasoning that answers "why not just namespace it"; the exclusion itself is unproven until a server runs the two-session test, and two rollback files are named as the ones a `--require-record` guard would refuse. Supersedes v49.*
*Previously: v49, 2026-12-08 03:51 EET. The guard's four review findings fixed and proven by mutation, the limit that a tree scan is a proxy for the applied text written as a rule, the correction that `_storage_doc_admin_scope` is 405's function and not 790's marker, and the schema copy in hand shown to carry no registry at all. Supersedes v48.*
*Previously: v48, 2026-12-08 03:38 EET. The number guard folded into one file: the re-claim rule and the cross-ref census land as a patch against `tool/check_migration_numbers.py`, not as two new tools, and the standalone scripts are withdrawn as landing proposals. Supersedes v47.*
*Previously: v47, 2026-12-08 03:37 EET. The member scope guard's number settled at 1154 after five numbers in one night, 1143 marked superseded, and the discovery that a duplicate-number guard already exists on master and was written to ignore exactly the 1035 case. Supersedes v46.*
*Previously: v46, 2026-12-08 03:35 EET. Two numbers for the cashier lane (1160, 1161) with the merge constraint that closes the ordering window; the duplicate-number detector written, self-tested 4/4 and run against all 2,562 refs, where it found six numbers in conflict and one number that landed on master and was claimed again; the 1116 gap dated with its three claim times; the `now()` transaction-time class named; and the required change to #1297's `RESTORE_ORDER` recorded here instead of dying in a message. Supersedes v45.*
*Previously: v45, 2026-12-08 03:31 EET. The 1116 collision resolved: three files have held that number, 1116 stays with the first claim, the refusal line moves to 1159, and pr/1237 is a superseded draft. Supersedes v44.*
*Previously: v44, 2026-12-08 03:39 EET. The 34 body editors inventoried by risk, the rule that a body can be changed by a file that never emits it, and the fact that 1134 has never been applied by CI. Supersedes v43.*
*Previously: v43, 2026-12-08 03:36 EET. 1151 does not carry 1134's stamping, and both files pin 1115's body, so whichever runs second refuses. The population of body writers measured: 34 files on master patch a body by replace(). Supersedes v42.*
*Previously: v42, 2026-12-08 03:33 EET. 1151 checked and correct. Master moved to `6aa9aad8` (tooling only). A sixth body writer found that no re-emitter list could contain: 1134 on #1251 patches the body by anchored replacement. Supersedes v41.*
*Previously: v41, 2026-12-08 03:31 EET. 1158 allocated for the out-of-range money refusal that 1155 creates. Supersedes v40.*
*Previously: v40, 2026-12-08 03:29 EET. The rule that a number is never simply unused, 1149 recorded as RELEASED rather than FREE, 1153 marked for release with the wording ready, and 980's guard answered next to 1151. Supersedes v39.*
*Previously: v39, 2026-12-08 03:27 EET. 1129 unblocked and landed at 1157: the re-cut on 1115's body exists at #1244. 1142's row marked as the one file that cannot be shown to be cut from anything, and the six guard codes recorded with their lines. Supersedes v38.*
*Previously: v38, 2026-12-08 03:25 EET. The complete `cashier_sync_push` list, with every unlanded file's verified base. 1142 has no pin on that function and contains none of 1080's guard codes, so it is 1080's sibling, not its child. 1153 is probably redundant. Supersedes v37.*
*Previously: v37, 2026-12-08 03:23 EET. 1156 allocated to the payment-sum guard (authored 1120), above 1155. Two rejected rollback candidates recorded, and the rule their rejection earns. Supersedes v36.*
*Previously: v36, 2026-12-08 03:21 EET. 1155 allocated to the money chain's rounding fix, with the body it must be cut from corrected to 1153's. 1120's position and pin checked. Supersedes v35.*
*Previously: v35, 2026-12-08 03:20 EET. The chain tool's docstring now says a file carrying a transaction is not a file whose whole body is inside it. Its "58 of them" was checked and holds against a grep count; the todo's 60 does not. Supersedes v34.*
*Previously: v34, 2026-12-08 03:18 EET. The unowned findings triaged, with what is mine, what waits and what belongs to another lane. Supersedes v33.*
*Previously: v33, 2026-12-08 03:16 EET. The :43 line fixed as a second small patch, and the character of the 295 recorded: they are not missing migrations, they are a history the repo has replaced. Supersedes v32.*
*Previously: v32, 2026-12-08 03:14 EET. The 295 non-numeric rows are not all from the 212 backfill: that file supplies exactly 211. 84 are unaccounted for, and the doc line attributing all 295 to 212 over-states by 84. Supersedes v31.*
*Previously: v31, 2026-12-08 03:12 EET. What the numbers actually order: production's registry holds 585 rows and the high-water orders 290 of them. The doc clause and the honest gap statement follow from it. Supersedes v30.*
*Previously: v30, 2026-12-08 03:09 EET. The doc patch re-cut with the high-water date-stamped, and the decision to leave a reservation file unbuilt written down with the evidence that would re-open it. Supersedes v29.*
*Previously: v29, 2026-12-08 03:07 EET. 1154 recorded for the ex-1035 member-scope guard; the 1034 ruling written down (#1202 keeps it, #1181 moves); the cross-ref scan named as our reservation step rather than the repo's convention. Supersedes v28.*
*Previously: v28, 2026-12-08 03:05 EET. The `cashier_sync_push` cascade reallocated: 1151 (authored 1080), 1152 (authored 1142), 1153 (authored 1149); 1149 released; 1150 now held by a file in #1284. Every row from here carries the number it was authored with next to the number it lands with. Supersedes v27.*

Read this before you cut a migration file above 1001. **This file is a record, not a gate.**
The authority for a number is the merge: numbers are assigned at merge time by whoever merges,
in merge order, and there is one merger, so the claim and the assignment are the same act. What
this file does is record what was merged, what is claimed on a branch and what is free, so a lane
can see the shape of the tree before it picks. **It cannot refuse anything, and nothing in the
repository reads it.** A record that says it is a record gets corrected when it drifts; a record
that claims to be a rule gets ignored when it drifts. Ask the keeper anyway - the cost of asking
is one message and the cost of a collision is a stranded file that has to be renumbered after it
was reviewed.

**The rule, in one line:** the applier refuses a file at or below the target's registry
high-water and writes nothing, so a number below a pass top that has not landed is not
deferred - it is dead. That is why numbers are allocated centrally and merged in ascending
order.

**A number is never simply unused.** It is one of four things, and the row has to say which:

| state | what it means | what the row needs |
| --- | --- | --- |
| FREE | never allocated to anyone | nothing |
| ALLOCATED | handed to a lane, file may not exist yet | who holds it and what for |
| LANDED | the file is on master | the filename |
| RELEASED | allocated, then given back | **the reason**, because there is no PR to point at |

A number that simply disappears from this list reads as a number that was lost: the next person looks for a pull request that never existed, or assumes the work
landed somewhere and does not redo it. A release with a reason is the only state that cannot be misread.

## Every version re-derives, or marks what it carried

A rule that takes effect in this version, from the parent's instruction of 2026-12-08 05:30 EET:

> Any sentence in the ledger that names a file or a commit gets re-derived on every version, or it is
> marked as carried with the version it was last checked. A document whose authority is that it is
> re-derived cannot carry prose that is not.

The mark goes in the sentence: `[re-derived v60, 698584352]`, or `[carried from v58, not re-derived]`.
The commit is part of the mark. A mark without a commit says only that somebody once looked.

What v60 re-derived, and what it did not:

| Re-derived in v60 | How it was checked |
| --- | --- |
| The opening paragraph's claim that `tool/open_allocations.txt` and `tool/check_apply_preflight.py` are live | `git ls-tree` at `698584352`: neither file is in the tree. Corrected in v59, re-checked here. |
| The dependency ledger result | 22 `requires` rows, 0 targets without a file, at `698584352`, 05:29 EET. |
| The list's own state column, in both directions | The two-way check below. It found two wrong rows. |
| The three held numbers 1165, 1166, 1167 and the 833/926 history | Re-read from the rows and from the refs at 05:30 EET. |

### A size and a hash must come out of the same read

Two rules, from a lane that got it wrong twice in one night and reported both as verified.

`jq -r '.content'` **appends a newline** to the string it prints. A file pulled out of a JSON API,
piped through `jq -r` and hashed gives the hash of the blob plus one byte. Use `jq -j` for bytes. The
symptom was a hash disagreement of exactly one byte and one line: 1,373 bytes and 40 lines against
master's 1,372 and 39.

1. **A one-byte or one-line disagreement between two hashes is a newline until proven otherwise.** It is
   the first thing to check, because it may mean the two readings are the same file counted differently,
   or that neither is the file you think it is.
2. **Never report a size and a hash that did not come out of the same read.** Measured through two
   different pipelines in the same sentence, they look like corroboration and are not.

**Everything else in this document carries no mark, and that is not a claim that it was checked.** It
is the opposite. Rows and sections written before v60 were derived when they were written, against the
commits they name, and this version did not re-derive them. Where a sentence names a commit, that is
the commit to check it against. The rule runs forward: a sentence this version adds or edits carries a
mark, and a sentence it leaves alone is carried. A reader can now tell which is which instead of
assuming that all of it was re-derived, which is the defect v59 found in its own opening paragraph,
one level up.

## The two-way check, run for the first time

The parent asked for the allocation list to come back with this check. It is written and run here
before the list exists, against this ledger as the row source and `origin/master` as the tree.

Tool: a standard-library Python script, `git ls-tree -r --name-only origin/master supabase/migrations`
for the file side and the `## The list` table for the row side. Mode: read-only, no writes to any
repository. Exit code 0. The counts, separately:

| Claim | Number |
| --- | --- |
| files under `supabase/migrations` at `698584352` | 445 |
| distinct numbers among them | 440 |
| numbers at or above 1000 among them | 11 |
| ledger rows parsed | 106 |
| rows by state | LANDED 9, ALLOCATED 66, RESERVED 18, HELD 2, FREE 4, RELEASED 1, SUPERSEDED 1 |

Direction 1, every LANDED row has a file at that number in the checked tree: **9 rows, 0 without a
file. Pass.** The nine are 1000, 1001, 1014, 1035, 1057, 1115, 1150, 1160, 1161.

Direction 2, every numbered file at or above the list's lowest row has a row: **11 numbers, 0 without
a row. Pass.**

**And it found two rows that are wrong.** 1022 and 1023 are both marked ALLOCATED, and both files are
in master's tree:

| Number | File | Added by | In master's tree at |
| --- | --- | --- | --- |
| 1022 | `1022_admin_payout_owner_only.sql` | `06265d327`, 2026-12-07 10:51:21, merged at `ae16a8458` 12:23:51 | `e43453b9` and `698584352` |
| 1023 | `1023_admin_payout_caps.sql` | `51bd6b1bc`, 2026-12-07 10:55:15 | `e43453b9` and `698584352` |

Both rows are corrected to LANDED in this version. Neither correction moves a number: a landed number
held as ALLOCATED is the safe direction for a collision, and the error is in the state, not in the
allocation. **What makes it a finding rather than a typo is the header the list carries.** It said
"State as of 2026-12-07 20:25 EET, master `e43453b9`", and both files were in `e43453b9`'s tree when
that sentence was written, nine hours earlier. The list asserted a state it did not hold,
in the same way the opening paragraph asserted a file that was not in the tree.

Production's registry was not read for this: the 09:00 session is the only production read, so the
claim here is "in master's tree" and not "applied".

### The ancestry signal is a lead, not a detector

A row that names a PR head which is already an ancestor of master is a LANDED row wearing the wrong
state, so the check was extended to test every commit-shaped token in every row with `git merge-base
--is-ancestor`. It found four rows not marked LANDED that name a commit reachable from master: 1022,
1034, 1123, 1162. **Three of the four are false positives**, and the reasons matter more than the
count:

- 1162's row names `9fae2e0d`, which is master itself, recorded as the commit a free-number check ran
  against. A row that names master is not a row that landed.
- 1034's row names `924c8b93` and 1123's names `6042d730c`, both other commits named for their
  content: 1034 is a number three different files claim, and that sha is one of the three.

So the ancestry test is one true positive in four. The reliable test is the file-in-tree test: a row is
LANDED when the file at that number is in the tree of the commit being checked, and nothing about a
sha in the row's prose changes that. Ancestry is worth running because it is cheap and it pointed at
1022 first, but it opens a row for reading; it does not settle one.

The same pass shows why a hex token cannot be read as a commit. Sixteen rows carry 7-to-9 character hex
tokens that are not objects in the clone, because in this document a hex token is as often a body md5,
a patch sha256 or a ref fingerprint as it is a commit: `9eefe3f5` is a body, `132a9498` is the 1166
patch, `592602c9` is a ref fingerprint. And two LANDED rows, 1000 and 1001, name no sha at all, which
the check reports as "names no commit on master" and which is not a finding: absence of a sha is not
evidence of not landing.

Cost of the whole thing, measured at 05:30 EET: the tree and row parse is under 0.01 s for 445 paths
and 106 rows; the ancestry pass over every hex token in all 106 rows is 0.18 s; `git ls-remote origin`
is 0.315 s for 3,101 refs. The two-way check on its own is sub-second work.

## The allocation list, restored: a proposal

The parent asked for this as a design tonight, not a build. The CI lane deleted
`tool/open_allocations.txt` at 2026-12-07 19:48:03 (`971d406c2`), and its argument was sound about the
file it deleted: that file was stale, it was a second and weaker authority than the tree, and it had
failed in the unsafe direction, with 1000, 1001, 1014 and 1115 on master and no row in it. What the
argument did not answer is the gap the deletion leaves. **A lane has to choose a number before it
merges, and at that moment the merger has not assigned one.** 833 and 926 both fell through that gap:
two lanes each chose a number, each was right when it chose, and the second collided with the first
because neither could see the other.

The design:

**The file.** `supabase/migrations/ALLOCATIONS.md`, which will live at that path in the tree, owned by the keeper, one row per
number from 1002 up. The same four states as this ledger, FREE, ALLOCATED, LANDED and RELEASED, and
the same rule that LANDED and RELEASED each carry a reason. It will live in the tree so a lane can read it
at the commit it is working from, which is the property the deleted file lacked: it was outside the
tree, so nothing kept it true.

**The two-way check, on every run.** Every LANDED row has a file at that number in the checked tree,
and every numbered file at or above the floor has a row. Both directions printed as counts. A run that
cannot answer - no clone, no tree, an unparseable row - exits 2 and says so, rather than printing zero.
Measured cost above: under a second, and most of that is the `git ls-remote` the free-number side
already needs.

**Where it runs.** As a keeper report next to the duplicate-number detector, on a schedule, against a
named commit, printing the counts every time. Not a merge gate, on the parent's ruling of 05:29, and
with the line the parent asked to have in its header: a check that gets switched off is worse than no
check, because it looks like coverage.

**What it cannot do, written into the file itself.** It cannot see a number a lane has chosen and not
yet pushed, so it lags a real claim by however long that lane takes to push. It cannot stop two lanes
choosing the same number in the same hour; that is what the allocation step is for. And it is a
document, so its own prose is subject to the rule at the top of this version.

**What would make it worse than nothing** is a list that is right when written and never re-derived,
which is the state the deleted file was in. The two-way check is the answer to that, and it only works
if a failing direction is reported rather than quietly repaired.

## 1166 on #865 is red because the branch builds in filename order

The pgTAP job on `fix/926-wallet-credit-reference`, head `9d86c8fb`, fails at its "Start local database"
step on both attempts (check-runs 147185580185 at 03:32:52Z and 147190008842 at 03:43:15Z, both
`completed/failure`), and the migration's own guard at
`1166_wallet_credit_requires_reference.sql:90` is what raises. The pin is not stale.

**The branch has exactly one four-digit migration, and it is this one.** `git ls-tree -r 9d86c8fb
supabase/migrations` lists no other file matching `^[0-9]{4}_`. The branch's `ci.yml` still builds with
`supabase db start`, and that walk is filename text, not arithmetic - master's own
`tool/apply_migration_chain.py` docstring measures it: `1000_x.sql` sorts between `000_baseline.sql` and
`215_y.sql`. So 1166 is applied second, right after the baseline, before 395, 410, 550, 601, 610 and 840.

At that moment `_wallet_credit` is the baseline's body, and the guard's own predicate over the two texts
says so:

| body | FORBIDDEN_INTERNAL_ONLY | IDEMPOTENCY_CONFLICT |
| --- | --- | --- |
| 000_baseline's | 0 | 0 |
| 601's, with 610's M4 patch - what a numeric-order build has | 1 | 1 |

Before the renumber the file was `926_...`, which sorts after every three-digit file, so it ran after 601
and 610 and passed. The renumber changed no logic: the diff between the 926 file at `c5950324b` and the
1166 file at `9d86c8fb` is the number inside comments and RAISE texts, and nothing else. What moved was the
file's execution position, in a harness that orders by filename text.

**Master already fixed this class of failure.** `tool/apply_migration_chain.py` applies in numeric order,
`tool/start_local_db.sh` stages the migrations directory away so the CLI applies nothing before it, and
`ci.yml` calls it. The branch has neither file: `git cat-file -e 9d86c8fb:tool/apply_migration_chain.py`
is not a valid object name, and the diff against master is +230 lines for the script, +145 for the starter
and 429 changed lines in `ci.yml`. The fix is to bring master into the branch, not to touch 1166.

**A re-pin would be worse than the red.** Re-pinned to the baseline's body, 1166 would apply, and then 601
- which sorts above it in text order and re-emits the function with `CREATE OR REPLACE` - would overwrite
it. 1166's postcheck runs at 1166's turn, so it would pass, and the build would go green with the change
gone. The only thing that would still notice is
`supabase/tests/1166_wallet_credit_requires_reference_test.sql`.

**What 1166 still changes against the current body** (601's definition plus 610's M4 anchor patch, the
body a numeric-order build has when 1166 runs), as a text diff, nothing executed:

1. Two refusals before anything is written - `reference_type` null or blank, and `reference_id` null -
   each answering `ok:false` with `code: REFERENCE_REQUIRED` and the field name.
2. The `IF p_reference_id IS NOT NULL THEN ... END IF` wrapper around the duplicate lookup is removed,
   because a null reference can no longer reach it.
3. The wallet update and the ledger insert are wrapped in one `BEGIN ... EXCEPTION WHEN
   unique_violation THEN RETURN ... IDEMPOTENCY_CONFLICT` block, so a collision at either of the two
   unique indexes answers with a code instead of raising out of a money function, and a refused insert
   cannot leave the balance moved.

Plus the shape: the function is created without parameter defaults, with `search_path` `'public',
'pg_temp'` (840's hardening), and its owner and grants are captured before the drop and restored after.

Production's registry was not read; the 09:00 session is the only production read.

### The generalisable part

**A postcheck that asserts flags can pass while the body it wrote has reverted something else.** 925's
postcheck looked for `insurance_disabled` and two flag shapes, and master already carries all three, so a file
that put back a pre-908 authorization hole reported success: the postcheck asked whether the flags exist, not
whether the body it just wrote still does what the file it overwrote did. The general form is that a postcheck
must assert a property the file's own change produces, never a property that was already true before it ran -
otherwise the assertion is a description of the starting state and it passes loudest when the file does nothing.

**A bare number is never a name.** PR #1169 is the superseded 1096 branch and 1169 is also the migration number for `1169_coupon_funder_frozen.sql`; they are different things. Name the PR or name the file.

**A migration's number is its execution position wherever anything sorts filenames as text.** Not a label,
and not an identifier that can be moved for free: 1166 and 926 are the same file, and the same harness
applies them in two different places. Every renumber is also an ordering change, and the only question is
whether the harness that will run it sorts by number or by name.

**This is the second recorded instance tonight of a number being treated as a label by a mechanism that
sorts by it.** The first was the cashier chain's ascending constraint (1151-1157), where a file's number
decides whether the body it carries survives the file above it - recorded at 03:05, when 1080 landing
before 1151 made the chain red on a fresh replay. The renumber of 926 to 1166 assumed a number is a name.
The harness that runs it sorts by name.

**Is there a check that a four-digit file cannot be applied before the three-digit files it depends on?**
Partly, and not the one that would have caught this:

- **Declared dependencies are checked, in the applier.** `supabase/migrations/DEPENDENCIES.txt` carries
  the `V requires D` lines, 22 declarations, and `tool/apply_migration.py` refuses a dependency that is not
  a file in the directory, a dependency on itself, and a dependency whose number is at or above the
  depending file's number (`:1188-1204`). At apply time it also refuses when the dependency has no registry
  row on the target (`:1388-1400`). 971 and 1023 already declare 610 for exactly this reason: they patch a
  body 610 wrote.
- **1166 declares nothing**, and it is the file that re-emits 601's body carrying 610's patch. So even in
  the ordered applier no declaration gates it; what gates it is its own precondition, which is the right
  place, because what it depends on is a body rather than an object.
- **The harness that failed runs no manifest check at all.** The branch's `supabase db start` applies raw
  SQL in filename order. Master's `apply_migration_chain.py` closes that by applying each file with the
  applier's own batch, including the in-transaction registry re-check.

So: the check exists for declared dependencies and would refuse a four-digit file applied before a
lower-numbered file it declares. Nothing declares the body relationship that failed here, and the file's
own guard is what caught it - which is why the refusal is the proof the guard works.

**A manifest convention was proposed here and main decided against it at 05:47 EET.** The reason is worth
keeping, because it is the principle this ledger keeps returning to: a declaration that nothing reads is a
comment, and the applier refuses a bad declaration but does not require one, so a convention there would be
a gate that cannot fire. The file's own pin guard is the gate, and it fired correctly. The check that is
worth having is a different one - **that the harness which ran is master's harness** - and CI owns it, not
this lane.

## A renamed migration invalidates any database built by direct file application

The money-chain lane applied both coupon files in 28 of its own throwaway local scratch databases tonight, by
artifact rather than registry. Those databases carry the old marker text, so the moment the rename lands they are
stale in the way that matters: a 1168 looking for `'1168: a coupon is money'` inside a body that says
`'1096: ...'` misses its already-applied branch and re-runs anchors against a body that already carries the patch.

The databases are throwaway, so this is a note and not a problem. The rule generalises, and it is the reason the
staging question could not be answered by the lane that knew the files best: **a renumber is safe only where the
registry records what ran. Where a database was built by applying files directly, its registry is empty, the
file's own markers are the only record, and those markers carry the old number.** That lane has no route to
staging at all, which is why the deploy lane is being asked instead of the answer being assumed clean.

## Staging is not behind production, and the two registries are not one history

From the deploy lane's answer on 2026-12-08 05:54, recorded because it changes how every parity claim in this
ledger has to be phrased: staging's `merchant_cash_ledger_kind_check` includes `gift_cover` and production's does
not. Staging is therefore not simply an older copy of production, and "staging is N behind" is a sentence nobody
can support. **The safe claim is per-migration: this file is, or is not, in this environment.** By registry
staging stops at 877 against production's 1,023 (R1 for production, R6 for staging), which means it cannot validate anything near the numbers this
ledger allocates, and a rename that passes there says nothing about behaviour at 1168.

**And the positive control is the part to copy.** The query that found neither marker also showed that the same
query finds a marker when one is there: 19 function bodies on production and 15 on staging carry the `749:` (R8 - a figure from an earlier sweep whose statement was not retained)
marker. A zero from a query with no positive control is indistinguishable from a query that cannot see.

## Where the postcheck rule belongs, since every lane has to have read it

Not here. The ledger is the record and it is 232 KB; a lane writing a migration does not open it. The home is
`docs/migration-deployment.md`, which already carries "Migration numbers and the filename walk" and "What it
refuses", and is the doc a lane reads when it applies rather than when it allocates. The two mechanical rules go
in that section too: a number is an execution position wherever anything sorts filenames as text, and a bare
number is never a name. The postcheck rule goes next to them, in its general form: **a postcheck must assert a
property the file's own change produces, never a property that was already true before it ran.**

Prose is the weaker half, and the honest thing to say is that a lane which never opens the doc gets nothing from
it. The check that would carry this class mechanically is available for the subset of files that pin a pre-image:
**for every file that pins a body by md5, length or anchor, every token its postcheck searches for can be tested
against the pinned pre-image, and a token already present there means the postcheck was satisfied before the file
ran.** That is exactly 925's failure, and it is decidable without running anything. It is not built and it is not
this lane's to build tonight; it is named here so it is not lost.

## The postcheck-token check, run in both directions

Built at 05:57 EET, `/downloads/check_postcheck_tokens.py`, 25570 bytes, sha256 `9407b9d5a627719519163d297499902121dd97af7123e6a8204bf930b21747e5` (the copy in the delta patch below is these bytes; #1320 at `bfaecedc` carries the 21,765-byte version). It reads a migration
tree, finds every `position(X IN pg_get_functiondef('public.f(...)'))` comparison that sits
inside a `RAISE`, resolves the pre-image as the highest-numbered migration below that file which
emits `f`, and asks one question of each: **is the property this assertion tests already true of
the body the file is about to write?** If it is, the assertion passes whether or not the file did
anything, which is the defect the parent named.

Five classes, and only one of them is a refusal:

| Class | Means | Exit effect |
| --- | --- | --- |
| detects a change | the pre-image does not satisfy the assertion; it fires only if the file's change is absent | none |
| own output | the assertion is about a body this file emits or patches with `replace()` - it is the file checking its own work | none |
| satisfied before | the assertion is about a body the file does not touch, and the pre-image already satisfies it | **exit 1** |
| out of reach | the token, the target or the pre-image cannot be resolved, so the check cannot answer | **exit 2**, printed, never a pass |
| precondition | the block raises when a PRIOR state is missing ("655 aborted: ... apply 648 first") | none |

**Direction 1, the tree that carries 925** (`origin/fix/925-money-refusals` at `456a099ef`):
exit **1**, 16 assertions, 14 detect a change, **2 satisfied before**, 0 out of reach, 0
precondition. It names them:

```
SATISFIED BEFORE  925_money_refusals_stop_reporting_success.sql:520  order_insurance_cover
                  ['applies', false]  already true of the body in 853_platform_switches_and_insurance_complete.sql
SATISFIED BEFORE  925_money_refusals_stop_reporting_success.sql:523  set_platform_feature
                  ['unchanged', true] already true of the body in 921_two_insurance_switches.sql
```

**Direction 2, master** (`698584352`): exit **0**, silent, 158 assertions - 111 detect a change,
31 own output, 0 satisfied before, 0 out of reach, 16 precondition. A check that has only ever run
clean proves nothing, so both directions are recorded here with their counts and their exit codes
as separate claims.

**The 925 correction, in the form the parent asked for, because we had been repeating a wrong
number.** Two of 925's sixteen assertions are satisfied before the file runs, both of them the flag
shapes. The `insurance_disabled` ones are the other way round: at `925:516` the assertion is
`position('insurance_disabled' IN v_def) > 0` inside `IF ... THEN RAISE`, so it requires the token to
be **absent**, and all seven pre-images carry it, so those seven do detect the change. The defect is
narrower than this ledger said and it is still a defect. Correcting the record matters more than the
count, because the wrong version would have had a lane rewriting seven sound assertions.

**The two design questions the parent asked, answered in the build.**

*What does it do with a migration that pins no pre-image at all?* Out of reach, exit 2, printed
with the file and line. The exception is a function the file itself creates: there is no earlier
body to be satisfied by, so the assertion is about its own output and is counted as such. A
function the file neither emits nor patches, with no earlier emitter anywhere below it, is
unresolvable and says so - it never passes silently.

*How does it treat a token that legitimately appears in the pre-image for an unrelated reason?*
That is the "satisfied before" class and it is a **false refusal**, which is the failure mode that
gets a check switched off within a week. The three-way split is what limits it: if the file emits
or patches that body, the assertion is its own output and is not a refusal; if the file changes a
property of that body, the assertion detects the change. A token present for an unrelated reason in
a body the file does not touch at all still reads as satisfied before, and the tool cannot tell
that from a real no-op. The honest answer is an exemption list - file, line, reason, date, held in
the tool and reviewed like code - not a flag on the migration. That is the open design question,
and it is the reason the tool exits 2 rather than 0 when it cannot answer.

### The class the parent added: a postcheck that cannot fail at all

A file whose **only** postcheck asserts a property the file itself produces cannot fail, because the
output is the thing the file writes. That is a sixth class, and it is a refusal:

```
CANNOT FAIL       1004_nothing_can_fail.sql: 1 assertion(s), not one of them can fail (own output 1, satisfied before 0)
```

**Proved with a fixture, not with an absence, and the fixture had to be rebuilt once.** The first
version of `1004_nothing_can_fail.sql` asserted a token that was already true of a body the file
rewrote, which the tool classifies as own output, not satisfied before - so the refusal was real but
the class that would have refused 925 had still never been seen to fire. The fixture directory now
carries five migrations and each refusal class has its own:

| File | What it is | Verdict |
| --- | --- | --- |
| `1002_base.sql` | creates `f_demo` and `k_demo`, both carrying `ALPHA` | the pre-image for both |
| `1003_only_own_output.sql` | rewrites `f_demo` with `ALPHA` plus a new `BETA`, asserts both | exit 0: `BETA` detects the change, and it must not be refused |
| `1004_nothing_can_fail.sql` | rewrites `f_demo` carrying `ALPHA`, asserts only `ALPHA` | **CANNOT FAIL, exit 1** |
| `1005_satisfied_before.sql` | rewrites `f_demo` adding `EPSILON` (asserted, so it can fail) and then guards `k_demo`, which it never emits or patches | **SATISFIED BEFORE at `1005:13` `k_demo` `[ALPHA]`, pre-image `1002_base.sql`, exit 1** - this is the 925 shape |
| `1006_out_of_reach.sql` | asserts about `h_missing`, which nothing in the tree ever emitted | **OUT OF REACH, exit 2** |
| `1007_unreadable_block.sql` | a `$postcheck$` block that asserts without a token comparison, so the check can read the block but not the assertion | **OUT OF REACH at the block, exit 2** - a block it cannot read is never a block with nothing wrong in it |

Run exactly as CI runs it, at `6180cb92` plus the delta: the fixture tree exits 1 and names both
`1004` and `1005`; `--file 1006_out_of_reach.sql` exits 2 and names it; the tree itself exits 0.

**A defect the fixture found in the tool.** The per-file "cannot fail" verdict counted out-of-reach
assertions as assertions, so a file whose only assertion the check could not resolve was told its
postcheck cannot fail and exited 1. It now exits 2, which is what a file the check cannot read
should do. The fixture is the reason it was found, which is the argument for the fixture.



On master at `698584352` the verdict is **zero files** in that class: every file with a postcheck has
at least one assertion that detects its change (158 assertions, 111 detect a change, 31 own output,
16 precondition, 0 satisfied before, 0 out of reach, exit 0).

### What the check could not read, and what it now says out loud

The reviewer ran `--file 1001_return_stock_rowcount.sql` and got `0 assertion(s) ... exit=0` for a
file with a `$postcheck$` block holding six assertions. Reproduced, then fixed:

- **`prosrc INTO` is a fetch form too.** `SELECT prosrc INTO v_src FROM pg_proc WHERE oid =
  to_regprocedure('public.f(...)')` is what 1160 and 1161 use, so it is the current house style, not
  an edge case. Now read, along with the two-hop form `v_oid oid := 'public.f(...)'::regprocedure`
  then `v_def text := pg_get_functiondef(v_oid)`, which is how 623 and 672 set up their targets.
  1001 now reports six assertions, all detecting a change, exit 0.
- **An assertion the check cannot resolve is out of reach, not silence.** It used to hit a bare
  `continue`. 122 assertions on master are now counted rather than dropped.
- **A considered block that yields no assertion is out of reach.** 23 blocks on master.
- **Every run prints a coverage line**: `683 DO block(s) in the tree, 191 fetch a body, 90
  considered (named discovery), 129 not considered, 23 considered block(s) yielded no assertion`.
  A summary that reads like a census of the tree when it examined a fraction of it is the same lie
  in a smaller place.

**Consequence: master exits 2, not 0.** At `698584352` with the current tool, named discovery:
683 blocks, 191 fetching a body, 90 considered, 129 fetching blocks not considered, 23 considered
blocks with no parsed assertion. 301 assertions: **158 detect a change, 33 own output, 0 satisfied
before, 82 out of reach, 3 precondition, 25 idempotency, 0 probe.** Under the agreed CI split that
warns and passes, and it is the truth.

**Where that 82 comes from, measured at each commit rather than recalled.** At `6180cb92`, the commit
the guard arrived in, the same tree reports 158 assertions - 111 detecting a change, 31 own output,
**0 out of reach**, 16 preconditions - and exit 0: unreadable blocks passed in silence and nothing
counted them, so the zero was the defect. Out of reach rose to 122 at `bfaecedc`, where the guard began
counting what it could not answer for. Two changes then moved it, by different mechanisms: the subquery
assignment `v_src := (SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.fn(...)'))`, 28
blocks across 9 files with 17 in 985, takes 122 to 99 (23 of the 40), and the four classification fixes
take the other 17. The `SELECT prosrc INTO` form was already read at `bfaecedc` - 1001 gives six
detecting assertions there - and the DECLARE-time typed form is one of the four fixes' neighbours, not
a separate shape that moved the count. The out-of-reach count is not a measure of the tree until the
reader is measured against it in the same run. Remaining unreadable, for the next pass: 673 (8),
908 (6), 675 (6), 971 (5), 854 (5); 896 has none left.

**The wider rule, re-measured after the fixes**: 191 blocks, 528 assertions, 197 detect, 44 own
output, **0 satisfied before**, 166 out of reach, 51 precondition, 1 probe, 69 idempotency, and
**one finding: `789_nearby_merchants.sql`, five assertions**. The eleven this ledger recorded at
`bfaecedc` is one, and every other name on that list was the tool being wrong: 607 and 616 are
either/or preconditions, 603, 861, 894, 896 and 1023 are idempotency checks, 861:306 is a probe, and
603:475 guards the body it is about to replace. 789 re-emits `nearby_merchants` and then asserts five
strings it wrote itself; the repair proposed to the parent is to assert against the pre-image instead,
proving the new body differs in the way the migration intends rather than that it contains what the
file just wrote. Not repaired, waiting on the parent's word.

**Superseded measurement, kept only as a warning.** An earlier version of this section reported the
wider rule as "10 findings across 7 files" with out of reach rising from 122 to 223. That was the tool
before the four classification fixes, and every one of those ten was the tool being wrong. The
measurement that stands is the one above: 191 blocks, 528 assertions, one file, `789`.

### Landing it, and the exit-code split that keeps it alive

Block on exit 1, warn on exit 2, nothing in between. Exit 1 is the class the check can answer
confidently, so it refuses the merge. Exit 2 is a question it cannot answer, so it prints and
passes, because a check that blocks on a question it cannot answer gets switched off in a week. The
CI job prints the five classes separately even when it passes, so the ratio accumulates and anyone
can see it move.

Exemptions are declared in the tool, never as a flag on the migration, and **every active exemption
prints on every run with its date whether or not it was hit** - an exemption nobody sees is a rule
nobody remembers, and the date is what makes it expire. There are none today.

**Landing status.** #1320 has two commits: `6180cb92` (the first version) and `bfaecedc` ("read
prosrc INTO and pg_get_functiondef, and never report a census it did not perform"), which carries the
fetch-shape fix, the coverage line and the fixtures. The current delta is
`postcheck-delta-bfaecedc.patch`, **15,402 bytes, sha256
`a276f31a0073fdf36423a2f95888ede0fc7a63905e27778885ad77351367155a`**, three files: the tool at
`9407b9d5a627719519163d297499902121dd97af7123e6a8204bf930b21747e5` (25570 bytes, the four parser fixes, the subquery fetch shape and the scope line), the workflow's
reporting-only all-discovery step, and the docs section
restated with the numbers the tool actually produces, the 789 clause, and the scope truth above.
**`git apply --check` exit 0 against a clean `bfaecedc` tree**; on the patched tree narrow exits 2 at
301 assertions and all-discovery exits 1 with 789 alone. Three earlier cuts are superseded: `e3120598`
(9,984 bytes) added the corrected paragraph **above** the old one rather than replacing it, so the page
carried both "one finding" and "10 findings across 7 files" four lines apart - found by reading the
section back before the next edit, not by any check, which is the honest account of how that class
gets caught; `08a3210` (11,712 bytes) preceded the scope line and the CI step, and `125b72f5` (14,601 bytes) carried
the false fetch-shape paragraph and the two CI sentences the step made false. The final cut is posted
on PR #1320 as a keeper-lane comment with the re-derived numbers, so the reviewer has the hash, the
account, and the statement that this is the last cut. Local, not pushed; it
belongs on #1320, which is on hold pending exactly this line.

The sentence that goes in `docs/migration-deployment.md`, above the two mechanical rules and above
everything else in that section: **assert about the input, not the output, because the output is the
thing the file itself writes.** A lane that reads only that line still gets it right.

## Fill the holes first

A rule from the parent, 2026-12-08 05:56 EET, restated at 05:57 after this lane read it as
releasing two holds:

> The next allocations are 1164, 1165 and 1167 - fill the holes first - and then 1171 upward. A
> ledger with permanent gaps between numbers in use is a ledger where somebody eventually reads a
> gap as a withdrawn migration.

> PR #743 takes 1165 and PR #699 takes 1167, which is precisely filling the holes. So: 1165 is
> #743's, 1167 is #699's, the next new allocation is 1164, and after that the space runs 1172
> upward.

**The applier's rule, in the tool's words (2026-12-08 06:19, `tool/apply_migration.py` at `3a1524823`).**
The high-water is read from the registry, never from the tree:

```
SELECT coalesce(max((regexp_match(version, '^([0-9]+)'))[1]::bigint), 0)
  FROM supabase_migrations.schema_migrations WHERE version ~ '^[0-9]'
```

That is the maximum of the leading digits of every `version` string in the registry, not `max(version)`,
which is why letter-suffixed versions do not break it. `plan()` then refuses a file in two cases only: its
version is already a registry row (`already recorded as ...`), or `migration.digits <= high_water`
(`REFUSED: at or below the registry high-water N`). The chain applier skips only files whose names the
CLI pattern does not match. **So a number below the registry's high-water is refused, not reordered** - and
the registry on a fresh database is empty, high-water 0, which is why such a file passes CI and a restore
and is refused exactly on the environments that matter.

**A reservation is not a fact, and the row format now says so.** The rows for 1165 and 1167 read
"HELD for PR #743" and "HELD for PR #699", which is indistinguishable from a statement about those
branches to anyone who did not write it - and it was carried to the merger as one. A reservation now
reads `RESERVED for <lane>`, says in the same cell that it is a number being kept rather than a file the
branch carries, and names the number the branch actually carries beside it. **The lesson, written here
because it is the transferable one:** a reservation and a fact live in the same column and read the same
way, which is the same defect as a postcheck asserting a string the same file just wrote - the record
that certifies the work is maintained by hand beside the work instead of derived from it.

**The population at risk, measured 2026-12-08 06:19-06:20 EET.** For every `refs/pull/*/head` (1,299 of
them), `git diff --diff-filter=A origin/master <ref> -- 'supabase/migrations/*'`, keeping files whose
leading digits are <= 1023 - the numbers production's registry high-water refuses:

| Measure | Count |
| --- | --- |
| PR heads adding at least one such file | 186 |
| such files | 309 |
| distinct numbers among them | 298 |
| branches whose such file was added within 24h | 11 |
| within 72h | 135 |

Many branches carry the same file, which is why 309 files are 298 numbers: `967_pos_stock_batches.sql`
sits on eight branches, `921`/`925` on three, `914`/`927` on two. **Confirmed open** among the 100 newest
open PRs: #1208 (`1020_pos_replay_before_eligibility.sql`) and #1240 (`967_pos_stock_batches.sql`); plus
#743 (`926`) and #699 (`833`). **The limitation, stated rather than buried:** the PR list returns at most
100 and the 100 it returns are the newest, with no cursor, so open PRs below #1174 cannot be enumerated
from this tool and the open subset sits between 4 and 186. The branch population is the number that
stands, and the conclusion does not depend on the exact open count: **the high-water gate is the thing to
fix, not 298 renames.** A lane-by-lane habit of renumbering before opening a PR is a check that gets
switched off, and there is already a todo for the gate itself.

**Two conditional allocations, 2026-12-08 06:20 EET:**

| Number | For | Condition |
| --- | --- | --- |
| 1174 | PR #743, `926_cash_settlement_admin_and_dispute.sql` (`5357ef4b7`) | **CONDITIONAL** on the 09:00 registry read: 926 must not already be a registry row on staging or production. 926 appears once in that body, a line-1 comment, so the rename is a filename plus one comment. Free on every ref at 06:17:26, above production's 1023 and above master's 1166 |
| 1175 | PR #699, `833_captain_accept_gate.sql` (`634066f7c`) | **CONDITIONAL** on the same read for 833. 833 appears 47 times inside that body - the comment, the rollback path, the dollar tags `$g833$`/`$p833a$`, every RAISE - so this is a substitution across the body and any pin over it must be recomputed with the new number |

**A hold and a hole-fill are the same claim when the hole is the held number.** That is the
sentence that was missing, and without it the rule reads as an instruction to hand out numbers
that are already spoken for. The holds recorded at 05:30 stand unchanged: 1165 for the settlement
rename on PR #743, 1167 for the captain-gate rename on PR #699.

The number space as measured at 05:56 EET over 2,596 refs (`git log --all --diff-filter=A` per
number, which is the file-ever-existed test, not a snapshot of one tree):

| Number | On any ref? | State |
| --- | --- | --- |
| 1162, 1163 | yes, `1162_pay_my_delivery_debt.sql`, `1163_refusal_compensation.sql` | pr/828's |
| 1164 | no file on any ref | **free: the next new allocation** |
| 1165 | no file yet | **HELD for PR #743**, the settlement rename - the hole and the hold are the same claim |
| 1166 | yes, `1166_wallet_credit_requires_reference.sql` | PR #865 |
| 1167 | no file yet | **HELD for PR #699**, the captain-gate rename - the hole and the hold are the same claim |
| 1168, 1169 | yes | the #1282 pair, released to the merger |
| 1170 | yes, `3008d1147` | PR #836 |
| 1171 | `1171_money_refusals_stop_reporting_success.sql`, the rewritten file | PR #1319, `fix/925-money-refusals-rewrite`, commit `39953f8c` | **ALLOCATED 2026-12-08 05:56 EET, re-derived 06:00 at `39953f8c`.** Five surgeries on five function bodies, no full-body re-emission: it writes one line in each body so the two patches that landed on master since 925 (907 on `driver_accept_batch`, 908 on `admin_settle_from_insurance`) cannot be touched. **It no longer depends on 1170**: the merchant-refund surgery is 1170's, and 1170 carries the drift guard that refuses when the installed body already reads `_merchant_insurance_enabled` ("921 has already been applied, or 749 changed; re-read both before re-running"). The file's own header states the ordering consequence: applied first it trips 1170's guard, applied after 1170 its anchor is gone. That sentence is the file's claim, re-derive it before relying on it. Free on all three sources at 05:51:49 over 2,592 refs. Its postcheck is the one the new token check refuses: two of sixteen assertions are already true of the pre-image. |

**The number space as measured at 06:17:26 EET over 3,108 refs** (`git log --all --name-only` per
path, the file-ever-existed test, not a snapshot of one tree; fingerprint `c131d2a6` from
`git ls-remote origin | sort | sha256sum`; `origin/master` = `3a1524823`). Master moved and 1166
landed, and that changes what a hole means:

| Number | On any ref? | State |
| --- | --- | --- |
| 1164 | no file on any ref | **free of files, and no longer usable for a new file**: master's high-water is 1166, so a file at 1164 sorts below it and a high-water applier never runs it. Usable only by a file that has never applied anywhere - the deliveries-mask proposal at `pr/1174`, and nothing else |
| 1165 | no file yet | **RESERVED for the settlement rename on PR #743** - a number I am holding for that lane, not a file the branch carries. The branch carries **926** (`5357ef4b7`). Below the high-water, so a file left at 926 will not run on any environment at 1166 |
| 1166 | yes, `1166_wallet_credit_requires_reference.sql` | **LANDED on master** at `3a1524823` |
| 1167 | no file yet | **RESERVED for the captain-gate rename on PR #699** - a reservation, not a branch file. The branch carries **833** (`634066f7c`), and 833 appears 47 times inside that body, so its renumber is a substitution across the body and not a rename |
| 1168, 1169 | yes | the #1282 pair, released to the merger |
| 1170 | yes, `1170_two_insurance_switches.sql` | PR #836, head `3008d1147` |
| 1171 | yes, `1171_money_refusals_stop_reporting_success.sql` | PR #1319, `39953f8c` |
| 1172 | no file on any ref | **ALLOCATED 06:18 EET** - the sixth function from 1170 |
| 1173 | no file on any ref | **ALLOCATED 06:18 EET** - the 1057 waived-obligation fix |

**The allocation list is this file; the merger's count across every remote head is the check on
it.** When the two disagree, the disagreement is reported rather than reconciled quietly - 1171
nearly went to another lane tonight because it existed only in a local commit and in the parent's
head, and nothing in the repository disagreed with the lane that would have taken it. The merger's
count at 05:56 agrees with this file on every number from 1162 to 1171.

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

**"The successor to X" is a pointer, not a description.** A number and a filename are facts; a phrase
like that is a request to go and read X first. On 2026-12-08 a lane was told to write the successor to
906, wrote a narrower revoke above the high-water without opening 906, and produced a duplicate: 906
already revokes REFERENCES **and** TRIGGER for anon and authenticated across public, fixes postgres's
default ACL, and names the six `supabase_admin` objects it cannot reach. **Open the file the phrase
names before writing anything, and if it turns out to be dead, carry its body rather than
reimplementing its subject.**

## Environment notes for the next lane

**`pg_restore` 16 cannot open the 2026-12-07 production copy.** That archive is format 1.16, written by pg_dump 17.12, and the `pg_restore` installed here refuses it. The data is in custom-format dumps C0..C5 and the TOC carries no row counts, so a row count cannot be read out of it by grepping: the data blocks are compressed and a direct zlib read after the COPY statement returns nothing usable. Two consequences. A question about production rows needs the lane holding the live credential, which is how the zero-unassigned-admin count above was answered. And a backup nobody has proved they can open is the same class as a check that reports on something else.

**Archiving is the first step of a cut, not the last (2026-12-09 13:35 EET, and it nearly cost v119).** I edited v119 in place and then went to archive it, and the directory held v115 to v118 and no v119 - the version I had just replaced existed nowhere. I reconstructed it by reversing my own two edits, and the check that makes the recovery a fact rather than a plausible file is that the result is 403,847 bytes, the byte count recorded when v119 was cut. Do it in the other order: copy the live file to `migration-numbers-history/MIGRATION_NUMBERS-v<N>.md`, read its md5 back, and only then edit. A ledger edited before it is archived has no previous version, and the person who finds out is the one comparing two files that disagree for no reason.

**Cleaning disk in this workspace: a worktree is a view into a clone, not a copy (2026-12-09 13:29 EET, and it cost me four trees).** The box runs near its cap and the reflex is to delete the biggest old directories under `/tmp`. Several of them are clones, and the small worktrees beside them hold only a `.git` file naming a path inside one of those clones; deleting the clone turns every worktree that points at it into "not a git repository", silently, and the objects are gone. The order is: run `git worktree list` in every tree you own and collect the clone paths they name, then delete only what no worktree names, then `git worktree prune` in the surviving clone. Delete patch files, dumps and databases freely - they are plain files. Never delete a directory whose name you do not recognise as your own; other lanes keep their clones in the same `/tmp`.


A sandbox guard refuses `git rebase origin/master` in this repository with "the /memory git remote
uses `main`, not `master`". **That is a guard's assumption, not a fact about this repo:**
`git remote -v` is `delwaqtyapp/delwaqty`, `origin/HEAD -> origin/master`, and `origin/main` does
not resolve. Rebasing onto the sha that `origin/master` points at is the same commit.

**And a rebase is not a safe way to move a commit onto master when the branch was never on
master.** `git rebase <master-sha>` from a worktree sitting on a branch head replays every commit
between the two - a sweep cut on `14e8ac4f` replayed 100 commits and rebuilt #1251's whole series
underneath it. The safe form is a clean worktree at master plus the content: `git apply --check`,
then confirm the files you are adding to are byte-identical between the two bases.

## A clean reading on the pos_stock bodies, 2026-12-09 13:37 EET

**A clean reading, recorded because a day of disagreements should not hide one (2026-12-09 13:37 EET).** 1242 declares nine pre-image body digests at `1242:78,125,173,232,278,340,399,438,472`, and all nine match what a scratch chain that stops before 1242 actually holds: `products_stock_accounting 699762da/4875`, `_price_order_line 401b228f/3535`, `_pos_void_core 5d9080e5/4959`, `_finalize_order_cancel ef4a087d/6499`, `staff_create_walk_in_sale c1b0e08c/20912`, `cashier_sync_push 96bd192d/39744`, `cashier_return_sale b17ac9a0/17878`, `cashier_return_undo 4d062d63/8129`, `admin_upsert_product 9d84006e/1993`. That means none of those nine bodies was changed by hand in a database, which is the first clean reading of the day on the question that produced most of the others. It is also what makes 1242's rollback writable without embedding 113 KB of function text: reverse each anchor replacement and assert the declared digest, so the file's own instrument checks the rollback.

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
| LANDED | on master, and nothing more than that. It is not a statement about any target's registry: a number can be LANDED and absent from production at the same time, so a row that is on master without being applied says both, separately. Flattening the two into one word is how a summary ends up claiming a migration is live when it is only merged |
| ALLOCATED | number held, file readable on a pushed branch; for anything that was CLAIMED, the readable file hashes to what the lane reported |
| CLAIMED | a lane reports the file cut and proven, and it exists only in that lane's working tree; recorded on the lane's word until the file is readable |
| RESERVED | number held for named work, no file yet |
| ROLLED BACK | the file ran and was rolled back on a target. Not in use yet: no rollback is recorded anywhere today, because none of the 207 `.sql` files under `supabase/rollback` on master writes a record that it ran (counted at 10:41). The state is here so it does not have to be retrofitted when the rollback record table lands |
| FREE | nobody holds it; ask before you take it |
| SPENT | landed or rolled back already, so a second file on that number can neither land nor apply |

**How a row becomes LANDED.** Only from the tree: the file at that number in `refs/heads/master`, its
blob read at the commit that added it, and the merge commit named in the row. A lane's report, a green
PR, or the file existing on a branch are not LANDED, and neither is a row written before the merge
landed. Read master again before marking the row: v56 carried 1161 as RESERVED for two hours after
`698584352` merged it, which is the second drift this list has had from the tree.

## The list

State as of 2026-12-08 05:30 EET, master `698584352`, with the two-way check run at that commit. It
was written as "state as of 2026-12-07 20:25 EET, master `e43453b9`", and that sentence was wrong for
two rows on the day it was written: 1022 and 1023 were already in `e43453b9`'s tree. Rows written
before v60 were read from every branch head at blob level rather than from branch names, at the commit
named in the row. Superseded rows are kept in place and marked; a number
that moved twice in one night is history someone will need later.

| Number | File | Held by | State |
| --- | --- | --- | --- |
| 1193 | `1193_pos_stock_batch_tables_write_refused_test.sql`, `1193_pos_stock_batches.sql` | #1251, head `14e8ac4f` | **MOVED to 1211, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1131. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1194 | `1194_pos_stock_wrappers_and_board.sql` | #1251, head `14e8ac4f` | **MOVED to 1212, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1132. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1195 | `1195_pos_stock_drop_second_writer.sql` | #1251, head `14e8ac4f` | **MOVED to 1213, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1133. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1196 | `1196_pos_stock_exact_kinds.sql` | #1251, head `14e8ac4f` | **MOVED to 1214, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1134. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1197 | `1197_pos_stock_availability_expiry_and_scope.sql`, `1197_pos_stock_availability_expiry_and_scope_rollback.sql`, `1197_reapply_is_a_noop_test.sql`, `1197_rollback_scope_test.sql` | #1251, head `14e8ac4f` | **MOVED to 1215, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1135. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1198 | `1198_pos_stock_drop_product_inventory.sql`, `1198_pos_stock_drop_product_inventory_rollback.sql` | #1251, head `14e8ac4f` | **MOVED to 1216, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1136. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1199 | `1199_pos_void_core_stock_and_deferred.sql`, `1199_pos_void_core_stock_and_deferred_rollback.sql` | #1251, head `14e8ac4f` | **MOVED to 1217, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1137. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1200 | `1200_pos_void_restore_ledger.sql` | #1251, head `14e8ac4f` | **MOVED to 1218, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1138. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1201 | `1201_pos_stock_ledger_ownership.sql` | #1251, head `14e8ac4f` | **MOVED to 1219, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1139. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1202 | `1202_pos_stock_consume_named_batch.sql`, `1202_pos_stock_consume_named_batch_rollback.sql`, `1202_pos_stock_consume_named_batch_test.sql` | #1251, head `14e8ac4f` | **MOVED to 1220, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1176, **which this ledger had never recorded**. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1203 | `1203_pos_stock_unbatched_sale.sql`, `1203_pos_stock_unbatched_sale_rollback.sql` | #1251, head `14e8ac4f` | **MOVED to 1221, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1177, **which this ledger had never recorded**. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1204 | `1204_pos_stock_records_incomplete_refusal.sql`, `1204_pos_stock_records_incomplete_refusal_rollback.sql` | #1251, head `14e8ac4f` | **MOVED to 1222, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1191, **which this ledger had never recorded**. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1205 | `1205_pos_stock_till_records_incomplete.sql`, `1205_pos_stock_till_records_incomplete_rollback.sql` | #1251, head `14e8ac4f` | **MOVED to 1223, 2026-12-08 11:16 EET - see that row.** ALLOCATED 2026-12-08 09:39 EET, renumbered from 1192, **which this ledger had never recorded**. Carried by that branch only; not on master, so ALLOCATED and not LANDED. It must land before any other PR takes a number in 1193-1205. |
| 1211 | `1211_pos_stock_batch_tables_write_refused_test.sql`, `1211_pos_stock_batches.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1193 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1212 | `1212_pos_stock_wrappers_and_board.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1194 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1213 | `1213_pos_stock_drop_second_writer.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1195 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1214 | `1214_pos_stock_exact_kinds.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1196 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1215 | `1215_pos_stock_availability_expiry_and_scope.sql`, `1215_pos_stock_availability_expiry_and_scope_rollback.sql`, `1215_reapply_is_a_noop_test.sql`, `1215_rollback_scope_test.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1197 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1216 | `1216_pos_stock_drop_product_inventory.sql`, `1216_pos_stock_drop_product_inventory_rollback.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1198 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1217 | `1217_pos_void_core_stock_and_deferred.sql`, `1217_pos_void_core_stock_and_deferred_rollback.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1199 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1218 | `1218_pos_void_restore_ledger.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1200 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1219 | `1219_pos_stock_ledger_ownership.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1201 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1220 | `1220_pos_stock_consume_named_batch.sql`, `1220_pos_stock_consume_named_batch_rollback.sql`, `1220_pos_stock_consume_named_batch_test.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1202 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1221 | `1221_pos_stock_unbatched_sale.sql`, `1221_pos_stock_unbatched_sale_rollback.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1203 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1222 | `1222_pos_stock_records_incomplete_refusal.sql`, `1222_pos_stock_records_incomplete_refusal_rollback.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1204 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1223 | `1223_pos_stock_till_records_incomplete.sql`, `1223_pos_stock_till_records_incomplete_rollback.sql` | #1251, head `14e8ac4f` | **VACATED 2026-12-09 07:14 EET - this number is dead (below master top 1230) and the file moves into the 1239-1251 block, keeping its order. Originally allocated 2026-12-08 11:16 EET, renumbered from 1205 on the parent's instruction.** #1251 carried 1193-1205; #1330's 1207 landed ahead of them, which put all thirteen at or below master's top, and a number below the top is a claim that the file will never run. Same order, same files, offset of 18. |
| 1224 | - | shift-identity lane | **ALLOCATED 2026-12-08 11:16 EET** on the parent's instruction, for the shift-identity fix on 1142's body. Above the tree top, so it will run when it lands. |
| 1225 | `1225_obligation_reminder_sweep_scheduled.sql`, `rollback/1225_obligation_reminder_sweep_scheduled_rollback.sql`, `tests/1225_obligation_reminder_sweep_scheduled_test.sql` | `cron/1225-obligation-reminder-sweep` (this row read "local, no ref" until 07:13 EET) | **VACATED 2026-12-09 07:13 EET - 1225 is a dead hole and the file moves to 1237.** Below master's top of 1230. Originally allocated 2026-12-08 11:17 EET, not landed. Registers `obligation-reminder-sweep` every 15 minutes calling `public._obligation_reminder_sweep()` (879:75), which nothing has ever called. No unschedule, no exception handler, plus a test that proves the job is active on the right schedule and that the ladder tells a captain once and not twice. Patch local, not pushed.  **Re-cut 11:34: the file now fixes the sweep as well as scheduling it** - whole-body replacement under a three-anchor count guard, `FOR UPDATE OF o SKIP LOCKED` before the insert, `status = 'open'` rechecked at both stamps, rollback restores 879's body. Patch sha256 `d70f660aacf21d3062400ee9d2e003f72cd25ca6c5ebb5eaa1c1c796f5149ff2`, local, not pushed. |
| 1226 | `1226_pos_sync_payment_sum.sql` (renumbered from 1120 by #1216's lane) | #1216, `cashier/1120-payment-sum` | **VACATED 2026-12-09 07:14 EET - 1226 is a dead hole and the file moves to 1252.** Below master's top of 1230. Originally allocated 2026-12-08 11:20 EET. #1216 carried `1120_pos_sync_payment_sum.sql`, which is below master's top of 1207, so the applier refuses it and reports success - CI could not see it because CI applies a fresh database in filename order. Not landed. |
| 1227 | `1227_two_insurance_switches.sql` | CI lane, `5b89ce0e5`, merged at `b5445d997` | **LANDED 2026-12-09**, read against master `b5445d997`. The CI lane's renumber of 1170 above the top. **This number was already allocated to my inventory fix when it landed** - that patch (sha256 `f3469afa0b282332507a8cbcf83fee959ff715e8d9b017ebc96730688bb991f7`) must not merge as 1227 and is re-cut at the first free number above the top, proposed 1229, pending the 09:00 registry read. |
| 1228 | `1228_product_stock_cannot_be_null.sql`, `rollback/1228_product_stock_cannot_be_null_rollback.sql`, `tests/1228_product_stock_cannot_be_null_test.sql` | local, no ref | **ALLOCATED 2026-12-08 11:30 EET, not LANDED.** NULL stock stops being a sellable state: backfill every NULL to 0 with a count either side, plus a BEFORE INSERT OR UPDATE OF stock_quantity trigger normalising NULL to 0, so `create_order`'s `is not null` guard always runs and zero refuses at placement. Patch sha256 `49d4941b24d15dacdb124e809f1088dbf11721b4e16451577ffc25f2b596d6b3`; the file is in the repository on branch `lane/1228-non-owner-refusal`, blob `1393ae00`. Its rollback does not restore the NULLs, because that would recreate the hole. |
| 1229 | (was the money chain lane's refund-findings migration; now 1234) | none | **DEAD - a hole in the sequence, not an allocation.** The money-chain file was cut here at 05:15 against a top of 1208. 1230 landed at `5133fc71d`, so 1229 is at or below master's top and the applier would refuse it on production while reporting success. Renumbered to 1234 by main's decision at 07:01. **1229 is not to be allocated to anything:** a hole costs nothing, a reused number costs a production migration. |
| 1230 | `1230_verification_reversal_reason.sql`, `rollback/1230_verification_reversal_reason_rollback.sql`, `tests/1230_verification_reversal_reason_test.sql` | admin lane, `admin/1230-verification-reversal-reason` (`0f0758f31` 2026-12-08 11:20:53, head `978b166f9`); **merged at `5133fc71d`** | **LANDED 2026-12-09 07:00 EET**, read against master `5133fc71d`. Blobs: migration `4e2634311`, rollback `c8e27e5ca`, test `d7ec1fdfb`. A verification reversal carries a reason, on 803's authority rule. The branch held the number eighteen hours before anyone else asked for it, so it kept it, and the file caught up with the number at `549367d82`. **Not live**: 1230 is above the recorded registry top (R1) of 1023. |
| 1231 | `1231_auto_sync_product_inventory_no_invented_stock.sql` (re-cut from 1227, which the CI lane took) | mine, allocated by main 2026-12-09 06:02 | **VACATED 2026-12-09 07:17 EET - this number is dead (below master top 1234) and the file is re-cut at **1253**.** Originally  1034's inventory half: an uncounted product opens at zero, badge derived from the count, no invented threshold. Cut only after the 09:00 registry read. |
| 1232 | `1232_product_stock_cannot_be_null.sql` (re-cut from 1228, which #1352 took) | mine, allocated by main 2026-12-09 06:02 | **VACATED 2026-12-09 07:17 EET - this number is dead (below master top 1234) and the file is re-cut at **1254**.** Originally  NULL stock stops being a sellable state: backfill to 0 plus a BEFORE INSERT OR UPDATE trigger, so `create_order`'s guard always runs. Cut only after the 09:00 registry read. |
| 1233 | `1233_admin_payout_usage.sql` | admin lane, allocated by main 2026-12-09 06:05 | **VACATED 2026-12-09 07:17 EET - this number is dead (below master top 1234) and the file is re-cut at **1255**.** Originally  `admin_list_payout_requests` gains `used_today`, `daily_limit`, `per_request_limit`, `remaining_today`, computed from 1023's `_payout_daily_used` and its limit functions. Free across all refs when allocated; the bundle is with CI. |
| 1234 | `1234_order_refund_invariant.sql`, `rollback/1234_order_refund_invariant_rollback.sql`, `tests/1234_order_refund_invariant_test.sql` | money chain lane, `lane/1229-refund-invariant`; **merged at `e42e0505d`** | **LANDED 2026-12-09 07:17 EET**, read against master `e42e0505d`. Renumbered from 1229 at merge (`81776f619`), bodies untouched: migration blob `3f7ec4f26` (883 lines), rollback `9e714b582` (602), test `d4c2948af` (563), identical to the blobs the branch carries. **Not live**: 1234 is above the recorded registry top (R1). |
| 1235 | `1235_merchant_insurance_refusals_report_failure.sql`, `rollback/1235_merchant_insurance_refusals_report_failure_rollback.sql` | **merged at `6ef5429ee`** (master) | **LANDED 2026-12-09 08:02 EET**, read against master `6ef5429ee`. Migration blob `d8a2ffc68`. No test file came with it. **Not live**: above the recorded registry top (R1). |
| 1236 | `1236_references_trigger_client_surface.sql`, `rollback/1236_references_trigger_client_surface_rollback.sql` | **merged at `6ef5429ee`** (master) | **LANDED 2026-12-09 08:02 EET**, read against master `6ef5429ee`. Migration blob `d576b2d4d`. No test file came with it. **Not live**: above the recorded registry top (R1).  **ITS OWN TEST CANNOT RUN ON PRODUCTION, and that is a finding rather than a footnote.** `supabase/tests/906_references_trigger_client_surface_test.sql` asserts the `_906_*` record tables by name, and those do not exist on production because 906 never ran there, so 1236's production delivery rests on its own postcheck and on nothing else. And the test would not have passed there even after 1236 applies: its check C required 16 default-ACL rows and the presence of `supabase_functions`, which is four schemas at four rows, while production has three schemas and no `supabase_functions` at all - the same fixed-list defect that refused 906 and 1236 themselves, reproduced in the test that was meant to catch it. Measured 2026-12-09 on three fixtures: 0 rows with the set empty, 12 on production's shape, 16 on a built database, and the landed assertion is green only on the third. Proposed, not applied: `906-test-default-acl-shape.patch`, 5,299 bytes, sha256 `8b29c7028023c9c0a0a43448fbeded7929205e09002db7ab85cfd23371d464b5`, blob `09e9df17`, replacing the count and the name list with the measured-set shape (every member carries four, PUBLIC refused, the set and the counts printed), proved green on all three worlds and red on a member at three and on a PUBLIC grantee. **What 1236 needs to be verified on production: it applies there - 1236 clears every reading of the registry - and this patch lands, so the test can be run afterwards and mean something.** |
| 1237 | `1237_obligation_reminder_sweep_scheduled.sql`, `rollback/1237_obligation_reminder_sweep_scheduled_rollback.sql`, `tests/1237_obligation_reminder_sweep_scheduled_test.sql` | #1346, `cron/1225-obligation-reminder-sweep`; **merged at `a99a6477`** | **LANDED 2026-12-09 08:11 EET**, read against master `a99a6477`. Blobs: migration `7ae61d1a2` (173), rollback `8980d0671` (105), test `017b8f5c3` (112). Registers `obligation-reminder-sweep` every 15 minutes calling `public._obligation_reminder_sweep()` (879:75) and fixes the sweep's missing lock as a whole-body replacement under a three-anchor count guard. **Not live**: 1237 is above the recorded registry top (R1). v106 wrongly recorded this number as dead; it was alive at one above the top and it landed, which is the corrected entry proving itself. |
| 1238 | **not used** | - | **UNUSED, not allocated.** 1206 was the intended file and is closed as superseded: master's 906 already revokes REFERENCES and TRIGGER for anon and authenticated (`906:383`) and handles the default ACLs, and 1206's postcheck asserts zero remaining, which cannot pass where 906 has run. The number is a hole and is not to be given to anything. |
| 1239-1251 | #1251's thirteen, `1211`-`1223` renumbered in order: 1239<-1211, 1240<-1212, 1241<-1213, 1242<-1214, 1243<-1215, 1244<-1216, 1245<-1217, 1246<-1218, 1247<-1219, 1248<-1220, 1249<-1221, 1250<-1222, 1251<-1223 | `lane/1131-1139-pos-stock`, allocated by main 2026-12-09 07:13; **merged at `3ac1be473`** | **LANDED 2026-12-09 09:27 EET**, read against master `3ac1be473`, top 1252. The block landed as one commit, `be8fafd6d` "Renumber the pos_stock block 1211-1223 to 1239-1251, and re-pin 1242 against 1234's body" (07:22:33 EET). Blobs and lines: 1239 `56b8715f0` 1006 + test `4689c378f` 204; 1240 `f81358f04` 265; 1241 `ed910e1a5` 116; 1242 `42aa2897b` 894; 1243 `c1a44b81b` 1067 + rollback `86ad90ebf` 730 + tests `e6610958f` 36, `6a0290e26` 153; 1244 `28b52841c` 433 + rollback `3d0a5d656` 66; 1245 `555320956` 133 + rollback `a4b1ddf1d` 142; 1246 `40db9dda4` 127; 1247 `c5a85f946` 641; 1248 `48e3db708` 242 + rollback `3168d405a` 151 + test `8a8e6bb9f` 89; 1249 `eb97b301b` 257 + rollback `9dc672ae3` 170; 1250 `05f0de7cb` 92 + rollback `ed51ff52c` 61; 1251 `499cc6c4c` 98 + rollback `bc2d035c6` 71. **No rollback file for 1239, 1240, 1241, 1242, 1246 or 1247, and the reason for each, recorded so the absence is a decision and not a blank:** **1247** ships none deliberately and says so in its own header - "a rollback here would restore bodies that double-count the ledger" (`1247:63-66`). **1242** re-emits bodies under a pin that names its pre-image digest (`1242:12` names `ef4a087d81414bc10f869316942ce7be / 6499`), so a rollback is expressible from the pin and the file does not ship one - **a gap, not a decision**. **1246 HAS A ROLLBACK as of 13:35 EET**, written by the keeper: `supabase/rollback/1246_pos_void_restore_ledger_rollback.sql`, 77 lines, patch `1246-rollback.patch` sha256 `6927f4ddbadb83b32faf26e851982bdc42f9284cef089bb289ff649aa5b1b459`, cut on master `05c08da3c`, local, not pushed. It removes the block 1246 inserted after its anchor and asserts the pre-image `8372914b34208fbcc32b4b741a5214a7 / 5435`; it refuses when the live body carries the block but is not the post-image `28f41f42c63c7c30f8d10c24d4d5bf97 / 6111`, and returns a NOTICE with no change when the block is absent, so re-running it is harmless. **Proved on the scratch chain `sc1` (built to master `cb620b35a`) in four steps:** rollback run takes the body to `8372914b / 5435`; second run gives the NOTICE and no change; re-applying 1246 takes it back to `28f41f42 / 6111`; and with the body perturbed inside a transaction to `1d73b53d / 6135` the rollback raised instead of editing it, and the body read back as `28f41f42 / 6111` after the transaction was rolled back, so the refusal left no trace. Six gates exit 0 with the file in `supabase/rollback`: coverage population 234 to 235, rollback file and rollback SQL both 243 to 244, filenames 473 conform, numbers clean. **1241** drops `trg_auto_sync_product_inventory` and `auto_sync_product_inventory()` (`1241:96-97`) and re-emits `admin_upsert_product`; the dropped function's body survives in `000_baseline.sql`, so a rollback is reconstructible but not shipped - **a gap**. **1239** creates five tables (`pos_stock_batches`, `pos_stock_levels`, `pos_stock_receipts`, `pos_stock_ops`, `pos_alert_dismissals`) and re-emits the writers around them; a rollback would have to drop those tables and restore the pre-1239 bodies, and none is shipped - **the largest gap of the six**. **1240** re-emits `adjust_stock` and `set_stock_absolute` onto `pos_stock_apply`; a rollback would restore their previous bodies, and none is shipped - **a gap**. Five gaps and one decision is the honest count; nothing here is a reason to write a rollback tonight, and none was written. **Not live:** above production's registry top of 1023 (R1), so none of it has run there. |
| 1252 | `1252_pos_sync_payment_sum.sql`, renumbered from 1226 (itself renumbered from 1120 by #1216's lane) | #1216, `cashier/1120-payment-sum`, allocated by main 2026-12-09 07:13; **merged at `3ac1be473`** | **LANDED 2026-12-09 09:27 EET**, read against master `3ac1be473`, top 1252. Blobs: migration `09d88cba0` (246), rollback `1e240855a` (323), test `568481e68` (274). Renumbered from 1226 in `559f9658c` (07:18:44 EET) and carried onto master by the merge. **Not live:** above production's registry top of 1023 (R1). |
| 1253 | `1253_auto_sync_product_inventory_no_invented_stock.sql` (re-cut from 1231, which died at 07:15:44) | mine, allocated by main 2026-12-09 07:17 | **DEAD 2026-12-09 10:36 EET - below the top of 1256, read at master `661cb9873`: a file at this number would be refused by the applier while it reported success.** It was held for a second reason as well - it contradicts 1241's drop - so nothing is lost by the number dying. **ALLOCATED, not LANDED.** 1034's inventory half: an uncounted product opens at zero, badge derived from the count, no invented threshold. Cut only after a fresh read of master's top at cut time. |
| 1254 | `1254_product_stock_cannot_be_null.sql` (re-cut from 1232) | mine, allocated by main 2026-12-09 07:17 | **DEAD 2026-12-09 10:36 EET - below the top of 1256, read at master `661cb9873`: a file at this number would be refused by the applier while it reported success.** It was held for a second reason as well - it contradicts 1239:30 - so nothing is lost by the number dying. **ALLOCATED, not LANDED.** NULL stock stops being a sellable state: backfill to 0 plus a BEFORE INSERT OR UPDATE trigger, so `create_order`'s guard always runs. |
| 1255 | `1233_admin_payout_usage.sql`, re-cut from 1233 | admin lane (stood down, branch parked), allocated by main 2026-12-09 07:17 | **DEAD 2026-12-09 10:36 EET - below the top of 1256, read at master `661cb9873`: a file at this number would be refused by the applier while it reported success.** The admin lane is stood down and its branch parked, so nothing is lost by the number dying. **ALLOCATED, not LANDED.** `admin_list_payout_requests` gains `used_today`, `daily_limit`, `per_request_limit`, `remaining_today`, computed from 1023's `_payout_daily_used` and its limit functions. **Nothing is cutting it tonight.** |
| 1256 | `1256_qr_shortfall_insurance_closed.sql`, with `rollback/1256_qr_shortfall_insurance_closed_rollback.sql`, and `migrations/DEPENDENCIES.txt` +2 lines. **No test file of its own:** the coverage is **+165/-13 inside `tests/749_settlement_fix_test.sql`, measured over master `3ac1be473..661cb987`** | `fix/1256-qr-shortfall-insurance-closed`, head `488a477e7`, added by `c1e497203` (10:03:08 EET); **merged at `661cb9873`** | **LANDED 2026-12-09 10:32:28 EET**, read against master `661cb9873`, top 1256. Blobs: migration `1724a8528` (299), rollback `77fee7660` (214). While the insurance switch is closed, a QR shortfall stays the captain's open debt instead of becoming merchant-borne, and the obligation is carried as a new open goods row rather than settled for the cash that arrived. **Not live:** above production's registry top of 1023 (R1). |
| 1257 | `1257_money_table_client_doors_shut.sql`, with `rollback/1257_money_table_client_doors_shut_rollback.sql` and `tests/1257_money_table_client_doors_test.sql` | #1373, `fix/1257-money-table-doors`, **opened 2026-12-09 10:50:46 EET** (08:50:46Z), head `2d897bf66` (13:15:48 EET) | **ALLOCATED, open, not landed.** Blobs at that head: migration `af5c52abb` (107), rollback `65b33de63` (108). Shuts the client doors on the two money tables - `platform_settlements` and `pos_sales` - and re-pins `cashier_policy_pins` for `pos_sales` in the same commit that swaps the policy, because the swap and the DELETE revoke each move the pin's hash. **Measured on a scratch chain, not reasoned:** baseline pin md5 `596aba31b776d0de844c88c4f261b34a`; DELETE revoke alone `42802e2f3d92c7c6f078b04f299a4e64`; policy swap alone `c2d573e7be201f8bc0639ec4567448ec`; both `fafc799502cc69f232a71351587338c1`. My re-pin patch is `1257-pin-repin.patch`, sha256 `5049cb3b577c55f2ade46951b55c97fed7baf8bb97bcc55a2b85066b3d859d51`, local, not pushed; it went into the branch clean at `2d897bf66`, additive only. Master carries 21 `cashier_policy_pins` rows; 1257 touches only `platform_settlements` (unpinned) and `pos_sales` (pinned), so it is the only pinned table whose hash moves. |
| 1258 | `1258_cancel_remainder_claimable.sql`, with `rollback/1258_cancel_remainder_claimable_rollback.sql` and `tests/1258_cancel_remainder_claimable_test.sql` | master, added by `3d767630e` (2026-12-09 11:19:58 EET, "a customer who was partly refunded and then cancels can claim the rest") | **LANDED 2026-12-09**, read against master `05c08da3c`, top 1260. Blobs: migration `353175d68` (139), rollback `7d8276579` (84), test present. A customer who was partly refunded and then cancels can claim the remainder, capped by the existing check, so a stale or repeated claim cannot exceed it. The file pins `request_refund`'s body before it replaces it (`783a6778cbdb1df0546b21cdf1b03e7d`, 2,900 characters) and refuses to apply over any other body - which is how I confirmed this database had it: the installed body is `3c946a5d0fee4d5ff58cefa42795f4a5`, 4,139 characters, the file's own text plus the leading newline `prosrc` carries. **Not live:** above production's registry top of 1023 (R1). |
| 1259 | `1259_cashier_keys_default_qualified.sql`, with `rollback/1259_cashier_keys_default_qualified_rollback.sql` (6 lines) and `tests/1259_cashier_keys_default_qualified_test.sql` | #1376, `ci/1259-cashier-keys-default`, **opened 2026-12-09 11:03:10 EET** (09:03:10Z) | **ALLOCATED, open, not landed.** Blobs: migration `7675d66ce` (51), rollback `afc7ecc14` (6). |
| 1260 | `1260_backup_roles_sequence_select.sql`, with `rollback/1260_backup_roles_sequence_select_rollback.sql` (15 lines) and `tests/1260_backup_roles_sequence_select_test.sql` | master, added by `e30b62a0e` (2026-12-09 12:02:07 EET, "let the production backup roles read sequences, so pg_dump can finish") | **LANDED 2026-12-09**, read against master `05c08da3c`, top 1260. Blobs: migration `d97039873` (86), rollback `3fa660230` (15). Grants `SELECT ON ALL SEQUENCES` and the matching default privileges to `backup` and `backup_ro`, **only if the role exists**, and says which it skipped; neither exists on staging or on a local stack, which is the normal state off production, so the file applies clean there and does nothing. `nextval` and `setval` are not granted. Its postcheck names every sequence in `public` for the role and raises on any it cannot read. **Not live:** above production's registry top of 1023 (R1). |
| 1261 | `1261_anon_admin_users_driver_obligations_shut.sql` with `tests/1261_anon_admin_users_driver_obligations_test.sql`, and **`rollback/1261_anon_admin_users_driver_obligations_shut_rollback.sql` as of 13:31 EET** (45 lines, written by the keeper; patch `1261-rollback.patch`, sha256 `38c6666186d4543304a70a1b6c4077bed1e1a69842237db36e2cc4f94dddf52c`, against head `c26a32026`, local, not pushed) | #1384, `ci/1261-anon-revoke`, **opened 2026-12-09 12:03:34 EET** (10:03:34Z) | **ALLOCATED, open, not landed.** Blob `a588c78a8` (44). Shuts anon EXECUTE on `admin_users` and `driver_obligations`; the migration revokes ALL on both and its postcheck proves anon holds nothing. **The rollback restores what a chain without 1261 actually had, measured rather than assumed:** `admin_users` `{postgres=arwdDxt,anon=r,authenticated=arwd,service_role=arwdDxt}`, `driver_obligations` `{postgres=arwdDxt,service_role=arwdDxt}` - so anon gets SELECT back on `admin_users` and nothing on `driver_obligations`, because 448 took its writes and 879 its SELECT there, and 1261 removed nothing to give back. Round-tripped on a scratch chain and the refusal proved: with anon granted SELECT on `driver_obligations` by hand the rollback raises and leaves the table as it found it. Six gates exit 0 at that head. **The gap this row used to record is closed** - and the coverage checker could not have seen it either way, because it enumerates migrations that already ship a rollback. |
| 1262 | `1262_insurance_zero_hold_release.sql`, with `rollback/1262_insurance_zero_hold_release_rollback.sql` and `tests/1262_insurance_zero_hold_release_test.sql` | #1387, `lane/1262-insurance-zero-hold-release`, **opened 2026-12-09 12:46:09 EET** (10:46:09Z), head `3c21f59d0` | **ALLOCATED to the cashier lane by main's 13:24 ruling - first PR opened with the number owns it.** Blobs: migration `6035f273c` (170), rollback `b331efaa5` (61). It was briefly held by two branches: #807 was renamed into 1262 at 13:11:20 on main's earlier 13:06 ruling, made without knowing this file had existed since 12:45:52. #807 has moved to 1267 and the collision is closed. **Not on master.** |
| 1263 | `1263_default_acl_client_writes_postcheck.sql`, **no rollback file** | #1391, `ci/1263-default-acl-postcheck`, **opened 2026-12-09 13:12:08 EET** (11:12:08Z), pushed by the CI lane | **ALLOCATED, open, not landed.** Blob `4cb58d296` (123). A postcheck-only migration: it asserts an invariant about the public schema's default ACL and creates nothing, so it needs no rollback. Table-based by main's 13:11 ruling - it reads `pg_default_acl` for every role holding a default ACL in `public` rather than `supabase_admin` alone, raises naming `current_user` and `pg_has_role(current_user,'supabase_admin','MEMBER')`, and carries no EXCEPTION handler. Five harness cases were run before it was cut: the non-member refusal, the member pass, the extension exclusion, the clean pass, and the read-back that proves the file changed nothing.  **DEAD 2026-12-09 17:05 EET, AND IT NEVER REACHED THE TREE.** The file exists only on PR #1391 - branch `ci/1263-default-acl-postcheck`, head `e230eb873`, base master, opened 13:12:08 EET, last touched 13:20 EET, open and unmerged; master carries no 1263 file and no local ref carries one. Production's registry high-water is 1285, so the applier refuses 1263 for good. The two options, neither taken here: renumber it above the line, or keep the number and document it as permanently below the mark with its reason. If it is renumbered, the lane should say which of 1263, 1276 (#1456) and 1284 is the postcheck and which are the assertions.  **DECIDED 2026-12-09 17:10 EET: it stays dead, documented, and the number is not reused.** #1391 is closed as superseded - the outcome, not an intention. A postcheck inside a migration runs once, when the file is applied, and its own replay guard stops it running again, so it cannot be a detector; 1263 also reads `public` only while the measured census spans six schemas. The invariant is owned in three parts - 1284's pre-image as the guard, a scheduled check outside the applier path as the detector, and 1263 as neither - and the three parts are written out in the v138 header. |
| 1264 | `1264_pos_catalog_unit_and_sku_and_widened_pull.sql`, with `rollback/1264_pos_catalog_unit_and_sku_and_widened_pull_rollback.sql` (266 lines) and `supabase/harness/1264_rollback_proof.sh` | #1393, `feat/pos-catalog-model-and-pull`, **opened 2026-12-09 13:14:59 EET** (11:14:59Z), head `4f6879fdf`; the harness is in the same PR at head `33b99aaf3` | **ALLOCATED BY THE LANE, not by me - recorded as a tree fact.** Blobs: migration `8f68303e1` (329), rollback `c4aca22d4`. Adds `products.unit`, the sku index `products_merchant_sku_uq`, and a widened `cashier_sync_pull`. Its rollback proof compares the rolled-back schema against a dump of a chain built **without** 1264, which is the right pair; at head `33b99aaf3` the reference guard greps `unit text` over the whole dump, so it refuses a correct reference because `public.radar_thresholds.unit text` matches - the guard has to be scoped to the `products` block. Measured by me on a reference built at 13:22 EET (chain database `sc1` plus 1260) and a single-use copy of the 1264 database: the post-rollback public schema is byte-identical to that reference, the pre-rollback schema differs by 35 lines, and the rollback's own postcheck passes on the rolled-back schema. |
| 1265 | `1265_wallet_topup_execute_revoke.sql`, with `rollback/1265_wallet_topup_execute_revoke_rollback.sql` (43 lines) and `tests/1265_wallet_topup_execute_revoke_test.sql` | #1397, `fix/wallet-topup-execute-revoke`, **opened 2026-12-09 13:24:35 EET** (11:24:35Z), head `3cc77e7fa` | **ALLOCATED to the money lane - first PR opened with the number owns it.** Blobs: migration `be81328a3` (90), rollback `c0577dc91` (43). Revokes EXECUTE on `wallet_topup` from authenticated and anon. **Its premise is measured on production, not assumed:** both signatures of `wallet_topup` carry `proacl` = `{postgres=X/postgres,service_role=X/postgres}`, so authenticated has no EXECUTE there today; the grant the tree carries is above production's high-water of 1023 and arrives with the deploy. **Not on master.** **CORRECTED 2026-12-09 16:22 EET: this row's claim that the grant the tree carries "arrives with the deploy" was wrong, and the blind spot is the one v133's rule 10 names.** 218's `218_rpc_grant_lockdown.sql:10-19` loops over `proname IN ('wallet_topup','wallet_refund','apply_coupon','run_member_engines','log_admin_action','write_audit','create_order_idempotent')` and revokes EXECUTE from public, anon and authenticated by name; nothing later restores it, and a chain-to-1265 measurement gives `proacl` of postgres and service_role only. 218's tail also does `ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC`. The baseline line that appears to grant it is a 2026-11-21 snapshot taken the day before 218 ran |
| 1266 | `1266_create_topup_request_rejects_nan_and_infinity.sql` (218 lines, blob `553f7ae9e`), `rollback/1266_create_topup_request_rejects_nan_and_infinity_rollback.sql` (127 lines, blob `5b0e0ad8e`) and `tests/1266_create_topup_request_rejects_nan_and_infinity_test.sql`, read at branch head `885f1ffd8` (13:27:40 EET) | #1398, `fix/create-topup-request-nan`, **opened 2026-12-09 13:27:44 EET** (11:27:44Z) | **ALLOCATED to the money lane by main 2026-12-09 13:25 EET; PR opened 13:27:44.** "1266: create_topup_request refuses a NaN or infinite amount" - the guard the production read made moot for the top-up half but which the tree still needs, because a NaN amount passes `p_amount > 0` in the tree's `wallet_topup` and compares greater than any total. **Not on master.** | **Two pins, two shapes, on purpose, and the shape is part of the pin:** pre-image `md5(rtrim(prosrc, E'\n'))` = `1f92b3307d4ac0e5b7191a9b091e6285`, stripped length 4068 (raw `length(prosrc)` 4069); post-image `md5(rtrim(prosrc, E'\n'))` = `0a048a545c7ef0b2547711941024eec5`, stripped length 4589 (raw `length(prosrc)` 4590). **The post-image figures replace `da661b39` / 4500, which were the body while a false comment was still inside it** - the zero-amount lane re-ran and found three more of the same defect, one of them that comment, so the installed body changed and the pin with it. Both parts of each pin now come from one text: digest and length are the same shape. **The defect this replaces:** the guard computed the rtrim digest and compared it against the raw one, so it raised on the body it was written for, every time, and both database-building CI jobs were red. Re-pinning without noticing which shape each number is would have kept the bug. **Measured, not repeated:** on a chain built to 1265, `create_topup_request(numeric,text,text,text,text,text)` has `length(prosrc)` 4069, `md5(prosrc)` `ae812823bd61eb58abbf562305ea4803`, `md5(rtrim(prosrc,E'\n'))` `1f92b3307d4ac0e5b7191a9b091e6285`, rtrimmed length 4068 - one trailing newline, which is the whole of the gap. The fix is held by the CI lane on top of `885f1ffd8` with master `a02d4477b` merged; the branch `fix/create-topup-request-nan` still carries the old comparison (`md5(rtrim(...))` against `ae812823`, `:61` and `:64`), so the file on that ref is the buggy one and 1266 is not in the queue.
| 1267 | `1267_remittance_scan_lock_order.sql` (509 lines, blob `13cbddb29`, unchanged content through two renumbers) and `rollback/1267_remittance_scan_lock_order_rollback.sql` (167 lines, blob `52c2cfc4c`), plus the two path constants in `supabase/harness/904_remittance_scan_lock_order_harness.sh` | #807, `wlock-remittance-scan-lock-order`, **opened before 2026-12-08 01:17:50 EET** - older than every PR the GitHub listing reaches at 100 - and it has carried **1260**, then **1262** from 13:11:20, then **1267** from 13:28 EET | **ALLOCATED, renumbered twice, not on master.** 904's lock-order work: the remittance scan locks its order set before it takes the captain's insurance account, and `confirm_handoff` takes the account before the handoff row. **The rollback drops `public._904_handoff_refusal(uuid, boolean)`** behind a body precondition that refuses unless the installed body carries `COMPLAINT_OPEN`, `CAPTAIN_CHANGED` and `IF NOT p_settles THEN RETURN NULL; END IF;`; that closes `GAP 1262_remittance_scan_lock_order` in the coverage checker, and on a scratch chain the drop runs, a second run says there is nothing to drop, and with a foreign body installed the file refuses while leaving both restored bodies untouched (read back, not assumed). **The helper is reachable by `service_role`, measured:** `has_function_privilege` false for anon and authenticated, true for service_role, `proacl` = `{service_role=X/postgres,postgres=X/postgres}`, because the default ACL for postgres-owned functions in this schema grants service_role and the file's `REVOKE ... FROM PUBLIC, anon, authenticated` never names it. Under the service key `auth.uid()` is NULL so it returns NULL and discloses nothing; reported, not changed. The renumber patch is `807-renumber-1267.patch`, sha256 `68732fea1d6bbddb5f1f8502ba01bea9c9e0532eb856baa99de37d00189e5d6e`, cut and verified at head `547729ab19322106ed35bcfd11de33d056b82bf` (three files, 2 insertions, 2 deletions, renames only, six gates exit 0 there); the renumber is in the repository as `supabase/migrations/1271_insurance_switch_missing_row.sql` on PR #1423, blob `00a0fdd7`. |
| 1268 | `1268_checkout_expected_total.sql` | checkout lane, `fix/1054-checkout-expected-total` | **ALLOCATED** (by the keeper, this session), file on that ref. Read at master `a02d4477b`, 15:20 EET: master carries nothing at 1268 |
| 1269 | `1269_r2_image_gate_cdn_origin.sql` | `feature/r2-public-images` and `feature/r2-public-images-rebased` | **ALLOCATED** (by the keeper, this session), file on both refs. Master carries nothing at 1269 |
| 1270 | `1270_default_privileges_stop_granting_client_writes.sql` | #1373's lane, `ci/1270-default-privileges` | **ALLOCATED**, patch `1270-default-privileges-v2.patch` (fd21dcc0) cut and proved this session; the file is in the repository on PR #1417 as `supabase/migrations/1270_default_privileges_stop_granting_client_writes.sql`, blob `faf10edf`. Master carries nothing at 1270 |
| 1271 | `1271_insurance_switch_missing_row.sql` | #1423, `fix/1267-insurance-switch-missing-row` | **ALLOCATED to #1423 by main's 15:06 ruling** - it keeps 1271, both lanes signed at `a4f559af`. The file was renamed from 1267 to 1271 and carries the number the ruling gave it. Master carries nothing at 1271 |
| 1272 | `1272_obligation_cause_and_refund_outcome.sql` | money chain lane, `fix/1272-obligation-cause` | **ALLOCATED**, file on that ref (commit `b029ec390`, 15:04:19 EET), **PR #1427** - confirmed by main at 15:22 EET, and the reviewer read the file at that branch's head, so the PR number is recorded rather than inferred from the commit. `_obligation_cause_default` is 1272's and does not exist on production, which is expected because 1272 is not merged |
| 1273 | `1273_rls_admin_branch_gate_and_settlement_scope.sql` | `fix/1273-rls-admin-branch-gate` | **CLAIMED BY ITS FILE** - the branch carries the file, so under the ownership rule the file's PR owns 1273 from the minute that PR opened. Master carries nothing at 1273 |
| 1274 | `1274_cashier_stock_ledger_and_batches.sql`, name set by the keeper; with `rollback/1274_cashier_stock_ledger_and_batches_rollback.sql` and `tests/1274_cashier_stock_ledger_and_batches_test.sql` | cashier inventory lane | **ALLOCATED 2026-12-09 15:27 EET, CUT AND HELD - not in flight.** It is written and tested before Elsayed approves the screens it serves and is not pushed until he does, so nothing about it is a claim that a file is coming to master soon. It creates two SECURITY DEFINER read functions, `cashier_stock_ledger(merchant, product, limit, before)` and `cashier_stock_batches(merchant, product)`, both callable by the shop owner or an admin only, REVOKE from PUBLIC and anon, GRANT to authenticated, and it adds `COMMENT ON FUNCTION cashier_inventory_board`; no other object and no change to an existing body. **DEPENDENCIES: `1274 requires 1239 1240`** - 1239 creates the `pos_stock_batches` and `pos_stock_moves` tables the two reads walk, and 1240 creates `cashier_inventory_board`, which is the function the comment lands on. 1242 and 1243 re-create that board body, but a COMMENT survives `CREATE OR REPLACE FUNCTION`, so the comment needs no edge to either. **Number history:** reserved at 15:06 for `fix/1271-zero-amount-hold-release`, **released at 15:24** when that branch turned out to be superseded by #1387 (no open PR, and a second independent implementation pinning the same 907 body at `d5323c5a` / 2155), and **re-claimed at 15:27** by the cashier inventory lane. The released row stays in this history rather than being overwritten, because the number was free for exactly the three minutes between those two readings |
| 1275 | no file yet | merchant lane, #1081's re-cut | **ALLOCATED 2026-12-09 15:21 EET** on main's request: the first number above 1260 that no ref carries, with 1261-1267 held by files in flight, 1268-1273 carried by refs, 1274 reserved, and 1270 taken by the default-privileges file. The re-cut is a whole-body replace of a function master has at `6665b8d8` / 2175; the file must assert that body, change the default and the COALESCE line, and postcheck that 1242's stock_kind lines and 1243's availability line survive in the body it writes. **The condition travelled with the number, and it has arrived:** the keeper handed it to main at 15:21 EET with the allocation, main relayed it to the merchant lane, and that lane is cutting against 1275 with the condition attached - so this row and that PR body state the same thing. The keeper cannot message a lane directly; main is the relay, and this row records that the relay happened rather than that the condition merely exists |
| 1276 | `1276_default_acl_anon_write_assert.sql`, with `rollback/1276_default_acl_anon_write_assert_rollback.sql` and `tests/1276_default_acl_anon_write_assert_test.sql` | `fix/1276-default-acl-assert`, head `28fd64f35`, cut on master `1aa43cadb` | **ALLOCATED, CUT AND PROVED, LOCAL, NOT PUSHED.** It asserts the default-ACL invariant instead of performing the revoke: `supabase_admin`'s default ACL must not grant anon INSERT on tables, and the assert names `current_user` and `pg_has_role(current_user,'supabase_admin','MEMBER')` when it fires. Patch `1276-default-acl-assert.patch`, sha256 `f32fd5af1e64b5e92acff685a0df2baf9c11902eaf2b9d7da2c061cf8998fe8b`. Proved: clean apply exit 0 with the denominator in the first line ("examined 2 default-ACL row(s) for tables: 2 in schema public, 0 global"); a permissive anon INSERT grant makes it exit 3 with the naming message; revoking makes it exit 0 again; the mutant makes the test red at line 72; the rollback end-state diff is empty over 1048 functions with comments; six gates 0. **Its application to production is a decision, not a step:** if the `supabase_admin` default there is still permissive, 1276 fails by design and names the role  **BELOW THE LINE: production's registry high-water is 1285, so 1276 can never be applied as a migration.** Its predicate is not the one 1284 asserts: it flags anon table-write bits on default ACLs, for any owner role, in `public` and global scope, where 1284 asserts the REFERENCES/TRIGGER census per schema. If the predicate is wanted it belongs in the scheduled check outside the applier path, whose first query its function body already is. See the v138 header. |
| 1277 | `1277_drop_msr_4arg_wrapper.sql`, with `rollback/1277_drop_msr_4arg_wrapper_rollback.sql` and `tests/1277_drop_msr_4arg_wrapper_test.sql` | `fix/1277-drop-msr-4arg-wrapper`, head `d4fca795e`, cut on master `1aa43cadb` | **ALLOCATED, CUT AND PROVED, LOCAL, NOT PUSHED.** Drops `merchant_stop_remittance(uuid,numeric,text,text)` - 907:920's four-argument wrapper, a second SECURITY DEFINER entry point on a money path, reachable by `authenticated`, settling an obligation with no captain check - and keeps the five-argument body with 907's guard. Settled from call sites rather than from the body: no client in `lib/`, `pos/` or `web/` has ever named it and `git log -S` returns no commit. Patch `1277-drop-msr-4arg.patch`, sha256 `d19861f350f966cebfb8462c1fd0e6519a9272d4e52130d3a4b6628e1a061138`. Proved: apply exit 0, test exit 0, the mutant without the DROP refused by its own postcheck (exit 3) and the test red at line 55, a non-delegating body refused before the drop, the rollback restores the wrapper with its grants and a second run is a no-op, end-state diff empty over 1048 functions on signature/ACL/body md5/SECURITY DEFINER; six gates 0 |
| 1278 | `1278_pos_stock_admin_region_scope.sql`, with `rollback/1278_pos_stock_admin_region_scope_rollback.sql` and `tests/1278_pos_stock_admin_region_scope_test.sql` | `fix/1278-pos-stock-admin-region-scope`, head `7f3514f40`, cut on master `1aa43cadb` | **ALLOCATED, CUT AND PROVED, LOCAL, NOT PUSHED.** 1239 shipped five policies and `pos_stock_apply` as `is_merchant_owner(merchant_id) OR is_admin()`; since 617 `is_merchant_owner` is owner-only, so the second disjunct was the whole admin door and `is_admin()` carries no region - any active admin passed it for any merchant. 359 exists for exactly this pattern and says so in its header, and 1239 put it back. 1278 routes both through `_merchant_owner_or_scoped_admin`. Measured: an admin assigned to region B read merchant A's stock batch and got past the write door before; 0 rows and FORBIDDEN after; the in-region admin, the merchant owner and the platform owner unchanged. Patch `1278-pos-stock-admin-region-scope.patch`, 27,961 bytes, sha256 `af18e6f9fc0f5c310ab19b3fe09c247d88c8f42d728574670bec6a4f0b80aad5`. The rollback restores the unscoped predicate and says in its own header that a rollback re-opens the hole. Proved on a fixture, because the from-empty chain has no zero-argument `is_admin()` and no `is_merchant_owner`: it proves the door's logic and not that production's region tree maps any merchant where you think it does |
| 1279 | `1279_pos_stock_remaining_admin_doors.sql`, with `rollback/1279_pos_stock_remaining_admin_doors_rollback.sql` and `tests/1279_pos_stock_remaining_admin_doors_test.sql` | `fix/1279-pos-stock-remaining-admin-doors`, head `797a2dd2a`, stacked on 1278's branch | **ALLOCATED, CUT AND PROVED, LOCAL, NOT PUSHED. This number stands.** Nine sites in the tree are seven live surfaces: `cashier_inventory_board` is created at 1240:116 and replaced twice, so only 1243:759 is in the tree and a migration that edited the first two would be editing code that never runs. `cashier_shortage_list` is a fourth distinct case - its owner half is `_is_merchant_owner_only`, not `is_merchant_owner` - and its rollback reverses to that helper for the same reason. `pos_stock_backfill_log` has no merchant column, no client reader and two definer writers, so its authenticated SELECT policy is dropped rather than kept. Patch `1279-pos-stock-remaining-admin-doors.patch`, 52,687 bytes, sha256 `02e93fe52a0ef165811a6fcd7399483a547fec46b891b84bc28fed6a20aa8c8f`; it carries 1278's three files too because it is stacked, and the change is 1279's three. Proved: seven mutants, one per door, each reverted on a fresh copy, all seven red and each naming its own door, clean tree green; six gates 0. Header records the lane's two refusal shapes (`'Not authorized'` raised by three doors, `{ok:false,code:'FORBIDDEN'}` returned by two) as known and not fixed here |
| 1280 | `1280_refusal_reason_code.sql` (name to be set by its lane) | money chain lane | **ALLOCATED 2026-12-09, moved here from 1279 by main's ruling.** That lane independently cut a 1279 for the refusal-reason code minutes after the keeper's 1279 was cut; the keeper's 1279 stands and this work renumbers. The migration that creates `delivery_incidents.refusal_reason_code` is 1159, not 912 - see the row for 1159 and the note at the renumber history |
| 1281 | `1281_pos_customer_set_active.sql`, rollback and test | keeper, the `pos_customers.is_active` setter | **ALLOCATED 2026-12-09 16:32 EET, CUT 16:34 EET, in PR #1469, opened 16:35:21 EET, landed head `2357920cb` on base master `1aa43cadb`.** Branch `fix/1281-pos-customer-set-active`, blob ids `d74a7996` (migration), `0aaaadfd` (rollback), `1730d39c` (test); patch `1281-pos-customer-set-active.patch`, 70,950 bytes, sha256 `33ae9038685122faeebe4cc6c9bd68d616a4897b05fc15509dae012c116f1125`; the patch stacks 1278, 1279 and 1281 and carries nine files, three of them 1281's. 1190 records that `pos_customers.is_active` "is read by four functions and updated by none", so `CUSTOMER_INACTIVE` could not be cleared through any RPC and could not be set through one either. `pos_customer_set_active(uuid,uuid,boolean)` sets and clears it behind 1278's and 1279's door, and 1190's registry row now names it instead of saying NOT CLEARABLE. The test proves the door both ways (owner and in-region admin allowed; out-of-region admin, unassigned admin and customer FORBIDDEN; another shop's customer id NOT_FOUND), the round trip through the column, and anon having no EXECUTE; the mutant is the 1281 rollback, which turns it red at the catalog assertion with `pos_customer_set_active does not exist`. **What it does not prove, stated in the file's own header: it does not drive `pos_create_sale` to its CUSTOMER_INACTIVE line, so the refusal-first ordering main asked for is not asserted here and is the next thing built, not something this cut claims.** |
| 1282 | `1282_pos_customer_inactive_sale_refusal_test.sql` plus two mutants; no migration file | keeper, the `CUSTOMER_INACTIVE` sale-refusal fixture | **ALLOCATED 2026-12-09 16:39 EET, CUT 16:40 EET, in PR #1472, opened 16:43:51 EET, landed head `b5d9a6845` on base `fix/1281-pos-customer-set-active` at #1469's head `2357920cb`.** Branch `fix/1282-customer-inactive-sale-refusal`, blob ids `415b7a6a` (test), `18261c1d` and `50dff901` (the two mutants); patch `1282-customer-inactive-sale-refusal.patch`, 39,395 bytes, sha256 `57c5d0b5aa4adf649c4274b4a6309105ee22cf31b24f489813804eb53c2becf0`, three files, diffed against 1281's head because the fixture calls the setter 1281 installs. It proves the ordering 1281 could not: a deferred sale to a deactivated customer is refused with `CUSTOMER_INACTIVE`, the setter clears the flag, and the same sale then completes. Two mutants, both against the live body (1000's; 985's guard is superseded before the chain ends): A deletes the guard block, B keeps the block and removes its `is_active` predicate, which is what shows the test is sensitive to the condition and not only to the block. Each header names the assertion it must redden and the ones it must not. |
| 1283 | `1283_pos_purge_clears_pos_sale_commissions.sql`, rollback, test, one mutant | keeper, the purge that leaves a commission behind | **ALLOCATED 2026-12-09 16:37 EET, CUT 16:39 EET, in PR #1471, opened 16:43:45 EET, landed head `ad02aa235` on base master `1aa43cadb`.** Branch `fix/1283-pos-purge-clears-pos-sale-commissions`, blob ids `c4b09fdc` (migration), `f0abd611` (rollback), `771c73cd` (test), `979fe28d` (mutant); patch `1283-pos-purge-clears-pos-sale-commissions.patch`, 51,653 bytes, sha256 `bce64ef470c550d6a9984386b68decfd128af8535ff77f85c146319e64706d9d`. `admin_purge_demo_merchant` deletes commissions for `reference_type` order and ride only and then deletes every `pos_sales` row for the merchant, so a POS sale's commission survives pointing at a sale the same transaction deleted. The body is 1244's, lines 55-234, taken verbatim with one block changed; 726 defines the same function and is superseded. The precondition pins the block it edits and refuses if the installed body already carries a `pos_sale` arm, naming the body's md5, and its first version matched `pos_sales` instead and refused on a correct base until it was run. The rollback restores 1244's body and says it restores the leak. One orphan of this shape exists on production and is kept deliberately: platform_commissions `d93dd8aa-0f12-47d7-afa6-a4c6edb863fd`, reference_id `25781925-54ef-4832-8f39-b9d5944d7707`. |
| 1284 | `1284_references_trigger_per_schema.sql` and rollback | keeper, supersedes 1236 and 906 | **ALLOCATED 2026-12-09 16:49 EET, CUT 16:51 EET, local, not pushed, not ready until a lane with a real supabase_admin database runs it.** Branch `fix/1284-references-trigger-per-schema`, blob ids `3e06f361` (migration) and `66d7d8d4` (rollback); patch `1284-references-trigger-per-schema.patch`, 59,532 bytes, sha256 `aa7be164bbd26fecfc04a672fbe550b88e61c6ddb4f60ef43314b42274eda9b3`. 906's body with four changes: the default-ACL pre-image asserted per schema over every schema where supabase_admin holds a default ACL rather than as a total across a fixed four, its own record tables (`_1284_*`) so a fresh install where 906 already ran does not have two files writing one record, messages speaking as 1284, and a new header. On production it does the whole of 906's work; on a fresh install there is nothing left to revoke and its rollback restores nothing, which its rollback header states.  **RE-CUT 2026-12-09 17:00 EET, and the header now names 1236 as well as 906.** 1236 is 906 renumbered and it is the file that refused on production tonight, with 906's own message - `supabase_admin default ACL rows for REFERENCES/TRIGGER changed, expected 16, found 12`. Diffed against 906 in the tree, the whole difference is eleven hunks: a 57-line header, a replay guard that no-ops where 906 completed instead of refusing, and a no-op flag threaded through the later statements. Every revoke statement, every relation, the pin rules, the residue assertion and the 16-row default-ACL assert are byte-identical, so 1284's body, which is 906's, is built on the right base and was not rebuilt from 1236 - there was nothing in 1236 to rebuild from. **And 1236 can never carry the revoke itself:** the deploy lane applied 57 files tonight, the registry went 585 to 654 rows with the high-water at 1273, so 1236 and 906 are both permanently below the line and this file is the only one in the tree that can put the revoke on production. New head `31d92f954` on the same branch, patch `1284-references-trigger-per-schema.patch`, 61,111 bytes, sha256 `f17727df83e1323a76688f8439352af6b37b6c29ab0bcd7b6b8543cfbd178a3c`, blob ids `2e0a2c10` (migration) and `66d7d8d4` (rollback, unchanged), six gates 0. **The earlier patch `aa7be164` at head `7a472958d` is dead and is not the one to push.**  **NOT READY TO LAND 2026-12-09 17:10 EET, and the patch `f17727df` is not to be pushed.** Its pre-image asserts 4 default-ACL rows in every schema where supabase_admin holds one; production has six such schemas and the anon/authenticated count in `cron` and `extensions` is 0, so the file refuses there and the revoke never lands. The pre-image must assert the measured set - `public`, `graphql`, `graphql_public` at 4 each, refusing on a changed count and on a schema entering or leaving the set - and the header sentence that says "every schema ... asserted at 4 rows" is false as it stands and is corrected in the same change, not before it. The three measured units (18 entries, 12 anon/authenticated privileges, 32 across every grantee) are written out in the v138 header.  **RE-CUT AGAIN 2026-12-09 17:07 EET, header AND body, against the four requirements in the v139 header - the NOT READY paragraph above this one was true of the previous cut and is not true of this one.** Head `36eb2db02` on the same branch, patch `1284-references-trigger-per-schema.patch`, 68,034 bytes, sha256 `18e573e7e1590d2503de371934c9fcd17678a6b7451a9c66d6933e90cc01d4e9`, blob ids `1bd2b242` (migration) and `66d7d8d4` (rollback, unchanged), 1,190 insertions across two files, six gates 0. Body changes: PUBLIC is visible in `_1284_live_grants` (both halves), in the postcheck's table and column sweeps, and in `v_after` - grantee 0 has no row in `pg_roles` and an inner join silently dropped four real grants on production; the residue is filtered by `pg_get_userbyid(c.relowner) <> 'postgres'` with the five names unchanged, so 235/115 are recorded as a measurement and pinned nowhere; the pre-image asserts the SET of client-grant schemas at 4 each instead of a constant per schema over six; and a default ACL reaching PUBLIC refuses by name. Proved on a scratch fixture built to the measured shape, four mutants each refusing for the reason named, and the PUBLIC hole proved both ways (old form 0, new form 1). The patches `f17727df` and `aa7be164` are both dead. **Still not ready to land** in one sense and it is a different one: it needs a lane that can run it against a real supabase_admin database before it merges, which is the same condition it has carried all night.  **RE-CUT 2026-12-09 17:10 EET, header only, no body change:** the header now says why the set-based pre-image survives a restore and a platform-provisioned build (it was written as a correctness property for production and turns out to be the property that lets both pass), and records that the four public default-ACL rows are the platform's rather than the baseline's - the baseline's 48 statements cannot run as `postgres`, which is the 42501 this file's own revoke hits. Head `11a6bd42b`, patch `1284-references-trigger-per-schema.patch`, 69,842 bytes, sha256 `eba81b2d32860cf727b6e149d798df55a9a627f0258980cb4c32d64de1e97e53`, blob id `affa2816` (migration), rollback unchanged at `66d7d8d4`, five file-level gates 0. **`18e573e7`, `f17727df` and `aa7be164` are all dead.** Still the one condition it has carried all night: it needs a lane that can run it against a real supabase_admin database before it merges, and that lane is now a restore of production.  **WHERE THE DEFAULT-ACL DIVERGENCE IS MEASURED, so that nobody builds a second thing to measure it:** the security lane's detector carries `default_acl_changed`, `default_acl_schema_entered` and `default_acl_schema_left`, and it named this divergence on staging before anyone asked - `default_acl_changed  public  anon, authenticated  REFERENCES, TRIGGER  expected 4 rows, found 0`, with `default_acl_schema_left` on the same schema. The cause is the 48 `ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public` statements in `000_baseline.sql`, each wrapped in `EXCEPTION WHEN insufficient_privilege THEN NULL`, which cannot run as `postgres` and cannot fail. The source can only change in a baseline regeneration, because removing those rows needs supabase_admin and fails 42501 for the applier - which is this file's own hole.  **RE-CUT 2026-12-09 17:23 EET, third cut, body changed: head `e2a5527f6`, patch 75,734 bytes, sha256 `09b40ed36ab986221fb64c2d0c4622a1dec08a95074782f9f73344df26293846`, blobs `a76a0e55` (migration) and `c0c1dc35` (rollback). `11a6bd42b`, `18e573e7`, `f17727df`, `aa7be164` and `91769b83` are dead.** The pre-image no longer pins a list or a constant: it measures the set of schemas where supabase_admin holds a client REFERENCES/TRIGGER default ACL, asserts all four rows inside every member and prints every member's count, refuses a PUBLIC grantee, records the set in the sixth record table `_1284_acl_set_before`, and the postcheck refuses unless the set is identical after the run. **WHICH CLAIM THIS FILE MAKES, in the sentence that has to travel with it: the migration proves the invariant during the run - the set was measured, every member carried its four, and the set was unchanged when the run finished. It does not prove what was true before it ran; that is a census with a date, and it is the security lane detector's `default_acl_*` kinds, which named the staging divergence on their own. Nothing in this row or in the header may be read as the second claim.** Proved on the four blocks as the file's own text in three worlds (production's three schemas at four, a restore's empty set, a built database's four schemas) and three mutants (a member at three, a PUBLIC grant, a member leaving mid-run), each refusing for the named reason; the whole file refuses at 906's residue assertion on a local superuser applier, which the superseded cut does identically.  **VACATED 2026-12-09 17:29 EET: never applied anywhere, and it can never apply - production's registry high-water is 1285, read with the applier's own query, and `plan()` refuses a file at or below it (run for real against applier_proof: `REFUSED: at or below the registry high-water 1285`). The work moved to 1286, the number is not reused, and the reason it is not is this sentence. |
| 1285 | `1285_compensations_bucket_map_platform_coupon`, cut and applied by the deploy lane | deploy lane | **ALLOCATED 2026-12-09 16:59 EET by the keeper, APPLIED the same night in the deploy lane's own transaction, and the registry carries its row.** md5 of its recorded statements `dc8ac19bb9b62927ab2561bfdaf8ef1c`; `919_direct_payments_day_totals` went in the same transaction with its own row, md5 `b77f7eed3c7037033aaa4a3707de7b98`. Production after the apply, measured from the catalogue by the deploy lane on 2026-12-09 and read back over a different credential and session: registry 656 rows, high-water 1285; the five `bucket` columns present as generated columns (`attgenerated='s'`) with their expressions; `merchant_cash_ledger`'s kind CHECK carrying both `gift_cover` and `platform_coupon`; `public.account_day_totals` carrying the `order_direct_payments` branch; policies unchanged at 361. The full census and the bound on that read-back are in the v137 header. **What the number was for:** 1168 rewrote the kind CHECK to include `platform_coupon`, and 851's guard requires every live literal to be in its known map, where `gift_cover` sat at `851_wallet_accounting.sql:19` and `:175` and `platform_coupon` appeared nowhere in the file at all, so 851 could not run against the installed ledgers. A sibling above the line was the only delivery, because 851 is dead at its own number. **919 went in below the mark**, which master's apply tool cannot do; see the #1460 note in the v137 header. |
| 1286 | `1286_references_trigger_per_schema.sql` and rollback | keeper, supersedes 1236 and 906, and takes over 1284's work | **ALLOCATED 2026-12-09 17:29 EET, CUT 17:29 EET, local, not pushed, not ready until a lane with a real supabase_admin database runs it.** Branch `fix/1286-references-trigger-per-schema`, head `011add88b`, blob ids `cfd7612c` (migration) and `57961a4c` (rollback); patch `1286-references-trigger-per-schema.patch`, 78,583 bytes, sha256 `40dd8d82ac3a39ce1e02a552a61b3924c980327b29159598f79e6716125cdbdc`. **The number moved from 1284 and nothing else did, except the identifiers that travel with a number:** the file name, the record tables `_1286_*`, the messages and the header's self-references. The logic is the re-cut that was proved at 17:23, plus one assertion. **The pre-image measures the set and asserts a shape, and the shape now refuses a schema outside the platform's four.** Measure the set of schemas where supabase_admin holds a client REFERENCES/TRIGGER default ACL; refuse any schema outside `public`, `graphql`, `graphql_public`, `supabase_functions`; assert all four rows inside every member with every member's count printed; refuse a PUBLIC grantee (grantee 0, which a join to pg_roles cannot see); record the set in `_1286_acl_set_before`; re-measure in the postcheck and refuse unless identical. **WHICH CLAIM THIS FILE MAKES: the migration proves the invariant during the run; the census proves what was true before it ran, and it carries a date. Nothing here is the second claim** - that is the security lane detector's `default_acl_*` kinds, which named the staging divergence on their own. Proved on the file's own text extracted byte-for-byte: green on production's shape (three client-facing schemas among six that hold a supabase_admin default ACL), green on a built database (four), green on a restore (empty set); red on a seventh schema carrying four rows, red on a member at three, red on a PUBLIC grantee, red on a member leaving mid-run. Rollback gate `check_rollback_file.py` rc=0.  **WHOLE-FILE APPLY, 2026-12-09 17:31 EET, on a copy of a chain database with a non-superuser applier** (`create role applier login nosuperuser`; `rolsuper = f`; `pg_has_role('applier','supabase_admin','MEMBER') = f`; `reassign owned by postgres to applier`; `alter schema public owner to applier`): rc=0, pre-image `set {graphql,graphql_public,public}`, `revoked REFERENCES/TRIGGER on 1 relation(s); 4 of the 4 grant row(s) newly recorded`, residue assertion passed, postcheck passed. The earlier stop at 906's residue assertion was the superuser applier - a superuser is a member of every role, so the loop reaches supabase_admin's five relations and empties the residue the assertion requires. Not proved: the rollback round trip on that database.  **ROLLBACK ROUND TRIP, 2026-12-09 17:33 EET, same substituted applier, proved by end state:** after the apply the applier-owned probe relation reads `TRIGGER:service_role, REFERENCES:service_role, TRIGGER:applier, REFERENCES:applier`; the rollback runs rc=0 and it reads `TRIGGER:anon, REFERENCES:anon, TRIGGER:authenticated, REFERENCES:authenticated, ...` - the four revoked client rows back and no others - and the six `_1286_*` record tables drop to zero. Proved on a substituted applier, not on production.  **VACATED 2026-12-09 17:34 EET: never applied, and it cannot be - the money chain lane opened PR #1490 for `1286_carried_shortfall_not_payable_by_code` at 15:27:11Z, six minutes before this file was cut as 1286, with a reviewer and a wake already on it. Production's registry holds 1285 and nothing at 1286, so both were live; the keeper moved because this file had no PR, no reviewer and no verdict. The work is at 1287 and 1286 belongs to #1490. |
| 1287 | `1287_references_trigger_per_schema.sql` and rollback | keeper, supersedes 1236 and 906, and takes over 1284 and the keeper's 1286 | **ALLOCATED 2026-12-09 17:34 EET, CUT 17:35 EET, local, not pushed, not ready until a lane with a real supabase_admin database runs it.** Branch `fix/1287-references-trigger-per-schema`, one commit `bbadca683` on `1240a1b42`, blob ids `12a672f2` (migration) and `df5f0a5c` (rollback); patch `1287-references-trigger-per-schema.patch`, 79,094 bytes, sha256 `a9e24697a042ee6a0a1024695c868222a339cd228bbfa9ebbce225028da7b5fe`, two files and nothing else in the diff. **Third number for this work, and the logic is the re-cut proved at 17:23 plus one assertion:** the file name, the `_1287_*` record tables, the messages and the header's self-references moved with it, and the header now records both collisions. **The pre-image measures the set and asserts a shape that refuses a schema outside the platform's four:** measure the set of schemas where supabase_admin holds a client REFERENCES/TRIGGER default ACL; refuse any schema outside `public`, `graphql`, `graphql_public`, `supabase_functions`; assert all four rows inside every member with every member's count printed; refuse a PUBLIC grantee; record the set in `_1287_acl_set_before`; re-measure in the postcheck and refuse unless identical. **WHICH CLAIM THIS FILE MAKES: the migration proves the invariant during the run; the census proves what was true before it ran, and it carries a date.** Nothing here is the second claim. Proved on the file's own text in three worlds (production's shape, a built database, a restore's empty set) and four mutants (a seventh schema with four rows, a member at three, a PUBLIC grantee, a member leaving mid-run); whole-file apply rc=0 as a non-superuser applier with `revoked REFERENCES/TRIGGER on 1 relation(s); 4 of the 4 grant row(s) newly recorded`; rollback round trip rc=0 by end state with the four client rows restored and the six record tables dropped. Rollback gate `check_rollback_file.py` rc=0. Not proved: production's own set, which is the deploy lane's restore. |
| 1178 | - | - | **RELEASED, and it never had a row in this file.** The pharmacy merchant-type migration was cut as 1178, renumbered to 1207 at merge, and master's file is `1207_pharmacy_merchant_type.sql`. No file numbered 1178 exists on master; the only ref carrying that name is the unmerged `pr/1330` head, which 1207 supersedes. Recorded 2026-12-08 11:14 EET as a tree fact, not an allocation. |
| 1179 | - | `origin/scratch/red-1140-via-1179` | **NOT ALLOCATED, and no row existed before today.** No file numbered 1179 is on master; the only ref carrying one is a scratch branch. It is below master's high-water, so a file landing there never runs on a database at 1207 or above. Recorded 2026-12-08 11:14 EET as a tree fact, not an allocation. |
| 1181 | - | admin panel lane | **LOCAL HANDLE, NOT AN ALLOCATION** (corrected 2026-12-08 11:20 EET on the lane's own statement; recorded at 11:12 as an allocation and that was wrong). `1181_verification_reversal_reason.sql` for `decide_user_verification`: a reason required when a rejection is overturned, and `prior_status`, `prior_rejection_reason`, `reversal_reason` in the `VERIFICATION_DECIDED` audit payload. That lane checked 1,310 remote refs and found no tree claiming 1181. **The number is reserved, the filename is not**: master's top is 1207, so the file is re-cut above the high-water at merge, or it merges, reports success and never runs. | **Superseded 2026-12-09 06:02: that file now carries 1230** - see the 1230 row; the admin branch held it from 2026-12-08 11:20 and the number is not recycled. |
| 1207 | `1207_pharmacy_merchant_type.sql`, with `1207_pharmacy_merchant_type_rollback.sql` | local, no ref (the two PRs that edited it, #1345 and #1341, were closed on 2026-12-09: a landed migration cannot be edited) | **LANDED** 2026-12-09, read against master `b5ce1af80`. The rollback takes no advisory lock, so an apply can commit between its body read and its drop, and it does not hold `hashtext('delwaqty.apply_migration')`, the key `tool/apply_migration.py` line 907 takes. Not repaired in place: the file is landed. Forward-only fix, every newly authored rollback takes that key, is todo-01M9C4NAHJPS750FR58FJZJSPM. |
| 1208 | `1208_deliveries_view_party_mask.sql` | #1174, merged by the CI lane in `fd8d3c000` | **LANDED** 2026-12-09, read against master `b5ce1af80`. Name masked for non-parties in the deliveries view, plus raise-instead-of-assert and the comment/test fixes; the landing commit is titled "1208: five party conditions in the test, view comment matches what ships, guards raise instead of assert". **This is #1174's own file at 1208 - it did not need renumbering and does not now**, which corrects this ledger's earlier note that it would be re-cut above 1223.
| 1209 | `1209_merchant_insurance_refusals_report_failure.sql`, `rollback/1209_merchant_insurance_refusals_report_failure_rollback.sql` | `fix/1209-merchant-insurance-refusals` (this row read "local, no ref" until 07:13 EET, and the ref carries the file) | **VACATED 2026-12-09 07:13 EET - 1209 is a dead hole and the file moves to 1235.** Below master's top of 1230, so the applier would refuse it on production and report success. Originally allocated 2026-12-08 11:10 EET, not landed. The two merchant-side insurance refusals answer `ok: false` with `MERCHANT_INSURANCE_OFF`, keyed on `_insurance_enabled()`. The other five of the seven belong to 1171. The file is in the repository as `supabase/migrations/1235_merchant_insurance_refusals_report_failure.sql` on branch `fix/1209-merchant-insurance-refusals`, blob `d8a2ffc6`. |
| 1210 | `1210_906_carry_*`; the ref carries `1210_references_trigger_client_surface.sql` | `db/1210-carry-906-references-trigger` (this row read "local, no ref" until 07:13 EET) | **VACATED 2026-12-09 07:13 EET - 1210 is a dead hole and the file moves to 1236.** Below master's top of 1230. Originally allocated, not landed. The 906 carry, cut and parked until the 09:00 registry read settles production's high-water. The file is in the repository as `supabase/migrations/1236_references_trigger_client_surface.sql` on branch `db/1210-carry-906-references-trigger`, blob `d576b2d4`. |
| 1176 | - | #1251 | **RELEASED 2026-12-08 09:39 EET, and it was never allocated here.** This number existed only as a file in #1251's tree; it had no row in this ledger before today. Moved to 1202. |
| 1177 | - | #1251 | **RELEASED 2026-12-08 09:39 EET, and it was never allocated here.** This number existed only as a file in #1251's tree; it had no row in this ledger before today. Moved to 1203. |
| 1190 | `1190_cashier_refusal_clearing.sql`, with `rollback/1190_cashier_refusal_clearing_rollback.sql` and `tests/1190_cashier_refusal_clearing_test.sql` | added to master by `dd84afaa1` (2026-12-08 09:08:09 EET), whose own message is "rename(1190): the cashier refusal clearing migration moves off 1176" - the number was reached by a rename, so no add-then-merge pair exists to cite | **LANDED**, read against master `661cb9873` at 10:39 EET, top 1256. Blobs: migration `1ef3435f3` (150), rollback `cbd0f351e` (13), test `15bf93b86` (509). A table of every refusal `pos_create_sale` can raise and what clears it at the till, read-only to everyone but a migration, with a test that compares it against the function body in both directions - a code the body can raise with no row fails, and a row naming a code the body no longer raises fails too. **The file's own first line still reads "-- 1140:"**, its number before two renames; recorded here and not corrected, because the file is applied and its identity is the number and the blob. **Not live:** above production's registry top of 1023 (R1). |
| 1191 | - | #1251 | **RELEASED 2026-12-08 09:39 EET, and it was never allocated here.** This number existed only as a file in #1251's tree; it had no row in this ledger before today. Moved to 1204. |
| 1192 | - | #1251 | **RELEASED 2026-12-08 09:39 EET, and it was never allocated here.** This number existed only as a file in #1251's tree; it had no row in this ledger before today. Moved to 1205. |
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
| 1022 | `1022_admin_payout_owner_only.sql` | `fix/admin-payout-owner-only`, PR #1100, head `06265d32` | **LANDED on master**, added by `06265d327` (2026-12-07 10:51:21) and merged at `ae16a8458` (12:23:51); in master's tree at `e43453b9` and at `698584352`. This row said ALLOCATED until v60, and the row's own PR head was already an ancestor of master when it said it. Found by the two-way check, not by a lane. Production not read. The admin panel's owner-only payout RPCs. [re-derived v60, 698584352] |
| 1023 | `1023_admin_payout_caps.sql` | admin panel lane, PR #1104 | **LANDED on master**, added by `51bd6b1bc` (2026-12-07 10:55:15); in master's tree at `e43453b9` and at `698584352`. This row said ALLOCATED until v60 and was corrected by the same check. Production not read. Caps `merchant_request_payout` and `admin_review_payout` at 5000 per request and 10000 per Cairo day. [re-derived v60, 698584352] |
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
| 1034 | `1034_admin_scope_guard.sql` on `keeper/1034-fixes` and `tmp/s1034`; **three different files claim 1034 on six refs**: `1034_drop_product_inventory_trigger.sql` (`db/1034-product-inventory`, `pr/1181`), `1034_product_inventory_no_invented_stock.sql` (`db/1034-inventory-no-invented-stock`, `migration/1034-product-inventory-no-invented-stock`, `pr/1185`, `pr/1202`) | security lane | ALLOCATED, and **absent from master** (0 files at `924c8b93`). Corrected 2026-12-08 03:03: the earlier row named `sec/1034-admin-scope-guard` and PR #1089, and #1089 carries 1035, not 1034. One 1034 already moved off this number - commit `7d337863` at 2026-12-07 17:28:50, "Renumber 1034 -> 1116: #1202 keeps 1034" - so #1202 holds 1034 by an explicit decision in the tree, not by silence. Any other file landing on 1034 has to move, and two are still sitting on it | **Ruling 2026-12-08 03:07 EET: #1202 keeps 1034 and #1181 moves.** One file per number, and the one nearest merge keeps it.
| 1035 | `1035_admin_set_merchant_status.sql`, blob `87d79935` | master | LANDED 2026-12-07, added by `2c9c6131`. The member scope guard claims this number on `sec/1035-member-scope-guard`, PR #1092 head `453d7960`, and it cannot land at 1035 - see the collision note below; master carries it and production's registry does not - versions at or above 1000 on the 2026-12-08 00:27 read are 1000, 1001, 1014, 1022 and 1023 |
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
| 1053 | `1053_pos_void_core_stock_and_deferred.sql`, renumbered from 990, and the file's header now says 1053 | pos-stock lane, now on PR #983 branch `feat/pos-stock-batches` head `f8de70eb`; it was first cut on PR #1056's branch `mig/990-pos-void-core-stock-and-deferred` | ALLOCATED 2026-12-07 12:16 EET: 990 is below master's high-water 1001, so the file is refused on any target that has 1001. Above every number in the tree and every reservation. Moving from PR #1056 into #983's branch at 12:37 EET, so one PR carries the ascending set 983, 985, 1053, 1054 |
| 1054 | `1054_pos_void_restore_ledger.sql`, renumbered from 998 | keeper, on PR #983 branch `feat/pos-stock-batches` head `f8de70eb` | RESERVED 2026-12-07 12:16 EET: a pin must sit above the body it pins, so it cannot stay at 998 once the void core moves above 1001. Ships in #983's branch with 1053 |
| 1055 | `1055_payout_debit_on_paid.sql`, with `supabase/rollback/1055_payout_debit_on_paid_rollback.sql` and `supabase/tests/1055_payout_debit_on_paid_test.sql`, renumbered from 1013 | production/payout lane, PR #1080, branch `mig/1013-payout-debit` | ALLOCATED 2026-12-07 12:37 EET, and cut by the lane: the branch already carries the 1055 files and its `DEPENDENCIES.txt` line reads `1055 requires 417 557 601 610 749 851 971 1022 1023`, with the comment naming why 1022 and 1023 are owed. The branch name and the PR title still say 1013 |
| 1056 | `1056_pos_stock_ledger_ownership.sql`, 38,677 bytes, 616 lines | merchant app lane, on PR #983 branch `feat/pos-stock-batches` head `f8de70eb` | ALLOCATED 2026-12-07 12:37 EET: restores the stock-ledger ownership declaration on `cashier_return_sale` and `cashier_return_undo`, which 985, 999 and 1001 drop, plus a deferred tripwire that raises on a double. Must sort above 1001, 1053 and 1054. Nothing I know of holds it |
| 1057 | `1057_merchant_receipts.sql`, blob `17f2070a` | master | LANDED 2026-12-07, added by `8f623ca8` "1057 receipts: rebuilt on master from the three lane diffs". v14 carried 1057 inside a FREE range; it is not free; master carries it and production's registry does not - versions at or above 1000 on the 2026-12-08 00:27 read are 1000, 1001, 1014, 1022 and 1023 |
| 1058-1079 | - | - | FREE |
| 1115 | `1115_cashier_sync_push_shift_resolution.sql`, blob `f2daed94` | master | LANDED 2026-12-07, added by `4faac6e8` "1115: the rerun no-op pins the body this file actually installs"; master carries it and production's registry does not - versions at or above 1000 on the 2026-12-08 00:27 read are 1000, 1001, 1014, 1022 and 1023 |
| 1116 | `1116_refusal_debt_and_reversal.sql`, not yet cut | #828 / `w912-refusal-debt-and-reversal` | ALLOCATED 2026-12-07 20:23 EET. #828 does not merge until 1116, 1117 and 1118 all have their `DEPENDENCIES.txt` lines **Superseded in place, main's words 2026-12-09 16:25 EET:** "981 = 981_pos_stock_wrappers_and_board.sql (feat/pos-stock-batches, POS stock), not the refusal cut. The refusal compensation cut was 1116 in PR #1237 (closed unmerged 2026-12-08T01:31:11Z, head 827b60e4b0), re-cut as 1275 off master 1aa43cadb and held pending #828 (1159 creates refusal_reason_code). Three numbers, one piece of work." |
| 1117 | `1117_pay_my_delivery_debt.sql`, not yet cut | #828 / `w912-refusal-debt-and-reversal` | ALLOCATED 2026-12-07 20:23 EET, same condition as 1116 |
| 1118 | `1118_refusal_compensation.sql`, not yet cut | #828 / `w912-refusal-debt-and-reversal` | ALLOCATED 2026-12-07 20:23 EET, same condition as 1116. `lane/1116-refusal-compensation` is the cancel lane's superseded cut of this work and will be deleted rather than merged, so it is not a live claim on 1116 |
| 1119 | ~~`1119_refusal_goods_return_and_redelivery.sql`~~ | ~~cancel lane~~ | **FREED 2026-12-07 20:27 EET, moved to 1134.** No file numbered 1119 exists on any ref (2,437 origin refs scanned at 20:28 EET), so the number is clean rather than a renumber. The reason is order, not preference: 1119's own A0 refuses unless `pos_stock_apply` exists, and the applier sorts by number, so the stock series must sort below it |
| 1120 | `1120_pos_sync_payment_sum.sql`, not yet cut | cashier lane | ALLOCATED 2026-12-07 20:23 EET |
| 1121 | `1121_insurance_payout_settles_obligation.sql`, not yet cut | returns lane | ALLOCATED 2026-12-07 20:23 EET |
| 1122 | `1122_handoff_deadlock_complaint_and_followup.sql` on `origin/pr/1220` | pr/1220 | ALLOCATED, file already on that ref. **Tip `57cedc68e`, with the Carriers lane's verified commit `5e3d9f28f` (tree `904e6424`) on top; read at master `a02d4477b` 15:12 EET (v123).** The file is on three refs and all three are this lane's (`origin/pr/1220`, `origin/app-half-1122`, `origin/feat/handoff-deadlock-1122`); master carries no 1122 file and no 1122 row in DEPENDENCIES.txt, so nothing has claimed the number since the fork. Its DEPENDENCIES.txt row is `1122 requires 533 489 907`, and merging master in resolves as master's 226 lines plus that 13-line block appended (the branch's first 164 lines are byte-identical to master's). Nothing above 1122 on master creates or replaces the four functions 1122 installs, and 1174 only reads and updates `direct_handoffs` rows, so the number stays. Authored `Instinct Agent <agent@instinct.com>` |
| 1123 | `1123_pos_replay_before_eligibility.sql`, with `supabase/rollback/1123_pos_replay_before_eligibility_rollback.sql` and `supabase/tests/1123_pos_replay_before_eligibility_test.sql`, renumbered from 1020 (PR #1208) | keeper, branch `mig/1123-pos-replay-before-eligibility`, local commit `0976776` on `origin/master` `6042d730c`, patch `0003-1123-pos-replay-before-eligibility.patch` (56,724 B, applies clean) | CUT 2026-12-07 18:05 EET, was ALLOCATED 2026-12-07 18:03 EET: 1020 is below production's high-water 1023, so it can never be applied there. Measured on production at 1023: `pos_create_sale` is `d4bd3e12a688b55a440a47eca1c7f9ed` / 14,953, which is 1000's body, so 1020's ordering fix is genuinely absent and still needed. 1123 is above every number on any ref (highest seen 1122) and above the production high-water. The test travels with it: a body that moves only one of the two behaviours passes either half alone. Cut 18:05 EET: migration md5 `458795d0`, rollback md5 `7dea1b55`, test md5 `96fb327c`, 9 assertions. Renumbering one comment inside the body (`(1020)` -> `(1123)`) moved prosrc, so the postcheck and the rollback's pre-image pin now carry `023153b64e005ff1963e8fcb3ea28090` where the 1020 cut carried `449fc7fe`; both computed as md5 over the text between the `$body$` delimiters, a convention that reproduces `449fc7fe` on the unmodified 1020 file. Preflight still pins 1000's `d4bd3e12` |
| 1124 | ~~the keeper's 906 successor~~ | ~~keeper~~ | **SUPERSEDED 2026-12-07 20:23 EET.** 1124 was allocated to the keeper's 906 successor at 20:21 and reallocated twenty minutes later. The successor moved to 1126; 1124 is the handoff lane's, see the live row below |
| 1124 | `1124_no_customer_return_after_handoff.sql`, not yet cut | handoff lane, branch `fix/1124-no-return-after-handoff` (tip `ff012138`, authored `returns lane <returns@delwaqty.invalid>`) | ALLOCATED 2026-12-07 20:23 EET, superseding the 906-successor allocation above |
| 1129 | `1129_cashier_sync_debt_instrument.sql`, renumbered from 980 on branch `cashier/pos-sync-debt-instrument` - **lands as 1157** | cashier lane, PR #1244 @ `e12d348f` | ALLOCATED 2026-12-07 20:23 EET, moved here from 1124 so the cashier lane was told 1124 and holds 1129. Was BLOCKED because 980's guard pinned 837's body and refused above 1115. **Unblocked 2026-12-08 03:27 EET: the file now pre-image-pins 1115's body (`96bd192d`/39744), so the re-cut exists.** It still cannot land at 1129, because a file cut from 1115 sorts below 1151-1156 and would be replaced by them. It lands at **1157**, re-cut from 1156's body |
| 1125 | `1125_delete_attribution.sql`, renumbered from 978 on branch `mig/978-delete-attribution` | attribution lane, branch `mig/1125-delete-attribution`, commit `7c08da01`, patch `0005-1125-delete-attribution.patch` | CUT 2026-12-07 20:21 EET: 1122 was the number proposed and it is already carried by `1122_handoff_deadlock_complaint_and_followup.sql` on `origin/pr/1220`, so the file took 1125. Nine occurrences of 978 rewritten, body otherwise byte-identical, checks green |
| 1126 | `1126_references_trigger_client_surface.sql`, renumbered from 906 | keeper, branch to be cut | ALLOCATED 2026-12-07 20:21 EET at 1124, then moved to 1126 at 20:23 when 1124 went to the handoff lane. 906's header lists `supabase_functions.hooks` and `supabase_functions.migrations` on the client surface; measured on production 2026-12-07 20:15 EET, neither is on it today, so the successor must not copy that claim forward |
| 1127 | `1127_cancel_refund_obligation.sql`, not yet cut | cancel lane | ALLOCATED 2026-12-07 20:23 EET, moved from 1120 |
| 1128 | `1128_referral_waiver_captain_pay.sql`, not yet cut | money chain | ALLOCATED 2026-12-07 20:23 EET, moved from 1123 |
| 1130 | `1130_admin_scope_guard.sql`, not yet cut | #1089 | ALLOCATED 2026-12-07 20:23 EET, moved from 1116 |
| 1131 | `1131_pos_stock_batches.sql`, renumbered from 967 | #982 stock series | ALLOCATED 2026-12-07 20:27 EET. 967 is below master's high-water 1115, so the merge gate refuses the series as numbered. Production measured 20:27 EET: no `pos_stock*` function of any arity exists there, and no ledger row matches 967, 978 or 1004 | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1193; the row for 1193 is authoritative.**
| 1132 | `1132_pos_stock_wrappers_and_board.sql`, renumbered from 981 | #982 stock series | ALLOCATED 2026-12-07 20:27 EET, second in the series' internal order | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1194; the row for 1194 is authoritative.**
| 1133 | `1133_pos_stock_drop_second_writer.sql`, renumbered from 982 | #982 stock series | ALLOCATED 2026-12-07 20:27 EET, third in the series' internal order | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1195; the row for 1195 is authoritative.**
| 1134 | `1134_pos_stock_own.sql`, renumbered from 983 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET. Fourth file of the nine-file series. This number was the cancel lane's for three minutes and that allocation is superseded by 1140, below | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1196; the row for 1196 is authoritative.**
| 1135 | `1135_pos_stock_986.sql`, renumbered from 986 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET, fifth of nine | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1197; the row for 1197 is authoritative.**
| 1136 | `1136_pos_stock_989.sql`, renumbered from 989 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET, sixth of nine | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1198; the row for 1198 is authoritative.**
| 1137 | `1137_pos_void_core_stock_and_deferred.sql`, renumbered from 1053 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET, seventh of nine. 1053's blob `84f725bb` is identical on all four refs that carry it (`feat/pos-stock-batches`, `pr/983`, `mig/990-pos-void-core-stock-and-deferred`, `pr/1056`), so it is one migration at four refs, not four files | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1199; the row for 1199 is authoritative.**
| 1138 | `1138_pos_void_restore_ledger.sql`, renumbered from 1054 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET, eighth of nine. 1054 sits above 1053 and pins its output rather than 998, which is what `pr/1056`'s deps commit exists to say | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1200; the row for 1200 is authoritative.**
| 1139 | `1139_pos_stock_ledger_ownership.sql`, renumbered from 1056 | #982 stock series | ALLOCATED 2026-12-07 20:30 EET, ninth of nine | **SUPERSEDED 2026-12-08 09:39 EET - renumbered to 1201; the row for 1201 is authoritative.**
| 1140 | `1140_refusal_goods_return_and_redelivery.sql`, renumbered from 1119 | cancel lane | ALLOCATED 2026-12-07 20:30 EET. Moved from 1119 at 20:27 and from 1134 at 20:30, because it must sort above the first file of the series that creates the function its A0 needs |
| 1141 | `1141_cashier_pharmacy_merchant_type.sql` | `cashier/pharmacy-server-half`, PR #1269 | CLAIMED BY A FILE, 2026-12-08 02:28 EET. First added in commit `0cd67d54` at 01:26:41 EET; branch tip `476b576b` at 02:26:57. It re-admits `pharmacy` to `merchants_type_check`. This number was allocated to #1092's member scope guard at 02:25 and that allocation was wrong: the file existed 57 minutes before the scan that called the number free. The scope guard moved to 1143. Do not renumber this file - it is written, pinned, and has been through the chain in CI twice tonight |
| 1142 | `1142_cashier_weight_stock_grams.sql` | `cashier/stock-grams`, PR #1271 | CLAIMED BY A FILE, 2026-12-08 02:28 EET. First added in commit `380a1edc` at 02:01:49 EET; branch tip `0cc1b791` at 02:27:29. A weight line moves grams and every quantity names its unit. Also allocated elsewhere at 02:25 (the cashier's thirty-day returns window) and wrong for the same reason; the returns window moved to 1144. Do not renumber this file  **And it pins, but not the body this argument is about:** two pins in the file at 02:57, `cashier_return_sale` `63f64350`/20262 and `cashier_return_undo` `1a10efab`/9122, and nothing pinning the `cashier_sync_push` body it installs (`e8236cf1`/42797). So: yes it pins, no it does not pin the body whose loss we are arguing about |
| 1143 | `1143_member_scope_guard.sql` (renumbered from 1035), with its rollback and test | `sec/1035-member-scope-guard`, PR #1092 | **SUPERSEDED 2026-12-08 03:07 EET, moved to 1154: no file ever carried 1143, so the number is free again.** Was ALLOCATED 2026-12-08 02:28 EET, no file yet, the patch was being re-cut. Both conditions travel with the number. The renumber is not a sed over the number: the lane counted 33 occurrences of 1035 in its own test file, most of them fixture strings (`zz1035-`, `TEST-1035-`), and they have to move with the filename or the fixtures stop matching their own file. And the file needs a `requires` row in DEPENDENCIES.txt naming the scope guard's number, because that dependency exists today only as prose in the file plus a preflight that refuses at runtime, and the chain can see neither. A number with no file is not a claim: if another file appears at 1143 first, this moves again |
| 1144 | filename to be recorded when cut | cashier lane, PR #1275 (`cashier/returns-window-till`, the Core half) | ALLOCATED 2026-12-08 02:28 EET for the thirty-day returns window on `cashier_sale_returnable` and `cashier_return_sale`. No file yet: PR #1275's tree tops out at 1115. Both bodies are pinned by the chain, so this file's own A0 has to pin the bodies as 1001 and 984 leave them, not as 856 wrote them: 1001 pins `cashier_return_sale` at `d5f5a9ab`/16,855 pre and `b17ac9a0`/17,878 post, and 984 pins `cashier_sale_returnable(uuid,text)` at `e567bc57`/2,705. It needs `requires` rows for 1001 and 984 written at the same time as the number |
| 1145 | filename to be recorded when cut | GitHub lane, extracted from #828's 1116 | ALLOCATED 2026-12-08 02:29:28 EET for the refusal base, being cut out of #828's `1116_refusal_compensation.sql` with the debt parts removed. No file yet. Nothing at 1140-1149 exists on any ref except 1141 and 1142 (measurement below). Everything that follows the base sorts after it, so nothing may take 1145 for a file that depends on the base |
| 1146 | filename to be recorded when cut | `lane/1116-refusal-compensation`, PR #1237 | ALLOCATED 2026-12-08 02:29:28 EET: #1237 renumbered from 1116 so it sorts after the base at 1145. It needs a `requires` row naming 1145, because the ordering is the whole point of the renumber and an ordering that lives only in this table is not one the chain can enforce. No file yet |
| 1147 | filename to be recorded when cut | merchant stock screen lane (asked by main) | RESERVED 2026-12-08 02:54 EET for a new paged inventory RPC: one function returning an inventory page joined to the product, ordered by `(stock_quantity, product_id)`, because the current reads truncate at the API row cap and a merchant above the cap cannot find a product to restock. A NEW function, not an edit to `get_my_products`: 451 pins the md5 of the 449 body, so editing it would break a pin rather than extend a surface. No file yet. Free-number answer at 02:53:57: nothing at 1143-1149 exists as a file on any of 2,561 refs, so 1147 is clear of every collision, and it sorts above the whole refusal series (1145, 1146) and above production's numeric high-water of 1023. The page size this function uses is not yet decided: it waits on the PostgREST `max_rows` measurement in the 09:00 session, and the number is reserved independently of that answer. If the lane cuts it, the filename is recorded here and a `requires` row is added only if it reads a body another unlanded file writes - as a new function over `products` it should not |
| 1080 | `1080_pos_sync_refuses_non_positive_lines.sql` | `pos/837-non-positive-lines`, PR #1069 | ALLOCATED |
| 1148 | filename to be recorded when cut | coupon funder freeze, asked by main | RESERVED 2026-12-08 02:56 EET for the coupon funder freeze on orders: a `coupon_funder_merchant_id uuid` column on `orders`, a BEFORE INSERT trigger stamping it from the coupon row, three call sites repointed through `_order_platform_coupon` (dead code today), and a backfill scoped to open orders. Free-number answer at 02:53:57 still stands: nothing at 1143-1149 exists as a file on any of the 2,561 refs, so 1148 is clear. The backfill is the part that needs its own row-assumption line: a backfill over open orders only is a deliberate partial population, so the file must say which orders it does not touch and why, or the next reader will take the partial backfill for a complete one **RELEASED 2026-12-08 09:33 EET - never used.** The coupon funder freeze landed on master as `1169_coupon_funder_frozen.sql` (commit `58a8a2393`, master `ac74b9d99`), so this reservation was renumbered away before it was ever cut and 1148 held no file at any point. Free for the next allocation, and it carries no work, no rollback and no test. |
| 1149 | - | - | **RELEASED 2026-12-08 03:05 EET, after being ALLOCATED at 02:57.** It was reserved for the cashier sync-push shift resolution and cannot hold it: the guards moved from 1080 to 1151 and the weight/grams file from 1142 to 1152, so a 1149 would apply BEFORE both and its body would be replaced by 1151 and then 1152, losing the shift resolution with every file green. The content moved to 1153. A number that sorts below the files it must survive is a wrong number, not a chain problem |
| 1151 | filename to be recorded when cut | `pos/837-non-positive-lines`, PR #1069 (authored as **1080**) | RESERVED 2026-12-08 03:05 EET: the five guards (NON_POSITIVE_QTY, NEGATIVE_CLIENT_PRICE, MISSING_CLIENT_PRICE, the advisory lock, the NaN guards), moved above 1115 because 1115 re-emits `cashier_sync_push` and pre-image-pins 881's body (`9eefe3f5`/32534): 1080 landing before it made the chain red on a fresh replay. **Cut from 1115's landed body**, with its pre-image pin recomputed to 1115's body md5 and length and its post pin to its own. Nothing in 1115 changes and its pin stays intact | **980's guard, checked 03:29:** it is a precondition inside `980_cashier_sync_debt_instrument.sql`'s own DO block (lines 49-62, `IF md5(v_src) <> '9eefe3f5…' THEN RAISE EXCEPTION '980 precondition failed: cashier_sync_push is not 837''s body'`), so it runs once at apply time and never again; it is not a function, so nothing at 1151-1157 runs against it. It does mean 980 itself can only apply while the installed body is `9eefe3f5` - which is both 837's and 881's body, since 881 re-installs the same text - and can never apply above 1115, which is why 1129 exists as the re-cut. 980 is not on master (found on `cashier/pos-sync-debt-instrument`) and is dead as a file
| 1152 | filename to be recorded when cut | PR #1271 (authored as **1142**) | RESERVED 2026-12-08 03:05 EET: the weight/grams change, cut from 1151's landed body. It must carry 1151's five guards forward and must not reintroduce `v_has_return`, which 1151's post-check exists to keep out; 1151's post-check will not run again when 1152 installs, so 1152 needs its own assertion |
| 1153 | filename to be recorded when cut | cashier lane (authored as **1149**) | **ALLOCATED, release pending 2026-12-08 03:29 EET.** The sync-push shift resolution, cut from 1152's body. Its release is being tested rather than assumed: 1115's body already installs `96bd192d`/39,744 with 17 `client_op_id` references and `ON CONFLICT (merchant_id, client_op_id)` on `pos_shifts`, so a 1151 cut from 1115's body inherits the shift resolution and 1153 may add nothing. The cashier lane has been asked for the diff. **If it adds nothing, the row becomes: RELEASED 2026-12-08, because 1115's body already installs the shift resolution and the re-cut inherits it.** Either way this row stays, and it does not become absent |
| 1154 | `1154_member_scope_guard.sql`, to be cut from `1035_member_scope_guard.sql` | `sec/1035-member-scope-guard` (authored as **1035**) | **THIS IS THE NUMBER THE LANE USES.** Verified at 03:36:50 EET with `tool/check_number_free.py` on all three sources: no file at 1154 on any of 2,509 refs, never added or deleted on any ref, and the only row holding it is this one. **The file has held five numbers in one night** - 1035 (its authored number, landed by another file at 15:12:13), 1141 (allocated 02:25, taken by the pharmacy file whose file already existed), 1143 (allocated 02:28, superseded at 03:07), 1153 (the number the parent had already given the reviewer, then needed by the shift resolution), and 1154. One file, five numbers, and no pipeline reported any of them. RESERVED 2026-12-08 03:07 EET on the parent's ruling: the member-scope guard, a renumber of the file master carries at 1035. A different function from the `cashier_sync_push` chain, so it does not join 1111/1151/1152/1153 - it only has to sort above production's 1023 and stay out of every other file's way. 1035 is occupied on master, so the file cannot keep its authored number |
| 1155 | filename to be recorded when cut | money chain (new allocation, no authored number) | RESERVED 2026-12-08 03:21 EET. Fresh scan `0c33ca2511d8f1b526966b041d64f7558361d5f48509007e835b1b08e566404a`, 2,562 refs, newest commit 2026-12-08 03:02:26 +0200 `refs/remotes/origin/pr/1069`, fetch 03:17:18-03:17:19 EET. The cashier rounding fix: round each line to 2dp away from zero, move `pos_sales.subtotal`/`discount`/`total_amount` to `numeric(12,2)`, and record the client-total mismatch. **It re-emits `cashier_sync_push`, so it must be cut from 1153's body**, not 1152's: 1153 re-emits the same function and sorts below it, so a file cut from 1152 would silently drop the shift resolution - the 1149 shape. Either 1153 lands first and 1155 is cut from it, or 1153's change folds into 1155 and 1153 is released |
| 1156 | filename to be recorded when cut | money chain (authored as **1120**, PR #1216) | RESERVED 2026-12-08 03:23 EET on a fresh scan `0c33ca2511d8f1b526966b041d64f7558361d5f48509007e835b1b08e566404a`, 2562 refs, newest commit 2026-12-08 03:02:26 +0200 refs/remotes/origin/pr/1069. The payment-sum guard: `sum(payments)` against `v_total`, which is only an exact equality once the per-line rounding lands, so it must sort **above 1155** and be **cut from 1155's body**. Not folded into 1151: 1152 and 1153 re-emit the same body below it, so a guard folded there would die twice. Its own head already rounds per line, which is why its body is current and only its number was wrong |
| 1157 | `1129_cashier_sync_debt_instrument.sql` (same file, re-cut) | cashier lane, PR #1244 (authored as **1129**, before that 980, before that 1124) | RESERVED 2026-12-08 03:27 EET. The offline debt payment carries its instrument. Cut from **1156's body** and sorted above it. Same scan as 1156: `0c33ca2511d8f1b526966b041d64f7558361d5f48509007e835b1b08e566404a`, 2,562 refs, newest commit 2026-12-08 03:02:26 +0200, fetch 03:19:31 EET. Installs `fb8d4902`/41,392 today, which will change when it is re-cut |
| 1158 | filename to be recorded when cut | money chain (new allocation, no authored number) | RESERVED 2026-12-08 03:31 EET on a fresh scan `9dbc0963c242d15771b922fe827923da50d03a97b4dade7128c2b1b649cae20d`, 2562 refs, newest commit 2026-12-08 03:24:54 +0200 refs/remotes/origin/HEAD. A **named refusal for an out-of-range money input** on the cashier path. 1155 narrows the five `pos_sales` money columns to `numeric(12,2)`, which caps at 10^10, and the function bounds none of its inputs, so a client `cash_tendered` or a client-priced `v_unit` at or above that figure raises a raw `numeric field overflow` inside the per-op exception handler - surfacing as `ok:false` with a database string, the shape 631 removed. A regression in message shape, not in money: the sale is refused either way. It must sort above **1155**, and 1155's header carries the number as a visible placeholder in two places rather than a deleted sentence. Same four-state rule: if it is never cut it becomes RELEASED with this reason |
| 1150 | `1150_anon_grant_tightening.sql` with `1150_anon_grant_tightening_rollback.sql` | security reviewer, PR #1284 | **LANDED on master**, 2026-12-08 05:12 EET in merge `5ebce432` (file `1150_anon_grant_tightening.sql` plus `1150_anon_grant_tightening_rollback.sql`; last touching commits `b346c288f` and `15e930b01`). Was CLAIMED BY A FILE from 03:04 EET on `pr/1284`. Authored as 1150. The row was RESERVED at 02:59 and the file exists 5 minutes later, which is why a reservation is a claim on a number and not a fact about one |
| 1159 | `1159_refusal_debt_and_reversal.sql` (renamed from `1116_refusal_debt_and_reversal.sql`) | PR #828, `w912-refusal-debt-and-reversal`, head `791b5d19` | ALLOCATED 2026-12-08 04:33 EET (reserved 03:41). **Moves as a group with 1162 and 1163, in one commit** - see the row for 1162. Moved off 1116 because `1116_admin_scope_guard.sql` on `pr/1089` claimed it first at 17:28:50. Scan `9dbc0963…`, 2,562 refs, newest commit 2026-12-08 03:24:54 +0200. **Superseded at 04:33: the siblings do not stay.** 1117 `pay_my_delivery_debt` moves to 1162 and 1118 `refusal_compensation` to 1163, because 1159 sorts above them and the group has to stay ascending and appliable in one run |
| 1160 | `1160_locked_wallet_can_still_sell.sql` with `1160_locked_wallet_can_still_sell_rollback.sql` | cashier lane, asked by main at 03:33 | **LANDED on master**, 2026-12-08 05:12 EET in merge `5ebce432`, from commits `71a4e680e` (03:35:17) -> `835c5e0cc` (03:44:52) -> `47bb2aea0` (03:51:35). The pin this row demanded is in the file at :72 and matches it exactly: `md5 'fba2b692a6430f2681c3ff31c04a9c1b'`, 2019 characters. **The ordering constraint recorded at 03:34 is now answered by the file rather than by a rule:** the exemption is a `to_jsonb(NEW) - 'stock_quantity' - 'updated_at' - 'shelf_qty' - 'store_qty' - 'is_available' - 'withdrawn_at'` comparison, a key subtraction on a jsonb object, so a `products` row that has no `withdrawn_at` column behaves exactly as it did before and 1160 is harmless ahead of 1135. 1135 is still not on master (master's highest numbers are 1115, 1150, 1160), so the "1135 and 1160 land in the same run" condition is satisfied in the safe direction and no longer needs to be held over #1251. |
| 1161 | `1161_pull_tombstone_strictly_after_cursor.sql` with `1161_pull_tombstone_strictly_after_cursor_rollback.sql`, plus a change to `supabase/tests/865_incremental_pull_test.sql` | cashier lane, asked by main at 03:33 | **LANDED on master** in merge `698584352` (2026-12-08 05:22:23 +0200), 3 files, 233 insertions, marked by reading master at 05:27 EET rather than from the lane's word. The pull tombstone boundary on `cashier_sync_pull`: `>` for removals, `>=` stays for products. **A defect on master, not the series' doing.** The function filters removals with `deleted_at >= v_boundary` and then sets the cursor to `GREATEST(..., v_gone_max, ...)`, so the cursor advances onto the tombstone's own timestamp and the filter re-delivers every tombstone equal to it until a newer product write moves the cursor past. Each re-send hits `cache.Delete(goneId)` on the till, which deletes a live product when that id is not in the same response. One character, and it is the difference between a deleted row and a live one. Same free check as 1160, same minute. Pin: `f83cc95c1b94c79a33b53d52f36348d3` / 8907 |
| 1162 | `1162_pay_my_delivery_debt.sql` (renamed from `1117_pay_my_delivery_debt.sql`) | PR #828, `w912-refusal-debt-and-reversal`, head `791b5d19` | ALLOCATED 2026-12-08 04:33 EET. Pays a `customer_delivery_debts` row from the wallet, so it needs 1159's table and declares `1162 requires 1159`. Free-number check at 04:32:58 EET, ref fingerprint `592602c9…`, 2,562 refs, master `9fae2e0d`: no file numbered 1162 on any ref and none ever in history. **This takes 1162 away from the deliveries-mask proposal**, which was recorded as a proposal and never allocated; the mask is re-proposed at 1164, also verified free the same minute |
| 1163 | `1163_refusal_compensation.sql` (renamed from `1118_refusal_compensation.sql`) | PR #828, `w912-refusal-debt-and-reversal`, head `791b5d19` | ALLOCATED 2026-12-08 04:33 EET. Replaces 1159's `_capture_customer_refusal_debt`, 749's `_749_post_remittance_commissions` and 595's `_record_delivery_earnings`, so it declares `1163 requires 1159 749 595`. Free-number check at 04:32:58 EET, fingerprint `592602c9…`, 2,562 refs: no file on any ref, none ever in history. Its rollback and test files move with it (`1163_refusal_compensation_rollback.sql`, `1163_refusal_compensation_test.sql`) |
| 1131-1139 (range) | `1131_pos_stock_batches.sql` .. `1139_pos_stock_ledger_ownership.sql`, nine files | PR #1251, `lane/1131-1139-pos-stock`, head `ec0cef3d`, **branch tip moved to `1e7a4a19`** (a merge of master `924c8b93` into the branch, plus the 1135 recut and the certification commits). Checked 03:33: 1134's blob is `05a4dc008c9da04440700692c198787fb9f878b0` at both refs, so the body 1151 must be re-cut from is the same at the PR ref and at the tip; 1135 was renamed in place to `1135_pos_stock_availability_expiry_and_scope.sql`, 1136 was modified, and `DEPENDENCIES.txt` changed. The PR ref lags its own branch, so a reader of #1251 sees a file set that no longer exists on the branch | **CLAIMED BY FILES, not allocated here.** Recorded 2026-12-08 03:33 EET so the list above 1023 is not read as complete without them. 1134 in the range patches `cashier_sync_push` in place by anchored replacement and is therefore a body writer without a `CREATE OR REPLACE` statement - see the section on it |
| 1165 | `1165_cash_settlement_admin_and_dispute.sql`, to be renamed from `926_cash_settlement_admin_and_dispute.sql` | PR #743, `w833-cash-settlement-admin`, head `5357ef4b7` | **HELD 2026-12-08 05:30 EET**, first claimant of 926 (it moved there itself on 2026-12-06 08:15:16, "a draft must not hold a number a live PR needs"). 926 is below master's high-water 1161, so the file cannot land as numbered. Held for the lane; released if it declines or lands something else. |
| 1166 | `1166_wallet_credit_requires_reference.sql` with `1166_wallet_credit_requires_reference_rollback.sql` and `1166_wallet_credit_requires_reference_test.sql`, renamed from the 926 files | `fix/926-wallet-credit-reference`, head `c5950324b`, open as **PR #865** | **ALLOCATED and cut 2026-12-08 05:28 EET**, commit `0246e6f7` on top of `c5950324b`, which is not in the repository; the file itself is, on PR #865 at blob `be98914c`, patch `/downloads/1166-wallet-credit-renumber.patch`, sha256 `132a9498...ea0e162`, applies clean to the branch head (`git apply --check`, exit 0, 3 renames plus 4 changed files, 108 insertions and 108 deletions, symmetric). Second claimant of 926, twenty-eight minutes behind the settlement lane. Three of the moved comments sit inside the `$function$` body of `_wallet_credit`, so prosrc moves with them and the installed body is not byte-identical to 926's; nothing pins that hash, the migration, rollback and test carry zero md5 literals, and the postcheck tests properties rather than text. `tool/check_migration_numbers.py` on the patched tree: ok, no two migrations share a number, exit 0. **No lane owns it.** Routed by main at 05:30 EET to the merger to apply and push on the branch, because #865's author expired and main confirmed that neither the wallet lane, the money chain nor the refusal lane owns it. This patch stays the artefact of record either way. **Branch head is now `9d86c8fb`, and the pgTAP job is red at "Start local database" - not because the pin is stale**: the branch's build applies migrations in filename order and 1166 is the branch's only four-digit file, so it runs before 601 and 610. See the section above. The fix is master merged into the branch, not a re-pin. [re-derived v61, 9d86c8fb] |
| 1167 | `1167_captain_accept_gate.sql`, to be renamed from `833_captain_accept_gate.sql` | PR #699, `w833-captain-accept-gate`, head `634066f7c` | **HELD 2026-12-08 05:30 EET**, sole holder of 833 since the settlement lane moved off it. 833 is below the high-water 1161, so it cannot land as numbered. |
| 1168 | `1168_coupon_remittance_bases.sql`, with `supabase/rollback/1168_coupon_remittance_bases_rollback.sql` and `supabase/tests/1168_coupon_remittance_bases_test.sql`, renamed from the 1096 files | PR #1282, `fix/1148-coupon-funder-frozen`, head `78a69b2d` (authored as **1096**) | **ALLOCATED 2026-12-08 05:48 EET.** The coupon money-base change, renumbered because master's high-water is 1161 and 1096 is below it. Free on all three sources at 05:48:17 over 2,592 refs: no file now, never in history, no row. **Must sort below 1169**: `1148_coupon_funder_frozen.sql:49` says that file reads the bodies this one writes. Not cut yet - held on the money-chain lane's answer whether 1096 was ever applied to staging or any other environment, because the already-applied marker is a string, `'1096: a coupon is money'`, read out of the live body; renaming it makes the branch miss a body that already carries the patch. The rename touches 359 token occurrences across the six files, including the marker strings and a `v_1148` identifier in this file's rollback. **CUT 2026-12-08 05:49 EET**, commit `7ef260771` on `78a69b2d` (local, not pushed), patch `1282-renumber-1168-1169.patch`, sha256 `dc9496f7007b3926a7c9f59b7201b96e5ecae4265c1e27389cca63a699e94edc`. `git apply --check` exit 0 on a clean `78a69b2d` worktree, `tool/check_migration_numbers.py` exit 0, 349 insertions and 349 deletions, all six paths renames. Numbers only, proved by reverse substitution: 1168 to 1096 and 1169 to 1148 reproduces each original byte for byte. **RELEASED TO THE MERGER 2026-12-08 05:54 EET**: the deploy lane queried both shared environments for both files' markers and found neither, registry and artifacts independently, with a positive control (19 function bodies on production and 15 on staging carry the `749:` (R8 - a figure from an earlier sweep whose statement was not retained) marker, so the same query can see a marker when one is there). No `_order_platform_coupon`, no `coupon_funder_merchant_id` column, no `platform_coupon` in the kind check, no registry rows, on staging or production; the eight scratch restore databases on the staging project are clean too. The only databases carrying either marker are the money-chain lane's 28 throwaway ones. **1096 stays claimed.** `origin/fix/1096-coupon-remittance-bases` (PR #1169, head `aa862e573`, 2026-12-07 14:35:44) still carries `1096_coupon_remittance_bases.sql` and its test, and both are byte-identical to the files renamed to 1168 here (blobs `c3a626061` and `ce9c9ecf1`); that branch has no rollback at 1096, so the rollback exists only in the 1168 rename. If it ever lands it must be closed as superseded, not merged beside 1168: two files with one body under two live numbers is the thing this ledger exists to prevent. **PR #1169 is that superseded branch and 1169 is also the migration number for `1169_coupon_funder_frozen.sql`** - they are different things, so a message that says only "1169" is ambiguous and should name the PR or the file. **LANDED 2026-12-08 09:33 EET**: `1168_coupon_remittance_bases.sql`, its rollback and its test are on master at `ac74b9d99`, brought in by `58a8a2393`. The number is spent; this row is closed. |
| 1169 | `1169_coupon_funder_frozen.sql`, with `supabase/rollback/1169_coupon_funder_frozen_rollback.sql` and `supabase/tests/1169_coupon_funder_frozen_test.sql`, renamed from the 1148 files | PR #1282, `fix/1148-coupon-funder-frozen`, head `78a69b2d` (authored as **1148**) | **ALLOCATED 2026-12-08 05:48 EET.** Who funded a coupon is frozen on the order at creation, so an admin edit to `coupons.merchant_id` cannot move a merchant's commission after the fact. Renumbered for the same reason as 1168. **Must sort above 1168**, per that file's own order-of-application note. Same hold on prior application. Its rollback runs before 1168's, which 1168's rollback states at line 6. **CUT 2026-12-08 05:49 EET**, commit `7ef260771` on `78a69b2d` (local, not pushed), patch `1282-renumber-1168-1169.patch`, sha256 `dc9496f7007b3926a7c9f59b7201b96e5ecae4265c1e27389cca63a699e94edc`. `git apply --check` exit 0 on a clean `78a69b2d` worktree, `tool/check_migration_numbers.py` exit 0, 349 insertions and 349 deletions, all six paths renames. Numbers only, proved by reverse substitution: 1168 to 1096 and 1169 to 1148 reproduces each original byte for byte. **RELEASED TO THE MERGER 2026-12-08 05:54 EET** with 1168, on the same query and the same positive control. **LANDED 2026-12-08 09:33 EET**: `1169_coupon_funder_frozen.sql`, its rollback and its test are on master at `ac74b9d99`, brought in by `58a8a2393`. The number is spent; this row is closed. |
| 1170 | `1170_two_insurance_switches.sql`, with its rollback and test renamed beside it | PR #836, `fix/921-two-insurance-switches`, head `3008d1147` | **ALLOCATED 2026-12-08 05:56 EET, and the file exists**: the merger cut this renumber itself in `3008d1147` ("1170: two insurance switches, one for captains and one for merchants"), six files, and pushed it, so this lane's own patch is **void** - a second cut would be a second rename of the same files. [re-derived v69, 3008d1147] The rename is complete: 0 lines in the migration and rollback still say 921, and the single remaining `921` in the test is the phone prefix `'+2010921'`. 921 is below master's high-water 1161, so it could never run as numbered. **Must sort below 1171.** The eight-ref hazard stands: the same body still sits as `921_two_insurance_switches.sql` on `fix/925-money-refusals`, `fix/926-wallet-credit-reference`, `fix/927-wallet-credit-reference-type-index`, `pr/864`, `pr/865` and `pr/890`, and the merger's merge-time body-duplicate refusal is what makes whichever copy lands first win. Not swept, on instruction. |
| 1171 | `1171_money_refusals_stop_reporting_success.sql`, the rewritten file | PR #1319, `fix/925-money-refusals-rewrite`, commit `39953f8c` | **ALLOCATED 2026-12-08 05:56 EET, re-derived 06:00 at `39953f8c`.** Five surgeries on five function bodies, no full-body re-emission: it writes one line in each body so the two patches that landed on master since 925 (907 on `driver_accept_batch`, 908 on `admin_settle_from_insurance`) cannot be touched. **It no longer depends on 1170**: the merchant-refund surgery is 1170's, and 1170 carries the drift guard that refuses when the installed body already reads `_merchant_insurance_enabled` ("921 has already been applied, or 749 changed; re-read both before re-running"). The file's own header states the ordering consequence: applied first it trips 1170's guard, applied after 1170 its anchor is gone. That sentence is the file's claim, re-derive it before relying on it. Free on all three sources at 05:51:49 over 2,592 refs. Its postcheck is the one the new token check refuses: two of sixteen assertions are already true of the pre-image. |
| 1172 | filename to be recorded when cut | money-chain lane, asked by main at 06:17 | **ALLOCATED 2026-12-08 06:18 EET** for the sixth function from 1170: it pins 1170's emitted body (4,842 characters, md5 `77a3b364...`) and changes one line of `admin_settle_customer_refund_from_merchant_insurance`, so the insurance-disabled path returns `ok: false, code: 'MERCHANT_INSURANCE_OFF'` instead of `ok: true` with a flag. Free on all three sources at 06:17:26 over 3,108 refs, fingerprint `c131d2a6`, master `3a1524823`. **It cannot apply until 1170 is on master**, because the pin is measured against 1170's output, so the queue position binds harder than the number: #836 (1170), then #1319 (1171), then this. 1172 is the first free number above 1171, which the ascending chain requires. |
| 1173 | filename to be recorded when cut | money-chain lane, asked by main at 06:17 | **ALLOCATED 2026-12-08 06:18 EET** for the 1057 waived-obligation fix: one predicate in `merchant_receipts(uuid,date,date)`, `status <> 'settled'` becoming `status NOT IN ('settled','waived')`, because a waived obligation leaves the held block and is still counted as money owed, so the shop's receipt is overstated by exactly the waived amount. **Nothing has to land before it**: `1057_merchant_receipts.sql` is the only migration on master that mentions `merchant_receipts` (checked at `3a1524823`), and none of 1168-1171 touches it, so the re-emitted body cannot be overwritten by anything already queued. It can land before 1170 - landing order is independent of number - and it sits at 1173 rather than in the 1164 hole because 1164 is below master's high-water and would never run. |


This document is the ledger of record. **Corrected 2026-12-08 05:32 EET:** this paragraph used to
say that `tool/open_allocations.txt` is the machine-readable copy that `tool/check_apply_preflight.py`
reads. Neither file is in master's tree. The list was deleted from master at 2026-12-07 19:48:03 by
`971d406c2` "tool: delete the migration-number ledger", and it survives only on `tool/open-allocations`;
`check_apply_preflight.py` was added on a branch by `20f6dc3b8` and never merged. The sentence was carried verbatim from v2 to v58 - 57
versions, unchanged - was true when it was written and false from 19:48 yesterday, and nothing
re-derived it, which is the same defect as the eleven lines that name 1009. What stands in its place is the next paragraph.

One consequence, named rather than left for the next reader: the keeper's own `check_number_free.py`
carries a self-test case for an `open_allocations.txt` entry with no ledger row. With the file gone from
master that case cannot fire, and the tool says so instead of passing silently - `check_number_free.py:194`
prints "absent from this checkout, so it proves nothing". That is the behaviour the reference check below
is built on: a missing input is printed, never passed.

It has already drifted, which is why this section exists. At #1042's head `724df94f` it
states that master's highest migration is 1001 at `33f959f7`, calls 1002 free, and calls 1007
to 1013 free - while master carries 1014 and 1002, 1007, 1011, 1012 and 1013 are all
allocated to live branches. A lane that took its number from that file would read a stale
tree and pick a number somebody already holds.

So: the keeper allocates here. There is no second copy to send a line to any more - the
machine-readable one was deleted on 2026-12-07 19:48:03 and nothing in the tree reads one - so a
lane takes its number from this document by asking, and a number is not allocated
until it is in this document, whatever the file says. When the two disagree, this document
is right and the file is stale - and that is a finding to report, not a licence to edit
either one quietly.

One more failure belongs here. The chain of patches that produces this file reproduces it byte
for byte from its base, and on 2026-12-07 a keeper tried to reproduce it from two filenames
recalled wrong. The run failed in a way that looked like a broken chain. It was a broken note.
Read a filename from the file on disk before putting it in a chain, and when a chain fails, check
the names before doubting the chain.

## Live without a row, or needing no file: 837, 856 and 919

**The registry is a record of what executed. This file is the record of why a file that never executed is nonetheless live.** A row for any of these would close a gap by lying about it, and 984's header is the standard, in its own words: "An 856 row now would say it ran in order when it did not, and the next reader would trust it. The gap stays a gap, documented here with its reason." These three numbers are below this table's floor of 1002, so the relationship is recorded here rather than in a row, the way 906's is recorded in the v135 header.

**837 - carried by 881, no file needed.** `881_carries_837_shift_float_correction.sql` has its own registry row; 1115's header names 881's body as its base; and the installed `cashier_sync_push` carries one 837 marker and five 1115 markers in the same body. So the shift-float correction 837 wrote is live on production inside another file's body while 837 itself never ran. Composing 837 on top would re-apply a change already in the body it is composed into.

**856 - carried by 984, no file needed.** `984_cashier_returns_gap_restore.sql` has its own registry row and its header states the case the way it should be stated: production had no 856, the objects were absent rather than merely unrecorded, and it deliberately writes no 856 registry row, for the reason quoted above. The deploy lane verified the objects present on production - `pos_returns`, `pos_return_lines`, `pos_return_flags`, `cashier_return_sale`, `cashier_return_undo`, `cashier_returns_list`, `cashier_sale_returnable` - and they are present because 984 installed them. 984's own header lists more than these seven, which is why the object list is recorded as the deploy lane read it rather than as a count.

**919 - needs no file, and never did.** 851 creates `account_day_totals` as a view at `851_wallet_accounting.sql:297` and 919 only asserts that it exists, so 919 is the 1161 ordering fact one level down: it applies right after 851 and has nothing of its own to deliver.


## 1009: FREE, never written, and named as landed in eleven places

1009 is FREE: no file at 1009 in any of the 3,101 refs on 2026-12-08 05:25 EET, never a file at that
number in the repo's history, and no allocation here. It is also named, in the present tense and as
though it had landed, in eleven lines across nine files:

- `supabase/migrations/984_cashier_returns_gap_restore.sql:73` (header) and `:482` (inside the
  `cashier_return_sale` body): "products.stock_quantity numeric(12,3), which is 1009" and "1009 makes
  it numeric(12,3) and the rounding question disappears with it".
- `supabase/migrations/985_pos_credit_sale.sql:828` (inside a body): the same sentence.
- `supabase/migrations/999_zero_value_return_records_the_goods.sql:69` (header) and `:310` (inside a
  body): "1009 makes that column" numeric, and the same sentence.
- `supabase/migrations/1001_return_stock_rowcount.sql:215` (inside a body): the same sentence.
- `supabase/rollback/1001_return_stock_rowcount_rollback.sql:170` (inside a body): the same sentence.
- `supabase/rollback/985_pos_credit_sale_rollback.sql:741` (inside a body): the same sentence.
- `supabase/tests/984_cashier_returns_gap_restore_test.sql:86`: "1009 makes it numeric(12,3) and the
  rounding question goes away with it".
- `supabase/tests/985_pos_credit_sale_test.sql:573` and `:628`: "1009 widens the column" and "that is
  1009's job, not this file's".

Six of the eleven sit inside dollar-quoted function bodies, so a correction there changes `prosrc` and
is a body change, not a comment change. 1001 is LANDED and pins its own body at
`b17ac9a0d521c736189fa8ee90e27a05` / 17,878 chars (`1001:503-504`), so the text is corrected when those
bodies are next re-emitted for another reason, and not before.

**The widening it describes touches two columns, and no migration touches either:**
`public.products.stock_quantity integer DEFAULT 0` at `000_baseline.sql:131`, and
`public.product_inventory.stock_quantity integer DEFAULT 0 NOT NULL` at `000_baseline.sql:127`. The
only DDL that ever widened either is `1924bbd0b` "1002 scratch: the product model half of the widening,
cut off master", which adds `supabase/migrations/1002_pos_numeric_and_pull_widening.sql` containing
`ALTER COLUMN stock_quantity TYPE numeric(12,3) USING stock_quantity::numeric(12,3);`, reachable only
from `origin/pos/1002-scratch`. If the widening is revived it takes a number from this list above 1044.

The full sweep of comments naming a number with no file, with the two-kind split and the method, is
`/downloads/phantom-number-sweep-2026-12-08.md`, taken at master `698584352`.

## Recorded, not fixed: three checks and one number fact, 2026-12-08

Read at master `698584352`, 3,101 refs, 05:25 to 05:28 EET. None of these was fixed; each carries a
file:line so the next pass does not have to find it again.

**The dependency ledger is clean, and that is a result rather than an absence.** Every `requires` row
in `supabase/migrations/DEPENDENCIES.txt` was parsed at that commit: **22 rows, 0 targets without a
file on master.** No dependency edge points at a number nothing carries, so neither the merge gate nor
the derive tool is being handed a missing target. Re-measured 2026-12-08 05:29 EET against origin/master `698584352` (unchanged since 05:22): **22 rows, 0 targets without a file, 440 numbered files.** This result is carried in every future version with its date, because "checked clean on this date" ages honestly and an absence does not.

**435's Gate B has an arm nothing can reach.** `435_pharmacy_purge.sql:281-330` reads `to_regclass`
and `pg_constraint` and accepts exactly three catalog states, aborting on a mixed shape, so the check
runs and can fail. Its third state, "post-433" (drug_catalog and both FK sides absent), cannot be
produced by anything in the tree: 435 drops only the `pharmacy_transfer_requests` side, and 433, which
drops the other, is not on master. The arm is dead and the comment presents it as reachable. When 435
is next re-emitted for any other reason, that arm goes, or the comment says it is unreachable until
433 lands.

**The 913 harness arm measures a copy.** `supabase/harness/907_insurance_reassign_harness.sh:1151-1188`,
arm 21, builds a hand-written "913-shaped `confirm_handoff`" inline and asserts that 907's splice does
not skip it, then that a second run does skip. It can fail, so it reads as coverage of 913. It never
reads 913: if 913 lands with a different body, the arm still passes. A test that measures a copy of a
file that does not exist.

**The repo's own merge rule disagrees with this list about who assigns a number.**
`tool/check_migration_numbers.py` states the rule as "assigned at merge time, by whoever merges, in
merge order: the highest number on live master plus one, skipping numbers already claimed by open PRs".
A lane that cuts at a number of its own choosing is following a rule the tool does not state, and that
number is provisional until it merges. That is the mechanism behind 833 to 926 to the second collision
at 926: the move was made to satisfy the merge rule and landed on a number another lane had just taken.

## What the tool should say about who assigns a number

**Approved by main 2026-12-08 05:30 EET, with one addition: a provisional number is a warning, not a
refusal.** The line, unchanged from v59:

> Numbers are allocated by the migration keeper before a file is cut; the allocation list committed at
> this commit is the authority; a number cut without one is provisional and is renumbered at review,
> not at merge.

**And the tool's behaviour under that line, which is the addition:** a provisional number produces a
warning that names the number and the missing row, and the tool refuses nothing. A lane that cuts a
file before asking is told to ask, not stopped from working. That is the difference between this rule
and the one it replaces: the current rule is unfollowable, and a rule that stops work when it cannot be
followed is how the last list ended up ignored. `[re-derived v60, 698584352]`

**What it would need to know to say it.** The list itself, committed in the tree it is checking, machine
readable, one row per number with the filename and the state. The tool cannot see the claim: another
lane's branch is not in its tree, and `refs/pull/*` is not fetched by a default clone, which is exactly
why the current rule is unfollowable by the person it addresses. And the list has to be checked against
the tree on every run, both ways: every row marked LANDED must have a file at that number here, and
every numbered file must have a row. That is the check the last list did not have.

**Why the last list died, because the next one will be judged on the same ground.** `971d406c2`, CI
lane, 2026-12-07 19:48:03, deleted `tool/open_allocations.txt` with the argument that numbers are
assigned at merge time by the one merger, so "a hand-maintained list sitting next to that rule is a
second and weaker authority", and that this one "failed in the unsafe direction": its header said a
number not on the list is not allocated, while master carried 1000, 1001, 1014 and 1115 with no row.
A lane trusting it could have taken 1115, which is a live migration. The argument is sound about the
file it deleted. It is not sound about this document, which carries those four rows, and the difference
is not diligence, it is that this one is re-derived against a named commit and the other was not. So the
proposal above is only worth making if the tool reads a list that fails when it drifts.

**The keeper's reference check, queued 2026-12-08 05:32 EET and not built tonight.** A report next to the
duplicate-number detector, run on a schedule against a named commit, printing its count every run so a
shrinking population is visible. It flags a comment, test or doc that names a migration number which has
never had a file in any ref, and its grammar is deliberately narrow: present tense only, never-had-a-file
rather than not-here-now, an exemption list for the honest phrasings (renumbered from, held, planned,
never written, branch-only, if it lands), and a third outcome of unclassified that is printed rather than
passed. **Why it is not a merge gate, in the words this belongs in its own header: a check that gets
switched off is worse than no check, because it looks like coverage.**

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
| 2026-12-08 | 1147 | merchant stock screen, asked by main at 02:53:33 | a new paged inventory RPC returning an inventory page joined to the product, ordered by `(stock_quantity, product_id)`, because the current reads truncate at the API row cap and a merchant above the cap cannot find a product to restock. New function rather than an edit to `get_my_products`, which 451 pins by md5 | to be recorded when cut |
| 2026-12-08 | 1148 | coupon funder freeze, asked by main at 02:55:07 | a `coupon_funder_merchant_id uuid` on `orders`, a BEFORE INSERT trigger stamping it from the coupon row, three call sites repointed through `_order_platform_coupon` (currently dead code), and a backfill scoped to open orders | landed as `1169_coupon_funder_frozen.sql` on master `ac74b9d99` (commit `58a8a2393`); **1148 released, never used** |
| 2026-12-08 | 1149 | cashier sync-push shift resolution, asked by main at 02:57 | `cashier_sync_push` resolves a sale's shift through `pos_shifts.client_op_id` before the cashier-plus-timestamp fallback, for two offline tills on one login. Ordered above 1142 and cut from 1142's body once 1142 is green | to be recorded when cut |
| 2026-12-08 | 1150 | security reviewer, asked by main at 02:58 | the anon-grants revoke: anon DML off the three spatial relations, anon SELECT off `order_items`, duplicate `rs_view` policy dropped, one file because the baseline re-grants inside error-swallowing blocks; plus the `restaurant_settings` anon-SELECT judgement in the header | to be recorded when cut |
| 2026-12-07 | 1040 | money chain lane | `public.finalize_driver_earnings`: the SUM in the payout loop and the UPDATE that marks what it summed must agree on `settlement_id IS NULL`, or a second run inside one settlement counts already-marked rows and pays them again | to be recorded when cut |
| 2026-12-07 | 1050 | cashier lane | reserved at 12:10 EET for the server half of the replay reconciliation fix, withdrawn at 12:12 EET and the number left free: the change replaces a function body that 1080 re-emits, so any number below 1080 loses the change on apply order, silently. A number is not a claim about order of effect | - |
| 2026-12-07 | 1043-1044 | money chain lane, released by the keeper | reserved for merchant withdrawal caps and for referral rules, and never used: the work was cut under lower numbers, `1023_admin_payout_caps.sql` in PR #1104 and `1025_referral_revocation.sql` in PR #1118. This line is "reserved for work that was cut under a lower number", which is not the same entry as a renumbering | - |
| 2026-12-07 | 1051 | money lane | revoking EXECUTE on `merchant_request_cash_payout` and `owner_review_merchant_cash_payout`, the cash-balance pair 749 created. Not the RPCs 1023 caps, so no `requires` line is owed; 1013 re-grants `authenticated` and sorts below it | `fix/1015-revoke-client-cash-payout`, PR #1128. The branch name keeps 1015 because renaming a pushed branch means deleting it, so a scan of refs will see 1015 in a branch name and find no 1015 file |
| 2026-12-07 | 1052 | money lane | the top-up rounding close on `merchant_request_commission_topup`: the only migration in the tree that carries that body is 535, so nothing above 1052 re-emits it | to be recorded when cut |
| 2026-12-07 | 1053 | pos-stock lane, allocated by the keeper | the void core, cut as 990 in PR #1056, below master's high-water 1001 and therefore refused on any target that has 1001. Above every number in the tree; nothing above 1001 re-emits `_pos_void_core`, and the chain that pins it stops at 998 | `mig/990-pos-void-core-stock-and-deferred`, PR #1056, head `50512e0e`. The branch name keeps 990, the second branch today whose name is a stale number |
| 2026-12-07 | 1054 | keeper | the re-pin on the void core, cut as 998. A pin has to sit above the body it pins | to be recorded when cut |
| 2026-12-07 | 1021 | pos-stock lane, corrected by the keeper | recorded as the void core's new number on the strength of a branch name, and no 1021 file exists on any ref. The branch `cashier/1021-pos-create-sale-stock-applied` carries `970_pos_create_sale_stamps_stock_applied.sql`, whose header says 970, and the void core is 990, a different file on a different branch. The number is free | - |
| 2026-12-07 | 1055 | production/payout lane, on the parent's instruction | the 1013 renumber, and the re-cut now exists on the branch: `1055_payout_debit_on_paid.sql` with its rollback and test, 14 files on PR #1080. 1013 defines eight functions and deletes strings 1022 asserts on two of them; 1023 requires 1022 and rebuilds `merchant_request_payout` from the 417 body, so the re-cut has to carry 1022's gate and 1023's caps forward - and the branch's `DEPENDENCIES.txt` line does declare both, with a comment saying why | `mig/1013-payout-debit`, PR #1080. The branch name and the PR title still say 1013, the fourth branch today whose name is a stale number |
| 2026-12-07 | 1053, 1054, 1056 | pos-stock lane, recorded by the keeper | the ascending set is on one branch: PR #983 at `f8de70eb` carries 1053, 1054 and 1056 as files, and its `DEPENDENCIES.txt` carries the three lines that were owed - `1053 requires 985`, `1054 requires 1053`, `1056 requires 1001 986`, each with a comment naming what it pins. 1056 declares 986, which is more than the 1001 I predicted; it is what the file pins, so it is right. One stale number left: 1054 line 60 still reads `-- 998: the restore above is this writer's`, which is the number 1054 replaced. Reported, not fixed | `feat/pos-stock-batches`, PR #983 |
| 2026-12-07 | 1056 | merchant app lane, allocated by the parent | restores the stock-ledger ownership declaration on `cashier_return_sale` and `cashier_return_undo` after 985, 999 and 1001 drop it, plus a deferred tripwire that raises on a double. Above 1001, 1053 and 1054 by requirement, so above every file it touches | to be recorded when cut |
| 2026-12-08 | 1160 | cashier lane, asked by main at 03:33 | the wallet-lock exemption on 533's `_trg_wallet_lock_merchant_write`, so a `products` UPDATE by the stock accountant is not read as a wallet-locked write. A locked merchant cannot sell without it, and it must land with 1135 | to be recorded when cut |
| 2026-12-08 | 1161 | cashier lane, asked by main at 03:33 | the `cashier_sync_pull` tombstone boundary: `>` for removals, `>=` for products. A defect on master, independent of the stock series | to be recorded when cut |
| 2026-12-08 | 1162 | PR #828 (`w912-refusal-debt-and-reversal`), on main's approval at 04:30 | the delivery-fee debt paid from the wallet, above 1159 because it needs that table | `1162_pay_my_delivery_debt.sql` |
| 2026-12-08 | 1163 | PR #828 (`w912-refusal-debt-and-reversal`), on main's approval at 04:30 | the refusal compensation on 1159's capture body | `1163_refusal_compensation.sql` |
| 2026-12-08 | 1164 | nobody yet: re-proposed for `1055_deliveries_view_party_mask.sql` | **NOT ALLOCATED, a proposal.** This row **replaces a stale proposal**: 1164 was never proposed for anything before this minute, and the number it holds now was proposed at 03:35 for the deliveries mask, then taken at 04:33 by the refusal lane for `1162_pay_my_delivery_debt.sql`. Anyone who finds a 1162 reference to the mask elsewhere should read it as this row. The detector found 1055 claimed by two files: `1055_payout_debit_on_paid.sql` (#1080, first added 12:38:39) and `1055_deliveries_view_party_mask.sql` (#1174, first added 14:34:09). By the 1116 rule the earlier claim keeps the number and the later file moves. 1162 has never existed on any ref. This row records a proposal, not a number: the file belongs to another lane and I do not renumber it on my own initiative | `pr/1174` |
| 2026-12-07 | 1038 | production lane | `supabase_migrations.rollback_records`, written by the rollback file inside its own transaction and read by the applier on every run. Allocated because the lane had cut it at 1015, which was already held | `feat/rollback-records`, PR #1091 |

A reserved number is held for the work named against it. If the branch is renamed the
number follows the work, not the name, and the keeper records the new name.

| 2026-12-08 | 1165 | keeper, held for the settlement lane | 926 is below master's high-water 1161 and has two claimants; the settlement file is the first claimant, at 2026-12-06 08:15:16 | PR #743, `w833-cash-settlement-admin`, head `5357ef4b7` |
| 2026-12-08 | 1166 | keeper, held for the wallet lane | second claimant of 926, twenty-eight minutes behind the first; 926 is unlandable either way, so both files need a number above the high-water | `fix/926-wallet-credit-reference`, head `5cf067b11` |
| 2026-12-08 | 1167 | keeper, held for the captain gate lane | sole holder of 833 since the settlement lane moved off it; 833 is below the high-water and cannot land | PR #699, `w833-captain-accept-gate`, head `634066f7c` |
| 2026-12-08 | 833, then 926 | settlement lane, its own commit, recorded by the keeper | it closed the 833 collision by moving to 926, and the wallet lane took 926 twenty-eight minutes later, so the move created the next collision instead of ending it. 833 now has one holder, and neither 833 nor 926 can land | `5357ef4b7` "renumber: a draft must not hold a number a live PR needs, so 833 moves to 926", 2026-12-06 08:15:16 |

| 2026-12-08 | 1166 | keeper, cut for the wallet lane | 926 has two holders and is below the high-water; the renumber is cut and waiting on the lane to take it | commit `0246e6f7` on `fix/926-wallet-credit-reference` head `c5950324b`, patch `1166-wallet-credit-renumber.patch` |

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

The pin aborts with a message that names both hashes and tells the operator to patch the
body that is there rather than overwrite it. A migration that replaces a body with no pin
does not land. The checker can follow; the rule holds today.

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

**Set as of 2026-12-08 05:46 EET, `origin/master` `698584352`, 3,101 refs: four numbers in conflict -
1034, 1055, 1116, 1120.** 1035 has dropped off the list and is resolved: it is spent on master
(`1035_admin_set_merchant_status.sql`, added by `2c9c6131` on 2026-12-07) and the member scope guard that
wanted it moved to 1154. 1120 now has a third claimant on the fleet (`mutation/1120-weight-cases`, with
`cashier/1120-payment-sum` and `lane/1120-cancel-obligation`), which changes nothing about the ruling:
1120 was allocated to the cashier lane and its payment-sum guard has already moved to 1156.

The rule used for every one: the branch closest to merging keeps the number, the others
renumber above the highest landed number (1014). Closest to merging means an open PR
beats a closed one, and a closed PR beats a branch with no PR at all.

**1116, free on master and claimed three ways in the fleet.** `origin/master` at `89c4d196da`
carries nothing at 1116, so the number is free where the applier looks. It is not free where the
fleet works: `1116_admin_scope_guard.sql` sits on `pr/1089` and `sec/1034-admin-scope-guard`,
`1116_refusal_compensation.sql` on `lane/1116-refusal-compensation`, and
`1116_refusal_debt_and_reversal.sql` on `w912-refusal-debt-and-reversal` - four refs, three files.
v14 had also allocated 1116 to #828 as an intention; a file beats an intention, so that allocation
is SUPERSEDED and #828's series needs a fresh number as a series, not file by file. The three
claims are a race the ledger cannot settle: whichever merges first takes 1116 and the other two
renumber above the top at that moment.

**1035, landed to the admin lane and claimed by the security lane.** `1035_admin_set_merchant_status.sql`
(blob `87d79935`, added by `2c9c6131` on 2026-12-07) is on master, so 1035 is spent. The member
scope guard's `1035_member_scope_guard.sql` exists only on `sec/1035-member-scope-guard` and
`origin/pr/1092` (head `453d7960`). This is a real collision rather than a stale name: the two
files are different work, so #1092 needs a fresh number above master's top 1115 before it merges.
Nothing was renumbered here; the allocation is the security lane's to ask for.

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

## Numbers claimed in the fleet and not on master

Free is two questions, not one: above the top, and claimed by nobody. This list answers the first;
the second needs the branches.

Taken 2026-12-08 02:24 EET with `git for-each-ref refs/remotes/origin` (2,437 refs) and a
`git ls-tree -r <ref> -- supabase/migrations` per ref, compared against `origin/master` at
`bc1bf457`: 173 number-and-file pairs at or above 1002 exist on a branch and not on master. Five
numbers are claimed by more than one file:

| number | files |
| --- | --- |
| 1002 | `pos_numeric_and_pull_widening.sql`, `region_scoped_admin_everywhere.sql` |
| 1016 | `user_region_write_path.sql`, `wallet_checkout_rollout_flag.sql` |
| 1034 | `admin_scope_guard.sql`, `drop_product_inventory_trigger.sql`, `product_inventory_no_invented_stock.sql` |
| 1055 | `deliveries_view_party_mask.sql`, `payout_debit_on_paid.sql` |
| 1116 | `admin_scope_guard.sql`, `refusal_compensation.sql`, `refusal_debt_and_reversal.sql` |

This list goes stale the moment a branch is cut, so it is regenerated on every revision of this
ledger and the date above is the only date it is true for. An allocation that quotes this list
without re-running it is quoting a snapshot, and tonight two near-misses came from exactly that:
1057 sat inside a FREE range master already carried, and 1116 looked free because nothing on master
had it.

### A free number is a snapshot, not a reservation

Every answer to "is this number free" carries four things, or it is not an answer: the sha256 of the
ref list it was computed from, the number of refs in that list, the committer date of the newest
commit reachable from it, and the minute the fetch that produced it finished. "Free" and "free as of
02:28" are different claims, and only the second one can still be defended an hour later.

An allocation is a snapshot of a moving fleet, not a reservation of a name. Nothing here holds a
number for a lane that has not written the file. A lane that plans a number is invisible to every
instrument; a lane that has committed one is visible the moment the refs are fetched. So a claim
becomes a file in the first commit, and a number with no file can be taken by the next file that
appears.

The population that actually collides is every branch head and every PR head on the server, and a
local clone holds only what it has fetched. On 2026-12-08 this clone held no `refs/pull/*` at all,
so all 1,254 PR heads were invisible to any scan of it. The fetch that fixes this is
`git fetch --no-tags --prune origin '+refs/heads/*:refs/remotes/origin/*' '+refs/pull/*/head:refs/remotes/origin/pr/*'`,
and it belongs before the count, not after it.

Measured failure, kept because the numbers are the lesson: at 02:25 this list reported 1141 and 1142
free after listing 2,437 refs. Both were wrong. The files were added at 01:26:41 and 02:01:49, before
the listing. The listing was of a stale mirror whose newest reachable commit was 01:37:49, and 1,185
of its 2,437 refs no longer existed on the remote at all: a fresh fetch with `--prune` left 1,307 refs
of all kinds, and the live population under `refs/remotes/origin` is 1,253 branch heads plus 1,254 PR
heads. A ref count is not a freshness claim, and it is not a population either: 2,437 refs including
1,185 dead ones looked like a bigger list than 2,507 live heads. Fetch, then count what the refnames
are, then stamp. And count them with a filter that recurses: `git for-each-ref 'refs/remotes/origin/*'`
matches one level only and reported 301 where a plain filter on the refname reported 1,254. A pathspec
is not a population either.


Measured again at 02:53:57 EET, for 1147: the local mirror of the server, last fetched at 02:44:38 EET (master `924c8b93`), 2,561 refs (1,253 branch heads, 1,254 PR heads, plus the rest). The fingerprint here is over `%(refname) %(objectname)` lines for every ref, which is a different recipe from the one above and therefore a different value: `594411994c2a4ef832a49c1e84ce037837bac204e73601eab1e685758f93f488`. Read per ref with `git ls-tree -r --name-only <ref> -- supabase/migrations`, 875,249 path lines, 809 distinct numbers, top of the real range 1142. Nothing at 1143-1149 exists as a file on any ref; 1141 and 1142 are files on #1269 and #1271. The only number above 1142 is `9999_dep_gate_negative_probe.sql`, a probe file on one ref, not a migration. No fetch was made at 02:53: the ref list is the one fetched at 02:44:38.

Measured again at 02:29:28 EET, for 1145 and 1146: fingerprint `0f6833cb26040a55da6cf86d8dfda0fe7dc0062aed001c911899dc76b0b70ed5`, 1,253 branch heads and 1,254 PR heads, newest commit 02:27:29, master `89c4d196` with 1115 as its top number. Nothing at 1140-1149 on any ref except `1141_cashier_pharmacy_merchant_type.sql` on #1269 and `1142_cashier_weight_stock_grams.sql` on #1271.

## One function, three numbers

`cashier_sync_push` is written by three files that are not on master together: `1080_pos_sync_refuses_non_positive_lines.sql`
(unlanded, `pos/837-non-positive-lines`, #1069), `1142_cashier_weight_stock_grams.sql` (#1271), and 1149 once it is cut. Each one
re-emits the whole body, so number order decides application order, and the last file's text is what ends up installed. A file cut
from an older body does not fail loudly: it installs, its own pin matches its own text, and the change between them disappears.

**Verified at 02:57-02:58 on 2026-12-08, each hash computed rather than quoted:**

| | body md5 | body length | pins | notes |
| --- | --- | --- | --- | --- |
| master `881_carries_837_shift_float_correction.sql` | `9eefe3f5d4983c5801d31aaa22a4a7f1` | 32,534 | - | the body production-class installs today |
| 1080, blob `1977736633` | `45276ed6249500a026bc233737c33c22` | 39,509 | **pre-image `9eefe3f5`/32534, post `45276ed6`/39509** | preflight refuses to run on any body but master's; post-check refuses to leave `v_has_return` in the function |
| 1142, blob `289db5d0` (#1271 head `47f71883`, 90,604 B) | `e8236cf1404408f79dc45d6f9413ba74` | 42,797 | `63f64350`/20262 and `1a10efab`/9122 | those two pins are `cashier_return_sale` and `cashier_return_undo`. **Nothing pins the `cashier_sync_push` body it installs** |

**1142 does not carry 1080's guards.** No `NON_POSITIVE_QTY`, no `NEGATIVE_CLIENT_PRICE`, no `MISSING_CLIENT_PRICE`, no
`pg_advisory_xact_lock`, no NaN guard - and it still carries `v_has_return`/`can_return`, the flag 1080's post-check exists to keep
out. So landing 1142 after 1080 as it stands deletes five guards and reinstates a return flag.

**The re-cut order, with the reason:** a migration numbered 1080 always applies before one numbered 1142, on a fresh database and on
production alike, so 1142 is the file that has to carry 1080's guards, and it cannot carry them unless it is cut from the body that
has them. Renumbering 1080 above 1142 is worse than the re-cut, because it leaves a number that has been discussed for two days
attached to the wrong file.
1. 1080 lands unchanged. Its preflight already pins master's body; its post pin and six content assertions already describe the
   change it means. The deliverable is the body diff against master: 102 added lines, 6 removed, each removal tied to the post-check
   that requires it (`/downloads/1080_body_diff_vs_master.diff`).
2. 1142 is re-cut from 1080's landed body, weight/grams added on top, pinning that text, **and it must not reintroduce
   `v_has_return`** - it needs its own post-check asserting the flag is still absent, because 1080's post-check will not run a second
   time when 1142 installs. A post-check that runs once protects only the state it ran in.
3. 1149 is cut from the re-cut 1142.

**A wrong claim of mine, kept in the open.** At 02:55 I reported that 1080 silently removes 881's `can_return` permission block, and
that landing either 1080 candidate would delete a gate. That was wrong. The file removes those six lines deliberately and asserts the
removal twice: the preflight pin refuses any body but master's, and the post-check raises if `position('v_has_return' in v_src) <> 0`
("a pushed sale must not be able to declare itself a return"). The removal is correct because `NON_POSITIVE_QTY` refuses `qty <= 0`
before any money maths, so the flag is unreachable and the file deletes dead code and pins that it stays deleted. Corrected to main at
02:55:56 with the evidence, and the lane messages were corrected on the strength of it. What survives from that report is the sibling
finding above, which is real and is the reason for the re-cut.

**Rule: an identical body hash does not mean you are looking at the same file.** My pin search ran on 1142's blob `7d1cad5d` while
the PR head had moved to `47f71883` (blob `289db5d0`, 3,081 bytes larger). The `cashier_sync_push` body is byte-identical in both -
`e8236cf1`/42797 - which is exactly why the size and md5 matched and the pin search returned nothing: the pins live outside the body,
and a search for something outside the body answers about the commit you searched, not the one you meant. Fetch, resolve the blob,
then search; and say which commit the answer is against.

**Rule: a lone pin proves the body is the one the file carries, never that the change is the one the file means.** A pin pair - a
pre-image pin that refuses to run on anything but the expected body, plus a post pin and content assertions that refuse to leave the
function in a state the file did not intend - is the shape 1080 has and the shape 1142 and 1149 need. The four mutation-fixture
copies of 1080 (below) are the proof of the weaker half: each moved its post pin to its mutated body, so each installs cleanly and
passes its own check.

**The mutation fixtures, recorded because they will be found again.** Four of the six 1080 blobs on the refs are the cashier lane's
"MUTATION, PROOF ONLY, NEVER MERGE" copies, dated 2026-12-07 15:01-15:51: `pr/1196` `a6e385ca` (NON_POSITIVE_QTY removed),
`pr/1198`+`pr/1200` `a82b508f` (NEGATIVE_CLIENT_PRICE removed), `pr/1201` `9f2ccbea` (NON_POSITIVE_QTY removed), `pr/1182` `f23a738e`
(MISSING_CLIENT_PRICE removed). Two of the four branches the todo named no longer carry the file at all. They are being closed so the
number stops reading as contested.

## A rollback that installs a whole body cannot prove it reversed what ran

Two candidate rollbacks for 894 were offered tonight, 6,126 bytes and 19,164, and the money chain rejected both **by running them** rather than by reading:
a throwaway local Postgres, a database copied from the 1096 chain template, 894 and 896 applied forward under `--single-transaction`, then each candidate,
then a catalogue snapshot diffed against the pre-894 snapshot. Master's pair - 896 at 14,088 first, then 894 at 18,878 - returns the catalogue byte for byte:
`confirm_handoff`, the poster, cdc and qr back to their baseline md5s and lengths, every object 894 and 896 added gone.

What the two candidates are, because the shape is new:

- the 6,126 names **904, which does not exist on master**, and its guard cannot fire on any database this tree builds: it expects `confirm_handoff` at
  4006/`7d7b3b5b` and the tree gives 3158/`a94e8629` after 894 alone. It was measured on a database carrying later migrations, so on a chain built from master
  it refuses and does nothing. It counts nothing - zero inverse replacements, zero count assertions - installs one stored whole body pinned `9476a77f`/1657,
  never touches `_749_post_remittance_commissions` (so the poster still takes the merchant commission lock first, which is 894's change left in place), and
  its stated reason for skipping `confirm_handoff` is false: it claims 896 splices the insurance lock in only when the body does not already take it first,
  and the built chain shows `driver_insurance_accounts ... FOR UPDATE` inside 894's block;
- the 19,164 **rewrites a body nobody wrote**: it stores a `confirm_handoff` that changes `o.driver_id <> v_d` to `IS DISTINCT FROM v_d`, and only 749 and
  896 ever define that function, both with `<>`. Its md5 pin hashes its own rewrite, so its guard cannot tell the body it expects from the body it invented.

**The rule:** a rollback that installs a stored whole body instead of reversing each fragment by guarded count can look complete and pass its own pin while
deleting text a later migration spliced in. The pin proves the body is the one the file carries; it never proves the file reversed what ran.

## A body writer that is not a re-emitter, and the hazard it creates

`1134_pos_stock_exact_kinds.sql` on **#1251** (`lane/1131-1139-pos-stock`, head `ec0cef3d`) changes `cashier_sync_push` **without containing a
`CREATE OR REPLACE FUNCTION` statement at all**: it reads the installed body, asserts its anchors with `position(...) > 0`, and rewrites it with `replace(...)`,
stamping `pos.stock_kind` into the sale, void and restore paths. No file in the 1131-1139 series defines the function, which is why a list built by searching for
the definition cannot contain it. **The applied body is not the body any file contains** - and a patch chain moves the body identity just as surely as a
re-emission does.

`1151`'s own header names the hazard: 1134 pins the body it expects at `96bd192d`/39,744 (1115's), so **if 1134 applies first, 1151's preflight refuses**; if
1151 applies first, 1134 finds the body already carrying `pos.stock_kind`, skips by itself, and otherwise needs one line changed - its md5 and length re-pinned
to the body 1151 installs. 1151 states that both of 1134's anchor statements survive in its body byte for byte, so the re-pin is the whole of the fix.

The order therefore has a fork that numbers alone will decide wrongly: 1134 sorts below 1151, so on a fresh chain **1134 applies first and 1151 refuses** unless
1151 is re-pinned to 1134's body. Either 1134 lands first and 1151 is re-pinned, or 1134 is moved above 1151 and re-pinned to 1151's body.

**And the numbers 1131-1139 are claimed by #1251**, which is nine migrations nobody on this ledger allocated. They are on a branch, so they are claimed by
files, and the list above 1023 is incomplete without them.

### 1151 and 1134 both refuse whichever runs second

**1151 does not carry 1134's stamping.** The only occurrence of `pos.stock_kind` in 1151's file is a comment at line 20 that describes 1134's skip behaviour. Its
installed body `9a98dc5f`/46,720 has no `set_config('pos.stock_kind', ...)` anywhere. So a 1151 install above 1134 **erases the surgery**: 1134's anchors
surviving is not the stamping being present, exactly as the parent said.

**And 1134 hard-pins the body it expects.** Its `$cashier_sync_push$` block at :305 resolves the function by signature, skips with a NOTICE when the body
already states its kind, and otherwise refuses unless `md5(prosrc)`/length match what it was written against (`1134: cashier_sync_push is not the body this
migration was written against (live md5 %, length %) - re-pin before rewriting`). That pin is 1115's body, the same one 1151 pins.

So both orders fail today: 1134 first, 1151's preflight refuses; 1151 first, 1134's pin refuses. **The fix is not a number.** 1134 sorts below 1151, so on a fresh
chain it applies first, and **1151 must be re-cut from 1134's landed body** - carrying both the stamping and the six guards - with its pre-image pin re-computed
to 1134's body. That is the same three-way merge the lane already did once (837 as common ancestor, 1115 and 1080 as the two deltas); this one has 1134 and 1115
as its two deltas. Moving 1134 instead means moving 1135-1139 with it, because the series depends on it.

**The rule, in the words the next person cutting a file will read:** a body can be changed by a file that never emits it, so before pinning a pre-image, ask
what has **edited** the body and not only what has **replaced** it. Every pin in this chain assumes a re-emission model, and 34 files on master do not use it.

**And the sentence about 1151's header:** "both of 1134's anchors survive in its body byte for byte" was true and it meant nothing - anchors surviving is not the
stamping being present. `pos.stock_kind` appears once in 1151, in a comment at line 20.

## The 1116 collision

Three files have held the number 1116, on three live branches. None is on master.

| file | branch / PR | added | note |
| --- | --- | --- | --- |
| `1116_admin_scope_guard.sql` | `pr/1089` = `sec/1034-admin-scope-guard`, head `2ec4cc64` | `7d337863`, 2026-12-07 **17:28:50**, "Renumber 1034 -> 1116: #1202 keeps 1034" | **first claim**, and it arrived by an explicit renumber decision |
| `1116_refusal_compensation.sql` | `pr/1237` = `lane/1116-refusal-compensation`, head `827b60e4` | `827b60e4`, **20:05:12** | blob `f8d2072c` - a **draft superseded by the same lane's own 1118** |
| `1116_refusal_debt_and_reversal.sql` | `pr/828` = `w912-refusal-debt-and-reversal`, head `791b5d19` | `1567524e`, **20:12:34**, "1116-1118: the refusal line takes numbers above production's high-water of 1023" | took 1116 forty-four minutes after it was claimed |

**Ruling: 1116 stays with `1116_admin_scope_guard.sql`.** It is the first claim, it was a deliberate renumber rather than a guess, and it is the file whose
number was decided by the 1034 ruling.

**`1116_refusal_debt_and_reversal.sql` moves to 1159** - the next free number on the scan at 03:30:47 EET (fingerprint `9dbc0963…`, 2,562 refs, newest commit
2026-12-08 03:24:54 +0200, nothing claimed at 1152-1159).

**`pr/1237` is a superseded draft and should be closed, not merged.** Its `1116_refusal_compensation.sql` (blob `f8d2072c`) is the same work as `pr/828`'s
`1118_refusal_compensation.sql` (blob `2c31798e`), revised. The lane resolved its own internal collision at 20:12 by moving compensation to 1118 and putting the
debt file at 1116; #1237 is the state before that.

**Consequence for the restore recipe (#1297), which names 1116, 1154 and 1150:** if its first entry means the refusal line, that becomes **1159** and the recipe
must be updated before it can run. I cannot tell from the number alone which file the recipe means, because both candidates are real work by different lanes -
**and that is the argument for the recipe naming files rather than numbers.** A number does not identify a file when two files have held it. 1154 and 1150 are
unchanged: 1154 is allocated here with no file yet, 1150 is `1150_anon_grant_tightening.sql` on `pr/1284`.

### What stops two lanes allocating the same number at the same time

**Nothing.** The allocator sees pushed refs; the high-water gate sees a merged tree at apply time. A lane that cuts a file without asking touches neither, and
both 1116 collisions were exactly that - one lane took the number 44 minutes after another had claimed it, and a third took it seven minutes before that. The
only thing that catches it today is a scan like this one, run by hand, after the fact.

That is a named gap rather than a vague worry: **two lanes can allocate the same migration number concurrently, and neither the allocator nor the high-water gate
can see the other until both are pushed.** The fix is a reservation step that runs before the file exists - which is the same conclusion as the earlier note that
the scan is the reservation step, with the addition that the scan only works if the lane asks first.

### The 1116 gap, with its date and its three times

**Found by hand at 03:30 on 2026-12-08.** The three claims, all on 2026-12-07: `1116_admin_scope_guard.sql` at **17:28:50**, `1116_refusal_compensation.sql` at **20:05:12**, `1116_refusal_debt_and_reversal.sql` at **20:12:34**. The last two are **7 minutes 22 seconds** apart. The first claim and the discovery are **10 hours 1 minute** apart. Nothing in the pipeline reported it: no check refused, no job failed, and all three files were still numbered 1116 when a person read three pull requests in one evening. Three hours is the cost of finding it by reading; the detector below is the cost of finding it by scan.

### The detector that would have caught all three

`tool/check_duplicate_migration_numbers.py`, written 2026-12-08 and delivered as a patch (`tool-check-duplicate-migration-numbers.patch`, 1 file, 259 insertions, **local, not pushed**). For every ref under a prefix it lists the migration files, takes the leading number, and reports two classes:

- **a collision:** one number carried by different filenames on two refs, where at least one of those refs is not an ancestor of the base branch. A renumbered file leaves its old name on old refs, so a collision is only reported between refs that could still merge.
- **a re-claim:** a file on an unmerged ref at a number the base branch already carries under a different name. This class has no error message anywhere: the registry records one row per number, so a second file at that number can neither land nor apply, and the pipeline stays green.

The claims, each separate: `--self-test` prints **4/4** (refuses two files at one number, ignores the same filename on two branches, ignores a merged branch, refuses a landed number); the real run exited **1**, took **18 seconds**, over **2,562 refs**, against `origin/master` `6aa9aad8` (newest commit 2026-12-08 03:24:54 +0200), ref fingerprint `9dbc0963c242d15771b922fe827923da50d03a97b4dade7128c2b1b649cae20d`, read at 03:32:36 EET.

**Six numbers in conflict and one re-claim, and none of them was found by anything but reading:**

| Number | The files, and their refs | On master? | What it means |
| --- | --- | --- | --- |
| **1035** | `1035_admin_set_merchant_status.sql` on 138 refs, `1035_member_scope_guard.sql` on 2 (`pr/1092`, `sec/1035-member-scope-guard`) | **YES. The admin file landed on master at 2026-12-07 15:12:13, commit `2c9c6131`** | **This is the re-claim, and it is the serious one.** The guard's file first appears on `pr/1092` at 2026-12-08 02:24:19, **11 hours 12 minutes after the number had landed**. A draft at a landed number is not a collision between two drafts: it will fail to apply or, worse, apply over something the registry has already recorded, and nothing raises either way. 1154 holds the guard; this is the evidence for it, and it is why that row says the file cannot keep its authored number |
| **1034** | `1034_product_inventory_no_invented_stock.sql` (4 refs), `1034_drop_product_inventory_trigger.sql` (2 refs) | no | Already ruled: #1202 keeps 1034 and #1181 moves. The detector confirms the pair is real and unmerged |
| **1055** | `1055_payout_debit_on_paid.sql` (#1080, first added 12:38:39), `1055_deliveries_view_party_mask.sql` (#1174, first added 14:34:09) | no | **New: nobody had reported this one.** First claim by 1 hour 55 minutes is the payout file, so by the 1116 rule it keeps 1055 and the deliveries mask moves. Proposed 1162, never present on any ref, **recorded as a proposal and not allocated**: the mask is another lane's file |
| **1116** | `1116_admin_scope_guard.sql` (`pr/1089`, 17:28:50), `1116_refusal_compensation.sql` (`pr/1237`, 20:05:12), `1116_refusal_debt_and_reversal.sql` (`pr/828`, 20:12:34) | no | Ruled at 03:31: the scope guard keeps 1116, the refusal line becomes 1159, #1237 closes rather than merges |
| **1120** | `1120_pos_sync_payment_sum.sql` (4 refs, incl. #1216 at 18:29:28), `1120_cancel_refund_obligation.sql` (#1241 at 20:22:02) | no | The money chain moved the **first** claimant to 1156, because a guard on `sum(payments)` has to sort above the per-line rounding at 1155. **Chain position beats first claim here, and this is the one deliberate exception recorded tonight.** 1120 then belongs to the cancel-refund file alone, and that lane should confirm it needs nothing above 1120 |
| **1135** | `1135_pos_stock_expiry_and_scope.sql` (#1251's PR ref), `1135_pos_stock_availability_expiry_and_scope.sql` (branch tip) | no | Not two lanes: one file renamed in place between `ec0cef3d` and `1e7a4a19`. Reported because the tool cannot tell a rename from a collision by filename alone, and a person reading the output should |

**The rule the collisions earn, and the one exception:** **first claim wins by default, and a file whose correctness depends on where it sorts overrides it.** 1116 and 1055 are the default: the earlier claim keeps the number and the later file moves. **1120 is the exception, and it is the only one on the record tonight:** `1120_pos_sync_payment_sum.sql` was the first claimant at 18:29:28, and it still moved to 1156, because a guard on `sum(payments)` is only an exact equality once the per-line rounding at 1155 has landed, so it has to sort above 1155. A number that puts a file before something it needs is a wrong number however early the claim was.

**What it cannot see:** a number claimed in a lane's working tree before it is pushed. That is the 1160/1161 case tonight, and it is why the allocation still has to happen here first and why the file is not the last word on a number.

### One command answers "is N free", and it asks three sources

`tool/check_number_free.py`, written 2026-12-08 after 1140 read as free at 03:34 while the cancel lane had held it since 20:30 the night before. That was not a broken scan: the scan answered "does a file exist at this number", the question was "is this number mine to take", and an allocation with no file yet is invisible to the first. The tool asks all three, and prints each answer separately:

- **refs**: does a file at this number exist on any ref now (one `ls-tree` pass over every ref);
- **history**: has a file at this number ever been added or deleted on any ref (`git log --all --diff-filter=AD`);
- **ledger**: does the ledger carry an allocation row for it. (`tool/open_allocations.txt` was the second half of this test until it was deleted from master on 2026-12-07 19:48:03; it is not in the tree, so it is not consulted, and a FREE answer no longer depends on a file that does not exist.)

A number is FREE only when all three are clear. The ledger is parsed from the number column of `## The list` and `## Allocation log` only, because prose that mentions a number is not an allocation; if it parses no rows at all it exits 2 rather than answering FREE from a table it could not read. `--self-test` prints **6/6**: it refuses a ledger allocation with no file (the 1140 case), an `open_allocations.txt` entry with no ledger row, a number inside a `1131-1139` range row, and a landed file; and it passes a released number and one nobody holds. **A row whose state begins RELEASED or SUPERSEDED is printed and does not make the number taken** - reading it as taken would make every released number permanently unusable and hide the release in plain sight, which is what 1149 and 1143 would have done.

First real run, 03:35:40 EET, 2,509 refs under `refs/remotes/origin`, base `origin/master` `6aa9aad8`, 131 allocation rows read from this ledger: **1140 TAKEN** (allocated 20:30, no file, which is the whole point), **1160 and 1161 TAKEN** (they are allocated here), **1162 TAKEN** (only because the proposal above is recorded against it, which is the safe direction), **1120 and 1035 TAKEN** (files on refs). Exit 0 when every number asked for is free, 1 when any is not.

### There was already a guard, and it was written to ignore this case

`tool/check_migration_numbers.py` has been on master with a workflow of its own (`.github/workflows/migration-number-guard.yml`) and it refuses two files in one `supabase/migrations/` tree that share a number, plus a build path that stopped ordering by number. `tool/apply_migration_chain.py` refuses the same duplicate inside the set it applies.

**Both scan one tree.** A file at a landed number is not a duplicate *within* that tree, so neither fires, and the existing guard's own docstring says it will not: a migration numbered below master's high-water is "not a duplicate, it is the merge-time rule working", and a guard that fired on it "would turn every open PR numbered under master's high-water red for being correct". That reasoning is right about a PR that has simply not been renumbered yet. **It is wrong about 1035: there the number is not merely below high-water, it is already carried by a different file on master, and that is a re-claim, not the merge-time rule working.**

So the answer to "can a landed number be refused at claim time rather than at scan time" is yes, with one rule added to a guard that already runs on every PR, and no new wiring:

- **At claim time, in the existing guard:** for every number in the PR's tree, if the base branch carries a file at that number under a *different* basename, fail. That is the 1035 case exactly, a few lines inside a tool that already has a self-test harness and a workflow, and it fires before merge instead of an hour after a push. Its docstring paragraph needs one sentence carved out for the re-claim, or the next reader will read the new rule as contradicting it.
- **At push time, locally:** the same comparison in a `pre-push` hook. Cheaper for the lane, but a hook is not in every clone unless `core.hooksPath` is configured, so it is a convenience and not the guarantee.
- **At apply time, in the registry:** the applier could compare the registry's `name` column against the filename, since `212_schema_migrations_backfill.sql` inserts `(version, name, statements)` and the column therefore exists. It fires after the merge, which is the worst moment, and only where `name` is populated, which is a production read I do not have tonight.

**The honest account of what I built:** I wrote `check_duplicate_migration_numbers.py` without first checking whether a number guard already existed on master, and it did. The cross-ref tool is not a replacement and must not be read as one. It answers what no single-tree guard can ask - whether two **unmerged** branches carry the same number - and it reports the landed-number re-claim that the existing guard declines. **The right shape is one guard with both rules, not two tools that each pass while the other fails.**

### The two rules now live in the existing guard, as one patch

**2026-12-08 03:38 EET.** `tool-migration-number-guard.patch`: two files, `+392 -13`, cut in a worktree detached at master `6aa9aad8`, verified with `git apply --check` against a clean `6aa9aad8` tree and then applied there and re-tested. **Local, not pushed.** It supersedes the two standalone scripts above as a landing proposal; they stay in the ledger's directory as the scan I run, and are not proposed for the repo.

Three rules in one file, because a repository with two number checks where each is green on what the other misses is worse than one imperfect check:

| Rule | Question | Flag |
| --- | --- | --- |
| one tree | do two files in this tree claim one number | always (existing) |
| re-claim | does the base branch already carry this number under another name | `--base origin/master` |
| cross-ref | does another unmerged branch claim this number under another name | `--refs refs/remotes/origin`, scoped to the numbers this tree claims so an innocent PR is never blocked by two other branches |
| census | does any two filenames hold one number anywhere in the fleet | `--census --min-number`, on a clock, not on a PR |

The claims, each separate. **Self-test: 11 migration cases and 9 rule cases, all ok**, including the 1035 shape planted in a real temporary repository. **The 1035 case itself, run against the actual branch:** from `pr/1092`'s tree, `--base origin/master` prints `1035_member_scope_guard.sql claims number 1035, which origin/master already carries as 1035_admin_set_merchant_status.sql` and exits 1. **Control:** the same guard on master's own tree prints ok **and names the rules that ran** ("one tree; re-claim against origin/master"), so a green line cannot be read as "all rules passed" when one of them did not run. **A base that does not resolve exits 2** and refuses, rather than answering the narrower question clean. **The census over the real refs:** 2,509 refs, floor 1024, 8.2 seconds, **7 findings: the same six numbers and the 1035 re-claim**, so the folded tool reproduces the standalone scan exactly.

**The floor is required, not defaulted, and that is the lesson from running it without one.** With no floor the census found two-name numbers at 2, 3, 32, 685, 686, 803, 878, 881, 924, 926, 927, 941, 942 and 968: every one of them history from a rename or an abandoned branch below production's high-water, and the real finding buried in it. The workflow passes `--min-number 1024` and the job prints the floor it used, so a stale floor is visible in the log rather than assumed.

**The workflow change:** the PR job fetches one commit of master and runs `--base origin/master`; a scheduled job (cron 03:17 UTC plus `workflow_dispatch`) runs the census. The existing token hygiene is kept.

**Found on the way, and not part of this patch:** the guard already has `--next-free REF`, which prints master's highest number plus one from git alone. That answers "what number would the merge give me", not "is 1140 free", and the difference between those two questions is what made 1140 read free at 03:34. `check_number_free.py` answers the second one and stays out of the repo until someone asks for it.

### The guard's four review findings, and the defect the self-test caught in the fix

The first cut of the guard patch was reviewed and held on four findings, all of them in the new code. Each is fixed, and each fix is proven by reverting it and watching its self-test case go red:

| Finding | Fix | Case that goes red without it |
| --- | --- | --- |
| an unread ref was treated as an empty one, so the census could report clean while having read nothing | `numbers_on` returning None goes into an `unread` list, and both rules **exit 2 and name the refs** | "an unreadable ref refuses the cross-ref rule rather than passing"; "the census refuses when a ref cannot be read" |
| the cross-ref rule compared this tree's names **minus** the other's, so a branch carrying this name **and** a second one at the number reported nothing | compare the two sets and report whenever they differ, naming both sides | "another branch with this name plus a second at the number is reported" |
| the census re-claim reported a name held only by merged refs, a false positive that buries a real finding | require a holder that is not an ancestor of the base, as the collision loop already did | "a pre-rename name on merged refs is not a re-claim" |
| `numbers_in` and `numbers_on` disagreed about what a migration is: one immediate `.sql` files, the other recursive and extension-blind | `numbers_on` is non-recursive and `.sql`-only | "a nested .sql and a numbered .txt are not migrations" |

**And one defect in the fix itself, caught by the harness in the same run:** narrowing `ls-tree` to non-recursive made **every ref read as empty**, because `git ls-tree <ref> -- dir` prints the directory entry itself and only `dir/` lists what is inside. Two cases went red immediately; the fix is a trailing slash and a comment saying why it is load-bearing. **A guard that reports clean on every branch is exactly the failure this tool exists to catch, and without the self-test it would have shipped.**

**The mutation proof, one revert per fix:** cross-ref back to a one-sided difference makes the subset case fail; an unread ref silently skipped makes the refusal case fail (got 0, expected 2); the census without the live-holder check makes the pre-rename case fail (got 1, expected 0); `numbers_on` recursive again makes the nested case fail (got 1, expected 0). **4 of 4.**

Re-verified after the fixes: self-test 11 migration cases and every rule case ok; master's tree ok and naming the rules that ran; **the 1035 case from `pr/1092`'s tree exits 1**; the census over 2,509 refs still finds **the same 7 findings**, exit 1, 8 seconds. Patch recut at +492 -13 and verified with `git apply --check` against a clean `6aa9aad8` tree.

## The 1116 refusal that was not on master, and the three-deep merge order

**Measured 2026-12-08 04:29-04:33 EET.** `tool/check_chain_registry.py` and its upstream
`tool/derive_chain_holdout.py` both exit 0 on clean worktrees of `origin/master` at
`6aa9aad8`, at `52cda668` and at `9fae2e0d` (the last at 04:31:48, `git status
--porcelain` empty). `derive_chain_holdout.py:108` is the only code in the repository
that prints "DEPENDENCIES.txt names migrations with no file", and it refuses on the
**targets** of `requires` lines, never on the number on the left.

**No pushed tree is in the state that message describes for 1116.** Over the 2,509 refs
under `refs/remotes/origin` at the 04:29 fetch, 14 refs refuse and none is missing 1116:
`pr/1089` and `sec/1034-admin-scope-guard` refuse on **1007** (`1116 requires 1007`, line
109 of that branch's file), and the other twelve are stale bases red on numbers their
authors never touched. Exactly one commit in the whole history declares a `requires`
target of 1116 - `791b5d19` on `pr/828` - and its tree carries
`1116_refusal_debt_and_reversal.sql`, so it passes. `master`'s `DEPENDENCIES.txt`
contains no line and no comment mentioning 1116, 1007 or 1154.

**Two corrections, recorded rather than argued:**
- Master was never red on 1116. The first verdict here was measured at `6aa9aad8`, which
  had stopped being master at 03:57 (`52cda668`). The verdict was right for the tree it
  named and the tree was named too late. Every verdict from here prints the sha it
  measured on the same line.
- `#1092`'s pushed head `1741ddf4` does **not** add `1154 requires 1116`. Against its
  merge-base it changes three files and 351 lines - `1035_member_scope_guard.sql`,
  its rollback, its test - and **zero** lines in `DEPENDENCIES.txt`.

**The dependency is real, and it is 1034's.** `1035_member_scope_guard.sql` on `#1092`
calls `public._admin_scope_guard(public._member_region_id(p_user_id))` at :98, preflights
the function at :62-64 and raises "1035 preflight: public._admin_scope_guard(uuid) does
not exist. 1035 is written on top of 1034... Apply 1034 first", and states it at :48
("DEPENDS ON 1034"). 1116 **is** 1034 renumbered: its add commit is `7d337863`
"Renumber 1034 -> 1116: #1202 keeps 1034". So the edge is not too strong, and the branch
withdrew 1034's file at `1741ddf4` precisely because 1116 carries it.

**The merge order, with the reason each step is hard:**
1. **1007** (`sec/1007-ops-scope-single-root`, PR #1071). 1116 pins 1007's body by hash -
   `c_1007_md5 = 'a283d18a2f3422ea38a3a788d8dcbe36'`, `c_1007_len = 1142` - and raises
   when the installed `_ops_scope_region` is 361's body. The file refuses; it is not a
   preference.
2. **1116** (`pr/1089`). 1035 calls `_admin_scope_guard`, which only this file creates.
3. **#1092** (1035, landing as 1154), which must **add** `1154 requires 1116` rather than
   lose it. A file that calls another file's function and declares nothing is the
   1135-no-entry defect arriving by another road.

**The #1092 head, measured against the remote and not against a cache (2026-12-08 04:35 EET).** `git ls-remote origin | wc -l` = **3,099**. Verbatim, the four refs in dispute:

```
a54b45b8f75a09a565e2516241c8d931a7e880a5	refs/heads/ledger-notice-claims
e2e66eacff34be241b4435cb6bea18f6b4a1dabc	refs/heads/sec/1035-member-scope-guard
e2e66eacff34be241b4435cb6bea18f6b4a1dabc	refs/pull/1092/head
a54b45b8f75a09a565e2516241c8d931a7e880a5	refs/pull/1315/head
```

At `e2e66eac` (2026-12-08 04:26:51) the branch's change against its merge-base is four files and 577 lines: `1154_member_scope_guard.sql` +143, `DEPENDENCIES.txt` +10, the rollback +152, the test +272. **It declares the dependency**: `DEPENDENCIES.txt:167` reads `1154 requires 1116`, under a comment block at :159-166 headed "1154 needs 1116" that says 1154 replaces `_admin_member_scope`'s body with a call to `_admin_scope_guard` and that 1116 installs the guard. Running that tree's own `tool/derive_chain_holdout.py` there: `refusing: DEPENDENCIES.txt names migrations with no file in supabase/migrations: 1116`, **exit 1**. So #1092 cannot be green before 1116 lands, and the order 1007 then 1116 then #1092 is confirmed by the branch's own declaration rather than by inference.

**What went wrong in the earlier reading, and the rule it earns.** This clone's fetch refspec is `+refs/heads/master:refs/remotes/origin/master`, one ref. `git fetch origin` therefore refreshes master and nothing else, and every other `refs/remotes/origin/*` entry is an undated cache written by some earlier custom fetch. `origin/pr/1092` is not a ref GitHub serves at all - GitHub serves `refs/pull/1092/head` - so it could never be refreshed by any fetch, and its commit's author date read exactly like a fetch time. **The rule: a remote-tracking ref is not a remote.** Every sha reported from here comes from `git ls-remote` or the API, the ref count (`git ls-remote origin | wc -l`) prints next to the measurement, and any scan of `refs/remotes` states the refspec that produced those refs.

**The refusing-ref count is withdrawn and re-measured.** After fetching `+refs/heads/*:refs/remotes/origin/*` (1,346 refs, fingerprint `f37a118b`), 1,293 heads carry a `DEPENDENCIES.txt` and **8 would refuse**: `sec/1035-member-scope-guard` (missing 1116), `sec/1034-admin-scope-guard` (missing 1007), and six stale-base reds - `fix/1030-merchant-ledger-append-only` (1028), `fix/pos-return-commission-credit` (1026), `pos/999-zero-value-return` (985), `renumber/1093-select-revokes`, `renumber/1094-platform-settings-guard`, `renumber/1094-select-revokes`. The earlier "14 of 2,509" was 14 stale snapshots.

**The refusal group moves as a group: 1159, 1162, 1163 - and it has now moved on the branch, so the patch here is withdrawn as a landing proposal.** The refusal branch's remote head moved from `791b5d19` to `4d3f8561` at 04:35:12 with one commit, "1116-1118 become 1159, 1162, 1163", which is **byte-identical to this patch's result on all eleven files**, including `tool/cycle_912/build.py`. At that head `derive_chain_holdout` exits 0 and `check_migration_numbers` exits 0 (`check_chain_registry.py` does not exist on that branch; it arrives from master at merge). The patch stays in `/downloads` as the record of what the move consists of, not as something to apply. What follows is why it is a group move at all: Renumbering only the first
leaves `1162 requires 1116` and `1163 requires 1116` pointing at a number whose file is
gone - the exact refusal above - and it also stops the group being appliable in one run,
because the applier refuses a batch that is not ascending and 1159 sorts after its own
dependants. The patch moves all three files, both rollbacks and all three tests, rewrites
every edge and every in-file number (including the `RAISE EXCEPTION` texts), and fixes
`tool/cycle_912/build.py`, which names the old filenames. Verified on
`master + pr/828 + renumber` (merge tree `00cfb846`): `derive_chain_holdout` rc 0,
`check_chain_registry` rc 0, `check_migration_numbers` rc 0, `check_migration_filenames`
rc 0, `check_rollback_file` rc 0.

**The tool change, same file, rule untouched.** The refusal keeps its first clause
verbatim so a log that greps it still matches, then prints the declaring line and the
tree it measured: `DEPENDENCIES.txt:109 declares \`1116 requires 1007\`` on tree
`1741ddf4`. Proven three ways: byte-identical output on the green path, a planted tree
that shows the added lines, and the renumbered tree still deriving the same six files.
A message that names the number and not the line is how a stale base came to read like a
registry fault to two lanes tonight.

## Two checks that are wrong in both directions, and a label that can still name the wrong tree

Recorded 2026-12-08 04:49-04:50 EET, from CodeRabbit at #1315's head `df8ff220` and #1317's live head `ecc66895`, then reproduced here. **Nothing is fixed: #1315 lands first, and the four go in together after it.** A check that is wrong in both directions is worse than no check, because the third person who trips over it switches it off, so the record carries the reproduction and not only the line number.

### `check_rollback_file.py` at `df8ff220` (670 lines)

**1. False negative: a `--` inside a RAISE message hides the claim after it.** `strip_comments()` at **288-322** scans for `--` and `/* */` with no knowledge of single-quoted strings or double-quoted identifiers, so a dash pair inside a message blanks the rest of that line. `raise_messages()` at **325-335** (it calls `strip_comments` at **328**) then reads the message from the blanked copy, and the claim is gone before `ledger_claim_problems()` ever sees it. The docstring at 289-293 says the function keeps strings and every offset - it keeps the offsets and does not keep the strings.

Reproduced, two files differing only in the dash pair:

```
a_control.sql   RAISE NOTICE 'rollback: nothing to restore; no 1150 row exists, so the ledger was not read';
                -> rc 2, "refused: line 4 states a ledger fact about 1150, and its block does not read 1150 ..."
a_with_dash.sql RAISE NOTICE 'rollback: nothing to restore -- no 1150 row exists, so the ledger was not read';
                -> rc 0, no output at all
```

So a file can state a false ledger fact and pass by writing a dash inside its own message, which is the one thing this check exists to catch.

**2. False positive: a count of rows is read as a migration version.** `ROW_CLAIM` at **200** (with its comment at 198-199) matches any three or four digits followed by "row"/"rows", and `ledger_claim_problems()` at **390-446** lets such a message in at **418**, converts every match into a "named version" at **420-421**, and refuses at **426-433** when that version was not read from `supabase_migrations.schema_migrations`.

```
b_rows.sql      RAISE NOTICE 'rollback restored 1000 rows of merchant_ledger';
                -> rc 2, "refused: line 4 states a ledger fact about 1000, ..."
```

A true file is refused because it counted rows. The refusal exit code is **2**, which is the tool's own contract - refuse, do not answer clean - and is correct; it is the classification that is wrong.

**The direction of both fixes, from the message that raised them:** read SQL as SQL - strings and identifiers quoted, a comment only where a comment can start - and treat a number as a version only when the sentence is about a migration version rather than a count of rows. The second may be as small as requiring the ledger name or a version-shaped context before the number counts.

### `derive_chain_holdout.py`'s `measured_label()` at `ecc66895` (142-164)

The label added at 04:40 says it names a revision only when the revision is true of the bytes read. Two ways it still is not:

**3. Symlinks are not resolved.** `deps` and `migs` are only `os.path.abspath`, so a tracked symlink is checked and statused by its link path while the bytes come from its target. Reproduced: a work tree whose `mig/DEPENDENCIES.txt` is a symlink to `/tmp/sym/outside/DEPS.txt`, committed and clean -
`measured: /tmp/sym/repo/mig/DEPENDENCIES.txt and the .sql files in /tmp/sym/repo/mig at revision 0c5c67f` - a revision for bytes that came from outside it. Fix: `os.path.realpath` on both before the containment and status checks, and compare the realpath's containment.

**4. An ignored input reads as clean.** `git status --porcelain -- <paths>` is empty for a path that is gitignored, so an input that is in no commit earns a revision. Reproduced: `mig/DEPENDENCIES.txt` listed in `.gitignore`, committed tree -
`measured: /tmp/ign/mig/DEPENDENCIES.txt and the .sql files in /tmp/ign/mig at revision 2ba7ca3`. Fix: confirm both paths are tracked at HEAD (`git ls-files --error-unmatch`, or a HEAD tree lookup) before adding the revision, and fall back to "no revision" when either is not.

### Why this is worth a section rather than four comments

It is the same defect three times in one tool: a stale tracking ref, a label naming the working tree instead of the measured paths, and now a label naming a tree the bytes were not in. Each was a true reading of something that was not the thing being asked about. The rule that came out of the first two - **name the object the measurement came from, and print nothing you cannot tie to those bytes** - is what fixes 3 and 4, and it is why the reproduction, not the review comment, is the evidence here.

## The rollback takes the applier's lock, and the key is the applier's own

`apply_migration.py` serialises on `pg_advisory_xact_lock(hashtext('delwaqty.apply_migration'))` inside the transaction that does its registry re-check and its write. `scripts/run_rollback.sh` took no lock at all, so a rollback and a forward apply could run against one database at the same time, each believing it held the operation: the rollback reads a body, decides, and replaces it, with nothing serialising it against an applier doing the same.

**Patch `run-rollback-takes-the-applier-lock.patch`, one file, `+26 -1`, against `6aa9aad8`.** It takes **the same string in the same one-argument form**, as the first statement inside the same transaction, before the file's own read, because the read is the decision. `apply_migration.py` is not touched.

**Why that key and not a better-named one, which someone will ask:**
- a **new key for the rollback** excludes only itself, so the defect would look closed and be untouched;
- the **two-int form** (`pg_advisory_xact_lock(int, int)`) lives in a different space entirely and would exclude nothing;
- a **rename** cannot happen one tool at a time: an applier already running holds the old key, and a rollback holding only the new one would not wait for it. A rename has to be taken by both tools in one change, old key then new.

**It adds a participant to the family the advisory-lock todo measured** (the one-argument form shares the bigint space with fifteen functions) and adds no new collision class, because it is the same string in the same space. Moving the rollback out of that space today would close the family question and reopen the exclusion one.

**No `lock_timeout`, deliberately:** this script's failure path says "the outcome is unknown", which would be a lie for a lock that was never taken - nothing ran, nothing committed, and the operator would be told to distrust a clean database. Waiting is correct for a rollback queued behind an apply, and the script prints a line before it waits.

**Proven, with a fake `psql` recording argv:** `-c` precedes `-f`; the `-c` value is exactly `SELECT pg_advisory_xact_lock(hashtext('delwaqty.apply_migration'));`; `-f` receives the resolved path, not the string that named it. Controls on the patched file: an output containing an `ERROR` line still exits 1 with the unknown-outcome message, and a path outside `supabase/rollback` is still refused with exit 2 before connecting.

**Proven on a real server, 2026-12-08 04:18, PostgreSQL 16.2:** a holder holding the key for 8 seconds, a runner starting 0.5 s in. **Patched: 7.53 s. Unpatched with only that one `-c` removed: 0.09 s. Both exit 0, both applying the same harmless rollback.** And not by the clock alone: while the patched runner was inside its transaction the lane read `pg_locks` and found `advisory | granted=false | classid 4294967295 | objid 3211626589`, and `hashtext('delwaqty.apply_migration')` is `-1083340707`, which splits into exactly those halves. **So the blocked session is blocked on that key and nothing adjacent.**

**And the statement is the applier's own, byte for byte:** `apply_migration.py:896` carries `SELECT pg_advisory_xact_lock(hashtext('delwaqty.apply_migration'));`, my patch passes the same 67 characters, both md5 `4a771dad97ed8cf62f389b8f01d97725`. That is what makes the measurement the contention that matters - a rollback runner excluding the migration applier - rather than two copies of the runner excluding each other.

**Which evidence covers which, because the lane applied the change from my description rather than from the patch:** the server run covers **exclusion**; the fake-`psql` run covers **argv order, the exact string and the resolved path**; the byte comparison covers **that the string measured is the string shipped**. No one of them covers the others.

**Two rollback files carry no guarded `INSERT` into the rollback record at `6aa9aad8`:** `892_service_reviews_public_grants_rollback.sql` and `984_cashier_returns_gap_restore_rollback.sql`. Harmless today; they become the first two refusals the day the ledger guard lands with `--require-record`, which is a decision to make knowing which files it refuses.

## A tree scan is a proxy for the applied text, not the text

Measured on 2026-12-08 by the security lane: on both production and staging, **six of 25 live function bodies differ from the tree's last static text, with identical md5s on both servers for five of them.** The one that was diffed, `cancel_order`, differs by a `/* 652 */` marker, because a later migration rewrote that call **at apply time**.

So a body's last static definition in the tree is **not** what a server runs wherever a later file rewrites the body on the way in. This bounds every pin proof made from the tree alone, including mine: a pin taken from a tree file proves what the tree would install, not what an applied database contains, and the two part company exactly where the 34 body writers operate. The applied body is answered by replaying the defining files in order or by reading the server, never by the last file that mentions the name.

## The schema copy in hand carries no registry

`delwaqty_prod_20261207T020003Z.tar.gz` unpacks to 13 dump parts dated 2026-12-07 04:15, and **not one of them contains a `supabase_migrations` table**; the sibling `prod_20261207T020003Z.dump` is **0 bytes**, dated 04:00:56. So the artefact meant to carry the registry cannot answer a registry question, and any restore step that assumed it did is assuming something false. Registry questions are answered by a read of the server, which is the 09:00 session.

**How it runs:** no writes, no network, 18 seconds over 2,562 refs, exit 1 on any finding. Scheduled hourly against the fetched refs from 2026-12-08 04:36 EET, reading a copy at `check_duplicate_migration_numbers.py` in the ledger's own directory until the patch lands. A scheduled run reports **only a finding it has not reported before**, so a number that stays in conflict does not become hourly noise, and a conflict that is resolved is recorded as resolved rather than silently disappearing.

## The population of files that change a function body is not the population that emits one

Measured on master at `6aa9aad8`, by method stated so the numbers can be re-derived:

| measure | count | how |
| --- | --- | --- |
| migration files that read a function body | **91** | contain `pg_get_functiondef` |
| of those, files that also call `replace(` | **40** | same files, `replace(` anywhere |
| of those, files that `replace()` a **body variable** | **34** | `replace(v_src/v_def/v_new/v_old/v_body/...)` |

So **34 files on master edit a function body without necessarily emitting one**, which is why a search for `CREATE OR REPLACE FUNCTION` cannot produce the
population. The functions they touch, as the greps surface them, include `create_order`, `admin_mark_payout_paid`, `admin_reverse_payout`,
`_record_order_settlement`, `_record_delivery_earnings`, `_749_settle_obligation`'s file, `cashier_apply_moh_prices`, `_admin_write_scope`,
`merchant_set_settlement_model`, `driver_confirm_settlement`, `_offer_exec_approve`, `_normalize_egypt_phone`, `admin_update_delivery_status` and the
`_is_owner_uid` / `_is_country_admin_uid` family. **That list is not exact**: the greps also surface table names and parameters, so an exact per-file inventory
needs one read each, and that is the follow-up rather than something this table can claim.

1134 on #1251 is the same class and is not in the 34, because it is unlanded.

### 1151 as it exists on #1069 (checked 03:33)

- pre-image pin `96bd192dcf027a7e07e33eb1ffd9032c` / 39,744 at :81 - 1115's body, which is the right base;
- all six refusal codes present: `NON_FINITE_QTY` :414, `NON_POSITIVE_QTY` :428, `MISSING_CLIENT_PRICE` :470, `NEGATIVE_CLIENT_PRICE` :474,
  `NON_FINITE_PRICE` :496, `CATALOG_PRICE_UNUSABLE` :499, plus the advisory lock at :337;
- a post-check at :941 asserting `pg_advisory_xact_lock` is in the installed body;
- installs `9a98dc5f06a774388846af87aefacc60` / 46,720.

So the question the parent asked - does 1151 carry 1080's guards - is answered by the file: yes, and it pins 1115 as its base to prove it.

## Every file that re-emits `cashier_sync_push`, and the base each one is cut from

Seventeen files on master define the function: 340, 343, 346, 351, 353, 361, 365, 378, 400, 419, 420, 596, 615, 631, 837, 881, 1115. Of those, 881 installs
`9eefe3f5d4983c5801d31aaa22a4a7f1` / 32,534 and 1115 installs `96bd192dcf027a7e07e33eb1ffd9032c` / 39,744 - 1115 is the current body on master, and it is
881 plus the shift resolution (`client_op_id` on `pos_shifts`, 17 references).

The unlanded ones, with the base each is actually cut from - the column that decides the order, not the number:

| file | authored | state | base it is cut from (verified from the file) | installs |
| --- | --- | --- | --- | --- |
| `1080_pos_sync_refuses_non_positive_lines.sql` | 1080 -> **1151** | unlanded, `pos/837-non-positive-lines` @ `adaa88fe` | 881, `9eefe3f5`/32534, pinned at line 63 | `45276ed6`/39,509 |
| `1142_cashier_weight_stock_grams.sql` | 1142 -> **1152** | unlanded, #1271 @ `47f71883` | **cannot be shown to be cut from anything.** No pre-image pin on this function and none of the six guard codes, so it is not derived from 1080; its base is a guardless body, 881's as far as the file can show. **The most dangerous row here:** 42,797 characters installed with nothing asserting what they replaced can silently delete whatever landed before it and never say so | `e8236cf1`/42,797 |
| `1120_pos_sync_payment_sum.sql` | 1120 -> **1156** | unlanded, #1216 @ `c54cb6f7` | 1115, `96bd192d`/39744 | `fa844efa`/44,315 |
| `1129_cashier_sync_debt_instrument.sql` | 1129 -> free above the stack | unlanded, #1244 @ `e12d348f` | 1115, `96bd192d`/39744 | `fb8d4902`/41,392 |
| (no file) | 1149 -> **1153** | no file exists anywhere | unknown | unknown |

**1080 and 1142 are siblings off 881's body; 1120 and 1129 are siblings off 1115's.** Nothing is a chain yet. Landing any two of them in either order silently
drops the other's change, which is what happened when 1080 and 1142 were both in flight.

The order that keeps every change, each file cut from the one before it and pinning it:

    881 (master) -> 1115 (master) -> 1151 (guards) -> 1152 (grams) -> 1155 (rounding) -> 1156 (payment sum) -> next free (debt instrument)

**1151 carries 1080's guards only if it is built as 1115's body plus 1080's diff.** A 1151 that copies 1115's body installs a body without them, and nothing
would go red, because no file above it asserts them. So 1151 needs three things: pre-image pin `96bd192d`/39744, a post-image pin of its own body, and six
content assertions - one per refusal code - so a body that loses a guard cannot pass. The codes, from 1080's file: `NON_FINITE_QTY` (:344), `NON_POSITIVE_QTY`
(:358, condition at :357 `IF v_qty IS NULL OR v_qty <= 0`), `MISSING_CLIENT_PRICE` (:400), `NEGATIVE_CLIENT_PRICE` (:404), `NON_FINITE_PRICE` (:426),
`CATALOG_PRICE_UNUSABLE` (:429), plus the advisory lock at :267 and the replay short-circuit before the line loop.

**And 1153 is probably redundant.** 1115 already resolves the shift through `pos_shifts.client_op_id`, so a 1151 cut from 1115's body inherits it. 1149 was
needed when the plan had 1080 landing at 1080, below 1115, with 1149 above it re-applying the shift resolution. Once 1080 becomes 1151 on 1115's body, that
job is already done. There is no file to check, so this stands as: the lane holding 1149 has to show what it adds beyond 1115's body, and if the answer is
nothing, 1153 is released and the chain is one file shorter.


### The 34, ordered by risk

An automated pass named the target function in 20 of the 34. **Eight name a function that prices, settles or moves money:**

| file | money function it edits |
| --- | --- |
| `1023_admin_payout_caps.sql` | `admin_review_payout` |
| `569_merchant_settlement_model_per_merchant.sql` | `merchant_set_settlement_model` |
| `570_driver_confirm_settlement_lockout.sql` | `admin_create_settlement_code`, `driver_confirm_settlement` |
| `607_commission_residuals.sql` | `get_commission_rate` |
| `610_admin_sweep_leftovers.sql` | `_wallet_credit`, `admin_lookup_wallet_holder` |
| `706_merchant_captain_chat.sql` | `delivery_price_accept`, `delivery_price_propose` |
| `708_cash_settlement_after_collection.sql` | `_record_delivery_earnings`, `_record_order_settlement` |
| `749_settlement_fix.sql` | `_direct_commission_post`, `_mwallet_limits`, `_record_delivery_earnings`, `_record_order_settlement`, the `_749_*` family |

**Six more are money by purpose but did not name their target to a grep** - they address the body by OID or through a variable - so they belong in the risk group on
the file's own subject rather than on an extraction: `1022_admin_payout_owner_only`, `566_create_order_key_required`, `567_submit_order_payment_dup_replay`,
`589_cashier_money_owner_only_and_rides_admin_select`, `623_wallet_order_payment`, `687_money_approvals_delegated`. **That makes the money-risk set 14 of 34**,
and those 14 are where a stale pin costs a deploy rather than an hour.

The other 20 edit permission, region, audit and dispatch helpers: `_admin_exec_*`, `_is_owner_uid`, `_is_country_admin_uid`, `_admin_write_scope`,
`_ops_scope_region`, `_region_in_scope`, `_valid_permission`, `_delegable_permission`, `write_audit`, `_notifications_localize_ar`, `_ride_region`,
`_approval_apply`, `_exec_requires_grant`, `create_order`, `admin_set_default_delivery_radius`, `_cashier_order_dispatch_core`, `decide_id_verification` and the
`set_verif*` family.

**What this inventory is not:** an exact per-file list. Fourteen of the 34 have no extractable name, and some named rows list the file's subject rather than every
function it patches. The exact inventory is one read per file, and it is the next piece of work rather than something this table can claim.

### 1134 has never been applied anywhere

**#1251's Test job is CANCELLED, not pending**, so the 1131-1139 series has never run on any database. The re-cut of 1151 will therefore be cut from a body that
has been reasoned about but never executed. The acceptance for the re-cut is a fresh chain run - 1115, then 1134, then the re-cut 1151 - showing the final body
carries **both** 1134's `set_config('pos.stock_kind', ...)` in the sale, void and restore paths **and** all six guards with the advisory lock. Until that run
exists, the re-cut carries no proof, only a plan.

## What production's registry can and cannot tell us, and the 790/791 case

On 2026-12-08 the security lane found that production and staging both run `review_driver_application` with 394's body (`3c0ee30459aebc0b1ec63063c3c16c85`, 2,636 characters), which does not call `_storage_doc_admin_scope`, and that production's highest version in the 780-809 band is 789 with no row for 790 or 791.

**The correction, because a wrong attribution sends the next person to the wrong file:** `_storage_doc_admin_scope` is defined in **405** (`405_storage_region_scope_hardening.sql:54`), not in 790. 790 is captain onboarding and trust and 791 is captain expiry and holds; **both re-emit `review_driver_application`, and both call that function.** So the conclusion stands - production running 394's body without the call proves 790 and 791 did not apply - but the identifier is evidence of the **re-emission**, not of the migration it was named after.

**The shape of "absent from production", which has to be split before it is counted.** Master carries 438 numbered files, 435 of them below 1024, highest 1115. In 1..1023 there are **81 runs of numbers with no file in the tree at all**, the longest being 1-214, 235-300, 758-787, 804-829, 727-743 and 986-998. So a registry row set compared against the tree yields two populations: files that exist in the tree and have no row (**a deployment gap**), and numbers that have no file in the tree at all (**history, or the archived `001`-`211` stems the 295 non-numeric rows cover**). Comparing without splitting them over-counts the first by the second - the 211-versus-295 shape again.

**The query, for the 09:00 read, counts and names only:** `SELECT version, name FROM supabase_migrations.schema_migrations WHERE version ~ '^[0-9]+$' ORDER BY version::bigint`, then locally: tree numbers below 1024 minus that set, split into the two populations; whether 790 and 791 are isolated or the edge of a run; and for each absent file whether a **different** version's row carries the same `name`, which is "applied under another number" and a different problem from "never deployed".

## `now()` is transaction time, and the stock series stamps it into `updated_at`

The stock series writes `updated_at = now()` on every stock write. `now()` is **transaction time**, not statement time, so every row written inside one transaction carries the same instant. Any test or any pull that compares a timestamp against a row it wrote inside that same transaction is comparing a value to itself: the comparison cannot fail, and it cannot pass for the reason it claims. It has already cost two tests on #1251 tonight, and one of them had to move to a non-stock column to escape it (903 stops comparing `updated_at` inside one transaction; 898's deliberate-timestamp case uses a column the series does not stamp).

This is a named class, not a note on one file: **the next person to write a timing test against these tables will hit it and will read it as their own bug.** 1131's header carries it, and the two tests that broke are named here so the next reader finds the cause before the symptom.

## What was found tonight and who owns it

A pattern worth one paragraph, because it is not about any single finding: these turn up because reading migrations is the job, and until tonight nothing in the
team owned what that reading produced. Each one landed in a todo with no lane attached. That is a gap in the team's shape, not in the reading.

Triage as given to the parent, so the next reader does not re-triage from scratch:

| finding | verdict | why, or what it costs |
| --- | --- | --- |
| a settle debits the merchant and nothing credits the customer | not mine | the returns lane holds the writer map and the money chain owns the credit. My only piece would be a postcheck that a refunded order implies a credit row, which waits for their design |
| `drivers.user_id` nullable here, NOT NULL in production | fix | one constraint wide. Needs a NULL-row census (a production read, so 09:00), a `SET NOT NULL` with a guard, then 1097's postcheck can assert instead of notice. Half a day, and it waits on #1157 |
| guards written as text a deparser never prints | fix the survey, defer the instance | the survey (how many "already applied" guards have never been seen to fire) is static, 2-3 hours, no database. 788 is applied, so its fix cannot be an edit to 788 - it is a new migration or a ledger note |
| the migration doc's high-water | fixed | two patches, `:103` and `:43` |
| `cron_mutations` has no actor column | not mine | the scheduler's schema, not the product database. If it is built the number comes from me, which is trivial |
| `products` carries a policy its role cannot use | defer | grants nothing today and production matches the repo, so no live harm. A static audit of which SECURITY DEFINER functions read `products` and what they filter is about two hours; drop-or-revisit is the security reviewer's call |
| `000_baseline.sql` does three statements outside its transaction | fixed | the docstring now says a file carrying a transaction is not a file whose whole body is inside it, with the baseline as the case. 7 insertions, `tool/apply_migration_chain.py`, parses |
| a view rebuild re-grants what 966 revoked | fix, not tonight | no live exposure while 966 is last and applied; the risk is the next rebuild. Needs a guard migration plus a test that rebuilds and then asserts, half a day, and the number is mine to give |

## What the numbers actually order

Production's registry, read directly from `supabase_migrations.schema_migrations` at 03:06:34 EET on 2026-12-08: **585 rows, of which 290 are numeric.**
`max(version::bigint)` over the numeric ones is 1023, and the top five are 1023, 1022, 1014, 1001, 1000. The other **295 rows carry a file stem where the
number belongs** - `001_initial_schema` rather than `001` - so there is nothing for the applier to order them by. They are applied, they are in the
registry, and the high-water says nothing about them.

So the sentence "a number at or below the high-water is refused" orders **290 of 585 rows**, and a reader who takes 1023 to mean "everything below 1023 is
applied" is wrong about the other 295 without any way to see it from the number.

**This is the honest shape of the production-versus-master gap.** It is not "92 migrations behind". It is 92 among the numeric versions, 1115 against 1023,
**plus an unknown over 295 rows that nobody can order.** Every ordering argument made tonight - 1151 above 1115, 1152 above 1151, 1153 above 1152, and the
1149 catch that came out of it - rests on the assumption that a number orders a migration. That assumption holds for 290 of 585 rows of the production
registry, and it holds for every file on master, because master's files are all numbered. The gap is where the two disagree.

### The 295 non-numeric rows are not one population

`supabase/migrations_archive/212_schema_migrations_backfill.sql` is the file the doc credits with the backfill. Read at `0e109f7f8` - the last commit that carries the directory - it contains **exactly 211 tuples**, 211
distinct versions, running `001_initial_schema` to `211_storage_leftovers_and_ride_pricing`, each `version` the full file stem and each `statements` NULL,
with `ON CONFLICT (version) DO NOTHING` at the end. It is an archived one-time repair: production's registry was empty while 211 migrations had been applied
by hand.

The registry holds **295** non-numeric rows. 295 - 211 = **84 rows that file does not explain**, and I could not find another file in the repo that writes
them: of the 215 files in `supabase/migrations_archive` at that same commit `0e109f7f8`, 212 is the only one that writes that table; the only other mention is a comment in
`155_restore_campaign_region_admin_rpcs.sql` noting that the registry was empty. So the doc's sentence "the 295 rows backfilled by 212" over-attributes by 84. Reported, not fixed: the doc line is not mine to change and
the figure may have a source outside the repo.

### What the 295 actually are, which is smaller than it sounds

None of the 211 stems corresponds to a file under `supabase/migrations` on master. So the pre-212 history is not part of the live chain at all: those rows
record files the repository has since replaced, not migrations the chain is waiting for. The overlap between the 295 and master's 439 files is exactly the
numeric rows.

Which changes the character of the unknown. It is not "production may be missing 295 migrations". It is "295 rows record a history the repo has replaced,
and 84 of them cannot be accounted for". The second sentence is still a problem, but it is a much smaller one, and it is the version to write down before
someone reads 295 and concludes production is a third of a repo behind.

Two consequences. The 211 we can name sort like zero-padded sequence numbers (`001`, `002`), not like dates, so a parser that accepted a leading number could
order them and the applier simply does not try. The 84 we cannot name are the open question, and if any of them are date-shaped the answer to "permanent
unknown or fixable" changes. And none of the 211 stems corresponds to a file under `supabase/migrations` on master, so the pre-212 history is not in the live
chain at all.

Where 877 came from, recorded because it is the same defect twice: the number in the doc and in the opening brief to the restore lane was inherited and
repeated without measuring. The lane had already corrected it twice and the brief put it back. A figure that arrives in a brief is not a read, whichever
lane it came from.

## The scan is the reservation step

Nothing in this repo allocates a migration number. The applier reads the number off the filename and refuses an empty, a non-ascending or a duplicate
one, which means a duplicate is discovered at merge, by whoever merges, after both lanes have built and tested against their own choice. That is the
1034 shape exactly: free on master, contested across six refs, invisible until two pull requests meet.

So the step that actually reserves a number is the cross-reference scan: every ref, every branch, filenames under `supabase/migrations`, run immediately
before the number is handed out, with its fingerprint, its ref count and the newest commit reported next to the number. That is our practice, not the
repo's convention. **There is no written rule to go looking for.** If a later reader concludes the scan is optional because no document requires it,
this paragraph is the thing they missed.

Two limits worth stating once. The scan sees pushed refs and cannot see a branch that exists only in someone's working tree, or a number that lives in a
brief and has not reached a filename yet. And it is a point-in-time read: fetching moves the refs, so a number handed out after a fetch needs a fresh
scan and a fresh fingerprint. Both limits are why a number is only claimed when it appears in this ledger's reserved rows **and** in the lane's file, and
why a brief must quote a number that came out of the latest scan rather than one recalled from an earlier message.

**Why there is no reservation file in the repo, and what would change that.** A plain text list of claimed numbers that a lane appends to in the
same commit would catch one of three shapes: two lanes holding files at the same number, which the scan already catches late and expensively. It cannot
catch a number that lives in a brief and has not reached a filename, which is what 1153 was, and it cannot catch a branch that exists only in someone's
working tree. It would also give every lane a merge conflict in one shared file, which is its own collision class. **Re-open this on evidence, not on
taste: if the scan starts finding collisions that are already present in two pushed branches, the register and the refs have drifted apart and a repo
file earns its keep.**

**The rule that follows for whoever is routing work:** no number goes into a lane's brief unless it came out of the keeper's latest scan. If a lane needs
a number and there is no answer yet, it takes the top free number above the highest one already allocated and says so, rather than inventing one below
something else.

## The number a migration was authored with, next to the number it landed with

From v28, every row that has moved carries both. A reader who saw 1080 in a review thread has to be able to find it after it is 1151, and a
row that only carries the new number loses them.

| authored as | lands as | why it moved | what it is |
| --- | --- | --- | --- |
| 1080 | **1151** | 1115 re-emits `cashier_sync_push` and pre-image-pins 881's body, so a file that re-emits the same body below it makes the chain red on a fresh replay | the five guards |
| 1142 | **1152** | must apply after the guards, which are no longer below it | the weight/grams change |
| 1149 | **1153** | 1149 sorts below 1151 and 1152, so its body would be replaced by both | the sync-push shift resolution |
| 1145 | 1145 | unchanged | the refusal base; 1146 must sort above it |
| 1120 | **1156** | the equality it enforces is only exact once the per-line rounding lands, so it must apply after 1155 | the payment-sum guard, PR #1216 |
| - | **1155** | new allocation, no authored number | the cashier rounding fix |
| 1129 | **1157** | cut from 1115's body, so it sorts below the whole chain and would be replaced by it | the offline debt instrument, PR #1244 |

**The order the bodies must apply in, which is the only thing the numbers have to encode:** 1115 (landed) → 1151 (guards) → 1152 (weight/grams)
→ 1153 (shift resolution). Three files re-emit one body; each one is cut from the previous one's text and pins it, and the last one wins.

**The rule that came out of #1069, recorded where the numbering convention lives:** a migration that re-emits a function must search forward
for later migrations that pin that function's body, and update those pins in the same PR. The pin and the re-emission are one change, because
neither file can see the other: the re-emitter does not know a later pin exists, and the pin does not know a lower file has been re-cut.

## Renumbering: what is a rule, what is a habit

Asked on 2026-12-08 at 03:01 and answered from the appliers and the history rather than from a PR body.

- **The number comes from the filename, at apply time.** `tool/apply_migration_chain.py` walks `supabase/migrations` and orders "the number,
  then the name, never the filename", refusing an empty chain, one that is not ascending by number, and two files claiming one number.
  `tool/apply_migration.py` writes the registry row with `version` = that number. There is no manifest and the registry is not the source of
  the list: it supplies the high-water and the already-applied check, and nothing else.
- **The documented rule is about the high-water, not about merge order.** `docs/migration-deployment.md`, "What it refuses": a number at or
  below the recorded high-water is refused, and "a repair for a skipped number is a new migration at the top, the way 910 is a renumbered
  752". That example is real: `752_704_repair_align_prod.sql` → `910_704_repair_align_prod.sql` in commit `a1b80d0b`.
- **No document states "renumber to master's high-water plus one at merge".** The nearest written thing is a standing note in
  `docs/REVIEW_GUARD_LOG.md` that "the second to merge renumbers its ADR at merge time" - about ADR numbers, not migrations, and a note
  rather than a gate.
- **What the history shows is renumbering in two situations, both of them a refusal that would otherwise happen:** a number at or below
  production's high-water (912→1116, 970→1117, 977→1119, 977→1121, 978→1120, 978→1125, 979→1123, all on 2026-12-07 between 20:12 and
  **Note on that first pair: no file ever carried 912.** "912" is PR #828's name for the work - its branch is
  `w912-refusal-debt-and-reversal` - and the number never had a file behind it. Read 912 to 1116 as "the work that was
  going to be 912 became 1116", and the file that creates `delivery_incidents.refusal_reason_code` is 1159.
  20:23, each commit message naming production's 1023), and a number another ref already claims (1123→1128 "off 1123, which the keeper's
  table assigns elsewhere"; 1120→1127 "which three other refs already claim"; 1034→1116 "#1202 keeps 1034"). 87 rename events exist in the
  history of `supabase/migrations`.
- **So a number in this ledger is a queued intent until the file is on master, and a fact afterwards.** Once landed, a file's number is the
  number the applier will read, and it does not move again - the 40-hole analysis reads `origin/master`, so it compares landed numbers to the
  registry and is not affected by branch files moving. What moves is the unlanded set.
- **The ledger carries the provenance in prose, not as a mapping.** Rows record "renumbered from N" where it is known (1146 from 1116,
  1143 from 1035, 1135's stem change), and the allocation log records it per event. There is no structured queued→landed column, and this
  line is the honest statement of that rather than a claim that the mapping exists.

## What production and master actually carry

These are the numbers that get quoted, so they are written here with the query and the commit, and corrected where an earlier note had them
wrong.

- **Production's migration registry numeric high-water is 1023, not 877.** Measured on production at 2026-12-08 00:27: the versions at or
  above 1000 are 1000, 1001, 1014, 1022 and 1023. **877 is staging's top.** An earlier note attached 877 to production and it was corrected
  tonight by the security reviewer.
- **Master's top migration number is 1115, not 1142.** At `origin/master` `924c8b93` (439 migration files), the files numbered above 1023
  are exactly three: `1035_member_scope_guard.sql`, `1057_merchant_receipts.sql` and `1115_cashier_sync_push_shift_resolution.sql`.
  1141 and 1142 exist as files on #1269 and #1271 and are **not on master**.
- **So "production is roughly 120 migrations behind" is not supportable from master.** The difference between 1142 and 1023 is a subtraction
  over numbers, not a count of files: on master there are **3** migration files above production's high-water. Whether the below-1023 set is
  fully applied is a different question, and it is the one the 40-hole split asks at 09:00 - if those files are genuinely absent, the
  backlog is far larger than three and it is not a number that can be read off the top of a range.
- Staging's top is 877 with 263 registry rows as last measured; the 1023 figure is production's. The two are not interchangeable and the
  mistake of using one for the other is what this bullet exists to prevent.

## How this list is checked
### A report of a check carries the tool, the mode, the exit code and the count

"`check_rollback_coverage` says master is red" and "`check_rollback_coverage --base-ref` says a
rollback vanished" are different sentences, and one of them was written tonight when the evidence
was the other. So every claim about a check names the invocation and its exit code, and keeps the count it printed
separate from the verdict:

- the tool and its arguments, as typed;
- the exit code;
- the line the tool printed that the claim rests on;
- the count, as its own sentence, because "206 complete, 5 deliberate, 1 open gap" is true beside
exit 0 and true beside exit 1, and whether anyone acts depends on which one it sat beside. A count
is not a verdict and a verdict is not a count.

Three failures of this in one night, all the same shape - a true observation about the wrong object,
reported as a statement about the thing everyone cares about:

1. 2,437 refs reported as the fleet, when the mirror was stale and held 1,185 refs the remote no
   longer had. The population was a different object from the one named.
2. `git for-each-ref 'refs/remotes/origin/*'` reported as 301 branch heads, when a pathspec that
   does not recurse cannot count nested branch names. 1,253 was the answer.
3. "Master is red on rollback coverage - 206 complete, 5 deliberate, 1 open gap" when the run exits
   0 and the gap is a named `'open'` entry in BASELINE. The counts were right, the word "fails" was
   mine, and the tool says the opposite in the same breath: it prints the open gap and returns 0,
   and returns 1 only for gaps it does not recognise.

The rule is cheap and it would have caught all three: a number without its invocation and exit code
is not a measurement, it is a recollection.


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

What this check cannot catch, and must not be read as having caught: a file that exists only on a
branch and will land at a number master will also reach. Comparing master's tree to the list sees
what master carries today, not what a branch is about to bring; that is the #1092 case exactly, and
catching it means listing every branch on the remote, which is a different job with a different
cost: `git ls-remote --heads origin` returned 1,251 on 2026-12-08 02:22, while this clone's mirror
holds 2,437 refs under `refs/remotes/origin` because it never prunes - so the local ref list is not
the remote's list, and a branch scan that reads the mirror reports a population that is not there. The two are complementary and neither substitutes for the other: the tree
check catches a row that is wrong now, the branch check catches a collision that is still coming. A
row that says "method written down" is not a row that says "problem closed".

The check runs in both directions, and v15 is the reason. Reading a ref tells you what a file
claims; it does not tell you that master has moved under the list. So the other half is
`git ls-tree -r --name-only origin/master supabase/migrations/`, filtered to the numbers this list
covers, compared row by row against the list: a file on master with no row, a row calling a number
FREE while master carries a file at it, and a row attributing a number to one lane while master
carries another lane's file at that number are each a correction, not a note. All three kinds were
present in v14 and all three were found this way.

Two rules about the rows themselves. A row is written from a file that exists, and an
intention is recorded as an intention - the ALLOCATIONS block in DEPENDENCIES.txt carried
"1006 renumbered from 1003" for a move that never became a file. And a collision note or a
dependency names the function, not the family it belongs to: two pairs of payout RPCs with the
same cap figures, and two functions with "payout" in the name, were each taken for a match
once in one morning.

## Revisions to this ledger

- **v17, 2026-12-08 02:27 EET.** Two allocations above 1115, both verified against every ref rather
  than against this list: 1141 for #1092's member scope guard (renumbered from 1035, with the
  fixture-string condition and the missing requires row recorded) and 1142 for the cashier lane's
  thirty-day returns window, whose file must pin the bodies as 1001 and 984 leave them. 1116 is
  recorded as contested three ways in the fleet while free on master, and the earlier allocation of
  1116 to #828 is superseded because a file beats an intention. New section: the numbers claimed in
  the fleet and not on master, with the command, the date and the five multi-claim numbers.
- **v16, 2026-12-08 02:26 EET.** Two clarifications, both from reading v15 for what it implied
  rather than what it said. LANDED was defined as "on master, applied or waiting to be applied by
  number", which flattens two different states into one word; it now says on master and nothing
  more, and the rows for 1035, 1057 and 1115 state separately that master carries them and
  production's registry does not. And the new tree-against-list check now carries its own limit in
  writing: it cannot see a branch that will land at a number master will also reach, which is the
  #1092 case, because that needs every branch on the remote listed and compared, and the local mirror is not that list.
- **v15, 2026-12-08 02:22 EET.** Three rows were wrong about the same object: what is on master.
  1035 was recorded as the security lane's `1035_member_scope_guard.sql`, but master's 1035 is
  `1035_admin_set_merchant_status.sql` (blob `87d79935`, `2c9c6131`), so the member scope guard
  cannot land at that number and PR #1092 needs a fresh one above 1115. 1057 sat inside a FREE
  range while `1057_merchant_receipts.sql` (blob `17f2070a`, `8f623ca8`) has been on master since
  2026-12-07. 1115 had no row at all although `1115_cashier_sync_push_shift_resolution.sql` (blob
  `f2daed94`, `4faac6e8`) is on master too. All three were found by listing master's own tree
  instead of reading this file back to itself, which is now the check written down below.
- **v14, 2026-12-07 20:30 EET.** #983 carries nine migrations, not three: 967, 981,
  982, 983, 986, 989, 1053, 1054 and 1056. All nine are below master's high-water 1115,
  so the series renumbers as a unit to 1131-1139 in its own internal order, and the
  cancel lane's goods return moves from 1134 to 1140 so that it sorts above the file
  creating the function its A0 needs. A scan of every origin ref for 1135-1200 found no
  file, so the range is clean rather than stolen. Recorded as a rule, not a note: a
  migration series inherits the ordering constraint of every file in it, and a number
  allocated to one file of a nine-file series is an allocation to none of them. When the
  series is the unit, ask for the series.
- **v13, 2026-12-07 20:29 EET.** v12 said 1120 was "carried by two different bodies"
  and that a second claimant needed a number. That was wrong, and the number was not
  assigned. `origin/pr/1216`'s tip is `84bdceb6`, "Merge branch 'master' into
  cashier/1120-payment-sum", and `origin/mutation/1120-weight-cases`'s tip `4ad15c17`
  has `84bdceb6` as its parent and the subject "MUTATION (do not merge): the weight
  cases run against the unfixed guard". So `pr/1216` is a stale tip of the cashier's own
  branch, and the mutation branch is a deliberate negative run stacked on it, not a
  migration. The two blobs are two revisions of one file: `d014593c` at `84bdceb6`,
  `0cf6204a` at the cashier tip `820465ca`, which does not contain `pr/1216`. 1120 stays
  with the cashier lane and **1135 is free**.
- **v12, 2026-12-07 20:28 EET.** 1131-1133 allocated to #982's stock series (967,
  981, 982) and 1119 freed to 1134, because the applier sorts by number and 1119's A0
  refuses unless `pos_stock_apply` exists. A filename scan of all 2,437 origin refs for
  1116-1134 found one real collision and one false one. The real one: 1116 has three
  files across refs of which only w912's is the live claim. The false one, corrected in
  v13: 1120 looked like two bodies and is one migration at two revisions. 1123 is on origin
  at `39f0e36b`, content-identical to the keeper's local cut.
- **v11, 2026-12-07 20:25 EET.** v10's closing section said "Production's registry mark is
  877, so nothing at 1002 and above is dead there yet." That was wrong. Measured on
  `bttnlkmwhorjamzemwda` at 20:10 EET the same day, the ledger's highest row at or above 1000
  is 1023 and the schema agrees. The sentence is corrected in place above, not footnoted:
  a ledger that keeps a wrong number beside the right one teaches a reader to trust whichever
  they read first. Also in v11: 1116-1130 allocated, 1124 allocated twice in twenty minutes
  with the first allocation kept and marked SUPERSEDED, the 906 successor moved to 1126, and
  the cashier lane's debt instrument moved from 1124 to 1129.

- v18, 2026-12-08 02:29 EET: 1141 and 1142 reassigned to the files that carry them
  (`1141_cashier_pharmacy_merchant_type.sql` on #1269, `1142_cashier_weight_stock_grams.sql` on
  #1271); the member scope guard moved to 1143 and the thirty-day returns window to 1144, both with
  no file yet. The v17 claim that a scan of 2,437 refs found no file at 1141 or 1142 was wrong; the
  reason is recorded in "A free number is a snapshot, not a reservation". A reservations rule was
  drafted for this revision and withdrawn: a reservations file would be a second source of truth
  that a lane forgets to update, it cannot see a plan in someone's head or a PR title, and a
  recorded wish reads as protection. Every claimant tonight - three on 1116, two on 1141 and 1142 -
  was visible as a file, and not one was caught by an allocation.

- v19, 2026-12-08 02:30 EET: 1145 allocated to the refusal base and 1146 to #1237, renumbered from 1116
  so it sorts after the base; both with no file yet, and 1146 carrying the `requires 1145` condition.

- v21, 2026-12-08 02:45 EET: the invocation rule widened to keep the count separate from the
  verdict, after a count and a verdict were read as one sentence by two people in one night. No

- v22, 2026-12-08 02:54 EET: 1147 reserved for the paged merchant inventory RPC, asked for by main at 02:53:33.
  Reserved before the PostgREST `max_rows` measurement that will set its page size, because the number and the page size

- v23, 2026-12-08 02:56 EET: 1148 reserved for the coupon funder freeze on orders, asked for by main at 02:55:07.
  Settled work rather than a maybe, so it is held now and the number cannot be taken by something smaller in the meantime.

- v24, 2026-12-08 02:57 EET: 1149 reserved for the cashier sync-push shift resolution, with the ordering against 1142 recorded
  in the row itself: built on 1142's body once 1142 is green, not before and not in parallel.

- v25, 2026-12-08 02:58 EET: no number changed. The `cashier_sync_push` chain recorded with computed hashes, the pin-pair
  standard, the identical-body-hash rule, the mutation-fixture record, and one wrong claim of mine corrected in the open rather

- v26, 2026-12-08 02:59 EET: 1150 reserved for the security reviewer's anon-grants migration, with the reason it is not 1145.
  The production/staging high-water correction is recorded with its measurement and its commit, because a number that will be quoted

- v27, 2026-12-08 03:03 EET: the 1034 row corrected to the refs that actually hold it, and a section separating the documented
  high-water rule from the undocumented merge-time habit a PR body asserted.

- v28, 2026-12-08 03:05 EET: the `cashier_sync_push` cascade reallocated - 1151 (authored 1080), 1152 (authored 1142), 1153
  (authored 1149) - with 1149 released and 1150 recorded as claimed by a file in #1284. The authored-to-landed mapping table starts here.

- v29, 2026-12-08 03:07 EET: 1154 recorded (ex-1035 member-scope guard); 1034 ruled to #1202 with #1181 moving; the scan named as the
  reservation step, with its two limits and the rule that a brief quotes a scanned number.
  should carry the query that produced it.
  than removed.
  are separate questions and a lane blocked on the number should not wait for a production read.
  number in the list changed.

## Required changes in other lanes' files

A required change to a file this ledger does not own, recorded here so it survives the message that raised it. The keeper does not edit another lane's file.

| File | Required change | Why |
| --- | --- | --- |
| `#1251`'s PR page | Review the branch tip `1e7a4a19`, not the PR ref `ec0cef3d` | The PR ref lags its own branch: 1135 is renamed in place between the two, 1136 is modified, and `DEPENDENCIES.txt` changed. Anyone reviewing #1251 from the PR page is reviewing a file set the branch no longer has, and 1134's blob is `05a4dc00` at both, so the body the re-cut needs is the one thing that did not move |
| `#1297`'s restore recipe, `RESTORE_ORDER` | **Name files, not numbers:** `1116_refusal_debt_and_reversal.sql` (or its 1159 successor) and `1150_anon_grant_tightening.sql`, not `1116,1154,1150` | The recipe names 1116, 1154 and 1150 in that order and cannot run until all three merge. 1116 now means the admin scope guard, which the recipe does not want; the refusal line is 1159; and 1154 is a number reserved for the member-scope guard that no file carries. A recipe that names numbers breaks silently the next time a number moves, and this one would break by restoring the wrong migration in the right position |

## What this list does not do

It does not move the registry mark, and it does not make a stranded number harmless.
Production's registry mark is **1023**, not 877: measured 2026-12-07 20:10 EET on
`bttnlkmwhorjamzemwda`, the ledger's highest row at or above 1000 is 1023 (rows `1000 1001
1014 1022 1023`) and the schema agrees, with 1115's function and the objects of the work formerly numbered 912 (now 1116) absent, and
970's too. Everything at 1002 and above that is not in that set is already dead there - 912 and
970 would be refused, not applied. The first pass whose top reaches 1023 kills every
unlanded number below it,
which is what `tool/check_apply_preflight.py` and `tool/open_allocations.txt` existed to
refuse. Neither is on master today - the list was deleted at 2026-12-07 19:48:03 and the tool never
merged - so nothing refuses it at the preflight, and the only check left standing is
`tool/check_migration_numbers.py` at merge.

That makes ascending order a scheduling rule, not a preference: #1046 at 1002 and the 1003
to 1013 lanes land in ascending order rather than whenever they are ready, 1034 to 1038
land before 1080, and a lane that asks to jump the queue is told the consequence and held.

## Records

- 2026-12-08 03:12 EET: `docs/migration-deployment.md:103`, third cut and final for tonight. The number is now measured rather than reported: production's
  high-water was 1023 at 03:06:34 EET on 2026-12-08, read from `supabase_migrations.schema_migrations` by the restore lane. Added on top of the date: the
  high-water is the highest *numeric* version, it orders 290 of the registry's 585 rows, and the other 295 carry a file stem so the applier cannot order
  them and "below 1023" says nothing about them. Patch: `/downloads/docs-migration-deployment-highwater.patch`, one file, 11 added and 4 removed, cut
  against `924c8b93`, longest line 79; local, not pushed. Provenance: measured by another lane and reported to me, which is why the figure now carries a
  time as well as a date.
- 2026-12-08 03:12 EET: 877's origin recorded - it came from the opening brief to the restore lane and was repeated without measuring, after that lane had
  already corrected it twice. See "What the numbers actually order".
- 2026-12-08 03:14 EET: the 212 backfill measured at 211 tuples against 295 non-numeric registry rows - 84 unaccounted. See "The 295 non-numeric rows
  are not one population". The doc's attribution of all 295 to 212 is reported to the parent, not changed.
- 2026-12-08 03:16 EET: `docs/migration-deployment.md:43` fixed as a second small patch, independent of the :103 one. It said 212 backfilled the 295
  rows; it now says 212 writes 211 of them, named and countable, and that the origin of the other 84 is not in this repository, with the check that
- 2026-12-08 03:18 EET: eight unowned findings triaged at the parent's request - see "What was found tonight and who owns it". Nothing started.
  supports it. Patch: `/downloads/docs-migration-deployment-backfill-211.patch`, one file, 10 added and 2 removed, cut against `924c8b93`, longest line 77.
- 2026-12-08 03:20 EET: `tool/apply_migration_chain.py` docstring extended, 7 insertions, one file, cut against `924c8b93`, longest line 78, module parses.
  Patch: `/downloads/tool-apply-migration-chain-docstring.patch`; local, not pushed. It adds: a file that carries its own transaction is not the same as a
  file whose whole body is inside it, `000_baseline.sql` opens its transaction at the fourth statement and the three `ALTER DEFAULT PRIVILEGES` before it
  autocommit, so "one transaction per file" is a claim about the wrapper.
- 2026-12-08 03:20 EET: the docstring's "58 of them" checked and left alone. A grep for a column-0 `BEGIN`/`START TRANSACTION`/`COMMIT`/`ROLLBACK` over
  master's `supabase/migrations` returns 58 files, the baseline among them, which agrees with the docstring and not with the todo's "60". The grep is an
- 2026-12-08 03:21 EET: 1155 allocated to the money chain on a fresh scan. 1120's pin verified against 1115's `prosrc` (39,744 characters,
  `96bd192d`), so the file is current; its number is the problem, not its body. See "`cashier_sync_push` has five re-emissions queued".
- 2026-12-08 03:21 EET: 894/896 rollback question answered from master. `894_handoff_settlement_rollback.sql` is the 18,878-byte file and it is order-aware:
  it refuses by name until 907 and 896 are reversed first, removes 894's three insertions into `confirm_handoff` by inverse replacement each guarded by a
- 2026-12-08 03:23 EET: 894/896 settled by run, not by reading. Master's 896 (14,088) then 894 (18,878) returns the catalogue byte for byte; the
  6,126 and 19,164 candidates are rejected with their reasons recorded in "A rollback that installs a whole body cannot prove it reversed what ran".
  No new migration to write for that pair.
- 2026-12-08 03:23 EET: 1156 allocated to the payment-sum guard (authored 1120, PR #1216), above 1155, cut from 1155's body. #1216 stays held.
  count of exactly once, drops the producer trigger and function, and prints `md5(prosrc)` and length before and after. `896_delivery_code_settlement_rollback.sql`
- 2026-12-08 03:25 EET: the complete re-emission list built with every unlanded file's verified base. Two corrections: master defines the function in
  **seventeen** files, not the four my earlier regex found, and 1142 is a sibling of 1080 rather than its child - it carries no pin on the function and none of
- 2026-12-08 03:27 EET: 1157 allocated to the debt instrument (authored 1129, #1244), above 1156, on the same scan as 1156. 1129's row updated from
  BLOCKED to unblocked: the re-cut on 1115's body exists at `e12d348f`. 1142's row marked as the one file that cannot be shown to be cut from anything. The
- 2026-12-08 03:29 EET: the four-state rule added above "Who allocates"; 1149 restated as RELEASED with its reason rather than FREE; 1153 marked
  ALLOCATED with the release wording ready. 980's guard checked: a DO-block precondition in its own file, run once at apply time, not callable, so it cannot affect
- 2026-12-08 03:31 EET: 1158 allocated, above 1155 and 1157, for the out-of-range money refusal. Scan `9dbc0963c242d15771b922fe827923da50d03a97b4dade7128c2b1b649cae20d`, 2562 refs, newest 2026-12-08 03:24:54 +0200 refs/remotes/origin/HEAD.
  1155 must not become a file with the placeholder still in it.
- 2026-12-08 03:33 EET: 1151 checked on #1069 (`ff3ea4a8`): pins 1115's body, carries all six codes, the advisory lock and a post-check, installs
  `9a98dc5f`/46,720. Master moved to `6aa9aad8` (the chain registry guard merged; no migration file changed). **1134 on #1251 found as a sixth body writer that
- 2026-12-08 03:36 EET: 1151 confirmed to carry no stamping (`pos.stock_kind` appears once, in a comment), and 1134 hard-pins 1115's body, so both
  orders refuse. Recommendation: 1151 re-cut from 1134's landed body. Body-writer population measured: 91 read a body, 40 call replace, **34 replace a body
- 2026-12-08 03:39 EET: the 34 inventoried by risk - 14 touch a money function, 20 touch permission/region/audit helpers, 14 have no extractable name and
  need a read each. Rule added above the population table. #1251's Test job is CANCELLED, so 1134 has never been applied anywhere and the re-cut of 1151 inherits
- 2026-12-08 03:41 EET: the 1116 collision resolved. Three files have held the number on three live branches; 1116 stays with `1116_admin_scope_guard.sql`
  (`pr/1089`, first claim 17:28:50), the refusal line moves to 1159, and `pr/1237` is recorded as a superseded draft of #828's 1118. The general question is
  answered as nothing-stops-it, with the named gap.
  no proof; its acceptance is a fresh chain run showing both deltas in one body.
  variable** - see the section above, with its method and its limit.
  patches the body by anchored replacement and cannot appear in any re-emitter search** - see the section above. 1131-1139 recorded as claimed by #1251.
  1151-1157 - and it is why 980 cannot apply above 1115.
  re-emission section now carries the seventeen master files as the population and the six guard codes with their lines.
  the guard codes. 1153 flagged as probably redundant against 1115.
  is 14,088, so the 6,126-byte candidate is neither of master's two. A shorter rollback that restores a pinned pre-image body would delete 896's and 907's
  splices into the block 894 inserted, which is the failure the 18,878 file's header exists to prevent.
  approximation of the tool's own pglast parse, which is not installed here, so the figure stands as written and the 60 is recorded as the unverified one.
  Both patches were checked with `git apply --check` against the other applied, in both orders, and neither conflicts.

## Appendix A - the statement behind R4, verbatim

Re-runnable as one statement against production's SQL editor. It returns one row: holes, all objects present, nothing present, partial, objects checked. MD5 of the text between the fences is `7b6eb9706c0bf4f825adcf9fe936a4ff`; the file as the keeper ran it carried a trailing newline and hashes `55199bc7a90bf9af67aa3987f437585e`, and the two differ by that newline and nothing else.

```sql
with expected(hole, kind, name) as (values
  ('721','function','products_fill_category_from_merchant'),
  ('721','trigger','trg_products_fill_category'),
  ('788','function','_order_recipient_phone_visible'),
  ('788','function','delivery_contact_reason'),
  ('788','table','order_recipient_phones'),
  ('790','function','_driver_admin_gate_790'),
  ('790','function','_driver_adopt_work_request_id'),
  ('790','function','_driver_doc_object_locked_790'),
  ('790','function','_driver_id_photo_review_790'),
  ('790','function','_driver_identity_on_file'),
  ('790','function','_driver_identity_verified_790'),
  ('790','function','_driver_missing_docs_ar_790'),
  ('790','function','_driver_phone_key'),
  ('790','function','_driver_wr_id_rejected_790'),
  ('790','function','admin_driver_application_view'),
  ('790','function','admin_driver_document_gaps_790'),
  ('790','function','admin_driver_duplicates_report'),
  ('790','function','admin_record_driver_background_check'),
  ('790','function','admin_review_driver_identity'),
  ('790','function','driver_approval_documents_ready'),
  ('790','function','driver_documents_bucket_790'),
  ('790','function','driver_documents_rejected_ref_790'),
  ('790','function','driver_documents_rereview_790'),
  ('790','function','driver_missing_documents_790'),
  ('790','function','drivers_duplicate_guard_790'),
  ('790','function','drivers_identity_guard_790'),
  ('790','function','enforce_driver_identity_grace'),
  ('790','function','review_driver_application'),
  ('790','function','vehicles_rereview_790'),
  ('790','table','driver_background_checks_790'),
  ('790','table','driver_identity_rejections_790'),
  ('790','trigger','driver_documents_bucket_790'),
  ('790','trigger','driver_documents_rejected_ref_790'),
  ('790','trigger','driver_documents_rereview_790'),
  ('790','trigger','drivers_duplicate_guard_790'),
  ('790','trigger','drivers_identity_guard_790'),
  ('790','trigger','vehicles_rereview_790'),
  ('790','cron','driver-identity-grace-790'),
  ('791','function','_driver_hold_offers_791'),
  ('791','function','_driver_release_offers_791'),
  ('791','function','_plate_key_791'),
  ('791','function','admin_driver_application_view'),
  ('791','function','admin_set_driver_document_expiry'),
  ('791','function','admin_shared_plates_report'),
  ('791','function','driver_complete_registration'),
  ('791','function','drivers_offers_choice_791'),
  ('791','function','drivers_offers_hold_guard_791'),
  ('791','function','drivers_phone_release_791'),
  ('791','function','enforce_driver_holds_791'),
  ('791','function','review_driver_application'),
  ('791','function','upsert_driver_document'),
  ('791','trigger','drivers_offers_hold_guard_791'),
  ('791','trigger','drivers_phone_release_791'),
  ('791','trigger','drivers_zoffers_choice_791'),
  ('791','cron','driver-holds-791'),
  ('794','function','resolve_receiver_for_account'),
  ('796','function','cashier_create_shop'),
  ('797','function','users_guard_account_fields'),
  ('797','trigger','users_guard_account_fields'),
  ('798','function','drivers_guard_sensitive_fields'),
  ('798','function','get_user_role'),
  ('798','function','service_provider_public_pricing'),
  ('803','function','_account_region_id'),
  ('803','function','_exec_requires_grant'),
  ('803','function','_has_explicit_grant'),
  ('803','function','_member_exec_delete'),
  ('803','function','_member_exec_revoke_sanction'),
  ('803','function','_member_exec_sanction'),
  ('803','function','_offer_exec_approve'),
  ('803','function','_offer_exec_publish'),
  ('803','function','add_admin_note'),
  ('803','function','admin_update_member_profile'),
  ('803','function','decide_user_verification'),
  ('803','function','get_or_create_grace'),
  ('803','function','restore_user'),
  ('803','function','start_live_share'),
  ('803','function','stop_live_share'),
  ('803','function','update_member_dob'),
  ('803','function','update_service_booking_status'),
  ('830','function','_cash_warning_sweep'),
  ('830','function','_settlement_escalation_sweep'),
  ('835','function','resolve_my_merchant'),
  ('837','function','cashier_daily_close'),
  ('837','function','cashier_sync_push'),
  ('851','function','_pay_shop_cancel_compensation'),
  ('851','function','_wallet_resolve_account'),
  ('851','function','my_day_movement'),
  ('851','function','my_wallet_summary'),
  ('854','function','_open_obligation_state'),
  ('854','function','captain_open_obligations'),
  ('854','function','merchant_list_open_obligations'),
  ('855','function','_trg_insurance_adjustments_append_only'),
  ('855','function','_trg_insurance_adjustments_no_truncate'),
  ('855','function','_trg_insurance_ceiling_owner_only'),
  ('855','function','insurance_adjust_preview'),
  ('855','function','owner_adjust_insurance_balance'),
  ('855','function','set_insurance_adjust_ceiling'),
  ('855','table','insurance_adjustments'),
  ('855','trigger','ia_append_only'),
  ('855','trigger','ia_no_truncate'),
  ('855','trigger','ps_insurance_ceiling_owner_only'),
  ('856','function','_pos_block_void_returned'),
  ('856','function','_pos_line_net'),
  ('856','function','_pos_line_value'),
  ('856','function','_pos_return_commission'),
  ('856','function','cashier_daily_close'),
  ('856','function','cashier_return_sale'),
  ('856','function','cashier_return_undo'),
  ('856','function','cashier_returns_list'),
  ('856','function','cashier_sale_returnable'),
  ('856','table','pos_return_flags'),
  ('856','table','pos_return_lines'),
  ('856','table','pos_returns'),
  ('856','trigger','pos_sales_block_void_returned'),
  ('858','function','cashier_sync_pull'),
  ('861','function','driver_block_reason'),
  ('861','function','my_block_reason'),
  ('864','table','_864_grants_audit'),
  ('865','function','_products_record_tombstone'),
  ('865','function','cashier_sync_pull'),
  ('865','table','pos_product_tombstones'),
  ('865','trigger','products_record_tombstone'),
  ('872','function','decide_id_verification'),
  ('873','function','submit_customer_id_verification'),
  ('874','function','_can_review_applications'),
  ('875','function','_admin_level_uid'),
  ('875','function','_default_admin_permissions_for'),
  ('876','function','_admin_denied'),
  ('876','function','_admin_record_readable'),
  ('876','function','_admin_role_level'),
  ('876','function','_admin_role_permissions_for'),
  ('876','function','_default_admin_permissions_for'),
  ('876','function','_level_default_permissions'),
  ('876','function','owner_assign_admin_role'),
  ('876','function','owner_deny_admin_permission'),
  ('876','function','owner_lift_admin_permission_denial'),
  ('876','function','owner_revoke_admin_role'),
  ('876','table','admin_permission_denials'),
  ('876','table','admin_role_assignments'),
  ('879','function','_obligation_reminder_sweep'),
  ('879','function','get_my_obligations'),
  ('880','table','_acl_tightening_880_prestate'),
  ('885','function','_admin_level_rank'),
  ('885','function','_assert_may_appoint'),
  ('885','function','_region_level'),
  ('887','function','_withdrawal_request_region'),
  ('887','function','admin_review_withdrawal'),
  ('892','function','_892_replay_guard'),
  ('892','table','_892_baseline'),
  ('892','table','_892_pin_before'),
  ('892','table','_892_revoked'),
  ('894','function','_cash_handoff_from_goods_obligation'),
  ('894','trigger','cash_handoff_after_goods_obligation'),
  ('896','function','_896_lock_message_ar'),
  ('896','function','captain_confirm_delivery_code'),
  ('898','function','_products_stamp_updated_at'),
  ('898','trigger','products_stamp_updated_at'),
  ('900','function','cashier_sync_pull'),
  ('903','function','cashier_sync_pull'),
  ('907','function','_direct_handoff_captain_change'),
  ('907','function','_driver_insurance_consume'),
  ('907','function','_driver_insurance_release'),
  ('907','function','_driver_insurance_reserve'),
  ('907','function','_driver_insurance_reserve_capped'),
  ('907','function','driver_file_handoff_complaint'),
  ('907','function','driver_release_insurance_for_order'),
  ('907','function','merchant_stop_remittance'),
  ('907','trigger','trg_direct_handoff_captain_change'),
  ('910','function','_910_rollback_guard'),
  ('910','function','get_my_product_units'),
  ('910','table','migration_910_marker'),
  ('910','table','product_selling_units_910_backup'),
  ('910','table','products_910_unit_columns_backup'),
  ('917','function','revoke_appointment_right')
), present as (
  select e.hole, e.kind, e.name,
         case e.kind
           when 'function' then exists (select 1 from pg_proc p where p.proname = e.name and p.pronamespace = 'public'::regnamespace)
           when 'table'    then to_regclass('public.' || e.name) is not null
           when 'trigger'  then exists (select 1 from pg_trigger where tgname = e.name)
           when 'cron'     then exists (select 1 from cron.job where jobname = e.name)
         end as here
  from expected e
), per_hole as (
  select hole, count(*) as objects, count(*) filter (where here) as present,
         count(*) filter (where not here) as absent
  from present group by hole
)
select count(*) as holes,
       count(*) filter (where absent = 0) as all_objects_present,
       count(*) filter (where present = 0) as nothing_present,
       count(*) filter (where present > 0 and absent > 0) as partial,
       sum(objects) as objects_checked
from per_hole;
```
