-- 633: cashier cancels a delivery (backlog step 6b).
--
-- Today a shop cannot cancel a delivery at all. cancel_ride_lifecycle only
-- accepts the rider or the driver (auth.uid() must be one of them) and
-- cancel_order only accepts the customer or an admin, so a merchant has no
-- path when a delivery has to stop: customer unreachable, kitchen closed,
-- address wrong. The cashier had to phone support.
--
-- can_cancel_delivery already exists in the 471 catalog (default off, a
-- cashier may hold it, the owner grants it per staff). Nothing here changes
-- the catalog or the role ceiling.
--
-- DESIGN DECISION (mine, stated so a reviewer can push back): a shop cancel is
-- an ORDER cancel, not a ride cancel. Cancelling only the captain request
-- would leave the order alive with no way to deliver it - a limbo the customer
-- pays for. So the RPC runs the platform's own finalizer with actor
-- 'merchant': stock restocked, coupon released, a paid order refunded to the
-- customer's wallet, rides and open offers closed. That refund is why the flag
-- is owner-granted and audited, not a default.
--
-- Refusals that keep custody intact (each audited):
--   delivered / cancelled        -> NOT_CANCELLABLE, nothing touched
--   a ride in 'inTrip'           -> IN_CUSTODY, nothing cancelled: the goods
--                                   are physically with the driver, which is an
--                                   incident, not a cancel (same rule as
--                                   cancel_ride_lifecycle)
--   no ride on the order         -> NO_DELIVERY: a pickup order has no
--                                   delivery to cancel
--
-- The ride closes with cancelled_by 'system' (the check constraint on rides
-- allows rider/driver/system/admin only); the order row carries 'merchant'.
--
-- #1335: orders.cancelled_by is the constant 'merchant', so the row says a
-- shop cancelled it, not which person. The audit row (order.cancel_delivery)
-- carries the actor, the device and the reason. Splitting the column into
-- 'merchant:<staff>' would change what the customer app and the settlement
-- reports match on, so it is left alone.
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF to_regprocedure('public._cashier_actor(uuid,text,uuid,text,boolean)') IS NULL
     OR to_regprocedure('public._cashier_audit(public.cashier_actor_t,text,text,text,jsonb)') IS NULL
     OR to_regprocedure('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)') IS NULL
     OR to_regclass('public.orders') IS NULL OR to_regclass('public.rides') IS NULL THEN
    RAISE EXCEPTION '633 precondition failed: 194/471/522 objects missing';
  END IF;
END
$a0$;

-- Core: the mechanics, no gate of its own. Like the 613 dispatch core, its
-- only protection is the revoked grant - any future definer wrapper MUST gate
-- (actor + entitlement) before calling it.
CREATE OR REPLACE FUNCTION public._cashier_cancel_delivery_core(
  p_order_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_order public.orders%ROWTYPE;
  v_refunded boolean;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_ALLOWED');
  END IF;
  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_CANCELLABLE', 'status', v_order.status);
  END IF;
  IF EXISTS (SELECT 1 FROM public.rides r WHERE r.order_id = p_order_id AND r.status = 'inTrip') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'IN_CUSTODY');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.rides r WHERE r.order_id = p_order_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NO_DELIVERY');
  END IF;

  v_refunded := v_order.payment_status = 'paid';
  -- 194: the shared finalizer owns stock, coupon, refund, order and ride.
  -- The ride's cancelled_by is 'system', NOT 'merchant': rides_cancelled_by_check
  -- allows only rider/driver/system/admin, so 'merchant' raises 23514 on every
  -- delivery order. The order row says 'merchant' (unconstrained) and the audit
  -- row names the person; the check constraint is left alone.
  PERFORM public._finalize_order_cancel(
    p_order_id, 'merchant',
    left(COALESCE(NULLIF(btrim(p_reason), ''), 'Cancelled by shop'), 200),
    true, true, true, 'system');

  -- The dispatch marker is not part of the finalizer; a cancelled order must
  -- not still read as OFFERED on the platform board.
  UPDATE public.orders SET dispatch_status = 'EXPIRED', updated_at = now()
   WHERE id = p_order_id;

  RETURN jsonb_build_object('ok', true, 'status', 'cancelled', 'refunded', v_refunded);
END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_cancel_delivery_core(uuid, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.cashier_cancel_delivery(
  p_order_id uuid, p_reason text DEFAULT NULL,
  p_device_id uuid DEFAULT NULL, p_device_secret text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_m uuid;
  a public.cashier_actor_t;
  v_res jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  SELECT o.merchant_id INTO v_m FROM public.orders o WHERE o.id = p_order_id;
  -- An unknown order id is NOT_ALLOWED, exactly like another shop's, so this
  -- RPC is not an order-id oracle.
  IF v_m IS NULL THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;
  a := public._cashier_actor(v_m, 'can_cancel_delivery', p_device_id, p_device_secret,
                             p_device_id IS NOT NULL);
  IF a.actor_kind = 'staff' AND a.device_id IS NULL THEN
    RAISE EXCEPTION 'DEVICE_REQUIRED';
  END IF;
  -- No audit row on the raising path: an insert made here would roll back with
  -- the exception being re-raised, so it would only look like a trace.
  -- Refusals (ok = false) are audited below.
  v_res := public._cashier_cancel_delivery_core(p_order_id, p_reason);
  -- Every attempt leaves a trace, accepted or refused.
  PERFORM public._cashier_audit(a, 'order.cancel_delivery', 'order', p_order_id::text,
    jsonb_build_object('ok', COALESCE((v_res->>'ok')::boolean, false),
                       'reason', v_res->>'reason',
                       'refunded', COALESCE((v_res->>'refunded')::boolean, false)));
  RETURN v_res;
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_cancel_delivery(uuid, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_cancel_delivery(uuid, text, uuid, text) TO authenticated;

-- Post-conditions: overloads, grants, and the flag the RPC depends on.
DO $pc$
DECLARE n integer;
BEGIN
  IF to_regprocedure('public.cashier_cancel_delivery(uuid,text,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '633 postcheck: RPC missing';
  END IF;
  SELECT count(*) INTO n FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
   WHERE ns.nspname = 'public' AND p.proname = 'cashier_cancel_delivery';
  IF n <> 1 THEN RAISE EXCEPTION '633 postcheck: % overloads of cashier_cancel_delivery', n; END IF;
  IF has_function_privilege('anon', 'public.cashier_cancel_delivery(uuid,text,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '633 postcheck: anon can cancel';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.cashier_cancel_delivery(uuid,text,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '633 postcheck: authenticated cannot call the RPC';
  END IF;
  IF has_function_privilege('authenticated', 'public._cashier_cancel_delivery_core(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '633 postcheck: a client can reach the ungated core';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.cashier_permission_catalog WHERE flag = 'can_cancel_delivery') THEN
    RAISE EXCEPTION '633 postcheck: can_cancel_delivery missing from the catalog';
  END IF;
END
$pc$;
