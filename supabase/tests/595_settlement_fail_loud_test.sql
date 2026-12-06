-- 595: a missing commission rate blocks delivery settlement instead of recording 0%. Fixtures roll back.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid(); o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  msg text; st text; n integer; rr numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010003'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open) VALUES (m1, mo, 'Fail Loud Fixture', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Fail Loud Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, c, m1, 'Fail Loud Fixture', dr, 'delivering', 'pending', 'card', 100, 20, 120);

  -- own rules, whatever the database already holds (rolled back with the rest)
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true), ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);
  -- 901: the ladder reads commission_rates as well, so deactivating a rule is no
  -- longer the same as "no rate": the seeded platform row would answer and the
  -- fail-loud below would never fire. Both sources are cleared, so each case
  -- produces the condition it claims to produce. The rollback restores them.
  DELETE FROM public.commission_rates WHERE entity_type IN ('merchant','driver');

  -- no driver rate: delivery is refused with a clear error and the order stays open
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key='driver' AND effective_from = CURRENT_DATE - 30;
  BEGIN
    UPDATE public.orders SET status = 'delivered' WHERE id = o1;
    RAISE EXCEPTION 'ZZ595a' USING ERRCODE = 'ZZ595';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    IF msg LIKE 'ZZ595%' THEN RAISE; END IF;
    ASSERT msg LIKE 'COMMISSION_RATE_MISSING driver%', '595: wrong error for missing driver rate: '||msg;
  END;
  SELECT status INTO st FROM public.orders WHERE id = o1;
  ASSERT st = 'delivering', '595: order moved to '||st||' without a driver rate';
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions WHERE reference_id = o1), '595: commission row written without a rate';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o1), '595: earnings written without a rate';

  -- driver rate back, merchant rate missing: refused for the merchant
  UPDATE public.commission_rules SET is_active = true WHERE entity_type='account_type' AND entity_key='driver' AND effective_from = CURRENT_DATE - 30;
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key='merchant' AND effective_from = CURRENT_DATE - 30;
  BEGIN
    UPDATE public.orders SET status = 'delivered' WHERE id = o1;
    RAISE EXCEPTION 'ZZ595b' USING ERRCODE = 'ZZ595';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    IF msg LIKE 'ZZ595%' THEN RAISE; END IF;
    ASSERT msg LIKE 'COMMISSION_RATE_MISSING merchant%', '595: wrong error for missing merchant rate: '||msg;
  END;
  SELECT status INTO st FROM public.orders WHERE id = o1;
  ASSERT st = 'delivering', '595: order moved to '||st||' without a merchant rate';

  -- both rates present: delivery works and the rows carry the real rates
  UPDATE public.commission_rules SET is_active = true WHERE entity_type='account_type' AND entity_key='merchant' AND effective_from = CURRENT_DATE - 30;
  UPDATE public.orders SET status = 'delivered' WHERE id = o1;
  SELECT status INTO st FROM public.orders WHERE id = o1;
  ASSERT st = 'delivered', '595: delivery failed with both rates present: '||st;
  SELECT commission_rate INTO rr FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order_driver';
  ASSERT rr IS NOT NULL AND rr > 0, '595: driver commission rate not recorded: '||coalesce(rr::text,'null');
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o1;
  ASSERT n = 1, '595: expected one earnings row, got '||n;

  -- an explicit 0% rule is a rate, not a missing one: delivery works and records 0
  UPDATE public.commission_rules SET rate = 0 WHERE entity_type='account_type' AND entity_key='driver' AND effective_from = CURRENT_DATE - 30;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o2, c, m1, 'Fail Loud Fixture', dr, 'delivering', 'pending', 'card', 100, 20, 120);
  UPDATE public.orders SET status = 'delivered' WHERE id = o2;
  SELECT status INTO st FROM public.orders WHERE id = o2;
  ASSERT st = 'delivered', '595: explicit 0% rule was treated as missing: '||st;
  SELECT commission_rate INTO rr FROM public.platform_commissions WHERE reference_id = o2 AND reference_type = 'order_driver';
  ASSERT rr = 0, '595: explicit 0% not recorded as 0: '||coalesce(rr::text,'null');
END $$;
ROLLBACK;
