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
--      picked_up trip event with the caller's actor name. On a ride still
--      'matched' the scan is also the captain's arrival, so it first
--      records that arrival in 1338's shape (arrived_at,
--      driver_arrived_confirmed, the road-distance estimate from a fix at
--      most 5 minutes old, verified within 300 m, a 'driver_arrived' trip
--      event by the scanning actor) and only then starts the trip: a ride
--      must not reach inTrip with no arrival on record, or the 1338
--      penalty evidence and every arrived_at reader would read a trip
--      that never arrived. A missing or stale fix records an unverified
--      arrival and never blocks the handover, as in 1338.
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
--      A shop that runs an active cashier device is refused here with
--      USE_CASHIER_QR_SCAN, after the caller's identity is resolved and
--      before anything is consumed: at a till shop the handover happens
--      at the till (1375), and the app must not become a way around the
--      till's device, entitlement and audit trail. This is the same code
--      start_trip returns, which the captain app already maps to its
--      pickup QR page.
--   4. start_trip guard - the captain's OTP start is refused with
--      USE_CASHIER_QR_SCAN for every ride whose order belongs to a merchant,
--      at a till shop or not: the QR handover is the pickup everywhere. The
--      code is 1375's, which the captain app already maps to its pickup QR
--      page. A live 749 batch trip token still starts its batch (the
--      merchant's own batch handover). Rides with no order, and rides whose
--      order has no merchant, keep the OTP path unchanged.
--      The 1375 guard text is swapped for the new one; the patch refuses if
--      the 1375 text is not present exactly once.
--   5. Staff can actually reach the scan in the app. Two gaps kept them
--      out: resolve_my_merchant (835) has no staff branch, so a staff
--      account resolved to null - and a merchant-role staff account would
--      have been provisioned a shop of its own by the self-create branch;
--      and the SELECT policies on orders and order_items name only the
--      merchant owner, so the orders page (which embeds order_items)
--      would show staff an empty list. 1379 adds a staff branch to the
--      resolver before the self-create branch (active staff resolve to
--      their shop; staff who must still change their password resolve to
--      null and create nothing) and one SELECT policy per table for an
--      active staff member whose effective flags carry can_manage_orders,
--      through the SECURITY DEFINER helper
--      _merchant_staff_can_manage_orders. The owner policies are not
--      touched. Writes stay where they were: staff act on orders through
--      the guarded RPCs, not through table writes.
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
     OR to_regprocedure('public.resolve_my_merchant()') IS NULL
     OR to_regclass('public.cashier_devices') IS NULL
     OR to_regclass('public.order_items') IS NULL
     OR to_regclass('public.driver_locations') IS NULL
     OR NOT EXISTS (SELECT 1 FROM pg_proc
                     WHERE pronamespace = 'public'::regnamespace AND proname = 'haversine_km')
     OR (SELECT count(*) FROM pg_attribute
          WHERE attrelid = 'public.rides'::regclass AND NOT attisdropped
            AND attname IN ('arrived_at', 'driver_arrived_confirmed',
                            'arrival_distance_m', 'arrival_location_verified',
                            'picked_up_at')) <> 5
     OR (SELECT count(*) FROM pg_attribute
          WHERE attrelid = 'public.drivers'::regclass AND NOT attisdropped
            AND attname IN ('current_latitude', 'current_longitude',
                            'location_updated_at')) <> 3
     OR NOT EXISTS (SELECT 1 FROM pg_attribute
                     WHERE attrelid = 'public.orders'::regclass
                       AND attname = 'delivery_price_status' AND NOT attisdropped) THEN
    RAISE EXCEPTION '1379 precondition failed: 471/614/706/749/835/1338/1375 objects missing';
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
  v_lat numeric(10,8);
  v_lon numeric(11,8);
  v_fix_at timestamptz;
  v_dist_m numeric(10,1);  -- sized with the column, as in 1338: a far fix records unverified, never overflows
  v_verified boolean := false;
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
  -- A ride still 'matched' has no arrival on record: the captain is at the
  -- counter showing his QR, so the scan records the arrival first, in
  -- 1338's shape, and only then starts the trip. The evidence is 1338's:
  -- a fix at most 5 minutes old, straight line x 1.4, verified within
  -- 300 m of the pickup point. A missing or stale fix records an
  -- unverified arrival; it never blocks the handover. The actor is the
  -- scanning side (p_trip_actor), not 'driver': the captain did not press
  -- arrived, the shop witnessed him at the counter.
  IF v_ride.status = 'matched' THEN
    SELECT COALESCE(d.current_latitude, dl.latitude),
           COALESCE(d.current_longitude, dl.longitude),
           COALESCE(d.location_updated_at, dl.updated_at)
      INTO v_lat, v_lon, v_fix_at
      FROM public.drivers d
      LEFT JOIN public.driver_locations dl ON dl.driver_id = d.id
     WHERE d.id = tok.driver_id;
    IF v_lat IS NOT NULL AND v_lon IS NOT NULL AND v_fix_at IS NOT NULL
       AND v_fix_at > now() - interval '5 minutes' THEN
      v_dist_m := ROUND((1000 * 1.4 * public.haversine_km(
                    v_lat::float8, v_lon::float8,
                    v_ride.pickup_latitude::float8, v_ride.pickup_longitude::float8))::numeric, 1);
      v_verified := v_dist_m <= 300;
    END IF;
    UPDATE public.rides SET status = 'arrived', arrived_at = now(),
      driver_arrived_confirmed = true,
      arrival_distance_m = v_dist_m,
      arrival_location_verified = v_verified
     WHERE id = v_ride.id;
    INSERT INTO public.trip_events(ride_id, event_type, actor) VALUES (v_ride.id, 'driver_arrived', p_trip_actor);
  END IF;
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
  -- A shop that runs a till hands over at the till: the app scan must not
  -- bypass the till's device, entitlement and audit trail. Refused after
  -- the caller is resolved (so another shop's caller still reads
  -- NOT_FOUND) and before the handover, so the token stays unconsumed
  -- for the till scan.
  IF EXISTS (SELECT 1 FROM public.cashier_devices cd
              WHERE cd.merchant_id = v_merchant_id AND cd.status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'USE_CASHIER_QR_SCAN');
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

-- ─── 5. staff reach their shop's orders in the merchant app ──────────────
-- The scan above accepts staff, but the app could not get them there:
-- resolve_my_merchant (835) has no staff branch, and the SELECT policies
-- on orders and order_items name only the merchant owner (359/426/587),
-- so a staff sign-in resolved to no shop and would have read an empty
-- orders page. This section closes both gaps without touching the owner
-- policies or any write path.

-- One helper for the two policies, in the shape of 359's owner helper:
-- SECURITY DEFINER so the policy can read merchant_staff past its own
-- RLS, STABLE, and the same effective-flags rule the scan applies (471:
-- the cashier role never carries can_manage_orders). The owner is not
-- staff: an owner who also holds a staff row reads through the owner
-- policy, exactly as merchant_start_delivery treats them.
CREATE OR REPLACE FUNCTION public._merchant_staff_can_manage_orders(p_merchant_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.merchant_staff s
     WHERE s.merchant_id = p_merchant_id
       AND s.user_id = auth.uid()
       AND s.is_active AND NOT s.must_change_password
       AND (public._cashier_effective_flags(s.role, s.permissions, '{}'::jsonb) ->> 'can_manage_orders')::boolean IS TRUE
  ) AND NOT public._is_merchant_owner_only(p_merchant_id);
$$;
REVOKE ALL ON FUNCTION public._merchant_staff_can_manage_orders(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._merchant_staff_can_manage_orders(uuid) TO authenticated;

DROP POLICY IF EXISTS orders_select_merchant_staff ON public.orders;
CREATE POLICY orders_select_merchant_staff ON public.orders
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (public._merchant_staff_can_manage_orders(merchant_id));

-- The orders page embeds order_items; without the same read there the
-- embed returns empty item lists for staff (587's F1, one actor later).
DROP POLICY IF EXISTS order_items_select_merchant_staff ON public.order_items;
CREATE POLICY order_items_select_merchant_staff ON public.order_items
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.orders o
                  WHERE o.id = order_items.order_id
                    AND public._merchant_staff_can_manage_orders(o.merchant_id)));

-- resolve_my_merchant: 835's body with a staff branch before the
-- self-create branch, and nothing else touched. Active staff resolve to
-- their shop; staff who must still change their password resolve to
-- null, so the self-create branch can never provision a shop of their
-- own for a staff account.
CREATE OR REPLACE FUNCTION public.resolve_my_merchant()
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_active_cat text;
  v_owned uuid;
  v_user record;
  v_seeded uuid;
  v_seeded_count integer;
  v_is_staff boolean;
  v_approved boolean;
  v_staff_merchant uuid;
  v_staff_must_change boolean;
begin
  if v_uid is null then
    return null;
  end if;

  -- 835: the cashier's create path (796) serializes on this same key. Without
  -- it a startup resolve and a create-my-shop call, or two devices, can both
  -- read "no shop" and both insert. merchants.owner_user_id has no unique
  -- constraint, so nothing rejects the second row and later resolves can pick
  -- the other shop. One shop per account is the contract; this is where it is
  -- enforced.
  perform pg_catalog.pg_advisory_xact_lock(hashtext('cashier_shop:' || v_uid::text)::bigint);

  select id, full_name, email, phone, role, user_type, verification_status,
         active_provider_category
    into v_user from public.users where id = v_uid;
  v_active_cat := v_user.active_provider_category;

  -- Provider app entry is a lookup only. Approval owns target provisioning.
  if v_user.role = 'provider' or v_user.user_type = 'provider' then
    if public._is_home_service_category(v_active_cat) then return null; end if;
    select m.id into v_owned
      from public.provider_business_profiles p
      join public.merchants m on m.id = p.merchant_id
     where p.user_id = v_uid and p.status = 'approved'
       and m.owner_user_id = v_uid
       and not public._is_home_service_category(p.category_type)
       and (nullif(btrim(v_active_cat), '') is null
            or lower(p.category_type) = lower(v_active_cat))
     order by p.created_at asc limit 1;
    return v_owned;
  end if;

  if v_active_cat is not null and btrim(v_active_cat) <> '' and not public._is_home_service_category(v_active_cat) then
    select id into v_owned
      from public.merchants
     where owner_user_id = v_uid and lower(type) = lower(v_active_cat)
     order by created_at asc
     limit 1;
    if v_owned is not null then
      return v_owned;
    end if;
  end if;

  select id into v_owned
    from public.merchants
   where owner_user_id = v_uid
   order by (owner_user_id = v_uid) desc, created_at asc
   limit 1;

  if v_owned is not null then
    return v_owned;
  end if;

  -- 1379: staff resolve to their employer's shop, never to a shop of
  -- their own. This branch sits before the self-create branch below, so
  -- a staff account cannot be provisioned a merchant row by resolving.
  -- Staff who must still change their password resolve to null until
  -- they do (the F7 rule the scan and the policies apply).
  select s.merchant_id, s.must_change_password
    into v_staff_merchant, v_staff_must_change
    from public.merchant_staff s
   where s.user_id = v_uid and s.is_active
   order by s.id asc
   limit 1;
  if found then
    if v_staff_must_change then
      return null;
    end if;
    return v_staff_merchant;
  end if;

  select id, full_name, email, phone, role, user_type, verification_status
    into v_user
    from public.users
   where id = v_uid;

  v_is_staff := v_user.role in ('owner', 'admin');
  v_approved := v_user.verification_status = 'approved';

  -- 617: staff never auto-create a store (was: active + open).
  if v_user.id is not null and (
    v_user.role in ('merchant', 'provider')
    or v_user.user_type in ('merchant', 'provider')
  ) then
    insert into public.merchants (
      owner_user_id, name, email, phone, type, status, is_open,
      delivery_fee, min_order, delivery_time_min, rating
    )
    values (
      v_uid,
      coalesce(nullif(btrim(v_user.full_name), ''), 'Delwaqty Store'),
      coalesce(v_user.email, ''),
      v_user.phone,
      case
        when v_active_cat is not null and not public._is_home_service_category(v_active_cat) then v_active_cat
        when v_user.user_type = 'provider' or v_user.role = 'provider' then 'service'
        else 'restaurant'
      end,
      case when v_is_staff or v_approved then 'active' else 'pending' end,
      case when v_is_staff or v_approved then true else false end,
      15,
      0,
      30,
      0
    )
    returning id into v_owned;

    return v_owned;
  end if;

  return null;
end;
$function$;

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
  IF position('driver_arrived' IN pg_get_functiondef('public._pickup_token_handover(uuid,uuid,text,uuid,uuid,uuid,text)'::regprocedure)) = 0
     OR position('arrival_location_verified' IN pg_get_functiondef('public._pickup_token_handover(uuid,uuid,text,uuid,uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1379 postcheck failed: the handover does not record a matched ride''s arrival';
  END IF;
  IF position('USE_CASHIER_QR_SCAN' IN pg_get_functiondef('public.merchant_start_delivery(uuid,text)'::regprocedure)) = 0
     OR position('cashier_devices' IN pg_get_functiondef('public.merchant_start_delivery(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1379 postcheck failed: merchant_start_delivery does not refuse a till shop';
  END IF;
  IF to_regprocedure('public._merchant_staff_can_manage_orders(uuid)') IS NULL
     OR has_function_privilege('anon', 'public._merchant_staff_can_manage_orders(uuid)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public._merchant_staff_can_manage_orders(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1379 postcheck failed: the staff orders helper is missing or its grants are wrong';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'orders'
                    AND policyname = 'orders_select_merchant_staff' AND cmd = 'SELECT')
     OR NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'order_items'
                    AND policyname = 'order_items_select_merchant_staff' AND cmd = 'SELECT') THEN
    RAISE EXCEPTION '1379 postcheck failed: a staff SELECT policy is missing';
  END IF;
  IF position('v_staff_merchant' IN pg_get_functiondef('public.resolve_my_merchant()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1379 postcheck failed: resolve_my_merchant has no staff branch';
  END IF;
END
$post$;

NOTIFY pgrst, 'reload schema';
