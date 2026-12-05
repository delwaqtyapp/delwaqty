-- pgTAP for migration 772: coupon reconciliation on a cash order.
-- Synthetic fixtures only (@example.invalid), everything rolls back.
BEGIN;
SELECT plan(8);

SELECT lives_ok($setup$
DO $do$
DECLARE
  mo uuid := gen_random_uuid(); du uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();
  cm uuid := gen_random_uuid(); cp uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[mo,du,cu]) z;
  INSERT INTO public.users(id,email,full_name,role)
  SELECT z, z::text||'@example.invalid','772 fixture','customer' FROM unnest(ARRAY[mo,du,cu]) z
  ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m1,mo,'772 shop','grocery','active',true,0,0,15);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (d1,du,'772 captain',true,true,'verified');
  INSERT INTO public.coupons(id,code,description,discount_type,discount_value,merchant_id,is_active)
  VALUES (cm,'772-MERCHANT','772 shop-funded coupon','fixed',9,m1,true),
         (cp,'772-PLATFORM','772 platform-funded coupon','fixed',9,NULL,true);
  -- subtotal 90, coupon 9, delivery 15, customer pays 96 cash
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,
                            payment_method,subtotal,delivery_fee,discount,total_amount,coupon_id)
  VALUES (o1,cu,m1,'772 shop',d1,'delivered','pending','cash',90,15,9,96,cm),
         (o2,cu,m1,'772 shop',d1,'delivered','pending','cash',90,15,9,96,cp),
         (o3,cu,m1,'772 shop',d1,'delivered','pending','cash',90,15,0,105,NULL);
  CREATE TEMP TABLE _772_fx (k text PRIMARY KEY, v uuid);
  INSERT INTO _772_fx VALUES ('mo',mo),('du',du),('cu',cu),('m1',m1),('d1',d1),
                             ('cm',cm),('cp',cp),('o1',o1),('o2',o2),('o3',o3);
END $do$;
$setup$, '772 SETUP');

-- t2: the captain owes what he collected, not the list price
SELECT lives_ok($t2$
DO $do$
DECLARE o1 uuid := (SELECT v FROM _772_fx WHERE k='o1'); o2 uuid := (SELECT v FROM _772_fx WHERE k='o2');
  o3 uuid := (SELECT v FROM _772_fx WHERE k='o3'); v_amt numeric;
BEGIN
  PERFORM public._record_order_settlement(o1);
  PERFORM public._record_order_settlement(o2);
  PERFORM public._record_order_settlement(o3);
  SELECT amount INTO v_amt FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods';
  IF v_amt IS DISTINCT FROM 81.00 THEN
    RAISE EXCEPTION '772: merchant-funded coupon — captain obligation is %, expected 81.00', v_amt;
  END IF;
  SELECT amount INTO v_amt FROM public.driver_obligations WHERE order_id = o2 AND kind = 'goods';
  IF v_amt IS DISTINCT FROM 81.00 THEN
    RAISE EXCEPTION '772: platform-funded coupon — captain obligation is %, expected 81.00', v_amt;
  END IF;
  SELECT amount INTO v_amt FROM public.driver_obligations WHERE order_id = o3 AND kind = 'goods';
  IF v_amt IS DISTINCT FROM 90.00 THEN
    RAISE EXCEPTION '772: no coupon — captain obligation is %, expected 90.00', v_amt;
  END IF;
END $do$;
$t2$, '772 the captain owes the goods money he collected (81 on a 90 order with a 9 coupon)');

-- t3: a shop-funded coupon shrinks the merchant commission base
SELECT lives_ok($t3$
DO $do$
DECLARE o1 uuid := (SELECT v FROM _772_fx WHERE k='o1'); r public.platform_commissions%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public.platform_commissions
   WHERE reference_type = 'order' AND reference_id = o1;
  IF NOT FOUND THEN RAISE EXCEPTION '772: no order commission row'; END IF;
  IF r.gross_amount <> 81.00 OR r.commission_amount <> 2.43 THEN
    RAISE EXCEPTION '772: shop-funded base wrong — gross %, commission % (expected 81.00 / 2.43)',
      r.gross_amount, r.commission_amount;
  END IF;
END $do$;
$t3$, '772 shop-funded coupon: 3% of 81 = 2.43, not 3% of 90');

-- t4: a platform-funded coupon does NOT shrink the base (the platform paid it)
SELECT lives_ok($t4$
DO $do$
DECLARE o2 uuid := (SELECT v FROM _772_fx WHERE k='o2'); r public.platform_commissions%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public.platform_commissions
   WHERE reference_type = 'order' AND reference_id = o2;
  IF NOT FOUND THEN RAISE EXCEPTION '772: no order commission row'; END IF;
  IF r.gross_amount <> 90.00 OR r.commission_amount <> 2.70 THEN
    RAISE EXCEPTION '772: platform-funded base wrong — gross %, commission % (expected 90.00 / 2.70)',
      r.gross_amount, r.commission_amount;
  END IF;
END $do$;
$t4$, '772 platform-funded coupon: the shop is charged on the full 90');

-- t5: the QR scan charges the shop 2.43 on a shop-funded coupon and credits nothing
SELECT lives_ok($t5$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _772_fx WHERE k='m1'); d1 uuid := (SELECT v FROM _772_fx WHERE k='d1');
  o1 uuid := (SELECT v FROM _772_fx WHERE k='o1'); v_bal numeric; v_n int; v_d numeric;
BEGIN
  PERFORM public._749_post_remittance_commissions(d1, m1, o1, 81.00);
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS DISTINCT FROM -2.43 THEN
    RAISE EXCEPTION '772: shop wallet after the scan is %, expected -2.43', v_bal;
  END IF;
  SELECT balance INTO v_d FROM public.driver_commission_accounts WHERE driver_id = d1;
  IF v_d IS DISTINCT FROM -5.67 THEN
    RAISE EXCEPTION '772: captain wallet after the scan is %, expected -5.67', v_d;
  END IF;
  SELECT count(*) INTO v_n FROM public.merchant_cash_ledger
   WHERE order_id = o1 AND kind = 'platform_coupon';
  IF v_n <> 0 THEN
    RAISE EXCEPTION '772: a shop-funded coupon credited the shop (% rows)', v_n;
  END IF;
END $do$;
$t5$, '772 shop-funded coupon: 81 collected - 2.43 commission = 78.57, no platform credit');

-- t6: a platform-funded coupon charges 2.70 and pays the shop the coupon value
SELECT lives_ok($t6$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _772_fx WHERE k='m1'); d1 uuid := (SELECT v FROM _772_fx WHERE k='d1');
  o2 uuid := (SELECT v FROM _772_fx WHERE k='o2'); v_bal numeric; v_n int; v_amt numeric; v_cash numeric;
BEGIN
  PERFORM public._749_post_remittance_commissions(d1, m1, o2, 81.00);
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS DISTINCT FROM -2.70 THEN
    RAISE EXCEPTION '772: shop wallet after the scan is %, expected -2.70', v_bal;
  END IF;
  SELECT count(*), max(amount) INTO v_n, v_amt FROM public.merchant_cash_ledger
   WHERE order_id = o2 AND kind = 'platform_coupon';
  IF v_n <> 1 OR v_amt <> 9.00 THEN
    RAISE EXCEPTION '772: platform coupon credit is % rows of % (expected 1 of +9.00)', v_n, v_amt;
  END IF;
  SELECT balance INTO v_cash FROM public.merchant_cash_balances WHERE merchant_id = m1;
  IF v_cash IS DISTINCT FROM 9.00 THEN
    RAISE EXCEPTION '772: shop goods money is %, expected 9.00', v_cash;
  END IF;
END $do$;
$t6$, '772 platform-funded coupon: 81 collected + 9 platform credit - 2.70 = 87.30');

-- t7: the coupon credit is once per order, however many times the scan is replayed
SELECT lives_ok($t7$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _772_fx WHERE k='m1'); d1 uuid := (SELECT v FROM _772_fx WHERE k='d1');
  o2 uuid := (SELECT v FROM _772_fx WHERE k='o2'); v_cash numeric; v_n int; v_bal numeric;
BEGIN
  PERFORM public._749_post_remittance_commissions(d1, m1, o2, 81.00);
  SELECT count(*) INTO v_n FROM public.merchant_cash_ledger
   WHERE order_id = o2 AND kind = 'platform_coupon';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '772: a replayed scan wrote % coupon rows', v_n;
  END IF;
  SELECT balance INTO v_cash FROM public.merchant_cash_balances WHERE merchant_id = m1;
  IF v_cash IS DISTINCT FROM 9.00 THEN
    RAISE EXCEPTION '772: a replayed scan moved the goods money to %', v_cash;
  END IF;
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS DISTINCT FROM -2.70 THEN
    RAISE EXCEPTION '772: a replayed scan moved the shop wallet to %', v_bal;
  END IF;
END $do$;
$t7$, '772 the coupon credit and the commission are once per order');

-- t8: an order with no coupon is untouched
SELECT lives_ok($t8$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _772_fx WHERE k='m1'); d1 uuid := (SELECT v FROM _772_fx WHERE k='d1');
  o3 uuid := (SELECT v FROM _772_fx WHERE k='o3'); r public.platform_commissions%ROWTYPE;
  v_cash numeric; v_n int;
BEGIN
  SELECT * INTO r FROM public.platform_commissions WHERE reference_type = 'order' AND reference_id = o3;
  IF NOT FOUND OR r.gross_amount <> 90.00 OR r.commission_amount <> 2.70 THEN
    RAISE EXCEPTION '772: no-coupon commission row wrong: %', r;
  END IF;
  PERFORM public._749_post_remittance_commissions(d1, m1, o3, 90.00);
  SELECT count(*) INTO v_n FROM public.merchant_cash_ledger
   WHERE order_id = o3 AND kind = 'platform_coupon';
  IF v_n <> 0 THEN
    RAISE EXCEPTION '772: a coupon credit appeared on an order with no coupon';
  END IF;
  SELECT balance INTO v_cash FROM public.merchant_cash_balances WHERE merchant_id = m1;
  IF v_cash IS DISTINCT FROM 9.00 THEN
    RAISE EXCEPTION '772: a no-coupon order moved the goods money to % (expected 9.00)', v_cash;
  END IF;
END $do$;
$t8$, '772 an order with no coupon keeps the full base and gets no credit');

SELECT * FROM finish();
ROLLBACK;
