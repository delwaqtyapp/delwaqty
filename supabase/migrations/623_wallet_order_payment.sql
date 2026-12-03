-- 623: wallet payment at checkout - create_order debits the wallet balance.
--
-- Until now create_order refused p_payment_method = 'wallet'
-- (WALLET_PAYMENT_NOT_AVAILABLE, migration 415) because no wallet debit
-- existed: such orders sat payment_status 'pending' forever and delivered
-- free. This migration builds the debit.
--
-- What changes, and only this: the wallet branch of create_order.
--   * The debit runs after the platform credit has been spent and the order
--     total updated, so the amount charged is what the customer owes, not
--     the pre-credit total.
--   * The debit goes through public.wallet_pay, which takes the wallet row
--     lock, writes the ledger row and sets 410's ledger-write flag. No direct
--     balance write happens here.
--   * A short balance raises INSUFFICIENT_WALLET_BALANCE inside the order
--     transaction, so the order row, the stock decrement, the coupon
--     redemption and the credit spend all roll back together. A failed wallet
--     checkout leaves nothing behind and the client can retry.
--   * A successful debit flips the order to payment_status 'paid'.
--   * A replayed idempotency key returns the existing order before this block,
--     so a retry cannot debit twice.
--
-- Refunds need no new code: cancel_order finalizes through
-- _finalize_order_cancel, which already credits the wallet for any order at
-- payment_status 'paid' and moves it to 'refunded'. Because that is the only
-- state admin_review_refund will credit (601 requires payment_status = 'paid'),
-- an order refunded by a cancel cannot also be refunded by an admin approval.
--
-- Card stays refused: charging is still not built.
--
-- Provenance note, no behaviour change: 503's cancel_order comment describes
-- the customer self-cancel policy as owner-confirmed. That attribution is a
-- source comment, not evidence, and the policy itself is the code in 185.
-- 503 is applied and its file is not edited after the fact, so the wording is
-- corrected here rather than there.
-- Rollback: supabase/rollback/623_wallet_order_payment_rollback.sql.

-- Precondition: the body about to be replaced is the 526 body (it still
-- carries the 415 wallet refusal) and is not already this one.
DO $pre$
BEGIN
  IF position('WALLET_PAYMENT_NOT_AVAILABLE' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '623: create_order does not carry the 415 wallet refusal; live body differs from 526, review by hand';
  END IF;
  IF position('623:' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '623: create_order is already the 623 body';
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.create_order(p_merchant_id uuid, p_items jsonb, p_delivery_address text DEFAULT NULL::text, p_delivery_latitude numeric DEFAULT NULL::numeric, p_delivery_longitude numeric DEFAULT NULL::numeric, p_payment_method text DEFAULT 'cash'::text, p_coupon_code text DEFAULT NULL::text, p_special_instructions text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_status text;
  v_uid uuid := auth.uid();
  v_pay jsonb;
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

  -- 623: the wallet rail is live here. Card charging is still not built, so a
  -- card order would sit payment_status 'pending' forever and deliver free;
  -- reject it outright as 415 did.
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

  -- 623: wallet orders are debited here, after the platform credit has been
  -- spent and the total updated, so the amount charged is what the customer
  -- actually owes. wallet_pay takes the wallet row lock and writes the ledger
  -- row under 410's guard; a short balance raises, which rolls back the whole
  -- order - no order row, no stock decrement, no coupon redemption, no credit
  -- spend - so a failed wallet checkout leaves nothing behind.
  if p_payment_method = 'wallet' then
    insert into public.wallets (user_id, balance, currency)
         values (v_uid, 0, 'EGP')
    on conflict (user_id) do nothing;

    v_pay := public.wallet_pay(
      v_total, 'Order payment', 'order', v_order_id::text);

    if coalesce((v_pay ->> 'ok')::boolean, false) is not true then
      raise exception 'INSUFFICIENT_WALLET_BALANCE';
    end if;

    update public.orders
       set payment_status = 'paid',
           updated_at = now()
     where id = v_order_id;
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
