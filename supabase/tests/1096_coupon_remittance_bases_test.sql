-- 1096_coupon_remittance_bases_test.sql — pgTAP suite for migration 1096.
--
-- What this proves: a coupon is money already taken off the bill, so the captain's
-- obligation is the goods money he actually holds, and the merchant's commission base
-- depends on who funded the coupon.
--
--   90 goods, 9 coupon, 15 delivery (customer pays 81 + 15):
--     captain obligation        81.00   always — it is what he collected
--     merchant commission       2.43    merchant-funded (3% of 81)
--     merchant commission       2.70    platform-funded (3% of 90)
--     shop goods credit        +9.00    platform-funded only, kind 'platform_coupon'
--
-- Before 1096 the obligation was 90 in both cases (the captain was short 9 on every
-- coupon order) and the commission was always 3% of 90 (a shop that funded its own
-- coupon paid commission on money it never received).
--
-- Style follows supabase/tests/749_settlement_fix_test.sql: BEGIN / plan / one lives_ok
-- block for the fixture and the two settlement calls / individual assertions against the
-- tables / finish() / ROLLBACK. Money is read from the tables, never from a return payload.
--
-- The numbers are asserted, not described: on a database without 1096 this file fails at
-- the first assertion (obligation 90, not 81), which is the red run that proves the
-- assertions can fail.

BEGIN;
SELECT plan(14);

SELECT lives_ok($setup$
DO $do$
DECLARE
  mu uuid := gen_random_uuid();   -- merchant owner
  du uuid := gen_random_uuid();   -- captain's user
  cu uuid := gen_random_uuid();   -- customer
  m1 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  v1 uuid := gen_random_uuid();
  cm uuid := gen_random_uuid();   -- merchant-funded coupon
  cp uuid := gen_random_uuid();   -- platform-funded coupon
  cf uuid := gen_random_uuid();   -- platform-funded coupon that pays the whole bill
  o1 uuid := gen_random_uuid();   -- order with the merchant-funded coupon
  o2 uuid := gen_random_uuid();   -- order with the platform-funded coupon
  o3 uuid := gen_random_uuid();   -- order the platform funded entirely
  v jsonb;
BEGIN
  -- 1096 must be applied before this file can mean anything. Fail, do not skip.
  IF to_regprocedure('public._order_platform_coupon(uuid)') IS NULL THEN
    RAISE EXCEPTION '1096 is not applied: public._order_platform_coupon(uuid) is absent. This test asserts the post-1096 bases and cannot pass without it.';
  END IF;

  INSERT INTO auth.users(id,email)
  SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[mu,du,cu]) z;
  -- phone is NOT NULL on this table and carries no shape check (only contact_phone does),
  -- so a synthetic value is used and no real number is written anywhere.
  INSERT INTO public.users(id,email,full_name,role,phone)
  SELECT z, z::text||'@example.invalid','1096 fixture','customer','1096-'||z::text
  FROM unnest(ARRAY[mu,du,cu]) z ON CONFLICT(id) DO NOTHING;

  -- 3% for both sides, keyed by account, so the arithmetic in this file is checkable by hand.
  -- rate is a percentage number here, not a fraction: get_commission_rate returns 3 for 3%, and
  -- calculate_commission divides by 100. Measured: with 0.03 written here the merchant commission
  -- on 90 came out 0.03, which is 3% of nothing anyone meant.
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,is_active,effective_from,description)
  VALUES ('account', mu::text, 3, true, CURRENT_DATE, '1096 fixture merchant 3%'),
         ('account', du::text, 3, true, CURRENT_DATE, '1096 fixture captain 3%');

  -- The remittance path resolves its rates and its grace from seeded tables, and a shape-only
  -- database has none of those rows. These are production's own seed values, quoted from the
  -- migration that wrote them, not values chosen to make the arithmetic come out:
  --   749:4240-4241  commission_rates (platform, driver,   NULL) 7%   'migration 749 seed'
  --   749:4243-4244  commission_rates (platform, merchant, NULL) 3%   'migration 749 seed'
  --   749:4247-4249  grace_periods    (platform, NULL,     NULL) 12h  'Q-2 default 12h'
  -- A behavioural assertion that only passes because a harness was patched until it did is not
  -- a test; reproducing production's seed is what a fixture is for. The file rolls back.
  DELETE FROM public.commission_rates
   WHERE scope='platform' AND entity_type IN ('driver','merchant') AND entity_id IS NULL;
  INSERT INTO public.commission_rates(scope,entity_type,entity_id,rate_pct,set_by,reason)
  VALUES ('platform','driver',NULL,7,'00000000-0000-0000-0000-000000000000','migration 749 seed'),
         ('platform','merchant',NULL,3,'00000000-0000-0000-0000-000000000000','migration 749 seed');
  DELETE FROM public.grace_periods WHERE scope='platform';
  INSERT INTO public.grace_periods(scope,entity_type,entity_id,grace_hours,set_by,reason)
  VALUES ('platform',NULL,NULL,12,'00000000-0000-0000-0000-000000000000','migration 749 seed - Q-2 default 12h');

  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m1,mu,'1096 store','active',true,0,0,15);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (d1,du,'1096 captain',true,true,'verified');
  INSERT INTO public.vehicles(id,driver_id,category,plate_number,is_active)
  VALUES (v1,d1,'motorcycle','1096-1',true);
  UPDATE public.drivers SET status='online', location_updated_at=now(),
    current_latitude=0, current_longitude=0, accepts_deliveries=true,
    active_vehicle_id=v1 WHERE id=d1;

  -- The two coupons differ only in who pays for them.
  INSERT INTO public.coupons(id,code,description,discount_type,discount_value,minimum_order,maximum_discount,merchant_id,is_active)
  VALUES (cm,'1096SHOP','1096 merchant-funded',  'fixed',9,0,9,m1,  true),
         (cp,'1096PLAT','1096 platform-funded',  'fixed',9,0,9,NULL,true),
         (cf,'1096FULL','1096 platform-funded, whole bill','fixed',90,0,90,NULL,true);

  -- 90 goods, 9 off, 15 delivery: the customer hands the captain 81 + 15.
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,discount,total_amount,coupon_id)
  VALUES (o1,cu,m1,d1,'delivering','pending','cash',90,15,9,96,cm),
         (o2,cu,m1,d1,'delivering','pending','cash',90,15,9,96,cp),
         -- the whole goods bill is the platform's: 90 goods, 90 off, the customer pays 15 delivery
         (o3,cu,m1,d1,'delivering','pending','cash',90,15,90,15,cf);
  UPDATE public.orders SET cash_collected_at = now() - interval '5 minutes',
    status='delivered' WHERE id IN (o1,o2,o3);

  PERFORM public._record_order_settlement(o1);
  PERFORM public._record_order_settlement(o2);
  PERFORM public._record_order_settlement(o3);

  -- The captain remits what he collected: 81 + 81 = 162, not the 180 the list price says.
  -- This is the step that posts the merchant commission for a cash order and the
  -- platform-funded coupon credit, so the two assertions that follow depend on it.
  PERFORM set_config('request.jwt.claim.sub',mu::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_create_remittance_token(162);
  IF NOT COALESCE((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '1096 fixture: merchant_create_remittance_token(162) failed: %', v;
  END IF;
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM public.captain_confirm_remittance_qr(v->>'token');
  PERFORM set_config('role','none',true);

  CREATE TEMP TABLE _1096_fx(k text primary key, v uuid) ON COMMIT DROP;
  INSERT INTO _1096_fx VALUES ('m1',m1),('d1',d1),('o1',o1),('o2',o2),('o3',o3),('mu',mu),('cm',cm);
END
$do$;
$setup$, 'fixture: 90 goods + 9 coupon + 15 delivery, one merchant-funded and one platform-funded order, both settled');

-- 1-2. The captain owes the goods money he collected, whoever funded the coupon.
SELECT is(
  (SELECT amount FROM public.driver_obligations
    WHERE order_id = (SELECT v FROM _1096_fx WHERE k='o1') AND kind='goods'),
  81::numeric,
  'merchant-funded coupon: captain owes 81, the goods money he actually collected (not 90)');

SELECT is(
  (SELECT amount FROM public.driver_obligations
    WHERE order_id = (SELECT v FROM _1096_fx WHERE k='o2') AND kind='goods'),
  81::numeric,
  'platform-funded coupon: captain owes the same 81 — a coupon never changes what he owes');

-- 3-4. The merchant commission base follows the funder.
SELECT is(
  (SELECT commission_amount FROM public.platform_commissions
    WHERE reference_type='order' AND reference_id = (SELECT v FROM _1096_fx WHERE k='o1')),
  2.43::numeric,
  'merchant-funded coupon: commission is 3% of 81 = 2.43, charged on what the shop received');

SELECT is(
  (SELECT commission_amount FROM public.platform_commissions
    WHERE reference_type='order' AND reference_id = (SELECT v FROM _1096_fx WHERE k='o2')),
  2.70::numeric,
  'platform-funded coupon: commission is 3% of 90 = 2.70, because the platform paid that 9');

-- 5. The shop is made whole only when the platform funded the coupon.
SELECT is(
  (SELECT count(*) FROM public.merchant_cash_ledger
    WHERE order_id = (SELECT v FROM _1096_fx WHERE k='o1') AND kind='platform_coupon'),
  0::bigint,
  'merchant-funded coupon: no credit — the shop funded its own discount and is not owed it back');

-- 6-7. The remittance closes both obligations with nothing left owing, and the
-- platform-funded coupon is the only one that puts money back in the shop's ledger.
SELECT is(
  (SELECT count(*) FROM public.driver_obligations
    WHERE order_id IN (SELECT v FROM _1096_fx WHERE k IN ('o1','o2'))
      AND kind='goods' AND status='settled' AND COALESCE(shortfall,0)=0),
  2::bigint,
  'both obligations settle with zero shortfall: the captain remitted the 81 he collected on each');

SELECT is(
  (SELECT COALESCE(sum(amount),0) FROM public.merchant_cash_ledger
    WHERE order_id = (SELECT v FROM _1096_fx WHERE k='o2') AND kind='platform_coupon'),
  9::numeric,
  'platform-funded coupon: the shop is credited the 9 it did not collect, kind platform_coupon');

-- 8. A pre-1096 obligation stores the pre-coupon subtotal. The scan must not count the
-- discount twice: before this fix the base was the stored obligation plus the current
-- platform coupon (90 + 9 = 99), so the debit came out 2.97 while the row said 2.70.
UPDATE public.driver_obligations SET amount = 90, status = 'open', shortfall = NULL
 WHERE order_id = (SELECT v FROM _1096_fx WHERE k='o2') AND kind = 'goods';
SELECT public._749_post_remittance_commissions(
  (SELECT v FROM _1096_fx WHERE k='d1'), (SELECT v FROM _1096_fx WHERE k='m1'),
  (SELECT v FROM _1096_fx WHERE k='o2'), 90);
SELECT is(
  (SELECT commission_amount FROM public.platform_commissions
    WHERE reference_type='order' AND reference_id = (SELECT v FROM _1096_fx WHERE k='o2')),
  2.70::numeric,
  'a stored pre-1096 obligation of 90 with a 9 platform coupon charges 2.70, not 2.97 on 99');

-- 9-10. Who funded the coupon is frozen at delivery. An admin flipping the coupon to
-- platform-funded afterwards must not re-price the order or pay the shop its own discount.
UPDATE public.coupons SET merchant_id = NULL WHERE id = (SELECT v FROM _1096_fx WHERE k='cm');
SELECT public._749_post_remittance_commissions(
  (SELECT v FROM _1096_fx WHERE k='d1'), (SELECT v FROM _1096_fx WHERE k='m1'),
  (SELECT v FROM _1096_fx WHERE k='o1'), 81);
SELECT is(
  (SELECT commission_amount FROM public.platform_commissions
    WHERE reference_type='order' AND reference_id = (SELECT v FROM _1096_fx WHERE k='o1')),
  2.43::numeric,
  'flipping a merchant-funded coupon to platform after delivery does not re-price the commission');
SELECT is(
  (SELECT count(*) FROM public.merchant_cash_ledger
    WHERE order_id = (SELECT v FROM _1096_fx WHERE k='o1') AND kind='platform_coupon'),
  0::bigint,
  'flipping the coupon after delivery does not pay the shop for its own discount');

-- 11-12. A fully coupon-funded order has no goods obligation, so no remittance token is ever
-- issued for it and the scan never runs: the platform's coupon has to be paid where the order
-- settles. Before this fix it was paid only at the scan, which such an order never reaches.
SELECT is(
  (SELECT count(*) FROM public.driver_obligations
    WHERE order_id = (SELECT v FROM _1096_fx WHERE k='o3') AND kind='goods'),
  0::bigint,
  'a fully coupon-funded order has no goods obligation to remit');
SELECT is(
  (SELECT COALESCE(sum(amount),0) FROM public.merchant_cash_ledger
    WHERE order_id = (SELECT v FROM _1096_fx WHERE k='o3') AND kind='platform_coupon'),
  90::numeric,
  'a fully coupon-funded order still pays the shop the 90 the platform funded');

-- 13. A fully coupon-funded order never gets a scan, so the captain's delivery earnings
-- have to be written NET: GROSS would record the fee with its commission charged nowhere.
SELECT is(
  (SELECT amount FROM public.driver_earnings
    WHERE order_id = (SELECT v FROM _1096_fx WHERE k='o3')),
  14.55::numeric,
  'a fully coupon-funded order writes the captain net of the 0.45 commission, because no scan will ever charge it');

SELECT * FROM finish();
ROLLBACK;
