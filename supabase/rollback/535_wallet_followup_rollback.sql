-- Rollback for 535. Keeps the new columns and the index (no data loss). Restores the 533 functions.
DROP FUNCTION IF EXISTS public.my_pending_handoffs();
DROP FUNCTION IF EXISTS public.owner_set_wallet_payee(text);
DROP FUNCTION IF EXISTS public.owner_get_wallet_payee();
DROP FUNCTION IF EXISTS public.merchant_request_commission_topup(numeric, text, text, uuid, text);
CREATE OR REPLACE FUNCTION public.merchant_wallet_status(p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_m uuid; v_code text; v_state jsonb;
BEGIN
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  v_state := public._merchant_lock_state(v_m);
  RETURN jsonb_build_object('ok', true, 'merchant_id', v_m, 'currency', 'EGP', 'status', v_state,
    'ledger', COALESCE((SELECT jsonb_agg(jsonb_build_object('kind', kind, 'order_ref', left(order_id::text, 8),
        'amount', amount, 'balance_after', balance_after, 'created_at', created_at) ORDER BY id DESC)
      FROM (SELECT * FROM public.merchant_commission_ledger WHERE merchant_id = v_m ORDER BY id DESC LIMIT 100) t), '[]'::jsonb),
    'topups', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', id, 'amount', amount, 'status', status, 'created_at', created_at) ORDER BY created_at DESC)
      FROM (SELECT * FROM public.merchant_commission_topups WHERE merchant_id = v_m ORDER BY created_at DESC LIMIT 20) t), '[]'::jsonb));
END;
$function$;
CREATE OR REPLACE FUNCTION public.merchant_request_commission_topup(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL, p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_m uuid; v_code text; v_id uuid;
BEGIN
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_proof_path IS NOT NULL AND p_proof_path <> '' AND split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  PERFORM 1 FROM public.merchants WHERE id = v_m FOR UPDATE;
  IF (SELECT count(*) FROM public.merchant_commission_topups WHERE merchant_id = v_m AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.merchant_commission_topups (merchant_id, amount, reference, proof_path, requested_by)
  VALUES (v_m, round(p_amount, 2), left(p_reference, 120), left(p_proof_path, 300), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن رصيد عمولة من تاجر', 'تاجر طلب شحن رصيد العمولة ' || round(p_amount, 2)::text || ' جنيه.',
         'commission_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_wallet_status(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_wallet_status(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.merchant_request_commission_topup(numeric, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_request_commission_topup(numeric, text, text, uuid) TO authenticated;
