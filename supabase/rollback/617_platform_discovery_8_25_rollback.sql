-- Rollback for 617: restores the function bodies, policies, grants and view
-- that existed before 617 and removes the objects 617 added.
-- Pre-images: taken from a database with every migration through 616
-- applied (sorted order, 617 last), so the bodies include 609-616 changes
-- (610 gates, 612 owner exemption, 613 order permission gates, 614 driver
-- gates, 615 cashier sync). Each restored function is guarded: it is
-- replaced only if the live body is still byte-identical to the one 617
-- left (md5 of prosrc); a function changed after 617 is skipped with a
-- NOTICE and must be reviewed by hand. Anything applied after 617 means
-- this file must be re-generated against that state first.
-- Table grants removed by 617 item 17 are re-granted as they were in that
-- pre-617 database; check them against live before running.
-- The table commission_rate_missing_events is kept: dropping it would
-- delete recorded rows. With its policy removed below it is unreadable by
-- clients.
-- Low #1244: a skipped restore must not stay quiet. Every guard records its
-- skip here and the final block raises, so a partial rollback is loud.
CREATE TEMPORARY TABLE IF NOT EXISTS _rollback_617_skips(fname text PRIMARY KEY);

DO $r$
BEGIN
  IF to_regprocedure('public._merchant_owner_or_scoped_admin(uuid)') IS NULL THEN
    RAISE EXCEPTION '617 rollback: 617 not applied';
  END IF;
END $r$;

DROP POLICY IF EXISTS commission_rate_missing_events_admin_select ON public.commission_rate_missing_events;
DROP POLICY IF EXISTS reservations_select_scoped_admin ON public.reservations;
DROP POLICY IF EXISTS reservations_update_scoped_admin ON public.reservations;
DROP POLICY IF EXISTS inventory_insert_scoped_admin ON public.product_inventory;
DROP POLICY IF EXISTS inventory_update_scoped_admin ON public.product_inventory;
DROP POLICY IF EXISTS inventory_delete_scoped_admin ON public.product_inventory;

DO $rb$
BEGIN
  IF to_regprocedure('public._cashier_has_pro(uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._cashier_has_pro(uuid)'))) = '3055fd838023b874ae85081bf8f4f68d' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public._cashier_has_pro(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- LOW (reviewer follow-up): keep authenticated EXECUTE (RLS dependency)
  -- but answer only for the merchant's owner/scoped admin; other signed-in
  -- callers get false instead of a license-eligibility oracle. service_role
  -- and definer RPC callers carry no uid and pass through.
  SELECT (auth.uid() IS NULL OR public.is_merchant_owner(p_merchant_id))
     AND (
    -- 612: a shop whose owner is a platform-owner user gets pro without a
    -- license row (owner request via WhatsApp 2026-12-02, to be reconfirmed
    -- by owner). Owner-role users only.
    EXISTS (
      SELECT 1 FROM public.merchants m
      WHERE m.id = p_merchant_id AND public._is_owner_uid(m.owner_user_id)
    )
    OR EXISTS (
    SELECT 1 FROM public.cashier_licenses l
    WHERE l.merchant_id = p_merchant_id
      AND l.pro
      AND ((
      l.status IN ('issued','active')
      AND (l.expires_at IS NULL
           OR l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now())
    ) OR (
      -- flipped to expired by a validate call but still inside grace: the
      -- client's grace_until contract keeps it working until grace ends
      l.status = 'expired'
      AND l.expires_at IS NOT NULL
      AND l.expires_at <= now()
      AND l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()
    )  )
  ));
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public._cashier_has_pro(uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public._cashier_has_pro(uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public._resolve_owned_merchant(uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public._resolve_owned_merchant(uuid)'))) = '9fefe97cc7bb92166c76aa54159b4ae5' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public._resolve_owned_merchant(p_merchant_id uuid)
 RETURNS merchants
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_m public.merchants%ROWTYPE;
  v_n int;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  -- Ownership is verified server-side; a caller-supplied id is a CLAIM
  -- until is_merchant_owner proves it (condition 6).
  IF p_merchant_id IS NOT NULL THEN
    SELECT * INTO v_m FROM public.merchants WHERE id = p_merchant_id;
    IF NOT FOUND OR NOT public.is_merchant_owner(v_m.id) THEN
      RAISE EXCEPTION 'merchant not found';
    END IF;
    RETURN v_m;
  END IF;
  SELECT count(*) INTO v_n FROM public.merchants WHERE owner_user_id = v_caller;
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'merchant required';
  END IF;
  SELECT * INTO v_m FROM public.merchants WHERE owner_user_id = v_caller;
  RETURN v_m;
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public._resolve_owned_merchant(uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public._resolve_owned_merchant(uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.cashier_license_check(uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.cashier_license_check(uuid)'))) = 'f4ebee055cf02efeed5743f0df01a95b' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.cashier_license_check(p_merchant_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 419 v2 (review #128): entitlement is an explicit ELIGIBILITY predicate
  -- over the merchant's licenses, never a status rank. Eligible:
  --   issued/active within expiry+grace (NULL expires_at = lifetime), or
  --   expired-but-inside-grace (validate's grace_until contract).
  -- 'expired' with a future/NULL expires_at is inconsistent data: it fails
  -- closed because the expired branch requires expires_at <= now().
  -- A suspended row does NOT block a merchant holding another eligible
  -- license; a merchant with only suspended/past-grace rows is denied.
  -- Security reviewer (LOW): no status oracle for arbitrary signed-in
  -- users - owner or scoped admin only; service_role calls carry no uid
  -- and pass through.
  IF auth.uid() IS NOT NULL AND NOT public.is_merchant_owner(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 612: a shop whose owner is a platform-owner user is exempt from cashier
  -- licensing entirely (owner request via WhatsApp 2026-12-02, to be
  -- reconfirmed by owner). Keyed on the shop's owner_user_id, not the
  -- caller; owner-role users only, no widening for admins or merchants.
  IF EXISTS (
    SELECT 1 FROM public.merchants m
    WHERE m.id = p_merchant_id AND public._is_owner_uid(m.owner_user_id)
  ) THEN
    RETURN NULL;
  END IF;
  RETURN (
    SELECT CASE
      WHEN EXISTS (
        SELECT 1 FROM public.cashier_licenses l
        WHERE l.merchant_id = p_merchant_id AND (
          (l.status IN ('issued','active')
           AND (l.expires_at IS NULL
                OR l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()))
          OR (l.status = 'expired'
              AND l.expires_at IS NOT NULL
              AND l.expires_at <= now()
              AND l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()))
      ) THEN NULL
      WHEN NOT EXISTS (SELECT 1 FROM public.cashier_licenses l WHERE l.merchant_id = p_merchant_id)
        THEN 'LICENSE_REQUIRED'
      WHEN EXISTS (SELECT 1 FROM public.cashier_licenses l WHERE l.merchant_id = p_merchant_id AND l.status = 'suspended')
        THEN 'LICENSE_SUSPENDED'
      ELSE 'LICENSE_EXPIRED'
    END
  );
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.cashier_license_check(uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.cashier_license_check(uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.cashier_license_issue(uuid,text,integer,boolean)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.cashier_license_issue(uuid,text,integer,boolean)'))) = '94f9c980ae1f371da66db8b67a7ad58a' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.cashier_license_issue(p_merchant_id uuid, p_plan text, p_days integer DEFAULT NULL::integer, p_pro boolean DEFAULT NULL::boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_days integer;
  v_code text;
  v_id uuid;
  v_expires timestamptz;
  v_pro boolean;
  v_try integer := 0;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  IF p_plan NOT IN ('trial','core_monthly','core_quarterly','core_semiannual','core_annual','core_lifetime') THEN
    RAISE EXCEPTION 'Invalid plan %', p_plan;
  END IF;
  IF p_plan <> 'trial' AND NOT public._is_country_admin_uid(auth.uid()) THEN
    RAISE EXCEPTION 'PAID_PLANS_REQUIRE_ADMIN';
  END IF;
  IF NOT public.is_merchant_owner(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  v_pro := COALESCE(p_pro, p_plan = 'trial');
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext(p_merchant_id::text)::bigint);
  IF p_plan = 'trial' AND EXISTS (
    SELECT 1 FROM public.cashier_licenses l
    WHERE l.merchant_id = p_merchant_id AND l.plan = 'trial') THEN
    RAISE EXCEPTION 'TRIAL_ALREADY_USED';
  END IF;
  IF p_plan = 'trial' THEN
    v_days := 30;
  ELSE
    IF p_days IS NOT NULL AND (p_days < 1 OR p_days > 400) THEN
      RAISE EXCEPTION 'INVALID_DAYS';
    END IF;
    v_days := COALESCE(p_days, CASE p_plan
      WHEN 'core_monthly' THEN 30 WHEN 'core_quarterly' THEN 90
      WHEN 'core_semiannual' THEN 180 WHEN 'core_annual' THEN 365 ELSE NULL END);
  END IF;
  v_expires := CASE WHEN v_days IS NULL THEN NULL ELSE now() + (v_days || ' days')::interval END;
  v_id := gen_random_uuid();
  -- 12 random digits from a CSPRNG-backed uuid (60 bits mod 10^12), bounded retry.
  LOOP
    v_try := v_try + 1;
    v_code := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 14, 15))::bit(60)::bigint
                    % 1000000000000)::text, 12, '0');
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.cashier_licenses WHERE short_code = v_code OR license_key = v_code);
    IF v_try >= 5 THEN RAISE EXCEPTION 'KEY_GENERATION_FAILED'; END IF;
  END LOOP;
  INSERT INTO public.cashier_licenses (id, merchant_id, license_key, short_code, plan, pro, status, expires_at, created_by)
  VALUES (v_id, p_merchant_id, v_code, v_code, p_plan, v_pro,
          CASE WHEN p_plan = 'trial' THEN 'active' ELSE 'issued' END,
          v_expires, v_uid);
  INSERT INTO public.cashier_license_events (license_id, kind, detail)
  VALUES (v_id, 'issued', jsonb_build_object('plan', p_plan, 'pro', v_pro, 'expires_at', v_expires));
  RETURN jsonb_build_object('ok', true, 'license_id', v_id,
                            'license_key', public._cashier_format_code(v_code),
                            'short_code', v_code,
                            'plan', p_plan, 'pro', v_pro, 'expires_at', v_expires);
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.cashier_license_issue(uuid,text,integer,boolean)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.cashier_license_issue(uuid,text,integer,boolean) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.cashier_license_validate(text,text)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.cashier_license_validate(text,text)'))) = '269bb7626342c4cf1247cf8ea59187fd' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.cashier_license_validate(p_license_key text, p_device_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_norm text;
  v_l record;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  v_norm := public._cashier_normalize_key(p_license_key);
  SELECT * INTO v_l FROM public.cashier_licenses
   WHERE short_code = v_norm OR license_key = v_norm
   ORDER BY (short_code = v_norm) DESC LIMIT 1 FOR UPDATE;
  -- Throttle applies ONLY to the failure branches. Already throttled: answer
  -- TOO_MANY_ATTEMPTS and record nothing new. Otherwise record and answer the
  -- usual reason. A key the caller owns never reaches this code.
  IF NOT FOUND THEN
    IF public._cashier_key_throttled(v_uid) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'TOO_MANY_ATTEMPTS');
    END IF;
    PERFORM public._cashier_key_fail(v_uid);
    RETURN jsonb_build_object('ok', false, 'reason', 'UNKNOWN_KEY');
  END IF;
  IF NOT public.is_merchant_owner(v_l.merchant_id) THEN
    IF public._cashier_key_throttled(v_uid) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'TOO_MANY_ATTEMPTS');
    END IF;
    PERFORM public._cashier_key_fail(v_uid);
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_AUTHORIZED');
  END IF;
  IF v_l.status = 'suspended' THEN RETURN jsonb_build_object('ok', false, 'reason', 'SUSPENDED'); END IF;
  IF v_l.device_id IS NULL AND p_device_id IS NOT NULL THEN
    UPDATE public.cashier_licenses
       SET status = 'active', activated_at = COALESCE(activated_at, now()),
           device_id = p_device_id, updated_at = now()
     WHERE id = v_l.id;
    INSERT INTO public.cashier_license_events (license_id, kind, detail)
    VALUES (v_l.id, 'activated', jsonb_build_object('device_id', p_device_id));
  ELSIF p_device_id IS NOT NULL AND v_l.device_id <> p_device_id THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'BOUND_TO_OTHER_DEVICE');
  END IF;
  IF v_l.expires_at IS NOT NULL AND v_l.expires_at < now() THEN
    UPDATE public.cashier_licenses SET status = 'expired', updated_at = now() WHERE id = v_l.id;
    RETURN jsonb_build_object('ok', false, 'reason', 'EXPIRED',
      'grace_until', v_l.expires_at + (v_l.grace_days || ' days')::interval);
  END IF;
  RETURN jsonb_build_object('ok', true, 'plan', v_l.plan, 'pro', v_l.pro, 'status', 'active',
    'expires_at', v_l.expires_at, 'merchant_id', v_l.merchant_id);
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.cashier_license_validate(text,text)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.cashier_license_validate(text,text) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'))) = '8f1ec5be4dc406853f475e1c72fdb0d0' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.create_order(p_merchant_id uuid, p_items jsonb, p_delivery_address text DEFAULT NULL::text, p_delivery_latitude numeric DEFAULT NULL::numeric, p_delivery_longitude numeric DEFAULT NULL::numeric, p_payment_method text DEFAULT 'cash'::text, p_coupon_code text DEFAULT NULL::text, p_special_instructions text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_status text;
  v_uid uuid := auth.uid();
  v_merchant public.merchants%rowtype;
  v_item jsonb;
  v_product public.products%rowtype;
  v_qty int;
  v_subtotal numeric := 0;
  v_delivery_fee numeric := 0;
  v_discount numeric := 0;
  v_total numeric;
  v_order_id uuid;
  v_coupon jsonb;
  v_coupon_id uuid;
  v_lines jsonb := '[]'::jsonb;
  v_line jsonb;
  v_existing uuid;
  v_stock_touched boolean := false;
  v_unit_price numeric;
  v_modifier_id text;
  v_modifier record;
  v_modifiers jsonb;
  v_selected_groups uuid[];
  v_group record;
  v_max_radius_km numeric;
  v_distance_km numeric;
  v_credit numeric := 0;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;
  if (select u.account_status from public.users u where u.id = v_uid) in ('suspended', 'banned') then
    raise exception 'ACCOUNT_SUSPENDED';
  end if;

  -- Same set as orders_payment_method_check. NULL is rejected explicitly:
  -- NOT IN over a NULL argument is UNKNOWN, not true, so without the IS NULL
  -- disjunct an explicit NULL would slip past this guard (415 review).
  if p_payment_method is null
     or p_payment_method not in ('cash', 'card', 'wallet', 'instapay', 'vodafone_cash') then
    raise exception 'INVALID_PAYMENT_METHOD';
  end if;

  -- 415 (load-test finding): launch rails are cash on delivery, InstaPay and
  -- Vodafone Cash only (decision provenance in the migration header).
  -- Neither wallet debit nor card charging is built, so wallet and card
  -- orders stayed payment_status 'pending' forever and delivered free.
  -- Reject both outright instead of creating unpaid orders.
  if p_payment_method = 'wallet' then
    raise exception 'WALLET_PAYMENT_NOT_AVAILABLE';
  end if;
  if p_payment_method = 'card' then
    raise exception 'CARD_PAYMENT_NOT_AVAILABLE';
  end if;

  -- 566: a key is mandatory (retry safety)
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'INVALID_IDEMPOTENCY_KEY';
  end if;

  -- F4a: an order without delivery coordinates is undispatchable. No
  -- pickup-only order type exists in create_order, so every order must
  -- carry an address and coordinates.
  if p_delivery_latitude is null or p_delivery_longitude is null
     or p_delivery_address is null or btrim(p_delivery_address) = '' then
    raise exception 'MISSING_DELIVERY_LOCATION';
  end if;

  if p_idempotency_key is not null then
    -- 395 (#89): serialize same-key checkouts BEFORE any pricing, stock
    -- decrement or coupon redemption. A concurrent loser waits here until
    -- the winner commits, then sees the order and replays cleanly, so it
    -- never commits its own stock/coupon side effects.
    perform pg_advisory_xact_lock(hashtext(v_uid::text || ':' || p_idempotency_key));
    select id into v_existing from public.orders
    where user_id = v_uid and idempotency_key = p_idempotency_key;
    if v_existing is not null then
      return jsonb_build_object(
        'ok', true, 'order_id', v_existing, 'idempotent_replay', true
      );
    end if;
  end if;

  select * into v_merchant from public.merchants where id = p_merchant_id;
  if not found then
    raise exception 'MERCHANT_NOT_FOUND';
  end if;

  -- A cached cart is not permission to order from a closed/suspended store.
  if v_merchant.status is distinct from 'active' then
    raise exception 'MERCHANT_UNAVAILABLE';
  end if;
  if v_merchant.is_open is distinct from true
     or public.working_hours_open_at(p_merchant_id) is false then
    raise exception 'MERCHANT_CLOSED';
  end if;
  -- 526: a temporary "busy" pause. Browsing and carts stay; placing an order is
  -- refused until busy_until passes (no job needed, it heals by time).
  if v_merchant.busy_until is not null and v_merchant.busy_until > now() then
    raise exception 'MERCHANT_BUSY' using hint = to_char(v_merchant.busy_until at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  end if;

  -- Reviewer batch 21: reject delivery addresses outside the store's
  -- delivery reach. delivery_zones.radius_km circles are centered on the
  -- merchant's own coordinates (the table carries no separate center). With
  -- no active zones configured, merchant_profiles.max_delivery_radius_km is
  -- the fallback. A merchant with neither declares no reach, so no limit is
  -- enforced for them.
  if v_merchant.latitude is not null and v_merchant.longitude is not null
     and p_delivery_latitude is not null and p_delivery_longitude is not null then
    select max(z.radius_km) into v_max_radius_km
    from public.delivery_zones z
    where z.merchant_id = p_merchant_id and z.is_active;
    if v_max_radius_km is null then
      select mp.max_delivery_radius_km into v_max_radius_km
      from public.merchant_profiles mp
      where mp.merchant_id = p_merchant_id and mp.is_active;
    end if;
    if v_max_radius_km is not null then
      v_distance_km := 6371.0 * 2.0 * asin(sqrt(
        pow(sin(radians((p_delivery_latitude - v_merchant.latitude)::double precision / 2.0)), 2.0) +
        cos(radians(v_merchant.latitude::double precision)) *
        cos(radians(p_delivery_latitude::double precision)) *
        pow(sin(radians((p_delivery_longitude - v_merchant.longitude)::double precision / 2.0)), 2.0)
      ));
      if v_distance_km > v_max_radius_km then
        raise exception 'DELIVERY_OUT_OF_ZONE';
      end if;
    end if;
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'EMPTY_CART';
  end if;
  if jsonb_array_length(p_items) > 100 then
    raise exception 'TOO_MANY_ITEMS';
  end if;

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_line := public._price_order_line(p_merchant_id, v_item, true);
    v_stock_touched := v_stock_touched or (v_line->>'stock_decremented')::boolean;
    v_subtotal := v_subtotal + (v_line->>'total_price')::numeric;
    v_lines := v_lines || (v_line - 'stock_decremented' - 'name' - 'name_ar');
  end loop;

  v_delivery_fee := coalesce(v_merchant.delivery_fee, 0);

  if v_merchant.min_order is not null and v_subtotal < v_merchant.min_order then
    raise exception 'BELOW_MIN_ORDER %', v_merchant.min_order;
  end if;

  if p_coupon_code is not null and btrim(p_coupon_code) <> '' then
    v_coupon := public.redeem_coupon(p_coupon_code, v_uid);
    if not (v_coupon->>'success')::boolean then
      raise exception 'COUPON_%', upper(v_coupon->>'reason');
    end if;
    if (v_coupon->>'merchant_id') is not null
       and (v_coupon->>'merchant_id')::uuid <> p_merchant_id then
      raise exception 'COUPON_WRONG_MERCHANT';
    end if;
    if (v_coupon->>'minimum_order') is not null
       and v_subtotal < (v_coupon->>'minimum_order')::numeric then
      raise exception 'COUPON_MIN_ORDER_NOT_MET';
    end if;
    v_coupon_id := (v_coupon->>'coupon_id')::uuid;
    if v_coupon->>'discount_type' = 'percentage' then
      v_discount := round(v_subtotal * (v_coupon->'discount_value')::numeric / 100.0, 2);
    else
      v_discount := (v_coupon->>'discount_value')::numeric;
    end if;
    if (v_coupon->>'maximum_discount') is not null then
      v_discount := least(v_discount, (v_coupon->>'maximum_discount')::numeric);
    end if;
    v_discount := least(v_discount, v_subtotal);
  end if;

  v_total := v_subtotal + v_delivery_fee - v_discount;
  if v_total < 0 then
    v_total := 0;
  end if;

  -- 395: a same-key twin that loses the check-then-insert race blocks on
  -- idx_orders_idempotency_key until the winner commits, then raises
  -- unique_violation; convert it into the same clean replay the sequential
  -- path returns instead of an error.
  begin
    insert into public.orders (
      user_id, merchant_id, merchant_name, status, payment_status,
      payment_method, subtotal, delivery_fee, discount, tax, total_amount,
      coupon_id, delivery_address, delivery_latitude, delivery_longitude,
      special_instructions, items, idempotency_key, dispatch_status,
      stock_decremented
    ) values (
      v_uid, p_merchant_id, v_merchant.name, 'pending', 'pending',
      p_payment_method, v_subtotal, v_delivery_fee, v_discount, 0, v_total,
      v_coupon_id, p_delivery_address, p_delivery_latitude, p_delivery_longitude,
      left(p_special_instructions, 500), v_lines, p_idempotency_key, 'PENDING_DISPATCH',
      v_stock_touched
    )
    returning id into v_order_id;
  exception
    when unique_violation then
      if p_idempotency_key is null then
        raise;
      end if;
      select id into v_existing from public.orders
      where user_id = v_uid and idempotency_key = p_idempotency_key;
      if v_existing is null then
        raise;
      end if;
      return jsonb_build_object(
        'ok', true, 'order_id', v_existing, 'idempotent_replay', true
      );
  end;

  insert into public.order_items (order_id, product_id, product_name, quantity, unit_price, total_price, modifiers)
  select v_order_id,
         (l->>'product_id')::uuid,
         l->>'product_name',
         (l->>'quantity')::int,
         (l->>'unit_price')::numeric,
         (l->>'total_price')::numeric,
         coalesce(l->'modifiers', '[]'::jsonb)
  from jsonb_array_elements(v_lines) l;

  -- 395: the delay-apology gift is spendable here as platform credit. The
  -- server recomputes the amount due; the credit covers up to that amount,
  -- never more than the gift balance, never below zero. The credit ledger
  -- and audit rows are written inside _platform_credit_spend under the
  -- credit-account row lock, so concurrent checkouts cannot double-spend.
  v_credit := public._platform_credit_spend(v_uid, v_order_id, v_total);
  if v_credit > 0 then
    update public.orders
       set total_amount = total_amount - v_credit,
           platform_credit_applied = v_credit,
           updated_at = now()
     where id = v_order_id;
    v_total := v_total - v_credit;
  end if;

  -- 526: auto-accept, cash orders only. The server honours restaurant_settings.auto_accept_orders
  -- for cash: a transfer, wallet or card order needs the merchant to confirm receipt, so it
  -- stays pending. The order moves pending -> confirmed through the same status write a merchant
  -- uses by hand (notify and settlement triggers run as for a manual accept). The
  -- merchant is already known to be active and open here.
  v_status := 'pending';
  if p_payment_method = 'cash'
     and exists (select 1 from public.restaurant_settings rs
                  where rs.merchant_id = p_merchant_id and rs.auto_accept_orders is true) then
    update public.orders set status = 'confirmed', updated_at = now()
     where id = v_order_id and status = 'pending';
    v_status := 'confirmed';
  end if;

  return jsonb_build_object(
    'ok', true,
    'order_id', v_order_id,
    'subtotal', v_subtotal,
    'delivery_fee', v_delivery_fee,
    'discount', v_discount,
    'platform_credit_applied', v_credit,
    'total_amount', v_total,
    'status', v_status,
    'idempotent_replay', false
  );
end;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.delivery_handoff_code(text,uuid,uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.delivery_handoff_code(text,uuid,uuid)'))) = '39805329cd563367ce1186ebc0cbadce' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.delivery_handoff_code(p_stage text, p_ride_id uuid DEFAULT NULL::uuid, p_order_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r rides%ROWTYPE; c delivery_handoff_challenges%ROWTYPE;
BEGIN
 SELECT * INTO r FROM rides WHERE (p_ride_id IS NOT NULL AND id=p_ride_id) OR (p_order_id IS NOT NULL AND order_id=p_order_id) ORDER BY created_at DESC LIMIT 1;
 IF NOT FOUND OR auth.uid() IS NULL OR p_stage NOT IN ('pickup','dropoff') THEN RETURN jsonb_build_object('ok',false,'reason','HANDOFF_UNAVAILABLE'); END IF;
 -- Merchant hands goods over at pickup; the customer/recipient controls dropoff.
 IF (p_stage='pickup' AND NOT ((r.merchant_id IS NOT NULL AND is_merchant_owner(r.merchant_id)) OR (r.merchant_id IS NULL AND r.rider_id=auth.uid())))
    OR (p_stage='dropoff' AND r.rider_id IS DISTINCT FROM auth.uid())
    OR EXISTS(SELECT 1 FROM drivers WHERE id=r.driver_id AND user_id=auth.uid()) THEN
   RETURN jsonb_build_object('ok',false,'reason','FORBIDDEN');
 END IF;
 IF r.status NOT IN ('matched','arrived','inTrip') THEN RETURN jsonb_build_object('ok',false,'reason','HANDOFF_UNAVAILABLE'); END IF;
 SELECT * INTO c FROM delivery_handoff_challenges WHERE ride_id=r.id AND stage=p_stage FOR UPDATE;
 IF NOT FOUND OR c.verified_at IS NOT NULL THEN RETURN jsonb_build_object('ok',false,'reason','HANDOFF_UNAVAILABLE'); END IF;
 IF c.expires_at<=now() THEN
  UPDATE delivery_handoff_challenges SET code=public._new_delivery_handoff_code(),expires_at=now()+interval '24 hours',attempts=0,locked_until=NULL WHERE ride_id=r.id AND stage=p_stage RETURNING * INTO c;
 END IF;
 RETURN jsonb_build_object('ok',true,'code',c.code,'stage',p_stage,'locked_until',c.locked_until);
END; $function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.delivery_handoff_code(text,uuid,uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.delivery_handoff_code(text,uuid,uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.dispatch_delivery(uuid,numeric,integer)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.dispatch_delivery(uuid,numeric,integer)'))) = '2be7498c904450736a752fd0aa108ff4' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.dispatch_delivery(p_ride_id uuid, p_radius_km numeric DEFAULT 10, p_limit integer DEFAULT 5)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ride RECORD;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_ride FROM public.rides WHERE id = p_ride_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'ride_not_found');
  END IF;
  IF NOT (COALESCE(v_ride.rider_id = auth.uid(),false)
      OR (v_ride.merchant_id IS NOT NULL AND public.is_merchant_owner(v_ride.merchant_id))
      OR (v_ride.merchant_id IS NULL AND public._is_country_admin_uid(auth.uid()))) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'FORBIDDEN');
  END IF;
  RETURN public._dispatch_delivery_internal(p_ride_id, p_radius_km, p_limit);
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.dispatch_delivery(uuid,numeric,integer)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.dispatch_delivery(uuid,numeric,integer) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.get_merchant_deliveries(uuid,text)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.get_merchant_deliveries(uuid,text)'))) = '25105bce00b88d8f14aabf55a485a194' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.get_merchant_deliveries(p_merchant_id uuid, p_status text DEFAULT NULL::text)
 RETURNS SETOF rides
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT * FROM rides
  WHERE merchant_id = p_merchant_id
    AND service_type != 'ride'
    AND (p_status IS NULL OR status = p_status)
    AND (EXISTS (
      SELECT 1 FROM public.merchants m
       WHERE m.id = p_merchant_id AND m.owner_user_id = auth.uid()
    ) OR public.is_merchant_owner(p_merchant_id))
  ORDER BY created_at DESC
  LIMIT 50;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.get_merchant_deliveries(uuid,text)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.get_merchant_deliveries(uuid,text) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.is_merchant_owner(uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.is_merchant_owner(uuid)'))) = '9c6c6db1d3546a5011e5a626d1fea1be' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.is_merchant_owner(merchant_uuid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1
      FROM public.merchants m
     WHERE m.id = merchant_uuid
       AND (m.owner_user_id = auth.uid() OR m.id = auth.uid())
  ) OR public._admin_write_scope(
         public._ops_scope_region(public._merchant_region_id(merchant_uuid)));
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.is_merchant_owner(uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.is_merchant_owner(uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.merchant_dispatch_order_driver(uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.merchant_dispatch_order_driver(uuid)'))) = '58df1aef7f787b1208990ce5767d8797' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.merchant_dispatch_order_driver(p_order_id uuid)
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

  -- 613: the admin path inside is_merchant_owner() (regional write scope)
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
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.merchant_dispatch_order_driver(uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.merchant_dispatch_order_driver(uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.merchant_order_contacts(uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.merchant_order_contacts(uuid)'))) = 'fb6fe58cf0666e7ab8af45255e33f077' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.merchant_order_contacts(p_merchant_id uuid)
 RETURNS TABLE(order_id uuid, full_name text, phone text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF NOT (
    public.is_merchant_owner(p_merchant_id)
  ) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  RETURN QUERY
  SELECT o.id, u.full_name, u.phone
  FROM public.orders o
  JOIN public.users u ON u.id = o.user_id
  WHERE o.merchant_id = p_merchant_id;
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.merchant_order_contacts(uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.merchant_order_contacts(uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.merchant_ready_for_dispatch(uuid,uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.merchant_ready_for_dispatch(uuid,uuid)'))) = 'e73e7e9be8dddfe5e6d10f8b738b7501' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.merchant_ready_for_dispatch(p_ride_id uuid, p_merchant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ride RECORD;
BEGIN
  IF NOT (EXISTS (
        SELECT 1 FROM public.merchants m
         WHERE m.id = p_merchant_id AND m.owner_user_id = auth.uid()
      ) OR public.is_merchant_owner(p_merchant_id)) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'FORBIDDEN');
  END IF;

  SELECT * INTO v_ride FROM rides WHERE id = p_ride_id AND merchant_id = p_merchant_id;
  IF v_ride IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'order_not_found');
  END IF;
  IF v_ride.status != 'searching' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'already_dispatched');
  END IF;

  -- The merchant confirms the order is ready; dispatch engine takes over
  RETURN jsonb_build_object('success', true, 'ride_id', p_ride_id);
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.merchant_ready_for_dispatch(uuid,uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.merchant_ready_for_dispatch(uuid,uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.merchant_reject_order(uuid,text)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.merchant_reject_order(uuid,text)'))) = 'c9e926b384f64f46beb653ddcad2349e' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.merchant_reject_order(p_order_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_short text;
  v_owner boolean;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  end if;
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  end if;
  -- 613: the admin path inside is_merchant_owner() (regional write scope)
  -- now also needs ORDER_CANCEL, matching cancel_order (503). The real
  -- merchant owner path is unchanged.
  v_owner := EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = v_order.merchant_id AND m.owner_user_id = v_uid);
  if not v_owner
     and not (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))
              and public.admin_has_permission('ORDER_CANCEL')) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  end if;
  if v_order.status <> 'pending' then
    return jsonb_build_object('ok', false, 'code', 'NOT_PENDING', 'status', v_order.status);
  end if;

  perform public._finalize_order_cancel(
    p_order_id, 'merchant',
    coalesce(nullif(btrim(p_reason), ''), 'رفض المتجر الطلب'),
    true, true, true, 'system');

  v_short := right(p_order_id::text, 6);
  insert into public.notifications (user_id, title, body, type, data, send_push)
  values (v_order.user_id,
          'المتجر اعتذر عن طلبك',
          'المتجر اعتذر عن تنفيذ الطلب رقم ' || v_short || '.' ||
            case when v_order.payment_status = 'paid'
                 then ' رجّعنا فلوسك كاملة في محفظتك.' else '' end ||
            case when v_order.coupon_id is not null
                 then ' والكوبون اللي استخدمته رجعلك تاني.' else '' end,
          'order',
          jsonb_build_object('order_id', p_order_id, 'status', 'cancelled',
                             'reason', 'merchant_rejected'),
          true);
  return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled');
end;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.merchant_reject_order(uuid,text)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.merchant_reject_order(uuid,text) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.order_has_linked_delivery(uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.order_has_linked_delivery(uuid)'))) = 'd412fc6d0863053421e85ea595a7117f' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.order_has_linked_delivery(p_order_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select exists(select 1 from public.rides r join public.orders o on o.id=r.order_id
    where o.id=p_order_id and auth.uid() is not null
      and (public.is_merchant_owner(o.merchant_id)
        or public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(o.merchant_id)))));
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.order_has_linked_delivery(uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.order_has_linked_delivery(uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.orders_guard_sensitive()') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.orders_guard_sensitive()'))) = '490bbe1a6dd09ea2e1511325ea0a28f7' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.orders_guard_sensitive()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  v_merchant_owner boolean;
  v_real_owner boolean;
begin
  -- DEFINER RPCs and backend run as the table owner.
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  v_merchant_owner := public.is_merchant_owner(old.merchant_id);
  -- is_merchant_owner() is also true for any admin in write scope of the merchant's
  -- region, so the admin rule below uses the actual owner row instead.
  v_real_owner := public._is_real_merchant_owner(old.merchant_id);

  -- 503: an admin acting as admin may bare-UPDATE only free-text notes. Status,
  -- payment, money, driver and address columns change through the order RPCs
  -- only. An admin who is also the merchant owner of this order keeps the
  -- merchant rules below.
  if public._is_active_admin_uid(auth.uid()) and not v_real_owner then
    if (to_jsonb(new) - 'notes' - 'special_instructions' - 'updated_at') is distinct from
       (to_jsonb(old) - 'notes' - 'special_instructions' - 'updated_at') then
      raise exception 'order fields are managed by the order RPCs';
    end if;
    return new;
  end if;

  -- Freeze everything except status + updated_at for ALL other direct client writes.
  if (to_jsonb(new) - 'status' - 'updated_at') is distinct from
     (to_jsonb(old) - 'status' - 'updated_at') then
    raise exception 'order fields are managed by the order RPCs';
  end if;

  if new.status is distinct from old.status then
    if not v_merchant_owner then
      raise exception 'order status is managed by the order RPCs';
    end if;
    if new.status='delivering' then
      if old.driver_id is null then raise exception 'DRIVER_REQUIRED'; end if;
      if public.order_has_linked_delivery(old.id) then
        raise exception 'USE_ASSIGNED_DELIVERY_FLOW';
      end if;
    end if;
    -- Forward-only kitchen pairs; delivered/cancelled are terminal here;
    -- completion via merchant_complete_order, cancellation via RPCs.
    if not (
      (old.status = 'pending'   and new.status = 'confirmed') or
      (old.status = 'confirmed' and new.status = 'preparing') or
      (old.status = 'preparing' and new.status = 'ready') or
      (old.status = 'ready'     and new.status = 'delivering')
    ) then
      raise exception 'unsupported order status transition: % -> %', old.status, new.status;
    end if;
  end if;

  return new;
end;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.orders_guard_sensitive()') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.orders_guard_sensitive() changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.redispatch_delayed_order(uuid,text)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.redispatch_delayed_order(uuid,text)'))) = '56c20fbb168c185e4f0f9763f09b6fa1' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.redispatch_delayed_order(p_ride_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_ride public.rides%rowtype;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  end if;
  select * into v_ride from public.rides where id = p_ride_id;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'RIDE_NOT_FOUND');
  end if;
  if not ((v_ride.merchant_id is not null and public.is_merchant_owner(v_ride.merchant_id))
          or (v_ride.merchant_id is null and public._is_country_admin_uid(auth.uid()))) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  end if;
  return public._driver_delay_redispatch(p_ride_id, p_reason, 'merchant');
end;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.redispatch_delayed_order(uuid,text)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.redispatch_delayed_order(uuid,text) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.reservations_guard_customer_updates()') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.reservations_guard_customer_updates()'))) = '136f3530df00ec08559a84ea05bc19ed' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.reservations_guard_customer_updates()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  IF current_user IN ('authenticated', 'anon') THEN
    IF public.is_admin() OR public.is_merchant_owner(OLD.merchant_id) THEN
      RETURN NEW;
    END IF;
    IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status <> 'cancelled' THEN
      RAISE EXCEPTION 'Only the merchant or platform can change reservation status';
    END IF;
    IF NEW.merchant_id IS DISTINCT FROM OLD.merchant_id
       OR NEW.user_id IS DISTINCT FROM OLD.user_id THEN
      RAISE EXCEPTION 'Reservation ownership cannot change';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.reservations_guard_customer_updates()') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.reservations_guard_customer_updates() changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.resolve_my_merchant()') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.resolve_my_merchant()'))) = '9186fcf6a4404e6c19397738f8b5b5d4' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.resolve_my_merchant()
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

  if v_user.id is not null and (
    v_is_staff
    or v_user.role in ('merchant', 'provider')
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
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.resolve_my_merchant()') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.resolve_my_merchant() changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.shop_end_of_day_report(uuid,date,uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.shop_end_of_day_report(uuid,date,uuid)'))) = 'a32fe6bb5d1c77ff5253571739d358a9' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.shop_end_of_day_report(p_merchant_id uuid, p_day date, p_branch_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_is_owner boolean;
  v_staff public.merchant_staff%ROWTYPE;
  v_scope uuid;
  v_sales jsonb;
  v_app_orders jsonb;
  v_shifts jsonb;
  v_from timestamptz;
  v_to timestamptz;
BEGIN
  -- The report is dark like every other surface: master + surface flag
  -- required no matter who asks (#250).
  IF NOT public.feature_enabled('staff_accounts')
     OR NOT public.feature_enabled('eod_report') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  v_is_owner := public.is_merchant_owner(p_merchant_id);
  IF NOT v_is_owner THEN
    v_staff := public._authorize_staff('eod_report', ARRAY['branch_manager']);
    IF v_staff.merchant_id IS DISTINCT FROM p_merchant_id THEN
      RAISE EXCEPTION 'not your shop';
    END IF;
    -- A branch manager sees only their own branch; an all-branches
    -- manager (NULL) may pick one or read the combined report.
    IF v_staff.branch_id IS NOT NULL THEN
      IF p_branch_id IS NOT NULL AND p_branch_id <> v_staff.branch_id THEN
        RAISE EXCEPTION 'branch outside your scope';
      END IF;
      v_scope := v_staff.branch_id;
    ELSE
      v_scope := p_branch_id;
    END IF;
  ELSE
    v_scope := p_branch_id;
  END IF;

  v_from := p_day::timestamp AT TIME ZONE 'Africa/Cairo';
  v_to := (p_day + 1)::timestamp AT TIME ZONE 'Africa/Cairo';

  SELECT jsonb_build_object(
      'count', count(*), 'total', coalesce(sum(s.total_amount), 0),
      'by_method', coalesce((SELECT jsonb_object_agg(p.method, p.total) FROM (
        SELECT p2.method, sum(p2.amount) AS total
          FROM public.pos_sale_payments p2
          JOIN public.pos_sales s2 ON s2.id = p2.sale_id
         WHERE s2.merchant_id = p_merchant_id AND s2.status = 'completed'
           AND s2.created_at >= v_from AND s2.created_at < v_to
           AND (v_scope IS NULL OR s2.branch_id = v_scope)
         GROUP BY p2.method) p), '{}'::jsonb))
    INTO v_sales
    FROM public.pos_sales s
   WHERE s.merchant_id = p_merchant_id AND s.status = 'completed'
     AND s.created_at >= v_from AND s.created_at < v_to
     AND (v_scope IS NULL OR s.branch_id = v_scope);

  SELECT jsonb_build_object('count', count(*), 'total', coalesce(sum(o.total_amount), 0))
    INTO v_app_orders
    FROM public.orders o
   WHERE o.merchant_id = p_merchant_id AND o.status = 'delivered'
     AND o.source = 'app'
     AND o.created_at >= v_from AND o.created_at < v_to
     AND (v_scope IS NULL OR o.branch_id = v_scope);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', s.id, 'opened_at', s.opened_at, 'closed_at', s.closed_at,
      'expected', s.expected_cash, 'counted', s.closing_cash,
      'variance', s.closing_cash - s.expected_cash)), '[]'::jsonb)
    INTO v_shifts
    FROM public.pos_shifts s
   WHERE s.merchant_id = p_merchant_id
     AND s.opened_at >= v_from AND s.opened_at < v_to
     AND (v_scope IS NULL OR s.branch_id = v_scope);

  RETURN jsonb_build_object(
    'merchant_id', p_merchant_id, 'day', p_day, 'branch_id', v_scope,
    'walk_in_sales', v_sales, 'app_orders', v_app_orders, 'shifts', v_shifts);
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.shop_end_of_day_report(uuid,date,uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.shop_end_of_day_report(uuid,date,uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.staff_admin_audit_refusal(uuid,text)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.staff_admin_audit_refusal(uuid,text)'))) = '1c45e36b81d94de0624c39b01861bf30' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.staff_admin_audit_refusal(p_merchant_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_reason text := left(coalesce(p_reason, ''), 40);
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF v_reason NOT IN ('create_staff', 'set_active', 'reset_password', 'list_staff',
                      'rate_limited', 'invalid_role', 'gotrue_failure', 'provision') THEN
    v_reason := 'provision';
  END IF;
  -- The advisory lock serializes the check-then-insert per caller so
  -- concurrent refusals cannot overrun the 100/day cap (#263).
  PERFORM pg_advisory_xact_lock(hashtext('staffref:' || v_caller::text));
  IF public.is_merchant_owner(p_merchant_id) THEN
    -- Owner branch capped too (#263): a compromised owner session must not
    -- flood the merchant audit trail either.
    IF (SELECT count(*) FROM public.merchant_staff_events e
         WHERE e.actor_id = v_caller AND e.kind = 'refused'
           AND e.created_at > now() - interval '1 day') < 100 THEN
      INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
      VALUES (NULL, p_merchant_id, 'refused', jsonb_build_object('action', v_reason), v_caller);
    END IF;
  ELSE
    IF (SELECT count(*) FROM public.staff_admin_refusals r
         WHERE r.caller_id = v_caller AND r.created_at > now() - interval '1 day') < 100 THEN
      INSERT INTO public.staff_admin_refusals (caller_id, merchant_id, action)
      VALUES (v_caller, p_merchant_id, v_reason);
    END IF;
  END IF;
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.staff_admin_audit_refusal(uuid,text)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.staff_admin_audit_refusal(uuid,text) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.staff_admin_mark_password_rotated(uuid,uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.staff_admin_mark_password_rotated(uuid,uuid)'))) = '185e6ef96f6f9d99ed94f2013b1b41c9' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.staff_admin_mark_password_rotated(p_staff_id uuid, p_generation uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_staff public.merchant_staff%ROWTYPE;
  v_digest text;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  IF NOT public._lookup_rate_allow('staffadm:markrot:' || v_caller, 120) THEN
    RAISE EXCEPTION 'rate limited';
  END IF;
  SELECT * INTO v_staff FROM public.merchant_staff WHERE id = p_staff_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_merchant_owner(v_staff.merchant_id) THEN
    RAISE EXCEPTION 'staff not found';
  END IF;
  IF v_staff.sync_state <> 'pending' OR v_staff.sync_op <> 'reset'
     OR v_staff.sync_generation IS DISTINCT FROM p_generation THEN
    RAISE EXCEPTION 'no pending sync operation';
  END IF;
  IF NOT public._staff_sync_attested(v_staff.user_id, p_generation, 'reset') THEN
    RAISE EXCEPTION 'sync completion not verified';
  END IF;
  SELECT md5(u.encrypted_password) INTO v_digest
    FROM auth.users u WHERE u.id = v_staff.user_id;
  IF v_digest IS NULL THEN
    RAISE EXCEPTION 'staff not found';
  END IF;
  -- CAS: the row must still be in the exact armed state (#266 concurrency)
  UPDATE public.merchant_staff
     SET password_digest = v_digest, updated_at = now()
   WHERE id = p_staff_id
     AND sync_state = 'pending' AND sync_op = 'reset'
     AND sync_generation = p_generation;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'no pending sync operation';
  END IF;
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.staff_admin_mark_password_rotated(uuid,uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.staff_admin_mark_password_rotated(uuid,uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.staff_admin_provision_begin(uuid,text,text,text,uuid,text)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.staff_admin_provision_begin(uuid,text,text,text,uuid,text)'))) = '7ddfc8dc410412a988370d7c2daf81fa' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.staff_admin_provision_begin(p_merchant_id uuid, p_username text, p_full_name text, p_role text, p_branch_id uuid, p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_merchant public.merchants%ROWTYPE;
  v_username text := lower(btrim(coalesce(p_username, '')));
  v_login text;
  v_id uuid;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  -- DB-boundary rate limit (#261): 60 begins/hour per owner.
  IF NOT public._lookup_rate_allow('staffadm:begin:' || v_caller, 60) THEN
    RAISE EXCEPTION 'rate limited';
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF NOT FOUND OR NOT public.is_merchant_owner(p_merchant_id) THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF NOT public.is_cashier_type(v_merchant.type) THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF p_role NOT IN ('branch_manager', 'cashier', 'kitchen') THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF p_role IN ('cashier', 'kitchen') AND p_branch_id IS NULL THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF p_branch_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.branches b
         WHERE b.id = p_branch_id AND b.merchant_id = p_merchant_id) THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  -- S5: canonical derived form <username>__<6 hex of merchant id>; the
  -- username part is lowercase, slug-shaped, and never a reserved claim.
  IF v_username !~ '^[a-z0-9_]{3,22}$'
     OR v_username ~ '^[0-9]+$'
     OR v_username IN ('admin', 'support', 'owner', 'root', 'system') THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF nullif(btrim(coalesce(p_full_name, '')), '') IS NULL THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF p_phone IS NOT NULL AND p_phone !~ '^\+[0-9]{8,15}$' THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  v_login := v_username || '__' || substr(replace(p_merchant_id::text, '-', ''), 1, 6);
  IF EXISTS (SELECT 1 FROM public.users u
              WHERE u.username IS NOT NULL AND lower(u.username) = v_login) THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;

  INSERT INTO public.staff_provisioning (merchant_id, owner_id, payload, login_username)
  VALUES (p_merchant_id, v_caller,
          jsonb_build_object('username', v_username, 'full_name', btrim(p_full_name),
                             'role', p_role, 'branch_id', p_branch_id,
                             'phone', nullif(btrim(coalesce(p_phone, '')), '')),
          v_login)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('provision_id', v_id, 'login_username', v_login);
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.staff_admin_provision_begin(uuid,text,text,text,uuid,text)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.staff_admin_provision_begin(uuid,text,text,text,uuid,text) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.staff_admin_provision_complete(uuid,uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.staff_admin_provision_complete(uuid,uuid)'))) = '95f9f5fda03bb2d239c0d6deca1bef8f' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.staff_admin_provision_complete(p_provision_id uuid, p_auth_user_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_prov public.staff_provisioning%ROWTYPE;
  v_auth record;
  v_staff_id uuid;
  v_digest text;
  v_m_status text;
  v_m_type text;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  -- Atomic one-use consume: exactly one caller wins, even concurrently.
  UPDATE public.staff_provisioning
     SET state = 'consumed', consumed_at = now()
   WHERE id = p_provision_id
     AND state = 'pending'
     AND expires_at > now()
     AND owner_id = v_caller
  RETURNING * INTO v_prov;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;

  -- Re-validate CURRENT state at consume time (#260): ownership, merchant
  -- status/type and branch validity may have changed since begin. The FOR
  -- SHARE lock serializes against a concurrent ownership flip: the flip
  -- waits for this consume, or this consume waits and then sees the flip.
  SELECT m.status, m.type INTO v_m_status, v_m_type
    FROM public.merchants m WHERE m.id = v_prov.merchant_id FOR SHARE OF m;
  IF NOT FOUND OR NOT public.is_merchant_owner(v_prov.merchant_id)
     OR v_m_status <> 'active' OR NOT public.is_cashier_type(v_m_type) THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF nullif(v_prov.payload->>'branch_id', '') IS NOT NULL THEN
    PERFORM 1 FROM public.branches b
     WHERE b.id = (v_prov.payload->>'branch_id')::uuid
       AND b.merchant_id = v_prov.merchant_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'staff creation refused';
    END IF;
  END IF;

  -- The auth user must be the one the edge just created FOR THIS provision:
  -- raw_app_meta_data is writable only by the service key (S3).
  SELECT id, created_at, raw_app_meta_data INTO v_auth
    FROM auth.users WHERE id = p_auth_user_id;
  IF NOT FOUND
     OR v_auth.raw_app_meta_data->>'staff_provisioning' IS DISTINCT FROM p_provision_id::text
     OR v_auth.created_at < now() - interval '15 minutes' THEN
    -- No state write here: it would roll back with this RAISE. The consume
    -- UPDATE rolls back too, so the row stays 'pending' and the edge's
    -- follow-up staff_admin_provision_abort call records the abort.
    RAISE EXCEPTION 'staff creation refused';
  END IF;

  -- Claim the login identifier and the staff user_type in one shot; a
  -- concurrent claim loses on the users_username_unique_idx / CHECK.
  UPDATE public.users
     SET username = v_prov.login_username, user_type = 'merchant_staff', updated_at = now()
   WHERE id = p_auth_user_id AND username IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;

  -- Creation is its own verified rotation: the provision binding
  -- (service-key app_metadata, verified above) proves the edge just created
  -- this user, so the baseline password digest is captured HERE, not by a
  -- caller-asserted snapshot (#266).
  SELECT md5(u.encrypted_password) INTO v_digest
    FROM auth.users u WHERE u.id = p_auth_user_id;

  INSERT INTO public.merchant_staff
    (merchant_id, user_id, username, full_name, phone, role, branch_id, created_by,
     password_digest)
  VALUES (
    v_prov.merchant_id, p_auth_user_id,
    v_prov.payload->>'username', v_prov.payload->>'full_name',
    nullif(v_prov.payload->>'phone', ''), v_prov.payload->>'role',
    nullif(v_prov.payload->>'branch_id', '')::uuid, v_caller,
    v_digest)
  RETURNING id INTO v_staff_id;

  INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
  VALUES (v_staff_id, v_prov.merchant_id, 'created',
          jsonb_build_object('role', v_prov.payload->>'role',
                             'username', v_prov.payload->>'username',
                             'branch_id', v_prov.payload->>'branch_id'),
          v_caller);
  RETURN v_staff_id;
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.staff_admin_provision_complete(uuid,uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.staff_admin_provision_complete(uuid,uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.staff_admin_record_password_reset(uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.staff_admin_record_password_reset(uuid)'))) = '1a7af839d3e4a35dec22b813c676bfec' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.staff_admin_record_password_reset(p_staff_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_staff public.merchant_staff%ROWTYPE;
  v_gen uuid := gen_random_uuid();
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  IF NOT public._lookup_rate_allow('staffadm:reset:' || v_caller, 60) THEN
    RAISE EXCEPTION 'rate limited';
  END IF;
  SELECT * INTO v_staff FROM public.merchant_staff WHERE id = p_staff_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_merchant_owner(v_staff.merchant_id) THEN
    RAISE EXCEPTION 'staff not found';
  END IF;
  -- Stale-pending sweep FIRST (#262): an armed reset leaves the row
  -- inactive + pending, so the timeout recovery must run BEFORE the
  -- eligibility check or an abandoned reset could never be re-armed.
  IF v_staff.sync_state = 'pending'
     AND v_staff.updated_at < now() - interval '10 minutes' THEN
    UPDATE public.merchant_staff SET sync_state = 'failed', updated_at = now()
     WHERE id = p_staff_id;
    v_staff.sync_state := 'failed';
  END IF;
  -- Recovery (#262): a row left inactive by a FAILED (or timed-out) reset
  -- can be re-armed directly; any other inactive row (disabled, blocked)
  -- cannot be reset.
  IF NOT v_staff.is_active
     AND NOT (v_staff.sync_state = 'failed' AND v_staff.sync_op = 'reset') THEN
    RAISE EXCEPTION 'staff not found';  -- no reset on a disabled/blocked row
  END IF;
  IF v_staff.sync_state = 'pending' THEN
    RAISE EXCEPTION 'operation already pending';
  END IF;
  -- #266: password_digest = NULL in the SAME statement - from this instant
  -- the old proof is invalid and staff_password_changed fails closed until
  -- the post-rotation, attestation-verified mark lands.
  UPDATE public.merchant_staff
     SET is_active = false, must_change_password = true, password_digest = NULL,
         sync_state = 'pending', sync_op = 'reset',
         sync_generation = v_gen, updated_at = now()
   WHERE id = p_staff_id;
  INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
  VALUES (p_staff_id, v_staff.merchant_id, 'password_reset',
          jsonb_build_object('generation', v_gen), v_caller);
  RETURN v_gen;
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.staff_admin_record_password_reset(uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.staff_admin_record_password_reset(uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.staff_admin_set_active(uuid,boolean)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.staff_admin_set_active(uuid,boolean)'))) = '074076f450cc4a141d8867045a5bda9c' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.staff_admin_set_active(p_staff_id uuid, p_active boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_staff public.merchant_staff%ROWTYPE;
  v_gen uuid := gen_random_uuid();
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  IF NOT public._lookup_rate_allow('staffadm:state:' || v_caller, 120) THEN
    RAISE EXCEPTION 'rate limited';
  END IF;
  SELECT * INTO v_staff FROM public.merchant_staff WHERE id = p_staff_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_merchant_owner(v_staff.merchant_id) THEN
    RAISE EXCEPTION 'staff not found';  -- generic: no tenant enumeration
  END IF;
  -- One op slot (#262 / security note 4): a pending op must complete or
  -- fail before the next one arms; a 'failed' op may be re-armed (retry).
  -- Recovery: if the edge died mid-op, a pending op older than 10 minutes
  -- counts as failed and the row can be re-armed (security's timeout).
  IF v_staff.sync_state = 'pending' THEN
    IF v_staff.updated_at < now() - interval '10 minutes' THEN
      UPDATE public.merchant_staff SET sync_state = 'failed', updated_at = now()
       WHERE id = p_staff_id;
    ELSE
      RAISE EXCEPTION 'operation already pending';
    END IF;
  END IF;
  -- FAIL CLOSED (#261/#262): arming ANY op cuts access in the same
  -- transaction. The row stays inactive - and 442's is_active checks keep
  -- the account blocked in 'pending' AND 'failed' - until the edge
  -- completes the GoTrue side with a service attestation for THIS
  -- generation. A direct-RPC enable can never activate the account.
  IF p_active THEN
    UPDATE public.merchant_staff
       SET is_active = false, sync_state = 'pending', sync_op = 'enable',
           sync_generation = v_gen, updated_at = now()
     WHERE id = p_staff_id;
  ELSE
    UPDATE public.merchant_staff
       SET is_active = false, disabled_at = now(), disabled_by = v_caller,
           sync_state = 'pending', sync_op = 'disable',
           sync_generation = v_gen, updated_at = now()
     WHERE id = p_staff_id;
    INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
    VALUES (p_staff_id, v_staff.merchant_id, 'disabled',
            jsonb_build_object('generation', v_gen), v_caller);
  END IF;
  RETURN v_gen;
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.staff_admin_set_active(uuid,boolean)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.staff_admin_set_active(uuid,boolean) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.staff_admin_sync_complete(uuid,uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.staff_admin_sync_complete(uuid,uuid)'))) = 'e66dc5b1e836a32ad4074a14df4f3ce7' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.staff_admin_sync_complete(p_staff_id uuid, p_generation uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_staff public.merchant_staff%ROWTYPE;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  IF NOT public._lookup_rate_allow('staffadm:sync:' || v_caller, 120) THEN
    RAISE EXCEPTION 'rate limited';
  END IF;
  SELECT * INTO v_staff FROM public.merchant_staff WHERE id = p_staff_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_merchant_owner(v_staff.merchant_id) THEN
    RAISE EXCEPTION 'staff not found';
  END IF;
  IF v_staff.sync_state <> 'pending'
     OR v_staff.sync_generation IS DISTINCT FROM p_generation THEN
    RAISE EXCEPTION 'no pending sync operation';
  END IF;
  IF NOT public._staff_sync_attested(v_staff.user_id, p_generation, v_staff.sync_op) THEN
    RAISE EXCEPTION 'sync completion not verified';
  END IF;
  IF v_staff.sync_op = 'enable' THEN
    UPDATE public.merchant_staff
       SET is_active = true, disabled_at = NULL, disabled_by = NULL,
           sync_state = 'ok', sync_op = NULL, sync_generation = NULL,
           updated_at = now()
     WHERE id = p_staff_id;
    INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
    VALUES (p_staff_id, v_staff.merchant_id, 'enabled',
            jsonb_build_object('generation', p_generation), v_caller);
  ELSIF v_staff.sync_op = 'reset' THEN
    -- the row was active when the reset armed; completion restores access
    UPDATE public.merchant_staff
       SET is_active = true, sync_state = 'ok', sync_op = NULL,
           sync_generation = NULL, updated_at = now()
     WHERE id = p_staff_id;
  ELSE  -- disable: stays inactive
    UPDATE public.merchant_staff
       SET sync_state = 'ok', sync_op = NULL, sync_generation = NULL,
           updated_at = now()
     WHERE id = p_staff_id;
  END IF;
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.staff_admin_sync_complete(uuid,uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.staff_admin_sync_complete(uuid,uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DO $rb$
BEGIN
  IF to_regprocedure('public.staff_admin_sync_failed(uuid,uuid)') IS NOT NULL
     AND md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.staff_admin_sync_failed(uuid,uuid)'))) = '8da01c82db99aff83e97e71c1c1c8755' THEN
    EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.staff_admin_sync_failed(p_staff_id uuid, p_generation uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_staff public.merchant_staff%ROWTYPE;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  SELECT * INTO v_staff FROM public.merchant_staff WHERE id = p_staff_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_merchant_owner(v_staff.merchant_id) THEN
    RAISE EXCEPTION 'staff not found';
  END IF;
  IF v_staff.sync_state <> 'pending'
     OR v_staff.sync_generation IS DISTINCT FROM p_generation THEN
    RAISE EXCEPTION 'no pending sync operation';
  END IF;
  UPDATE public.merchant_staff
     SET sync_state = 'failed', updated_at = now()
   WHERE id = p_staff_id;
  INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
  VALUES (p_staff_id, v_staff.merchant_id, 'refused',
          jsonb_build_object('action', 'sync', 'op', v_staff.sync_op,
                             'generation', p_generation), v_caller);
END;
$function$$rbbody$;
  ELSE
    INSERT INTO pg_temp._rollback_617_skips(fname) VALUES ('public.staff_admin_sync_failed(uuid,uuid)') ON CONFLICT DO NOTHING;
    RAISE NOTICE '617 rollback: public.staff_admin_sync_failed(uuid,uuid) changed after 617 (or is missing); not restored';
  END IF;
END $rb$;

DROP FUNCTION IF EXISTS public.get_my_merchant_ledger(uuid);
CREATE OR REPLACE FUNCTION public.get_my_merchant_ledger()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant_id uuid;
  v_balance numeric;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT id INTO v_merchant_id FROM public.merchants WHERE owner_user_id = auth.uid() LIMIT 1;
  IF v_merchant_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
  END IF;
  SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
    INTO v_balance FROM public.merchant_ledger WHERE merchant_id = v_merchant_id;
  RETURN jsonb_build_object(
    'ok', true, 'balance', v_balance,
    'entries', COALESCE((
      SELECT jsonb_agg(row_to_json(l) ORDER BY l.created_at DESC)
        FROM (SELECT * FROM public.merchant_ledger
               WHERE merchant_id = v_merchant_id
               ORDER BY created_at DESC LIMIT 100) l
    ), '[]'::jsonb)
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.get_my_merchant_ledger() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_merchant_ledger() TO authenticated, service_role;

DROP VIEW IF EXISTS public.commission_rate_watch;
DROP FUNCTION IF EXISTS public._assert_idempotency_match(uuid,uuid,jsonb);
DROP FUNCTION IF EXISTS public._merchant_owner_or_scoped_admin(uuid);
DROP FUNCTION IF EXISTS public.adjust_stock(uuid,integer,integer);
DROP FUNCTION IF EXISTS public.get_driver_earnings_summary(uuid);
DROP FUNCTION IF EXISTS public.manage_offer(text,jsonb);
DROP FUNCTION IF EXISTS public.report_commission_rate_missing(text,text,uuid,text);
DROP FUNCTION IF EXISTS public.set_stock_absolute(uuid,integer,integer);

DROP VIEW IF EXISTS public.driver_directory;
CREATE VIEW public.driver_directory AS
SELECT id,
    full_name,
    profile_photo_url,
    vehicle_type,
    vehicle_model,
    vehicle_color,
    vehicle_plate,
    rating,
    total_deliveries,
    service_types,
    accepts_deliveries,
    max_delivery_distance_km,
    max_weight_kg,
    is_online
   FROM drivers d
  WHERE ((is_online = true) AND (is_verified = true));
ALTER VIEW public.driver_directory SET (security_invoker = true, security_barrier = true);
REVOKE ALL ON public.driver_directory FROM anon, authenticated;
GRANT SELECT ON public.driver_directory TO authenticated;
GRANT ALL ON public.driver_directory TO service_role;

GRANT SELECT ON public.admin_availability TO authenticated;
GRANT SELECT ON public.admin_roles TO anon;
GRANT SELECT ON public.admin_roles TO authenticated;
GRANT SELECT ON public.dispatch_config TO anon;
GRANT DELETE ON public.dispatch_config TO authenticated;
GRANT INSERT ON public.dispatch_config TO authenticated;
GRANT REFERENCES ON public.dispatch_config TO authenticated;
GRANT SELECT ON public.dispatch_config TO authenticated;
GRANT TRIGGER ON public.dispatch_config TO authenticated;
GRANT UPDATE ON public.dispatch_config TO authenticated;
GRANT SELECT ON public.driver_delay_events TO anon;
GRANT DELETE ON public.driver_delay_events TO authenticated;
GRANT INSERT ON public.driver_delay_events TO authenticated;
GRANT REFERENCES ON public.driver_delay_events TO authenticated;
GRANT SELECT ON public.driver_delay_events TO authenticated;
GRANT TRIGGER ON public.driver_delay_events TO authenticated;
GRANT UPDATE ON public.driver_delay_events TO authenticated;
GRANT SELECT ON public.identifier_lookup_attempts TO anon;
GRANT DELETE ON public.identifier_lookup_attempts TO authenticated;
GRANT INSERT ON public.identifier_lookup_attempts TO authenticated;
GRANT REFERENCES ON public.identifier_lookup_attempts TO authenticated;
GRANT SELECT ON public.identifier_lookup_attempts TO authenticated;
GRANT TRIGGER ON public.identifier_lookup_attempts TO authenticated;
GRANT UPDATE ON public.identifier_lookup_attempts TO authenticated;
GRANT SELECT ON public.notification_destinations TO anon;
GRANT DELETE ON public.notification_destinations TO authenticated;
GRANT INSERT ON public.notification_destinations TO authenticated;
GRANT REFERENCES ON public.notification_destinations TO authenticated;
GRANT SELECT ON public.notification_destinations TO authenticated;
GRANT TRIGGER ON public.notification_destinations TO authenticated;
GRANT UPDATE ON public.notification_destinations TO authenticated;
GRANT SELECT ON public.order_edit_events TO anon;
GRANT DELETE ON public.order_edit_events TO authenticated;
GRANT INSERT ON public.order_edit_events TO authenticated;
GRANT REFERENCES ON public.order_edit_events TO authenticated;
GRANT SELECT ON public.order_edit_events TO authenticated;
GRANT TRIGGER ON public.order_edit_events TO authenticated;
GRANT UPDATE ON public.order_edit_events TO authenticated;
GRANT SELECT ON public.whatsapp_otp_verifications TO anon;
GRANT DELETE ON public.whatsapp_otp_verifications TO authenticated;
GRANT INSERT ON public.whatsapp_otp_verifications TO authenticated;
GRANT REFERENCES ON public.whatsapp_otp_verifications TO authenticated;
GRANT SELECT ON public.whatsapp_otp_verifications TO authenticated;
GRANT TRIGGER ON public.whatsapp_otp_verifications TO authenticated;
GRANT UPDATE ON public.whatsapp_otp_verifications TO authenticated;

-- Re-pin the two 471-pinned tables to the restored policies (617 re-pinned
-- them). Run only after the policies above were restored.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('reservations', public._cashier_policy_set_md5('reservations')),
       ('product_inventory', public._cashier_policy_set_md5('product_inventory'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

-- Low #1244: fail loud if any restore was skipped above.
DO $rb$
DECLARE
  v_count int;
BEGIN
  SELECT count(*) INTO v_count FROM pg_temp._rollback_617_skips;
  IF v_count > 0 THEN
    RAISE EXCEPTION '617 rollback: % function(s) changed after 617 or missing; partial rollback - review by hand before trusting this database', v_count;
  END IF;
END $rb$;
