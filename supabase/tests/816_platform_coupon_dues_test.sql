-- Run after migrations 749, 800 and 816. Everything is rolled back.
--
-- What this proves, in the order the money moves:
--   1. a platform-funded coupon that discounts the goods to zero writes a due
--      row at completion, and no driver obligation (the captain collected nothing);
--   2. the sweep pays it: gross credit into the shop's goods ledger, the shop's
--      commission rate on the coupon debited from its wallet, the due stamped;
--   3. the captain's side is untouched on that path: no commission ledger row,
--      and order_direct_payments.state is exactly what it was before the call;
--   4. a merchant-funded coupon discounted to zero writes NO due row and does
--      not open the zero path (the funder split is real, not a comment);
--   5. a zero-amount obligation with no coupon still behaves exactly as it did
--      before 816: skipped, nothing written;
--   6. no platform_commissions row with gross 0 is ever created.
BEGIN;

SELECT plan(20);

CREATE TEMP TABLE _816_fx (k text PRIMARY KEY, v uuid);

DO $setup$
DECLARE
  ow uuid := '81600000-0000-4000-8000-00000000000f';
  mu uuid := '81600000-0000-4000-8000-00000000000a';
  du uuid := '81600000-0000-4000-8000-00000000000b';
  cu uuid := '81600000-0000-4000-8000-00000000000c';
  rg uuid := '81600000-0000-4000-8000-000000000001';
  m1 uuid := '81600000-0000-4000-8000-0000000000d1';
  d1 uuid := '81600000-0000-4000-8000-0000000000e1';
  v1 uuid := '81600000-0000-4000-8000-0000000000f1';
  cp uuid := '81600000-0000-4000-8000-0000000000c1';
  cm uuid := '81600000-0000-4000-8000-0000000000c2';
  o1 uuid := '81600000-0000-4000-8000-000000000101';
  o2 uuid := '81600000-0000-4000-8000-000000000102';
  o3 uuid := '81600000-0000-4000-8000-000000000103';
  o4 uuid := '81600000-0000-4000-8000-000000000104';
  m2 uuid := '81600000-0000-4000-8000-0000000000d2';
BEGIN
  IF to_regclass('public.platform_coupon_dues') IS NULL THEN
    RAISE EXCEPTION '816: platform_coupon_dues missing — apply migration 816 first';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'coupons'
                    AND column_name = 'funded_by') THEN
    RAISE EXCEPTION '816: coupons.funded_by missing — apply migration 800 first';
  END IF;

  INSERT INTO public.regions(id, code, type, name_ar, name_en)
  VALUES (rg, '816', 'governorate', '816', '816 Region');

  INSERT INTO auth.users(id, email)
  SELECT z, z::text || '@816.invalid' FROM unnest(ARRAY[ow, mu, du, cu]) z;
  INSERT INTO public.users(id, email, full_name, role)
  SELECT z, z::text || '@816.invalid', '816 fixture', 'customer'
    FROM unnest(ARRAY[ow, mu, du, cu]) z ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  UPDATE public.users SET region_id = rg WHERE id IN (mu, du);

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open,
                               latitude, longitude, delivery_fee)
  VALUES (m1, mu, '816 store', 'active', true, 0, 0, 15);

  INSERT INTO public.drivers(id, user_id, full_name, is_active, is_verified, verification_status)
  VALUES (d1, du, '816 captain', true, true, 'verified');
  INSERT INTO public.vehicles(id, driver_id, category, plate_number, is_active)
  VALUES (v1, d1, 'motorcycle', '816-1', true);
  UPDATE public.drivers SET status = 'online', location_updated_at = now(),
         current_latitude = 0, current_longitude = 0, accepts_deliveries = true,
         active_vehicle_id = v1
   WHERE id = d1;

  -- A deterministic rate for this shop, so the expected commission is a number
  -- in the test rather than whatever the platform seed happens to be.
  INSERT INTO public.commission_rates(scope, entity_type, entity_id, rate_pct, set_by, reason)
  SELECT 'individual', 'merchant', m1, 10, ow, '816 fixture'
   WHERE NOT EXISTS (SELECT 1 FROM public.commission_rates
                      WHERE scope = 'individual' AND entity_type = 'merchant' AND entity_id = m1);

  -- cp: the platform pays for it (merchant_id IS NULL is what funded_by =
  -- 'platform' means, enforced by coupons_funded_by_matches_merchant).
  -- cm: the shop pays for it.
  INSERT INTO public.coupons(id, code, discount_type, discount_value, merchant_id, is_active, funded_by)
  VALUES (cp, '816-PLATFORM', 'fixed', 100, NULL, true, 'platform'),
         (cm, '816-MERCHANT', 'fixed', 100, m1,   true, 'merchant');

  -- o1: platform coupon covers the whole subtotal, so the captain collects
  -- nothing and there is no goods obligation.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, discount, delivery_fee, total_amount, coupon_id)
  VALUES (o1, cu, m1, d1, 'delivered', 'pending', 'cash', 100, 100, 15, 15, cp);
  UPDATE public.orders SET cash_collected_at = now() - interval '10 minutes' WHERE id = o1;

  -- o3: the same shape, but the SHOP funded the coupon. No due row may appear.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, discount, delivery_fee, total_amount, coupon_id)
  VALUES (o3, cu, m1, d1, 'delivered', 'pending', 'cash', 100, 100, 15, 15, cm);
  UPDATE public.orders SET cash_collected_at = now() - interval '10 minutes' WHERE id = o3;

  -- o2: a zero-amount obligation with no coupon at all. The schema allows it
  -- (driver_obligations_amount_check is >= 0), which is why the guard has to
  -- hold inside the function rather than at the call site.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
  VALUES (o2, cu, m1, d1, 'delivered', 'pending', 'cash', 50, 15, 65);
  UPDATE public.orders SET cash_collected_at = now() - interval '10 minutes' WHERE id = o2;
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (d1, o2, m1, 'goods', 0, 'merchant', now() + interval '3 hours');

  -- m2 has no individual commission rate, so its merchant rate resolves from the
  -- platform row — which the last assertion deletes, to prove the new failure
  -- mode is a loud exception rather than a silent zero.
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open,
                               latitude, longitude, delivery_fee)
  VALUES (m2, mu, '816 store 2', 'active', true, 0, 0, 15);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, discount, delivery_fee, total_amount, coupon_id)
  VALUES (o4, cu, m2, d1, 'delivered', 'pending', 'cash', 100, 100, 15, 15, cp);

  -- A direct-payments row on o1, so the captain-legs wrap has something it would
  -- flip if it ran.
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
  VALUES (o1, m1, 'instapay', '816 fixture', 'awaiting_payment');

  -- The completion path, run for both coupon orders. This is what writes the due row.
  PERFORM public._record_order_settlement(o1);
  PERFORM public._record_order_settlement(o3);

  INSERT INTO _816_fx(k, v) VALUES ('m1', m1), ('d1', d1), ('o1', o1), ('o2', o2), ('o3', o3),
                                 ('m2', m2), ('o4', o4);
END
$setup$;

-- ── 1. the due row exists, at completion, before any money moves ──────────
SELECT is((SELECT count(*)::int FROM public.platform_coupon_dues d
            WHERE d.order_id = (SELECT v FROM _816_fx WHERE k = 'o1')),
          1, '816: a platform coupon discounted to zero writes a due row at completion');

SELECT is((SELECT d.gross_amount FROM public.platform_coupon_dues d
            WHERE d.order_id = (SELECT v FROM _816_fx WHERE k = 'o1')),
          100.00::numeric, '816: the due row carries the coupon gross, not the cash collected');

SELECT ok((SELECT d.settled_at IS NULL FROM public.platform_coupon_dues d
            WHERE d.order_id = (SELECT v FROM _816_fx WHERE k = 'o1')),
          '816: the due row is unsettled before the sweep');

SELECT is((SELECT count(*)::int FROM public.driver_obligations ob
            WHERE ob.order_id = (SELECT v FROM _816_fx WHERE k = 'o1')),
          0, '816: no goods obligation for the fully discounted order');

-- ── 2. the sweep pays it, and the shop sees both rows ────────────────────
SELECT is(((public._816_pay_platform_coupon_dues((SELECT v FROM _816_fx WHERE k = 'm1')))->>'paid')::int,
          1, '816: the sweep pays exactly one due');

SELECT is((SELECT l.amount FROM public.merchant_cash_ledger l
            WHERE l.order_id = (SELECT v FROM _816_fx WHERE k = 'o1') AND l.kind = 'platform_coupon'),
          100.00::numeric, '816: the shop is credited the coupon gross in goods money');

SELECT is((SELECT l.amount FROM public.merchant_commission_ledger l
            WHERE l.order_id = (SELECT v FROM _816_fx WHERE k = 'o1') AND l.kind = 'commission'),
          (-1) * round(100 * public._resolve_commission_rate('merchant',
                        (SELECT v FROM _816_fx WHERE k = 'm1'),
                        public._merchant_region((SELECT v FROM _816_fx WHERE k = 'm1'))) / 100, 2),
          '816: the shop pays its rate on the coupon the platform funded');

SELECT ok((SELECT d.settled_at IS NOT NULL
              AND d.settled_ledger_id = (SELECT l.id FROM public.merchant_cash_ledger l
                                          WHERE l.order_id = d.order_id AND l.kind = 'platform_coupon')
             FROM public.platform_coupon_dues d
            WHERE d.order_id = (SELECT v FROM _816_fx WHERE k = 'o1')),
          '816: the due is stamped and points at the credit that paid it');

SELECT is((SELECT count(*)::int FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order' AND pc.reference_id = (SELECT v FROM _816_fx WHERE k = 'o1')),
          1, '816: the settlement writes one platform_commissions row for the order');

SELECT is((SELECT pc.gross_amount FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order' AND pc.reference_id = (SELECT v FROM _816_fx WHERE k = 'o1')),
          100.00::numeric, '816: that row prices the coupon, not the zero the captain collected');

SELECT is(((public._816_pay_platform_coupon_dues((SELECT v FROM _816_fx WHERE k = 'm1')))->>'paid')::int,
          0, '816: a second sweep pays nothing — the writers are idempotent per (order, kind)');

-- ── 3. the captain is untouched on the zero path ─────────────────────────
SELECT is((SELECT count(*)::int FROM public.driver_commission_ledger dl
            WHERE dl.order_id = (SELECT v FROM _816_fx WHERE k = 'o1')),
          0, '816: the zero path debits no captain commission');

SELECT is((SELECT p.state FROM public.order_direct_payments p
            WHERE p.order_id = (SELECT v FROM _816_fx WHERE k = 'o1')),
          'awaiting_payment',
          '816: the zero path does not confirm order_direct_payments');

-- ── 4. the merchant-funded control ───────────────────────────────────────
SELECT is((SELECT count(*)::int FROM public.platform_coupon_dues d
            WHERE d.order_id = (SELECT v FROM _816_fx WHERE k = 'o3')),
          0, '816: a merchant-funded coupon writes no due row');

SELECT ok((public._749_post_remittance_commissions(
             (SELECT v FROM _816_fx WHERE k = 'd1'),
             (SELECT v FROM _816_fx WHERE k = 'm1'),
             (SELECT v FROM _816_fx WHERE k = 'o3'), 0)->>'skipped')::boolean,
          '816: a merchant-funded coupon does not open the zero path');

-- ── 5. a zero-amount obligation with no coupon behaves as it always did ──
SELECT ok((public._749_post_remittance_commissions(
             (SELECT v FROM _816_fx WHERE k = 'd1'),
             (SELECT v FROM _816_fx WHERE k = 'm1'),
             (SELECT v FROM _816_fx WHERE k = 'o2'), 0)->>'skipped')::boolean,
          '816: a zero obligation with no coupon is still skipped');

SELECT is((SELECT count(*)::int FROM public.merchant_cash_ledger l
            WHERE l.order_id IN ((SELECT v FROM _816_fx WHERE k = 'o2'),
                                 (SELECT v FROM _816_fx WHERE k = 'o3'))),
          0, '816: the refused zero paths wrote nothing to the shop ledger');

SELECT is((SELECT count(*)::int FROM public.driver_commission_ledger dl
            WHERE dl.order_id IN ((SELECT v FROM _816_fx WHERE k = 'o2'),
                                  (SELECT v FROM _816_fx WHERE k = 'o3'))),
          0, '816: the refused zero paths wrote nothing to the captain ledger');

-- ── 6. the third write from the bare-swap analysis must never come back ──
SELECT is((SELECT count(*)::int FROM public.platform_commissions pc
            WHERE pc.gross_amount = 0
              AND pc.reference_type = 'order'
              AND pc.reference_id IN ((SELECT v FROM _816_fx WHERE k = 'o1'),
                                      (SELECT v FROM _816_fx WHERE k = 'o2'),
                                      (SELECT v FROM _816_fx WHERE k = 'o3'))),
          0, '816: no platform_commissions row is written with gross 0');

-- ── 7. the new failure mode on coupon orders is loud, not silent ─────────
-- On the zero path the merchant rate is resolved where the old body returned
-- early, so a database with no platform merchant rate raises at the sweep.
DELETE FROM public.commission_rates
 WHERE scope = 'platform' AND entity_type = 'merchant' AND entity_id IS NULL;

SELECT throws_ok(
  format('SELECT public._749_post_remittance_commissions(%L, %L, %L, 0)',
         (SELECT v FROM _816_fx WHERE k = 'd1'),
         (SELECT v FROM _816_fx WHERE k = 'm2'),
         (SELECT v FROM _816_fx WHERE k = 'o4')),
  'P0001', NULL,
  '816: a coupon order with no platform merchant rate raises instead of paying nothing');

SELECT * FROM finish();
ROLLBACK;
