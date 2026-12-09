-- 1235: the two merchant-side insurance refusals stop reporting success, and keep the flag.
--
-- WHY. Two settlement paths answer "insurance is off" with
-- jsonb_build_object('ok', true, 'insurance_disabled', true): the caller is told the call
-- succeeded while nothing was reserved, charged or settled. A till that reads ok cannot tell
-- that answer from a completed settlement. This file turns both into ok = false with
-- 'code', 'MERCHANT_INSURANCE_OFF', so the app throws instead of reporting a settlement that
-- did not happen. It is not an exception on the server side: _ok() on the client tests
-- ok <> true, so a raised error would be a different contract, not the same fix.
--
-- IT ADDS THE CODE, IT DOES NOT DROP THE FLAG. 1227 landed the merchant switch, and its test
-- (supabase/tests/1227_two_insurance_switches_test.sql, the "captain on / merchant off" case)
-- asserts that a merchant refund refused by the switch answers insurance_disabled = true, read
-- with COALESCE((v->>'insurance_disabled')::boolean, false) - so a refusal carrying only a code
-- reads there as false and the test fails. This file runs after 1227, so replacing the flag
-- would overwrite a contract master already holds, which is the same defect as a rewrite that
-- silently reverts another migration's patch. The refusal therefore carries all three:
-- ok = false, insurance_disabled = true, and 'code', 'MERCHANT_INSURANCE_OFF'. A caller that
-- reads ok stops being told a settlement happened, a caller that reads the flag still finds it,
-- and the code is the thing the app can act on.
--
-- WHAT THIS FILE IS NOT, AND WHY IT IS ONLY TWO FUNCTIONS.
--   1171_money_refusals_stop_reporting_success already rewrites the refusal line in five
--   functions - admin_settle_customer_refusal, admin_settle_from_insurance,
--   driver_accept_batch, driver_reserve_for_order, merchant_accept_underinsured_captain -
--   and it is on master. This file deliberately does not touch those five, and the postcheck
--   at the end proves it did not: replacing the same line a second time is a syntax error,
--   not a second fix. A file covering all seven would have raced 1171.
--
-- WHY NOT 1172, AND WHY ITS NUMBER IS NOT USED HERE.
--   1172_merchant_refund_refusal_reports_failure exists on origin/fix/1172-merchant-refund-refusal
--   and PR #1322, and it covers one of these two. It is superseded by this file, and the reason
--   is mechanical rather than a preference: 1172 proves what it replaces by pinning md5(prosrc)
--   and its length against the body that 1170 installs, 1170 is the file that moves this guard
--   from _insurance_enabled() to _merchant_insurance_enabled(). Neither 921 nor 1170 is in the
--   tree, so 1172's fingerprint can never match a body no file installs, and its guard would
--   refuse forever. Its number is left dead rather than reused, so a reader who finds 1172 finds
--   the explanation instead of a gap. 1227 has since created the merchant switch, and that
--   changes nothing here: the body 1172 pins is still installed by no file in the tree.
--
--   What 1172 got right is kept: the same shape, ok = false with
--   'code', 'MERCHANT_INSURANCE_OFF', and the same discipline of proving what was replaced
--   rather than assuming it.
--
-- THE SWITCH MOVED UNDER THIS FILE, AND THE REWRITE DOES NOT DEPEND ON WHICH ONE IT IS.
-- When this file was written both bodies tested public._insurance_enabled(): there was one
-- switch and the money path read it. 1227_two_insurance_switches landed on master afterwards
-- and re-emitted BOTH of these functions, so each one now opens its insurance-off branch on
-- public._merchant_insurance_enabled(), the merchant switch the owner flips on its own. The
-- anchor this file rewrites is the return statement, not the condition above it; that line is
-- unchanged and still appears exactly once in each post-1227 body, so the rewrite lands where it
-- always did, and it now keys on the merchant switch - the one the merchant paths should read.
-- This paragraph said the opposite until the renumber to 1235, and a file whose own words
-- describe a master that no longer exists is the defect this correction removes.
--
-- Method: one line, in place, per function - the anchor is counted exactly once before the
-- write, the write is a replace() of that line only, and the body is re-read afterwards. The
-- whole body is never re-emitted, so a patch another migration made to the rest of it cannot
-- be undone here. The same reason 1171 gives for not re-emitting 925's bodies.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.
-- Rollback: rollback/1235_merchant_insurance_refusals_report_failure_rollback.sql.

DO $rewrite$
DECLARE
  v_fn text;
  v_def text;
  v_after text;
  v_n int;
  v_cnt int;
  v_old constant text := $q$RETURN jsonb_build_object('ok', true, 'insurance_disabled', true);$q$;
  v_new constant text := $q$RETURN jsonb_build_object('ok', false, 'insurance_disabled', true, 'code', 'MERCHANT_INSURANCE_OFF');$q$;
  v_fns constant text[] := ARRAY[
    'admin_settle_customer_refund_from_merchant_insurance',
    'merchant_accept_order_shortfall'];
BEGIN
  FOREACH v_fn IN ARRAY v_fns LOOP
    SELECT count(*) INTO v_cnt
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;
    IF v_cnt <> 1 THEN
      RAISE EXCEPTION '1235: public.% matches % functions, expected exactly one. Nothing changed.', v_fn, v_cnt;
    END IF;

    SELECT pg_get_functiondef(p.oid) INTO v_def
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;

    IF position(v_new IN v_def) > 0 THEN
      RAISE NOTICE '1235: % already refuses with a code, skipped', v_fn;
      CONTINUE;
    END IF;

    v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1235: the insurance-off refusal appears % times in public.%, expected exactly once. A rewrite that replaces nothing and a rewrite that replaces twice both look like success from a presence check, so nothing was changed.', v_n, v_fn;
    END IF;

    EXECUTE replace(v_def, v_old, v_new);

    SELECT pg_get_functiondef(p.oid) INTO v_after
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;
    IF position(v_old IN v_after) > 0 OR position(v_new IN v_after) = 0 THEN
      RAISE EXCEPTION '1235: public.% still carries the success refusal after the rewrite. Nothing changed.', v_fn;
    END IF;
  END LOOP;
END
$rewrite$;

-- Postcheck, in its own block: the two now answer with a code, and the five 1171 owns are
-- untouched by this file. Both halves are asserted, because a rewrite that replaced the wrong
-- line and a rewrite that replaced nothing are indistinguishable from a presence check.
DO $post$
DECLARE
  v_fn text;
  v_def text;
  v_ok constant text := $q$RETURN jsonb_build_object('ok', true, 'insurance_disabled', true);$q$;
  v_code constant text := $q$'code', 'MERCHANT_INSURANCE_OFF'$q$;
  v_fns constant text[] := ARRAY[
    'admin_settle_customer_refund_from_merchant_insurance',
    'merchant_accept_order_shortfall'];
  v_untouched constant text[] := ARRAY[
    'admin_settle_customer_refusal',
    'admin_settle_from_insurance',
    'driver_accept_batch',
    'driver_reserve_for_order',
    'merchant_accept_underinsured_captain'];
BEGIN
  FOREACH v_fn IN ARRAY v_fns LOOP
    SELECT pg_get_functiondef(p.oid) INTO v_def
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;
    IF v_def IS NULL THEN
      RAISE EXCEPTION '1235 postcheck: public.% is missing', v_fn;
    END IF;
    IF position(v_code IN v_def) = 0 THEN
      RAISE EXCEPTION '1235 postcheck: public.% does not answer with MERCHANT_INSURANCE_OFF', v_fn;
    END IF;
    IF position(v_ok IN v_def) > 0 THEN
      RAISE EXCEPTION '1235 postcheck: public.% still reports ok = true when insurance is off', v_fn;
    END IF;
  END LOOP;

  FOREACH v_fn IN ARRAY v_untouched LOOP
    SELECT pg_get_functiondef(p.oid) INTO v_def
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;
    IF v_def IS NULL THEN
      RAISE EXCEPTION '1235 postcheck: public.% is missing - 1171 owns it and it should be there', v_fn;
    END IF;
    IF position('MERCHANT_INSURANCE_OFF' IN v_def) > 0 THEN
      RAISE EXCEPTION '1235 postcheck: public.% carries MERCHANT_INSURANCE_OFF - this file touched a function 1171 owns', v_fn;
    END IF;
  END LOOP;

  RAISE NOTICE '1235: two merchant refusals now answer ok = false with MERCHANT_INSURANCE_OFF; the five 1171 owns are untouched';
END
$post$;
