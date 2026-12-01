-- 569: merchant_set_settlement_model no longer picks an arbitrary merchant.
--
-- The 1-arg form read the caller's first merchant (LIMIT 1) and gated the
-- unpaid-balance check on that one merchant only, so an owner with two
-- merchants could switch the model on one with the other's debt unchecked and
-- never reach the second. Now:
--   * merchant_set_settlement_model(p_model)               applies to ALL the
--     caller's merchants, all or nothing: any merchant with an unpaid balance
--     blocks a switch to 'direct' (UNPAID_BALANCE, with that merchant id).
--   * merchant_set_settlement_model(p_model, p_merchant_id) applies to one
--     merchant the caller owns (NO_MERCHANT otherwise), same per-merchant gate.
-- No app caller exists in lib/ (checked), so the 1-arg contract is kept.
--
-- A0: the old 1-arg body must still contain the LIMIT 1 anchor exactly once
-- (or the patch already be applied).

DO $do$
DECLARE
  v_oid oid := to_regprocedure('public.merchant_set_settlement_model(text)');
  v_def text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '569 A0: merchant_set_settlement_model(text) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 569' in v_def) > 0 THEN
    RAISE NOTICE '569: already applied';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, 'owner_user_id = auth.uid() LIMIT 1', ''))) / length('owner_user_id = auth.uid() LIMIT 1') <> 1 THEN
    RAISE EXCEPTION '569 A0: body drifted (LIMIT 1 anchor not exactly once); md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid) THEN
    RAISE EXCEPTION '569 A0: not SECURITY DEFINER';
  END IF;
END $do$;

CREATE OR REPLACE FUNCTION public.merchant_set_settlement_model(p_model text, p_merchant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ids uuid[];
  v_id uuid;
  v_model text;
  v_balance numeric;
  v_n int := 0;
BEGIN -- 569
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_model IS NULL OR p_model NOT IN ('platform','direct') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_MODEL');
  END IF;
  SELECT array_agg(m.id ORDER BY m.id) INTO v_ids
    FROM public.merchants m
   WHERE m.owner_user_id = auth.uid()
     AND (p_merchant_id IS NULL OR m.id = p_merchant_id);
  IF v_ids IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
  END IF;
  -- lock every target row in a stable order, then gate each one
  FOREACH v_id IN ARRAY v_ids LOOP
    SELECT settlement_model INTO v_model FROM public.merchants WHERE id = v_id FOR UPDATE;
    IF p_model = 'direct' AND v_model IS DISTINCT FROM 'direct' THEN
      SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
        INTO v_balance
        FROM public.merchant_ledger WHERE merchant_id = v_id;
      IF v_balance > 0 THEN
        RETURN jsonb_build_object('ok', false, 'code', 'UNPAID_BALANCE',
                                  'merchant_id', v_id, 'balance', v_balance);
      END IF;
    END IF;
  END LOOP;
  UPDATE public.merchants SET settlement_model = p_model, updated_at = now()
   WHERE id = ANY(v_ids);
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN jsonb_build_object('ok', true, 'model', p_model, 'merchants', v_n);
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_set_settlement_model(p_model text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public.merchant_set_settlement_model(p_model, NULL::uuid); -- 569
$function$;

REVOKE ALL ON FUNCTION public.merchant_set_settlement_model(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_set_settlement_model(text, uuid) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.merchant_set_settlement_model(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_set_settlement_model(text) TO authenticated, service_role;

DO $do$
BEGIN
  IF has_function_privilege('anon', 'public.merchant_set_settlement_model(text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.merchant_set_settlement_model(text,uuid)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.merchant_set_settlement_model(text)', 'EXECUTE') THEN
    RAISE EXCEPTION '569: execute posture wrong';
  END IF;
END $do$;
