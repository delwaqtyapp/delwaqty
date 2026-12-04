-- Run after migration 715. Synthetic fixtures only, everything rolled back.
-- The public catalog must stop lying about availability (R4-08):
--   1. products_public still has exactly the pinned 16 columns and no
--      stock_quantity column (redteam hardening gate), security_barrier kept.
--   2. untracked stock (NULL) shows available; tracked stock 0 shows
--      unavailable; a [TEST]-named product (name or name_ar) is absent.
--   3. decrementing products.stock_quantity to 0 hides the product.
--   4. restocking does NOT re-enable it (hide-only); the merchant re-enables
--      it by setting is_available again.
--   5. emptying a product_inventory row (stock 0, or is_in_stock false)
--      hides the product; a healthy inventory row does not.
BEGIN;
DO $$
DECLARE
  m uuid := gen_random_uuid();
  p_null uuid := gen_random_uuid();
  p_zero uuid := gen_random_uuid();
  p_test uuid := gen_random_uuid();
  p_test_ar uuid := gen_random_uuid();
  p_ok uuid := gen_random_uuid();
  p_inv uuid := gen_random_uuid();
  p_inv_flag uuid := gen_random_uuid();
  v boolean;
BEGIN
  INSERT INTO public.merchants(id, name, status) VALUES (m, 'zz715-shop', 'active');
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity) VALUES
    (p_null, m, 'zz715-untracked', 10, NULL),
    (p_zero, m, 'zz715-zero', 10, 0),
    (p_test, m, '[TEST] zz715-hidden', 10, 50),
    (p_test_ar, m, 'zz715-ar', 10, 50),
    (p_ok, m, 'zz715-ok', 10, 5),
    (p_inv, m, 'zz715-inv', 10, 5),
    (p_inv_flag, m, 'zz715-inv-flag', 10, 5);
  UPDATE public.products SET name_ar = '[TEST] مخفي' WHERE id = p_test_ar;

  -- (1) view shape pins survive the redefinition.
  ASSERT (SELECT count(*) FROM information_schema.columns
           WHERE table_schema='public' AND table_name='products_public') = 16,
    '715 1a: products_public column count drifted';
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns
           WHERE table_schema='public' AND table_name='products_public'
             AND column_name = 'stock_quantity'),
    '715 1b: stock_quantity leaked into products_public';
  ASSERT (SELECT c.reloptions::text FROM pg_class c
           WHERE c.oid='public.products_public'::regclass) LIKE '%security_barrier=true%',
    '715 1c: security_barrier lost';

  -- (2) stock-aware availability + [TEST] exclusion.
  SELECT is_available INTO v FROM public.products_public WHERE id = p_null;
  ASSERT v IS TRUE, '715 2a: untracked stock must show available';
  SELECT is_available INTO v FROM public.products_public WHERE id = p_zero;
  ASSERT v IS FALSE, '715 2b: zero-stock product must show unavailable';
  ASSERT NOT EXISTS (SELECT 1 FROM public.products_public WHERE id = p_test),
    '715 2c: [TEST] product visible in the catalog';
  ASSERT NOT EXISTS (SELECT 1 FROM public.products_public WHERE id = p_test_ar),
    '715 2d: [TEST] name_ar product visible in the catalog';
  SELECT is_available INTO v FROM public.products_public WHERE id = p_ok;
  ASSERT v IS TRUE, '715 2e: in-stock product must show available';

  -- (3) stock hitting 0 hides the product (trigger on products).
  UPDATE public.products SET stock_quantity = 0 WHERE id = p_ok;
  SELECT is_available INTO v FROM public.products WHERE id = p_ok;
  ASSERT v IS FALSE, '715 3a: stock-0 update did not hide the product';
  SELECT is_available INTO v FROM public.products_public WHERE id = p_ok;
  ASSERT v IS FALSE, '715 3b: view still shows the emptied product available';

  -- (4) hide-only: restocking does not re-enable; the merchant does.
  UPDATE public.products SET stock_quantity = 10 WHERE id = p_ok;
  SELECT is_available INTO v FROM public.products WHERE id = p_ok;
  ASSERT v IS FALSE, '715 4a: restock auto-showed the product';
  UPDATE public.products SET is_available = true WHERE id = p_ok;
  SELECT is_available INTO v FROM public.products_public WHERE id = p_ok;
  ASSERT v IS TRUE, '715 4b: merchant could not re-enable the product';

  -- (5) inventory direction: empty inventory hides, healthy does not.
  UPDATE public.product_inventory SET stock_quantity = 0 WHERE product_id = p_inv;
  SELECT is_available INTO v FROM public.products WHERE id = p_inv;
  ASSERT v IS FALSE, '715 5a: empty inventory row did not hide the product';
  UPDATE public.product_inventory SET is_in_stock = false WHERE product_id = p_inv_flag;
  SELECT is_available INTO v FROM public.products WHERE id = p_inv_flag;
  ASSERT v IS FALSE, '715 5b: is_in_stock=false did not hide the product';
  ASSERT (SELECT is_available FROM public.products WHERE id = p_null) IS TRUE,
    '715 5c: healthy untracked product was hidden';

  RAISE NOTICE '715 products_public stock visibility: all assertions passed';
END $$;
ROLLBACK;
