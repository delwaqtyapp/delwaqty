-- 1347: a direct handoff without a goods debt, insurance account or reservation
-- must still complete; lack of an account is not lack of a handoff.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid(); o1 uuid := gen_random_uuid();
  r1 jsonb; r2 jsonb; st text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@1347direct.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@1347direct.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010008'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, '1347 direct fixture', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '1347 direct driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o1, c, m1, '1347 direct fixture', dr, 'delivered', 'pending', 'cash', 100, 20, 120);
  -- The handoff row on its own: no goods obligation ever created it, which is the
  -- direct-order shape the refusal rule in 1347 names.
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state)
    VALUES (o1, m1, dr, 100, 'pending');

  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods'),
    '1347: the fixture created a goods obligation, so it does not test the shape it claims';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_insurance_accounts WHERE driver_id = dr),
    '1347: the fixture has an insurance account for the captain, so the gated take finds a row';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_insurance_reservations WHERE order_id = o1 AND status = 'held'),
    '1347: the fixture holds an insurance reservation for the order';

  -- The captain confirms first. This call does not settle, so the gated take
  -- never runs and the body's NOT FOUND check reads the handoff read above.
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  SET LOCAL ROLE authenticated;
  r1 := public.confirm_handoff(o1);
  RESET ROLE;
  ASSERT (r1->>'ok')::boolean IS TRUE, '1347: the captain''s confirmation failed: ' || r1::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o1;
  ASSERT st IS NOT DISTINCT FROM 'driver_confirmed',
    '1347: the captain''s confirmation left the handoff in ' || COALESCE(st, 'null');

  -- The shop confirms second. This is the settling call, and the one that used to
  -- answer NOT_FOUND because the last thing the block did was look for an account
  -- row that does not exist.
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  SET LOCAL ROLE authenticated;
  r2 := public.confirm_handoff(o1);
  RESET ROLE;
  ASSERT (r2->>'ok')::boolean IS TRUE,
    '1347: the settling confirmation on a direct handoff with no insurance account answered ' || r2::text;
  ASSERT COALESCE(r2->>'code', '') <> 'NOT_FOUND',
    '1347: the settling confirmation reported the handoff as missing: ' || r2::text;
  ASSERT r2 ->> 'settled' IS DISTINCT FROM 'true',
    '1347: a handoff without goods claimed to move money';
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o1;
  ASSERT st IS NOT DISTINCT FROM 'both_confirmed',
    '1347: the settling confirmation left the handoff in ' || COALESCE(st, 'null');
END $$;
ROLLBACK;
