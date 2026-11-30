-- 535: merchant wallet follow-up (owner decisions via main, 21:58).
-- 1. Owner-set top-up payee, shown to merchants through merchant_wallet_status. The value lives only in
--    the owner-only settings row; nothing here contains a payee value, and the change log never stores it.
-- 2. Top-up requests get an optional client idempotency key (a retry returns the first request).
--    The 1,000,000 per-request cap already exists as a CHECK and in the RPC.
-- 3. my_pending_handoffs(): the caller's own open handoffs (driver or merchant owner), read-only.
ALTER TABLE public.merchant_wallet_settings ADD COLUMN IF NOT EXISTS topup_payee text CHECK (topup_payee IS NULL OR length(topup_payee) <= 120);
ALTER TABLE public.merchant_commission_topups ADD COLUMN IF NOT EXISTS idempotency_key text CHECK (idempotency_key IS NULL OR length(idempotency_key) BETWEEN 8 AND 64);
CREATE UNIQUE INDEX IF NOT EXISTS merchant_commission_topups_idem ON public.merchant_commission_topups (merchant_id, idempotency_key) WHERE idempotency_key IS NOT NULL;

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
    'payee', (SELECT NULLIF(btrim(topup_payee), '') FROM public.merchant_wallet_settings WHERE id = 1),
    'ledger', COALESCE((SELECT jsonb_agg(jsonb_build_object('kind', kind, 'order_ref', left(order_id::text, 8),
        'amount', amount, 'balance_after', balance_after, 'created_at', created_at) ORDER BY id DESC)
      FROM (SELECT * FROM public.merchant_commission_ledger WHERE merchant_id = v_m ORDER BY id DESC LIMIT 100) t), '[]'::jsonb),
    'topups', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', id, 'amount', amount, 'status', status, 'created_at', created_at) ORDER BY created_at DESC)
      FROM (SELECT * FROM public.merchant_commission_topups WHERE merchant_id = v_m ORDER BY created_at DESC LIMIT 20) t), '[]'::jsonb));
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_wallet_status(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_wallet_status(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.owner_set_wallet_payee(p_payee text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v text := NULLIF(btrim(COALESCE(p_payee, '')), '');
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF v IS NOT NULL AND char_length(v) > 120 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID'); END IF;
  UPDATE public.merchant_wallet_settings SET topup_payee = v, updated_by = auth.uid(), updated_at = now() WHERE id = 1;
  INSERT INTO public.merchant_wallet_changes (actor_id, area, detail) VALUES (auth.uid(), 'payee', jsonb_build_object('cleared', v IS NULL));
  RETURN jsonb_build_object('ok', true);
END;
$function$;
CREATE OR REPLACE FUNCTION public.owner_get_wallet_payee()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN jsonb_build_object('ok', true, 'payee', (SELECT topup_payee FROM public.merchant_wallet_settings WHERE id = 1));
END;
$function$;

DROP FUNCTION IF EXISTS public.merchant_request_commission_topup(numeric, text, text, uuid);
CREATE OR REPLACE FUNCTION public.merchant_request_commission_topup(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL, p_merchant_id uuid DEFAULT NULL, p_idempotency_key text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_m uuid; v_code text; v_id uuid; v_key text := NULLIF(btrim(COALESCE(p_idempotency_key, '')), '');
BEGIN
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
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
  VALUES (v_m, round(p_amount, 2), left(p_reference, 120), left(p_proof_path, 300), auth.uid(), v_key)
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن رصيد عمولة من تاجر', 'تاجر طلب شحن رصيد العمولة ' || round(p_amount, 2)::text || ' جنيه.',
         'commission_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.my_pending_handoffs()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  RETURN jsonb_build_object('ok', true, 'items', COALESCE((SELECT jsonb_agg(x ORDER BY (x->>'delivered_at') DESC) FROM (
    SELECT jsonb_build_object('order_id', h.order_id, 'order_ref', left(h.order_id::text, 8), 'amount', h.amount, 'state', h.state,
             'role', CASE WHEN d.user_id = v_uid THEN 'driver' ELSE 'merchant' END,
             'my_confirmed', CASE WHEN d.user_id = v_uid THEN h.driver_confirmed_at IS NOT NULL ELSE h.merchant_confirmed_at IS NOT NULL END,
             'delivered_at', h.delivered_at) AS x
      FROM public.direct_handoffs h
      LEFT JOIN public.drivers d ON d.id = h.driver_id
      LEFT JOIN public.merchants m ON m.id = h.merchant_id
     WHERE h.state NOT IN ('both_confirmed', 'resolved')
       AND (d.user_id = v_uid OR m.owner_user_id = v_uid)
     ORDER BY h.delivered_at DESC LIMIT 50) q), '[]'::jsonb));
END;
$function$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['owner_set_wallet_payee(text)','owner_get_wallet_payee()',
    'merchant_request_commission_topup(numeric,text,text,uuid,text)','my_pending_handoffs()'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated', f);
  END LOOP;
END $$;
