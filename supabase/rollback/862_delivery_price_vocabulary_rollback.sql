-- Rollback for 862: restore 706's delivery_price_propose exactly as it was,
-- including the two dead status arms, so a rollback returns the schema to the
-- state the previous migration produced. The 862 backfill is not undone: it
-- wrote the agreement record 706 already intended to write, and un-agreeing a
-- price would invent a state no migration ever produced.
CREATE OR REPLACE FUNCTION public.delivery_price_propose(p_order_id uuid, p_price numeric DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_mode text;
  v_manual numeric;
  v_price numeric;
  v_km numeric;
  v_quote jsonb;
  v_est numeric;
  v_mlat numeric;
  v_mlng numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND');
  END IF;
  IF NOT (public.is_merchant_owner(o.merchant_id) OR public._is_owner_uid(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;
  IF o.status IN ('pending', 'cancelled', 'delivered') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_STATE');
  END IF;
  IF o.delivery_price_status = 'agreed' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_AGREED');
  END IF;
  IF o.status IN ('picked_up', 'in_transit') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_TOO_LATE');
  END IF;
  IF o.driver_id IS NULL AND NOT EXISTS (
       SELECT 1 FROM public.rides r
        WHERE r.order_id = p_order_id AND r.driver_id IS NOT NULL
          AND r.status IN ('matched', 'arrived')) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'DELIVERY_NOT_ASSIGNED');
  END IF;

  SELECT s.delivery_pricing_mode, s.manual_delivery_price_egp
    INTO v_mode, v_manual
    FROM public.platform_settings s WHERE s.id = 'default';
  IF v_mode = 'manual' THEN
    v_price := v_manual;
  ELSE
    IF p_price IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_REQUIRED');
    END IF;
    SELECT m.latitude, m.longitude INTO v_mlat, v_mlng
      FROM public.merchants m WHERE m.id = o.merchant_id;
    IF v_mlat IS NULL OR v_mlng IS NULL
       OR o.delivery_latitude IS NULL OR o.delivery_longitude IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICING_UNAVAILABLE');
    END IF;
    v_km := public.haversine_km(
      v_mlat::float8, v_mlng::float8,
      o.delivery_latitude::float8, o.delivery_longitude::float8)::numeric;
    v_quote := public.estimate_delivery_fee('food_delivery', v_km, 1.0, 'standard');
    IF NOT COALESCE((v_quote ->> 'success')::boolean, false) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICING_UNAVAILABLE');
    END IF;
    v_est := (v_quote ->> 'fee')::numeric;
    IF p_price < v_est OR p_price > 3 * v_est OR p_price <= 0 OR p_price > 500 THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_OUT_OF_RANGE');
    END IF;
    v_price := round(p_price, 2);
  END IF;

  UPDATE public.orders
     SET delivery_price_status = 'proposed',
         delivery_price_proposed = v_price,
         delivery_price_proposed_at = now(),
         delivery_price_proposed_by = v_uid,
         updated_at = now()
   WHERE id = p_order_id;
  PERFORM public.write_audit('DELIVERY_PRICE_PROPOSED', 'order', p_order_id::text,
                             jsonb_build_object('price', v_price, 'mode', v_mode));
  RETURN jsonb_build_object('ok', true, 'price', v_price, 'mode', v_mode, 'status', 'proposed');
END;
$function$;
REVOKE ALL ON FUNCTION public.delivery_price_propose(uuid, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_price_propose(uuid, numeric) TO authenticated;
