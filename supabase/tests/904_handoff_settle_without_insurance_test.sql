-- 904: a settling confirmation on a direct handoff with nothing to lock.
--
-- The block 904 installs in confirm_handoff ends with a gated take of the
-- captain's insurance account. FOUND is a session variable, so before the fix
-- that take decided what the body's own `IF NOT FOUND` (533:486) saw: on a
-- settling call with no account row to find it found nothing, FOUND went false,
-- and the body answered NOT_FOUND for a handoff that was present and locked.
-- The captain's confirmation passed and the merchant's failed, which is how 535,
-- 749 and 896 all broke on their second confirmation - every green path in this
-- repository exercises the opposite case, where there is an account to find.
--
-- This is the shape they avoided: a direct handoff with no goods obligation, no
-- insurance account and no held reservation. Nothing here moves money - there is
-- no obligation to settle - so what is asserted is that the settling call
-- completes and says what happened, instead of claiming the handoff is gone.

BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid(); o1 uuid := gen_random_uuid();
  r1 jsonb; r2 jsonb; st text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@904direct.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@904direct.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010008'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, '904 direct fixture', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '904 direct driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o1, c, m1, '904 direct fixture', dr, 'delivered', 'pending', 'cash', 100, 20, 120);
  -- The handoff row on its own: no goods obligation ever created it, which is the
  -- direct-order shape the refusal rule in 904 names.
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state)
    VALUES (o1, m1, dr, 100, 'pending');

  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods'),
    '904: the fixture created a goods obligation, so it does not test the shape it claims';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_insurance_accounts WHERE driver_id = dr),
    '904: the fixture has an insurance account for the captain, so the gated take finds a row';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_insurance_reservations WHERE order_id = o1 AND status = 'held'),
    '904: the fixture holds an insurance reservation for the order';

  -- The captain confirms first. This call does not settle, so the gated take
  -- never runs and the body's NOT FOUND check reads the handoff read above.
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r1 := public.confirm_handoff(o1);
  ASSERT (r1->>'ok')::boolean IS TRUE, '904: the captain''s confirmation failed: ' || r1::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o1;
  ASSERT st = 'driver_confirmed',
    '904: the captain''s confirmation left the handoff in ' || COALESCE(st, 'null');

  -- The shop confirms second. This is the settling call, and the one that used to
  -- answer NOT_FOUND because the last thing the block did was look for an account
  -- row that does not exist.
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  r2 := public.confirm_handoff(o1);
  ASSERT (r2->>'ok')::boolean IS TRUE,
    '904: the settling confirmation on a direct handoff with no insurance account answered ' || r2::text;
  ASSERT COALESCE(r2->>'code', '') <> 'NOT_FOUND',
    '904: the settling confirmation reported the handoff as missing: ' || r2::text;
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o1;
  ASSERT st = 'both_confirmed',
    '904: the settling confirmation left the handoff in ' || COALESCE(st, 'null');
END $$;
ROLLBACK;
