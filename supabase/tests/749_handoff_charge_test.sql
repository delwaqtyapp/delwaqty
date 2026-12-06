-- 749: the captain commission is charged when the handover SETTLES, not when a
-- QR is scanned. The driver app has no scanner: the product path is the
-- captain's tap and the shop's tap, both confirm_handoff (533).
--
-- This test used to say that confirm_handoff settles nothing and then make the
-- settlement call by hand, because the 833 hook did not exist. It exists now,
-- as 894, so the handoff itself is what settles: the first stamp moves no
-- money, the second one settles and charges once, and the hand-written
-- settlement call below is a replay that must charge and say nothing.
-- Design note 2026-12-05 (not an owner decision): settlement charges the
-- commission, the QR is a convenience and not the charging event, and an empty merchant
-- wallet goes negative with a notice rather than blocking the settlement.
-- Fixtures rolled back.
BEGIN;

DO $$
DECLARE
  du uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  mo uuid := gen_random_uuid(); m1 uuid := gen_random_uuid();
  c  uuid := gen_random_uuid();
  o  uuid := gen_random_uuid(); ob uuid; n integer; v_amt numeric; v_bal numeric; v jsonb; v_status text;
BEGIN
  -- own rules, whatever the database already holds (rolled back with the rest)
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true), ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Handoff Fixture',
           '+2010009'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude)
    VALUES (m1, mo, 'Handoff Fixture Shop', 20, 20, 'active', true,30.0444,31.2357);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Handoff Fixture Captain','approved',true,true,true, ARRAY['parcel']::text[], 15, 20);

  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o, c, m1, 'Handoff Fixture Shop', dr, 'delivered', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount)
    VALUES (o, m1, dr, 100);
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (dr, o, m1, 'goods', 100, 'EGP', 'merchant', 'open', now() + interval '2 hours')
    RETURNING id INTO ob;

  -- the captain taps "سلّمت الكاش للمحل", then the shop taps "استلمت"
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.confirm_handoff(o);
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '749-handoff: the captain could not confirm the handover: %', v::text;
  END IF;
  -- 894: one side saying "I handed it over" is not a handover, so a half stamp
  -- settles nothing and charges nothing.
  SELECT count(*) INTO n FROM public.driver_commission_ledger WHERE order_id = o;
  IF n <> 0 THEN RAISE EXCEPTION '749-handoff: a half stamp must not charge anything, got % rows', n; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.confirm_handoff(o);
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '749-handoff: the shop could not confirm the handover: %', v::text;
  END IF;
  -- 894: both stamps are the handover, so the second one settles the goods
  -- obligation and charges the captain exactly once.
  SELECT count(*) INTO n FROM public.driver_commission_ledger WHERE order_id = o AND kind='commission';
  IF n <> 1 THEN RAISE EXCEPTION '749-handoff: both stamps must charge the captain once, got % rows', n; END IF;
  SELECT status INTO v_status FROM public.driver_obligations WHERE id = ob;
  IF v_status <> 'settled' THEN RAISE EXCEPTION '749-handoff: both stamps did not settle the obligation, status %', v_status; END IF;

  -- the settlement call this test used to make by hand is now a replay
  PERFORM public._749_settle_obligation(ob, 'handoff', 100, 100, 0, 0);
  SELECT count(*) INTO n FROM public.driver_commission_ledger WHERE order_id = o AND kind='commission';
  IF n <> 1 THEN RAISE EXCEPTION '749-handoff: the captain commission must post once at settlement, got %', n; END IF;
  SELECT amount INTO v_amt FROM public.driver_commission_ledger WHERE order_id = o AND kind='commission';
  IF v_amt <> -1.40 THEN
    RAISE EXCEPTION '749-handoff: the charge must be 7%% of the 20 delivery fee (-1.40), got %', v_amt;
  END IF;
  SELECT balance INTO v_bal FROM public.driver_commission_accounts WHERE driver_id = dr;
  IF v_bal <> -1.40 THEN RAISE EXCEPTION '749-handoff: captain wallet balance should be -1.40, got %', v_bal; END IF;
  -- the shop hears the exact amount, once
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = mo AND type = 'merchant_commission';
  IF n <> 1 THEN RAISE EXCEPTION '749-handoff: the merchant must be told the charge exactly once, got %', n; END IF;

  -- the merchant wallet was empty: it goes negative, it does not block
  SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id = m1;
  IF v_bal IS NULL OR v_bal > -3.00 THEN
    RAISE EXCEPTION '749-handoff: the merchant 3%% must post on an empty wallet and go negative, balance %', v_bal;
  END IF;

  -- a second settle charges nothing and says nothing
  PERFORM public._749_settle_obligation(ob, 'handoff', 100, 100, 0, 0);
  SELECT count(*) INTO n FROM public.driver_commission_ledger WHERE order_id = o AND kind='commission';
  IF n <> 1 THEN RAISE EXCEPTION '749-handoff: a replay charged the captain again (%)', n; END IF;
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = mo AND type = 'merchant_commission';
  IF n <> 1 THEN RAISE EXCEPTION '749-handoff: a replay notified the merchant again (%)', n; END IF;

  RAISE NOTICE '749 handoff ok: a half stamp charges nothing, both stamps settle and post the commission once, the merchant wallet may go negative, and a replay charges and says nothing';
END $$;

ROLLBACK;
