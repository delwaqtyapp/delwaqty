-- Run after migrations 595, 708, 749 and 817. Everything is rolled back.
--
-- What this proves: on a cash order the captain's 'order_driver' row is written
-- only after his collection is stamped — 708's _record_order_settlement returns
-- before writing anything while cash_collected_at is null, so the delivered,
-- unstamped order here is asserted to have no row before the stamp. On a
-- non-cash order the row stays 'computed', because the platform holds the fare.
-- And the payout run refuses a cash delivery row whether or not the collection
-- was ever stamped: the backstop, proved on a cancelled cash order, which is
-- exactly the case a cash_collected_at condition would have got wrong.
BEGIN;

SELECT plan(14);

CREATE TEMP TABLE _817_fx (k text PRIMARY KEY, v uuid);

DO $setup$
DECLARE
  ow uuid := '81700000-0000-4000-8000-00000000000f';
  mu uuid := '81700000-0000-4000-8000-00000000000a';
  du uuid := '81700000-0000-4000-8000-00000000000b';
  cu uuid := '81700000-0000-4000-8000-00000000000c';
  rg uuid := '81700000-0000-4000-8000-000000000001';
  m1 uuid := '81700000-0000-4000-8000-0000000000d1';
  d1 uuid := '81700000-0000-4000-8000-0000000000e1';
  v1 uuid := '81700000-0000-4000-8000-0000000000f1';
  o_cash uuid := '81700000-0000-4000-8000-000000000101';
  o_card uuid := '81700000-0000-4000-8000-000000000102';
  o_cancel uuid := '81700000-0000-4000-8000-000000000103';
  o_wait uuid := '81700000-0000-4000-8000-000000000104';
  du_uid uuid;
BEGIN
  IF to_regprocedure('public._record_order_settlement(uuid)') IS NULL THEN
    RAISE EXCEPTION '817: _record_order_settlement missing — apply 595 first';
  END IF;

  INSERT INTO public.regions(id, code, type, name_ar, name_en)
  VALUES (rg, '817', 'governorate', '817', '817 Region');

  INSERT INTO auth.users(id, email)
  SELECT z, z::text || '@817.invalid' FROM unnest(ARRAY[ow, mu, du, cu]) z;
  INSERT INTO public.users(id, email, full_name, role)
  SELECT z, z::text || '@817.invalid', '817 fixture', 'customer'
    FROM unnest(ARRAY[ow, mu, du, cu]) z ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  UPDATE public.users SET region_id = rg WHERE id IN (mu, du);

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open,
                               latitude, longitude, delivery_fee)
  VALUES (m1, mu, '817 store', 'active', true, 0, 0, 15);
  INSERT INTO public.drivers(id, user_id, full_name, is_active, is_verified, verification_status)
  VALUES (d1, du, '817 captain', true, true, 'verified');
  INSERT INTO public.vehicles(id, driver_id, category, plate_number, is_active)
  VALUES (v1, d1, 'motorcycle', '817-1', true);
  UPDATE public.drivers SET status = 'online', location_updated_at = now(),
         current_latitude = 0, current_longitude = 0, accepts_deliveries = true,
         active_vehicle_id = v1
   WHERE id = d1;
  SELECT user_id INTO du_uid FROM public.drivers WHERE id = d1;

  -- cash, delivered: the captain has the fee in hand
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
  VALUES (o_cash, cu, m1, d1, 'delivered', 'pending', 'cash', 100, 15, 115);
  UPDATE public.orders SET cash_collected_at = now() - interval '5 minutes' WHERE id = o_cash;

  -- non-cash: the platform holds the fare and must pay it
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
  VALUES (o_card, cu, m1, d1, 'delivered', 'paid', 'card', 100, 15, 115);

  -- a cancelled cash order. _record_order_settlement returns early for it, so
  -- this row is written by hand: it stands for any cash delivery row that
  -- reached the table without the settle at delivery having fired.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
  VALUES (o_cancel, cu, m1, d1, 'cancelled', 'pending', 'cash', 100, 15, 115);
  INSERT INTO public.platform_commissions(member_id, reference_type, reference_id,
    gross_amount, commission_rate, commission_amount, net_amount, currency, status)
  VALUES (du_uid, 'order_driver', o_cancel, 15, 7, 1.05, 13.95, 'EGP', 'computed');

  -- cash, delivered, NOT yet collected: 708 says a cash order's settlement
  -- waits for the captain's collection stamp, so the delivery row must not
  -- exist yet. This is the case the test never covered.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
  VALUES (o_wait, cu, m1, d1, 'delivered', 'pending', 'cash', 100, 15, 115);

  PERFORM public._record_order_settlement(o_cash);
  PERFORM public._record_order_settlement(o_card);
  PERFORM public._record_order_settlement(o_cancel);
  PERFORM public._record_order_settlement(o_wait);

  INSERT INTO _817_fx(k, v) VALUES ('d1', d1), ('o_cash', o_cash), ('o_card', o_card),
                                   ('o_cancel', o_cancel), ('o_wait', o_wait),
                                   ('ow', ow), ('du', du);
END
$setup$;

-- ── the row is still written for a cash order ────────────────────────────
SELECT is((SELECT count(*)::int FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order_driver'
              AND pc.reference_id = (SELECT v FROM _817_fx WHERE k = 'o_cash')),
          1, '817: the cash order still gets its order_driver row');

-- ── anchor 1: the cash row is settled at delivery ────────────────────────
SELECT is((SELECT pc.status FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order_driver'
              AND pc.reference_id = (SELECT v FROM _817_fx WHERE k = 'o_cash')),
          'settled', '817: the cash order''s delivery row is settled at delivery');

SELECT ok((SELECT pc.fulfilled_at IS NOT NULL FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order_driver'
              AND pc.reference_id = (SELECT v FROM _817_fx WHERE k = 'o_cash')),
          '817: the settled cash row carries fulfilled_at');

-- ── the row says the fee was in his hand, not paid out by a transfer ─────
SELECT is((SELECT pc.settled_via FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order_driver'
              AND pc.reference_id = (SELECT v FROM _817_fx WHERE k = 'o_cash')),
          'cash_in_hand', '817: the cash row says cash in hand, never paid out');

-- ── non-cash stays payable ───────────────────────────────────────────────
SELECT is((SELECT pc.status FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order_driver'
              AND pc.reference_id = (SELECT v FROM _817_fx WHERE k = 'o_card')),
          'computed', '817: a non-cash order''s delivery row stays computed');

-- ── a cash order delivered but not yet collected settles nothing ─────────
SELECT is((SELECT count(*)::int FROM public.platform_commissions
            WHERE reference_type = 'order_driver'
              AND reference_id = (SELECT v FROM _817_fx WHERE k = 'o_wait')),
          0, '817: a cash order with no collection stamp gets no delivery row');

UPDATE public.orders SET cash_collected_at = now()
 WHERE id = (SELECT v FROM _817_fx WHERE k = 'o_wait');

SELECT is((SELECT pc.settled_via FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order_driver'
              AND pc.reference_id = (SELECT v FROM _817_fx WHERE k = 'o_wait')),
          'cash_in_hand', '817: the row appears as cash in hand once the collection is stamped');

-- ── the payout run, as the owner ─────────────────────────────────────────
-- The function treats a NULL auth.uid() as the trusted system path, so a test
-- that sets no identity exercises that path and never reaches the owner gate.
SELECT set_config('request.jwt.claim.sub', (SELECT v::text FROM _817_fx WHERE k = 'ow'), true);
SELECT is((public.finalize_driver_earnings(now() + interval '1 hour')->>'ok')::boolean, true,
          '817: the payout run completes for the owner');

-- and a captain may not run it at all
SELECT set_config('request.jwt.claim.sub', (SELECT v::text FROM _817_fx WHERE k = 'du'), true);
SELECT is(public.finalize_driver_earnings(now() + interval '1 hour')->>'reason', 'FORBIDDEN',
          '817: a captain cannot run the payout');
SELECT set_config('request.jwt.claim.sub', '', true);

SELECT ok((SELECT pc.settlement_id IS NULL FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order_driver'
              AND pc.reference_id = (SELECT v FROM _817_fx WHERE k = 'o_cash')),
          '817: the cash order''s row is not swept into a payout');

SELECT is((SELECT pc.status FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order_driver'
              AND pc.reference_id = (SELECT v FROM _817_fx WHERE k = 'o_card')),
          'settled', '817: the card order''s row is paid and settled by the payout run');

SELECT is((SELECT pc.settled_via FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order_driver'
              AND pc.reference_id = (SELECT v FROM _817_fx WHERE k = 'o_card')),
          'platform_settlement', '817: the card row says a transfer paid it');

-- ── anchor 2, the backstop: a computed cash row survives the payout ──────
SELECT ok((SELECT pc.status = 'computed' AND pc.settlement_id IS NULL
             FROM public.platform_commissions pc
            WHERE pc.reference_type = 'order_driver'
              AND pc.reference_id = (SELECT v FROM _817_fx WHERE k = 'o_cancel')),
          '817: a cancelled cash order''s computed delivery row is not paid by the payout run');

-- ── nothing may invent a third kind of settled ───────────────────────────
SELECT throws_ok(
  $$ UPDATE public.platform_commissions SET settled_via = 'assumed'
      WHERE reference_id = (SELECT v FROM _817_fx WHERE k = 'o_card') $$,
  '23514', NULL,
  '817: settled_via rejects a value that is neither in hand nor a transfer');

SELECT * FROM finish();
ROLLBACK;
