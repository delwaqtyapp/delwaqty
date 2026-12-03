-- 632: cashier platform actions (backlog step 7): request a Delwaqty delivery
-- captain for an order, and put a product on the platform.
--
-- Both actions are gated wrappers: the actor comes from 471's _cashier_actor
-- (live staff row, entitled shop, verified device) and the flag from the 471
-- catalog, so a refusal is one generic NOT_ALLOWED and never a client-chosen
-- role.
--   * dispatch reuses the reviewed 613 body, now the internal core
--     _cashier_order_dispatch_core. merchant_dispatch_order_driver keeps its
--     exact owner/admin gate (613, ORDER_DISPATCH) and calls the core;
--     cashier_dispatch_order gates with can_request_delivery and calls the
--     same core.
--   * a staff-created product is inserted HIDDEN (is_available = false), which
--     is what 471's catalog already documents for can_add_product: "create
--     products (hidden until owner approves)"; publishing it needs
--     can_edit_product.
--
-- THE CORE HAS NO INTERNAL GATE. Its only protection is the revoked EXECUTE
-- grant: any future definer wrapper MUST gate (actor + flag) before calling
-- _cashier_order_dispatch_core. Nothing in the core checks who is calling.
--
-- One deliberate difference: an OWNER going through cashier_dispatch_order
-- needs an entitled shop (the actor checks entitlement), while
-- merchant_dispatch_order_driver does not. The owner's till is licensed; the
-- direct merchant RPC is the older path and is left alone.
--
-- Every dispatch attempt that RETURNS is audited through 522's writer,
-- refusals included, so repeated taps on a delivered order leave a trace. An
-- attempt that raises is not audited: the audit insert would roll back with
-- the exception anyway (#1331). A product visibility change is audited only
-- when the value actually changes.
--
-- Idempotent. No top-level BEGIN/COMMIT.

-- A0: merchant_dispatch_order_driver must be the 613-reviewed body.
DO $a0$
BEGIN
  IF position('613:' in (SELECT prosrc FROM pg_proc
                          WHERE oid = 'public.merchant_dispatch_order_driver(uuid)'::regprocedure)) = 0
     AND position('632:' in (SELECT prosrc FROM pg_proc
                              WHERE oid = 'public.merchant_dispatch_order_driver(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '632 A0: merchant_dispatch_order_driver is not the 613-reviewed body';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public._cashier_order_dispatch_core(p_order_id uuid)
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
  SELECT * INTO v_order
    FROM public.orders
   WHERE id = p_order_id FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order not found';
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

CREATE OR REPLACE FUNCTION public.merchant_dispatch_order_driver(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_m uuid;
  v_owner boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  -- 632: the order is read here only to find its shop; the whole 613 dispatch
  -- logic now lives in the internal core below.
  SELECT o.merchant_id INTO v_m FROM public.orders o WHERE o.id = p_order_id;
  IF v_m IS NULL THEN
    RAISE EXCEPTION 'Order not found';
  END IF;

  -- 613: the admin path inside is_merchant_owner() (regional write scope)
  -- now also needs ORDER_DISPATCH. The real merchant owner path is
  -- unchanged.
  v_owner := EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = v_m AND m.owner_user_id = auth.uid());
  IF NOT v_owner
     AND NOT (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_m)))
              AND public.admin_has_permission('ORDER_DISPATCH')) THEN
    RAISE EXCEPTION 'Not authorized to dispatch this order';
  END IF;

  RETURN public._cashier_order_dispatch_core(p_order_id);
END;
$function$;
REVOKE ALL ON FUNCTION public._cashier_order_dispatch_core(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.cashier_dispatch_order(
  p_order_id uuid, p_device_id uuid DEFAULT NULL, p_device_secret text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_m uuid;
  a public.cashier_actor_t;
  v_res jsonb;
BEGIN
  -- 632: ask the platform for a captain on one of THIS shop's orders. The
  -- order decides the shop; the actor decides the person and the device.
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  SELECT o.merchant_id INTO v_m FROM public.orders o WHERE o.id = p_order_id;
  -- 632: an unknown order id is NOT_ALLOWED, exactly like a foreign one, so
  -- this RPC is not an order-id oracle.
  IF v_m IS NULL THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;
  a := public._cashier_actor(v_m, 'can_request_delivery', p_device_id, p_device_secret,
                             p_device_id IS NOT NULL);
  IF a.actor_kind = 'staff' AND a.device_id IS NULL THEN
    RAISE EXCEPTION 'DEVICE_REQUIRED';
  END IF;
  -- #1331: no audit row on the raising path. An audit insert made inside this
  -- transaction would roll back with the exception that is being re-raised, so
  -- it would only look like a trace. Refusals (ok = false) ARE audited below,
  -- and a raise reaches the client, which logs it.
  v_res := public._cashier_order_dispatch_core(p_order_id);
  -- 632: every attempt is audited, accepted or not (a cashier re-tapping a
  -- delivered order must leave a trace).
  PERFORM public._cashier_audit(a, 'order.dispatch', 'order', p_order_id::text,
    jsonb_build_object('ok', COALESCE((v_res->>'ok')::boolean, false),
                       'reason', v_res->>'reason',
                       'ride_id', v_res->>'ride_id',
                       'dispatch_status', v_res->>'dispatch_status'));
  RETURN v_res;
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_dispatch_order(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_dispatch_order(uuid, uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.cashier_add_product(
  p_payload jsonb, p_device_id uuid DEFAULT NULL, p_device_secret text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  -- 632: bounds. A price or stock figure outside these is a client bug, not a
  -- product; rejecting it here keeps the numeric(10,2) cast from raising a raw
  -- overflow. The per-shop cap bounds a runaway import from one till.
  c_max_price constant numeric := 1000000;
  c_max_stock constant integer := 1000000;
  c_max_products_per_shop constant integer := 5000;
  v_m uuid := NULLIF(p_payload->>'merchant_id','')::uuid;
  v_name text := NULLIF(btrim(COALESCE(p_payload->>'name','')), '');
  v_price numeric := NULLIF(p_payload->>'price','')::numeric;
  v_stock integer := COALESCE(NULLIF(p_payload->>'stock_quantity','')::integer, 0);
  a public.cashier_actor_t;
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF v_m IS NULL OR v_name IS NULL OR v_price IS NULL
     OR v_price < 0 OR v_price > c_max_price
     OR v_stock < 0 OR v_stock > c_max_stock THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_PRODUCT');
  END IF;
  a := public._cashier_actor(v_m, 'can_add_product', p_device_id, p_device_secret,
                             p_device_id IS NOT NULL);
  IF a.actor_kind = 'staff' AND a.device_id IS NULL THEN
    RAISE EXCEPTION 'DEVICE_REQUIRED';
  END IF;
  IF (SELECT count(*) FROM public.products p WHERE p.merchant_id = v_m) >= c_max_products_per_shop THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRODUCT_LIMIT');
  END IF;
  -- 471 catalog: a staff-created product stays HIDDEN until the owner
  -- publishes it (can_edit_product). The barcode trigger from 400
  -- canonicalizes the value; a duplicate aborts with 23505, never silently.
  INSERT INTO public.products(merchant_id, name, name_ar, description, description_ar,
                              price, category, image_url, is_available, stock_quantity,
                              barcode, sku)
  VALUES (v_m, v_name,
          NULLIF(btrim(COALESCE(p_payload->>'name_ar','')), ''),
          NULLIF(btrim(COALESCE(p_payload->>'description','')), ''),
          NULLIF(btrim(COALESCE(p_payload->>'description_ar','')), ''),
          v_price,
          NULLIF(btrim(COALESCE(p_payload->>'category','')), ''),
          NULLIF(btrim(COALESCE(p_payload->>'image_url','')), ''),
          false, v_stock,
          NULLIF(btrim(COALESCE(p_payload->>'barcode','')), ''),
          NULLIF(btrim(COALESCE(p_payload->>'sku','')), ''))
  RETURNING id INTO v_id;
  PERFORM public._cashier_audit(a, 'product.create', 'product', v_id::text,
    jsonb_build_object('name', v_name, 'price', v_price, 'stock', v_stock, 'hidden', true));
  RETURN jsonb_build_object('ok', true, 'product_id', v_id, 'hidden', true);
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_add_product(jsonb, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_add_product(jsonb, uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.cashier_set_product_visible(
  p_product_id uuid, p_visible boolean,
  p_device_id uuid DEFAULT NULL, p_device_secret text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = 'public', 'pg_temp'
AS $function$
DECLARE
  v_m uuid;
  v_old boolean;
  a public.cashier_actor_t;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_visible IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_REQUEST');
  END IF;
  SELECT p.merchant_id, p.is_available INTO v_m, v_old
    FROM public.products p WHERE p.id = p_product_id;
  IF v_m IS NULL THEN
    -- 632: an unknown product id is NOT_ALLOWED, exactly like another shop's,
    -- so this RPC is not a product-id oracle (same rule as the dispatch RPC).
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;
  a := public._cashier_actor(v_m, 'can_edit_product', p_device_id, p_device_secret,
                             p_device_id IS NOT NULL);
  IF a.actor_kind = 'staff' AND a.device_id IS NULL THEN
    RAISE EXCEPTION 'DEVICE_REQUIRED';
  END IF;
  IF v_old IS NOT DISTINCT FROM p_visible THEN
    -- 632: no fake transitions in the audit log.
    RETURN jsonb_build_object('ok', true, 'product_id', p_product_id,
                              'is_available', p_visible, 'changed', false);
  END IF;
  UPDATE public.products
     SET is_available = p_visible, updated_at = now()
   WHERE id = p_product_id AND merchant_id = v_m;
  PERFORM public._cashier_audit(a, 'product.visibility', 'product', p_product_id::text,
    jsonb_build_object('from', v_old, 'to', p_visible));
  RETURN jsonb_build_object('ok', true, 'product_id', p_product_id,
                            'is_available', p_visible, 'changed', true);
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_set_product_visible(uuid, boolean, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_set_product_visible(uuid, boolean, uuid, text) TO authenticated;

-- Post-conditions: the internal core is not callable by clients and the
-- owner-facing driver keeps its grant.
DO $v$
BEGIN
  IF has_function_privilege('authenticated', 'public._cashier_order_dispatch_core(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public._cashier_order_dispatch_core(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '632: clients can call the dispatch core';
  END IF;
  IF has_function_privilege('anon', 'public.cashier_dispatch_order(uuid,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '632: anon can dispatch';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.cashier_dispatch_order(uuid,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '632: authenticated cannot dispatch';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.merchant_dispatch_order_driver(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '632: the merchant driver lost its grant';
  END IF;
END $v$;
