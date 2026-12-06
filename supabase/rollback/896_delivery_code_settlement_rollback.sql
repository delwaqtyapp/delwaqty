-- Rollback for 896: the delivery code consumes and penalises again, and settles
-- nothing, which is what it did before 896.
--
-- WHAT IT UNDOES, AND WHAT IT DELIBERATELY LEAVES. Two things are restored and
-- two are dropped, and the confirm_handoff splice is reversed rather than the
-- body rewritten. That distinction is the point of this file: 894 put a
-- settlement hook inside confirm_handoff and 907 rewrote the insurance release
-- line inside that same block. Rewriting the body from a stored pre-896 copy
-- would delete both and call it a successful rollback. So the splice 896 added
-- is removed by exact inverse replacement, and 894's and 907's text is asserted
-- to still be there afterwards.
--
-- The one function restored from a stored copy is captain_confirm_delivery_code,
-- because 896 replaced it whole and nothing after 896 touches it: the only two
-- definitions in the tree are 749_settlement_fix.sql:3471 and 896. Its text is
-- copied here verbatim from 749, and the restored body's md5(prosrc) is pinned
-- at
-- 627d4d2a20732ae05ee07b47d4f15d92
-- The rollback refuses to finish unless the installed body hashes to that.
--
-- WHAT IT CANNOT DO. delivery_code_attempts and delivery_code_locked_until are
-- dropped and their values are gone. That is the only data this file loses: a
-- count of wrong code entries and a lock expiry, both describing behaviour that
-- stops existing with the columns. No money is in either column.
--
-- ORDER. The columns go last, after the body that reads them is gone. Reverse
-- this after 907 if 907 is applied, and before 894. If 913 is applied it
-- replaces confirm_handoff's body whole, so the splice 896 made is no longer
-- there to reverse and this file refuses by name rather than guessing.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

-- ─── 0. guards ──────────────────────────────────────────────────────────────
DO $rb896_guard$
DECLARE
  v_co text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_n int;
BEGIN
  IF position('driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE' in v_co) > 0 THEN
    v_n := (length(v_co) - length(replace(v_co, $rb896_b$    IF v_ob_id IS NOT NULL THEN
      IF v_drv IS NOT NULL THEN
        PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE;
      END IF;
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);$rb896_b$, ''))) / length($rb896_b$    IF v_ob_id IS NOT NULL THEN
      IF v_drv IS NOT NULL THEN
        PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE;
      END IF;
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);$rb896_b$);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '896 rollback: the confirm_handoff splice was found % times, expected exactly once. If 913 is applied it replaces this body whole - reverse 913 first.', v_n;
    END IF;
  ELSE
    RAISE NOTICE '896 rollback: confirm_handoff carries no 896 splice';
  END IF;
  RAISE NOTICE '896 rollback pre-image: captain_confirm_delivery_code md5(prosrc)=% len=%',
    md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure)),
    length((SELECT prosrc FROM pg_proc WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure));
END
$rb896_guard$;

-- ─── 1. the confirm_handoff splice is reversed, not rewritten ───────
DO $rb896_handoff$
DECLARE
  v_def text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
BEGIN
  IF (length(v_def) - length(replace(v_def, $rb896_b2$    IF v_ob_id IS NOT NULL THEN
      IF v_drv IS NOT NULL THEN
        PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE;
      END IF;
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);$rb896_b2$, ''))) / length($rb896_b2$    IF v_ob_id IS NOT NULL THEN
      IF v_drv IS NOT NULL THEN
        PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE;
      END IF;
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);$rb896_b2$) = 0 THEN
    RAISE NOTICE '896 rollback: confirm_handoff already reversed';
    RETURN;
  END IF;
  EXECUTE replace(v_def, $rb896_b3$    IF v_ob_id IS NOT NULL THEN
      IF v_drv IS NOT NULL THEN
        PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE;
      END IF;
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);$rb896_b3$, $rb896_a2$    IF v_ob_id IS NOT NULL THEN
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);$rb896_a2$);
END
$rb896_handoff$;

-- ─── 2. the delivery-code body goes back to 749's text, verbatim ────────
CREATE OR REPLACE FUNCTION public.captain_confirm_delivery_code(p_order_id uuid, p_code text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_d uuid; v_scanned boolean; v_m_user uuid; v_d_user uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, user_id INTO v_d, v_d_user FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF o.delivery_code IS NULL OR o.delivery_code <> btrim(COALESCE(p_code, '')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CODE');
  END IF;
  IF o.delivery_code_used_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CODE_ALREADY_USED');
  END IF;
  UPDATE public.orders SET delivery_code_used_at = now() WHERE id = p_order_id;
  -- Penalty: no trip-start scan for this batch.
  v_scanned := false;
  IF o.batch_id IS NOT NULL THEN
    v_scanned := EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                          WHERE batch_id = o.batch_id AND used_at IS NOT NULL);
  END IF;
  -- The charge itself lives in _749_no_scan_penalty, shared with the two ride
  -- completion routes: confirming the code is not the only way a delivery
  -- closes, and the photo route never reaches this function. penalty_applied
  -- keeps its meaning — a penalty is due for this order — whether or not this
  -- call was the one that charged it.
  IF o.batch_id IS NOT NULL AND NOT v_scanned THEN
    PERFORM public._749_no_scan_penalty(p_order_id);
  END IF;
  RETURN jsonb_build_object('ok', true, 'penalty_applied', (o.batch_id IS NOT NULL AND NOT v_scanned));
END;
$function$;

-- ─── 3. the lock message helper is unreferenced now ─────────────────────
DROP FUNCTION IF EXISTS public._896_lock_message_ar(integer);

-- ─── 4. the two columns the restored body does not read ─────────────────
ALTER TABLE public.orders DROP COLUMN IF EXISTS delivery_code_locked_until;
ALTER TABLE public.orders DROP COLUMN IF EXISTS delivery_code_attempts;

-- ─── 5. postcheck ───────────────────────────────────────────────────────
DO $rb896_check$
DECLARE
  v_md5 text;
  v_co text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_bad text[] := ARRAY[]::text[];
BEGIN
  SELECT md5(prosrc) INTO v_md5
    FROM pg_proc WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '627d4d2a20732ae05ee07b47d4f15d92' THEN
    v_bad := array_append(v_bad,
      'the restored delivery-code body hashes to ' || COALESCE(v_md5, 'null') || ', not the pinned 627d4d2a20732ae05ee07b47d4f15d92');
  END IF;
  IF position('handoff_confirmed' in v_co) = 0 THEN
    v_bad := array_append(v_bad, '894''s handoff settlement is gone from confirm_handoff, which this rollback must not remove');
  END IF;
  IF position('rr.driver_id FROM public.driver_insurance_reservations rr' in v_co) = 0 THEN
    v_bad := array_append(v_bad, '907''s insurance release line is gone from confirm_handoff, which this rollback must not remove');
  END IF;
  IF position('driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE' in v_co) > 0 THEN
    v_bad := array_append(v_bad, 'the 896 insurance account lock survived');
  END IF;
  IF to_regprocedure('public._896_lock_message_ar(integer)') IS NOT NULL THEN
    v_bad := array_append(v_bad, '_896_lock_message_ar survived');
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'orders'
                AND column_name IN ('delivery_code_attempts', 'delivery_code_locked_until')) THEN
    v_bad := array_append(v_bad, 'an orders delivery-code column survived');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '896 rollback postcheck: %', array_to_string(v_bad, '; ');
  END IF;
  RAISE NOTICE '896 rollback post-image: captain_confirm_delivery_code md5(prosrc)=% (pinned)', v_md5;
  RAISE NOTICE '896 rollback: done';
END
$rb896_check$;
