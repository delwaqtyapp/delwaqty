-- Rollback for 569: restore the original 1-arg body, drop the 2-arg overload.
CREATE OR REPLACE FUNCTION public.merchant_set_settlement_model(p_model text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant public.merchants%ROWTYPE;
  v_balance numeric;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_model NOT IN ('platform','direct') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_MODEL');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants
   WHERE owner_user_id = auth.uid() LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
  END IF;
  IF p_model = 'direct' AND v_merchant.settlement_model IS DISTINCT FROM 'direct' THEN
    SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
      INTO v_balance
      FROM public.merchant_ledger WHERE merchant_id = v_merchant.id;
    IF v_balance > 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'UNPAID_BALANCE', 'balance', v_balance);
    END IF;
  END IF;
  UPDATE public.merchants SET settlement_model = p_model, updated_at = now()
   WHERE id = v_merchant.id;
  RETURN jsonb_build_object('ok', true, 'model', p_model);
END;
$function$;
DROP FUNCTION IF EXISTS public.merchant_set_settlement_model(text, uuid);
REVOKE ALL ON FUNCTION public.merchant_set_settlement_model(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_set_settlement_model(text) TO authenticated, service_role;
