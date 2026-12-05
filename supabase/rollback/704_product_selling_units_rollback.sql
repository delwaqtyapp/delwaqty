-- Rollback for migration 704: flexible selling units (table + columns + view + RPC).
-- Restores the 449 products_public body byte-for-byte (449:296) and drops
-- the 704 objects. Run only if 704 has not been followed by 705 (705
-- depends on the 704 columns); if 705 is already applied, roll 705 back
-- first (see batch2/705_unit_pricing_in_create_order_rollback.sql).
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh).
-- ORDER MATTERS (CODE review round 2, B3): products_public depends on
-- product_selling_units (its selling_units subquery), so the view must
-- be dropped BEFORE the table; and CREATE OR REPLACE VIEW cannot
-- remove columns, so the 449 view is restored with a plain CREATE
-- VIEW after the drop.

-- 1. Drop the RPC.
DROP FUNCTION IF EXISTS public.get_my_product_units(uuid);

-- 2. Drop the view FIRST — it depends on product_selling_units, so
--    DROP TABLE would fail without CASCADE.
DROP VIEW IF EXISTS public.products_public;

-- 3. Drop the RLS policy, then the table (CASCADE drops the indexes).
DROP POLICY IF EXISTS product_selling_units_owner_manage
  ON public.product_selling_units;
DROP TABLE IF EXISTS public.product_selling_units;

-- 4. Restore the 449 products_public view, byte-for-byte.
--    Plain CREATE VIEW (not OR REPLACE): OR REPLACE cannot drop the
--    three 704 columns.
CREATE VIEW public.products_public
WITH (security_barrier = true) AS
SELECT p.id, p.merchant_id, p.category, p.name, p.name_ar, p.description,
       p.description_ar, p.price, p.compare_at_price, p.image_url,
       p.is_available, p.is_featured, p.sort_order, p.tags, p.created_at,
       p.updated_at
  FROM public.products p
 WHERE p.merchant_id IN (SELECT m.id FROM public.merchants m WHERE m.status = 'active');
COMMENT ON VIEW public.products_public IS
  '449: public product browse shape (guest menu, customer search). '
  'Products of active merchants only; no sku/barcode/reorder_level/'
  'stock_quantity/preset provenance. Owners read their own full rows via '
  'get_my_products; no owner branch here by design.';
REVOKE ALL ON public.products_public FROM PUBLIC;
REVOKE ALL ON public.products_public FROM anon, authenticated;
GRANT SELECT ON public.products_public TO anon, authenticated;

-- 5. Drop the products columns (data in them is lost — expected: 704 data
--    is unit config only, recreatable from the merchant form).
ALTER TABLE public.products
  DROP COLUMN IF EXISTS stock_grams;
ALTER TABLE public.products
  DROP COLUMN IF EXISTS min_money_amount;
ALTER TABLE public.products
  DROP COLUMN IF EXISTS base_unit_kind;

-- 6. Re-pin products to the restored (pre-704) column set so the 471 pin
--    check passes again (563 rollback pattern).
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
