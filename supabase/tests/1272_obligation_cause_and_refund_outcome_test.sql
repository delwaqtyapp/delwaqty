-- 1272_obligation_cause_and_refund_outcome_test.sql
--
-- The refund has two outcomes, and the cases below are worth describing as branches
-- rather than as a count: a mapping that waived everything, or waived nothing, would
-- still pass a test that only proved a row can be updated.
--
--   the WAIVE branch    case 1  the customer refused before the refund (849's
--                              delivery_incidents row)
--                       case 4  the customer refused before the obligation existed,
--                              which is the order the row 1256 carries is born in
--                       case 6  the refund was approved through the refund-request
--                              path, whose credit carries the other reference type
--   the LEAVE-ALONE     case 2  the goods left the shop, nobody reported a refusal
--   branch              case 3  no cause recorded, which is every row predating this
--                              migration
--                       (cases 2 and 3 are two values through the same WHERE clause,
--                       not two branches)
--   the GAP             case 5  the refund was recorded BEFORE the refusal. Nothing
--                              waives this row - the two triggers meet in one order
--                              only - so what is asserted is that the reminder does not
--                              bill him for the delivery the customer refused.
--
-- Plus the refund flag with no credit behind it (1234's cancel sets payment_status
-- without always paying), and the reminder text for each shape.
--
-- Every assertion is a fact about one row, so nothing here ages with the clock.
--
-- NOT EXECUTED when written: this environment has no PostgreSQL server, so CI's pgTAP
-- job is this file's first run.

BEGIN;
SELECT plan(20);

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
  ('00000000-0000-0000-0000-0000000000b6','00000000-0000-0000-0000-0000000000c1','delivered','paid','cash',40,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b7','00000000-0000-0000-0000-0000000000c1','delivered','paid','cash',40,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b8','00000000-0000-0000-0000-0000000000c1','delivered','paid','cash',40,40,true, now() - interval '3 days');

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

-- ── case 5: the refund is recorded before the captain reports the refusal ─
-- The two triggers meet in one order only. The refund trigger waives rows that already
-- carry 'customer_refused'; the incident trigger sets the cause on rows that already
-- exist. A refund recorded first therefore leaves the row open with a refund behind it
-- and the refusal stamped on afterwards, and nothing waives it. That gap is the rule's,
-- not this test's to close: what is asserted here is that the row is not billed as an
-- ordinary unpaid debt, because the reminder is the only thing between the captain and
-- the wrong words.
INSERT INTO public.driver_obligations(driver_id, order_id, kind, amount, owed_to, due_at)
VALUES ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b7','goods',40,'merchant', now() - interval '1 day');

INSERT INTO public.wallet_transactions(type, amount, reference_type, reference_id, balance_after, user_id)
VALUES ('credit', 40, 'refund', '00000000-0000-0000-0000-0000000000b7', 200,
        '00000000-0000-0000-0000-0000000000c1');
UPDATE public.orders SET payment_status = 'refunded' WHERE id = '00000000-0000-0000-0000-0000000000b7';

INSERT INTO public.delivery_incidents(ride_id, order_id, reporter_user_id, reporter_role, kind)
VALUES (gen_random_uuid(), '00000000-0000-0000-0000-0000000000b7',
        '00000000-0000-0000-0000-0000000000d1', 'driver', 'customer_refused');

SELECT is((SELECT cause FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b7'),
          'customer_refused',
          'case 5: a refusal reported after the refund still lands on the open obligation');
SELECT is((SELECT status FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b7'),
          'open',
          'case 5: the refund ran before the cause existed, so nothing waived it - the gap the reminder has to survive');

-- ── case 6: the refund credit carries the other reference type ────────────
-- An approved refund request sets payment_status = 'refunded' (457:167) and the credit
-- behind it is written with reference_type = 'refund_request' whose reference_id is the
-- REQUEST, not the order. 1234's _order_refund_credited counts both shapes (1234:85-95),
-- and so must this, or a refused delivery refunded through the request path resolves
-- nothing. This case is what makes that predicate a fact rather than a reading.
INSERT INTO public.refund_requests(id, order_id, user_id, amount, reason_code, status)
VALUES ('00000000-0000-0000-0000-0000000000f1','00000000-0000-0000-0000-0000000000b8',
        '00000000-0000-0000-0000-0000000000c1', 40, 'missing_item', 'approved');

INSERT INTO public.driver_obligations(driver_id, order_id, kind, amount, owed_to, due_at)
VALUES ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b8','goods',40,'merchant', now() + interval '2 hours');
INSERT INTO public.delivery_incidents(ride_id, order_id, reporter_user_id, reporter_role, kind)
VALUES (gen_random_uuid(), '00000000-0000-0000-0000-0000000000b8',
        '00000000-0000-0000-0000-0000000000d1', 'driver', 'customer_refused');

INSERT INTO public.wallet_transactions(type, amount, reference_type, reference_id, balance_after, user_id)
VALUES ('credit', 40, 'refund_request', '00000000-0000-0000-0000-0000000000f1', 240,
        '00000000-0000-0000-0000-0000000000c1');
UPDATE public.orders SET payment_status = 'refunded' WHERE id = '00000000-0000-0000-0000-0000000000b8';

SELECT is((SELECT status FROM public.driver_obligations WHERE order_id = '00000000-0000-0000-0000-0000000000b8'),
          'waived',
          'case 6: a refund approved through the request path waives a refused delivery too');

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
-- Three overdue rows, one sweep, three texts: b2 is a delivered order refunded with a
-- surviving debt, b7 is a refused order refunded before the refusal was reported, and b5
-- is an ordinary overdue obligation that was never refunded. Each assertion is on the
-- row's own notification, so none of them depends on the order the sweep visits them in.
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
                                             WHERE order_id = '00000000-0000-0000-0000-0000000000b2'))
          NOT LIKE '%والبضاعة رجعت للتاجر%',
          'case 2: a delivered obligation is not sent the refused wording, so the two branches cannot collapse into one');

SELECT ok((SELECT body FROM public.notifications
            WHERE data->>'obligation_id' = (SELECT id::text FROM public.driver_obligations
                                             WHERE order_id = '00000000-0000-0000-0000-0000000000b5'))
          NOT LIKE '%محدش دفعها للتاجر%',
          'an ordinary overdue obligation keeps the ordinary text');

SELECT ok((SELECT body FROM public.notifications
            WHERE data->>'obligation_id' = (SELECT id::text FROM public.driver_obligations
                                             WHERE order_id = '00000000-0000-0000-0000-0000000000b7'))
          LIKE '%والبضاعة رجعت للتاجر%',
          'case 5: the refused delivery that survived the refund is told the goods went back to the merchant');

SELECT ok((SELECT body FROM public.notifications
            WHERE data->>'obligation_id' = (SELECT id::text FROM public.driver_obligations
                                             WHERE order_id = '00000000-0000-0000-0000-0000000000b7'))
          NOT LIKE '%محدش دفعها للتاجر%',
          'case 5: the refused row never gets the delivered wording, which would be false about the goods');

SELECT * FROM finish();
ROLLBACK;
