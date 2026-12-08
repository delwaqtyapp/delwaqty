-- 1057: the shop's receipts list, and the ways it can lie.
--
-- The screen this serves says its total is computed from the receipts at read time, so
-- these assertions are about the rows first and the figure second: a total can only be
-- trusted if every row under it is the right row, with the right amount, from the right
-- source, inside the right day.
--
-- What this file pins, in the order the bugs would hurt:
--   * a settled cash obligation reports what the captain HANDED OVER (actual_amount),
--     not what he owed - 749's stop-remittance path settles a 100 obligation for 80 and
--     would otherwise report money the shop never received;
--   * an obligation still with the captain (status 'open') is not a receipt, and one
--     settled from insurance (actual_amount 0) is not one either: that credit lands in
--     the cash wallet 851 reports, and listing it here would count it twice on one screen;
--   * a day with no cash receipts totals the rows that exist, not a fixed set of methods
--     (a day of two InstaPay receipts is 200, never 0 and never blank);
--   * Cairo days, so a receipt at 22:00Z on 1 Mar belongs to 2 Mar;
--   * two currencies never collapse into one number, and one currency always adds up;
--   * a direct receipt carries the delivery fee it contains as its own field, read from
--     the row's agreed_fee and never derived by subtracting the subtotal (one fixture order
--     also carries tax, so a subtraction would report the tax as delivery fee);
--   * a cash receipt carries no fee component at all, so its delivery_fee is null, not 0;
--   * an empty range is count 0 and total null, not a zero that claims nothing arrived;
--   * another shop's id and a made-up id fail the same way, so the call cannot be used
--     to enumerate shops.
--
-- Fixtures are synthetic and everything rolls back. Orders are separate per rail on
-- purpose: a cash obligation hangs on a 'cash' order, a direct row on an 'instapay' or
-- 'vodafone_cash' order, which is what 528's start_direct_payment requires.

BEGIN;
SELECT plan(40);

CREATE TEMP TABLE _t1057 (m1 uuid, u1 uuid, m2 uuid, u2 uuid,
                          c1 uuid, c2 uuid, c3 uuid, c4 uuid, c6 uuid, c7 uuid,
                          p1 uuid, p2 uuid, p8 uuid, other uuid,
                          ps_cash uuid, ps_card uuid, ps_part uuid, ps_undone uuid,
                          ps_full uuid, ps_deferred uuid,
                          ps_mixed uuid, ps_web uuid);
GRANT SELECT ON _t1057 TO anon, authenticated;

SELECT lives_ok($t$
DO $f$
DECLARE
  u1 uuid := gen_random_uuid(); u2 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid(); du uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  -- cash orders: one obligation each
  c1 uuid := gen_random_uuid(); c2 uuid := gen_random_uuid(); c3 uuid := gen_random_uuid();
  c4 uuid := gen_random_uuid(); c5 uuid := gen_random_uuid(); c6 uuid := gen_random_uuid();
  c7 uuid := gen_random_uuid();
  -- direct orders: one order_direct_payments row each
  p1 uuid := gen_random_uuid(); p2 uuid := gen_random_uuid(); p3 uuid := gen_random_uuid();
  p8 uuid := gen_random_uuid(); p9 uuid := gen_random_uuid(); p10 uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  pshift uuid := gen_random_uuid();
  ps_cash uuid := gen_random_uuid(); ps_card uuid := gen_random_uuid();
  ps_deferred uuid := gen_random_uuid(); ps_part uuid := gen_random_uuid();
  ps_undone uuid := gen_random_uuid(); ps_full uuid := gen_random_uuid();
  ps_mixed uuid := gen_random_uuid(); ps_web uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (u1, u1::text||'@example.invalid', 'Shop One Owner', 'merchant'),
    (u2, u2::text||'@example.invalid', 'Shop Two Owner', 'merchant'),
    (cu, cu::text||'@example.invalid', 'Receipts Customer', 'customer'),
    (du, du::text||'@example.invalid', 'Receipts Captain', 'driver')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open) VALUES
    (m1, u1, 'Shop One', 15, 20, 'active', true),
    (m2, u2, 'Shop Two', 15, 20, 'active', true);
  -- The captain is built the way 749's handoff fixture builds one, so the capability
  -- guard on this table (416) sees a coherent row rather than a bare id.
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km, max_weight_kg)
    VALUES (d1, du, 'Receipts Captain', 'approved', true, true, true,
            ARRAY['parcel']::text[], 15, 20);

  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee, total_amount, payment_status, payment_method, created_at) VALUES
    (c1, cu, m1, 'delivered', 100, 15, 115, 'paid', 'cash',          '2026-03-01 07:00:00+00'),
    (c2, cu, m1, 'delivered', 100, 15, 115, 'paid', 'cash',          '2026-03-01 08:00:00+00'),
    (c3, cu, m1, 'delivered',  50, 15,  65, 'paid', 'cash',          '2026-03-01 09:00:00+00'),
    (c4, cu, m1, 'delivered',  40, 15,  55, 'paid', 'cash',          '2026-03-01 09:30:00+00'),
    (c5, cu, m1, 'delivered',  30, 15,  45, 'paid', 'cash',          '2026-03-05 10:00:00+00'),
    (c6, cu, m1, 'delivered',  25, 15,  40, 'paid', 'cash',          '2026-03-01 21:00:00+00'),
    (c7, cu, m1, 'delivered',  35, 15,  50, 'paid', 'cash',          '2026-03-01 22:00:00+00'),
    (p1,  cu, m1, 'delivered', 170, 15, 185, 'paid', 'instapay',      '2026-03-01 07:30:00+00'),
    (p2,  cu, m1, 'delivered',  50, 15,  85, 'paid', 'vodafone_cash', '2026-03-01 08:15:00+00'),
    (p3,  cu, m1, 'delivered',  60, 15,  75, 'paid', 'instapay',      '2026-03-01 09:00:00+00'),
    (p8,  cu, m1, 'delivered',  45, 15,  60, 'paid', 'vodafone_cash', '2026-03-02 08:00:00+00'),
    (p9,  cu, m1, 'delivered', 120, 15, 135, 'paid', 'instapay',      '2026-03-03 09:00:00+00'),
    (p10, cu, m1, 'delivered',  80, 15,  95, 'paid', 'instapay',      '2026-03-03 10:00:00+00');

  -- p2's order also carries tax, so subtotal + delivery_fee is NOT its total: a receipt
  -- that derived the fee by subtraction would report 35 here, and the assertion below says 15.
  UPDATE public.orders SET tax = 20 WHERE id = p2;

  -- ── cash receipts ─────────────────────────────────────────────────────────
  -- c1  full handover: owed 100, handed 100.
  -- c2  stop-remittance: owed 100, handed 80, 20 short. The receipt is 80.
  -- c3  settled from insurance: the captain handed 0; the shop was credited in its cash
  --     wallet instead. Not a receipt here.
  -- c4  still with the captain: not a receipt at all.
  -- c5  a USD obligation, to prove two currencies never collapse into one total.
  -- c6  23:59:59 Cairo on 1 Mar; c7 00:00 Cairo on 2 Mar. The boundary.
  INSERT INTO public.driver_obligations
    (driver_id, order_id, merchant_id, kind, amount, currency, owed_to, status, due_at,
     settled_at, settled_via, actual_amount, settled_amount, shortfall) VALUES
    (d1, c1, m1, 'goods', 100, 'EGP', 'merchant', 'settled', '2026-03-01 12:00:00+00',
     '2026-03-01 08:00:00+00', 'handoff_confirmed', 100, 100, 0),
    (d1, c2, m1, 'goods', 100, 'EGP', 'merchant', 'settled', '2026-03-01 12:00:00+00',
     '2026-03-01 09:00:00+00', 'stop_remittance', 80, 100, 20),
    (d1, c3, m1, 'goods',  50, 'EGP', 'merchant', 'settled', '2026-03-01 12:00:00+00',
     '2026-03-01 09:30:00+00', 'insurance_guarantee', 0, 50, 0),
    (d1, c4, m1, 'goods',  40, 'EGP', 'merchant', 'open',    '2026-03-01 12:00:00+00',
     NULL, NULL, NULL, NULL, NULL),
    (d1, c5, m1, 'goods',  30, 'USD', 'merchant', 'settled', '2026-03-05 12:00:00+00',
     '2026-03-05 10:00:00+00', 'handoff_confirmed', 30, 30, 0),
    (d1, c6, m1, 'goods',  25, 'EGP', 'merchant', 'settled', '2026-03-01 23:59:59+00',
     '2026-03-01 21:59:59+00', 'handoff_confirmed', 25, 25, 0),
    (d1, c7, m1, 'goods',  35, 'EGP', 'merchant', 'settled', '2026-03-02 23:00:00+00',
     '2026-03-01 22:00:00+00', 'handoff_confirmed', 35, 35, 0);

  -- The still-with-captain order records when he took the money; the screen
  -- prints that time, so the fixture has to carry one.
  UPDATE public.orders SET cash_collected_at = '2026-03-01 10:00:00+00' WHERE id = c4;

  -- ── direct receipts ───────────────────────────────────────────────────────
  -- p1 instapay 185 confirmed 1 Mar; p2 vodafone_cash 65 confirmed 1 Mar;
  -- p3 awaiting_payment: the shop has not confirmed the money arrived - not a receipt;
  -- p8 vodafone_cash 45 confirmed 2 Mar;
  -- p9 + p10 two instapay receipts on 3 Mar, and no cash at all that day.
  INSERT INTO public.order_direct_payments
    (order_id, merchant_id, method_kind, payee_snapshot, state, agreed_total, agreed_fee, confirmed_at, created_at) VALUES
    (p1,  m1, 'instapay', 'shop1@instapay', 'confirmed',        185, 15, '2026-03-01 08:30:00+00', '2026-03-01 07:30:00+00'),
    (p2,  m1, 'wallet',   'shop1@wallet',   'confirmed',         85, 15, '2026-03-01 09:15:00+00', '2026-03-01 08:15:00+00'),
    (p3,  m1, 'instapay', 'shop1@instapay', 'awaiting_payment', NULL, NULL, NULL,                '2026-03-01 09:00:00+00'),
    (p8,  m1, 'wallet',   'shop1@wallet',   'confirmed',         45, 15, '2026-03-02 09:00:00+00', '2026-03-02 08:00:00+00'),
    (p9,  m1, 'instapay', 'shop1@instapay', 'confirmed',        120, 15, '2026-03-03 10:00:00+00', '2026-03-03 09:00:00+00'),
    (p10, m1, 'instapay', 'shop1@instapay', 'confirmed',         80, 15, '2026-03-03 11:00:00+00', '2026-03-03 10:00:00+00');

  -- ── counter sales (public.pos_sales), on 6 Mar so the day assertions above do not move
  -- ps_cash     a plain cash counter sale: money that arrived.
  -- ps_card     347 allows 'card' as the primary label but the platform has no card
  --             gateway; it must come through as unproven, never as a proven method.
  -- ps_deferred credit the customer owes - it never arrived and must not appear.
  -- ps_part     completed, then partly refunded: the receipt is what stayed (300).
  -- ps_undone   a return of 100 that was itself undone: the net is the full 300.
  -- ps_full     completed, then fully refunded: nothing stayed, so no receipt.
  -- ps_mixed    a split till sale: 300 cash and 200 on account, stored with the primary
  --             label 'mixed' (442). Only the 300 reached the shop, so only 300 is a
  --             receipt - the deferred leg is credit, exactly as ps_deferred is.
  -- ps_web      a web-POS sale: no pos_sale_payments rows at all, so its single
  --             payment_method is the only thing that can say what arrived. It must read
  --             the full 400; summing legs for it would report zero and turn a paid day
  --             into a quiet one.
  INSERT INTO public.pos_shifts(id, merchant_id) VALUES (pshift, m1);
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount,
                               payment_method, status, created_at) VALUES
    (ps_cash,     m1, cu, '[]'::jsonb, 500, 500, 'cash',          'completed', '2026-03-06 09:00:00+00'),
    (ps_card,     m1, cu, '[]'::jsonb, 100, 100, 'card',          'completed', '2026-03-06 09:30:00+00'),
    (ps_deferred, m1, cu, '[]'::jsonb, 700, 700, 'deferred',      'completed', '2026-03-06 10:00:00+00'),
    (ps_part,     m1, cu, '[]'::jsonb, 500, 500, 'instapay',      'completed', '2026-03-06 11:00:00+00'),
    (ps_undone,   m1, cu, '[]'::jsonb, 300, 300, 'vodafone_cash', 'completed', '2026-03-06 12:00:00+00'),
    (ps_full,     m1, cu, '[]'::jsonb, 500, 500, 'cash',          'completed', '2026-03-06 13:00:00+00'),
    (ps_mixed,    m1, cu, '[]'::jsonb, 500, 500, 'mixed',         'completed', '2026-03-06 14:00:00+00'),
    (ps_web,      m1, cu, '[]'::jsonb, 400, 400, 'cash',          'completed', '2026-03-06 14:30:00+00');
  -- the split sale's rails: what arrived and what the customer still owes
  INSERT INTO public.pos_sale_payments(sale_id, method, amount) VALUES
    (ps_mixed, 'cash',     300),
    (ps_mixed, 'deferred', 200);
  INSERT INTO public.pos_returns(merchant_id, number, kind, sale_id, shift_id, undoes_return_id,
                                 client_op_id, total_refund, refund_cash, refund_debt, refund_other,
                                 created_at) VALUES
    (m1, 1, 'return', ps_part,   pshift, NULL, gen_random_uuid(), 200, 200, 0, 0, '2026-03-06 15:00:00+00'),
    (m1, 2, 'return', ps_undone, pshift, NULL, gen_random_uuid(), 100, 100, 0, 0, '2026-03-06 15:10:00+00'),
    (m1, 3, 'return', ps_full,   pshift, NULL, gen_random_uuid(), 500, 500, 0, 0, '2026-03-06 15:20:00+00');
  INSERT INTO public.pos_returns(merchant_id, number, kind, sale_id, shift_id, undoes_return_id,
                                 client_op_id, total_refund, refund_cash, refund_debt, refund_other,
                                 created_at)
    SELECT m1, 4, 'return_undo', ps_undone, pshift, r.id, gen_random_uuid(),
           -100, -100, 0, 0, '2026-03-06 16:00:00+00'
      FROM public.pos_returns r WHERE r.merchant_id = m1 AND r.number = 2;

  -- ── a second shop, so scoping is proven and not assumed ───────────────────
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee, total_amount, payment_status, payment_method, created_at)
    VALUES (other, cu, m2, 'delivered', 500, 15, 515, 'paid', 'instapay', '2026-03-01 08:00:00+00');
  INSERT INTO public.driver_obligations
    (driver_id, order_id, merchant_id, kind, amount, currency, owed_to, status, due_at,
     settled_at, settled_via, actual_amount, settled_amount, shortfall)
    VALUES (d1, other, m2, 'goods', 500, 'EGP', 'merchant', 'settled', '2026-03-01 12:00:00+00',
            '2026-03-01 09:00:00+00', 'handoff_confirmed', 500, 500, 0);
  INSERT INTO public.order_direct_payments
    (order_id, merchant_id, method_kind, payee_snapshot, state, agreed_total, agreed_fee, confirmed_at, created_at)
    VALUES (other, m2, 'instapay', 'shop2@instapay', 'confirmed', 515, 15, '2026-03-01 09:30:00+00', '2026-03-01 08:00:00+00');

  INSERT INTO _t1057 VALUES (m1, u1, m2, u2, c1, c2, c3, c4, c6, c7, p1, p2, p8, other,
                             ps_cash, ps_card, ps_part, ps_undone, ps_full, ps_deferred,
                             ps_mixed, ps_web);
END
$f$;
$t$, 'fixture: two shops, seven cash obligations in every settlement state, six direct rows');

SELECT set_config('request.jwt.claim.sub', (SELECT u1 FROM _t1057)::text, true);

-- ── the whole list ─────────────────────────────────────────────────────────
-- Shop one: cash c1 100, c2 80, c5 30 USD, c6 25, c7 35 (c3 insurance and c4 open
-- excluded) plus direct p1 185, p2 65, p8 45, p9 120, p10 80. Ten rows.
DO $proof$ BEGIN PERFORM is((public.merchant_receipts(NULL, NULL, NULL) ->> 'count')::integer, 16,
  'sixteen receipts: the insurance-settled and still-open obligations are not receipts, nor is a deferred or fully refunded counter sale'); END $proof$;

SELECT is(public.merchant_receipts(NULL, NULL, NULL) ->> 'total', NULL::text,
  'two currencies in the range: no single grand total, rather than a number nobody can spend');

SELECT is(jsonb_array_length(public.merchant_receipts(NULL, NULL, NULL) -> 'totals'), 5,
  'totals carries one entry per method and currency, and an unknown bucket for the card sale');

SELECT is((SELECT (e ->> 'amount')::numeric FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'totals') e
            WHERE e ->> 'method' = 'cash' AND e ->> 'currency' = 'EGP'), 1140.00,
  'cash in EGP: 100 + 80 + 25 + 35 from orders, plus the 500 cash counter sale and the 400 web-POS sale that has no payment rows');

SELECT is((SELECT (e ->> 'amount')::numeric FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT c2 FROM _t1057)::text), 80.00,
  'the stop-remittance receipt is the 80 handed over, not the 100 owed');

SELECT is((SELECT e ->> 'payer_name' FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT c1 FROM _t1057)::text), 'Receipts Captain',
  'a cash receipt names the captain whose hands the money came out of');

SELECT is((SELECT e ->> 'payer_name' FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, date '2026-03-06') -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT ps_cash FROM _t1057)::text), NULL::text,
  'a counter sale names nobody: the screen says كاشير for the role, and the row carries no invented name');

SELECT is((SELECT count(*)::integer FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT c3 FROM _t1057)::text), 0,
  'an obligation settled from insurance (actual 0) is not a receipt: that credit is in the cash wallet');

SELECT is((SELECT count(*)::integer FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT c4 FROM _t1057)::text), 0,
  'money still with the captain (status open) is not a receipt');

SELECT is((SELECT count(*)::integer FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT other FROM _t1057)::text), 0,
  'another shop''s order is not in this shop''s list');

SELECT is((SELECT e ->> 'order_ref' FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT c1 FROM _t1057)::text),
  upper(left((SELECT c1 FROM _t1057)::text, 8)),
  'the reference is 854''s derivation, upper(left(order_id::text, 8)), not a new shape');

SELECT is((SELECT e ->> 'method' FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT p8 FROM _t1057)::text), 'vodafone_cash',
  'a direct receipt is labelled from orders.payment_method, so the two rails stay distinct');

-- ── the delivery fee inside a direct receipt ───────────────────────────────
SELECT is((SELECT (e ->> 'delivery_fee')::numeric FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT p2 FROM _t1057)::text), 15.00,
  'the fee is the row''s agreed_fee, not agreed_total minus subtotal: this order also carries tax');

SELECT is((SELECT e -> 'delivery_fee' FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT c1 FROM _t1057)::text), 'null'::jsonb,
  'a cash receipt has no fee component, so its delivery_fee is null and not zero');

SELECT is((SELECT (e ->> 'fee')::numeric FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'totals') e
            WHERE e ->> 'method' = 'instapay'), 45.00,
  'the per-method total carries the fee as well: three InstaPay receipts of 15 each');

SELECT is((public.merchant_receipts(NULL, date '2026-03-01', date '2026-03-01') ->> 'fee_total')::numeric, 30.00,
  'the range carries its own fee total, from the server: two direct receipts of 15 on 1 Mar');

SELECT is(public.merchant_receipts(NULL, date '2026-03-05', date '2026-03-05') ->> 'fee_total', NULL::text,
  'a cash-only day has no fee total at all - null, so the screen shows no fee line instead of a zero');

-- ── Cairo days ─────────────────────────────────────────────────────────────
-- 1 Mar: cash c1 100 + c2 80 + c6 25 = 205; direct p1 185 + p2 85 = 270. Total 475.
SELECT is((public.merchant_receipts(NULL, date '2026-03-01', date '2026-03-01') ->> 'total')::numeric, 475.00,
  '1 Mar is one Cairo day, and its single-currency total is returned');

SELECT is((public.merchant_receipts(NULL, date '2026-03-01', date '2026-03-01') ->> 'count')::integer, 5,
  '1 Mar: five rows - c7 settled at 22:00Z is already 2 Mar in Cairo');

SELECT is((SELECT count(*)::integer FROM jsonb_array_elements(public.merchant_receipts(NULL, date '2026-03-01', date '2026-03-01') -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT c7 FROM _t1057)::text), 0,
  'and that boundary row is in 2 Mar, not in 1 Mar');

-- 3 Mar: two InstaPay receipts and no cash at all. The sum is over the rows that exist.
SELECT is((public.merchant_receipts(NULL, date '2026-03-03', date '2026-03-03') ->> 'total')::numeric, 200.00,
  'a day of two InstaPay receipts and no cash totals those two: the sum is over the returned rows');

SELECT is(public.merchant_receipts(NULL, date '2026-03-03', date '2026-03-03') -> 'totals',
  jsonb_build_array(jsonb_build_object('method', 'instapay', 'currency', 'EGP', 'amount', 200.00, 'count', 2, 'fee', 30.00)),
  'and its totals name instapay only: no cash line invented at zero');

SELECT is((public.merchant_receipts(NULL, date '2026-03-04', date '2026-03-04') ->> 'count')::integer, 0,
  'a day with no receipts lists nothing');

SELECT is(public.merchant_receipts(NULL, date '2026-03-04', date '2026-03-04') ->> 'total', NULL::text,
  'and its total is null, not a zero that claims nothing arrived');

-- ── counter sales ──────────────────────────────────────────────────────────
SELECT is((SELECT (e ->> 'amount')::numeric FROM jsonb_array_elements(public.merchant_receipts(NULL, date '2026-03-06', date '2026-03-06') -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT ps_cash FROM _t1057)::text), 500.00,
  'a cash counter sale is a receipt, at its total');

SELECT is((SELECT e ->> 'method' FROM jsonb_array_elements(public.merchant_receipts(NULL, date '2026-03-06', date '2026-03-06') -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT ps_card FROM _t1057)::text), 'unknown',
  'a card sale is never shown as a proven method: there is no card gateway, so it reads unknown');

SELECT is((SELECT count(*)::integer FROM jsonb_array_elements(public.merchant_receipts(NULL, date '2026-03-06', date '2026-03-06') -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT ps_deferred FROM _t1057)::text), 0,
  'a deferred sale is credit the customer owes, not money that arrived');

SELECT is((SELECT count(*)::integer FROM jsonb_array_elements(public.merchant_receipts(NULL, date '2026-03-06', date '2026-03-06') -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT ps_full FROM _t1057)::text), 0,
  'a sale that was fully refunded kept nothing, so it is not a receipt');

SELECT is((SELECT (e ->> 'amount')::numeric FROM jsonb_array_elements(public.merchant_receipts(NULL, date '2026-03-06', date '2026-03-06') -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT ps_part FROM _t1057)::text), 300.00,
  'a partly refunded sale is what stayed: 500 sold, 200 refunded');

SELECT is((SELECT (e ->> 'amount')::numeric FROM jsonb_array_elements(public.merchant_receipts(NULL, date '2026-03-06', date '2026-03-06') -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT ps_undone FROM _t1057)::text), 300.00,
  'a return that was itself undone nets out, so the receipt is the full 300');

SELECT is((SELECT (e ->> 'amount')::numeric FROM jsonb_array_elements(public.merchant_receipts(NULL, date '2026-03-06', date '2026-03-06') -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT ps_mixed FROM _t1057)::text), 300.00,
  'a split sale is received to its non-deferred rails: 500 sold as 300 cash and 200 on account is 300 received, not 500');

SELECT is((SELECT e ->> 'method' FROM jsonb_array_elements(public.merchant_receipts(NULL, date '2026-03-06', date '2026-03-06') -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT ps_mixed FROM _t1057)::text), 'unknown',
  'and its method stays unproven: the rails are several, so the column cannot name one');

SELECT is((SELECT (e ->> 'amount')::numeric FROM jsonb_array_elements(public.merchant_receipts(NULL, date '2026-03-06', date '2026-03-06') -> 'receipts') e
            WHERE e ->> 'order_id' = (SELECT ps_web FROM _t1057)::text), 400.00,
  'a web-POS sale has no payment rows, so its single method is what arrived: 400, never a zero from summing nothing');

SELECT is(public.merchant_receipts(NULL, date '2026-03-06', date '2026-03-06') ->> 'fee_total', NULL::text,
  'counter sales carry no delivery fee, so a counter-only day has no fee total either');

-- ── what the captain is still holding ─────────────────────────────────────
SELECT is((SELECT (e ->> 'amount')::numeric FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'pending') e
            WHERE e ->> 'order_id' = (SELECT c4 FROM _t1057)::text), 40.00,
  'an obligation still with the captain is listed as held, at what he owes');

SELECT is((SELECT e ->> 'payer_name' FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'pending') e
            WHERE e ->> 'order_id' = (SELECT c4 FROM _t1057)::text), 'Receipts Captain',
  'the held row names the captain holding it, so the merchant knows who to ask');

-- ── authorization ──────────────────────────────────────────────────────────
SELECT throws_ok($q$ SELECT public.merchant_receipts((SELECT m2 FROM _t1057), NULL, NULL) $q$,
  'P0001', 'not_authorized', 'another shop''s id fails');

SELECT throws_ok($q$ SELECT public.merchant_receipts(gen_random_uuid(), NULL, NULL) $q$,
  'P0001', 'not_authorized', 'a made-up id fails the same way, so the call cannot enumerate shops');

SELECT set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);
SELECT throws_ok($q$ SELECT public.merchant_receipts(NULL, NULL, NULL) $q$,
  'P0001', 'not_authorized', 'a caller who owns no shop reads nothing');

SELECT * FROM finish();
ROLLBACK;
