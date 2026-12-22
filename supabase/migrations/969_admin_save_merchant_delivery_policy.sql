-- 969: admin_save_merchant_delivery_policy, one transaction for the merchant
-- delivery-policy dialog. Migration number assigned by Main (969).
--
-- Problem: the dialog saved through two RPCs called in sequence from the
-- client, admin_set_merchant_fulfillment_type (673) and
-- admin_update_merchant_delivery_policy (592). A combined edit could commit
-- the type and then fail the policy call, and the screen said nothing was
-- saved. The client cannot make two calls atomic.
--
-- This function applies an optional fulfillment type and the three optional
-- numeric fields together. Every check runs before the first write, and the
-- whole function is one transaction, so a failure anywhere (including the
-- audit rows) leaves nothing applied. Same gates as 592 and 673: login,
-- MERCHANT_EDIT permission, region scope, bounds, audit rows. The old RPCs and
-- their pinned signatures are untouched.
--
-- Guard: merchants_guard_sensitive_fields (673) is NOT changed and needs no
-- carve-out. It refuses only when current_user IN ('authenticated','anon') AND
-- NOT is_admin(); inside a SECURITY DEFINER function current_user is the
-- function owner, which is how the 592 and 673 RPCs already pass it. The
-- precondition below aborts the apply loudly if the live guard is not of that
-- shape, so this assumption is checked where it is used.
DO $pre969$
DECLARE
  v_def text;
  v_flat text;
  v_missing text[] := '{}';
BEGIN
  v_def := pg_get_functiondef('public.merchants_guard_sensitive_fields()'::regprocedure);
  -- Whitespace-insensitive so a reformatted live body does not abort a correct
  -- apply; the tests below are about which conditions the body contains, not
  -- how it is laid out.
  v_flat := regexp_replace(lower(v_def), '\s+', '', 'g');
  IF position('current_userin(''authenticated'',''anon'')' in v_flat) = 0 THEN
    v_missing := v_missing || 'the current_user IN (''authenticated'',''anon'') test'::text;
  END IF;
  IF position('fulfillment_typeismanagedbytheadminrpcs' in v_flat) = 0 THEN
    v_missing := v_missing || 'the fulfillment_type arm (''fulfillment_type is managed by the admin RPCs'')'::text;
  END IF;
  IF cardinality(v_missing) > 0 THEN
    RAISE EXCEPTION E'969 abort: the live merchants_guard_sensitive_fields() is not the 673 shape, so the no-carve-out reasoning behind this migration does not hold.\nMissing from the live body: %\nLive definition follows; re-derive the conclusion from it before applying:\n%',
      array_to_string(v_missing, '; '), v_def;
  END IF;
  -- admin_has_permission is (text, uuid) with the region defaulted, and a
  -- default does not create a one-argument regprocedure: asking for
  -- 'public.admin_has_permission(text)' returns NULL on a database that has the
  -- helper. Name the signature that exists.
  IF to_regprocedure('public.admin_has_permission(text,uuid)') IS NULL
     OR to_regprocedure('public._admin_write_scope(uuid)') IS NULL
     OR to_regprocedure('public._merchant_region_id(uuid)') IS NULL
     OR to_regprocedure('public.admin_has_row_permission(text,uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '969 abort: a gate helper is missing (expected admin_has_permission(text,uuid), _admin_write_scope(uuid), _merchant_region_id(uuid), admin_has_row_permission(text,uuid,uuid))';
  END IF;
END
$pre969$;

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
