-- 715: the public catalog stops lying about availability (R4-08).
-- Why: a zero-stock product showed "available" to every customer, and test
-- products ([TEST] ...) were visible to everyone. Three gaps lined up:
--   1. products_public passed products.is_available through, and nothing ever
--      flipped it when tracked stock hit 0: create_order decrements
--      products.stock_quantity (and refuses at 0 with INSUFFICIENT_STOCK),
--      but no trigger watched stock_quantity.
--   2. trg_auto_sync_product_inventory syncs products -> product_inventory
--      only (is_available down to is_in_stock); the reverse direction never
--      existed, so an empty inventory row never hid its product.
--   3. products_public had no rule at all for test products.
-- Fix, all hide-only (a merchant re-enables by setting is_available or stock):
--   (a) products_public reports is_available = stored flag AND tracked stock
--       > 0 (NULL stock = untracked = unlimited, per create_order), and
--       excludes products whose name starts with [TEST].
--   (b) a trigger on products hides the row when tracked stock hits 0.
--   (c) a trigger on product_inventory hides the product when its inventory
--       row is out of stock or flagged not in stock.
--   (d) a backfill hides the products that are already empty by either measure.
-- The decided-items team's demo-shop removal tool owns DELETING demo data;
-- this migration is only the catalog visibility rule, no rows are deleted.
-- Columns stay the same 16 (no stock_quantity column in the view, per the
-- redteam hardening gate) and grants are preserved by CREATE OR REPLACE.
-- Re-runnable.
DO $$
BEGIN
  IF (SELECT count(*) FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'products_public') <> 16 THEN
    RAISE EXCEPTION '715: products_public drifted from the pinned 16 columns';
  END IF;
  IF to_regprocedure('public.auto_sync_product_inventory()') IS NULL THEN
    RAISE EXCEPTION '715: auto_sync_product_inventory() is missing';
  END IF;
END $$;

-- (a) stock-aware availability + test-product exclusion.
CREATE OR REPLACE VIEW public.products_public
WITH (security_barrier = true) AS
SELECT p.id, p.merchant_id, p.category, p.name, p.name_ar, p.description,
       p.description_ar, p.price, p.compare_at_price, p.image_url,
       (p.is_available AND COALESCE(p.stock_quantity, 1) > 0) AS is_available,
       p.is_featured, p.sort_order, p.tags, p.created_at,
       p.updated_at
  FROM public.products p
 WHERE p.merchant_id IN (SELECT m.id FROM public.merchants m WHERE m.status = 'active')
   AND p.name NOT ILIKE '[TEST]%'
   AND COALESCE(p.name_ar, '') NOT ILIKE '[TEST]%';
COMMENT ON VIEW public.products_public IS
  '449: public product browse shape (guest menu, customer search). '
  'Products of active merchants only; no sku/barcode/reorder_level/'
  'stock_quantity/preset provenance. Owners read their own full rows via '
  'get_my_products; no owner branch here by design. '
  '715: is_available is stock-aware (tracked stock 0 hides the product; '
  'NULL stock is untracked/unlimited) and [TEST]-named products are excluded.';

-- (b) hide the product when its tracked stock hits zero.
CREATE OR REPLACE FUNCTION public.products_hide_on_zero_stock()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
  IF NEW.stock_quantity IS NOT NULL AND NEW.stock_quantity <= 0
     AND NEW.is_available IS DISTINCT FROM false THEN
    UPDATE public.products SET is_available = false WHERE id = NEW.id;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.products_hide_on_zero_stock() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_products_hide_on_zero_stock ON public.products;
CREATE TRIGGER trg_products_hide_on_zero_stock
  AFTER UPDATE OF stock_quantity ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.products_hide_on_zero_stock();

-- (c) hide the product when its inventory row runs out or is flagged not in stock.
-- Hide-only and guarded: it never re-enables a product, and the guarded UPDATE
-- (0 rows when already hidden) is what stops the forward sync trigger from
-- ping-ponging back through this one.
CREATE OR REPLACE FUNCTION public.product_inventory_hide_product()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
  IF (NEW.is_in_stock IS NOT TRUE OR NEW.stock_quantity <= 0) THEN
    UPDATE public.products SET is_available = false
     WHERE id = NEW.product_id AND is_available IS DISTINCT FROM false;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.product_inventory_hide_product() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_product_inventory_hide_product ON public.product_inventory;
CREATE TRIGGER trg_product_inventory_hide_product
  AFTER INSERT OR UPDATE OF stock_quantity, is_in_stock ON public.product_inventory
  FOR EACH ROW EXECUTE FUNCTION public.product_inventory_hide_product();

-- (d) backfill: hide products that are already empty by either measure.
-- stock_quantity = 0 is unorderable (create_order raises INSUFFICIENT_STOCK),
-- so hiding these rows removes dead listings, not sellable ones.
UPDATE public.products p SET is_available = false
 WHERE p.is_available IS DISTINCT FROM false
   AND ( (p.stock_quantity IS NOT NULL AND p.stock_quantity <= 0)
      OR EXISTS (SELECT 1 FROM public.product_inventory i
                  WHERE i.product_id = p.id
                    AND (i.is_in_stock IS NOT TRUE OR i.stock_quantity <= 0)) );
