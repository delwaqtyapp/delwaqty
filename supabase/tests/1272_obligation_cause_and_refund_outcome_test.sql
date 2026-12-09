-- 1272_obligation_cause_and_refund_outcome_test.sql
--
-- Three refunded orders must end three different ways. A test that only proved a row
-- can be updated would pass on a mapping that waives everything, so each case below
-- starts from the same obligation and differs only in what the platform knows:
--
--   case 1  the captain reported the customer refused (849's delivery_incidents row)
--           -> the refund WAIVES the debt.
--   case 2  the goods left the shop and nobody reported a refusal
--           -> the refund leaves the debt owing.
--   case 3  no cause recorded, which is every row that predates this migration
--           -> the refund touches nothing.
--   case 4  the customer refused BEFORE the obligation existed, which is the order the
--           row 1256 carries is born in
--           -> the obligation is born refused, and the refund WAIVES it.
--
-- Plus two that keep the mechanism honest: a refund flag with no credit behind it
-- resolves nothing (1234's cancel sets payment_status without always paying), and the
-- reminder text differs only for the case that has a cause and a refund.
--
-- Every assertion is a fact about one row, so nothing here ages with the clock.
--
-- NOT EXECUTED when written: this environment has no PostgreSQL server, so CI's pgTAP
-- job is this file's first run.

BEGIN;
SELECT plan(14);

-- ── fixture ───────────────────────────────────────────────────────────────
-- The reference rows are seeded with triggers off so no unrelated trigger fires; the
-- obligations themselves are inserted with triggers on, because the cause they get at
-- birth is one of the things under test.
SET LOCAL session_replication_role = replica;

INSERT INTO public.users(id, email, full_name, role, user_type) VALUES
  ('00000000-0000-0000-0000-0000000000c1','case1@x.test','Customer one','customer','customer'),
  ('00000000-0000-0000-0000-0000000000c2','case2@x.test','Customer two','customer','customer'),
  ('00000000-0000-0000-0000-0000000000d1','driver1@x.test','Driver one','driver','driver');

INSERT INTO public.drivers(id, user_id, full_name)
VALUES ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000d1','Driver one');

INSERT INTO public.orders(id, user_id, status, payment_status, payment_method, subtotal, total_amount, stock_decremented, created_at)
VALUES
  ('00000000-0000-0000-0000-0000000000b1','00000000-0000-0000-0000-0000000000c1','delivered','paid','cash',40,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b2','00000000-0000-0000-0000-0000000000c1','delivered','paid','cash',40,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b3','00000000-0000-0000-0000-0000000000c2','delivered','paid','cash',40,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b4','00000000-0000-0000-0000-0000000000c1','delivered','paid','cash',40,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b5','00000000-0000-0000-0000-0000000000c1','delivered','paid','cash',40,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b6','00000000-0000-0000-0000-0000000000c1','delivered','paid','cash',40,40,true, now() - interval '3 days');

SET LOCAL session_replication_role = origin;

-- ── case 1: the customer refused at the door ──────────────────────────────
INSERT INTO public.driver_obligations(driver_id, order_id, kind, amount, owed_to, due_at)
VALUES ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b1','goods',40,'merchant', now() + interval '2 hours');

SELECT is((SELECT cause FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b1'),
          'delivered',
          'a goods obligation on an order is born delivered: the goods left the shop with the captain');

INSERT INTO public.delivery_incidents(ride_id, order_id, reporter_user_id, reporter_role, kind)
VALUES (gen_random_uuid(), '00000000-0000-0000-0000-0000000000b1',
        '00000000-0000-0000-0000-0000000000d1', 'driver', 'customer_refused');

SELECT is((SELECT cause FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b1'),
          'customer_refused',
          '849''s incident row is what records the cause as the customer, and it lands on the open obligation');

INSERT INTO public.wallet_transactions(type, amount, reference_type, reference_id, balance_after, user_id)
VALUES ('credit', 40, 'refund', '00000000-0000-0000-0000-0000000000b1', 40,
        '00000000-0000-0000-0000-0000000000c1');
UPDATE public.orders SET payment_status = 'refunded' WHERE id = '00000000-0000-0000-0000-0000000000b1';

SELECT is((SELECT status FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b1'),
          'waived',
          'case 1: a refunded order the customer refused stops owing the captain');
SELECT is((SELECT settled_via FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b1'),
          'refund: customer refused the delivery',
          'case 1: the row records why it was waived');

-- ── case 2: the goods left the shop, nobody reported a refusal ────────────
INSERT INTO public.driver_obligations(driver_id, order_id, kind, amount, owed_to, due_at)
VALUES ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b2','goods',40,'merchant', now() - interval '1 day');

INSERT INTO public.wallet_transactions(type, amount, reference_type, reference_id, balance_after, user_id)
VALUES ('credit', 40, 'refund', '00000000-0000-0000-0000-0000000000b2', 80,
        '00000000-0000-0000-0000-0000000000c1');
UPDATE public.orders SET payment_status = 'refunded' WHERE id = '00000000-0000-0000-0000-0000000000b2';

SELECT is((SELECT status FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b2'),
          'open',
          'case 2: a refunded order whose goods went out with the captain still owes');
SELECT is((SELECT cause FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b2'),
          'delivered',
          'case 2: the cause is still the one the obligation was born with');

-- ── case 3: no cause, which is every row that predates this migration ─────
INSERT INTO public.driver_obligations(driver_id, order_id, kind, amount, owed_to, due_at)
VALUES ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b3','goods',40,'merchant', now() + interval '2 hours');
-- A row from before this migration: the cause was never recorded and this file does
-- not backfill it.
UPDATE public.driver_obligations SET cause = NULL WHERE order_id = '00000000-0000-0000-0000-0000000000b3';

INSERT INTO public.wallet_transactions(type, amount, reference_type, reference_id, balance_after, user_id)
VALUES ('credit', 40, 'refund', '00000000-0000-0000-0000-0000000000b3', 120,
        '00000000-0000-0000-0000-0000000000c2');
UPDATE public.orders SET payment_status = 'refunded' WHERE id = '00000000-0000-0000-0000-0000000000b3';

SELECT is((SELECT cause FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b3'),
          NULL::text,
          'case 3: an unknown cause stays unknown - nothing invents one');
SELECT is((SELECT status FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b3'),
          'open',
          'case 3: a refund on an unknown cause leaves the obligation exactly as it was');

-- ── case 4: the refusal is already on record when the row is born ─────────
-- This is the order the row 1256 carries is actually born in. 1256's stop-remittance
-- path settles the original obligation for the cash that arrived and inserts a NEW
-- goods obligation for the shortfall (1256:173) with no cause in its column list. The
-- captain's refusal report has usually landed before that insert, so nothing in an
-- AFTER INSERT trigger on delivery_incidents can ever reach this row: the incident is
-- already there and the row comes after it. If the cause were only carried by that
-- trigger, this row would be born 'delivered', the waiver would never match it, and
-- the reminder would tell the captain the goods left with him on the delivery the
-- customer refused.
INSERT INTO public.delivery_incidents(ride_id, order_id, reporter_user_id, reporter_role, kind)
VALUES (gen_random_uuid(), '00000000-0000-0000-0000-0000000000b6',
        '00000000-0000-0000-0000-0000000000d1', 'driver', 'customer_refused');

-- 1256's insert, column for column: no cause.
INSERT INTO public.driver_obligations(driver_id, order_id, kind, amount, owed_to, due_at)
VALUES ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b6','goods',40,'merchant', now() + interval '24 hours');

SELECT is((SELECT cause FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b6'),
          'customer_refused',
          'case 4: a goods obligation born after the refusal is born refused, without waiting for a trigger that has already fired');

INSERT INTO public.wallet_transactions(type, amount, reference_type, reference_id, balance_after, user_id)
VALUES ('credit', 40, 'refund', '00000000-0000-0000-0000-0000000000b6', 160,
        '00000000-0000-0000-0000-0000000000c1');
UPDATE public.orders SET payment_status = 'refunded' WHERE id = '00000000-0000-0000-0000-0000000000b6';

SELECT is((SELECT status FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b6'),
          'waived',
          'case 4: the carried shortfall on a refused delivery stops owing the captain when the order is refunded');

-- ── the refund flag alone resolves nothing ────────────────────────────────
INSERT INTO public.driver_obligations(driver_id, order_id, kind, amount, owed_to, due_at)
VALUES ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b4','goods',40,'merchant', now() + interval '2 hours');
INSERT INTO public.delivery_incidents(ride_id, order_id, reporter_user_id, reporter_role, kind)
VALUES (gen_random_uuid(), '00000000-0000-0000-0000-0000000000b4',
        '00000000-0000-0000-0000-0000000000d1', 'driver', 'customer_refused');
-- No wallet credit: this is the shape 1234's cancel leaves when the credit was skipped.
UPDATE public.orders SET payment_status = 'refunded' WHERE id = '00000000-0000-0000-0000-0000000000b4';

SELECT is((SELECT status FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b4'),
          'open',
          'a refunded flag with no refund credit behind it resolves nothing');

-- ── the reminder says why, and only when it knows why ─────────────────────
-- b2 is refunded with a surviving debt; b5 is an ordinary overdue obligation that was
-- never refunded. Both are overdue, so one sweep produces both texts.
INSERT INTO public.driver_obligations(driver_id, order_id, kind, amount, owed_to, due_at)
VALUES ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b5','goods',40,'merchant', now() - interval '1 day');

SELECT ok(public._obligation_reminder_sweep() >= 2,
          'the sweep reminds about both overdue obligations');

SELECT ok((SELECT body FROM public.notifications
            WHERE data->>'obligation_id' = (SELECT id::text FROM public.driver_obligations
                                             WHERE order_id = '00000000-0000-0000-0000-0000000000b2'))
          LIKE '%محدش دفعها للتاجر%',
          'case 2: the reminder says the customer was refunded and why the captain still owes');

SELECT ok((SELECT body FROM public.notifications
            WHERE data->>'obligation_id' = (SELECT id::text FROM public.driver_obligations
                                             WHERE order_id = '00000000-0000-0000-0000-0000000000b5'))
          NOT LIKE '%محدش دفعها للتاجر%',
          'an ordinary overdue obligation keeps the ordinary text');

SELECT * FROM finish();
ROLLBACK;
