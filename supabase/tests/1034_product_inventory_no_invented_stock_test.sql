-- Run after 1034. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1034 replaces auto_sync_product_inventory() in place: the trigger still fires and still writes a
-- row, but only from a figure the product actually carries. Every case below fails on the baseline
-- body it replaces:
--   A. an explicit NULL figure gets no inventory row, instead of a row seeded at 50 - an omitted
--      key is the column's own 0, which case B covers;
--   B. a product at 0 gets a row at 0 that does NOT read as in stock, instead of a row whose badge
--      was copied from availability;
--   C. a product at 25 keeps its figure and its badge when the merchant hides it, instead of
--      having the badge cleared by the availability mirror;
--   D. the threshold is the schema's own default, not the 5 the trigger used to write;
--   E. the body carries no 50, no availability read and no threshold write, and the function and
--      trigger are still there - 1034 replaces them, it does not drop them.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  p_none uuid;
  p_zero uuid;
  p_counted uuid;
  v_rows int;
  v_stock int;
  v_in_stock boolean;
  v_threshold int;
  v_def text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z1034b.owner@example.invalid');
  INSERT INTO public.users(id, email, role) VALUES (own, 'z1034b.owner@example.invalid', 'customer')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (mer, 'z1034b-shop', own, 'food', 'active');
  PERFORM set_config('request.jwt.claims',
                     json_build_object('sub', own, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', own::text, true);

  -- A: no counted figure. The column default is 0, so this is the caller who sends NULL explicitly.
  INSERT INTO public.products(merchant_id, name, price, is_available, stock_quantity)
    VALUES (mer, 'z1034b uncounted', 10, true, NULL) RETURNING id INTO p_none;
  SELECT count(*) INTO v_rows FROM public.product_inventory WHERE product_id = p_none;
  ASSERT v_rows = 0,
    'A: a product with no counted figure must get no inventory row, got ' || v_rows
    || ' row(s) - the baseline body seeds it at 50';

  -- B: a figure of 0, which is what a product created without one stores.
  INSERT INTO public.products(merchant_id, name, price, is_available, stock_quantity)
    VALUES (mer, 'z1034b zero', 10, true, 0) RETURNING id INTO p_zero;
  SELECT count(*) INTO v_rows FROM public.product_inventory WHERE product_id = p_zero;
  ASSERT v_rows = 1, 'B: a product at 0 must get exactly one row, got ' || v_rows;
  SELECT stock_quantity, is_in_stock INTO v_stock, v_in_stock
    FROM public.product_inventory WHERE product_id = p_zero;
  ASSERT v_stock = 0, 'B: the row must carry the figure the product carries, got '
    || coalesce(v_stock::text, 'null');
  ASSERT NOT v_in_stock,
    'B: a product at 0 must not read as in stock - the baseline body copies availability into the badge';

  -- C: a counted product, then hidden. Both the figure and the badge must survive.
  INSERT INTO public.products(merchant_id, name, price, is_available, stock_quantity)
    VALUES (mer, 'z1034b counted', 10, true, 25) RETURNING id INTO p_counted;
  SELECT stock_quantity, is_in_stock INTO v_stock, v_in_stock
    FROM public.product_inventory WHERE product_id = p_counted;
  ASSERT v_stock = 25, 'C: the row must carry 25, got ' || coalesce(v_stock::text, 'null');
  ASSERT v_in_stock, 'C: 25 units must read as in stock';

  UPDATE public.products SET is_available = false WHERE id = p_counted;
  SELECT stock_quantity, is_in_stock INTO v_stock, v_in_stock
    FROM public.product_inventory WHERE product_id = p_counted;
  ASSERT v_stock = 25,
    'C: hiding the product must not move the count, got ' || coalesce(v_stock::text, 'null');
  ASSERT v_in_stock,
    'C: hiding the product must not clear the badge - the 25 units are still on the shelf';

  -- C-count: three products, two inventory rows. C above proves p_counted's row carries
  -- 25; it cannot prove the mapping is per-product, because a writer that wrote a row for
  -- every product, or reused one row, would satisfy it just as well. p_none is the product
  -- with no row, so the two counts have to differ.
  -- RULED 2026-12-07: the count assertion is corrected deliberately, not weakened to get a
  -- suite green - C previously asserted only on p_counted's own row.
  SELECT count(*) INTO v_rows FROM public.products WHERE merchant_id = mer;
  ASSERT v_rows = 3, 'C-count: the fixture has three products, got ' || v_rows;
  SELECT count(*) INTO v_rows FROM public.product_inventory WHERE merchant_id = mer;
  ASSERT v_rows = 2,
    'C-count: three products, two inventory rows - the uncounted product has none, got '
    || v_rows || ' row(s)';

  -- D: the threshold is the schema's, not the trigger's.
  SELECT low_stock_threshold INTO v_threshold
    FROM public.product_inventory WHERE product_id = p_counted;
  ASSERT v_threshold = 10,
    'D: the threshold must be the column default 10, got ' || coalesce(v_threshold::text, 'null')
    || ' - the baseline body writes 5';

  -- E: replaced, not dropped, and the invented numbers are gone from the body.
  ASSERT to_regprocedure('public.auto_sync_product_inventory()') IS NOT NULL,
    'E: the function must still exist - 1034 replaces it in place';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
                  WHERE c.relname = 'products' AND t.tgname = 'trg_auto_sync_product_inventory'),
    'E: trg_auto_sync_product_inventory must still be on products';
  v_def := pg_get_functiondef(to_regprocedure('public.auto_sync_product_inventory()'));
  ASSERT position('50' in v_def) = 0, 'E: the body must not carry an invented 50';
  ASSERT position('is_available' in v_def) = 0,
    'E: the body must not read availability - the badge comes from the count';
  ASSERT position('low_stock_threshold' in v_def) = 0,
    'E: the body must not write the threshold; the schema default owns it';
END $$;
ROLLBACK;
