-- A stand-in for 967's public.pos_stock_apply, for running a migration's own test
-- on a stub schema where 967 is not installed.
--
-- WHY IT EXISTS: 1119 restores refused goods through pos_stock_apply rather than
-- writing products.stock_quantity itself, so its test cannot run without that
-- function. A stub that returns ok and moves nothing makes the test fail for the
-- stub's reason - two assertions read the shelf count - which is worse than not
-- running it, because a red run then says nothing about the migration.
--
-- WHAT IT DOES: moves products.stock_quantity by p_qty for op 'return' and
-- 'sale', and refuses a product whose count is NULL with STOCK_NOT_TRACKED,
-- which is 967's answer for a product nobody counts and must never be turned into
-- a count invented from zero.
--
-- WHAT IT DOES NOT DO: batches, batch placement, the stock-move ledger,
-- ALREADY_APPLIED replay detection, the merchant and place checks, or anything
-- else 967's real function carries. A green run against this file proves the
-- migration's own logic, and nothing about 967.
CREATE OR REPLACE FUNCTION public.pos_stock_apply(
  p_merchant_id uuid, p_product_id uuid, p_op text, p_qty numeric,
  p_place text, p_batch_id uuid, p_client_op_id uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v_stock numeric;
BEGIN
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_product_id;
  IF v_stock IS NULL THEN
    RETURN '{"ok": false, "code": "STOCK_NOT_TRACKED"}'::jsonb;
  END IF;
  IF p_op = 'return' THEN
    UPDATE public.products SET stock_quantity = v_stock + p_qty WHERE id = p_product_id;
  ELSIF p_op = 'sale' THEN
    UPDATE public.products SET stock_quantity = v_stock - p_qty WHERE id = p_product_id;
  END IF;
  RETURN '{"ok": true}'::jsonb;
END
$fn$;
