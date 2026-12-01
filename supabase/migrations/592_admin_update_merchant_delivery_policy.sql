-- 592: admin RPC for a merchant's delivery policy (delivery fee, minimum order, delivery time).
-- Merchants cannot change these (merchants_guard_sensitive_fields); admins could only edit the raw row.
-- This adds a bounded, permission-gated, region-scoped, audited path. Nothing else is touched.
CREATE OR REPLACE FUNCTION public.admin_update_merchant_delivery_policy(
  p_merchant_id uuid,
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
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_delivery_fee IS NULL AND p_min_order IS NULL AND p_delivery_time_min IS NULL THEN
    RAISE EXCEPTION 'Nothing to change';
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
  -- owner and country admins pass; a region admin needs the store's region in scope (unresolvable = refused)
  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN
    RAISE EXCEPTION 'Outside authorized region';
  END IF;

  UPDATE public.merchants
     SET delivery_fee      = COALESCE(p_delivery_fee, delivery_fee),
         min_order         = COALESCE(p_min_order, min_order),
         delivery_time_min = COALESCE(p_delivery_time_min, delivery_time_min),
         updated_at        = now()
   WHERE id = p_merchant_id
   RETURNING * INTO v_new;

  PERFORM public.log_admin_action(
    'MERCHANT_DELIVERY_POLICY_UPDATE', 'merchants', p_merchant_id::text,
    jsonb_build_object('delivery_fee', v_old.delivery_fee, 'min_order', v_old.min_order, 'delivery_time_min', v_old.delivery_time_min),
    jsonb_build_object('delivery_fee', v_new.delivery_fee, 'min_order', v_new.min_order, 'delivery_time_min', v_new.delivery_time_min),
    NULLIF(btrim(p_reason), ''), NULL);

  RETURN jsonb_build_object('delivery_fee', v_new.delivery_fee, 'min_order', v_new.min_order, 'delivery_time_min', v_new.delivery_time_min);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_update_merchant_delivery_policy(uuid, numeric, numeric, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_merchant_delivery_policy(uuid, numeric, numeric, integer, text) TO authenticated, service_role;
