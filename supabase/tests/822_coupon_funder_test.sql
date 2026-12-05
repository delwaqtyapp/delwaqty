-- 822: the funder decides the money, and the assertion is the merchant's actual receipt.
--   * platform-funded coupon: basis is the pre-discount subtotal, a platform_subsidies row is
--     booked with the sixth status and nothing owed to anyone;
--   * merchant-funded coupon: basis is the discounted amount, no subsidy row at all;
--   * the subsidy row cannot be chased: nothing escalates that table, and it creates no obligation.
-- Fixtures roll back.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  mid uuid := gen_random_uuid();
  did uuid := gen_random_uuid();
  c_plat uuid := gen_random_uuid();
  c_merch uuid := gen_random_uuid();
  ord1 uuid := gen_random_uuid();
  ord2 uuid := gen_random_uuid();
  v_gross1 numeric; v_gross2 numeric;
  n int; caught boolean;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o, o::text||'@example.invalid'), (mu, mu::text||'@example.invalid'), (du, du::text||'@example.invalid');
  UPDATE public.users SET role = 'owner'    WHERE id = o;
  UPDATE public.users SET role = 'merchant' WHERE id = mu;
  UPDATE public.users SET role = 'driver'   WHERE id = du;
  INSERT INTO public.merchants(id,owner_user_id,name) VALUES (mid, mu, '822 store');
  INSERT INTO public.drivers(id,user_id,full_name) VALUES (did, du, '822 captain');
  INSERT INTO public.coupons(id,code,discount_type,discount_value,merchant_id,funded_by) VALUES
    (c_plat,  'P822-PLAT',  'fixed', 10, NULL, 'platform'),
    (c_merch, 'P822-MERCH', 'fixed', 10, mid,  'merchant');
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_method,subtotal,delivery_fee,discount,total_amount,coupon_id,items)
  VALUES
    (ord1, o, mid, did, 'delivered', 'wallet', 100, 10, 10, 100, c_plat,  '[]'::jsonb),
    (ord2, o, mid, did, 'delivered', 'wallet', 100, 10, 10, 100, c_merch, '[]'::jsonb);

  IF public._merchant_commission_base(ord1) <> 100 THEN
    RAISE EXCEPTION '822: platform-funded basis must be the full subtotal 100, got %', public._merchant_commission_base(ord1);
  END IF;
  IF public._merchant_commission_base(ord2) <> 90 THEN
    RAISE EXCEPTION '822: merchant-funded basis must be the discounted 90, got %', public._merchant_commission_base(ord2);
  END IF;

  PERFORM public._record_order_settlement(ord1);
  PERFORM public._record_order_settlement(ord2);

  SELECT gross_amount INTO v_gross1 FROM public.platform_commissions
   WHERE reference_type = 'order' AND reference_id = ord1;
  SELECT gross_amount INTO v_gross2 FROM public.platform_commissions
   WHERE reference_type = 'order' AND reference_id = ord2;
  IF v_gross1 IS DISTINCT FROM 100 THEN
    RAISE EXCEPTION '822: platform-funded order must book commission on 100, booked %', COALESCE(v_gross1::text, 'nothing');
  END IF;
  IF v_gross2 IS DISTINCT FROM 90 THEN
    RAISE EXCEPTION '822: merchant-funded order must book commission on 90, booked %', COALESCE(v_gross2::text, 'nothing');
  END IF;

  SELECT count(*) INTO n FROM public.platform_subsidies
   WHERE order_id = ord1 AND kind = 'coupon_subsidy' AND amount = 10 AND status = 'recorded'
     AND reimburses = 'customer' AND merchant_payable = 0 AND driver_payable = 0
     AND remittance_reduction = 0;
  IF n <> 1 THEN RAISE EXCEPTION '822: platform-funded coupon must book one subsidy row of 10 with nothing owed, found %', n; END IF;
  SELECT count(*) INTO n FROM public.platform_subsidies WHERE order_id = ord2;
  IF n <> 0 THEN RAISE EXCEPTION '822: a merchant-funded coupon must book no subsidy row, found %', n; END IF;

  PERFORM public._platform_coupon_cost(ord1);
  SELECT count(*) INTO n FROM public.platform_subsidies WHERE order_id = ord1 AND kind = 'coupon_subsidy';
  IF n <> 1 THEN RAISE EXCEPTION '822: booking twice must leave one row, found %', n; END IF;

  SELECT count(*) INTO n FROM public.platform_subsidies WHERE order_id = ord1 AND status = 'open';
  IF n <> 0 THEN RAISE EXCEPTION '822: a coupon subsidy must never sit open, found %', n; END IF;
  SELECT count(*) INTO n FROM public.driver_obligations WHERE order_id = ord1;
  IF n <> 0 THEN RAISE EXCEPTION '822: a platform-funded coupon must create no driver obligation, found %', n; END IF;

  caught := false;
  BEGIN
    UPDATE public.coupons SET funded_by = 'nobody' WHERE id = c_plat;
  EXCEPTION WHEN check_violation THEN
    caught := true;
  END;
  IF NOT caught THEN RAISE EXCEPTION '822: an unknown funder must be refused'; END IF;

  -- the reclassification path: audited, and it changes the money going forward without
  -- rewriting what was already booked
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.owner_set_coupon_funder(c_merch, 'platform', '822 test: was a platform campaign');
  PERFORM set_config('role', 'none', true);
  IF (SELECT funded_by FROM public.coupons WHERE id = c_merch) <> 'platform' THEN
    RAISE EXCEPTION '822: the funder change did not land';
  END IF;
  SELECT count(*) INTO n FROM public.activity_logs
   WHERE action = 'COUPON_FUNDER_CHANGED' AND resource_id = c_merch::text;
  IF n <> 1 THEN RAISE EXCEPTION '822: the funder change must be audited once, found %', n; END IF;
  IF public._merchant_commission_base(ord2) <> 100 THEN
    RAISE EXCEPTION '822: after reclassification the basis must be the full subtotal, got %', public._merchant_commission_base(ord2);
  END IF;
  SELECT gross_amount INTO v_gross2 FROM public.platform_commissions
   WHERE reference_type = 'order' AND reference_id = ord2;
  IF v_gross2 IS DISTINCT FROM 90 THEN
    RAISE EXCEPTION '822: a reclassification must not rewrite an already booked commission, found %', COALESCE(v_gross2::text, 'nothing');
  END IF;

  RAISE NOTICE '822: funder basis, subsidy row, idempotence, no-chase and reclassification all hold';
END $$;
ROLLBACK;
