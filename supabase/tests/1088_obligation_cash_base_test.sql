-- 1088: the captain remits the cash he is holding.
-- Run after 1088. Fixtures rolled back.
-- The 886: markers below are a sentinel agreed with the migration and its rollback, not a copy of
-- this filename: the number in them is not a live migration and must not be renumbered.
--
-- Every case asserts the same sentence: the goods obligation equals what the
-- customer paid minus the captain's own delivery fee. The coupon is the
-- merchant's price and the gift is the platform's money; neither may land in
-- the captain's obligation.
--
--   plain      subtotal 100, coupon  0, delivery 15, gift  0, total 115 -> 100
--   couponed   subtotal 100, coupon 10, delivery 15, gift  0, total 105 ->  90
--   gifted     subtotal 100, coupon  0, delivery 15, gift 20, total  95 ->  80
--   both       subtotal 100, coupon 10, delivery 15, gift 20, total  85 ->  70
--
-- 708 gates all of it: cash settles only after the captain collects it, so
-- every fixture stamps cash_collected_at and one case proves an unstamped
-- order writes nothing.
--
-- Without 886, the couponed case returns 100 and the both case returns 80 -
-- both of them the list subtotal minus the gift, which is 749's line. The plain
-- and gifted cases pass either way, which is exactly why they are here: they
-- pin that the fix did not move the cases that were already right.

BEGIN;

DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  o_plain uuid := gen_random_uuid(); o_coupon uuid := gen_random_uuid();
  o_gift uuid := gen_random_uuid(); o_both uuid := gen_random_uuid();
  v numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010005'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, 'Obligation Base Fixture', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Obligation Base Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  -- The rates the settlement path needs to get as far as the obligation.
  UPDATE public.commission_rates SET rate_pct = 3
   WHERE scope = 'platform' AND entity_type = 'merchant' AND entity_id IS NULL;
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
  SELECT 'platform', 'merchant', NULL, 3, '00000000-0000-0000-0000-000000000000'::uuid, '886 test'
   WHERE NOT EXISTS (SELECT 1 FROM public.commission_rates
                      WHERE scope = 'platform' AND entity_type = 'merchant' AND entity_id IS NULL);
  UPDATE public.commission_rates SET rate_pct = 7
   WHERE scope = 'platform' AND entity_type = 'driver' AND entity_id IS NULL;
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
  SELECT 'platform', 'driver', NULL, 7, '00000000-0000-0000-0000-000000000000'::uuid, '886 test'
   WHERE NOT EXISTS (SELECT 1 FROM public.commission_rates
                      WHERE scope = 'platform' AND entity_type = 'driver' AND entity_id IS NULL);

  -- 708: cash settles only after the captain collects it. Without this stamp
  -- _record_order_settlement returns before writing anything, so every fixture
  -- below is stamped at collection time.
  -- Plain: nothing but goods and delivery.
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,discount,delivery_fee,platform_credit_applied,total_amount,cash_collected_at)
    VALUES (o_plain, c, m1, 'Obligation Base Fixture', dr, 'delivered', 'pending', 'cash', 100, 0, 15, 0, 115, now());
  -- Couponed: the merchant's own 10 off. The captain never gave it.
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,discount,delivery_fee,platform_credit_applied,total_amount,cash_collected_at)
    VALUES (o_coupon, c, m1, 'Obligation Base Fixture', dr, 'delivered', 'pending', 'cash', 100, 10, 15, 0, 105, now());
  -- Gifted: the platform funds 20.
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,discount,delivery_fee,platform_credit_applied,total_amount,cash_collected_at)
    VALUES (o_gift, c, m1, 'Obligation Base Fixture', dr, 'delivered', 'pending', 'cash', 100, 0, 15, 20, 95, now());
  -- Both at once.
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,discount,delivery_fee,platform_credit_applied,total_amount,cash_collected_at)
    VALUES (o_both, c, m1, 'Obligation Base Fixture', dr, 'delivered', 'pending', 'cash', 100, 10, 15, 20, 85, now());

  -- ─── unstamped: no collection, no settlement (708) ──────────────────────
  -- Without this case the fixtures would look correct while the gate was the
  -- only thing the assertion measured.
  DECLARE o_nocash uuid := gen_random_uuid();
  BEGIN
    INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                              subtotal,discount,delivery_fee,platform_credit_applied,total_amount)
      VALUES (o_nocash, c, m1, 'Obligation Base Fixture', dr, 'delivered', 'pending', 'cash', 100, 0, 15, 0, 115);
    PERFORM public._record_order_settlement(o_nocash);
    SELECT amount INTO v FROM public.driver_obligations WHERE order_id = o_nocash AND kind = 'goods';
    ASSERT v IS NULL, '886/gate: an uncollected cash order must not create an obligation, got '||coalesce(v::text,'<none>');
  END;

  -- ─── plain: 115 collected, 15 kept, 100 remitted ────────────────────────
  PERFORM public._record_order_settlement(o_plain);
  SELECT amount INTO v FROM public.driver_obligations WHERE order_id = o_plain AND kind = 'goods';
  ASSERT v = 100.00, '886/plain: the captain holds 115 - 15 = 100 of goods cash, obligation is '||coalesce(v::text,'<none>');

  -- ─── couponed: 105 collected, 15 kept, 90 remitted ──────────────────────
  PERFORM public._record_order_settlement(o_coupon);
  SELECT amount INTO v FROM public.driver_obligations WHERE order_id = o_coupon AND kind = 'goods';
  ASSERT v = 90.00, '886/couponed: the merchant''s 10 coupon is not the captain''s to fund; obligation must be 90, got '||coalesce(v::text,'<none>');

  -- ─── gifted: 95 collected, 15 kept, 80 remitted ─────────────────────────
  PERFORM public._record_order_settlement(o_gift);
  SELECT amount INTO v FROM public.driver_obligations WHERE order_id = o_gift AND kind = 'goods';
  ASSERT v = 80.00, '886/gifted: the platform''s 20 gift is not the captain''s to fund; obligation must be 80, got '||coalesce(v::text,'<none>');

  -- ─── both: 85 collected, 15 kept, 70 remitted ───────────────────────────
  PERFORM public._record_order_settlement(o_both);
  SELECT amount INTO v FROM public.driver_obligations WHERE order_id = o_both AND kind = 'goods';
  ASSERT v = 70.00, '886/both: coupon and gift together; obligation must be 70, got '||coalesce(v::text,'<none>');
END $$;

ROLLBACK;
