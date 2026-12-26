-- 1425: commission top-up doors refuse an amount that is not exact to the piastre.
--
-- WHAT WAS WRONG. merchant_request_commission_topup (535 body) checked only
-- NULL / <= 0 / > 1000000, then stored round(p_amount, 2) and notified the owner
-- with the rounded figure. A request for 10.999 was stored as 11.00 - raising the
-- approval cap above what the merchant wrote - 10.994 became 10.99, 0.005 became
-- 0.01, and 0.004 passed the > 0 check then rounded to 0.00 and hit the amount > 0
-- CHECK as a raw constraint error instead of INVALID_AMOUNT. The reply never
-- disclosed the stored amount, so the rounding was silent from both sides.
-- owner_adjust_commission_account (533 body) rounded the same way in the audited
-- manual adjust.
--
-- THE POLICY IS ALREADY SETTLED. The approval door (544, admin_review_commission_topup)
-- refuses an approved amount where round(amount, 2) <> amount with INVALID_AMOUNT.
-- This file extends that same rule to the request door and the owner adjust door:
-- reject, never round. Money stops loudly; it is not edited silently.
--
-- NaN and infinities are refused in the same predicate: every comparison against
-- NaN is false in the old guard, so NaN passed it, and round() on an infinity is
-- not a money amount either (same predicate shape as 1389).
--
-- Bodies are the 535 / 533 bodies verbatim except the amount guard and the removal
-- of the now-redundant round() calls. Grants are re-asserted unchanged.
-- Test: supabase/tests/1425_topup_request_rejects_unrounded_amount_test.sql

CREATE OR REPLACE FUNCTION public.merchant_request_commission_topup(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL, p_merchant_id uuid DEFAULT NULL, p_idempotency_key text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_m uuid; v_code text; v_id uuid; v_key text := NULLIF(btrim(COALESCE(p_idempotency_key, '')), '');
BEGIN
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  IF p_amount IS NULL OR p_amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR p_amount <= 0 OR p_amount > 1000000 OR round(p_amount, 2) <> p_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF v_key IS NOT NULL AND char_length(v_key) NOT BETWEEN 8 AND 64 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_KEY');
  END IF;
  IF p_proof_path IS NOT NULL AND p_proof_path <> '' AND split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  PERFORM 1 FROM public.merchants WHERE id = v_m FOR UPDATE;
  IF v_key IS NOT NULL THEN
    SELECT id INTO v_id FROM public.merchant_commission_topups WHERE merchant_id = v_m AND idempotency_key = v_key;
    IF v_id IS NOT NULL THEN RETURN jsonb_build_object('ok', true, 'id', v_id, 'duplicate', true); END IF;
  END IF;
  IF (SELECT count(*) FROM public.merchant_commission_topups WHERE merchant_id = v_m AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.merchant_commission_topups (merchant_id, amount, reference, proof_path, requested_by, idempotency_key)
  VALUES (v_m, p_amount, left(p_reference, 120), left(p_proof_path, 300), auth.uid(), v_key)
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن رصيد عمولة من تاجر', 'تاجر طلب شحن رصيد العمولة ' || p_amount::text || ' جنيه.',
         'commission_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_adjust_commission_account(p_merchant_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_new numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_amount IS NULL OR p_amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR p_amount = 0 OR abs(p_amount) > 1000000 OR round(p_amount, 2) <> p_amount
     OR char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_merchant_id) THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_new := public._mwallet_post(p_merchant_id, 'adjust', p_amount, NULL, left(btrim(p_reason), 300), auth.uid());
  RETURN jsonb_build_object('ok', true, 'balance', v_new);
END;
$function$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['merchant_request_commission_topup(numeric,text,text,uuid,text)',
    'owner_adjust_commission_account(uuid,numeric,text)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated', f);
  END LOOP;
END $$;
