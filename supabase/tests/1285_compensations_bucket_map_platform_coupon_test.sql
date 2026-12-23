-- 1285: 851's wallet accounting with a kind map that knows the two platform-funded credits.
-- This test is 851's test plus the assertion 1285 adds: a platform_coupon row in
-- merchant_cash_ledger buckets as 'compensations', the same bucket as gift_cover, because
-- the funder decides the bucket and both are platform-funded credits to the shop.
-- Run after migration 1285. Synthetic fixtures; everything rolls back.
-- NOT covered here, because they run only while the migration applies: the reconcile
-- abort, the live-kinds-must-be-known abort and the pin-drift RAISEs. Those were exercised by hand against a stub schema.
BEGIN;
SELECT plan(43);

CREATE TEMP TABLE _t851 (
  m1_uid uuid, m2_uid uuid, c1_uid uuid, c2_uid uuid, c3_uid uuid, cust uuid,
  m1 uuid, m2 uuid, d1 uuid, d2 uuid, d3 uuid,
  o_cash uuid, o_card uuid, o_dcard uuid,
  ca uuid, cb uuid, cc uuid, cd uuid, ce uuid, cf uuid,
  ra uuid, rb uuid, rc uuid, rd uuid, re uuid, rf uuid, batch uuid);
GRANT SELECT ON _t851 TO anon, authenticated;

SELECT lives_ok($t$
DO $f$
DECLARE
  m1u uuid := gen_random_uuid(); m2u uuid := gen_random_uuid();
  c1u uuid := gen_random_uuid(); c2u uuid := gen_random_uuid(); c3u uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid(); d2 uuid := gen_random_uuid(); d3 uuid := gen_random_uuid();
  oc uuid := gen_random_uuid(); od uuid := gen_random_uuid(); odd uuid := gen_random_uuid();
  ca uuid := gen_random_uuid(); cb uuid := gen_random_uuid(); cc uuid := gen_random_uuid();
  cd uuid := gen_random_uuid(); ce uuid := gen_random_uuid(); cf uuid := gen_random_uuid();
  ra uuid := gen_random_uuid(); rb uuid := gen_random_uuid(); rc uuid := gen_random_uuid();
  rd uuid := gen_random_uuid(); re uuid := gen_random_uuid(); rf uuid := gen_random_uuid();
  bt uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (m1u, m1u::text||'@example.invalid', 'Shop One', 'merchant'),
    (m2u, m2u::text||'@example.invalid', 'Shop Two', 'merchant'),
    (c1u, c1u::text||'@example.invalid', 'Captain One', 'driver'),
    (c2u, c2u::text||'@example.invalid', 'Captain Two', 'driver'),
    (c3u, c3u::text||'@example.invalid', 'Captain Three', 'driver'),
    (cu,  cu::text||'@example.invalid',  'Customer', 'customer')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open) VALUES
    (m1, m1u, 'Wallet Shop One', 15, 20, 'active', true),
    (m2, m2u, 'Wallet Shop Two', 15, 20, 'active', true);
  INSERT INTO public.drivers(id, user_id, full_name) VALUES
    (d1, c1u, 'Wallet Captain One'), (d2, c2u, 'Wallet Captain Two'), (d3, c3u, 'Wallet Captain Three');
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_method, subtotal, delivery_fee, total_amount, payment_status) VALUES
    (oc,  cu, m1, d1, 'delivered', 'cash', 200, 15, 215, 'paid'),
    (od,  cu, m1, d1, 'delivered', 'card', 100, 15, 115, 'paid'),
    (odd, cu, m2, d2, 'delivered', 'card', 100, 15, 115, 'paid');
  -- Captain One: a cash trip at 21:59:59Z and a card trip at 22:00:00Z on 2026-12-05
  -- (Cairo is UTC+2: the first is Dec 5 23:59:59, the second is Dec 6 00:00:00),
  -- and a compensation at 22:00:01Z.
  INSERT INTO public.driver_earnings(driver_id, order_id, type, amount, created_at) VALUES
    (d1, oc, 'trip', 15,    '2026-12-05 21:59:59+00'),
    (d1, od, 'trip', 13.95, '2026-12-05 22:00:00+00');
  INSERT INTO public.driver_earnings(driver_id, type, amount, created_at)
    VALUES (d1, 'cancellation_compensation', 15, '2026-12-05 22:00:01+00');
  INSERT INTO public.driver_commission_accounts(driver_id, balance) VALUES (d1, -1.05)
    ON CONFLICT (driver_id) DO UPDATE SET balance = -1.05;
  INSERT INTO public.driver_commission_ledger(driver_id, kind, order_id, amount, balance_after, created_at)
    VALUES (d1, 'commission', oc, -1.05, -1.05, '2026-12-05 21:59:59+00');
  -- Shop One: earnings 170, a 30 compensation, a 6 commission. Shop Two: nothing.
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount) VALUES (m1, 'credit', 170);
  INSERT INTO public.merchant_cash_balances(merchant_id, balance) VALUES (m1, 30)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 30;
  INSERT INTO public.merchant_cash_ledger(merchant_id, kind, order_id, amount, balance_after)
    VALUES (m1, 'customer_refusal', od, 30, 30);
  INSERT INTO public.merchant_commission_accounts(merchant_id, balance) VALUES (m1, -6)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = -6;
  INSERT INTO public.merchant_commission_ledger(merchant_id, kind, order_id, amount, balance_after)
    VALUES (m1, 'commission', od, -6, -6);
  -- shop-cancel fixtures: cancellable orders with a ride each
  INSERT INTO public.delivery_batches(id, merchant_id, driver_id) VALUES (bt, m1, d3);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_method, subtotal, delivery_fee, total_amount, payment_status, batch_id) VALUES
    (ca, cu, m1, d1, 'confirmed', 'cash', 50, 15, 65, 'pending', NULL),
    (cb, cu, m1, NULL, 'confirmed', 'cash', 50, 15, 65, 'pending', NULL),
    (cc, cu, m1, d1, 'confirmed', 'cash', 50, 15, 65, 'pending', NULL),
    (cd, cu, m1, NULL, 'confirmed', 'cash', 50, 20, 70, 'pending', bt),
    (ce, cu, m1, d1, 'confirmed', 'cash', 50, 0,  50, 'pending', NULL),
    (cf, cu, m1, d1, 'delivering', 'cash', 50, 15, 65, 'pending', NULL);
  INSERT INTO public.rides(id, driver_id, order_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude, started_at) VALUES
    (ra, d1,   ca, 'matched', 30.0, 31.0, 30.1, 31.1, NULL),
    (rb, NULL, cb, 'searching', 30.0, 31.0, 30.1, 31.1, NULL),
    (rc, d1,   cc, 'arrived', 30.0, 31.0, 30.1, 31.1, now()),
    (rd, NULL, cd, 'searching', 30.0, 31.0, 30.1, 31.1, NULL),
    (re, d1,   ce, 'matched', 30.0, 31.0, 30.1, 31.1, NULL),
    (rf, d1,   cf, 'inTrip', 30.0, 31.0, 30.1, 31.1, now());
  INSERT INTO _t851 VALUES (m1u, m2u, c1u, c2u, c3u, cu, m1, m2, d1, d2, d3, oc, od, odd,
                            ca, cb, cc, cd, ce, cf, ra, rb, rc, rd, re, rf, bt);
END
$f$;
$t$, 'fixture: two shops, three captains, ledger rows on both sides of Cairo midnight, six cancellable orders');

-- ---------- structure ----------
SELECT is((SELECT count(*)::int FROM pg_attribute
            WHERE attname = 'bucket' AND attgenerated = 's' AND NOT attisdropped
              AND attrelid IN ('public.merchant_ledger'::regclass, 'public.merchant_cash_ledger'::regclass,
                               'public.merchant_commission_ledger'::regclass, 'public.driver_earnings'::regclass,
                               'public.driver_commission_ledger'::regclass)),
  5, 'all five ledgers carry a GENERATED bucket column');
SELECT is((SELECT count(*)::int FROM pg_constraint
            WHERE contype = 'c' AND conname LIKE '%\_bucket\_known' ), 5, 'each ledger refuses an unbucketed row');
-- 1285's provenance: every bucket column says which file created it, because the rollback
-- drops only the ones that say 1285. On a chain holding 851 all five say pre-existing.
SELECT is((SELECT count(*)::int FROM pg_attribute a
            WHERE a.attname = 'bucket' AND NOT a.attisdropped
              AND a.attrelid IN ('public.merchant_ledger'::regclass, 'public.merchant_cash_ledger'::regclass,
                                 'public.merchant_commission_ledger'::regclass, 'public.driver_earnings'::regclass,
                                 'public.driver_commission_ledger'::regclass)
              AND col_description(a.attrelid, a.attnum) IN ('1285: created here','1285: pre-existing, created by 851')),
  5, 'every bucket column carries its provenance, so the rollback knows what it may drop');
SELECT is((SELECT bucket FROM public.driver_earnings WHERE driver_id = (SELECT d1 FROM _t851) AND type = 'cancellation_compensation'),
  'compensations', 'a compensation row is bucketed compensations');
SELECT is((SELECT bucket FROM public.driver_earnings WHERE order_id = (SELECT o_cash FROM _t851) AND type = 'trip'),
  'earnings', 'a trip row is bucketed earnings');
SELECT is((SELECT sum(amount) FROM public.driver_earnings WHERE driver_id = (SELECT d1 FROM _t851)),
  (SELECT sum(amount) FROM public.driver_earnings WHERE driver_id = (SELECT d1 FROM _t851) AND bucket IN ('earnings','compensations')),
  'buckets partition the captain rows: every row is in a known bucket, the sum is unchanged');
SELECT throws_ok($t$ INSERT INTO public.driver_earnings(driver_id, type, amount)
                     VALUES ((SELECT d1 FROM _t851), 'not_a_known_type', 1) $t$,
  '23514', NULL, 'a new driver_earnings type with no bucket is refused loudly');
SELECT lives_ok($t$ INSERT INTO public.merchant_cash_ledger(merchant_id, kind, order_id, amount, balance_after)
                    VALUES ((SELECT m2 FROM _t851), 'gift_cover', (SELECT o_dcard FROM _t851), 12, 12) $t$,
  'gift_cover is an accepted merchant_cash_ledger kind');
SELECT is((SELECT bucket FROM public.merchant_cash_ledger WHERE kind = 'gift_cover' AND merchant_id = (SELECT m2 FROM _t851)),
  'compensations', 'gift_cover is bucketed compensations');

-- 749's merchant payout path must still work with 851's constraints in place
SELECT lives_ok($t$ INSERT INTO public.merchant_cash_ledger(merchant_id, kind, order_id, amount, balance_after)
                    VALUES ((SELECT m1 FROM _t851), 'payout', NULL, -5, 25) $t$,
  'a kind=payout row (749 merchant_request_cash_payout) inserts with the bucket column in place');
SELECT is((SELECT bucket FROM public.merchant_cash_ledger WHERE kind = 'payout' AND merchant_id = (SELECT m1 FROM _t851)),
  'compensations', 'a payout row is bucketed (the cash ledger has one bucket)');
SELECT ok((SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'merchant_cash_ledger_kind_check') LIKE '%''payout''%',
  'the kind CHECK still allows payout');
SELECT ok((SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'merchant_cash_ledger_kind_check') LIKE '%''gift_cover''%',
  'the kind CHECK allows gift_cover as well as every kind it allowed before');

-- ---------- client denial ----------
SELECT set_config('role', 'authenticated', true);
SELECT throws_ok($t$ SELECT * FROM public.account_wallet_balances $t$, '42501', NULL, 'a client cannot read the balances view');
SELECT throws_ok($t$ SELECT * FROM public.account_day_totals $t$, '42501', NULL, 'a client cannot read the day-totals view');
SELECT throws_ok($t$ SELECT public._wallet_resolve_account('merchant', NULL) $t$, '42501', NULL, 'a client cannot call the resolver');
SELECT throws_ok($t$ SELECT public._pay_shop_cancel_compensation(gen_random_uuid()) $t$, '42501', NULL, 'a client cannot call the compensation helper');
SELECT set_config('role', 'postgres', true);

-- ---------- captain ----------
SELECT set_config('request.jwt.claim.sub', (SELECT c1_uid FROM _t851)::text, true);
SELECT set_config('role', 'authenticated', true);
CREATE TEMP TABLE _cap AS SELECT public.my_wallet_summary('captain') AS j,
  public.my_day_movement('captain', NULL, date '2026-12-05') AS d5,
  public.my_day_movement('captain', NULL, date '2026-12-06') AS d6;
GRANT SELECT ON _cap TO authenticated;
SELECT set_config('role', 'postgres', true);
SELECT is((SELECT (j->>'compensations')::numeric FROM _cap), 15.00, 'captain: the compensation shows in compensations');
SELECT is((SELECT (j->>'dues')::numeric FROM _cap), 1.05, 'captain: dues is the commission owed');
-- Captain rows: trip 15 (cash order, in the captain's hand, excluded from the withdrawable
-- balance) + trip 13.95 (card) + compensation 15. Withdrawable = 13.95 + 15 = 28.95.
-- Dues 1.05. So owed_to_you = 28.95 and available = 28.95 - 1.05 = 27.90.
SELECT is((SELECT (j->>'owed_to_you')::numeric FROM _cap), public._driver_withdrawable_balance((SELECT d1 FROM _t851)),
  'captain: owed_to_you is _driver_withdrawable_balance exactly, not a second computation');
SELECT is((SELECT (j->>'available')::numeric FROM _cap),
  GREATEST(public._driver_withdrawable_balance((SELECT d1 FROM _t851)) - 1.05, 0),
  'captain: available is the withdrawable balance minus dues (28.95 - 1.05 = 27.90)');
SELECT is((SELECT (d5->>'earned')::numeric FROM _cap), 15.00,
  'Cairo day: the 21:59:59Z row belongs to Dec 5');
SELECT is((SELECT (d6->>'earned')::numeric FROM _cap), 13.95,
  'Cairo day: the 22:00:00Z row belongs to Dec 6, not Dec 5');

-- ---------- merchant ----------
SELECT set_config('request.jwt.claim.sub', (SELECT m1_uid FROM _t851)::text, true);
SELECT set_config('role', 'authenticated', true);
CREATE TEMP TABLE _mer AS SELECT public.my_wallet_summary('merchant') AS j,
  public.my_wallet_summary('merchant', (SELECT m2 FROM _t851)) AS other;
GRANT SELECT ON _mer TO authenticated;
SELECT set_config('role', 'postgres', true);
SELECT is((SELECT j->>'code' FROM _mer), 'OK', 'merchant: own summary answers OK');
SELECT is((SELECT (j->>'earnings')::numeric FROM _mer), 170.00, 'merchant: earnings 170');
-- Cash ledger rows of Shop One: customer_refusal +30, then the payout test above wrote
-- payout -5 (cash paid out). Compensations = 30 - 5 = 25, and must equal the ledger sum.
SELECT is((SELECT (j->>'compensations')::numeric FROM _mer),
  (SELECT sum(amount) FROM public.merchant_cash_ledger WHERE merchant_id = (SELECT m1 FROM _t851)),
  'merchant: compensations equal the cash-ledger sum row by row');
SELECT is((SELECT (j->>'payouts')::numeric FROM _mer), 5.00,
  'merchant: the 5.00 payout is shown on its own line, from the same ledger rows');
SELECT is((SELECT (j->>'compensations')::numeric FROM _mer), 25.00, 'merchant: compensations 30 refusal - 5 payout = 25');
SELECT is((SELECT other->>'code' FROM _mer), 'NOT_ALLOWED', 'merchant: another shop''s id is refused');
SELECT ok((SELECT j->>'available' FROM _mer) IS NULL OR (SELECT (j->>'available')::numeric >= 0 FROM _mer),
  'merchant: available is never negative');

-- ---------- shop-cancel compensation (the real core, the real finalizer) ----------
SELECT lives_ok($t$ SELECT public._cashier_cancel_delivery_core((SELECT ca FROM _t851), 'test') $t$, 'shop cancels the accepted delivery');
SELECT is((SELECT count(*)::int FROM public.driver_earnings
            WHERE order_id = (SELECT ca FROM _t851) AND type = 'cancellation_compensation'
              AND amount = 15 AND driver_id = (SELECT d1 FROM _t851)),
  1, 'the ride captain is paid the FULL fee once, though the finalizer already cleared orders.driver_id');
SELECT is((SELECT public._pay_shop_cancel_compensation((SELECT ca FROM _t851))), 0::numeric, 'a replay pays nothing and does not double-post');
SELECT is((SELECT count(*)::int FROM public.driver_earnings WHERE order_id = (SELECT cd FROM _t851)), 0, 'batch case not yet cancelled: no row');
SELECT lives_ok($t$ SELECT public._cashier_cancel_delivery_core((SELECT cd FROM _t851), 'test') $t$, 'shop cancels a batch order');
SELECT is((SELECT driver_id FROM public.driver_earnings WHERE order_id = (SELECT cd FROM _t851) AND type = 'cancellation_compensation'),
  (SELECT d3 FROM _t851), 'batch order: the batch captain is paid when the ride has no driver');

SELECT lives_ok($t$ SELECT public._cashier_cancel_delivery_core((SELECT cb FROM _t851), 'test'),
                       public._cashier_cancel_delivery_core((SELECT cc FROM _t851), 'test'),
                       public._cashier_cancel_delivery_core((SELECT ce FROM _t851), 'test') $t$,
  'shop cancels the no-captain, trip-started and zero-fee orders');
SELECT is((SELECT count(*)::int FROM public.driver_earnings WHERE order_id = (SELECT cb FROM _t851)), 0,
  'no captain had accepted: nothing is paid');
SELECT is((SELECT count(*)::int FROM public.driver_earnings WHERE order_id = (SELECT cc FROM _t851)), 0,
  'the trip had already started: nothing is paid');
SELECT is((SELECT count(*)::int FROM public.driver_earnings WHERE order_id = (SELECT ce FROM _t851)), 0,
  'a zero delivery fee pays nothing');

-- 1285: the two platform-funded credits share a bucket, and the bucket follows the funder
INSERT INTO public.merchant_cash_ledger (merchant_id, kind, amount, balance_after, reason)
  VALUES ((SELECT m1 FROM _t851), 'platform_coupon', 9.00, 9.00, '1285 test: platform-funded coupon credit');
INSERT INTO public.merchant_cash_ledger (merchant_id, kind, amount, balance_after, reason)
  VALUES ((SELECT m1 FROM _t851), 'gift_cover', 5.00, 5.00, '1285 test: gift cover credit');
SELECT is(
  (SELECT bucket FROM public.merchant_cash_ledger WHERE reason = '1285 test: platform-funded coupon credit'),
  'compensations', '1285: a platform_coupon row buckets as compensations');
SELECT is(
  (SELECT count(DISTINCT bucket) FROM public.merchant_cash_ledger
    WHERE reason IN ('1285 test: platform-funded coupon credit','1285 test: gift cover credit')),
  1::bigint, '1285: platform_coupon and gift_cover sit in the same bucket');

SELECT * FROM finish();
ROLLBACK;
