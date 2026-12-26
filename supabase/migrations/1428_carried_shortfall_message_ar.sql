-- 1428: the carried-shortfall refusal says why, in Arabic (#1532).
--
-- WHAT WAS BARE. captain_confirm_delivery_code refuses an order that
-- carries an open carried-shortfall obligation (1286's refusal,
-- carried to production by 1388) with
-- {ok:false, code:'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
-- settled:false} and nothing a captain can read. The same function's
-- LOCKED refusal carries message_ar (896's _896_lock_message_ar), so
-- a client that renders message_ar shows the lock reason and a blank
-- dialog for this one. No client in this repo calls the RPC yet
-- (measured 2026-12-26: zero callers in lib/), which is exactly why
-- the sentence belongs on the server now: every future captain
-- client inherits a non-blank refusal instead of re-deriving one.
--
-- WHAT THIS FILE DOES. One splice: the refusal gains message_ar
-- naming the debt (a carried shortfall from an earlier settlement)
-- and the two routes that can close it - the merchant remittance QR
-- or the merchant's own confirmation - then confirming by code.
-- Nothing else moves: the code, settled:false, the refusal's
-- position before the code is consumed, and every comparison in the
-- body are byte-identical outside the added line. The amount is
-- deliberately not in the sentence: the refusal is an EXISTS check
-- today, and turning it into a sum to print a figure would change
-- a money path's locking and reading shape for copy; the debt row
-- itself is what the QR and merchant-confirmation routes read.
--
-- Drafted at 1427; that number went to the pharmacy shop-type server
-- gate in the same lane after 1426 was taken by the debt-lock
-- re-cut of #2105, so this is 1428, the next free number.
--
-- The splice is pinned both ends (the 1397 pattern): pre-image
-- 7898/84d31e1742d5bb4819df901e5d6e7c68 is the post-1397 body,
-- re-derived from 1286's installed body plus 1397's two comparison
-- replacements and matching 1397's own published post-image pin;
-- the inverse replace must return it byte for byte. A body that is
-- neither image is refused by name.
--
-- Test: supabase/tests/1428_carried_shortfall_message_ar_test.sql
-- (failing-first: on the pre-1428 body the refusal has no
-- message_ar at all).
-- Rollback: supabase/rollback/1428_carried_shortfall_message_ar_rollback.sql
-- No top-level BEGIN/COMMIT: the applier wraps the batch.

DO $pre$
BEGIN
  IF to_regprocedure('public.captain_confirm_delivery_code(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1428 aborted: captain_confirm_delivery_code(uuid,text) is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public'
                    AND table_name = 'driver_obligations'
                    AND column_name = 'carried_at') THEN
    RAISE EXCEPTION '1428 aborted: driver_obligations.carried_at is missing - 1388 has not run, so the refusal this file annotates is not installed';
  END IF;
END
$pre$;

DO $apply$
DECLARE
  v_src text;
  v_def text;
  v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF length(v_src) = 8106 AND md5(v_src) = 'f2d19aa4008ffed9d9498edfba3b6d77' THEN
    RAISE NOTICE '1428: captain_confirm_delivery_code already carries the Arabic refusal';
  ELSIF length(v_src) = 7898 AND md5(v_src) = '84d31e1742d5bb4819df901e5d6e7c68' THEN
    v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
    IF (length(v_def) - length(replace(v_def, $o1$    RETURN jsonb_build_object('ok', false,
                              'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
                              'settled', false);$o1$, ''))) <> length($o1$    RETURN jsonb_build_object('ok', false,
                              'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
                              'settled', false);$o1$) THEN
      RAISE EXCEPTION '1428: the carried-shortfall refusal does not appear exactly once in captain_confirm_delivery_code - body drifted, read it before patching';
    END IF;
    v_new := replace(v_def,
      $o1$    RETURN jsonb_build_object('ok', false,
                              'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
                              'settled', false);$o1$,
      $n1$    RETURN jsonb_build_object('ok', false,
                              'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
                              'settled', false,
                              'message_ar', 'فيه عجز مرحّل على الطلب ده من تسوية سابقة، وكود التسليم ما يقدرش يقفله. اقفل العجز الأول بمسح QR تحويل التاجر أو بتأكيد التاجر نفسه، وبعدها أكّد التسليم بالكود.');$n1$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
    IF length(v_src) <> 8106 OR md5(v_src) <> 'f2d19aa4008ffed9d9498edfba3b6d77' THEN
      RAISE EXCEPTION '1428: captain_confirm_delivery_code did not take the Arabic refusal (found % / %)', length(v_src), md5(v_src);
    END IF;
    IF md5(replace(v_src,
      $n1$    RETURN jsonb_build_object('ok', false,
                              'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
                              'settled', false,
                              'message_ar', 'فيه عجز مرحّل على الطلب ده من تسوية سابقة، وكود التسليم ما يقدرش يقفله. اقفل العجز الأول بمسح QR تحويل التاجر أو بتأكيد التاجر نفسه، وبعدها أكّد التسليم بالكود.');$n1$,
      $o1$    RETURN jsonb_build_object('ok', false,
                              'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
                              'settled', false);$o1$)) <> '84d31e1742d5bb4819df901e5d6e7c68' THEN
      RAISE EXCEPTION '1428: the splice changed more than the refusal - the inverse replace does not return the pre-image';
    END IF;
  ELSE
    RAISE EXCEPTION '1428: captain_confirm_delivery_code is neither the pinned pre-image (7898/84d31e1742d5bb4819df901e5d6e7c68) nor the post-image; found % / %. Read the body before patching it', length(v_src), md5(v_src);
  END IF;
END
$apply$;
