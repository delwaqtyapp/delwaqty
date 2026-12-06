-- 708: commission and settlement wait for the captain to collect the cash.
-- Run after 708. Fixtures rolled back.
-- Verifies:
--   A. a cash order turned 'delivered' writes NO money rows (no
--      driver_earnings, no platform_commissions, no driver_obligations,
--      no 'تسوية كاش مستحقة' push) — the debt does not exist yet;
--   B. stamping orders.cash_collected_at replays the settlement once:
--      one earnings row (20.00 — GROSS, after 749; the captain's 7% is a
--      prepaid-wallet debit at the QR scan, not a netting of his earnings),
--      both commission rows (driver 1.40, merchant 3.00), goods obligation
--      100.00, the settlement push, the 1.40 wallet debit at the scan —
--      and, after 749 (§4e/§4b, Q-5): NO 'commission' obligation row
--      and NO merchant ledger credit for the cash goods (the captain's
--      commission is the 7% wallet deduction at the QR scan; the
--      merchant receives the cash directly from the captain);
--   C. a non-cash order still settles at delivery, immediately, with no
--      cash obligations, and its earnings are NET (18.60): a card order has
--      no goods obligation, so no token and no scan can exist, and the 7%
--      cannot come out of the wallet (749, third round);
--   D. a pure cash ride writes nothing when _record_delivery_earnings runs
--      before collection, and settles once when rides.cash_collected_at
--      is stamped (earnings 46.50, ride commission 3.50) — and, after
--      749 (P-RIDE v_r5): NO 'commission' obligation row (3.50 gone);
--   E. a second stamp / second record call double-posts nothing;
--   F. a cash order fully covered by platform credit has no goods obligation,
--      so no token and no scan either: it settles NET (18.60) and the wallet
--      is never touched. This is the case the gross rule would have charged
--      nobody for.
-- Without 708, A fails (the rows exist at delivery) and D fails (the ride
-- settles at completion); with 708, the non-cash path in C is unchanged.

BEGIN;

DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  oc uuid := gen_random_uuid(); on_c uuid := gen_random_uuid(); r1 uuid := gen_random_uuid();
  oc2 uuid := gen_random_uuid();
  st text; n integer; v_amt numeric; v_cnt integer;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010003'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude) VALUES (m1, mo, 'Cash Settlement Fixture', 15, 20, 'active', true,30.0444,31.2357);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Cash Settlement Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  -- own rules, whatever the database already holds (rolled back with the rest)
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true), ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (oc, c, m1, 'Cash Settlement Fixture', dr, 'delivering', 'pending', 'cash', 100, 20, 120);

  -- ─── A. cash order delivered: the order is delivered, the money is not ──
  UPDATE public.orders SET status = 'delivered' WHERE id = oc;
  SELECT status INTO st FROM public.orders WHERE id = oc;
  ASSERT st = 'delivered', '708: cash order did not reach delivered: '||st;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = oc;
  ASSERT n = 0, '708: cash order wrote earnings at delivery: '||n;
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = oc;
  ASSERT n = 0, '708: cash order wrote commission rows at delivery: '||n;
  SELECT count(*) INTO n FROM public.driver_obligations WHERE order_id = oc;
  ASSERT n = 0, '708: cash order wrote obligations at delivery: '||n;
  SELECT count(*) INTO n FROM public.notifications n2
   WHERE n2.user_id = du AND n2.type = 'settlement' AND n2.data->>'order_id' = oc::text;
  ASSERT n = 0, '708: cash order pushed a settlement notice at delivery: '||n;

  -- ─── B. the captain collects: the settlement lands once ─────────────────
  UPDATE public.orders SET cash_collected_at = now() WHERE id = oc;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = oc;
  ASSERT n = 1, '708: expected one earnings row after collection, got '||n;
  SELECT amount INTO v_amt FROM public.driver_earnings WHERE order_id = oc;
  -- 749 (owner decision 2026-12-05, round 3): the captain is charged his 7%
  -- ONCE, in the prepaid commission wallet at the QR scan; his earnings row
  -- stays GROSS. The netting that used to live here (18.60) charged him in two
  -- places at once once the wallet debit existed, so the row is 20.00 now.
  ASSERT v_amt = 20.00, '708: earnings after collection should be 20.00 (gross; the 7% is a wallet debit, not a netting), got '||coalesce(v_amt::text,'null');
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = oc;
  ASSERT n = 2, '708: expected two commission rows after collection, got '||n;
  SELECT commission_amount INTO v_amt FROM public.platform_commissions WHERE reference_id = oc AND reference_type = 'order_driver';
  ASSERT v_amt = 1.40, '708: driver commission should be 1.40, got '||coalesce(v_amt::text,'null');
  SELECT commission_amount INTO v_amt FROM public.platform_commissions WHERE reference_id = oc AND reference_type = 'order';
  ASSERT v_amt = 3.00, '708: merchant commission should be 3.00, got '||coalesce(v_amt::text,'null');
  SELECT amount INTO v_amt FROM public.driver_obligations WHERE order_id = oc AND kind = 'goods';
  ASSERT v_amt = 100.00, '708: goods obligation should be 100.00, got '||coalesce(v_amt::text,'null');
  -- 749 (§4e, Q-5): the 'commission' obligation row is NO LONGER created.
  -- The captain no longer owes the platform a fare commission as a debt;
  -- his commission is the 7% wallet deduction at the QR scan.
  SELECT count(*) INTO n FROM public.driver_obligations WHERE order_id = oc AND kind = 'commission';
  ASSERT n = 0, '708: commission obligation must not exist after 749, got '||n;
  SELECT count(*) INTO n FROM public.notifications n2
   WHERE n2.user_id = du AND n2.type = 'settlement' AND n2.data->>'order_id' = oc::text;
  ASSERT n = 1, '708: expected one settlement push after collection, got '||n;
  -- 749 (§4b, P-ORD v_r4): the model-A merchant_ledger credit for cash
  -- goods STOPS — the merchant receives the cash directly from the captain.
  SELECT count(*) INTO n FROM public.merchant_ledger WHERE order_id = oc AND entry_type = 'credit';
  ASSERT n = 0, '708: merchant ledger credit must not exist for cash goods after 749, got '||n;
  -- 749 (owner decision 2026-12-05, round 3): the 1.40 has to land in the
  -- prepaid wallet when the remittance QR is scanned. Nothing above charged it:
  -- stamping cash_collected_at only writes the earnings record. If this is not
  -- pinned here, a change that drops the scan debit would leave the captain
  -- never charged at all and every assertion above would still pass.
  -- _749_post_remittance_commissions is what the scan calls for the commission
  -- legs; calling it directly pins the debit without a merchant token, and its
  -- per-(order, kind) idempotency is asserted right after.
  PERFORM public._749_post_remittance_commissions(dr, m1, oc, 100);
  SELECT amount INTO v_amt FROM public.driver_commission_ledger WHERE order_id = oc AND kind = 'commission';
  ASSERT v_amt = -1.40, '708: the captain commission must land in the prepaid wallet at the scan (7% of the 20.00 delivery fee), got '||coalesce(v_amt::text,'null');
  SELECT balance INTO v_amt FROM public.driver_commission_accounts WHERE driver_id = dr;
  ASSERT v_amt = -1.40, '708: wallet balance after the scan debit should be -1.40, got '||coalesce(v_amt::text,'null');
  PERFORM public._749_post_remittance_commissions(dr, m1, oc, 100);
  SELECT count(*) INTO n FROM public.driver_commission_ledger WHERE order_id = oc AND kind = 'commission';
  ASSERT n = 1, '708: a second scan must not charge the captain twice, got '||n;

  -- ─── C. non-cash order: still settles at delivery, no cash debt ────────
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (on_c, c, m1, 'Cash Settlement Fixture', dr, 'delivering', 'pending', 'card', 100, 20, 120);
  UPDATE public.orders SET status = 'delivered' WHERE id = on_c;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = on_c;
  ASSERT n = 1, '708: non-cash order did not settle at delivery: '||n;
  -- 749 (third round): a card order has no goods obligation, so no merchant
  -- token and no scan can exist. The 7% has to come out of the earnings row,
  -- exactly as it does on master, or the platform pays the captain 100% of the
  -- delivery fee on every card order and nothing ever collects it.
  SELECT amount INTO v_amt FROM public.driver_earnings WHERE order_id = on_c;
  ASSERT v_amt = 18.60, '708: card-order earnings should be 18.60 (net: no scan can carry the 7%), got '||coalesce(v_amt::text,'null');
  SELECT count(*) INTO n FROM public.driver_commission_ledger WHERE order_id = on_c;
  ASSERT n = 0, '708: a card order must not touch the commission wallet, got '||n;
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = on_c;
  ASSERT n = 2, '708: non-cash order wrote '||n||' commission rows, expected 2';
  SELECT count(*) INTO n FROM public.driver_obligations WHERE order_id = on_c;
  ASSERT n = 0, '708: non-cash order wrote cash obligations: '||n;

  -- ─── D. pure cash ride: nothing at completion, settles on the stamp ─────
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
    VALUES (r1,c,dr,'courier','motorcycle','inTrip','pending','cash',50,0,0,0.001,0.001);
  PERFORM public._record_delivery_earnings(r1);
  SELECT count(*) INTO n FROM public.driver_earnings WHERE ride_id = r1;
  ASSERT n = 0, '708: cash ride wrote earnings before collection: '||n;
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = r1;
  ASSERT n = 0, '708: cash ride wrote commission rows before collection: '||n;
  SELECT count(*) INTO n FROM public.driver_obligations WHERE ride_id = r1;
  ASSERT n = 0, '708: cash ride wrote obligations before collection: '||n;
  UPDATE public.rides SET cash_collected_at = now() WHERE id = r1;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE ride_id = r1;
  ASSERT n = 1, '708: expected one ride earnings row after collection, got '||n;
  SELECT amount INTO v_amt FROM public.driver_earnings WHERE ride_id = r1;
  ASSERT v_amt = 46.50, '708: ride earnings after collection should be 46.50, got '||coalesce(v_amt::text,'null');
  SELECT commission_amount INTO v_amt FROM public.platform_commissions WHERE reference_id = r1 AND reference_type = 'ride';
  ASSERT v_amt = 3.50, '708: ride commission should be 3.50, got '||coalesce(v_amt::text,'null');
  -- 749 (P-RIDE v_r5): the ride 'commission' obligation row is NO LONGER created.
  SELECT count(*) INTO n FROM public.driver_obligations WHERE ride_id = r1 AND kind = 'commission';
  ASSERT n = 0, '708: ride commission obligation must not exist after 749, got '||n;

  -- ─── E. second stamp / second record call double-posts nothing ──────────
  UPDATE public.orders SET cash_collected_at = now() WHERE id = oc;
  PERFORM public._record_order_settlement(oc);
  PERFORM public._record_delivery_earnings(r1);
  SELECT count(*) INTO v_cnt FROM public.driver_earnings WHERE order_id = oc;
  ASSERT v_cnt = 1, '708: order earnings duplicated on replay: '||v_cnt;
  SELECT count(*) INTO v_cnt FROM public.platform_commissions WHERE reference_id = oc;
  ASSERT v_cnt = 2, '708: order commissions duplicated on replay: '||v_cnt;
  SELECT count(*) INTO v_cnt FROM public.driver_earnings WHERE ride_id = r1;
  ASSERT v_cnt = 1, '708: ride earnings duplicated on replay: '||v_cnt;

  -- ─── F. fully-credited cash order: no obligation, so no scan ───────────
  -- 749 (third round): the gross rule assumed every cash order produces a
  -- remittance scan. It does not: the token needs open 'goods' obligations
  -- (749:1919) and the scan needs them too (749:1968). When platform credit
  -- covers all the goods, v_goods is 0, no obligation row is written, and the
  -- captain must be charged out of the earnings row instead - once.
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount, platform_credit_applied)
    VALUES (oc2, c, m1, 'Cash Settlement Fixture', dr, 'delivering', 'pending', 'cash', 100, 20, 20, 100);
  UPDATE public.orders SET status = 'delivered' WHERE id = oc2;
  UPDATE public.orders SET cash_collected_at = now() WHERE id = oc2;
  SELECT count(*) INTO n FROM public.driver_obligations WHERE order_id = oc2;
  ASSERT n = 0, '708: a fully-credited cash order must have no goods obligation, got '||n;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = oc2;
  ASSERT n = 1, '708: fully-credited cash order did not settle: '||n;
  SELECT amount INTO v_amt FROM public.driver_earnings WHERE order_id = oc2;
  ASSERT v_amt = 18.60, '708: fully-credited cash-order earnings should be 18.60 (net: no obligation means no scan to carry the 7%), got '||coalesce(v_amt::text,'null');
  SELECT count(*) INTO n FROM public.driver_commission_ledger WHERE order_id = oc2;
  ASSERT n = 0, '708: a fully-credited cash order must not be charged in the wallet as well, got '||n;
END $$;

ROLLBACK;
