-- Rollback for 1014: the delivery-policy save goes back to six arguments and
-- can no longer clear a field.
--
-- Roll this back BEFORE rolling 969 back: 969's rollback drops the 6-arg
-- signature this file recreates, and its postcondition only looks for that one.
--
-- A client that sends p_clear_fields only sends it when a field was cleared, so
-- a save without a clear still works against the restored function. A save WITH
-- a clear fails with "function not found" instead of half-applying. Retire or
-- revert that build first if admins are clearing fields.
--
-- House rule: before dropping a function, look for anything whose body still
-- names it. DROP FUNCTION succeeds silently when a caller remains, because
-- pg_proc.prosrc records no dependency. If a caller is found, this rollback
-- prints it and aborts instead of dropping.
DO $rb_nnn_pre$
DECLARE
  v_callers text;
  v_count int;
BEGIN
  SELECT count(*),
         string_agg(format('%I.%I(%s)', n.nspname, p.proname,
                           pg_get_function_identity_arguments(p.oid)),
                    E'\n  ' ORDER BY n.nspname, p.proname)
    INTO v_count, v_callers
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE p.prosrc ILIKE '%admin_save_merchant_delivery_policy%'
    AND NOT (n.nspname = 'public' AND p.proname = 'admin_save_merchant_delivery_policy');
  IF v_count > 0 THEN
    RAISE EXCEPTION E'rollback 1014 abort: % function(s) still reference admin_save_merchant_delivery_policy; not dropping.\nCallers found:\n  %\nRevert those callers first, then re-run this rollback.',
      v_count, v_callers;
  END IF;
END
$rb_nnn_pre$;

DROP FUNCTION IF EXISTS public.admin_save_merchant_delivery_policy(uuid, text, numeric, numeric, integer, text, text[]);

-- The 969 body, restored verbatim.
CREATE OR REPLACE FUNCTION public.admin_save_merchant_delivery_policy(
  p_merchant_id uuid,
  p_fulfillment_type text DEFAULT NULL,
  p_delivery_fee numeric DEFAULT NULL,
  p_min_order numeric DEFAULT NULL,
  p_delivery_time_min integer DEFAULT NULL,
  p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old public.merchants%ROWTYPE;
  v_new public.merchants%ROWTYPE;
  v_has_policy boolean := p_delivery_fee IS NOT NULL OR p_min_order IS NOT NULL OR p_delivery_time_min IS NOT NULL;
  v_reason text := NULLIF(btrim(p_reason), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_fulfillment_type IS NULL AND NOT v_has_policy THEN
    RAISE EXCEPTION 'Nothing to change';
  END IF;
  IF p_fulfillment_type IS NOT NULL AND p_fulfillment_type NOT IN ('delivery', 'shipping') THEN
    RAISE EXCEPTION 'Invalid fulfillment type';
  END IF;
  IF p_delivery_fee IS NOT NULL AND (p_delivery_fee < 0 OR p_delivery_fee > 500) THEN
    RAISE EXCEPTION 'Delivery fee must be between 0 and 500';
  END IF;
  IF p_min_order IS NOT NULL AND (p_min_order < 0 OR p_min_order > 10000) THEN
    RAISE EXCEPTION 'Minimum order must be between 0 and 10000';
  END IF;
  IF p_delivery_time_min IS NOT NULL AND (p_delivery_time_min < 5 OR p_delivery_time_min > 240) THEN
    RAISE EXCEPTION 'Delivery time must be between 5 and 240 minutes';
  END IF;

  SELECT * INTO v_old FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;
  -- Same shape as the live 592 body after 652/655: write scope AND the row-level
  -- permission for the store's region. 673's type setter had only the scope; the
  -- combined save takes the stricter of the two for both halves.
  IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN
    RAISE EXCEPTION 'Outside authorized region';
  END IF;

  UPDATE public.merchants
     SET fulfillment_type  = COALESCE(p_fulfillment_type, fulfillment_type),
         delivery_fee      = COALESCE(p_delivery_fee, delivery_fee),
         min_order         = COALESCE(p_min_order, min_order),
         delivery_time_min = COALESCE(p_delivery_time_min, delivery_time_min),
         updated_at        = now()
   WHERE id = p_merchant_id
   RETURNING * INTO v_new;

  IF p_fulfillment_type IS NOT NULL THEN
    PERFORM public.log_admin_action(
      'MERCHANT_FULFILLMENT_TYPE_UPDATE', 'merchants', p_merchant_id::text,
      jsonb_build_object('fulfillment_type', v_old.fulfillment_type),
      jsonb_build_object('fulfillment_type', v_new.fulfillment_type),
      v_reason, NULL);
  END IF;
  IF v_has_policy THEN
    PERFORM public.log_admin_action(
      'MERCHANT_DELIVERY_POLICY_UPDATE', 'merchants', p_merchant_id::text,
      jsonb_build_object('delivery_fee', v_old.delivery_fee, 'min_order', v_old.min_order, 'delivery_time_min', v_old.delivery_time_min),
      jsonb_build_object('delivery_fee', v_new.delivery_fee, 'min_order', v_new.min_order, 'delivery_time_min', v_new.delivery_time_min),
      v_reason, NULL);
  END IF;

  RETURN jsonb_build_object(
    'fulfillment_type', v_new.fulfillment_type,
    'delivery_fee', v_new.delivery_fee,
    'min_order', v_new.min_order,
    'delivery_time_min', v_new.delivery_time_min);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_save_merchant_delivery_policy(uuid, text, numeric, numeric, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_save_merchant_delivery_policy(uuid, text, numeric, numeric, integer, text) TO authenticated, service_role;

DO $rb_nnn$
BEGIN
  IF to_regprocedure('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])') IS NOT NULL THEN
    RAISE EXCEPTION 'rollback 1014 verify: the 7-arg signature is still present';
  END IF;
  IF to_regprocedure('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text)') IS NULL THEN
    RAISE EXCEPTION 'rollback 1014 verify: the 6-arg signature was not restored';
  END IF;
  IF has_function_privilege('anon','public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text)','EXECUTE') THEN
    RAISE EXCEPTION 'rollback 1014 verify: anon can execute the restored signature';
  END IF;
  IF NOT has_function_privilege('authenticated','public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text)','EXECUTE') THEN
    RAISE EXCEPTION 'rollback 1014 verify: authenticated cannot execute the restored signature';
  END IF;
END
$rb_nnn$;
