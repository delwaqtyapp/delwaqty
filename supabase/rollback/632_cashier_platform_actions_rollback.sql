-- Rollback for 632: drop the cashier wrappers and the internal core and put
-- the live pre-632 merchant_dispatch_order_driver body back, byte for byte.
-- That body is 613's, as 617 rewrote it (is_merchant_owner( became
-- _merchant_owner_or_scoped_admin( in 617's item-12 pass); restoring the raw
-- 613 text would both move 617's guarantee and fail the check below.
-- The md5 check (58df1aef..., measured on live) fails loudly if it ever stops
-- matching, instead of silently moving a pin.
--
-- ALSO REMOVE the 632 test line from the CI list, in the same change:
--   sed -i '/632_cashier_platform_actions_test/d' .github/workflows/ci.yml
DO $r$
BEGIN
  IF to_regprocedure('public._cashier_order_dispatch_core(uuid)') IS NULL THEN
    RAISE EXCEPTION '632 rollback: 632 not applied';
  END IF;
END $r$;

DROP FUNCTION IF EXISTS public.cashier_set_product_visible(uuid, boolean, uuid, text);
DROP FUNCTION IF EXISTS public.cashier_add_product(jsonb, uuid, text);
DROP FUNCTION IF EXISTS public.cashier_dispatch_order(uuid, uuid, text);
DROP FUNCTION IF EXISTS public._cashier_order_dispatch_core(uuid);

CREATE OR REPLACE FUNCTION public.merchant_dispatch_order_driver(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order record;
  v_merchant record;
  v_customer record;
  v_ride_id uuid;
  v_pickup_lat double precision;
  v_pickup_lng double precision;
  v_dropoff_lat double precision;
  v_dropoff_lng double precision;
  v_items_summary text;
  v_dispatch jsonb;
  v_owner boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT * INTO v_order
    FROM public.orders
   WHERE id = p_order_id FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order not found';
  END IF;

  -- 613: the admin path inside _merchant_owner_or_scoped_admin() (regional write scope)
  -- now also needs ORDER_DISPATCH. The real merchant owner path is
  -- unchanged.
  v_owner := EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = v_order.merchant_id AND m.owner_user_id = auth.uid());
  IF NOT v_owner
     AND NOT (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))
              AND public.admin_has_permission('ORDER_DISPATCH')) THEN
    RAISE EXCEPTION 'Not authorized to dispatch this order';
  END IF;

  SELECT * INTO v_merchant
    FROM public.merchants
   WHERE id = v_order.merchant_id;

  SELECT full_name, phone INTO v_customer
    FROM public.users
   WHERE id = v_order.user_id;

  SELECT string_agg(
           COALESCE(oi.quantity::text, '1') || 'x ' || COALESCE(NULLIF(oi.product_name, ''), 'Item'),
           ', '
         )
    INTO v_items_summary
    FROM public.order_items oi
   WHERE oi.order_id = p_order_id;

  IF v_order.status IN ('delivered','cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_ORDER_STATE');
  END IF;
  IF v_merchant.latitude IS NULL OR v_merchant.longitude IS NULL
     OR v_order.delivery_latitude IS NULL OR v_order.delivery_longitude IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'MISSING_DELIVERY_LOCATION');
  END IF;
  v_pickup_lat := v_merchant.latitude;
  v_pickup_lng := v_merchant.longitude;
  v_dropoff_lat := v_order.delivery_latitude;
  v_dropoff_lng := v_order.delivery_longitude;

  -- A delivery ride is unique per order.
  SELECT id INTO v_ride_id
    FROM public.rides
   WHERE order_id = p_order_id
     AND status IN ('searching', 'matched', 'arrived', 'inTrip')
   ORDER BY created_at DESC
   LIMIT 1;

  IF v_ride_id IS NULL THEN
    INSERT INTO public.rides (
      rider_id,
      merchant_id,
      order_id,
      service_type,
      ride_type,
      status,
      delivery_status,
      pickup_address,
      pickup_latitude,
      pickup_longitude,
      dropoff_address,
      dropoff_latitude,
      dropoff_longitude,
      fare,
      distance,
      estimated_minutes,
      payment_method,
      payment_status,
      currency,
      recipient_name,
      recipient_phone,
      items_summary,
      pickup_notes,
      dropoff_notes,
      otp_required
    )
    VALUES (
      v_order.user_id,
      v_order.merchant_id,
      p_order_id,
      'food_delivery',
      'motorcycle',
      'searching',
      'searching',
      COALESCE(NULLIF(v_merchant.address, ''), COALESCE(v_merchant.name, 'Store Pickup')),
      v_pickup_lat,
      v_pickup_lng,
      COALESCE(NULLIF(v_order.delivery_address, ''), 'Customer Address'),
      v_dropoff_lat,
      v_dropoff_lng,
      GREATEST(COALESCE(v_order.delivery_fee, v_merchant.delivery_fee, 20), 15),
      3.5,
      COALESCE(v_merchant.delivery_time_min, 30),
      COALESCE(v_order.payment_method, 'cash'),
      COALESCE(v_order.payment_status, 'pending'),
      'EGP',
      v_customer.full_name,
      v_customer.phone,
      COALESCE(v_items_summary, v_order.notes),
      v_merchant.name,
      COALESCE(v_order.notes, v_order.special_instructions),
      false
    )
    RETURNING id INTO v_ride_id;
  END IF;

  IF EXISTS (SELECT 1 FROM public.rides WHERE id=v_ride_id AND status <> 'searching') THEN
    RETURN jsonb_build_object('ok', true, 'order_id', p_order_id,
      'ride_id', v_ride_id, 'reason', 'ALREADY_ASSIGNED');
  END IF;
  -- Reviewer batch 16 #1: a re-tap while offers are still live must not
  -- fire a second dispatch wave; report the pending offers instead.
  IF EXISTS (SELECT 1 FROM public.ride_requests rr
              WHERE rr.ride_id = v_ride_id
                AND rr.status = 'offered'
                AND rr.expires_at > now()) THEN
    RETURN jsonb_build_object(
      'ok', true, 'order_id', p_order_id, 'ride_id', v_ride_id,
      'dispatch', jsonb_build_object('success', true, 'offered_to', 0,
                                     'reason', 'offers_pending'),
      'dispatch_status', 'OFFERED', 'reason', 'ALREADY_DISPATCHED');
  END IF;
  v_dispatch := public.dispatch_delivery(v_ride_id, 25.0, 15);
  IF COALESCE((v_dispatch->>'success')::boolean, false) = false
     AND v_dispatch->>'reason' <> 'no_drivers_available' THEN
    RAISE EXCEPTION 'Dispatch failed: %', v_dispatch->>'reason';
  END IF;

  UPDATE public.orders
     SET dispatch_status = CASE WHEN (v_dispatch->>'success')::boolean THEN 'OFFERED' ELSE 'PENDING_DISPATCH' END,
         status = CASE
           WHEN status IN ('pending', 'confirmed', 'accepted', 'preparing') THEN 'ready'
           ELSE status
         END,
         updated_at = now()
   WHERE id = p_order_id;

  RETURN jsonb_build_object(
    'dispatch', v_dispatch,
    'ok', true,
    'order_id', p_order_id,
    'ride_id', v_ride_id,
    'dispatch_status', CASE WHEN (v_dispatch->>'success')::boolean THEN 'OFFERED' ELSE 'PENDING_DISPATCH' END
  );
END;
$function$;

DO $v$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
           WHERE oid = 'public.merchant_dispatch_order_driver(uuid)'::regprocedure))
     <> '58df1aef7f787b1208990ce5767d8797' THEN
    RAISE EXCEPTION '632 rollback: restored driver body does not match the live pre-632 image';
  END IF;
END $v$;

REVOKE ALL ON FUNCTION public.merchant_dispatch_order_driver(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_dispatch_order_driver(uuid) TO authenticated;
