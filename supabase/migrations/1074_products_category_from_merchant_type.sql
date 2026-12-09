-- 1074 is 721, renumbered. Production's registry high-water is 1023 and 721 has no
-- row there, so 721 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 721's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 17 of 18 in the renumber block; see the plan.
-- 721: products.category is empty in 11 of 12 products (R4-09).
-- Why: customer category chips come from catalog_categories (platform UUID
-- ids) while products.category is merchant free text — the filter could never
-- match — and the merchant product form leaves category NULL unless the
-- merchant types one. The chips showed nothing to filter by.
-- Fix: fill the missing data from the merchant's own type, and keep it filled
-- for new products. 'food' maps to 'restaurant' (the customer app's
-- MerchantType enum uses 'restaurant'); any other merchant type passes
-- through unchanged. An explicit category is never overwritten.
-- The Dart side (same PR) derives the category chips from the merchant's
-- products' distinct categories instead of catalog_categories, so the chips
-- and the server-side category filter finally agree.
-- Re-runnable.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'category') THEN
    RAISE EXCEPTION '721: products.category is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchants'
                    AND column_name = 'type') THEN
    RAISE EXCEPTION '721: merchants.type is missing';
  END IF;
END $$;

-- Backfill: NULL/blank category from the merchant type.
UPDATE public.products p
   SET category = CASE WHEN m.type = 'food' THEN 'restaurant' ELSE m.type END
  FROM public.merchants m
 WHERE p.merchant_id = m.id
   AND (p.category IS NULL OR btrim(p.category) = '');

-- New products without a category inherit it from their merchant.
CREATE OR REPLACE FUNCTION public.products_fill_category_from_merchant()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_type text;
BEGIN
  IF NEW.category IS NULL OR btrim(NEW.category) = '' THEN
    SELECT type INTO v_type FROM public.merchants WHERE id = NEW.merchant_id;
    NEW.category := CASE WHEN v_type = 'food' THEN 'restaurant' ELSE v_type END;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.products_fill_category_from_merchant() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_products_fill_category ON public.products;
CREATE TRIGGER trg_products_fill_category
  BEFORE INSERT ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.products_fill_category_from_merchant();
