-- 919: the day view reads direct payments, and its figure cannot disagree with أرباح.
-- The whole point of the sixth branch is that two numbers on one screen agree, so the
-- central assertion here pins account_wallet_balances.earnings_direct to
-- my_day_movement.direct_added for the same day. Run after migration 919.
-- Synthetic fixtures; everything rolls back.
BEGIN;
SELECT plan(12);

CREATE TEMP TABLE _t919 (m1 uuid, m1u uuid, cust uuid, o1 uuid, o2 uuid, o3 uuid, o4 uuid, o5 uuid, o6 uuid);
GRANT SELECT ON _t919 TO anon, authenticated;

SELECT lives_ok($t$
DO $f$
DECLARE
  m1u uuid := gen_random_uuid(); cu uuid := gen_random_uuid(); m1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid(); o5 uuid := gen_random_uuid(); o6 uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (m1u, m1u::text||'@example.invalid', 'Direct Shop', 'merchant'),
    (cu,  cu::text||'@example.invalid',  'Direct Customer', 'customer')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, m1u, 'Direct Shop', 15, 20, 'active', true);
  -- o1 the real case: delivered, paid directly, confirmed at 10:00Z on 1 Mar.
  -- o2 awaiting_payment: the shop has not confirmed the money arrived.
  -- o3 confirmed but the order is not delivered.
  -- o4/o5 straddle Cairo midnight on 1/2 Mar (UTC+2).
  -- o6 delivered with no direct row at all.
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee, total_amount, payment_status, created_at) VALUES
    (o1, cu, m1, 'delivered', 170, 15, 185, 'paid',    '2026-03-01 09:00:00+00'),
    (o2, cu, m1, 'delivered',  50, 15,  65, 'paid',    '2026-03-01 09:10:00+00'),
    (o3, cu, m1, 'confirmed',  80, 15,  95, 'paid',    '2026-03-01 09:20:00+00'),
    (o4, cu, m1, 'delivered',  20, 15,  35, 'paid',    '2026-03-01 21:00:00+00'),
    (o5, cu, m1, 'delivered',  30, 15,  45, 'paid',    '2026-03-01 21:30:00+00'),
    (o6, cu, m1, 'delivered',  99, 15, 114, 'paid',    '2026-03-01 09:30:00+00');
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state, confirmed_at, created_at) VALUES
    (o1, m1, 'instapay', 'shop@instapay', 'confirmed',      '2026-03-01 10:00:00+00', '2026-03-01 09:00:00+00'),
    (o2, m1, 'instapay', 'shop@instapay', 'awaiting_payment', NULL,                   '2026-03-01 09:10:00+00'),
    (o3, m1, 'instapay', 'shop@instapay', 'confirmed',      '2026-03-01 10:05:00+00', '2026-03-01 09:20:00+00'),
    (o4, m1, 'wallet',   'shop@instapay', 'confirmed',      '2026-03-01 21:59:59+00', '2026-03-01 21:00:00+00'),
    (o5, m1, 'wallet',   'shop@instapay', 'confirmed',      '2026-03-01 22:00:00+00', '2026-03-01 21:30:00+00');
  INSERT INTO _t919 VALUES (m1, m1u, cu, o1, o2, o3, o4, o5, o6);
END
$f$;
$t$, 'fixture: one shop, six orders, direct payments on both sides of Cairo midnight');

SELECT set_config('request.jwt.claim.sub', (SELECT m1u FROM _t919)::text, true);

-- the two figures, and the pin between them
SELECT is((public.my_wallet_summary('merchant') ->> 'earnings_direct')::numeric, 220.00,
  'أرباح direct: 170 + 20 + 30 confirmed and delivered, nothing else');
SELECT is((public.my_day_movement('merchant', NULL, date '2026-03-01') ->> 'direct_added')::numeric, 190.00,
  'day 1 Mar: 170 + 20 confirmed on 1 Mar; the 30 confirmed at 22:00Z belongs to 2 Mar');
SELECT is((public.my_day_movement('merchant', NULL, date '2026-03-02') ->> 'direct_added')::numeric, 30.00,
  'day 2 Mar: the 22:00:00Z confirmation (Cairo midnight boundary)');
SELECT is((public.my_day_movement('merchant', NULL, date '2026-03-01') ->> 'direct_added')::numeric,
          (SELECT sum(o.subtotal) FROM public.orders o
             JOIN public.order_direct_payments d ON d.order_id = o.id
            WHERE o.merchant_id = (SELECT m1 FROM _t919)
              AND o.status = 'delivered' AND d.state = 'confirmed'
              AND (d.confirmed_at AT TIME ZONE 'Africa/Cairo')::date = date '2026-03-01'),
  'the day figure equals the same predicate earnings_direct uses, restricted to that day');
SELECT is((public.my_day_movement('merchant', NULL, date '2026-03-01') ->> 'earned')::numeric, 0.00,
  'the direct line does not inflate earned: it is not a ledger row and is not counted twice');
SELECT ok(EXISTS (SELECT 1 FROM jsonb_array_elements(public.my_day_movement('merchant', NULL, date '2026-03-01') -> 'lines') e
                   WHERE e ->> 'kind' = 'direct_payment' AND e ->> 'bucket' = 'earnings' AND (e ->> 'added')::numeric = 190.00),
  'the day carries one direct_payment line, in the earnings bucket');
SELECT ok(NOT EXISTS (SELECT 1 FROM jsonb_array_elements(public.my_day_movement('merchant', NULL, date '2026-03-01') -> 'lines') e
                       WHERE e ->> 'kind' = 'direct_payment' AND (e ->> 'added')::numeric IN (50.00, 80.00)),
  'an unconfirmed payment and a confirmed payment on an undelivered order are both excluded');
SELECT is((public.my_day_movement('merchant', NULL, date '2026-03-03') ->> 'has_movement')::boolean, false,
  'a day with no movement says so instead of showing a zero as if it were a fact');

-- the view is still closed to clients, and the RPC still open to them
SELECT set_config('role', 'authenticated', true);
SELECT throws_ok($t$ SELECT * FROM public.account_day_totals $t$, '42501', NULL,
  'a client still cannot read the day view');
SELECT set_config('role', 'postgres', true);
SELECT ok(has_function_privilege('authenticated', 'public.my_day_movement(text,uuid,date)', 'EXECUTE'),
  'authenticated still executes my_day_movement');
SELECT ok(NOT has_function_privilege('anon', 'public.my_day_movement(text,uuid,date)', 'EXECUTE'),
  'anon still cannot');

SELECT * FROM finish();
ROLLBACK;
