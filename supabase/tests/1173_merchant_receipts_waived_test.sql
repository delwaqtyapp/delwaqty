-- 1173: a waived obligation is not money the captain is holding.
--
-- merchant_receipts puts obligations the captain still has in a "held" block, under its own
-- heading, outside the total. 1057 selected them with `ob.status <> 'settled'`, which also
-- selected rows an admin had waived - a debt the shop itself wrote off, shown to the shop as
-- a debt outstanding, with an amount, indefinitely.
--
-- These assertions fail on 1057's predicate: with it, the held block carries three rows
-- totalling 220 instead of two totalling 150, and the waived order is one of them.
--
-- The two rows that must stay are the point of the second half: an open obligation and a
-- disputed one are both money the captain has and the question is only whether it reached
-- the shop, so a fix that emptied the block would be the wrong fix and fails here.
--
-- Fixtures are synthetic and everything rolls back.

BEGIN;
SELECT plan(8);

CREATE TEMP TABLE _t_waived (m1 uuid, u1 uuid, open_o uuid, disputed_o uuid, waived_o uuid);
GRANT SELECT ON _t_waived TO anon, authenticated;

SELECT lives_ok($t$
DO $f$
DECLARE
  u1 uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  cu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  open_o uuid := gen_random_uuid();
  disputed_o uuid := gen_random_uuid();
  waived_o uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (u1, u1::text||'@example.invalid', 'Waived Shop Owner', 'merchant'),
    (cu, cu::text||'@example.invalid', 'Waived Customer', 'customer'),
    (du, du::text||'@example.invalid', 'Waived Captain', 'driver')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open) VALUES
    (m1, u1, 'Waived Shop', 15, 20, 'active', true);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km, max_weight_kg)
    VALUES (d1, du, 'Waived Captain', 'approved', true, true, true,
            ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee,
                            total_amount, payment_status, payment_method, cash_collected_at, created_at) VALUES
    (open_o,     cu, m1, d1, 'delivered', 100, 15, 115, 'paid', 'cash', '2026-03-02 07:00:00+00', '2026-03-02 06:00:00+00'),
    (disputed_o, cu, m1, d1, 'delivered', 100, 15, 115, 'paid', 'cash', '2026-03-02 08:00:00+00', '2026-03-02 07:00:00+00'),
    (waived_o,   cu, m1, d1, 'delivered', 100, 15, 115, 'paid', 'cash', '2026-03-02 09:00:00+00', '2026-03-02 08:00:00+00');
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, currency, owed_to, status, due_at) VALUES
    (d1, open_o,     m1, 'goods', 100, 'EGP', 'merchant', 'open',     now() + interval '1 day'),
    (d1, disputed_o, m1, 'goods',  50, 'EGP', 'merchant', 'disputed', now() + interval '1 day'),
    (d1, waived_o,   m1, 'goods',  70, 'EGP', 'merchant', 'waived',   now() + interval '1 day');
  INSERT INTO _t_waived VALUES (m1, u1, open_o, disputed_o, waived_o);
END
$f$;
$t$, 'fixtures: one shop, one captain, an open, a disputed and a waived obligation');

SELECT set_config('request.jwt.claim.sub', (SELECT u1 FROM _t_waived)::text, true);

SELECT is((SELECT count(*)::integer FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'pending') e),
  2, 'the held block carries the open and the disputed obligation, and not the waived one');

SELECT is((SELECT sum((e ->> 'amount')::numeric) FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'pending') e),
  150.00, 'the held block totals what the captain still holds: 100 open plus 50 disputed');

SELECT is((SELECT count(*)::integer FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'pending') e
            WHERE (e ->> 'order_id')::uuid = (SELECT waived_o FROM _t_waived)),
  0, 'a waived obligation is not in the held block: the shop wrote that debt off');

SELECT is((SELECT count(*)::integer FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'pending') e
            WHERE (e ->> 'order_id')::uuid = (SELECT disputed_o FROM _t_waived)),
  1, 'a disputed obligation stays in the held block: the captain still has that money');

SELECT is((SELECT count(*)::integer FROM jsonb_array_elements(public.merchant_receipts(NULL, NULL, NULL) -> 'pending') e
            WHERE (e ->> 'order_id')::uuid = (SELECT open_o FROM _t_waived)),
  1, 'an open obligation stays in the held block');

SELECT is((public.merchant_receipts(NULL, NULL, NULL) ->> 'count')::integer, 0,
  'a waived obligation is not a receipt either: nothing here was handed over');

SELECT is(public.merchant_receipts(NULL, NULL, NULL) ->> 'total', NULL::text,
  'and the total stays empty rather than claiming a waived 70 arrived');

SELECT * FROM finish();
ROLLBACK;
