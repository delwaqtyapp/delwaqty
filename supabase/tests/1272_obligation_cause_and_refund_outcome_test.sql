-- 1272_obligation_cause_and_refund_outcome_test.sql
--
-- What this file asserts, in the order the money moves:
--
--   birth      a cash order that reaches 'delivered' gets a goods obligation stamped
--              'delivered'; a cancelled order carrying a customer_refused incident gets
--              none, because the settlement returns at its status guard. The pair is the
--              point: the second assertion fails the day someone makes a refusal settle.
--   refund     a refund credit does NOT waive the obligation. The debt is real - the goods
--              left the shop with the captain - and this file only changes what the
--              reminder says about it.
--   reminder   the refunded sentence appears for a refunded row with a recorded cause, and
--              only then: not for a legacy NULL cause, and not for a row whose order says
--              'refunded' with no credit behind it, because that flag is not evidence the
--              customer was paid.
--   the second credit shape   an approved refund request writes its credit against the
--              REQUEST id, and the reminder has to count it, or a refunded order would
--              look unrefunded.
--
-- Every assertion is a fact about one row, so nothing here ages with the clock.
--
-- NOT EXECUTED when written: this environment has no PostgreSQL server, so CI's pgTAP job
-- is this file's first run.

BEGIN;
SELECT plan(11);

-- ── fixture ───────────────────────────────────────────────────────────────
SET LOCAL session_replication_role = replica;

INSERT INTO public.users(id, email, full_name, role, user_type) VALUES
  ('00000000-0000-0000-0000-0000000000c1','cause@x.test','Customer one','customer','customer'),
  ('00000000-0000-0000-0000-0000000000d1','cause-driver@x.test','Driver one','driver','driver');

INSERT INTO public.drivers(id, user_id, full_name)
VALUES ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000d1','Driver one');

INSERT INTO public.merchants(id, owner_user_id, name, type, settlement_model)
VALUES ('00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000c1','Shop one','food','platform');

INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount, stock_decremented, created_at)
VALUES
  ('00000000-0000-0000-0000-0000000000b1','00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000e1','delivered','paid','cash',40,0,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b2','00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000e1','delivered','paid','cash',40,0,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b3','00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000e1','delivered','paid','cash',40,0,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b4','00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000e1','delivered','refunded','cash',40,0,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b5','00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000e1','cancelled','paid','cash',40,0,40,true, now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000000b6','00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000e1','delivered','refunded','cash',40,0,40,true, now() - interval '3 days');

-- 708's gate returns for a cash order with no collection stamp, so every fixture order
-- carries one. Without it the settlement below returns silently and both birth assertions
-- pass for the wrong reason - and the cancelled order would be refused by the cash gate
-- instead of by the status guard, which is the thing that case exists to pin.
UPDATE public.orders SET cash_collected_at = now() - interval '3 days'
 WHERE payment_method = 'cash';

-- A ride, because delivery_incidents.ride_id is NOT NULL with an FK to rides: production
-- cannot record an incident for a ride that does not exist, so the fixture must not invent
-- one either. The first version of this file passed gen_random_uuid() here and died on
-- delivery_incidents_ride_id_fkey at the incident insert, before any later case ran.
INSERT INTO public.rides(id, rider_id, driver_id, order_id, status,
                         pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
VALUES ('00000000-0000-0000-0000-0000000000f1','00000000-0000-0000-0000-0000000000c1',
        '00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b5',
        'cancelled', 30.04440000, 31.23570000, 30.06260000, 31.24970000);

SET LOCAL session_replication_role = origin;

-- ── birth: a delivered cash order settles, a refused one never does ───────
SELECT public._record_order_settlement('00000000-0000-0000-0000-0000000000b1');

SELECT ok(EXISTS (SELECT 1 FROM public.driver_obligations
                   WHERE order_id = '00000000-0000-0000-0000-0000000000b1' AND kind = 'goods'),
          'birth: a cash order that reached delivered carries a goods obligation');

SELECT is((SELECT cause FROM public.driver_obligations
            WHERE order_id = '00000000-0000-0000-0000-0000000000b1' AND kind = 'goods'),
          'delivered',
          'birth: the obligation is stamped delivered, because the goods left the shop with the captain');

-- The refusal: 849 cancels the order and never marks it delivered, so this order is the
-- shape a refused delivery actually has. The settlement returns at its status guard before
-- it ever looks at the merchant, so nothing is created.
INSERT INTO public.delivery_incidents(ride_id, order_id, reporter_user_id, reporter_role, kind)
VALUES ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000b5',
        '00000000-0000-0000-0000-0000000000d1', 'driver', 'customer_refused');

SELECT public._record_order_settlement('00000000-0000-0000-0000-0000000000b5');

SELECT ok(NOT EXISTS (SELECT 1 FROM public.driver_obligations
                       WHERE order_id = '00000000-0000-0000-0000-0000000000b5'),
          'birth: a cancelled order carrying a customer_refused incident carries no captain obligation at all');

-- ── a refund does not waive the debt ─────────────────────────────────────
INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
VALUES
  ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b2','00000000-0000-0000-0000-0000000000a1','goods',40,'merchant', now() - interval '1 day'),
  ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b3','00000000-0000-0000-0000-0000000000a1','goods',40,'merchant', now() - interval '1 day'),
  ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b4','00000000-0000-0000-0000-0000000000a1','goods',40,'merchant', now() - interval '1 day'),
  ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000b6','00000000-0000-0000-0000-0000000000a1','goods',40,'merchant', now() - interval '1 day'),
  ('00000000-0000-0000-0000-0000000000e1', NULL, '00000000-0000-0000-0000-0000000000a1','commission',5,'platform', now() - interval '1 day');

-- b3 is a row from before this migration: the cause was never recorded, and this file does
-- not backfill it.
UPDATE public.driver_obligations SET cause = NULL
 WHERE order_id = '00000000-0000-0000-0000-0000000000b3';

INSERT INTO public.wallet_transactions(type, amount, reference_type, reference_id, balance_after, user_id)
VALUES
  ('credit', 40, 'refund', '00000000-0000-0000-0000-0000000000b2', 40, '00000000-0000-0000-0000-0000000000c1'),
  ('credit', 40, 'refund', '00000000-0000-0000-0000-0000000000b3', 80, '00000000-0000-0000-0000-0000000000c1');

UPDATE public.orders SET payment_status = 'refunded'
 WHERE id IN ('00000000-0000-0000-0000-0000000000b2','00000000-0000-0000-0000-0000000000b3');

SELECT is((SELECT status FROM public.driver_obligations
            WHERE order_id = '00000000-0000-0000-0000-0000000000b2'),
          'open',
          'a refund on a delivered order leaves the captain owing: the goods left the shop with him');

SELECT is((SELECT cause FROM public.driver_obligations
            WHERE order_id = '00000000-0000-0000-0000-0000000000b3'),
          NULL::text,
          'a cause that predates this file stays unknown - nothing invents one');

SELECT is((SELECT cause FROM public.driver_obligations
            WHERE kind = 'commission' AND order_id IS NULL),
          NULL::text,
          'the default leaves every other kind alone: a commission obligation keeps a NULL cause');

-- ── the second credit shape: an approved refund request ──────────────────
-- 457:167 sets payment_status = 'refunded' for an approved request, and the credit behind
-- it is written with reference_type = 'refund_request' whose reference_id is the REQUEST,
-- not the order. 1234's _order_refund_credited counts both shapes (1234:85-95).
INSERT INTO public.refund_requests(id, order_id, user_id, amount, reason_code, status)
VALUES ('00000000-0000-0000-0000-0000000000f1','00000000-0000-0000-0000-0000000000b6',
        '00000000-0000-0000-0000-0000000000c1', 40, 'missing_item', 'approved');

INSERT INTO public.wallet_transactions(type, amount, reference_type, reference_id, balance_after, user_id)
VALUES ('credit', 40, 'refund_request', '00000000-0000-0000-0000-0000000000f1', 120,
        '00000000-0000-0000-0000-0000000000c1');

-- ── the reminder says why, and only when it knows why ────────────────────
-- Five overdue rows, one sweep: b2 refunded with a credit and a recorded cause, b3
-- refunded with a credit but no recorded cause, b4 flagged refunded with NO credit behind
-- it, b6 refunded through the request path, and the commission row that is none of these.
SELECT ok(public._obligation_reminder_sweep() >= 4,
          'the sweep reminds about the overdue obligations');

SELECT ok((SELECT body FROM public.notifications
            WHERE data->>'obligation_id' = (SELECT id::text FROM public.driver_obligations
                                             WHERE order_id = '00000000-0000-0000-0000-0000000000b2'))
          LIKE '%بس البضاعة خرجت معاك ومحدش دفعها للتاجر — عشان كده المبلغ لسه عليك.%',
          'the reminder tells a refunded captain the customer was refunded and why he still owes');

SELECT ok((SELECT body FROM public.notifications
            WHERE data->>'obligation_id' = (SELECT id::text FROM public.driver_obligations
                                             WHERE order_id = '00000000-0000-0000-0000-0000000000b3'))
          NOT LIKE '%بس البضاعة خرجت معاك ومحدش دفعها للتاجر — عشان كده المبلغ لسه عليك.%',
          'an unknown cause keeps the ordinary text: the platform does not know why that order was refunded');

SELECT ok((SELECT body FROM public.notifications
            WHERE data->>'obligation_id' = (SELECT id::text FROM public.driver_obligations
                                             WHERE order_id = '00000000-0000-0000-0000-0000000000b4'))
          NOT LIKE '%بس البضاعة خرجت معاك ومحدش دفعها للتاجر — عشان كده المبلغ لسه عليك.%',
          'a payment_status of refunded with no credit behind it is not a refund: the row keeps the ordinary text');

SELECT ok((SELECT body FROM public.notifications
            WHERE data->>'obligation_id' = (SELECT id::text FROM public.driver_obligations
                                             WHERE order_id = '00000000-0000-0000-0000-0000000000b6'))
          LIKE '%بس البضاعة خرجت معاك ومحدش دفعها للتاجر — عشان كده المبلغ لسه عليك.%',
          'a refund approved through the refund-request path counts: its credit names the request, not the order');

SELECT * FROM finish();
ROLLBACK;
