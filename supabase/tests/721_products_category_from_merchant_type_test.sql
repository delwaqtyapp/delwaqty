-- Run after migration 721. Synthetic fixtures only, everything rolled back.
-- Products must stop having an empty category (R4-09):
--   1. the insert trigger fills a NULL category from the merchant type
--      ('food' -> 'restaurant', other types pass through).
--   2. a blank category is filled the same way.
--   3. an explicit category is never overwritten.
--   4. the backfill UPDATE fills NULL/blank categories on existing rows
--      (verified by disabling the trigger, inserting bare rows, and running
--      the migration's UPDATE verbatim).
BEGIN;
DO $$
DECLARE
  m_food uuid := gen_random_uuid();
  m_cafe uuid := gen_random_uuid();
  p_null uuid := gen_random_uuid();
  p_blank uuid := gen_random_uuid();
  p_kept uuid := gen_random_uuid();
  p_cafe uuid := gen_random_uuid();
  p_back1 uuid := gen_random_uuid();
  p_back2 uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.merchants(id, name, type, status,latitude,longitude) VALUES
    (m_food, 'zz721-food', 'food', 'active',30.0444,31.2357),
    (m_cafe, 'zz721-cafe', 'cafe', 'active',30.0444,31.2357);

  -- (1) NULL category inherits the merchant type.
  INSERT INTO public.products(id, merchant_id, name, price, category) VALUES
    (p_null, m_food, 'zz721-null', 10, NULL),
    (p_cafe, m_cafe, 'zz721-cafe-item', 10, NULL);
  ASSERT (SELECT category FROM public.products WHERE id = p_null) = 'restaurant',
    '721 1a: food merchant product did not get restaurant';
  ASSERT (SELECT category FROM public.products WHERE id = p_cafe) = 'cafe',
    '721 1b: cafe merchant product did not get cafe';

  -- (2) blank category is filled the same way.
  INSERT INTO public.products(id, merchant_id, name, price, category)
    VALUES (p_blank, m_food, 'zz721-blank', 10, '   ');
  ASSERT (SELECT category FROM public.products WHERE id = p_blank) = 'restaurant',
    '721 2: blank category was not filled';

  -- (3) an explicit category is never overwritten.
  INSERT INTO public.products(id, merchant_id, name, price, category)
    VALUES (p_kept, m_food, 'zz721-kept', 10, 'مشويات');
  ASSERT (SELECT category FROM public.products WHERE id = p_kept) = 'مشويات',
    '721 3: explicit category was overwritten';

  -- (4) the backfill UPDATE fills pre-existing bare rows.
  ALTER TABLE public.products DISABLE TRIGGER trg_products_fill_category;
  INSERT INTO public.products(id, merchant_id, name, price, category) VALUES
    (p_back1, m_food, 'zz721-back1', 10, NULL),
    (p_back2, m_cafe, 'zz721-back2', 10, '');
  UPDATE public.products p
     SET category = CASE WHEN m.type = 'food' THEN 'restaurant' ELSE m.type END
    FROM public.merchants m
   WHERE p.merchant_id = m.id
     AND (p.category IS NULL OR btrim(p.category) = '');
  ALTER TABLE public.products ENABLE TRIGGER trg_products_fill_category;
  ASSERT (SELECT category FROM public.products WHERE id = p_back1) = 'restaurant',
    '721 4a: backfill did not fill the food product';
  ASSERT (SELECT category FROM public.products WHERE id = p_back2) = 'cafe',
    '721 4b: backfill did not fill the cafe product';
  ASSERT (SELECT category FROM public.products WHERE id = p_kept) = 'مشويات',
    '721 4c: backfill overwrote an explicit category';

  RAISE NOTICE '721 products category from merchant type: all assertions passed';
END $$;
ROLLBACK;
