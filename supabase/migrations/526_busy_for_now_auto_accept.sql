-- 526: merchant "busy for now" + server-side auto-accept.
-- A. merchants.busy_until (the owner can already write his own merchants row, as for is_open; the
--    supported path is set_my_busy with validated minutes and a rate limit;
--    customers read it through merchants_public). Effective open = is_open AND
--    busy_until passed. create_order refuses MERCHANT_BUSY (hint = busy_until, UTC).
--    In-flight pending orders are unaffected.
-- B. create_order honours restaurant_settings.auto_accept_orders (it was ignored by the
--    server) for CASH orders only (other methods need the merchant to confirm receipt): pending -> confirmed right after insert, same status write as a manual
--    accept so notification and settlement triggers behave identically.
-- No money path changes. Rollback: supabase/rollback/526_busy_for_now_auto_accept_rollback.sql.

ALTER TABLE public.merchants ADD COLUMN IF NOT EXISTS busy_until timestamptz;

CREATE OR REPLACE FUNCTION public.merchant_accepting_orders(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE((SELECT m.status = 'active' AND m.is_open IS TRUE
                          AND (m.busy_until IS NULL OR m.busy_until <= now())
                     FROM public.merchants m WHERE m.id = p_merchant_id), false);
$function$;
REVOKE ALL ON FUNCTION public.merchant_accepting_orders(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_accepting_orders(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.set_my_busy(p_minutes integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_mid uuid;
  v_until timestamptz;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_minutes IS NULL OR p_minutes NOT IN (0, 15, 30, 60, 120) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_MINUTES');
  END IF;
  v_mid := public.resolve_my_merchant();
  IF v_mid IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.merchants m WHERE m.id = v_mid AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
  END IF;
  -- Clearing is always allowed; setting is limited to 10 changes per hour.
  IF p_minutes > 0 AND (SELECT count(*) FROM public.audit_log
                         WHERE actor = v_uid AND action = 'merchant_busy_set'
                           AND created_at > now() - interval '1 hour') >= 10 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  END IF;
  v_until := CASE WHEN p_minutes = 0 THEN NULL ELSE now() + make_interval(mins => p_minutes) END;
  UPDATE public.merchants SET busy_until = v_until, updated_at = now() WHERE id = v_mid;
  PERFORM public.write_audit('merchant_busy_set', 'merchant', v_mid::text,
                             jsonb_build_object('minutes', p_minutes, 'busy_until', v_until));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'busy_until', v_until);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_my_busy(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_my_busy(integer) TO authenticated, service_role;

-- Expose busy_until (appended last; ACL and security_barrier of the view are kept).
CREATE OR REPLACE VIEW public.merchants_public WITH (security_barrier = true) AS
 SELECT id, name, type, status, description, logo_url, cover_url, phone, address,
        latitude, longitude, rating, total_reviews, total_orders, delivery_fee, min_order,
        delivery_time_min, is_featured, is_open, created_at, updated_at,
        CASE WHEN busy_until > now() THEN busy_until END AS busy_until
   FROM public.merchants
  WHERE status = 'active';

CREATE OR REPLACE FUNCTION public.create_order(p_merchant_id uuid, p_items jsonb, p_delivery_address text DEFAULT NULL::text, p_delivery_latitude numeric DEFAULT NULL::numeric, p_delivery_longitude numeric DEFAULT NULL::numeric, p_payment_method text DEFAULT 'cash'::text, p_coupon_code text DEFAULT NULL::text, p_special_instructions text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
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
$function$;
