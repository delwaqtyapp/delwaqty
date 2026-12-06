-- 976_direct_payment_follows_order_rollback.sql
-- reverse of supabase/migrations/976_direct_payment_follows_order.sql
--
-- SOURCE PIN: sha256 de9af4e051b3ecf0d439c499ea4394cd110ee04d189d7e5bcecb3a7de1f850bd, 139 lines, taken when this rollback was written.
--   If the migration on disk no longer hashes to that value, this rollback was
--   written against text that no longer exists: regenerate it rather than run it.
--
-- WHAT THIS UNDOES
--   Drops the two triggers and the two trigger functions 976 adds, restoring the
--   previous behaviour: the payment row's merchant is whatever its writer put
--   there, and an order's merchant can move without its payment row following.
--
-- WHAT THIS DOES NOT UNDO
--   Any merchant_id 976 already rewrote on an existing payment row. Those rows
--   were corrected to match their order, and putting the old value back would
--   re-create exactly the disagreement the migration exists to prevent. On
--   production this is nothing: order_direct_payments holds 0 rows.
--
-- ORDER MATTERS: the triggers go before the functions they call, or the drop of
--   the function fails on the dependency.


DROP TRIGGER IF EXISTS orders_merchant_moves_direct_payment ON public.orders;
DROP TRIGGER IF EXISTS order_direct_payments_follow_order ON public.order_direct_payments;
DROP FUNCTION IF EXISTS public._trg_order_merchant_moves_payment();
DROP FUNCTION IF EXISTS public._trg_direct_payment_follows_order();


-- ---------- Postcheck after the reverse (read-only) -------------------------
--   SELECT tgname FROM pg_trigger
--    WHERE tgname IN ('orders_merchant_moves_direct_payment','order_direct_payments_follow_order');  -- expect 0 rows
--   SELECT to_regprocedure('public._trg_direct_payment_follows_order()') IS NULL;  -- expect t
