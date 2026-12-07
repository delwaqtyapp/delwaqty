-- 1034: a product does not open with fifty units nobody counted.
--
-- trg_auto_sync_product_inventory (baseline:19484) fires AFTER INSERT OR UPDATE OF is_available on
-- products. Its function auto_sync_product_inventory() writes COALESCE(NEW.stock_quantity, 50) into
-- product_inventory.stock_quantity and COALESCE(NEW.is_available, true) into is_in_stock. Fifty is
-- an invented quantity: the shop's first count is wrong before anyone has touched it. And
-- is_in_stock mirrors availability rather than quantity, so a product with no stock reads as in
-- stock.
--
-- The trigger is dropped rather than corrected, because there is nothing left for it to do. The two
-- server writers that remain - 356's admin_upsert_product and 617's adjust_stock and
-- set_stock_absolute - both write the inventory row themselves, and both derive is_in_stock from the
-- quantity. A corrected trigger would still be a second writer of two facts that 982 is about to
-- stop copying at all.
--
-- What this deliberately does not do:
--
--   * It does not write 0 instead of 50. Zero is also a claim - "counted, and there are none" - and
--     it would read as out of stock and stop sales.
--
--   * It does not repair the rows already carrying the phantom 50. A row at 50 whose product has no
--     stock figure can only have come from this trigger, because 617 writes the figure back into
--     products.stock_quantity, so that set is provable and belongs in its own change with its own
--     count. A row at 50 whose product also carries 50 is indistinguishable from a genuine count
--     and must be left alone: a later fix by value would overwrite real counts, and the number
--     alone can never tell the two apart.
--
--   * It does not touch the merchant app. One reader on master displays
--     product_inventory.stock_quantity - the merchant stock screen, merchant_stock_providers.dart,
--     which selects the table directly - and after this migration a product created by the app's
--     own products insert has no inventory row until its first stock movement, so it does not
--     appear on that screen until then. The column does not freeze: adjust_stock keeps writing both
--     it and products.stock_quantity. The gap is that a new row is missing, and it is named here
--     rather than fixed here, because the durable answer is 989, which moves that screen to
--     cashier_inventory_board and drops the table.
--
-- 989 drops product_inventory entirely. This file is idempotent and correct either side of that:
-- both objects are dropped IF EXISTS, and a table that is later dropped takes nothing with it.
DO $$
BEGIN
  IF to_regclass('public.products') IS NULL THEN
    RETURN;
  END IF;
  DROP TRIGGER IF EXISTS trg_auto_sync_product_inventory ON public.products;
  DROP FUNCTION IF EXISTS public.auto_sync_product_inventory();
END $$;
