-- 1171_money_refusals_stop_reporting_success_rollback.sql
-- Undo 1171: put back the refusal that answers ok = true with insurance_disabled = true.
--
-- WHAT THIS RESTORES IS A DEFECT. The body it puts back tells the caller the call succeeded
-- while nothing was reserved, charged or settled. It is here because a rollback has to leave the
-- database in the state the file found, not in the state the rollback wishes it were in, and
-- because a rollback nobody can run is not a rollback. Re-apply 1171 to remove it again.
--
-- It is the same surgery in the other direction: one line in each of the five bodies, the anchor
-- counted before it is written, a skip when the success refusal is already back, and a postcheck
-- that proves 907's cancelled filter and 908's payer-region call survived this too.
--
-- The merchant-side twin, admin_settle_customer_refund_from_merchant_insurance, is not here:
-- 1171 does not touch it. That function's merchant switch is 1170's change, and 1170's own
-- rollback owns it.

DO $revert$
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
      RAISE EXCEPTION '1171 rollback: public.% matches % functions, expected exactly one. Nothing changed.', v_fn, v_cnt;
    END IF;
    SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;

    IF position(v_old IN v_def) > 0 THEN
      RAISE NOTICE '1171 rollback: % already carries the success refusal, skipped', v_fn;
      CONTINUE;
    END IF;

    v_n := (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1171 rollback: the coded refusal appears % times in public.%, expected exactly once. Nothing changed.', v_n, v_fn;
    END IF;

    EXECUTE replace(v_def, v_new, v_old);

    SELECT pg_get_functiondef(p.oid) INTO v_after FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;
    IF position(v_new IN v_after) > 0 OR position(v_old IN v_after) = 0 THEN
      RAISE EXCEPTION '1171 rollback: public.% still answers with a code after the revert. Nothing changed.', v_fn;
    END IF;
    RAISE NOTICE '1171 rollback: % answers ok = true again', v_fn;
  END LOOP;
END
$revert$;

DO $post$
DECLARE
  v_def text;
  v_coded constant text := $q$'code', 'CAPTAIN_INSURANCE_OFF'$q$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'driver_accept_batch';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1171 rollback: public.driver_accept_batch is missing, so this postcheck cannot report that its body survived - there is no body to read. Nothing changed.';
  END IF;
  IF position($q$<> 'cancelled'$q$ IN v_def) = 0 THEN
    RAISE EXCEPTION '1171 rollback: driver_accept_batch no longer skips cancelled orders - 907''s filter is gone, and this rollback must not be the reason.';
  END IF;
  IF position(v_coded IN v_def) > 0 THEN
    RAISE EXCEPTION '1171 rollback: driver_accept_batch still carries the coded refusal.';
  END IF;

  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'admin_settle_from_insurance';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1171 rollback: public.admin_settle_from_insurance is missing, so this postcheck cannot report that its body survived - there is no body to read. Nothing changed.';
  END IF;
  IF position('_749_obligation_payer_region' IN v_def) = 0 THEN
    RAISE EXCEPTION '1171 rollback: admin_settle_from_insurance no longer calls _749_obligation_payer_region - 908''s fix is gone, and this rollback must not be the reason.';
  END IF;
  IF position(v_coded IN v_def) > 0 THEN
    RAISE EXCEPTION '1171 rollback: admin_settle_from_insurance still carries the coded refusal.';
  END IF;
  RAISE NOTICE '1171 rollback: the five success refusals are back; 907''s cancelled filter and 908''s payer-region call are intact';
END
$post$;
