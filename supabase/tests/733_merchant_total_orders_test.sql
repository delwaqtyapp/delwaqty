-- Run after 733. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  u_m uuid := gen_random_uuid(); -- merchant owner
  u_c uuid := gen_random_uuid(); -- customer
  m1 uuid;
  o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (u_m, 'z733.m@example.invalid'),
    (u_c, 'z733.c@example.invalid');
  UPDATE public.users SET role = 'merchant', user_type = 'merchant', verification_status = 'approved' WHERE id = u_m;

  INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_open)
    VALUES (u_m, 'z733 shop', 'z733.m@example.invalid', 'restaurant', 'active', true)
    RETURNING id INTO m1;

  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method, subtotal, total_amount)
    VALUES
    (o1, u_c, m1, 'pending', 'pending', 'cash', 50, 50),
    (o2, u_c, m1, 'pending', 'paid', 'cash', 50, 50),
    (o3, u_c, m1, 'pending', 'pending', 'cash', 50, 50);

  ASSERT (SELECT total_orders FROM public.merchants WHERE id = m1) = 0,
    '733 a: counter must start at 0';

  -- Non-delivery transitions do not count.
  UPDATE public.orders SET status = 'confirmed' WHERE id = o3;
  ASSERT (SELECT total_orders FROM public.merchants WHERE id = m1) = 0,
    '733 b: a confirm must not move the counter';

  -- The delivery transition counts, once per order.
  -- (Direct UPDATE: same trigger firing as merchant_complete_order's
  -- status write; the trigger does not care who updated the row.)
  UPDATE public.orders SET status = 'delivered' WHERE id = o1;
  ASSERT (SELECT total_orders FROM public.merchants WHERE id = m1) = 1,
    '733 c: first delivery must make the counter 1';
  UPDATE public.orders SET status = 'delivered' WHERE id = o2;
  ASSERT (SELECT total_orders FROM public.merchants WHERE id = m1) = 2,
    '733 c: second delivery must make the counter 2';

  -- A repeat write of the same status must not double-count.
  UPDATE public.orders SET status = 'delivered' WHERE id = o1;
  ASSERT (SELECT total_orders FROM public.merchants WHERE id = m1) = 2,
    '733 d: re-writing delivered must not count again';

  -- Moving an order out of delivered decrements (floor 0).
  UPDATE public.orders SET status = 'cancelled' WHERE id = o2;
  ASSERT (SELECT total_orders FROM public.merchants WHERE id = m1) = 1,
    '733 e: un-delivering one order must bring the counter back to 1';

  -- The admin display reads the same column (merchants_public view).
  ASSERT (SELECT total_orders FROM public.merchants_public WHERE id = m1) = 1,
    '733 f: merchants_public must show the same counter as the merchant sees';
END $$;
ROLLBACK;
