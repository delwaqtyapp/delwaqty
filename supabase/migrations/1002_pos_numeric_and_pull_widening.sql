-- 1002: the cashier's product model and the pull that feeds it, widened together.
--
-- Why one migration and not four: a widened pull is the only moment these are cheap, and
-- each one alone is a silent-loss bug. cashier_sync_pull sends eight fields today
-- (929:216-219: id, name, name_ar, price, stock, reorder_level, barcode, updated_at) and
-- the till's RetailCatalogCache.Upsert is INSERT OR REPLACE, so a pull after an import
-- replaces the row and blanks every column the pull does not send. A field the till holds
-- and the server drops, and a field the server sends and the till drops, are the same bug
-- seen from the two ends: every widening has to be checked from both.
--
-- SCOPE OF THIS FILE, AS IT STANDS ON A SCRATCH BRANCH:
--   done here - products.unit, products_merchant_sku_uq, products.stock_quantity numeric(12,3)
--   still to add on the real base - the cashier_sync_pull payload widening, and the
--   per-line rounding plus the `unit` key in the sale-line write path.
-- The two function bodies are NOT in this file yet on purpose: they are CREATE OR REPLACE
-- over bodies the pos-stock series (982/983) is rewriting, and they must be written against
-- the post-series bodies, read in chain order on the base this is finally cut from. A body
-- pasted from master would pin the wrong text and break every fresh build.
--
-- FACTS A READER WILL OTHERWISE GO HUNTING FOR:
--   * 989 (authored as 984_pos_stock_drop_product_inventory.sql on #983) DROPS
--     product_inventory, and 989 applies before 1002. Nothing re-creates that table
--     anywhere in the chain - on master the only CREATE TABLE is 000_baseline, and #983 is
--     the same. So product_inventory.stock_quantity and product_inventory.reserved_quantity
--     went with the table; they are NOT missing work here. Only products.stock_quantity is
--     changed in this file.
--   * By the time 1002 applies, admin_upsert_product's inventory branch is already gone
--     (982 stopped every server writer, 989's guard refuses to run while any function names
--     the table). This file does not change that function's shape; when its
--     p_stock_quantity goes integer -> numeric(12,3) it is done there, not here, and 1004
--     is numbered after 1002 so its body is numeric by then.
--   * The ::int cast on the write path is 353's body (353_insurance_sale_validation.sql is
--     the last definer, not 340) and pos_void_sale in the baseline casts (qty)::int too.
--     Read the last definition in chain order on the base - do not grep for ::int and take
--     the first hit.
--   * The till side has to ship with this: the Dart app reads stock through
--     (… as num?)?.toInt() at five sites in merchant_pos_page.dart and three in
--     merchant_stock_providers.dart, plus admin_repository.dart's p_stock_quantity. A
--     numeric(12,3) column read through toInt() truncates on the phone, which looks exactly
--     like a migration that failed.
--
-- Re-runnable: every statement is guarded.

-- products.unit: the one field the till's model needs that products does not have at all.
-- A widened pull cannot carry a column that does not exist, so without this every imported
-- unit is wiped by the next pull.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'unit') THEN
    ALTER TABLE public.products ADD COLUMN unit text NOT NULL DEFAULT 'piece';
  END IF;
END $$;

COMMENT ON COLUMN public.products.unit IS
  'piece | kg | g | litre | pack. What one unit of price means. piece is the default so every existing row keeps counting the way it did.';

-- products.stock_quantity: fractional, because meat and loose goods are sold by weight and
-- a sale of 0.4 kg twice has to leave 0.2 of a kilo, not 0.
DO $$
DECLARE v_type text;
BEGIN
  SELECT data_type INTO v_type FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'products' AND column_name = 'stock_quantity';
  IF v_type IS NULL THEN
    RAISE EXCEPTION '1002: products.stock_quantity is missing';
  END IF;
  IF v_type <> 'numeric' THEN
    ALTER TABLE public.products
      ALTER COLUMN stock_quantity TYPE numeric(12,3) USING stock_quantity::numeric(12,3);
  END IF;
END $$;

-- products_merchant_sku_uq: the importer rejects a duplicate SKU inside the shop, and a
-- rule enforced per file and not in the database is the worst of both - one merchant-form
-- edit or any second writer puts two products on one SKU, and from then on every import
-- rejects both rows with nothing saying which one is wrong. Mirrors
-- products_merchant_barcode_uq (400:64-66) exactly, including the not-blank predicate.
DO $$
DECLARE v_dupe_groups int;
BEGIN
  SELECT count(*) INTO v_dupe_groups FROM (
    SELECT merchant_id, NULLIF(btrim(sku, E' \t\r\n'), '') AS s
      FROM public.products
     WHERE NULLIF(btrim(sku, E' \t\r\n'), '') IS NOT NULL
     GROUP BY merchant_id, s
    HAVING count(*) > 1
  ) d;
  IF v_dupe_groups > 0 THEN
    RAISE EXCEPTION '1002 abort: % merchant/SKU duplicate groups exist; resolve them before re-applying', v_dupe_groups;
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS products_merchant_sku_uq
  ON public.products (merchant_id, sku)
  WHERE sku IS NOT NULL AND btrim(sku, E' \t\r\n') <> '';
