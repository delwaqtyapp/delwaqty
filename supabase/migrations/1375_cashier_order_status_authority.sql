-- 1375: cashier order-status authority.
--
-- Founder decision 2026-12-12 21:46 EET: «الكاشير بيغير حاله الاوردر من تم
-- استلام الطلب الى جارى التجهيز ومن الى خرج للتوصيل من خلال سحب ال qr من
-- الكابتن لبدء التوصيل» — the cashier moves an order from "order received"
-- to "preparing", and the move to "out for delivery" happens when the
-- cashier scans the captain's QR to start the delivery.
--
-- What this adds:
--   1. order_status_events — an append-only record of every order status
--      transition with its actor (trigger-written, so no path can move an
--      order silently). Cashier RPCs stamp the actor through transaction
--      settings; other paths record auth.uid() with kind 'system'.
--   2. cashier_start_preparing — the till's "start preparing" action.
--      Guarded by _cashier_actor(can_manage_orders) on a registered device
--      of the order's own shop. One tap performs pending->confirmed->
--      preparing as two recorded transitions, so the lifecycle chain and
--      its notifications stay exactly as they are.
--   3. captain_create_pickup_token + cashier_start_delivery — the captain
--      shows a short-lived single-use QR (server-issued, hash-stored,
--      bound to order+ride+captain, 5 minutes); the cashier scans it and
--      the server starts the delivery (ride inTrip; the 217 sync trigger
--      moves the order to delivering). Replay, expiry, wrong order,
--      wrong captain and not-ready orders are refused by name.
--   4. cashier_orders_list — the till's live order list for its own shop.
--   5. start_trip guard — at a shop that runs an active cashier device,
--      the captain's OTP start is refused with USE_CASHIER_QR_SCAN: the
--      pickup happens at the till. Shops without a cashier keep the OTP
--      path unchanged. The 749 batch trip-token path (merchant QR ->
--      captain_confirm_trip_start -> start_trip) is preserved: a live
--      749 trip token still starts its batch at a till shop, because that
--      flow is the merchant's own batch handover, not a single-order OTP
--      pickup.
--
-- The client never decides a status: every transition is checked and
-- written here, and refusals return a named code the till can show.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $pre$
BEGIN
  IF to_regprocedure('public._cashier_actor(uuid,text,uuid,text,boolean)') IS NULL
     OR to_regclass('public.cashier_devices') IS NULL
     OR to_regprocedure('public.start_trip(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public._749_trip_token_ok(uuid,text)') IS NULL
     OR to_regprocedure('public._driver_operational(uuid)') IS NULL
     OR to_regclass('public.rides') IS NULL
     OR to_regclass('public.trip_events') IS NULL THEN
    RAISE EXCEPTION '1375 precondition failed: 217/471/630/749 objects missing';
  END IF;
END
$pre$;

-- ─── 1. order status events (append-only transition record) ──────────────
CREATE TABLE IF NOT EXISTS public.order_status_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  merchant_id uuid,
  from_status text,
  to_status text NOT NULL,
  actor_kind text NOT NULL DEFAULT 'system',
  actor_user_id uuid,
  actor_staff_id uuid,
  actor_device_id uuid,
  ride_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS order_status_events_order_idx
  ON public.order_status_events (order_id, created_at);
CREATE INDEX IF NOT EXISTS order_status_events_merchant_idx
  ON public.order_status_events (merchant_id, created_at DESC);
REVOKE ALL ON TABLE public.order_status_events FROM PUBLIC, anon, authenticated;
ALTER TABLE public.order_status_events ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public._order_status_event()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_kind text := NULLIF(current_setting('app.order_actor_kind', true), '');
  v_staff text := NULLIF(current_setting('app.order_actor_staff_id', true), '');
  v_device text := NULLIF(current_setting('app.order_actor_device_id', true), '');
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.status IS NOT DISTINCT FROM OLD.status THEN
    RETURN NEW;
  END IF;
  INSERT INTO public.order_status_events(
    order_id, merchant_id, from_status, to_status,
    actor_kind, actor_user_id, actor_staff_id, actor_device_id)
  VALUES (
    NEW.id, NEW.merchant_id,
    CASE WHEN TG_OP = 'INSERT' THEN NULL ELSE OLD.status END,
    NEW.status,
    COALESCE(v_kind, 'system'),
    auth.uid(),
    CASE WHEN v_staff ~ '^[0-9a-fA-F-]{36}$' THEN v_staff::uuid END,
    CASE WHEN v_device ~ '^[0-9a-fA-F-]{36}$' THEN v_device::uuid END);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._order_status_event() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS orders_status_event_trg ON public.orders;
CREATE TRIGGER orders_status_event_trg
  AFTER INSERT OR UPDATE OF status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._order_status_event();

-- ─── 2. captain pickup tokens (QR shown by the captain, scanned at till) ──
CREATE TABLE IF NOT EXISTS public.captain_pickup_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  ride_id uuid NOT NULL REFERENCES public.rides(id) ON DELETE CASCADE,
  merchant_id uuid NOT NULL,
  driver_id uuid NOT NULL,
  token_hash text NOT NULL UNIQUE,
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  consumed_by_user_id uuid,
  consumed_staff_id uuid,
  consumed_device_id uuid,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS captain_pickup_tokens_ride_idx
  ON public.captain_pickup_tokens (ride_id, created_at DESC);
REVOKE ALL ON TABLE public.captain_pickup_tokens FROM PUBLIC, anon, authenticated;
ALTER TABLE public.captain_pickup_tokens ENABLE ROW LEVEL SECURITY;

-- ─── 3. cashier: start preparing ──────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.cashier_start_preparing(
  p_merchant_id uuid, p_order_id uuid, p_device_id uuid, p_device_secret text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  a public.cashier_actor_t;
  v_order public.orders;
BEGIN
  a := public._cashier_actor(p_merchant_id, 'can_manage_orders', p_device_id, p_device_secret, true);
  PERFORM set_config('app.order_actor_kind', 'cashier', true);
  PERFORM set_config('app.order_actor_staff_id', COALESCE(a.staff_id::text, ''), true);
  PERFORM set_config('app.order_actor_device_id', COALESCE(a.device_id::text, ''), true);

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.merchant_id IS DISTINCT FROM p_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_order.status = 'preparing' THEN
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'already', true, 'status', 'preparing');
  END IF;
  IF v_order.status NOT IN ('pending', 'confirmed') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_TRANSITION', 'status', v_order.status);
  END IF;
  -- One till action, two recorded lifecycle steps: acceptance then kitchen.
  IF v_order.status = 'pending' THEN
    UPDATE public.orders SET status = 'confirmed', confirmed_at = COALESCE(confirmed_at, now()), updated_at = now()
     WHERE id = p_order_id;
  END IF;
  UPDATE public.orders SET status = 'preparing', updated_at = now() WHERE id = p_order_id;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'preparing');
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_start_preparing(uuid, uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_start_preparing(uuid, uuid, uuid, text) TO authenticated;

-- ─── 4. captain: mint the pickup QR token ─────────────────────────────────
-- Keyed by ride: the captain's app holds the ride id, and the server
-- resolves the order from it. The token binds order+ride+captain.
CREATE OR REPLACE FUNCTION public.captain_create_pickup_token(p_ride_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_driver uuid;
  v_order public.orders;
  v_ride public.rides;
  v_tok text;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT id INTO v_driver FROM public.drivers WHERE user_id = auth.uid();
  IF v_driver IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER');
  END IF;
  -- 614's operational gate applies to this path too: a suspended or
  -- deactivated captain cannot progress a trip, by QR any more than by OTP.
  IF NOT public._driver_operational(v_driver) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_NOT_OPERATIONAL');
  END IF;
  SELECT * INTO v_ride FROM public.rides WHERE id = p_ride_id;
  IF v_ride.id IS NULL OR v_ride.status NOT IN ('matched', 'arrived') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_ACTIVE_RIDE');
  END IF;
  IF v_ride.driver_id IS DISTINCT FROM v_driver THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_YOUR_ORDER');
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = v_ride.order_id;
  IF v_order.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_FOUND');
  END IF;
  IF v_order.status NOT IN ('preparing', 'ready') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_READY', 'status', v_order.status);
  END IF;
  -- A fresh QR supersedes any unconsumed one for this ride.
  UPDATE public.captain_pickup_tokens SET revoked_at = now()
   WHERE ride_id = v_ride.id AND consumed_at IS NULL AND revoked_at IS NULL;
  v_tok := encode(extensions.gen_random_bytes(18), 'hex');
  INSERT INTO public.captain_pickup_tokens(
    order_id, ride_id, merchant_id, driver_id, token_hash, expires_at)
  VALUES (
    v_order.id, v_ride.id, v_order.merchant_id, v_driver,
    encode(extensions.digest(v_tok, 'sha256'), 'hex'), now() + interval '5 minutes');
  RETURN jsonb_build_object('ok', true, 'token', v_tok,
    'order_id', v_order.id, 'ride_id', v_ride.id,
    'expires_at', now() + interval '5 minutes');
END;
$function$;
REVOKE ALL ON FUNCTION public.captain_create_pickup_token(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_create_pickup_token(uuid) TO authenticated;

-- ─── 5. cashier: scan the captain QR, start the delivery ─────────────────
CREATE OR REPLACE FUNCTION public.cashier_start_delivery(
  p_merchant_id uuid, p_order_id uuid, p_token text, p_device_id uuid, p_device_secret text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  a public.cashier_actor_t;
  v_order public.orders;
  v_ride public.rides;
  tok public.captain_pickup_tokens;
BEGIN
  a := public._cashier_actor(p_merchant_id, 'can_manage_orders', p_device_id, p_device_secret, true);
  PERFORM set_config('app.order_actor_kind', 'cashier', true);
  PERFORM set_config('app.order_actor_staff_id', COALESCE(a.staff_id::text, ''), true);
  PERFORM set_config('app.order_actor_device_id', COALESCE(a.device_id::text, ''), true);

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.merchant_id IS DISTINCT FROM p_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF p_token IS NULL OR btrim(p_token) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_INVALID');
  END IF;
  SELECT * INTO tok FROM public.captain_pickup_tokens
   WHERE token_hash = encode(extensions.digest(btrim(p_token), 'sha256'), 'hex')
   FOR UPDATE;
  IF tok.id IS NULL OR tok.revoked_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_INVALID');
  END IF;
  IF tok.consumed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_USED');
  END IF;
  IF tok.expires_at <= now() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_EXPIRED');
  END IF;
  IF tok.order_id IS DISTINCT FROM p_order_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_ORDER_MISMATCH');
  END IF;
  SELECT * INTO v_ride FROM public.rides WHERE id = tok.ride_id FOR UPDATE;
  IF v_ride.id IS NULL OR v_ride.driver_id IS DISTINCT FROM tok.driver_id
     OR v_order.driver_id IS DISTINCT FROM tok.driver_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_MISMATCH');
  END IF;
  IF v_ride.status NOT IN ('matched', 'arrived') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RIDE_NOT_READY', 'ride_status', v_ride.status);
  END IF;
  IF v_order.status NOT IN ('preparing', 'ready') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_READY', 'status', v_order.status);
  END IF;
  -- 614's operational gate, re-checked at the scan (the captain may have
  -- been suspended between minting the QR and reaching the till). Refused
  -- before the token is consumed, so a reinstated captain can scan again.
  IF NOT public._driver_operational(tok.driver_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_NOT_OPERATIONAL');
  END IF;

  UPDATE public.captain_pickup_tokens
     SET consumed_at = now(), consumed_by_user_id = a.user_id,
         consumed_staff_id = a.staff_id, consumed_device_id = a.device_id
   WHERE id = tok.id;
  -- The scan is the handover: a still-preparing order becomes ready, then
  -- the ride starts and the 217 sync trigger moves the order to delivering.
  IF v_order.status = 'preparing' THEN
    UPDATE public.orders SET status = 'ready', updated_at = now() WHERE id = p_order_id;
  END IF;
  UPDATE public.rides SET status = 'inTrip', started_at = now(), picked_up_at = now()
   WHERE id = v_ride.id;
  INSERT INTO public.trip_events(ride_id, event_type, actor) VALUES (v_ride.id, 'picked_up', 'cashier');
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'delivering',
    'order_id', p_order_id, 'ride_id', v_ride.id, 'driver_id', tok.driver_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_start_delivery(uuid, uuid, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_start_delivery(uuid, uuid, text, uuid, text) TO authenticated;

-- ─── 6. cashier: the till's live order list ───────────────────────────────
CREATE OR REPLACE FUNCTION public.cashier_orders_list(
  p_merchant_id uuid, p_device_id uuid, p_device_secret text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  a public.cashier_actor_t;
  v_orders jsonb;
  v_pending int;
BEGIN
  a := public._cashier_actor(p_merchant_id, 'can_manage_orders', p_device_id, p_device_secret, true);
  SELECT COALESCE(jsonb_agg(x ORDER BY x_created), '[]'::jsonb), COALESCE(sum(x_pending), 0)
    INTO v_orders, v_pending
    FROM (
      SELECT o.created_at AS x_created,
             CASE WHEN o.status = 'pending' THEN 1 ELSE 0 END AS x_pending,
             jsonb_build_object(
               'id', o.id,
               'status', o.status,
               'dispatch_status', o.dispatch_status,
               'total_amount', o.total_amount,
               'delivery_fee', o.delivery_fee,
               'payment_method', o.payment_method,
               'payment_status', o.payment_status,
               'items', COALESCE(o.items, '[]'::jsonb),
               'item_count', CASE WHEN jsonb_typeof(o.items) = 'array' THEN jsonb_array_length(o.items) ELSE 0 END,
               'recipient_name', to_jsonb(o)->>'recipient_name',
               'driver_id', o.driver_id,
               'driver_name', r.driver_name,
               'ride_id', r.id,
               'ride_status', r.status,
               'created_at', o.created_at,
               'updated_at', o.updated_at) AS x
        FROM public.orders o
        LEFT JOIN LATERAL (
          SELECT rr.id, rr.status, rr.driver_name FROM public.rides rr
           WHERE rr.order_id = o.id AND rr.status IN ('searching', 'matched', 'arrived', 'inTrip')
           ORDER BY rr.created_at DESC LIMIT 1) r ON true
       WHERE o.merchant_id = p_merchant_id
         AND o.status IN ('pending', 'confirmed', 'preparing', 'ready', 'delivering')
    ) s;
  RETURN jsonb_build_object('ok', true, 'pending_count', v_pending, 'orders', v_orders);
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_orders_list(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_orders_list(uuid, uuid, text) TO authenticated;

-- ─── 7. start_trip: at a till shop the pickup happens at the till ────────
DO $patch$
DECLARE
  v_def text;
  v_anchor_re text := 'IF NOT public\._749_trip_token_ok\(\s*p_ride_id\s*,\s*p_otp\s*\)\s*AND NOT public\._verify_delivery_handoff\(\s*p_ride_id\s*,\s*''pickup''\s*,\s*p_otp\s*\) THEN';
  v_guard text := 'IF r.order_id IS NOT NULL AND NOT public._749_trip_token_ok(p_ride_id, p_otp) AND EXISTS ('
    || 'SELECT 1 FROM public.orders o JOIN public.cashier_devices cd '
    || 'ON cd.merchant_id = o.merchant_id AND cd.status = ''active'' '
    || 'WHERE o.id = r.order_id) THEN '
    || 'RETURN jsonb_build_object(''success'', false, ''reason'', ''USE_CASHIER_QR_SCAN''); '
    || 'END IF; ';
  v_n int;
  v_pos int;
BEGIN
  v_def := pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure);
  SELECT count(*) INTO v_n FROM regexp_matches(v_def, v_anchor_re, 'g');
  IF v_n <> 1 THEN
    v_pos := position('_verify_delivery_handoff' IN v_def);
    RAISE EXCEPTION '1375: start_trip anchor appears % times, refusing to guess at a body it does not recognise; body near handoff: %',
      v_n, CASE WHEN v_pos > 0 THEN substring(v_def FROM greatest(v_pos - 60, 1) FOR 200) ELSE '<no handoff call>' END;
  END IF;
  IF position('USE_CASHIER_QR_SCAN' IN v_def) > 0 THEN
    RAISE EXCEPTION '1375: start_trip already carries the cashier QR guard';
  END IF;
  IF position('r rides%ROWTYPE' IN v_def) = 0 AND position('r public.rides%ROWTYPE' IN v_def) = 0 THEN
    RAISE EXCEPTION '1375: start_trip body does not declare r as the ride row; refusing';
  END IF;
  EXECUTE regexp_replace(v_def, v_anchor_re, v_guard || '\&');
END
$patch$;

-- ─── postchecks ───────────────────────────────────────────────────────────
DO $post$
BEGIN
  IF to_regclass('public.order_status_events') IS NULL
     OR to_regclass('public.captain_pickup_tokens') IS NULL
     OR to_regprocedure('public.cashier_start_preparing(uuid,uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.cashier_start_delivery(uuid,uuid,text,uuid,text)') IS NULL
     OR to_regprocedure('public.cashier_orders_list(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.captain_create_pickup_token(uuid)') IS NULL THEN
    RAISE EXCEPTION '1375 postcheck failed: an object is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'orders_status_event_trg' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1375 postcheck failed: status event trigger missing';
  END IF;
  IF position('USE_CASHIER_QR_SCAN' IN pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1375 postcheck failed: start_trip guard missing';
  END IF;
  IF has_function_privilege('anon', 'public.cashier_start_delivery(uuid,uuid,text,uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.captain_create_pickup_token(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1375 postcheck failed: anon can execute a 1375 RPC';
  END IF;
END
$post$;

NOTIFY pgrst, 'reload schema';
