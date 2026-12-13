-- Rollback for 1379 (merchant-app pickup scan).
-- Puts back the 1375 state: start_trip refuses the OTP pickup only at a shop
-- with an active cashier device, cashier_start_delivery is 1375's own body
-- again, and merchant_start_delivery and _pickup_token_handover are gone.
-- resolve_my_merchant returns to 835's body (no staff branch), the staff
-- SELECT policies on orders and order_items are dropped and the staff
-- helper with them; the owner policies were never touched. Arrivals a
-- scan recorded on a matched ride stay recorded (they are evidence, not
-- configuration), as do tokens consumed and orders moved while 1379 was
-- live; their order_status_events rows keep actor_kind 'merchant_app'.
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

-- Staff order reads go away with the scan that needed them.
DROP POLICY IF EXISTS orders_select_merchant_staff ON public.orders;
DROP POLICY IF EXISTS order_items_select_merchant_staff ON public.order_items;
DROP FUNCTION IF EXISTS public._merchant_staff_can_manage_orders(uuid);

-- resolve_my_merchant as 835 left it (the shop lock, no staff branch).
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

NOTIFY pgrst, 'reload schema';
