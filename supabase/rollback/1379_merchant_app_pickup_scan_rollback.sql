-- Rollback for 1379 (merchant-app pickup scan).
-- Puts back the 1375 state: start_trip refuses the OTP pickup only at a shop
-- with an active cashier device, cashier_start_delivery is 1375's own body
-- again, and merchant_start_delivery and _pickup_token_handover are gone.
-- Tokens consumed and orders moved while 1379 was live stay as they are;
-- their order_status_events rows keep actor_kind 'merchant_app'.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $unpatch$
DECLARE
  v_def text;
  v_old text := 'IF r.order_id IS NOT NULL AND NOT public._749_trip_token_ok(p_ride_id, p_otp) AND EXISTS ('
    || 'SELECT 1 FROM public.orders o JOIN public.cashier_devices cd '
    || 'ON cd.merchant_id = o.merchant_id AND cd.status = ''active'' '
    || 'WHERE o.id = r.order_id) THEN '
    || 'RETURN jsonb_build_object(''success'', false, ''reason'', ''USE_CASHIER_QR_SCAN''); '
    || 'END IF; ';
  v_new text := 'IF r.order_id IS NOT NULL AND NOT public._749_trip_token_ok(p_ride_id, p_otp) AND EXISTS ('
    || 'SELECT 1 FROM public.orders o '
    || 'WHERE o.id = r.order_id AND o.merchant_id IS NOT NULL) THEN '
    || 'RETURN jsonb_build_object(''success'', false, ''reason'', ''USE_CASHIER_QR_SCAN''); '
    || 'END IF; ';
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1379 rollback: the 1379 start_trip guard appears % times, refusing to guess', v_n;
  END IF;
  EXECUTE replace(v_def, v_new, v_old);
END
$unpatch$;

-- cashier_start_delivery as 1375 left it.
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

DROP FUNCTION IF EXISTS public.merchant_start_delivery(uuid, text);
DROP FUNCTION IF EXISTS public._pickup_token_handover(uuid, uuid, text, uuid, uuid, uuid, text);

NOTIFY pgrst, 'reload schema';
