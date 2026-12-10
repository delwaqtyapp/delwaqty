-- 1256_commission_arbiter_test.sql
--
-- 1256 replaced driver_obligations_order_kind_uidx with a partial index that
-- also requires status = 'open'. Three facts follow, and all of them are
-- measured against the installed schema rather than read out of a body:
--
--   A. a cash order with a driver commission rate present settles through
--      _record_order_settlement without raising. This is the case a reviewer
--      said would fail with 42P10 the first time the commission branch ran.
--      That branch no longer exists (749 removed the commission obligation),
--      so the case is kept as the one that would catch a replacement insert.
--   B. arbiter inference runs one way only: the statement's predicate has to
--      imply the index predicate. A clause written against the pre-1256 index
--      (ride_id IS NULL AND order_id IS NOT NULL) does NOT infer the new,
--      stronger predicate and raises 42P10 - and neither does the weaker
--      clause (order_id IS NOT NULL) that several other ledgers use. This was
--      measured on CI, not assumed: the first version of this file asserted
--      the opposite and came back 42P10.
--   C. the predicate 1256 writes, which is the index predicate exactly,
--      inserts cleanly. Together with B that is the whole contract: on this
--      table, an upsert either spells the index predicate or fails loudly.
--
-- The two assertions on platform_commissions and driver_obligations are what
-- make A mean something: the driver commission row proves the rate was present
-- and the commission was above zero, which is the condition the removed
-- branch tested, so the case would have entered it.
--
-- Agent: money chain

BEGIN;
SELECT plan(10);

-- ── fixture: actors, one merchant, one captain, one rate ──────────────────
INSERT INTO auth.users (id, email) VALUES
  ('1256c000-0000-0000-0000-000000000001','1256-customer@example.test'),
  ('1256c000-0000-0000-0000-000000000002','1256-merchant@example.test'),
  ('1256c000-0000-0000-0000-000000000003','1256-captain@example.test')
ON CONFLICT DO NOTHING;

INSERT INTO public.users (id, email, full_name, role, user_type) VALUES
  ('1256c000-0000-0000-0000-000000000001','1256-customer@example.test','1256 customer','customer','customer'),
  ('1256c000-0000-0000-0000-000000000002','1256-merchant@example.test','1256 merchant owner','customer','customer'),
  ('1256c000-0000-0000-0000-000000000003','1256-captain@example.test','1256 captain','customer','customer')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, user_type = EXCLUDED.user_type, email = EXCLUDED.email;

INSERT INTO public.merchants (id, owner_user_id, name, delivery_fee, min_order, status, is_open)
VALUES ('1256b000-0000-0000-0000-000000000001','1256c000-0000-0000-0000-000000000002','1256 merchant',15,20,'active',true)
ON CONFLICT (id) DO UPDATE SET status = 'active', is_open = true;

INSERT INTO public.drivers (id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
VALUES ('1256d000-0000-0000-0000-000000000001','1256c000-0000-0000-0000-000000000003','1256 captain','approved',true,true,true)
ON CONFLICT (id) DO UPDATE SET status = 'approved', is_verified = true, is_active = true;

-- An 'account' rule is the most specific kind get_commission_rate reads, so
-- these two win over the account_type defaults the CI seed installs and the
-- settlement cannot fail for a missing-rate reason and look like a pass.
INSERT INTO public.commission_rules (entity_type, entity_key, rate, currency, effective_from, is_active, description)
VALUES
  ('account','1256c000-0000-0000-0000-000000000003',10,'EGP',CURRENT_DATE - 30,true,'1256 probe: driver rate'),
  ('account','1256c000-0000-0000-0000-000000000002', 3,'EGP',CURRENT_DATE - 30,true,'1256 probe: merchant rate')
ON CONFLICT DO NOTHING;

INSERT INTO public.orders (id, user_id, merchant_id, merchant_name, driver_id, status,
                           payment_status, payment_method, subtotal, delivery_fee, total_amount)
VALUES ('1256e000-0000-0000-0000-000000000001','1256c000-0000-0000-0000-000000000001',
        '1256b000-0000-0000-0000-000000000001','1256 merchant',
        '1256d000-0000-0000-0000-000000000001','delivering','pending','cash',100,20,120),
       -- the probe's own order, so the upsert cases can never fail on the FK to
       -- orders: a clause that infers an arbiter has to reach the insert, and the
       -- first version of this file proved the point by dying on 23503 instead.
       ('1256e000-0000-0000-0000-000000000002','1256c000-0000-0000-0000-000000000001',
        '1256b000-0000-0000-0000-000000000001','1256 merchant',
        NULL,'pending','pending','cash',100,20,120);

-- ── A. the case the reviewer described: cash, rate present, settles ───────
UPDATE public.orders SET status = 'delivered' WHERE id = '1256e000-0000-0000-0000-000000000001';

SELECT lives_ok(
  $sql$UPDATE public.orders SET cash_collected_at = now()
        WHERE id = '1256e000-0000-0000-0000-000000000001'$sql$,
  'A: a cash order with a driver commission rate present settles without raising');

SELECT is(
  (SELECT count(*)::int FROM public.driver_obligations
    WHERE order_id = '1256e000-0000-0000-0000-000000000001' AND kind = 'goods'),
  1, 'A: the goods obligation lands once');

SELECT is(
  (SELECT amount FROM public.driver_obligations
    WHERE order_id = '1256e000-0000-0000-0000-000000000001' AND kind = 'goods'),
  100.00::numeric, 'A: the goods obligation is the goods subtotal');

SELECT is(
  (SELECT commission_amount FROM public.platform_commissions
    WHERE reference_id = '1256e000-0000-0000-0000-000000000001'
      AND reference_type = 'order_driver'),
  2.00::numeric,
  'A: the driver rate was present and the commission was above zero (10% of the 20.00 fee)');

SELECT is(
  (SELECT count(*)::int FROM public.driver_obligations
    WHERE order_id = '1256e000-0000-0000-0000-000000000001' AND kind = 'commission'),
  0, 'A: no commission obligation row (749 removed that branch)');

-- ── B. inference runs statement => index, so old clauses raise ────────────
SELECT throws_ok(
  $sql$INSERT INTO public.driver_obligations
         (driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to, due_at)
       VALUES ('1256d000-0000-0000-0000-000000000001', NULL,
               '1256e000-0000-0000-0000-000000000002', NULL, 'commission', 2, 'EGP', 'platform',
               now() + interval '1 hour')
       ON CONFLICT (order_id, kind) WHERE ride_id IS NULL AND order_id IS NOT NULL DO NOTHING$sql$,
  '42P10',
  'there is no unique or exclusion constraint matching the ON CONFLICT specification',
  'B: the pre-1256 clause does not infer the status-aware partial index');

SELECT throws_ok(
  $sql$INSERT INTO public.driver_obligations
         (driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to, due_at)
       VALUES ('1256d000-0000-0000-0000-000000000001', NULL,
               '1256e000-0000-0000-0000-000000000002', NULL, 'commission', 2, 'EGP', 'platform',
               now() + interval '1 hour')
       ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING$sql$,
  '42P10',
  'there is no unique or exclusion constraint matching the ON CONFLICT specification',
  'B: the weaker order_id-only clause does not infer it either');

SELECT is(
  (SELECT count(*)::int FROM public.driver_obligations
    WHERE order_id = '1256e000-0000-0000-0000-000000000002'),
  0, 'B: neither refused insert left a row behind');

-- ── C. the predicate 1256 writes is the one that works ───────────────────
SELECT lives_ok(
  $sql$INSERT INTO public.driver_obligations
         (driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to, due_at)
       VALUES ('1256d000-0000-0000-0000-000000000001', NULL,
               '1256e000-0000-0000-0000-000000000002', NULL, 'commission', 2, 'EGP', 'platform',
               now() + interval '1 hour')
       ON CONFLICT (order_id, kind)
         WHERE ride_id IS NULL AND order_id IS NOT NULL AND status = 'open' DO NOTHING$sql$,
  'C: the index predicate spelled out inserts cleanly');

SELECT is(
  (SELECT count(*)::int FROM public.driver_obligations
    WHERE order_id = '1256e000-0000-0000-0000-000000000002'),
  1, 'C: the row landed');

SELECT * FROM finish();
ROLLBACK;
