-- Run after 976. Fixtures rolled back. pgTAP, 14 assertions.
--   A  both trigger functions and both triggers are installed, and the orders-side
--      one is AFTER - a BEFORE trigger there would be undone by the payment row's
--      own BEFORE trigger and the follow would silently do nothing
--   B  a payment row takes its merchant from the order, including when the writer
--      passes NULL
--   C  an order with no merchant cannot carry a direct payment
--   D  moving the order's merchant moves the payment row
--   E  a direct UPDATE of the payment row's merchant snaps back
--   F  clearing the merchant of an order that has a payment row is refused; on an
--      order with no payment row it is allowed
--   G  the two groupings 919 and 851 use now agree for that order
BEGIN;

SELECT plan(14);

-- ---------------------------------------------------------------- fixtures --
CREATE TEMP TABLE t976 AS
SELECT gen_random_uuid() AS m1, gen_random_uuid() AS m2,
       gen_random_uuid() AS o_paid, gen_random_uuid() AS o_fill,
       gen_random_uuid() AS o_nomerchant, gen_random_uuid() AS o_clear;

INSERT INTO public.merchants (id, name, status)
  SELECT m1, 'zz976 merchant one', 'pending' FROM t976;
INSERT INTO public.merchants (id, name, status)
  SELECT m2, 'zz976 merchant two', 'pending' FROM t976;

-- The smallest order the check constraints allow. source defaults to 'app'.
INSERT INTO public.orders (id, merchant_id, status, payment_status, payment_method,
                           subtotal, total_amount, stock_decremented,
                           delivery_price_status, platform_credit_applied)
  SELECT o_paid, m1, 'pending', 'unpaid', 'instapay', 10, 10, false, 'agreed', 0 FROM t976;
INSERT INTO public.orders (id, merchant_id, status, payment_status, payment_method,
                           subtotal, total_amount, stock_decremented,
                           delivery_price_status, platform_credit_applied)
  SELECT o_fill, m1, 'pending', 'unpaid', 'instapay', 10, 10, false, 'agreed', 0 FROM t976;
INSERT INTO public.orders (id, merchant_id, status, payment_status, payment_method,
                           subtotal, total_amount, stock_decremented,
                           delivery_price_status, platform_credit_applied)
  SELECT o_nomerchant, NULL, 'pending', 'unpaid', 'instapay', 10, 10, false, 'agreed', 0 FROM t976;
INSERT INTO public.orders (id, merchant_id, status, payment_status, payment_method,
                           subtotal, total_amount, stock_decremented,
                           delivery_price_status, platform_credit_applied)
  SELECT o_clear, m1, 'pending', 'unpaid', 'instapay', 10, 10, false, 'agreed', 0 FROM t976;

-- ---------------------------------------------------------------- A ---------
SELECT ok(to_regprocedure('public._trg_direct_payment_follows_order()') IS NOT NULL
          AND to_regprocedure('public._trg_order_merchant_moves_payment()') IS NOT NULL,
  '976A: both trigger functions exist');
SELECT ok((SELECT count(*) FROM pg_trigger
            WHERE tgname IN ('order_direct_payments_follow_order','orders_merchant_moves_direct_payment')
              AND NOT tgisinternal AND tgenabled = 'O') = 2,
  '976A2: both triggers are installed and enabled');
SELECT ok((SELECT (tgtype & 2) = 0 FROM pg_trigger WHERE tgname = 'orders_merchant_moves_direct_payment'),
  '976A3: the orders-side trigger is AFTER, not BEFORE - BEFORE would be silently undone by the payment row''s own trigger');

-- ---------------------------------------------------------------- B ---------
SELECT lives_ok(
  format($t$ INSERT INTO public.order_direct_payments (order_id, merchant_id, method_kind, payee_snapshot, agreed_total)
              VALUES (%L, %L, 'instapay', 'zz976-payee', 10) $t$,
         (SELECT o_paid FROM t976), (SELECT m2 FROM t976)),
  '976B: a payment row written with the WRONG merchant is accepted and corrected');
SELECT is((SELECT p.merchant_id FROM public.order_direct_payments p WHERE p.order_id = (SELECT o_paid FROM t976)),
          (SELECT m1 FROM t976),
  '976B2: the row carries the order''s merchant, not the one the writer passed');
SELECT lives_ok(
  format($t$ INSERT INTO public.order_direct_payments (order_id, merchant_id, method_kind, payee_snapshot, agreed_total)
              VALUES (%L, NULL, 'instapay', 'zz976-payee', 10) $t$,
         (SELECT o_fill FROM t976)),
  '976B3: a NULL merchant is filled in rather than rejected by NOT NULL');
SELECT is((SELECT p.merchant_id FROM public.order_direct_payments p WHERE p.order_id = (SELECT o_fill FROM t976)),
          (SELECT m1 FROM t976),
  '976B4: and it is the order''s merchant');

-- ---------------------------------------------------------------- C ---------
SELECT throws_ok(
  format($t$ INSERT INTO public.order_direct_payments (order_id, merchant_id, method_kind, payee_snapshot)
              VALUES (%L, %L, 'instapay', 'zz976-payee') $t$,
         (SELECT o_nomerchant FROM t976), (SELECT m1 FROM t976)),
  '23514', NULL,
  '976C: an order with no merchant cannot carry a direct payment - there is nobody to pay');

-- ---------------------------------------------------------------- D ---------
UPDATE public.orders SET merchant_id = (SELECT m2 FROM t976) WHERE id = (SELECT o_paid FROM t976);
SELECT is((SELECT p.merchant_id FROM public.order_direct_payments p WHERE p.order_id = (SELECT o_paid FROM t976)),
          (SELECT m2 FROM t976),
  '976D: moving the order''s merchant moved the payment row with it');

-- ---------------------------------------------------------------- E ---------
UPDATE public.order_direct_payments SET merchant_id = (SELECT m1 FROM t976)
 WHERE order_id = (SELECT o_paid FROM t976);
SELECT is((SELECT p.merchant_id FROM public.order_direct_payments p WHERE p.order_id = (SELECT o_paid FROM t976)),
          (SELECT m2 FROM t976),
  '976E: a direct UPDATE of the payment row''s merchant snaps back to the order''s');

-- ---------------------------------------------------------------- F ---------
SELECT throws_ok(
  format($t$ UPDATE public.orders SET merchant_id = NULL WHERE id = %L $t$, (SELECT o_paid FROM t976)),
  '23514', NULL,
  '976F: an order that already carries a payment row cannot have its merchant cleared');
SELECT lives_ok(
  format($t$ UPDATE public.orders SET merchant_id = NULL WHERE id = %L $t$, (SELECT o_clear FROM t976)),
  '976F2: an order with no payment row can still have its merchant cleared');

-- ---------------------------------------------------------------- G ---------
SELECT ok(NOT EXISTS (
    SELECT p.merchant_id, sum(p.agreed_total) FROM public.order_direct_payments p
     WHERE p.order_id IN (SELECT o_paid FROM t976)
     GROUP BY 1
    EXCEPT
    SELECT o.merchant_id, sum(p.agreed_total) FROM public.order_direct_payments p
      JOIN public.orders o ON o.id = p.order_id
     WHERE p.order_id IN (SELECT o_paid FROM t976)
     GROUP BY 1),
  '976G: the 919 grouping (by payment.merchant_id) and the 851 grouping (by order.merchant_id) agree');
SELECT is((SELECT count(*) FROM public.order_direct_payments WHERE order_id = (SELECT o_paid FROM t976)), 1::bigint,
  '976G2: and the follow did not duplicate the payment row');

SELECT * FROM finish();
ROLLBACK;
