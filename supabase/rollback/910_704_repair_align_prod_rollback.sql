-- Rollback for migration 910: 704 repair (align prod with repo 704).
-- Restores prod to its pre-repair state as far as it is recoverable:
-- the 449-era products_public view, the 704 columns dropped, and the
-- wrong-704 columns re-added. Run only if 705 has NOT been applied
-- (705 depends on the repaired columns); if 705 is already applied,
-- roll 705 back first.
--
-- DATA LOSS (unavoidable, documented — prod data is demo):
--   * The backfilled values (weight 1000 g, money 10 EGP, pack 10,
--     carton 30, liter 1 L) are not recoverable — the pre-repair rows
--     carried no value at all.
--   * Rows deduped by the repair (duplicates that would have violated
--     the unique indexes) are gone.
--   * selling_unit_default values are NOT recoverable (the repair
--     mapped them into base_unit_kind and then dropped the column;
--     the mapping is one-way for 'kg'/'kilo'/'g'/'gram' and for
--     unmapped values that fell back to 'piece').
--   * label_en text is NOT recoverable (the repair dropped the column;
--     the app reads label_ar, never label_en, so nothing functional
--     is lost).
--   * The wrong 704's exact view/RLS (if it created any) is NOT
--     restored — it was never in the repo and its shape is unknown.
--     The rollback restores the 449 view, which is the last KNOWN
--     view before 704.
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh).
-- ORDER MATTERS: products_public depends on product_selling_units
-- (its selling_units subquery), so the view must be dropped BEFORE
-- the 9 columns are dropped; and CREATE OR REPLACE VIEW cannot
-- remove columns, so the 449 view is restored with a plain CREATE
-- VIEW after the drop.

-- 1. Drop the RPC.
DROP FUNCTION IF EXISTS public.get_my_product_units(uuid);

-- 2. Drop the view FIRST — it depends on product_selling_units.
--    product_images_public (641) depends on products_public: drop it first
--    and recreate it identically after step 8.
DROP VIEW IF EXISTS public.product_images_public;
DROP VIEW IF EXISTS public.products_public;

-- 3. Drop the RLS policy.
DROP POLICY IF EXISTS product_selling_units_owner_manage
  ON public.product_selling_units;

-- 4. Drop the 8 repair indexes.
DROP INDEX IF EXISTS public.uq_product_selling_units_default;
DROP INDEX IF EXISTS public.uq_product_selling_units_bundle_piece;
DROP INDEX IF EXISTS public.uq_product_selling_units_carton;
DROP INDEX IF EXISTS public.uq_product_selling_units_liter;
DROP INDEX IF EXISTS public.uq_product_selling_units_pack;
DROP INDEX IF EXISTS public.uq_product_selling_units_money;
DROP INDEX IF EXISTS public.uq_product_selling_units_weight;
DROP INDEX IF EXISTS public.idx_product_selling_units_product;

-- 5. Drop the 4 repair constraints.
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_money_ladder_chk;
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_weight_ladder_chk;
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_unit_kind_chk;
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_kind_value_chk;

-- 6. Drop the 9 columns the repair added.
ALTER TABLE public.product_selling_units DROP COLUMN IF EXISTS updated_at;
ALTER TABLE public.product_selling_units DROP COLUMN IF EXISTS sort_order;
ALTER TABLE public.product_selling_units DROP COLUMN IF EXISTS is_active;
ALTER TABLE public.product_selling_units DROP COLUMN IF EXISTS approx_weight_grams;
ALTER TABLE public.product_selling_units DROP COLUMN IF EXISTS fixed_price_egp;
ALTER TABLE public.product_selling_units DROP COLUMN IF EXISTS liters;
ALTER TABLE public.product_selling_units DROP COLUMN IF EXISTS item_count;
ALTER TABLE public.product_selling_units DROP COLUMN IF EXISTS amount_egp;
ALTER TABLE public.product_selling_units DROP COLUMN IF EXISTS grams;

-- 7. Re-add the wrong-704 columns (empty — their values are not
--    recoverable, see the header). The app does not reference them
--    (verified: 0 hits in the repo), so empty columns are harmless.
ALTER TABLE public.product_selling_units
  ADD COLUMN IF NOT EXISTS label_en text;
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS selling_unit_default text;
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS selling_unit_allows_kg boolean;
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS selling_unit_allows_piece boolean;

-- 8. Restore the 449 products_public view, byte-for-byte (449:296).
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

-- 8b. Recreate product_images_public (641), same body and grants.
DO $imgview$
BEGIN
  IF to_regclass('public.product_images_public') IS NULL
     AND to_regclass('public.product_images') IS NOT NULL THEN
    EXECUTE $v$
      CREATE VIEW public.product_images_public
      WITH (security_barrier = true) AS
      SELECT i.id, i.product_id, i.url, i.sort_order
        FROM public.product_images i
       WHERE i.product_id IN (SELECT p.id FROM public.products_public p)
    $v$;
    EXECUTE 'REVOKE ALL ON public.product_images_public FROM PUBLIC';
    EXECUTE 'REVOKE ALL ON public.product_images_public FROM anon, authenticated';
    EXECUTE 'GRANT SELECT ON public.product_images_public TO anon, authenticated';
  END IF;
END $imgview$;

-- 9. Drop the products columns the repair added (data in them is lost
--    — expected: the repair data is unit config only, recreatable
--    from the merchant form; base_unit_kind values came from the
--    now-dropped selling_unit_default column).
ALTER TABLE public.products
  DROP COLUMN IF EXISTS stock_grams;
ALTER TABLE public.products
  DROP COLUMN IF EXISTS min_money_amount;
ALTER TABLE public.products
  DROP COLUMN IF EXISTS base_unit_kind;

-- 10. Re-pin products to the restored (pre-repair) column set so the
--     471 pin check passes again (563 rollback pattern).
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
