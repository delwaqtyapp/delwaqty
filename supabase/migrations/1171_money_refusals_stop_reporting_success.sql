-- 1171_money_refusals_stop_reporting_success.sql
-- A refusal must not report success.
--
-- WHY. Functions in the settlement and insurance path answer a refusal with
-- jsonb_build_object('ok', true, 'insurance_disabled', true): the caller is told the call
-- succeeded while nothing was reserved, charged or settled. This file turns that answer into
-- ok = false with a code, so a till that reads ok cannot mistake "insurance is off" for "done".
--
-- THIS IS A REWRITE OF 925, NOT A RE-EMISSION. 925 carried full bodies of these functions, and
-- two of them - driver_accept_batch and admin_settle_from_insurance - have been patched on
-- master since: 907 makes driver_accept_batch skip cancelled orders, and 908 makes
-- admin_settle_from_insurance authorize on the captain the payout charges
-- (_749_obligation_payer_region) instead of the obligation's captain. Re-emitting those bodies
-- would have put both defects back while 925's own postcheck, which asserts flags neither patch
-- touches, reported success. This file writes one line in each body and never the rest of it,
-- so the two patches cannot be touched: the anchor is a line neither of them moved.
--
-- FIVE FUNCTIONS, NOT SIX. 925 also changed the merchant-side twin,
-- admin_settle_customer_refund_from_merchant_insurance, and that one is deliberately absent
-- here: 1170 re-emits that body with the same single change (_insurance_enabled() becoming
-- _merchant_insurance_enabled()) and carries a drift guard that refuses when the installed body
-- already reads _merchant_insurance_enabled - "921 has already been applied, or 749 changed;
-- re-read both before re-running". Both files cannot apply in either order: this one first and
-- 1170 refuses at its own guard, 1170 first and the anchor below no longer exists. The merchant
-- switch belongs to the migration that creates it, so it stays there and this file depends on
-- nothing in 1170.
--
-- Each replacement asserts its anchor appears exactly once, skips when the refusal already
-- carries a code, and re-reads the body afterwards to prove the anchor is gone. The postcheck at
-- the end proves the two patches this file could have destroyed are still in place - a surgery
-- that replaced nothing and a surgery that replaced twice both look like success from a
-- presence check, so the count is asserted before the write, not after.

DO $rewrite$
DECLARE
  v_fn text;
  v_def text;
  v_after text;
  v_n int;
  v_cnt int;
  v_old constant text := $q$RETURN jsonb_build_object('ok', true, 'insurance_disabled', true);$q$;
  v_new constant text := $q$RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_INSURANCE_OFF');$q$;
  v_captain_fns constant text[] := ARRAY[
    'admin_settle_customer_refusal',
    'admin_settle_from_insurance',
    'driver_accept_batch',
    'driver_reserve_for_order',
    'merchant_accept_underinsured_captain'];
BEGIN
  FOREACH v_fn IN ARRAY v_captain_fns LOOP
    SELECT count(*) INTO v_cnt FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;
    IF v_cnt <> 1 THEN
      RAISE EXCEPTION '1171: public.% matches % functions, expected exactly one. Nothing changed.', v_fn, v_cnt;
    END IF;
    SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;

    IF position(v_new IN v_def) > 0 THEN
      RAISE NOTICE '1171: % already refuses with a code, skipped', v_fn;
      CONTINUE;
    END IF;

    v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1171: the insurance-off refusal appears % times in public.%, expected exactly once. A rewrite that fires twice, or not at all, is not this file''s change. Nothing changed.', v_n, v_fn;
    END IF;

    EXECUTE replace(v_def, v_old, v_new);

    SELECT pg_get_functiondef(p.oid) INTO v_after FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;
    IF position(v_old IN v_after) > 0 OR position(v_new IN v_after) = 0 THEN
      RAISE EXCEPTION '1171: public.% still carries the success refusal after the rewrite. Nothing changed.', v_fn;
    END IF;
    RAISE NOTICE '1171: % refuses with CAPTAIN_INSURANCE_OFF', v_fn;
  END LOOP;
END
$rewrite$;

-- ─── postcheck: the two patches this file could have destroyed are still in place ──────────
DO $post$
DECLARE
  v_def text;
  v_old constant text := $q$RETURN jsonb_build_object('ok', true, 'insurance_disabled', true);$q$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'driver_accept_batch';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1171: public.driver_accept_batch is missing, so this postcheck cannot report that its body survived - there is no body to read. Nothing changed.';
  END IF;
  IF position($q$<> 'cancelled'$q$ IN v_def) = 0 THEN
    RAISE EXCEPTION '1171: driver_accept_batch no longer skips cancelled orders. That filter is 907''s, it was on the body this file rewrote, and its absence means the rewrite replaced more than the refusal.';
  END IF;
  IF position('CAPTAIN_INSURANCE_OFF' IN v_def) = 0 THEN
    RAISE EXCEPTION '1171: driver_accept_batch does not carry the CAPTAIN_INSURANCE_OFF refusal after the rewrite.';
  END IF;

  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'admin_settle_from_insurance';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1171: public.admin_settle_from_insurance is missing, so this postcheck cannot report that its body survived - there is no body to read. Nothing changed.';
  END IF;
  IF position('_749_obligation_payer_region' IN v_def) = 0 THEN
    RAISE EXCEPTION '1171: admin_settle_from_insurance no longer calls _749_obligation_payer_region. That call is 908''s fix - the settlement must authorize the captain the payout charges - and its absence means the rewrite replaced more than the refusal.';
  END IF;
  IF position('CAPTAIN_INSURANCE_OFF' IN v_def) = 0 THEN
    RAISE EXCEPTION '1171: admin_settle_from_insurance does not carry the CAPTAIN_INSURANCE_OFF refusal after the rewrite.';
  END IF;
  IF position(v_old IN v_def) > 0 THEN
    RAISE EXCEPTION '1171: admin_settle_from_insurance still carries the success refusal.';
  END IF;

  RAISE NOTICE '1171: five refusals answer with a code; 907''s cancelled filter and 908''s payer-region call are intact';
END
$post$;
