-- 1429: the three 749 settlement top-up doors refuse an amount that is not
-- exact to the piastre.
--
-- WHAT WAS WRONG. driver_request_commission_topup (749 body, line 978),
-- driver_insurance_topup_request (749 body, line 1609) and
-- merchant_insurance_topup_request (749 body, line 2722) checked only
-- NULL / <= 0 / > 1000000, then stored round(p_amount, 2) and notified the
-- owner with the rounded figure. A request for 10.999 was stored as 11.00 -
-- above what the requester wrote and above the proof they uploaded - 10.994
-- became 10.99, 0.005 became 0.01, and 0.004 passed the > 0 check then
-- rounded to 0.00 and hit the amount CHECK as a raw constraint error instead
-- of INVALID_AMOUNT. The insurance doors also ran their below-minimum check
-- on the rounded figure, so a request could clear the minimum on money the
-- requester never wrote. No later migration redefines any of the three: 853
-- names the insurance doors in its header and adds an insert trigger on
-- their tables, and replaces no 749 function. 749 itself is below the
-- production line (1422) and is not edited; this file carries the fix.
--
-- THE POLICY IS ALREADY SETTLED. The approval door (544,
-- admin_review_commission_topup) refuses an approved amount where
-- round(amount, 2) <> amount with INVALID_AMOUNT, and 1425 (#2219) extended
-- reject-don't-round to merchant_request_commission_topup and
-- owner_adjust_commission_account. This file extends the same rule to the
-- three remaining top-up request doors: reject, never round. Money stops
-- loudly; it is not edited silently.
--
-- NaN and infinities are refused in the same predicate, mirroring 1425:
-- every comparison against NaN is false in the old guard, so NaN passed it,
-- and round() on an infinity is not a money amount either.
--
-- Bodies are the 749 bodies verbatim except the amount guard and the
-- removal of the now-redundant round() calls. Grants are re-asserted
-- unchanged (749 grant block: REVOKE ALL FROM PUBLIC, anon; GRANT EXECUTE
-- TO authenticated). No idempotency key exists on these three doors and
-- none is added; the pending-request cap and proof checks are untouched.
-- Issue: #2240.
-- Test: supabase/tests/1429_settlement_topup_doors_reject_unrounded_amount_test.sql

CREATE OR REPLACE FUNCTION public.driver_request_commission_topup(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid; v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  IF p_amount IS NULL OR p_amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR p_amount <= 0 OR p_amount > 1000000 OR round(p_amount, 2) <> p_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_proof_path IS NULL OR btrim(p_proof_path) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROOF_REQUIRED');
  END IF;
  IF split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  PERFORM 1 FROM public.drivers WHERE id = v_d FOR UPDATE;
  IF (SELECT count(*) FROM public.driver_commission_topups WHERE driver_id = v_d AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.driver_commission_topups (driver_id, amount, reference, proof_path, requested_by)
  VALUES (v_d, p_amount, left(p_reference, 120), left(p_proof_path, 300), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن رصيد عمولة من كابتن', 'كابتن طلب شحن رصيد العمولة ' || p_amount::text || ' جنيه.',
         'commission_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_insurance_topup_request(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid; v_id uuid; v_min numeric; v_bal numeric;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  IF p_amount IS NULL OR p_amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR p_amount <= 0 OR p_amount > 1000000 OR round(p_amount, 2) <> p_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_proof_path IS NULL OR btrim(p_proof_path) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROOF_REQUIRED');
  END IF;
  IF split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  SELECT captain_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  v_min := COALESCE(v_min, 500);
  SELECT COALESCE(balance, 0) INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id = v_d;
  IF COALESCE(v_bal, 0) + p_amount < v_min THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_BELOW_MINIMUM', 'minimum', v_min);
  END IF;
  IF (SELECT count(*) FROM public.driver_insurance_topups WHERE driver_id = v_d AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.driver_insurance_topups (driver_id, amount, reference, proof_path, requested_by)
  VALUES (v_d, p_amount, left(p_reference, 120), left(p_proof_path, 300), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن فلوس تأمين من كابتن', 'كابتن طلب شحن فلوس التأمين ' || p_amount::text || ' جنيه.',
         'insurance_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_insurance_topup_request(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_id uuid; v_min numeric; v_bal numeric;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  IF p_amount IS NULL OR p_amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR p_amount <= 0 OR p_amount > 1000000 OR round(p_amount, 2) <> p_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_proof_path IS NULL OR btrim(p_proof_path) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROOF_REQUIRED');
  END IF;
  IF split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  SELECT merchant_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  v_min := COALESCE(v_min, 200);
  SELECT COALESCE(balance, 0) INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = v_m;
  IF COALESCE(v_bal, 0) + p_amount < v_min THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_BELOW_MINIMUM', 'minimum', v_min);
  END IF;
  IF (SELECT count(*) FROM public.merchant_insurance_topups WHERE merchant_id = v_m AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.merchant_insurance_topups (merchant_id, amount, reference, proof_path, requested_by)
  VALUES (v_m, p_amount, left(p_reference, 120), left(p_proof_path, 300), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن تأمين تاجر', 'تاجر طلب شحن فلوس التأمين ' || p_amount::text || ' جنيه.',
         'insurance_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['driver_request_commission_topup(numeric,text,text)',
    'driver_insurance_topup_request(numeric,text,text)',
    'merchant_insurance_topup_request(numeric,text,text)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated', f);
  END LOOP;
END $$;
