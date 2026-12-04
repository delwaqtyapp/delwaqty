-- 714: admin_assign_order_driver — a validating RPC for admin dispatch.
--
-- The gap: dispatch today is merchant-side only
-- (merchant_dispatch_order_driver, 335, auto-offer wave) or captain-side
-- (accept_order, 230, the captain accepts a pending offer). An admin has
-- updateOrderStatus / admin_update_delivery_status (602) but no way to put
-- a captain on an order that is sitting undispatched — e.g. a merchant
-- dispatch that found no drivers (ride searching, dispatch_status still
-- PENDING_DISPATCH) or an order nobody dispatched yet. The admin
-- dispatch page (same PR, /admin/dispatch) calls this RPC.
--
-- What it does (direct assign, D-D1 — not an auto-offer wave):
--   * takes an undispatched order (dispatch_status PENDING_DISPATCH,
--     driver_id NULL) and a captain, and assigns the captain directly;
--   * reuses the order's searching ride when one exists (the
--     no-drivers-available case from 335), otherwise creates the rides
--     row exactly as merchant_dispatch_order_driver does (same columns,
--     same fare / distance / estimate derivation);
--   * expires any live offers on that ride, marks the order ASSIGNED
--     (same #22 status rule as accept_order: pending/confirmed advance
--     to preparing, later states stay put), and audits the move with
--     log_admin_action('DISPATCH_ASSIGN', ...), mirroring 602's audit.
-- No reassign in v1: an already-assigned order is refused with
-- ALREADY_ASSIGNED (D-D1).
--
-- Gates (mirrors 602 / 665):
--   * ORDER_DISPATCH, a real code in the admin permission catalog
--     (orders group) — coarse gate first, then the row-level gate.
--   * Region scope follows 665: the order's merchant region, resolved
--     once with _merchant_region_id; _admin_write_scope AND
--     admin_has_row_permission('ORDER_DISPATCH', region) must both pass.
--     A merchant-less order resolves to NULL and needs an unscoped
--     grant (655's rule), never the region-less gate.
--   * Business failures are returned as {ok:false, code} (never raised),
--     the same shape 602 uses, so the client can show a message.
-- Driver gates (D-D2, mirrors driver_set_online_state 335 + the
-- ACTIVE_VEHICLE_REQUIRED check in 416):
--   * verified, active and online (is_online is the gate; status moves
--     with it per 335), with an active vehicle, and no other active
--     ride — else DRIVER_NOT_VERIFIED / DRIVER_SUSPENDED /
--     DRIVER_OFFLINE / DRIVER_NO_VEHICLE / DRIVER_BUSY.
-- The unique partial index rides_one_active_delivery_per_order (335)
-- is the backstop against a second active ride per order; the order
-- row lock serializes racing assigns of the same order, and the driver
-- row lock serializes racing assigns of the same captain.
-- driver_locations.ride_id is not written here, mirroring accept_order
-- (602 clears it on complete/cancel).
--
-- Rollback: supabase/rollback/714_admin_assign_order_driver_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $g714$
BEGIN
  IF to_regprocedure('public.admin_has_permission(text,uuid)') IS NULL THEN
    RAISE EXCEPTION '714 aborted: admin_has_permission(text,uuid) is missing';
  END IF;
  IF to_regprocedure('public._merchant_region_id(uuid)') IS NULL THEN
    RAISE EXCEPTION '714 aborted: _merchant_region_id(uuid) is missing';
  END IF;
  IF to_regprocedure('public._admin_write_scope(uuid)') IS NULL THEN
    RAISE EXCEPTION '714 aborted: _admin_write_scope(uuid) is missing';
  END IF;
  IF to_regprocedure('public.admin_has_row_permission(text,uuid)') IS NULL
     AND to_regprocedure('public.admin_has_row_permission(text,uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '714 aborted: admin_has_row_permission is missing';
  END IF;
  IF to_regprocedure('public.log_admin_action(text,text,text,jsonb,jsonb,text,text)') IS NULL THEN
    RAISE EXCEPTION '714 aborted: log_admin_action(text,text,text,jsonb,jsonb,text,text) is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'rides_one_active_delivery_per_order') THEN
    RAISE EXCEPTION '714 aborted: rides_one_active_delivery_per_order is missing (apply 335 first)';
  END IF;
  IF to_regclass('public.orders') IS NULL
     OR to_regclass('public.rides') IS NULL
     OR to_regclass('public.drivers') IS NULL
     OR to_regclass('public.vehicles') IS NULL
     OR to_regclass('public.order_dispatch') IS NULL
     OR to_regclass('public.ride_requests') IS NULL THEN
    RAISE EXCEPTION '714 aborted: a table this RPC reads or writes is missing';
  END IF;
END
$g714$;

CREATE OR REPLACE FUNCTION public.admin_assign_order_driver(
  p_order_id uuid,
  p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order public.orders%ROWTYPE;
  v_driver public.drivers%ROWTYPE;
  v_merchant public.merchants%ROWTYPE;
  v_customer record;
  v_region uuid;
  v_ride_id uuid;
  v_items_summary text;
  v_old_dispatch text;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  IF NOT public.admin_has_permission('ORDER_DISPATCH') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_ORDER_STATE');
  END IF;
  IF v_order.driver_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_ASSIGNED');
  END IF;
  IF v_order.dispatch_status <> 'PENDING_DISPATCH' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'STALE',
      'dispatch_status', v_order.dispatch_status);
  END IF;

  -- 665: one region for the whole check — the order's merchant region.
  -- A merchant-less order resolves to NULL and needs an unscoped grant
  -- (655's rule), never the region-less gate.
  v_region := CASE WHEN v_order.merchant_id IS NULL THEN NULL
                   ELSE public._merchant_region_id(v_order.merchant_id) END;
  IF NOT public._admin_write_scope(v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.admin_has_row_permission('ORDER_DISPATCH', v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT * INTO v_driver FROM public.drivers WHERE id = p_driver_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_NOT_FOUND');
  END IF;
  IF NOT v_driver.is_verified THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_NOT_VERIFIED');
  END IF;
  IF NOT v_driver.is_active THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_SUSPENDED');
  END IF;
  IF NOT COALESCE(v_driver.is_online, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_OFFLINE');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.vehicles
                  WHERE driver_id = p_driver_id AND is_active = true) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_NO_VEHICLE');
  END IF;
  IF EXISTS (SELECT 1 FROM public.rides
              WHERE driver_id = p_driver_id
                AND status IN ('searching', 'matched', 'arrived', 'inTrip')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_BUSY');
  END IF;

  -- Reuse the order's searching ride when one exists (the 335
  -- no-drivers-available case leaves exactly this behind); otherwise
  -- create the rides row as merchant_dispatch_order_driver does.
  SELECT id INTO v_ride_id
    FROM public.rides
   WHERE order_id = p_order_id
     AND status = 'searching'
   ORDER BY created_at DESC
   LIMIT 1
   FOR UPDATE;

  IF v_ride_id IS NULL THEN
    IF v_order.merchant_id IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_ORDER_STATE');
    END IF;
    SELECT * INTO v_merchant FROM public.merchants WHERE id = v_order.merchant_id;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_ORDER_STATE');
    END IF;
    IF v_merchant.latitude IS NULL OR v_merchant.longitude IS NULL
       OR v_order.delivery_latitude IS NULL OR v_order.delivery_longitude IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'MISSING_DELIVERY_LOCATION');
    END IF;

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
      v_merchant.latitude,
      v_merchant.longitude,
      COALESCE(NULLIF(v_order.delivery_address, ''), 'Customer Address'),
      v_order.delivery_latitude,
      v_order.delivery_longitude,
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

  UPDATE public.rides
     SET driver_id = p_driver_id,
         status = 'matched',
         accepted_at = now()
   WHERE id = v_ride_id;

  -- The direct assign supersedes any live offers on this ride; expire
  -- them so no offered captain can act on a ride that already has one
  -- (accept_order would return STALE anyway — this keeps the state honest).
  UPDATE public.ride_requests
     SET status = 'expired', responded_at = now()
   WHERE ride_id = v_ride_id
     AND status = 'offered'
     AND expires_at > now();

  -- Mirror accept_order: mark the dispatch row accepted when one exists
  -- (no-op when the order was never dispatched before).
  UPDATE public.order_dispatch
     SET status = 'accepted', candidate_driver_id = p_driver_id, updated_at = now()
   WHERE order_id = p_order_id;

  v_old_dispatch := v_order.dispatch_status;
  UPDATE public.orders
     SET driver_id = p_driver_id,
         dispatch_status = 'ASSIGNED',
         status = CASE WHEN v_order.status IN ('pending', 'confirmed')
                       THEN 'preparing' ELSE v_order.status END,
         updated_at = now()
   WHERE id = p_order_id;

  PERFORM public.log_admin_action(
    'DISPATCH_ASSIGN', 'order', p_order_id::text,
    jsonb_build_object('dispatch_status', v_old_dispatch, 'driver_id', v_order.driver_id),
    jsonb_build_object('dispatch_status', 'ASSIGNED', 'driver', p_driver_id, 'ride', v_ride_id),
    NULL, NULL);

  RETURN jsonb_build_object('ok', true, 'code', 'OK',
    'order_id', p_order_id, 'ride_id', v_ride_id,
    'driver_id', p_driver_id, 'dispatch_status', 'ASSIGNED');
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_assign_order_driver(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_assign_order_driver(uuid, uuid) TO authenticated, service_role;

DO $post714$
BEGIN
  IF to_regprocedure('public.admin_assign_order_driver(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '714: admin_assign_order_driver(uuid,uuid) is missing after apply';
  END IF;
  IF position('DISPATCH_ASSIGN' in pg_get_functiondef('public.admin_assign_order_driver(uuid,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '714: the function does not audit DISPATCH_ASSIGN';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_assign_order_driver(uuid,uuid)', 'execute') THEN
    RAISE EXCEPTION '714: authenticated cannot execute admin_assign_order_driver';
  END IF;
  IF has_function_privilege('anon', 'public.admin_assign_order_driver(uuid,uuid)', 'execute') THEN
    RAISE EXCEPTION '714: anon can execute admin_assign_order_driver';
  END IF;
END
$post714$;
