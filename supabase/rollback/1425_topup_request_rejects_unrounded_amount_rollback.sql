-- 1425_topup_request_rejects_unrounded_amount_rollback.sql
--
-- Puts the two doors back the way 535 and 533 left them: merchant_request_commission_topup to its 535 body,
-- owner_adjust_commission_account to its 533 body, both verbatim, so the rollback restores what the migration
-- replaced rather than a reconstruction of it.
--
-- WHAT IT UNDOES: the refusal of an amount that is not exact to the piastre. After this, a request for 10.999
-- is stored as 11.00 again and the owner is notified with the rounded figure. That is the defect 1425 exists
-- to remove, and it is what a rollback puts back - deliberately, because that is the state it restores.
--
-- The record is written only when the post-state is the one this rollback installs: neither body carries the
-- exact-to-the-piastre clause.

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

CREATE OR REPLACE FUNCTION public.owner_adjust_commission_account(p_merchant_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_new numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_amount IS NULL OR p_amount = 0 OR abs(p_amount) > 1000000 OR char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_merchant_id) THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_new := public._mwallet_post(p_merchant_id, 'adjust', round(p_amount, 2), NULL, left(btrim(p_reason), 300), auth.uid());
  RETURN jsonb_build_object('ok', true, 'balance', v_new);
END;
$function$;

-- The record.
DO $record$
DECLARE v_a text; v_b text;
BEGIN
  v_a := pg_get_functiondef('public.merchant_request_commission_topup(numeric,text,text,uuid,text)'::regprocedure);
  v_b := pg_get_functiondef('public.owner_adjust_commission_account(uuid,numeric,text)'::regprocedure);
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL
     AND position('round(p_amount, 2) <> p_amount' in v_a) = 0
     AND position('round(p_amount, 2) <> p_amount' in v_b) = 0
  THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1425', 'rolled back 1425: neither commission top-up door refuses an unrounded amount any more, so a request for 10.999 is stored as 11.00 and notified with the rounded figure. That is the silent edit the migration removed')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
