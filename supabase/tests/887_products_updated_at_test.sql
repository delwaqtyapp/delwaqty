-- Run after 858, 865 and 887. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 887: every writer of a product's stock or availability moves products.updated_at,
-- which is the only thing the till's incremental pull (865) can see. Proves:
--   A. the merchant stock screen (set_stock_absolute) moves it, so a stock change is
--      still delivered after ANOTHER product has moved the cursor past it;
--   B. adjust_stock does the same;
--   C. a plain UPDATE that never mentions updated_at (the shape of the other four
--      writers) is still delivered;
--   D. a writer that sets updated_at itself keeps its value, so a deliberate backdate
--      is not overwritten by the trigger.
--
-- A is the one that fails without 887, and the shape matters: the pull uses ">=", so a
-- row whose timestamp equals the cursor still comes back. The hole only shows when a
-- SECOND product moves the cursor past the row that was written without a timestamp.
-- That is what each case does below, which is also why the fixture times are explicit
-- rather than now(): a test transaction has one frozen now(), and comparing a write
-- against it would measure nothing.
BEGIN;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid();
  p2 uuid := gen_random_uuid();
  cur timestamptz;
  r jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z887.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (mer, 'z887-shop', own, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, '887-K1', 'core_monthly', true, 'active', 3);
  -- p1 carries the stock we change; p2 is the other product that moves the cursor.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available, updated_at)
    VALUES (p1, mer, 'p1', 10, 100, true, now() - interval '5 hours'),
           (p2, mer, 'p2', 20, 100, true, now() - interval '4 hours');
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', own, 'role', 'authenticated')::text, true);

  r := public.cashier_sync_pull(mer, NULL, NULL, NULL);
  ASSERT r->>'ok' = 'true', '887 setup: the first pull failed';
  cur := (r->'cursor'->>'products_since')::timestamptz;
  ASSERT cur = now() - interval '4 hours', '887 setup: unexpected starting cursor ' || coalesce(cur::text, 'null');

  -- A: the merchant stock screen, with another product moving the cursor past it
  PERFORM public.set_stock_absolute(p1, 7, NULL);
  UPDATE public.products SET name = 'p2b', updated_at = now() - interval '3 hours' WHERE id = p2;
  r := public.cashier_sync_pull(mer, cur, NULL, NULL);
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r->'products') x
           WHERE (x->>'id')::uuid = p1 AND (x->>'stock')::numeric = 7) = 1,
    '887 A: set_stock_absolute did not move products.updated_at, so the stock change never reached the incremental pull';
  cur := (r->'cursor'->>'products_since')::timestamptz;

  -- B: the +/- adjustment
  PERFORM public.adjust_stock(p1, -2, NULL);
  UPDATE public.products SET name = 'p2c', updated_at = now() - interval '2 hours' WHERE id = p2;
  r := public.cashier_sync_pull(mer, cur, NULL, NULL);
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r->'products') x
           WHERE (x->>'id')::uuid = p1 AND (x->>'stock')::numeric = 5) = 1,
    '887 B: adjust_stock did not move products.updated_at, so the adjusted stock never reached the incremental pull';
  cur := (r->'cursor'->>'products_since')::timestamptz;

  -- C: a writer that never mentions updated_at
  UPDATE public.products SET stock_quantity = 3 WHERE id = p1;
  UPDATE public.products SET name = 'p2d', updated_at = now() - interval '1 hour' WHERE id = p2;
  r := public.cashier_sync_pull(mer, cur, NULL, NULL);
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r->'products') x
           WHERE (x->>'id')::uuid = p1 AND (x->>'stock')::numeric = 3) = 1,
    '887 C: a plain stock write never reached the incremental pull';
  cur := (r->'cursor'->>'products_since')::timestamptz;

  -- D: a deliberate timestamp is kept
  UPDATE public.products SET stock_quantity = 4,
         updated_at = timestamptz '2020-01-01 00:00:00+00' WHERE id = p1;
  ASSERT (SELECT updated_at FROM public.products WHERE id = p1) = timestamptz '2020-01-01 00:00:00+00',
    '887 D: the trigger overwrote a timestamp the writer set on purpose';
END $$;
ROLLBACK;
