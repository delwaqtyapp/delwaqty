-- Run after 732. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  u1 uuid := gen_random_uuid(); -- merchant owner
  m1 uuid;
  p1 uuid := gen_random_uuid(); -- stocked product
  p2 uuid := gen_random_uuid(); -- born with stock 0
  p3 uuid := gen_random_uuid(); -- unlimited (NULL stock)
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (u1, 'z732.m@example.invalid');
  UPDATE public.users SET role = 'merchant', user_type = 'merchant', verification_status = 'approved' WHERE id = u1;

  INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_open)
    VALUES (u1, 'z732 shop', 'z732.m@example.invalid', 'restaurant', 'active', true)
    RETURNING id INTO m1;

  -- (a) A product created with stock 0 is born unavailable, in both tables.
  -- The old trigger copied is_available=true into the inventory row.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (p2, m1, 'z732 zero', 50, 0, true);
  ASSERT (SELECT is_available FROM public.products WHERE id = p2) IS FALSE,
    '732 a: zero-stock product must be born unavailable';
  ASSERT (SELECT stock_quantity = 0 AND is_in_stock IS FALSE FROM public.product_inventory WHERE product_id = p2),
    '732 a: zero-stock inventory row must be 0 and out of stock';

  -- Unlimited (NULL stock) keeps the old convention: available, inventory seeded at 50.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (p3, m1, 'z732 unlimited', 50, NULL, true);
  ASSERT (SELECT is_available FROM public.products WHERE id = p3) IS TRUE,
    '732 b: unlimited product must stay available';
  ASSERT (SELECT stock_quantity = 50 AND is_in_stock IS TRUE FROM public.product_inventory WHERE product_id = p3),
    '732 b: unlimited inventory row keeps the 50 seed';

  -- A stocked product starts consistent.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (p1, m1, 'z732 stocked', 50, 10, true);
  ASSERT (SELECT stock_quantity = 10 AND is_in_stock IS TRUE FROM public.product_inventory WHERE product_id = p1),
    '732 c: stocked inventory row must start at 10 and in stock';

  -- (b) The order engine's decrement (same statement shape as create_order)
  -- now reaches the inventory row: 10 -> 7 in both tables.
  UPDATE public.products SET stock_quantity = 7 WHERE id = p1;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = p1) = 7,
    '732 d: products stock must be 7';
  ASSERT (SELECT stock_quantity FROM public.product_inventory WHERE product_id = p1) = 7,
    '732 d: inventory stock must follow to 7, not stay 10';
  ASSERT (SELECT is_available FROM public.products WHERE id = p1) IS TRUE
    AND (SELECT is_in_stock FROM public.product_inventory WHERE product_id = p1) IS TRUE,
    '732 d: still available at 7';

  -- Selling out zeroes both tables and hides the product — the same result
  -- as zeroing from the stock screen.
  UPDATE public.products SET stock_quantity = 0 WHERE id = p1;
  ASSERT (SELECT is_available FROM public.products WHERE id = p1) IS FALSE,
    '732 e: sold-out product must become unavailable';
  ASSERT (SELECT stock_quantity = 0 AND is_in_stock IS FALSE FROM public.product_inventory WHERE product_id = p1),
    '732 e: sold-out inventory row must be 0 and out of stock';

  -- A direct restock does NOT re-enable by itself: a deliberately hidden
  -- product must stay hidden when its stock changes.
  UPDATE public.products SET stock_quantity = 5 WHERE id = p1;
  ASSERT (SELECT is_available FROM public.products WHERE id = p1) IS FALSE,
    '732 f: direct restock must not re-enable the product';
  ASSERT (SELECT stock_quantity = 5 AND is_in_stock IS FALSE FROM public.product_inventory WHERE product_id = p1),
    '732 f: inventory stock follows to 5, still out of stock';

  -- The availability toggle still works both ways at positive stock.
  UPDATE public.products SET is_available = true WHERE id = p1;
  ASSERT (SELECT is_in_stock FROM public.product_inventory WHERE product_id = p1) IS TRUE,
    '732 g: enabling must set inventory in stock, stock stays 5';
  ASSERT (SELECT stock_quantity FROM public.product_inventory WHERE product_id = p1) = 5,
    '732 g: enabling must not touch the stock count';
  UPDATE public.products SET is_available = false WHERE id = p1;
  ASSERT (SELECT is_in_stock FROM public.product_inventory WHERE product_id = p1) IS FALSE,
    '732 h: disabling must clear inventory in stock';
END $$;

-- The sanctioned restock path (617 RPC) re-enables: set_stock_absolute
-- sets is_available explicitly, the trigger keeps it.
SET LOCAL ROLE authenticated;
DO $$ DECLARE
  u1 uuid;
  p1 uuid;
  v jsonb;
BEGIN
  SELECT id INTO u1 FROM auth.users WHERE email = 'z732.m@example.invalid';
  SELECT id INTO p1 FROM public.products WHERE name = 'z732 stocked';
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  v := public.set_stock_absolute(p1, 5);
  ASSERT (v->>'ok')::boolean, '732 i: owner restock via RPC must succeed';
  ASSERT (SELECT is_available FROM public.products WHERE id = p1) IS TRUE,
    '732 i: RPC restock must re-enable the product';
  ASSERT (SELECT stock_quantity = 5 AND is_in_stock IS TRUE FROM public.product_inventory WHERE product_id = p1),
    '732 i: RPC restock must sync inventory to 5 and in stock';
END $$;
RESET ROLE;
ROLLBACK;
