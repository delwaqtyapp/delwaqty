-- 976_direct_payment_follows_order.sql
-- forward
--
-- WHAT THIS DOES
--   Makes public.order_direct_payments.merchant_id follow the order's merchant,
--   in both directions:
--     - on every write to the payment row, the merchant is taken from the order;
--     - when an order's merchant_id moves, its payment row moves with it.
--   It refuses in exactly two cases, both of which mean "there is nobody to pay":
--     - the order has no merchant, so a direct payment cannot name a payee;
--     - an order that already carries a payment row has its merchant cleared.
--
-- WHY IT MATTERS, AND WHY NOW
--   919's direct-payments day totals group by d.merchant_id; 851's earnings_direct
--   groups by o.merchant_id. They agree today by construction - start_direct_payment
--   copies o.merchant_id when it inserts, exactly one function inserts into this
--   table, and no function sets merchant_id on it afterwards - but that is a
--   property of the writer, not of the data. Four functions update
--   orders.merchant_id: create_order, merchant_create_delivery_batch,
--   admin_settle_customer_refund_from_merchant_insurance and delete_user_data. Any
--   of them running after a payment row exists would leave the two groupings
--   disagreeing, and a merchant's day total would attribute another shop's money.
--   The table holds 0 rows on production, so nothing has been tested by data:
--   this trigger is what makes the invariant true of the row instead of true of
--   one writer.
--
-- THE ORDERING TRAP, WRITTEN DOWN
--   The orders-side trigger must be AFTER UPDATE, not BEFORE. A BEFORE trigger
--   would rewrite the payment row while the orders row still holds the OLD
--   merchant; the payment row's own BEFORE trigger re-reads the order, sees the
--   old merchant and puts it straight back. The follow would silently undo
--   itself. AFTER UPDATE means the order already carries the new merchant by the
--   time the payment row is rewritten, and the two triggers agree.
--
-- WHAT IT COSTS
--   One primary-key lookup on orders per write to a direct payment row (a 0-row
--   table today, one row per direct payment), and one UPDATE over at most one row
--   when an order's merchant moves. No new index.
--
-- WHY THE FUNCTIONS ARE REVOKED
--   Every writer of this table is a SECURITY DEFINER RPC, so the trigger functions
--   need no client EXECUTE - the same shape as 533's commission trigger on the
--   same table. A client that writes this table directly now fails on the trigger
--   function's privilege rather than half-succeeding.
--
-- NOT CHANGED HERE
--   start_direct_payment keeps copying o.merchant_id itself. It is correct; this
--   makes it correct even if a later writer forgets.
--
-- STATUS: NEVER EXECUTED.
--   Written, not run. Neither this file nor its test has touched a database.
--
-- NUMBER
--   976. 975 is the activation RPC, 972-974 are the money chain (#921), the
--   insurance policy-drop and #890. Next free after this: 977.


-- ---------- 1. the payment row follows the order ----------------------------
CREATE OR REPLACE FUNCTION public._trg_direct_payment_follows_order()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
BEGIN
  SELECT o.merchant_id INTO v_merchant FROM public.orders o WHERE o.id = NEW.order_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'order_direct_payment_order_missing: order % does not exist', NEW.order_id
      USING ERRCODE = 'check_violation';
  END IF;
  IF v_merchant IS NULL THEN
    RAISE EXCEPTION 'order_direct_payment_no_merchant: order % has no merchant, so there is nobody to pay', NEW.order_id
      USING ERRCODE = 'check_violation';
  END IF;
  IF NEW.merchant_id IS DISTINCT FROM v_merchant THEN
    NEW.merchant_id := v_merchant;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_direct_payment_follows_order() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS order_direct_payments_follow_order ON public.order_direct_payments;
CREATE TRIGGER order_direct_payments_follow_order
  BEFORE INSERT OR UPDATE ON public.order_direct_payments
  FOR EACH ROW
  EXECUTE FUNCTION public._trg_direct_payment_follows_order();


-- ---------- 2. when the order's merchant moves, the payment moves ----------
-- AFTER, for the reason in the header: a BEFORE trigger here would be undone by
-- the payment row's own BEFORE trigger reading the not-yet-updated order.
CREATE OR REPLACE FUNCTION public._trg_order_merchant_moves_payment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.merchant_id IS NULL THEN
    IF EXISTS (SELECT 1 FROM public.order_direct_payments p WHERE p.order_id = NEW.id) THEN
      RAISE EXCEPTION 'order_direct_payment_merchant_cleared: order % already carries a direct payment to merchant %, and that record cannot be left without a payee', NEW.id, OLD.merchant_id
        USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
  END IF;

  UPDATE public.order_direct_payments
     SET merchant_id = NEW.merchant_id,
         updated_at  = now()
   WHERE order_id = NEW.id
     AND merchant_id IS DISTINCT FROM NEW.merchant_id;

  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_order_merchant_moves_payment() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS orders_merchant_moves_direct_payment ON public.orders;
CREATE TRIGGER orders_merchant_moves_direct_payment
  AFTER UPDATE OF merchant_id ON public.orders
  FOR EACH ROW
  WHEN (NEW.merchant_id IS DISTINCT FROM OLD.merchant_id)
  EXECUTE FUNCTION public._trg_order_merchant_moves_payment();


-- ---------- Postcheck (read-only, run by hand) ------------------------------
-- 1. The invariant, over the whole table. Expect 0 rows:
--      SELECT p.order_id, p.merchant_id, o.merchant_id
--        FROM public.order_direct_payments p
--        JOIN public.orders o ON o.id = p.order_id
--       WHERE p.merchant_id IS DISTINCT FROM o.merchant_id;
-- 2. The two groupings 919 and 851 use, which must now agree:
--      SELECT p.merchant_id, sum(p.agreed_total) FROM public.order_direct_payments p GROUP BY 1
--      EXCEPT
--      SELECT o.merchant_id, sum(p.agreed_total) FROM public.order_direct_payments p
--        JOIN public.orders o ON o.id = p.order_id GROUP BY 1;   -- expect no rows
