-- 862: the delivery-price propose guard was written in a vocabulary
-- `orders.status` can never hold, so PRICE_TOO_LATE never fired.
--
-- 706 added delivery_price_propose with a PRICE_TOO_LATE refusal for
-- `o.status IN ('picked_up','in_transit')`. Those two strings belong to the
-- `deliveries` view (653 maps rides.status inTrip -> picked_up) and to the
-- driver-facing view trigger (604), never to `orders`: orders_status_check
-- (000_baseline:340) allows only
-- pending/confirmed/preparing/ready/delivering/delivered/cancelled.
-- Neither arm could match, so a merchant could re-propose the delivery price
-- while the captain was already carrying the goods - the one moment the
-- guard exists to prevent, and a price the captain cannot refuse without
-- abandoning the goods.
--
-- In the orders vocabulary the in-hand state is 'delivering'. The ride
-- triggers set it at pickup, not at accept: 000_baseline:8009 and 604:220
-- move orders.status only when the ride reaches inTrip, while an accept
-- writes dispatch_status='ASSIGNED'. So 'delivering' means handed over, and
-- the legitimate window (confirmed/preparing/ready with a captain assigned
-- and the price still pending) stays open.
--
-- The second arm covers the reverse drift: a linked ride already at inTrip or
-- completed while orders.status still lags behind. Either way the goods are
-- with the captain, so either way the price is closed.
--
-- Same file, same bug, backfill: 706's backfill marked in-flight orders'
-- stored fee as the agreed price, but two of its four status arms were the
-- same dead strings. The rows it missed are orders at 'delivering' with no
-- driver_id on the order. This migration finishes that backfill for exactly
-- those rows and writes the agreement record only: delivery_fee and the
-- totals are untouched, so no money moves.
--
-- Decoy value, recorded here because the baseline cannot be commented in
-- place: public.delivery_status contains 'picked_up', and 604:191 tries to
-- write it, but the same statement sets rides.status='inTrip' and
-- sync_delivery_status (000_baseline:17904) rewrites delivery_status to
-- 'in_transit' first, so no row ever holds 'picked_up'. It is a decoy: do not
-- read it, and do not delete it without a migration that searches every
-- consumer of the enum.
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
  -- 862: 'delivering' is the in-hand state in this vocabulary. The ride arm
  -- is the same rule for an order whose status has not caught up with its
  -- ride yet.
  IF o.status = 'delivering' OR EXISTS (
       SELECT 1 FROM public.rides r
        WHERE r.order_id = p_order_id
          AND r.status IN ('inTrip', 'completed')) THEN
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

-- 706's backfill, finished. Idempotent: it only touches rows still pending,
-- and only the ones the dead arms skipped (already-delivering orders with no
-- driver_id on the order). Agreement record only - delivery_fee, subtotal and
-- total_amount are not written.
UPDATE public.orders
   SET delivery_price_status = 'agreed',
       delivery_price_agreed = delivery_fee,
       delivery_price_agreed_at = COALESCE(updated_at, created_at)
 WHERE delivery_price_status = 'pending'
   AND status = 'delivering';
