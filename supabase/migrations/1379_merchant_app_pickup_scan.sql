-- 1379: merchant-app pickup scan.
--
-- Founder decision 2026-12-13: «اى محل مفيش فيه برنامج كاشير يبدء مسح ال qr
-- من برنامج التاجر من موبايل التاجر الى طلب الاوردر او من ينوب عنه فى المحل
-- من تحت حساب التاجر للموظفين الى انمو تحت حساب التاجر نفسه» - at a shop
-- with no cashier program, the captain's pickup QR is scanned from the
-- merchant app, on the phone of the merchant who received the order or of a
-- staff member working under that merchant's account. That scan starts the
-- delivery.
--
-- What this changes:
--   1. _pickup_token_handover - the token-consume half of 1375's
--      cashier_start_delivery, moved into one internal function so the till
--      and the merchant app run the same checks in the same order: order of
--      this shop, token present, known and not revoked, not used, not
--      expired, for this order, same captain on ride and order, ride
--      matched/arrived, order preparing/ready, no delivery price proposal
--      outstanding (706, PRICE_NOT_AGREED - see below), captain operational
--      (614).
--      The scan consumes the token, moves a preparing order to ready, starts
--      the ride (the 217 sync moves the order to delivering) and records a
--      picked_up trip event with the caller's actor name.
--   2. cashier_start_delivery is re-issued as its 1375 actor check followed
--      by that function. Its signature, grants, refusal codes, order of
--      checks and recorded actor ('cashier') are 1375's, with one addition:
--      PRICE_NOT_AGREED. start_trip has refused the OTP pickup while a 706
--      price proposal is outstanding since 706; 1375's till scan did not
--      check it, so a till could hand over goods whose delivery price the
--      captain had not accepted. Now that the scan is the pickup at every
--      merchant shop (4 below), the same guard sits on the shared path.
--   3. merchant_start_delivery(p_order_id, p_token) - the merchant app's
--      scan. Callable by the order's merchant owner, or by an active staff
--      member of that merchant (is_active, NOT must_change_password, the F7
--      rule) whose effective flags carry can_manage_orders (role default:
--      kitchen and branch_manager; never a cashier). No cashier device and
--      no cashier entitlement: this is the path for shops without a till.
--      An order the caller cannot act on reads NOT_FOUND (no oracle); a
--      suspended or rejected shop, an inactive caller account or staff
--      without the flag read NOT_ALLOWED. The actor is stamped into
--      order_status_events as 'merchant_app' (staff id set for staff) and
--      the trip event actor is 'merchant'.
--      orders has no branch column, so a branch-bound staff member acts on
--      any order of their shop - the same reach a cashier device bound to a
--      branch has under 1375.
--   4. start_trip guard - the captain's OTP start is refused with
--      USE_CASHIER_QR_SCAN for every ride whose order belongs to a merchant,
--      at a till shop or not: the QR handover is the pickup everywhere. The
--      code is 1375's, which the captain app already maps to its pickup QR
--      page. A live 749 batch trip token still starts its batch (the
--      merchant's own batch handover). Rides with no order, and rides whose
--      order has no merchant, keep the OTP path unchanged.
--      The 1375 guard text is swapped for the new one; the patch refuses if
--      the 1375 text is not present exactly once.
--
-- The client never decides a status: every transition is checked and
-- written here, and refusals return a named code the app shows as text.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $pre$
BEGIN
  IF to_regprocedure('public.cashier_start_delivery(uuid,uuid,text,uuid,text)') IS NULL
     OR to_regprocedure('public.captain_create_pickup_token(uuid)') IS NULL
     OR to_regclass('public.captain_pickup_tokens') IS NULL
     OR to_regclass('public.order_status_events') IS NULL
     OR to_regprocedure('public._cashier_actor(uuid,text,uuid,text,boolean)') IS NULL
     OR to_regprocedure('public._cashier_effective_flags(text,jsonb,jsonb)') IS NULL
     OR to_regprocedure('public._is_merchant_owner_only(uuid)') IS NULL
     OR to_regprocedure('public._driver_operational(uuid)') IS NULL
     OR to_regprocedure('public._749_trip_token_ok(uuid,text)') IS NULL
     OR to_regprocedure('public.start_trip(uuid,uuid,text)') IS NULL
     OR to_regclass('public.merchant_staff') IS NULL
     OR NOT EXISTS (SELECT 1 FROM pg_attribute
                     WHERE attrelid = 'public.orders'::regclass
                       AND attname = 'delivery_price_status' AND NOT attisdropped) THEN
    RAISE EXCEPTION '1379 precondition failed: 471/614/706/749/1375 objects missing';
  END IF;
  IF to_regprocedure('public.merchant_start_delivery(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1379: already applied (merchant_start_delivery exists)';
  END IF;
END
$pre$;

-- ─── 1. the shared token handover (1375's consume half) ──────────────────
-- Internal only: the caller has already established who is acting for which
-- shop, and passes the actor columns it wants recorded on the token.
CREATE OR REPLACE FUNCTION public._pickup_token_handover(
  p_merchant_id uuid, p_order_id uuid, p_token text,
  p_user_id uuid, p_staff_id uuid, p_device_id uuid, p_trip_actor text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order public.orders;
  v_ride public.rides;
  tok public.captain_pickup_tokens;
BEGIN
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
  -- 706's price guard, the one start_trip applies to the OTP pickup: while a
  -- delivery price proposal is outstanding the goods do not leave the shop.
  -- 1375's till scan skipped it; with the scan now the pickup at every
  -- merchant shop, the guard has to live on this path too.
  IF v_order.delivery_price_status = 'proposed' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PRICE_NOT_AGREED');
  END IF;
  -- 614's operational gate, re-checked at the scan (the captain may have
  -- been suspended between minting the QR and reaching the shop). Refused
  -- before the token is consumed, so a reinstated captain can scan again.
  IF NOT public._driver_operational(tok.driver_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_NOT_OPERATIONAL');
  END IF;

  UPDATE public.captain_pickup_tokens
     SET consumed_at = now(), consumed_by_user_id = p_user_id,
         consumed_staff_id = p_staff_id, consumed_device_id = p_device_id
   WHERE id = tok.id;
  -- The scan is the handover: a still-preparing order becomes ready, then
  -- the ride starts and the 217 sync trigger moves the order to delivering.
  IF v_order.status = 'preparing' THEN
    UPDATE public.orders SET status = 'ready', updated_at = now() WHERE id = p_order_id;
  END IF;
  UPDATE public.rides SET status = 'inTrip', started_at = now(), picked_up_at = now()
   WHERE id = v_ride.id;
  INSERT INTO public.trip_events(ride_id, event_type, actor) VALUES (v_ride.id, 'picked_up', p_trip_actor);
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'delivering',
    'order_id', p_order_id, 'ride_id', v_ride.id, 'driver_id', tok.driver_id);
END;
$function$;
REVOKE ALL ON FUNCTION public._pickup_token_handover(uuid, uuid, text, uuid, uuid, uuid, text)
  FROM PUBLIC, anon, authenticated;

-- ─── 2. cashier_start_delivery: 1375's actor check + the shared handover ─
CREATE OR REPLACE FUNCTION public.cashier_start_delivery(
  p_merchant_id uuid, p_order_id uuid, p_token text, p_device_id uuid, p_device_secret text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  a public.cashier_actor_t;
BEGIN
  a := public._cashier_actor(p_merchant_id, 'can_manage_orders', p_device_id, p_device_secret, true);
  PERFORM set_config('app.order_actor_kind', 'cashier', true);
  PERFORM set_config('app.order_actor_staff_id', COALESCE(a.staff_id::text, ''), true);
  PERFORM set_config('app.order_actor_device_id', COALESCE(a.device_id::text, ''), true);
  RETURN public._pickup_token_handover(
    p_merchant_id, p_order_id, p_token, a.user_id, a.staff_id, a.device_id, 'cashier');
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_start_delivery(uuid, uuid, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_start_delivery(uuid, uuid, text, uuid, text) TO authenticated;

-- ─── 3. merchant app: scan the captain QR, start the delivery ────────────
CREATE OR REPLACE FUNCTION public.merchant_start_delivery(p_order_id uuid, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant_id uuid;
  v_m public.merchants%ROWTYPE;
  v_s public.merchant_staff%ROWTYPE;
  v_staff_id uuid;
  v_flags jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT merchant_id INTO v_merchant_id FROM public.orders WHERE id = p_order_id;
  IF v_merchant_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT * INTO v_m FROM public.merchants WHERE id = v_merchant_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- who is calling (live read every call): the owner, or a live staff member
  -- of this shop. Anyone else learns nothing about the order.
  IF public._is_merchant_owner_only(v_merchant_id) THEN
    v_staff_id := NULL;
  ELSE
    SELECT * INTO v_s FROM public.merchant_staff
     WHERE merchant_id = v_merchant_id AND user_id = v_uid AND is_active AND NOT must_change_password;
    IF NOT FOUND OR v_s.user_id = v_m.id OR v_s.user_id = v_m.owner_user_id THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
    END IF;
    v_flags := public._cashier_effective_flags(v_s.role, v_s.permissions, '{}'::jsonb);
    IF (v_flags ->> 'can_manage_orders')::boolean IS NOT TRUE THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOT_ALLOWED');
    END IF;
    v_staff_id := v_s.id;
  END IF;
  -- The shop and the caller's account must both be live (471/g1-g2).
  IF v_m.status IN ('suspended', 'rejected') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_ALLOWED');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_ALLOWED');
  END IF;

  PERFORM set_config('app.order_actor_kind', 'merchant_app', true);
  PERFORM set_config('app.order_actor_staff_id', COALESCE(v_staff_id::text, ''), true);
  PERFORM set_config('app.order_actor_device_id', '', true);
  RETURN public._pickup_token_handover(
    v_merchant_id, p_order_id, p_token, v_uid, v_staff_id, NULL, 'merchant');
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_start_delivery(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_start_delivery(uuid, text) TO authenticated;

-- ─── 4. start_trip: the OTP pickup is closed at every merchant shop ──────
DO $patch$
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
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1379: the 1375 start_trip guard appears % times, refusing to guess', v_n;
  END IF;
  IF position(v_new IN v_def) > 0 THEN
    RAISE EXCEPTION '1379: start_trip already carries the merchant-shop guard';
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END
$patch$;

-- ─── postchecks ───────────────────────────────────────────────────────────
DO $post$
DECLARE
  v_def text := pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure);
BEGIN
  IF to_regprocedure('public.merchant_start_delivery(uuid,text)') IS NULL
     OR to_regprocedure('public._pickup_token_handover(uuid,uuid,text,uuid,uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1379 postcheck failed: an object is missing';
  END IF;
  IF position('o.merchant_id IS NOT NULL) THEN RETURN jsonb_build_object(''success'', false, ''reason'', ''USE_CASHIER_QR_SCAN'')' IN v_def) = 0
     OR position('JOIN public.cashier_devices cd' IN v_def) > 0 THEN
    RAISE EXCEPTION '1379 postcheck failed: start_trip does not carry the merchant-shop guard';
  END IF;
  IF position('_pickup_token_handover' IN pg_get_functiondef('public.cashier_start_delivery(uuid,uuid,text,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1379 postcheck failed: cashier_start_delivery does not use the shared handover';
  END IF;
  IF has_function_privilege('anon', 'public.merchant_start_delivery(uuid,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.merchant_start_delivery(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1379 postcheck failed: merchant_start_delivery grants are wrong';
  END IF;
  IF has_function_privilege('anon', 'public._pickup_token_handover(uuid,uuid,text,uuid,uuid,uuid,text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._pickup_token_handover(uuid,uuid,text,uuid,uuid,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1379 postcheck failed: a client role can execute _pickup_token_handover';
  END IF;
  IF has_function_privilege('anon', 'public.cashier_start_delivery(uuid,uuid,text,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1379 postcheck failed: anon can execute cashier_start_delivery';
  END IF;
END
$post$;

NOTIFY pgrst, 'reload schema';
