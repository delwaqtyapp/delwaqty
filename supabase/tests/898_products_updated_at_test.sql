-- Run after 858, 865 and 898. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 898: every writer of a product's stock or availability moves products.updated_at,
-- which is the only thing the till's incremental pull (865) can see. Proves:
--   A. the merchant stock screen (set_stock_absolute) moves it, so a stock change is
--      still delivered after ANOTHER product has moved the cursor past it;
--   B. adjust_stock does the same;
--   C. a plain UPDATE that never mentions updated_at (the shape of the other four
--      writers) is still delivered;
--   D. a writer that sets updated_at itself keeps its value, so a deliberate backdate
--      is not overwritten by the trigger.
--
-- A, B and C fail without 898, and their shape matters. The pull uses ">=", so a row
-- whose timestamp equals the cursor still comes back; the hole only shows when a
-- SECOND product moves the cursor past the row that was written without a timestamp.
-- Each case therefore starts by putting p1's timestamp explicitly BEHIND the cursor
-- the case inherits. Without that reset a case could pass on the fix's absence: p1
-- would still be carrying the timestamp an earlier case's write left on it, which is
-- after the cursor, and the pull would return it whether or not the writer moved it.
--
-- The four cases also run in one block that collects failures instead of stopping at
-- the first one. A test whose first case aborts the block cannot tell you whether the
-- other three measure anything, and that is exactly what this file has to be able to
-- say. The fixture times are explicit rather than now(): a test transaction has one
-- frozen now(), and comparing a write against it would measure nothing.
BEGIN;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid();
  p2 uuid := gen_random_uuid();
  cur timestamptz;
  r jsonb;
  seen int;
  bad text[] := '{}';
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z898.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (mer, 'z898-shop', own, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, '898-K1', 'core_monthly', true, 'active', 3);
  -- p1 carries the stock we change; p2 is the other product that moves the cursor.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available, updated_at)
    VALUES (p1, mer, 'p1', 10, 100, true, now() - interval '5 hours'),
           (p2, mer, 'p2', 20, 100, true, now() - interval '4 hours');
  -- The timestamps above arrive overwritten: 1131's opening-balance trigger runs
  -- AFTER INSERT and stamps updated_at = now(), so without this the first pull's
  -- cursor lands on the transaction's now() instead of on the newest row and every
  -- case below starts with nothing behind the cursor. A write that touches no stock
  -- column does not fire the accountant (BEFORE UPDATE OF stock_quantity, shelf_qty,
  -- store_qty), so it puts the two rows where the cases need them.
  UPDATE public.products SET updated_at = now() - interval '5 hours' WHERE id = p1;
  UPDATE public.products SET updated_at = now() - interval '4 hours' WHERE id = p2;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', own, 'role', 'authenticated')::text, true);

  r := public.cashier_sync_pull(mer, NULL, NULL, NULL);
  ASSERT r->>'ok' = 'true', '898 setup: the first pull failed';
  cur := (r->'cursor'->>'products_since')::timestamptz;
  -- The guarantee, not the value: the cursor covers everything the pull delivered
  -- and does not run past the moment the pull ran. An assertion that the cursor
  -- equals one column's maximum breaks every time a writer starts moving that
  -- column, which is what happened here, and it never catches the case it matters
  -- for - a cursor that is behind a row it already delivered.
  ASSERT cur IS NOT NULL AND cur >= now() - interval '4 hours' AND cur <= now(),
    '898 setup: the starting cursor does not cover what the first pull delivered: '
      || coalesce(cur::text, 'null');

  -- A: the merchant stock screen, with another product moving the cursor past it.
  -- The reset is explicit, so the trigger leaves it alone (case D) and p1 starts
  -- behind the cursor on both the fixed head and the mutation head.
  UPDATE public.products SET updated_at = now() - interval '5 hours' WHERE id = p1;
  PERFORM public.set_stock_absolute(p1, 7, NULL);
  UPDATE public.products SET name = 'p2b', updated_at = now() - interval '3 hours' WHERE id = p2;
  r := public.cashier_sync_pull(mer, cur, NULL, NULL);
  SELECT count(*) INTO seen FROM jsonb_array_elements(r->'products') x
   WHERE (x->>'id')::uuid = p1 AND (x->>'stock')::numeric = 7;
  IF seen <> 1 THEN
    bad := array_append(bad, 'A: set_stock_absolute did not move products.updated_at, so the stock change never reached the incremental pull');
  END IF;
  cur := (r->'cursor'->>'products_since')::timestamptz;

  -- B: the +/- adjustment, from behind the cursor this case inherits.
  UPDATE public.products SET updated_at = now() - interval '3 hours 30 minutes' WHERE id = p1;
  PERFORM public.adjust_stock(p1, -2, NULL);
  UPDATE public.products SET name = 'p2c', updated_at = now() - interval '2 hours' WHERE id = p2;
  r := public.cashier_sync_pull(mer, cur, NULL, NULL);
  SELECT count(*) INTO seen FROM jsonb_array_elements(r->'products') x
   WHERE (x->>'id')::uuid = p1 AND (x->>'stock')::numeric = 5;
  IF seen <> 1 THEN
    bad := array_append(bad, 'B: adjust_stock did not move products.updated_at, so the adjusted stock never reached the incremental pull');
  END IF;
  cur := (r->'cursor'->>'products_since')::timestamptz;

  -- C: a writer that never mentions updated_at.
  UPDATE public.products SET updated_at = now() - interval '2 hours 30 minutes' WHERE id = p1;
  UPDATE public.products SET stock_quantity = 3 WHERE id = p1;
  UPDATE public.products SET name = 'p2d', updated_at = now() - interval '1 hour' WHERE id = p2;
  r := public.cashier_sync_pull(mer, cur, NULL, NULL);
  SELECT count(*) INTO seen FROM jsonb_array_elements(r->'products') x
   WHERE (x->>'id')::uuid = p1 AND (x->>'stock')::numeric = 3;
  IF seen <> 1 THEN
    bad := array_append(bad, 'C: a plain stock write never reached the incremental pull');
  END IF;
  cur := (r->'cursor'->>'products_since')::timestamptz;

  -- D: a deliberate timestamp is kept.
  -- The vehicle is a non-stock column, not stock_quantity: 1131's accounting trigger stamps
  -- updated_at = now() on every stock write, so a stock write is no longer the plain products
  -- UPDATE this case is about. The property being tested - 898's trigger fills the column only
  -- when the writer left it alone - is unchanged, and a writer who sets it on a stock write is
  -- now overridden by the accountant by design.
  UPDATE public.products SET name = 'p1 renamed',
         updated_at = timestamptz '2020-01-01 00:00:00+00' WHERE id = p1;
  IF (SELECT updated_at FROM public.products WHERE id = p1) <> timestamptz '2020-01-01 00:00:00+00' THEN
    bad := array_append(bad, 'D: the trigger overwrote a timestamp the writer set on purpose');
  END IF;

  IF coalesce(array_length(bad, 1), 0) > 0 THEN
    RAISE EXCEPTION '898: % case(s) failed: %', array_length(bad, 1), array_to_string(bad, ' | ');
  END IF;
END $$;
ROLLBACK;
