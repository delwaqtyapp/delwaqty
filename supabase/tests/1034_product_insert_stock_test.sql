-- Run after 1034. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1034 drops trg_auto_sync_product_inventory. Every case below fails on the body it removes:
--   A. a product created without a stock figure gets no inventory row at all, instead of a row
--      seeded at 50 by COALESCE(NEW.stock_quantity, 50);
--   B. a product created at 0 gets no row either, and nothing claims it is in stock - the trigger
--      wrote is_in_stock = availability, so a zero row read as in stock;
--   C. once a stock movement has created the row, flipping products.is_available does not touch
--      is_in_stock, which is the mirror the trigger ran on UPDATE OF is_available;
--   D. the function and the trigger are gone, which is what makes A to C true by construction
--      rather than by the trigger happening not to fire.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  p_nostock uuid;
  p_zero uuid;
  p_moved uuid;
  v_rows int;
  v_stock int;
  v_in_stock boolean;
  r jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z1034.owner@example.invalid');
  INSERT INTO public.users(id, email, role) VALUES (own, 'z1034.owner@example.invalid', 'customer')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (mer, 'z1034-shop', own, 'food', 'active');
  PERFORM set_config('request.jwt.claims',
                     json_build_object('sub', own, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', own::text, true);

  -- A: no stock figure supplied.
  INSERT INTO public.products(merchant_id, name, price, is_available)
    VALUES (mer, 'z1034 uncounted', 10, true) RETURNING id INTO p_nostock;
  SELECT count(*) INTO v_rows FROM public.product_inventory WHERE product_id = p_nostock;
  ASSERT v_rows = 0,
    'A: a product with no stock figure must get no inventory row, got ' || v_rows
    || ' row(s) - the trigger seeds it at 50';

  -- B: a stock figure of 0 supplied.
  INSERT INTO public.products(merchant_id, name, price, is_available, stock_quantity)
    VALUES (mer, 'z1034 zero', 10, true, 0) RETURNING id INTO p_zero;
  SELECT count(*) INTO v_rows FROM public.product_inventory WHERE product_id = p_zero;
  ASSERT v_rows = 0, 'B: a product at 0 must get no inventory row from the trigger, got ' || v_rows;
  ASSERT NOT EXISTS (SELECT 1 FROM public.product_inventory
                      WHERE product_id = p_zero AND is_in_stock),
    'B: nothing may claim a zero-stock product is in stock';

  -- C: a real movement creates the row, and availability no longer reaches is_in_stock.
  INSERT INTO public.products(merchant_id, name, price, is_available)
    VALUES (mer, 'z1034 moved', 10, true) RETURNING id INTO p_moved;
  r := public.adjust_stock(p_moved, 25);
  ASSERT (r->>'ok')::boolean,
    'C: the stock movement must be accepted, got ' || coalesce(r::text,'null');
  SELECT stock_quantity, is_in_stock INTO v_stock, v_in_stock
    FROM public.product_inventory WHERE product_id = p_moved;
  ASSERT v_stock = 25, 'C: the movement must record 25, got ' || coalesce(v_stock::text,'null');
  ASSERT v_in_stock, 'C: 25 units must read as in stock';

  UPDATE public.products SET is_available = false WHERE id = p_moved;
  SELECT stock_quantity, is_in_stock INTO v_stock, v_in_stock
    FROM public.product_inventory WHERE product_id = p_moved;
  ASSERT v_stock = 25,
    'C: availability must not move the stock figure, got ' || coalesce(v_stock::text,'null');
  ASSERT v_in_stock,
    'C: availability must not clear is_in_stock - the 25 units are still on the shelf';

  -- D: the objects are gone.
  ASSERT to_regprocedure('public.auto_sync_product_inventory()') IS NULL,
    'D: auto_sync_product_inventory() still exists';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
                      WHERE c.relname = 'products' AND t.tgname = 'trg_auto_sync_product_inventory'),
    'D: trg_auto_sync_product_inventory is still on products';
END $$;
ROLLBACK;
