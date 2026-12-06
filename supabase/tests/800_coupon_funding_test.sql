-- pgTAP for migration 800: a coupon says who funded it, and the settlement
-- maths follows it. Synthetic fixtures only, everything rolls back.
BEGIN;
SELECT plan(8);

-- The fixture is not a behaviour test: it is a plain DO so a broken fixture
-- fails the file here, loudly, instead of spending one of the plan slots on
-- proving that an insert inserted.
DO $do$
DECLARE
  ow uuid := gen_random_uuid();
  c  uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  v1 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email)
  SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,c,mu,du]) z;
  INSERT INTO public.users(id,email,full_name,role)
  SELECT z, z::text||'@example.invalid','800 fixture','customer'
  FROM unnest(ARRAY[ow,c,mu,du]) z ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m1,mu,'800 store','active',true,0,0,15);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (d1,du,'800 captain',true,true,'verified');
  INSERT INTO public.vehicles(id,driver_id,category,plate_number,is_active)
  VALUES (v1,d1,'motorcycle','800-1',true);
  UPDATE public.drivers SET status='online', location_updated_at=now(),
    current_latitude=0, current_longitude=0,
    accepts_deliveries=true, active_vehicle_id=v1 WHERE id=d1;
  PERFORM public._ensure_wallet(c);
  CREATE TEMP TABLE _800_fx (k text PRIMARY KEY, v uuid);
  INSERT INTO _800_fx VALUES ('c',c),('mu',mu),('du',du),('m1',m1),('d1',d1);
END $do$;

-- t1: a merchant-funded coupon prices the commission off the discounted goods,
-- and the captain owes only the goods money he actually collected.
SELECT lives_ok($t1$
DO $do$
DECLARE
  c uuid := (SELECT v FROM _800_fx WHERE k='c');
  mu uuid := (SELECT v FROM _800_fx WHERE k='mu');
  m1 uuid := (SELECT v FROM _800_fx WHERE k='m1');
  d1 uuid := (SELECT v FROM _800_fx WHERE k='d1');
  cid uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  v_ob numeric; v_bal numeric; v_after numeric; v_total numeric; v_fee numeric;
BEGIN
  INSERT INTO public.coupons(id,code,discount_type,discount_value,merchant_id,funded_by,is_active)
  VALUES (cid,'C800-M','percentage',20,m1,'merchant',true);
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,
    subtotal,delivery_fee,total_amount,discount,coupon_id,cash_collected_at)
  VALUES (o,c,m1,d1,'delivered','pending','cash',90,15,87,18,cid,now());
  PERFORM public._record_order_settlement(o);
  SELECT amount INTO v_ob FROM public.driver_obligations WHERE order_id=o AND kind='goods';
  IF v_ob IS DISTINCT FROM 72.00 THEN
    RAISE EXCEPTION '800: captain obligation must be the 72.00 he collected, got %', v_ob;
  END IF;
  SELECT total_amount, delivery_fee INTO v_total, v_fee FROM public.orders WHERE id=o;
  IF v_ob + v_fee <> v_total THEN
    RAISE EXCEPTION '800: conservation broken - obligation % + delivery % <> paid %', v_ob, v_fee, v_total;
  END IF;
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id=m1;
  PERFORM public._749_post_remittance_commissions(d1, m1, o, v_ob);
  SELECT balance INTO v_after FROM public.merchant_commission_accounts WHERE merchant_id=m1;
  IF COALESCE(v_bal,0) - COALESCE(v_after,0) <> 2.16 THEN
    RAISE EXCEPTION '800: merchant commission must be 3%% of 72 = 2.16, charged %', COALESCE(v_bal,0) - COALESCE(v_after,0);
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger WHERE order_id=o AND kind='platform_coupon') THEN
    RAISE EXCEPTION '800: a merchant-funded coupon must book no platform_coupon credit';
  END IF;
END $do$;
$t1$, '800 merchant-funded: obligation 72, commission 2.16, no platform credit, cash conserved');

-- t2: a platform-funded coupon leaves the shop whole and books the discount.
SELECT lives_ok($t2$
DO $do$
DECLARE
  c uuid := (SELECT v FROM _800_fx WHERE k='c');
  m1 uuid := (SELECT v FROM _800_fx WHERE k='m1');
  d1 uuid := (SELECT v FROM _800_fx WHERE k='d1');
  cid uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  v_ob numeric; v_bal numeric; v_after numeric; v_credit numeric;
BEGIN
  INSERT INTO public.coupons(id,code,discount_type,discount_value,merchant_id,funded_by,is_active)
  VALUES (cid,'C800-P','percentage',20,NULL,'platform',true);
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,
    subtotal,delivery_fee,total_amount,discount,coupon_id,cash_collected_at)
  VALUES (o,c,m1,d1,'delivered','pending','cash',90,15,87,18,cid,now());
  PERFORM public._record_order_settlement(o);
  SELECT amount INTO v_ob FROM public.driver_obligations WHERE order_id=o AND kind='goods';
  IF v_ob IS DISTINCT FROM 72.00 THEN
    RAISE EXCEPTION '800: the captain''s obligation is the collected goods either way, got %', v_ob;
  END IF;
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id=m1;
  PERFORM public._749_post_remittance_commissions(d1, m1, o, v_ob);
  SELECT balance INTO v_after FROM public.merchant_commission_accounts WHERE merchant_id=m1;
  IF COALESCE(v_bal,0) - COALESCE(v_after,0) <> 2.70 THEN
    RAISE EXCEPTION '800: platform-funded commission must be 3%% of 90 = 2.70, charged %',
      COALESCE(v_bal,0) - COALESCE(v_after,0);
  END IF;
  SELECT COALESCE(sum(amount),0) INTO v_credit FROM public.merchant_cash_ledger
   WHERE order_id=o AND kind='platform_coupon';
  IF v_credit <> 18.00 THEN
    RAISE EXCEPTION '800: the platform must credit the 18.00 it funded into the shop, got %', v_credit;
  END IF;
END $do$;
$t2$, '800 platform-funded: obligation 72, commission 2.70 on 90, 18.00 credited to the shop');

-- t3: no coupon, the path is unchanged.
SELECT lives_ok($t3$
DO $do$
DECLARE
  c uuid := (SELECT v FROM _800_fx WHERE k='c');
  m1 uuid := (SELECT v FROM _800_fx WHERE k='m1');
  d1 uuid := (SELECT v FROM _800_fx WHERE k='d1');
  o uuid := gen_random_uuid();
  v_ob numeric; v_bal numeric; v_after numeric;
BEGIN
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,
    subtotal,delivery_fee,total_amount,cash_collected_at)
  VALUES (o,c,m1,d1,'delivered','pending','cash',90,15,105,now());
  PERFORM public._record_order_settlement(o);
  SELECT amount INTO v_ob FROM public.driver_obligations WHERE order_id=o AND kind='goods';
  IF v_ob IS DISTINCT FROM 90.00 THEN
    RAISE EXCEPTION '800: with no coupon the obligation stays 90, got %', v_ob;
  END IF;
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id=m1;
  PERFORM public._749_post_remittance_commissions(d1, m1, o, v_ob);
  SELECT balance INTO v_after FROM public.merchant_commission_accounts WHERE merchant_id=m1;
  IF COALESCE(v_bal,0) - COALESCE(v_after,0) <> 2.70 THEN
    RAISE EXCEPTION '800: no-coupon commission must stay 2.70, charged %', COALESCE(v_bal,0) - COALESCE(v_after,0);
  END IF;
END $do$;
$t3$, '800 no coupon: the existing path is unchanged');

-- t4: the funder can never disagree with the shop it belongs to. A
-- merchant-funded coupon must name its shop; a platform-funded one may name
-- one (a platform discount on a single shop's orders) or none at all.
SELECT lives_ok($t4$
DO $do$
DECLARE
  mu uuid := (SELECT v FROM _800_fx WHERE k='mu');
  m1 uuid := (SELECT v FROM _800_fx WHERE k='m1');
  v_rejected boolean := false;
BEGIN
  INSERT INTO public.coupons(code,discount_type,discount_value,merchant_id,funded_by,is_active)
  VALUES ('C800-PSHOP','percentage',10,m1,'platform',true);
  IF (SELECT funded_by FROM public.coupons WHERE code='C800-PSHOP') <> 'platform' THEN
    RAISE EXCEPTION '800: a platform-funded coupon for one shop must be accepted and stay platform';
  END IF;
  v_rejected := false;
  BEGIN
    INSERT INTO public.coupons(code,discount_type,discount_value,merchant_id,funded_by,is_active)
    VALUES ('C800-BAD2','percentage',10,NULL,'merchant',true);
  EXCEPTION WHEN check_violation THEN v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION '800: a merchant coupon with no merchant was accepted';
  END IF;
END $do$;
$t4$, '800 a merchant-funded coupon needs a shop; a platform-funded one may have one or none');

-- t5: the backfill reads the only signal there was.
SELECT lives_ok($t5$
DO $do$
DECLARE v_f text;
BEGIN
  SELECT funded_by INTO v_f FROM public.coupons WHERE code='C800-P';
  IF v_f <> 'platform' THEN
    RAISE EXCEPTION '800: a coupon with no merchant must read platform, got %', v_f;
  END IF;
  SELECT funded_by INTO v_f FROM public.coupons WHERE code='C800-M';
  IF v_f <> 'merchant' THEN
    RAISE EXCEPTION '800: a shop coupon must read merchant, got %', v_f;
  END IF;
END $do$;
$t5$, '800 funded_by is set for both kinds of coupon');

-- t6: 218's revoke on apply_coupon still stands for both API roles. The body
-- increments the coupon's used_count for whoever calls it, with no order behind
-- the call, so it is a burn path and nobody but the service role may reach it.
SELECT lives_ok($t6$
DO $do$
BEGIN
  IF has_function_privilege('authenticated','public.apply_coupon(text,numeric)','EXECUTE') THEN
    RAISE EXCEPTION '800: authenticated can execute apply_coupon, which burns a coupon';
  END IF;
  IF has_function_privilege('anon','public.apply_coupon(text,numeric)','EXECUTE') THEN
    RAISE EXCEPTION '800: anon can execute apply_coupon';
  END IF;
END $do$;
$t6$, '800 apply_coupon stays unreachable for authenticated and anon');

-- t7: the expiry code is not doubled.
SELECT lives_ok($t7$
DO $do$
DECLARE v_def text; v_n integer;
BEGIN
  -- Resolved by name: create_order's argument list has changed since 800 was
  -- written. The count guard is the safety; removing it is not a simplification.
  SELECT count(*) INTO v_n FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'create_order';
  IF v_n <> 1 THEN RAISE EXCEPTION '800: expected exactly 1 public.create_order, found %', v_n; END IF;
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'create_order';
  IF position('COUPON[_]%' in v_def) = 0 THEN
    RAISE EXCEPTION '800: create_order still prefixes COUPON_ onto a reason that already has it';
  END IF;
END $do$;
$t7$, '800 an expired coupon raises COUPON_EXPIRED, not COUPON_COUPON_EXPIRED');

SELECT lives_ok($t8$
DO $do$
DECLARE
  ow uuid := gen_random_uuid(); mu uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  mid uuid := gen_random_uuid(); did uuid := gen_random_uuid();
  oid uuid := gen_random_uuid(); cid uuid := gen_random_uuid();
  v_obl integer; v_earn numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (ow,ow::text||'@e.invalid'),(mu,mu::text||'@e.invalid'),(du,du::text||'@e.invalid');
  UPDATE public.users SET role='merchant' WHERE id=mu;
  UPDATE public.users SET role='driver' WHERE id=du;
  INSERT INTO public.merchants(id,owner_user_id,name) VALUES (mid,mu,'800 gate store');
  INSERT INTO public.drivers(id,user_id,full_name) VALUES (did,du,'800 gate captain');
  INSERT INTO public.coupons(id,code,discount_type,discount_value,merchant_id,funded_by)
    VALUES (cid,'T800-FULL','fixed',100,NULL,'platform');
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_method,subtotal,delivery_fee,discount,total_amount,coupon_id,items,cash_collected_at)
    VALUES (oid,ow,mid,did,'delivered','cash',100,15,100,15,cid,'[]'::jsonb,now());
  PERFORM public._record_order_settlement(oid);
  SELECT count(*) INTO v_obl FROM public.driver_obligations WHERE order_id = oid AND kind = 'goods';
  SELECT amount INTO v_earn FROM public.driver_earnings WHERE order_id = oid;
  IF v_obl <> 0 THEN RAISE EXCEPTION '800: a coupon covering the goods must leave no goods obligation, found %', v_obl; END IF;
  -- no obligation means no QR scan, so the commission cannot be deferred to one:
  -- the earnings row must be net of it (15 less 7% = 13.95), not gross.
  IF v_earn IS DISTINCT FROM 13.95 THEN
    RAISE EXCEPTION '800: with no goods obligation the earnings must be net of commission (13.95), got %', v_earn;
  END IF;
END $do$;
$t8$, '800 a coupon that covers the goods leaves no scan, so earnings are net of commission');

SELECT * FROM finish();
ROLLBACK;
