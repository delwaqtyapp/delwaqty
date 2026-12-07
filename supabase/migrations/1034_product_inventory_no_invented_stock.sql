-- 1034: a product does not open with stock nobody counted.
--
-- auto_sync_product_inventory() (000_baseline.sql) wrote a product_inventory row for every product
-- insert, carrying three numbers the merchant never entered:
--
--   * COALESCE(NEW.stock_quantity, 50) - an absent figure became fifty units of stock, and the
--     stock screen reads this table, so a merchant who never counted anything saw fifty on hand;
--   * is_in_stock = COALESCE(NEW.is_available, true) - the badge was a copy of availability, and
--     the ON CONFLICT branch re-asserted that copy on every UPDATE OF is_available, so hiding a
--     product cleared the badge on a row that still held 25 units. The merchant's own screen then
--     told them they had nothing when they had 25;
--   * low_stock_threshold = 5 - a threshold the merchant never chose.
--
-- This replaces the body in place. The trigger keeps its event list and its grants, and the
-- function keeps its signature and its definer rights; nothing else about them changes here.
--
-- An explicit NULL gets no row at all; an omitted key gets the column's own 0. `products.stock_quantity`
-- is `integer DEFAULT 0` and nullable (000_baseline.sql:131), so an INSERT that leaves the key out
-- stores 0 and `COALESCE(0, 50)` is 0 - only an importer, a direct statement or a caller not yet
-- written can deliver the NULL this guard catches. A product that carries a figure, including that
-- default 0, gets exactly one row carrying it, with the badge derived from the count and never from
-- availability.
--
-- Visible consequence, on purpose: a product created with no figure now has a row at 0 and reads out
-- of stock while products.is_available is still true. That is truthful and it is a change from the
-- old badge, which mirrored availability; the merchant will see it on the stock screen.
--
-- low_stock_threshold is no longer written here. The value is the schema's own column default, not
-- the trigger's opinion; the merchant's real choice belongs to the cashier inventory lane and this
-- migration does not pre-empt it.
--
-- ON CONFLICT DO NOTHING: an existing row is never rewritten from a product update. That is what
-- closes the availability mirror for the merchant app, the admin page and the importer without
-- touching any of them. If a row has been deleted, a later availability flip restores it from the
-- product's own figure rather than inventing one.
--
-- No client change accompanies this in either direction: the writer is the server, so an older app
-- on this schema and this app on an older schema both behave correctly, and there is no window
-- between the migration and a build going out.
--
-- SECURITY DEFINER is kept deliberately. It means this function writes a merchant-visible business
-- number with rights that bypass the client's policies - the same exception 442 was written to keep
-- staff RPCs out of product_inventory. That is recorded as its own item with its own evidence;
-- changing it here would carry an unrelated behaviour change into a one-function fix.
--
-- Rollback: supabase/rollback/1034_product_inventory_no_invented_stock_rollback.sql restores the
-- baseline body verbatim.

CREATE OR REPLACE FUNCTION public.auto_sync_product_inventory()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- An explicit NULL gets no row; an omitted key already carries the column's 0.
  IF NEW.merchant_id IS NULL OR NEW.stock_quantity IS NULL THEN
    RETURN NEW;
  END IF;
  INSERT INTO public.product_inventory (
    product_id,
    merchant_id,
    stock_quantity,
    reserved_quantity,
    is_in_stock,
    updated_at
  )
  VALUES (
    NEW.id,
    NEW.merchant_id,
    NEW.stock_quantity,
    0,
    NEW.stock_quantity > 0,
    now()
  )
  ON CONFLICT (product_id) DO NOTHING;
  RETURN NEW;
END;
$function$;
