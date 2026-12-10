-- 1296: the revoke must take authenticated's sequence privileges away, and the restore must put
-- them back exactly. Only the claimed sequences may change.
--
-- Runs in one transaction and rolls back. It builds the census's shape in a scratch schema - all 36
-- sequences granting authenticated exactly {SELECT, UPDATE, USAGE} - plus out-of-scope sequences
-- carrying the grants the migration must not touch, applies the revoke function to that schema,
-- reads the catalogue, restores, and reads the catalogue again - so the proof is a comparison of
-- privilege sets, not a reading of the SQL.
--
-- The restore is the half that matters most: a restore that grants a privilege that was not there
-- before reopens the hole in the direction nobody looks.
--
-- Sections: 1-6 the full fixture (end state, out-of-scope untouched, pre-image, restore), 7 the
-- gap database (3 named exceptions skipped, 88 revoked), 8 a missing non-exception raises, 9 the
-- re-run rule (recorded + subset skips, not-recorded + subset raises, recorded + exact revokes),
-- 10 a partial run completed by a re-run, 11 anon grants (revoked, checked, restored), 12 a
-- client INSERT grant on a RESIDUE table raises before anything is revoked, 13 the schema-level
-- check finds a sequence outside the list.

BEGIN;

CREATE SCHEMA t1296_probe;

-- The 36 sequences, exactly as the census measured them: authenticated holds SELECT, UPDATE, USAGE.
DO $fix$
DECLARE v_seq text;
BEGIN
  FOREACH v_seq IN ARRAY ARRAY[
    'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
    'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
    'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
    'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
    'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
    'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
    'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
    'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
    'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
    'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
    'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
    'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
    'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
    'staff_admin_refusals_id_seq', 'chat_reference_seq'] LOOP
    EXECUTE format('CREATE SEQUENCE t1296_probe.%I', v_seq);
    EXECUTE format('GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_probe.%I TO authenticated', v_seq);
  END LOOP;
END
$fix$;

-- Out of scope, and the migration must not touch them: a sequence holding PUBLIC's setval hole, and
-- one holding anon's USAGE only. Their grants are the control group for "only the claimed
-- sequences changed".
CREATE SEQUENCE t1296_probe.net_http_request_queue_id_seq;
GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_probe.net_http_request_queue_id_seq TO PUBLIC;
CREATE SEQUENCE t1296_probe.realtime_subscription_id_seq;
GRANT USAGE ON SEQUENCE t1296_probe.realtime_subscription_id_seq TO anon;

DO $t$
DECLARE
  v_before   text;
  v_restored text;
  v_n        integer;
  v_skipped  integer;
  v_bad      text;
BEGIN
  -- the fixture is what the census says it is: 36 sequences granting authenticated 3 privileges
  SELECT count(*) INTO v_n FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 't1296_probe' AND c.relkind = 'S';
  IF v_n <> 38 THEN
    RAISE EXCEPTION '1296 test: the fixture was not built - 36 census sequences plus 2 out-of-scope expected, got %', v_n;
  END IF;
  SELECT string_agg(format('%s|%s', c.relname, a.privilege_type), ',' ORDER BY c.relname, a.privilege_type)
    INTO v_before
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
   WHERE n.nspname = 't1296_probe'
     AND c.relkind = 'S'
     AND pg_catalog.pg_get_userbyid(a.grantee) = 'authenticated';
  IF v_before IS NULL THEN
    RAISE EXCEPTION '1296 test: the fixture grants nothing to authenticated, so nothing is being proved';
  END IF;

  -- setval works for authenticated before the revoke: the hole, reproduced
  IF NOT pg_catalog.has_sequence_privilege('authenticated', 't1296_probe.merchant_cash_ledger_id_seq', 'UPDATE') THEN
    RAISE EXCEPTION '1296 test: the fixture does not grant UPDATE, so the failing case is not reproduced';
  END IF;

  -- revoke, then the 36 must be in their end state and the out-of-scope two untouched.
  -- All 36 exist here, so nothing is skipped: the exception list is a no-op on a complete
  -- database, and a skipped count above zero would mean the fixture is not what it claims.
  SELECT privileges_revoked, exceptions_skipped INTO v_n, v_skipped FROM public.revoke_client_sequence_privileges('t1296_probe');
  IF v_n = 0 THEN
    RAISE EXCEPTION '1296 test: the revoke reported zero on a fixture it was just given';
  END IF;
  -- Exact count, and its semantics: UPDATE and SELECT revoked on all 36 (72) plus USAGE on
  -- the 25 RESIDUE (25) is 97. Anon holds nothing on this fixture, so no anon grant is counted
  -- on top; section 11 proves the anon counting separately.
  IF v_n <> 97 THEN
    RAISE EXCEPTION '1296 test: the revoke revoked % privilege(s), expected 97 (36 x 2 UPDATE/SELECT + 25 USAGE)', v_n;
  END IF;
  IF v_skipped <> 0 THEN
    RAISE EXCEPTION '1296 test: the revoke skipped % sequence(s) on a fixture where all 36 exist', v_skipped;
  END IF;

  -- 1. no UPDATE or SELECT left for authenticated on any of the 36
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT 't1296_probe.' || x s FROM unnest(ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq']) x
  ) y
  WHERE pg_catalog.has_sequence_privilege('authenticated', s, 'UPDATE')
     OR pg_catalog.has_sequence_privilege('authenticated', s, 'SELECT');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296 test: authenticated still holds UPDATE or SELECT on %', v_bad;
  END IF;
  RAISE NOTICE '1296 test: no UPDATE or SELECT left on any of the 36';

  -- 2. no USAGE left for authenticated on the 25 RESIDUE
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT 't1296_probe.' || x s FROM unnest(ARRAY[
      'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq']) x
  ) y
  WHERE pg_catalog.has_sequence_privilege('authenticated', s, 'USAGE');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296 test: authenticated still holds USAGE on a RESIDUE sequence: %', v_bad;
  END IF;
  RAISE NOTICE '1296 test: no USAGE left on the 25 RESIDUE';

  -- 3. USAGE retained for authenticated on the 10 KEEP_USAGE and on chat_reference_seq
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT 't1296_probe.' || x s FROM unnest(ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'chat_reference_seq']) x
  ) y
  WHERE NOT pg_catalog.has_sequence_privilege('authenticated', s, 'USAGE');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296 test: authenticated lost USAGE on a sequence that must keep it: %', v_bad;
  END IF;
  RAISE NOTICE '1296 test: USAGE retained on the 10 KEEP_USAGE and chat_reference_seq';

  -- 4. the out-of-scope two are untouched: only the claimed sequences changed. PUBLIC is not a
  -- role, so has_sequence_privilege cannot check it - the ACL is read directly (grantee 0).
  IF (SELECT count(DISTINCT a.privilege_type)
        FROM pg_catalog.pg_class c
        JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
        CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
       WHERE n.nspname = 't1296_probe' AND c.relname = 'net_http_request_queue_id_seq'
         AND a.grantee = 0 AND a.privilege_type IN ('SELECT','UPDATE','USAGE')) <> 3 THEN
    RAISE EXCEPTION '1296 test: the PUBLIC grants on net_http_request_queue_id_seq moved, so the revoke touched something out of scope';
  END IF;
  IF NOT pg_catalog.has_sequence_privilege('anon', 't1296_probe.realtime_subscription_id_seq', 'USAGE') THEN
    RAISE EXCEPTION '1296 test: the anon USAGE on realtime_subscription_id_seq moved, so the revoke touched something out of scope';
  END IF;
  RAISE NOTICE '1296 test: out-of-scope sequences untouched';

  -- 5. the pre-image recorded only the 36 claimed sequences, in this schema. Scoped to
  -- t1296_probe: the pre-image is shared, and the migration's own run may already hold the
  -- public rows, so the total count is not the assertion - the schema-scoped count is.
  IF (SELECT count(DISTINCT sequence_name) FROM public._1296_sequence_before WHERE sequence_name LIKE 't1296_probe.%') <> 36 THEN
    RAISE EXCEPTION '1296 test: the pre-image did not record exactly 36 sequences for this schema';
  END IF;
  IF EXISTS (SELECT 1 FROM public._1296_sequence_before b
              WHERE b.sequence_name IN ('t1296_probe.net_http_request_queue_id_seq', 't1296_probe.realtime_subscription_id_seq')) THEN
    RAISE EXCEPTION '1296 test: the pre-image recorded an out-of-scope sequence';
  END IF;
  RAISE NOTICE '1296 test: pre-image holds only the 36 claimed sequences';

  -- 6. restore, then the privilege set must be identical to the one before
  PERFORM public.restore_client_sequence_privileges();
  SELECT string_agg(format('%s|%s', c.relname, a.privilege_type), ',' ORDER BY c.relname, a.privilege_type)
    INTO v_restored
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
   WHERE n.nspname = 't1296_probe'
     AND c.relkind = 'S'
     AND pg_catalog.pg_get_userbyid(a.grantee) = 'authenticated';
  IF v_restored IS DISTINCT FROM v_before THEN
    RAISE EXCEPTION '1296 test: the restore did not reproduce the privilege set. before [%] after [%]', v_before, v_restored;
  END IF;

  RAISE NOTICE '1296 test: revoked to the end state, out-of-scope untouched, and the restore reproduced the privilege set exactly';
END
$t$;

-- 7. the gap database: the three named exceptions are absent, and the revoke skips them and
-- counts them instead of failing. The other 33 are revoked as before, and the restore still
-- reproduces the privilege set.
DO $t7$
DECLARE
  v_before   text;
  v_restored text;
  v_revoked  integer;
  v_skipped  integer;
  v_n        integer;
  v_bad      text;
BEGIN
  CREATE SCHEMA t1296_gap;
  DO $fix7$
  DECLARE v_seq text;
  BEGIN
    FOREACH v_seq IN ARRAY ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_stock_ops_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq'] LOOP
      EXECUTE format('CREATE SEQUENCE t1296_gap.%I', v_seq);
      EXECUTE format('GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_gap.%I TO authenticated', v_seq);
    END LOOP;
  END
  $fix7$;
  CREATE SEQUENCE t1296_gap.net_http_request_queue_id_seq;
  GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_gap.net_http_request_queue_id_seq TO PUBLIC;
  CREATE SEQUENCE t1296_gap.realtime_subscription_id_seq;
  GRANT USAGE ON SEQUENCE t1296_gap.realtime_subscription_id_seq TO anon;

  SELECT count(*) INTO v_n FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 't1296_gap' AND c.relkind = 'S';
  IF v_n <> 35 THEN
    RAISE EXCEPTION '1296 test: the gap fixture was not built - 33 census sequences plus 2 out-of-scope expected, got %', v_n;
  END IF;
  SELECT string_agg(format('%s|%s', c.relname, a.privilege_type), ',' ORDER BY c.relname, a.privilege_type)
    INTO v_before
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
   WHERE n.nspname = 't1296_gap'
     AND c.relkind = 'S'
     AND pg_catalog.pg_get_userbyid(a.grantee) = 'authenticated';
  IF v_before IS NULL THEN
    RAISE EXCEPTION '1296 test: the gap fixture grants nothing to authenticated, so nothing is being proved';
  END IF;

  SELECT privileges_revoked, exceptions_skipped INTO v_revoked, v_skipped FROM public.revoke_client_sequence_privileges('t1296_gap');
  IF v_skipped <> 3 THEN
    RAISE EXCEPTION '1296 test: the gap revoke skipped % sequence(s), expected 3 (the named exceptions)', v_skipped;
  END IF;
  IF v_revoked <> 88 THEN
    RAISE EXCEPTION '1296 test: the gap revoke revoked % privilege(s), expected 88 (10 KEEP x2 + 22 RESIDUE x3 + chat_reference x2)', v_revoked;
  END IF;

  -- no UPDATE or SELECT left on the 33 present sequences
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT 't1296_gap.' || x s FROM unnest(ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_stock_ops_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq']) x
  ) y
  WHERE pg_catalog.has_sequence_privilege('authenticated', s, 'UPDATE')
     OR pg_catalog.has_sequence_privilege('authenticated', s, 'SELECT');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296 test: authenticated still holds UPDATE or SELECT on a gap sequence: %', v_bad;
  END IF;

  -- no USAGE left on the 22 present RESIDUE
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT 't1296_gap.' || x s FROM unnest(ARRAY[
      'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_stock_ops_id_seq',
      'staff_admin_refusals_id_seq']) x
  ) y
  WHERE pg_catalog.has_sequence_privilege('authenticated', s, 'USAGE');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296 test: authenticated still holds USAGE on a gap RESIDUE sequence: %', v_bad;
  END IF;

  -- USAGE retained on the 10 KEEP_USAGE and chat_reference_seq
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT 't1296_gap.' || x s FROM unnest(ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'chat_reference_seq']) x
  ) y
  WHERE NOT pg_catalog.has_sequence_privilege('authenticated', s, 'USAGE');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296 test: authenticated lost USAGE on a gap sequence that must keep it: %', v_bad;
  END IF;

  -- out-of-scope untouched
  IF (SELECT count(DISTINCT a.privilege_type)
        FROM pg_catalog.pg_class c
        JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
        CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
       WHERE n.nspname = 't1296_gap' AND c.relname = 'net_http_request_queue_id_seq'
         AND a.grantee = 0 AND a.privilege_type IN ('SELECT','UPDATE','USAGE')) <> 3 THEN
    RAISE EXCEPTION '1296 test: the PUBLIC grants on the gap net sequence moved, so the revoke touched something out of scope';
  END IF;
  IF NOT pg_catalog.has_sequence_privilege('anon', 't1296_gap.realtime_subscription_id_seq', 'USAGE') THEN
    RAISE EXCEPTION '1296 test: the anon USAGE on the gap realtime sequence moved, so the revoke touched something out of scope';
  END IF;

  -- pre-image recorded 33 for this schema, and no out-of-scope sequence
  IF (SELECT count(DISTINCT sequence_name) FROM public._1296_sequence_before WHERE sequence_name LIKE 't1296_gap.%') <> 33 THEN
    RAISE EXCEPTION '1296 test: the pre-image did not record exactly 33 sequences for the gap schema';
  END IF;
  IF EXISTS (SELECT 1 FROM public._1296_sequence_before b
              WHERE b.sequence_name IN ('t1296_gap.net_http_request_queue_id_seq', 't1296_gap.realtime_subscription_id_seq')) THEN
    RAISE EXCEPTION '1296 test: the pre-image recorded an out-of-scope sequence for the gap schema';
  END IF;

  -- restore reproduces the gap privilege set
  PERFORM public.restore_client_sequence_privileges();
  SELECT string_agg(format('%s|%s', c.relname, a.privilege_type), ',' ORDER BY c.relname, a.privilege_type)
    INTO v_restored
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
   WHERE n.nspname = 't1296_gap'
     AND c.relkind = 'S'
     AND pg_catalog.pg_get_userbyid(a.grantee) = 'authenticated';
  IF v_restored IS DISTINCT FROM v_before THEN
    RAISE EXCEPTION '1296 test: the restore did not reproduce the gap privilege set. before [%] after [%]', v_before, v_restored;
  END IF;
  RAISE NOTICE '1296 test: gap database skipped the 3 named exceptions, revoked the 33 present, and the restore reproduced the privilege set';
END
$t7$;

-- 8. a missing NON-exception sequence still raises, and names it. The exception list is the only
-- way out of the existence check.
DO $t8$
DECLARE
  v_raised boolean := false;
  v_msg    text;
BEGIN
  CREATE SCHEMA t1296_missing;
  DO $fix8$
  DECLARE v_seq text;
  BEGIN
    FOREACH v_seq IN ARRAY ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq'] LOOP
      EXECUTE format('CREATE SEQUENCE t1296_missing.%I', v_seq);
      EXECUTE format('GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_missing.%I TO authenticated', v_seq);
    END LOOP;
  END
  $fix8$;
  BEGIN
    PERFORM public.revoke_client_sequence_privileges('t1296_missing');
  EXCEPTION WHEN OTHERS THEN
    v_raised := true;
    v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1296 test: the revoke did not raise on a missing non-exception sequence';
  END IF;
  IF v_msg NOT LIKE '%merchant_cash_ledger_id_seq%' THEN
    RAISE EXCEPTION '1296 test: the raise did not name the missing sequence: %', v_msg;
  END IF;
  IF v_msg NOT LIKE '%stale%' THEN
    RAISE EXCEPTION '1296 test: the raise did not say the list is stale: %', v_msg;
  END IF;
  RAISE NOTICE '1296 test: missing non-exception sequence still raises';
END
$t8$;

-- 9. the re-run rule. A present sequence whose grants are a proper subset of the predicate is
-- only a stale census when it is NOT in the pre-image. When it IS in the pre-image, a previous
-- partial run already removed it, and the re-run skips it instead of raising. Four cases:
--   9a. recorded + subset -> skip, no raise, and the revoke completes for the rest.
--   9b. NOT recorded + subset -> raise, naming the sequence (the old case 9).
--   9c. recorded + exactly matching -> revoke normally, not skipped.
--   9d. NOT recorded + a different subset -> raise as well.
-- For sequences the privilege universe is exactly these three, so a superset cannot be built;
-- the subset test's else-branch is the guard for it, and 9b/9d prove the branch fires.
DO $t9$
DECLARE
  v_revoked integer;
  v_skipped integer;
  v_raised  boolean := false;
  v_msg     text;
  v_9c_seq  text := 't1296_mismatch_c.geo_aliases_id_seq';
BEGIN
  -- 9a. merchant_cash_ledger (RESIDUE) recorded and holding nothing, geo_admin_boundaries
  -- (KEEP) recorded and holding USAGE only: both are the end state a partial run leaves
  -- behind. The other 34 are exact and unrecorded.
  CREATE SCHEMA t1296_mismatch_a;
  DO $fix9a$
  DECLARE v_seq text;
  BEGIN
    FOREACH v_seq IN ARRAY ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq'] LOOP
      EXECUTE format('CREATE SEQUENCE t1296_mismatch_a.%I', v_seq);
      EXECUTE format('GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_mismatch_a.%I TO authenticated', v_seq);
    END LOOP;
    -- merchant_cash_ledger_id_seq exists but grants nothing: it was fully revoked already.
    EXECUTE 'CREATE SEQUENCE t1296_mismatch_a.merchant_cash_ledger_id_seq';
  END
  $fix9a$;
  EXECUTE 'REVOKE UPDATE, SELECT ON SEQUENCE t1296_mismatch_a.geo_admin_boundaries_id_seq FROM authenticated';
  -- Record exactly what a first run would have recorded for the two, before it revoked them.
  INSERT INTO public._1296_sequence_before (sequence_name, grantee, privilege_type, is_grantable)
  VALUES ('t1296_mismatch_a.merchant_cash_ledger_id_seq', 'authenticated', 'SELECT', false),
         ('t1296_mismatch_a.merchant_cash_ledger_id_seq', 'authenticated', 'UPDATE', false),
         ('t1296_mismatch_a.merchant_cash_ledger_id_seq', 'authenticated', 'USAGE', false),
         ('t1296_mismatch_a.geo_admin_boundaries_id_seq', 'authenticated', 'SELECT', false),
         ('t1296_mismatch_a.geo_admin_boundaries_id_seq', 'authenticated', 'UPDATE', false),
         ('t1296_mismatch_a.geo_admin_boundaries_id_seq', 'authenticated', 'USAGE', false);
  SELECT privileges_revoked, exceptions_skipped INTO v_revoked, v_skipped FROM public.revoke_client_sequence_privileges('t1296_mismatch_a');
  IF v_skipped <> 0 THEN
    RAISE EXCEPTION '1296 test: 9a: the re-run skipped % sequence(s), expected 0', v_skipped;
  END IF;
  -- 34 exact sequences x 2 UPDATE/SELECT (68) + 24 remaining RESIDUE USAGE (25 minus
  -- merchant_cash_ledger) = 92. The two recorded sequences contribute nothing: they were
  -- already removed.
  IF v_revoked <> 92 THEN
    RAISE EXCEPTION '1296 test: 9a: the re-run revoked % privilege(s), expected 92', v_revoked;
  END IF;
  IF pg_catalog.has_sequence_privilege('authenticated', 't1296_mismatch_a.merchant_cash_ledger_id_seq', 'USAGE') THEN
    RAISE EXCEPTION '1296 test: 9a: the recorded RESIDUE sequence still holds USAGE';
  END IF;
  IF NOT pg_catalog.has_sequence_privilege('authenticated', 't1296_mismatch_a.geo_admin_boundaries_id_seq', 'USAGE') THEN
    RAISE EXCEPTION '1296 test: 9a: the recorded KEEP sequence lost the USAGE it must keep';
  END IF;
  -- The pre-image still holds exactly the 36 sequences for this schema: the two were not
  -- re-recorded, and no duplicate rows were added.
  IF (SELECT count(*) FROM public._1296_sequence_before WHERE sequence_name LIKE 't1296_mismatch_a.%') <> 108 THEN
    RAISE EXCEPTION '1296 test: 9a: the pre-image does not hold 108 rows for the re-run schema';
  END IF;
  IF (SELECT count(DISTINCT sequence_name) FROM public._1296_sequence_before WHERE sequence_name LIKE 't1296_mismatch_a.%') <> 36 THEN
    RAISE EXCEPTION '1296 test: 9a: the pre-image does not hold 36 sequences for the re-run schema';
  END IF;
  RAISE NOTICE '1296 test: 9a: recorded + subset skips, no raise, revoke completes (92)';

  -- 9b. the same subset shape, NOT recorded: still a stale census, still raises.
  CREATE SCHEMA t1296_mismatch_b;
  DO $fix9b$
  DECLARE v_seq text;
  BEGIN
    FOREACH v_seq IN ARRAY ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq'] LOOP
      EXECUTE format('CREATE SEQUENCE t1296_mismatch_b.%I', v_seq);
      EXECUTE format('GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_mismatch_b.%I TO authenticated', v_seq);
    END LOOP;
    -- merchant_cash_ledger_id_seq exists but grants only SELECT: it does not match the predicate.
    EXECUTE 'CREATE SEQUENCE t1296_mismatch_b.merchant_cash_ledger_id_seq';
    EXECUTE 'GRANT SELECT ON SEQUENCE t1296_mismatch_b.merchant_cash_ledger_id_seq TO authenticated';
  END
  $fix9b$;
  v_raised := false;
  BEGIN
    PERFORM public.revoke_client_sequence_privileges('t1296_mismatch_b');
  EXCEPTION WHEN OTHERS THEN
    v_raised := true;
    v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1296 test: 9b: the revoke did not raise on a present-but-mismatched sequence';
  END IF;
  IF v_msg NOT LIKE '%merchant_cash_ledger_id_seq%' THEN
    RAISE EXCEPTION '1296 test: 9b: the raise did not name the mismatched sequence: %', v_msg;
  END IF;
  RAISE NOTICE '1296 test: 9b: not recorded + subset still raises';

  -- 9c. recorded + exactly matching: the first run recorded it but failed before revoking it,
  -- so the re-run must revoke it normally, not skip it.
  CREATE SCHEMA t1296_mismatch_c;
  DO $fix9c$
  DECLARE v_seq text;
  BEGIN
    FOREACH v_seq IN ARRAY ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq'] LOOP
      EXECUTE format('CREATE SEQUENCE t1296_mismatch_c.%I', v_seq);
      EXECUTE format('GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_mismatch_c.%I TO authenticated', v_seq);
    END LOOP;
  END
  $fix9c$;
  INSERT INTO public._1296_sequence_before (sequence_name, grantee, privilege_type, is_grantable)
  VALUES ('t1296_mismatch_c.geo_aliases_id_seq', 'authenticated', 'SELECT', false),
         ('t1296_mismatch_c.geo_aliases_id_seq', 'authenticated', 'UPDATE', false),
         ('t1296_mismatch_c.geo_aliases_id_seq', 'authenticated', 'USAGE', false);
  SELECT privileges_revoked, exceptions_skipped INTO v_revoked, v_skipped FROM public.revoke_client_sequence_privileges('t1296_mismatch_c');
  IF v_revoked <> 97 THEN
    RAISE EXCEPTION '1296 test: 9c: the re-run revoked % privilege(s), expected 97', v_revoked;
  END IF;
  IF pg_catalog.has_sequence_privilege('authenticated', v_9c_seq, 'UPDATE') THEN
    RAISE EXCEPTION '1296 test: 9c: the recorded-but-exact sequence was skipped instead of revoked';
  END IF;
  IF (SELECT count(*) FROM public._1296_sequence_before WHERE sequence_name LIKE 't1296_mismatch_c.%') <> 108 THEN
    RAISE EXCEPTION '1296 test: 9c: the pre-image does not hold 108 rows for the re-run schema';
  END IF;
  RAISE NOTICE '1296 test: 9c: recorded + exact revokes normally (97)';

  -- 9d. a different subset, NOT recorded: UPDATE + USAGE without SELECT still raises.
  CREATE SCHEMA t1296_mismatch_d;
  DO $fix9d$
  DECLARE v_seq text;
  BEGIN
    FOREACH v_seq IN ARRAY ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq'] LOOP
      EXECUTE format('CREATE SEQUENCE t1296_mismatch_d.%I', v_seq);
      EXECUTE format('GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_mismatch_d.%I TO authenticated', v_seq);
    END LOOP;
    EXECUTE 'CREATE SEQUENCE t1296_mismatch_d.merchant_cash_ledger_id_seq';
    EXECUTE 'GRANT UPDATE, USAGE ON SEQUENCE t1296_mismatch_d.merchant_cash_ledger_id_seq TO authenticated';
  END
  $fix9d$;
  v_raised := false;
  BEGIN
    PERFORM public.revoke_client_sequence_privileges('t1296_mismatch_d');
  EXCEPTION WHEN OTHERS THEN
    v_raised := true;
    v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1296 test: 9d: the revoke did not raise on a present-but-mismatched sequence';
  END IF;
  IF v_msg NOT LIKE '%merchant_cash_ledger_id_seq%' THEN
    RAISE EXCEPTION '1296 test: 9d: the raise did not name the mismatched sequence: %', v_msg;
  END IF;
  RAISE NOTICE '1296 test: 9d: not recorded + subset still raises';
END
$t9$;

-- 10. a partial run completed by a re-run: the pre-image is populated for all 36, 7 sequences
-- are already fully revoked (5 KEEP at USAGE-only, 2 RESIDUE at nothing), the other 29 are
-- exact. The re-run must succeed and complete the revokes: 29 x 2 UPDATE/SELECT (58) + 23
-- remaining RESIDUE USAGE = 81. This is the regression the HOLD was about: on the old code the
-- re-run raised on the first already-revoked sequence and completed nothing.
DO $t10$
DECLARE
  v_before   text;
  v_restored text;
  v_revoked  integer;
  v_skipped  integer;
  v_bad      text;
BEGIN
  CREATE SCHEMA t1296_rerun;
  DO $fix10$
  DECLARE v_seq text;
  BEGIN
    FOREACH v_seq IN ARRAY ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq'] LOOP
      EXECUTE format('CREATE SEQUENCE t1296_rerun.%I', v_seq);
      EXECUTE format('GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_rerun.%I TO authenticated', v_seq);
    END LOOP;
  END
  $fix10$;
  SELECT string_agg(format('%s|%s', c.relname, a.privilege_type), ',' ORDER BY c.relname, a.privilege_type)
    INTO v_before
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
   WHERE n.nspname = 't1296_rerun'
     AND c.relkind = 'S'
     AND pg_catalog.pg_get_userbyid(a.grantee) = 'authenticated';
  -- What the first run recorded, then what it revoked before failing.
  INSERT INTO public._1296_sequence_before (sequence_name, grantee, privilege_type, is_grantable)
  SELECT 't1296_rerun.' || c.relname,
         pg_catalog.pg_get_userbyid(a.grantee),
         a.privilege_type::text,
         a.is_grantable
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
   WHERE n.nspname = 't1296_rerun'
     AND c.relkind = 'S'
     AND pg_catalog.pg_get_userbyid(a.grantee) = 'authenticated';
  REVOKE UPDATE, SELECT ON SEQUENCE t1296_rerun.geo_admin_boundaries_id_seq FROM authenticated;
  REVOKE UPDATE, SELECT ON SEQUENCE t1296_rerun.geo_aliases_id_seq FROM authenticated;
  REVOKE UPDATE, SELECT ON SEQUENCE t1296_rerun.pos_alert_dismissals_id_seq FROM authenticated;
  REVOKE UPDATE, SELECT ON SEQUENCE t1296_rerun.pos_debt_ledger_id_seq FROM authenticated;
  REVOKE UPDATE, SELECT ON SEQUENCE t1296_rerun.pos_insurance_sales_id_seq FROM authenticated;
  REVOKE UPDATE, SELECT, USAGE ON SEQUENCE t1296_rerun.auth_login_attempts_id_seq FROM authenticated;
  REVOKE UPDATE, SELECT, USAGE ON SEQUENCE t1296_rerun.cashier_audit_log_id_seq FROM authenticated;

  SELECT privileges_revoked, exceptions_skipped INTO v_revoked, v_skipped FROM public.revoke_client_sequence_privileges('t1296_rerun');
  IF v_skipped <> 0 THEN
    RAISE EXCEPTION '1296 test: 10: the re-run skipped % sequence(s), expected 0', v_skipped;
  END IF;
  IF v_revoked <> 81 THEN
    RAISE EXCEPTION '1296 test: 10: the re-run revoked % privilege(s), expected 81 (29 x 2 + 23 USAGE)', v_revoked;
  END IF;

  -- End state for all 36: no UPDATE or SELECT, no USAGE on the 25 RESIDUE, USAGE kept on the
  -- 10 KEEP_USAGE and chat_reference_seq.
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT 't1296_rerun.' || x s FROM unnest(ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq']) x
  ) y
  WHERE pg_catalog.has_sequence_privilege('authenticated', s, 'UPDATE')
     OR pg_catalog.has_sequence_privilege('authenticated', s, 'SELECT');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296 test: 10: authenticated still holds UPDATE or SELECT after the re-run: %', v_bad;
  END IF;
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT 't1296_rerun.' || x s FROM unnest(ARRAY[
      'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq']) x
  ) y
  WHERE pg_catalog.has_sequence_privilege('authenticated', s, 'USAGE');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296 test: 10: authenticated still holds USAGE on a RESIDUE sequence after the re-run: %', v_bad;
  END IF;
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT 't1296_rerun.' || x s FROM unnest(ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'chat_reference_seq']) x
  ) y
  WHERE NOT pg_catalog.has_sequence_privilege('authenticated', s, 'USAGE');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296 test: 10: authenticated lost USAGE on a sequence that must keep it after the re-run: %', v_bad;
  END IF;

  -- The pre-image still holds exactly the 36 sequences: the re-run did not duplicate the record.
  IF (SELECT count(*) FROM public._1296_sequence_before WHERE sequence_name LIKE 't1296_rerun.%') <> 108 THEN
    RAISE EXCEPTION '1296 test: 10: the pre-image does not hold 108 rows for the re-run schema';
  END IF;

  -- Restore reproduces the privilege set the partial run started from.
  PERFORM public.restore_client_sequence_privileges();
  SELECT string_agg(format('%s|%s', c.relname, a.privilege_type), ',' ORDER BY c.relname, a.privilege_type)
    INTO v_restored
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
   WHERE n.nspname = 't1296_rerun'
     AND c.relkind = 'S'
     AND pg_catalog.pg_get_userbyid(a.grantee) = 'authenticated';
  IF v_restored IS DISTINCT FROM v_before THEN
    RAISE EXCEPTION '1296 test: 10: the restore did not reproduce the privilege set. before [%] after [%]', v_before, v_restored;
  END IF;
  RAISE NOTICE '1296 test: 10: partial run completed by a re-run (81), end state reached, restore reproduces the set';
END
$t10$;

-- 11. anon grants are revoked, checked and restored too. An anon UPDATE would leave setval
-- available via the anon key, and no authenticated-only check would see it.
DO $t11$
DECLARE
  v_before   text;
  v_restored text;
  v_revoked  integer;
  v_skipped  integer;
  v_bad      text;
BEGIN
  CREATE SCHEMA t1296_anon;
  DO $fix11$
  DECLARE v_seq text;
  BEGIN
    FOREACH v_seq IN ARRAY ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq'] LOOP
      EXECUTE format('CREATE SEQUENCE t1296_anon.%I', v_seq);
      EXECUTE format('GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_anon.%I TO authenticated', v_seq);
    END LOOP;
  END
  $fix11$;
  -- Anon holds UPDATE on a RESIDUE sequence, USAGE on another RESIDUE sequence, SELECT on a
  -- KEEP sequence, and USAGE on another KEEP sequence (the last one must be kept, not revoked).
  GRANT UPDATE ON SEQUENCE t1296_anon.merchant_cash_ledger_id_seq TO anon;
  GRANT USAGE ON SEQUENCE t1296_anon.driver_tips_ledger_id_seq TO anon;
  GRANT SELECT ON SEQUENCE t1296_anon.geo_admin_boundaries_id_seq TO anon;
  GRANT USAGE ON SEQUENCE t1296_anon.geo_aliases_id_seq TO anon;
  SELECT string_agg(format('%s|%s', c.relname, a.privilege_type), ',' ORDER BY c.relname, a.privilege_type)
    INTO v_before
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
   WHERE n.nspname = 't1296_anon'
     AND c.relkind = 'S'
     AND pg_catalog.pg_get_userbyid(a.grantee) = 'anon';

  SELECT privileges_revoked, exceptions_skipped INTO v_revoked, v_skipped FROM public.revoke_client_sequence_privileges('t1296_anon');
  -- 97 for authenticated + 3 anon grants removed (UPDATE on a RESIDUE, USAGE on a RESIDUE,
  -- SELECT on a KEEP). The anon USAGE on a KEEP sequence is kept, not counted.
  IF v_revoked <> 100 THEN
    RAISE EXCEPTION '1296 test: 11: the revoke revoked % privilege(s), expected 100 (97 + 3 anon)', v_revoked;
  END IF;
  IF v_skipped <> 0 THEN
    RAISE EXCEPTION '1296 test: 11: the revoke skipped % sequence(s) on a fixture where all 36 exist', v_skipped;
  END IF;

  -- Anon holds no UPDATE or SELECT on any of the 36.
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT 't1296_anon.' || x s FROM unnest(ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq']) x
  ) y
  WHERE pg_catalog.has_sequence_privilege('anon', s, 'UPDATE')
     OR pg_catalog.has_sequence_privilege('anon', s, 'SELECT');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296 test: 11: anon still holds UPDATE or SELECT on %', v_bad;
  END IF;

  -- Anon holds no USAGE on the 25 RESIDUE.
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_bad FROM (
    SELECT 't1296_anon.' || x s FROM unnest(ARRAY[
      'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq']) x
  ) y
  WHERE pg_catalog.has_sequence_privilege('anon', s, 'USAGE');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1296 test: 11: anon still holds USAGE on a RESIDUE sequence: %', v_bad;
  END IF;

  -- Anon USAGE retained on the KEEP sequence that held it.
  IF NOT pg_catalog.has_sequence_privilege('anon', 't1296_anon.geo_aliases_id_seq', 'USAGE') THEN
    RAISE EXCEPTION '1296 test: 11: anon lost USAGE on a KEEP sequence that must keep it';
  END IF;

  -- The pre-image recorded the 4 anon grants.
  IF (SELECT count(*) FROM public._1296_sequence_before WHERE sequence_name LIKE 't1296_anon.%' AND grantee = 'anon') <> 4 THEN
    RAISE EXCEPTION '1296 test: 11: the pre-image did not record the 4 anon grants';
  END IF;

  -- Restore reproduces the anon privilege set exactly.
  PERFORM public.restore_client_sequence_privileges();
  SELECT string_agg(format('%s|%s', c.relname, a.privilege_type), ',' ORDER BY c.relname, a.privilege_type)
    INTO v_restored
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(c.relacl) a
   WHERE n.nspname = 't1296_anon'
     AND c.relkind = 'S'
     AND pg_catalog.pg_get_userbyid(a.grantee) = 'anon';
  IF v_restored IS DISTINCT FROM v_before THEN
    RAISE EXCEPTION '1296 test: 11: the restore did not reproduce the anon privilege set. before [%] after [%]', v_before, v_restored;
  END IF;
  RAISE NOTICE '1296 test: 11: anon grants revoked (100), checked, and restored exactly';
END
$t11$;

-- 12. a client INSERT grant on a RESIDUE table raises before anything is recorded or revoked.
-- The sequence predicate is re-checked at apply time, but the RESIDUE classification rests on
-- the tree; if production grants INSERT on a RESIDUE table, removing USAGE would stop writes
-- there and nothing would notice. So the revoke fails closed, for authenticated and for anon.
DO $t12$
DECLARE
  v_raised boolean := false;
  v_msg    text;
BEGIN
  -- 12a. INSERT granted to authenticated on merchant_cash_ledger.
  CREATE SCHEMA t1296_tableside_a;
  CREATE TABLE t1296_tableside_a.merchant_cash_ledger (id bigint PRIMARY KEY);
  DO $fix12a$
  DECLARE v_seq text;
  BEGIN
    FOREACH v_seq IN ARRAY ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq'] LOOP
      EXECUTE format('CREATE SEQUENCE t1296_tableside_a.%I', v_seq);
      EXECUTE format('GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_tableside_a.%I TO authenticated', v_seq);
    END LOOP;
  END
  $fix12a$;
  GRANT INSERT ON TABLE t1296_tableside_a.merchant_cash_ledger TO authenticated;
  BEGIN
    PERFORM public.revoke_client_sequence_privileges('t1296_tableside_a');
  EXCEPTION WHEN OTHERS THEN
    v_raised := true;
    v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1296 test: 12a: the revoke did not raise on a RESIDUE table with a client INSERT grant';
  END IF;
  IF v_msg NOT LIKE '%merchant_cash_ledger%' OR v_msg NOT LIKE '%INSERT%' THEN
    RAISE EXCEPTION '1296 test: 12a: the raise did not name the table and INSERT: %', v_msg;
  END IF;
  -- Fails closed: nothing recorded, nothing revoked.
  IF (SELECT count(*) FROM public._1296_sequence_before WHERE sequence_name LIKE 't1296_tableside_a.%') <> 0 THEN
    RAISE EXCEPTION '1296 test: 12a: the pre-image recorded rows although the revoke raised';
  END IF;
  IF NOT pg_catalog.has_sequence_privilege('authenticated', 't1296_tableside_a.merchant_cash_ledger_id_seq', 'UPDATE') THEN
    RAISE EXCEPTION '1296 test: 12a: a sequence was revoked although the revoke raised';
  END IF;
  RAISE NOTICE '1296 test: 12a: authenticated INSERT on a RESIDUE table raises before anything is revoked';

  -- 12b. the same, with INSERT granted to anon.
  CREATE SCHEMA t1296_tableside_b;
  CREATE TABLE t1296_tableside_b.merchant_cash_ledger (id bigint PRIMARY KEY);
  DO $fix12b$
  DECLARE v_seq text;
  BEGIN
    FOREACH v_seq IN ARRAY ARRAY[
      'geo_admin_boundaries_id_seq', 'geo_aliases_id_seq', 'pos_alert_dismissals_id_seq',
      'pos_debt_ledger_id_seq', 'pos_insurance_sales_id_seq', 'pos_price_history_id_seq',
      'pos_sale_payments_id_seq', 'pos_stock_batches_id_seq', 'pos_stock_moves_id_seq',
      'pos_stock_receipts_id_seq', 'auth_login_attempts_id_seq', 'cashier_audit_log_id_seq',
      'cashier_license_events_id_seq', 'cashier_username_changes_id_seq', 'commission_rates_id_seq',
      'delivery_proof_access_log_id_seq', 'driver_commission_ledger_id_seq',
      'driver_insurance_ledger_id_seq', 'driver_insurance_shortfall_events_id_seq',
      'driver_tips_ledger_id_seq', 'driver_wallet_limits_id_seq', 'grace_periods_id_seq',
      'insurance_adjustments_id_seq', 'merchant_cash_ledger_id_seq',
      'merchant_commission_ledger_id_seq', 'merchant_insurance_ledger_id_seq',
      'merchant_staff_events_id_seq', 'merchant_wallet_changes_id_seq',
      'merchant_wallet_limits_id_seq', 'platform_feature_log_id_seq', 'pos_return_lines_id_seq',
      'pos_stock_flags_id_seq', 'pos_stock_ops_id_seq', 'pos_stock_reconcile_id_seq',
      'staff_admin_refusals_id_seq', 'chat_reference_seq'] LOOP
      EXECUTE format('CREATE SEQUENCE t1296_tableside_b.%I', v_seq);
      EXECUTE format('GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_tableside_b.%I TO authenticated', v_seq);
    END LOOP;
  END
  $fix12b$;
  GRANT INSERT ON TABLE t1296_tableside_b.merchant_cash_ledger TO anon;
  v_raised := false;
  BEGIN
    PERFORM public.revoke_client_sequence_privileges('t1296_tableside_b');
  EXCEPTION WHEN OTHERS THEN
    v_raised := true;
    v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1296 test: 12b: the revoke did not raise on a RESIDUE table with a client INSERT grant';
  END IF;
  IF v_msg NOT LIKE '%merchant_cash_ledger%' OR v_msg NOT LIKE '%INSERT%' THEN
    RAISE EXCEPTION '1296 test: 12b: the raise did not name the table and INSERT: %', v_msg;
  END IF;
  IF (SELECT count(*) FROM public._1296_sequence_before WHERE sequence_name LIKE 't1296_tableside_b.%') <> 0 THEN
    RAISE EXCEPTION '1296 test: 12b: the pre-image recorded rows although the revoke raised';
  END IF;
  IF NOT pg_catalog.has_sequence_privilege('authenticated', 't1296_tableside_b.merchant_cash_ledger_id_seq', 'UPDATE') THEN
    RAISE EXCEPTION '1296 test: 12b: a sequence was revoked although the revoke raised';
  END IF;
  RAISE NOTICE '1296 test: 12b: anon INSERT on a RESIDUE table raises before anything is revoked';
END
$t12$;

-- 13. the schema-level check: a sequence outside the list that grants UPDATE or SELECT to a
-- client role is found, even when the grant comes through PUBLIC. The migration's own check
-- scans public with no exceptions (a scan of the scope file's shape found none); this section
-- proves the query logic on a scratch schema, with the same effective-privilege reading.
DO $t13$
DECLARE
  v_found text;
BEGIN
  CREATE SCHEMA t1296_schemacheck;
  CREATE SEQUENCE t1296_schemacheck.planted_auth_update_id_seq;
  GRANT UPDATE ON SEQUENCE t1296_schemacheck.planted_auth_update_id_seq TO authenticated;
  CREATE SEQUENCE t1296_schemacheck.planted_anon_select_id_seq;
  GRANT SELECT ON SEQUENCE t1296_schemacheck.planted_anon_select_id_seq TO anon;
  CREATE SEQUENCE t1296_schemacheck.usage_only_id_seq;
  GRANT USAGE ON SEQUENCE t1296_schemacheck.usage_only_id_seq TO authenticated;
  CREATE SEQUENCE t1296_schemacheck.public_hole_id_seq;
  GRANT SELECT, UPDATE, USAGE ON SEQUENCE t1296_schemacheck.public_hole_id_seq TO PUBLIC;
  -- The same query the migration runs, scoped to this schema: effective privileges, so a
  -- PUBLIC grant counts for both client roles.
  SELECT string_agg(s, ', ' ORDER BY s) INTO v_found FROM (
    SELECT n.nspname || '.' || c.relname AS s
      FROM pg_catalog.pg_class c
      JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 't1296_schemacheck'
       AND c.relkind = 'S'
       AND (pg_catalog.has_sequence_privilege('authenticated', n.nspname || '.' || c.relname, 'UPDATE')
         OR pg_catalog.has_sequence_privilege('authenticated', n.nspname || '.' || c.relname, 'SELECT')
         OR pg_catalog.has_sequence_privilege('anon', n.nspname || '.' || c.relname, 'UPDATE')
         OR pg_catalog.has_sequence_privilege('anon', n.nspname || '.' || c.relname, 'SELECT'))
  ) x;
  IF v_found IS DISTINCT FROM 't1296_schemacheck.planted_anon_select_id_seq, t1296_schemacheck.planted_auth_update_id_seq, t1296_schemacheck.public_hole_id_seq' THEN
    RAISE EXCEPTION '1296 test: 13: the schema-level query found [%], expected the two planted sequences and the PUBLIC one', v_found;
  END IF;
  RAISE NOTICE '1296 test: 13: schema-level query finds planted UPDATE/SELECT grants, including through PUBLIC, and ignores USAGE-only';
END
$t13$;

ROLLBACK;
