-- 1310: merchant_inventory_page returns one page of a merchant's stock rows plus the
-- count of rows matching the search, as a single jsonb row that no row cap can shorten.
--
--   A  page one of a known order            -> exactly the first two of that order, total = all
--   B  walking every page, two at a time    -> the concatenation IS the whole order: no
--                                              repeat, no gap, no product seen twice at a tie
--   C  offset past the end                  -> no items, and the TRUE total, not 0
--   D  search by name / name_ar / barcode   -> one row each, and total follows the search
--   E  p_limit 5000                         -> the payload reports the clamp (200)
--   F  a product with no stock row          -> not on the page, not in the total
--   G  another merchant's products          -> never returned, at any offset
--   H  a caller who does not own the shop   -> 'Not authorized', no rows
--   I  privileges                           -> authenticated may execute, anon may not
--   J  a blank search string                -> no filter, same as no search
--
-- Case E asserts what the function does, not what it was meant to do: the clamp to 200 is
-- written into the function and is part of its contract. Case B is the one that would catch
-- a missing tiebreaker, which is the defect the catalogue side already paid for: with a
-- sort that has no unique last key, a tie sits across a page boundary and a merchant
-- scrolling sees one product twice and never sees another.
--
-- Nothing here pins a date or a timestamp, and nothing stubs a function: the real
-- merchant_inventory_page runs against real products rows.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $t$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_m2 uuid := gen_random_uuid();
  v_untracked uuid := gen_random_uuid();
  v_r jsonb;
  v_r2 jsonb;
  v_all uuid[];
  v_walked text[] := ARRAY[]::text[];
  v_ids text[];
  v_n int;
  v_i int;
  v_bad text[] := ARRAY[]::text[];
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z1310.owner@example.invalid');
  INSERT INTO auth.users(id, email) VALUES (v_other, 'z1310.other@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'z1310-shop', v_owner, 'food', 'active');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m2, 'z1310-other-shop', v_other, 'food', 'active');

  INSERT INTO public.products(merchant_id, name, name_ar, barcode, price, stock_quantity)
    VALUES
      (v_m, 'alpha tea',    NULL,     '6221001', 10, 0),
      (v_m, 'beta coffee',  'قهوة',    NULL,      10, 5),
      (v_m, 'gamma sugar',  NULL,     NULL,      10, 5),
      (v_m, 'delta salt',   NULL,     '6221002', 10, 9),
      (v_m, 'epsilon rice', NULL,     NULL,      10, 12);
  -- No stock row: the board excludes it, so this read must exclude it too.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_untracked, v_m, 'zeta untracked', 10, NULL);
  INSERT INTO public.products(merchant_id, name, price, stock_quantity)
    VALUES (v_m2, 'other shop widget', 10, 1),
           (v_m2, 'other shop coffee', 10, 2);

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- The order this file promises, read straight from the table rather than assumed, so a
  -- trigger that rewrites stock_quantity during the inserts cannot make the expectations
  -- disagree with the data.
  SELECT array_agg(p.id ORDER BY p.stock_quantity, p.id) INTO v_all
    FROM public.products p
   WHERE p.merchant_id = v_m AND p.stock_quantity IS NOT NULL;
  ASSERT array_length(v_all, 1) = 5,
    '1310 setup: expected 5 tracked products, found ' || COALESCE(array_length(v_all, 1), 0);

  -- A: page one of a known order.
  v_r := public.merchant_inventory_page(v_m, 2, 0);
  SELECT array_agg(e.value ->> 'id') INTO v_ids FROM jsonb_array_elements(v_r -> 'items') e;
  ASSERT v_ids = ARRAY[v_all[1]::text, v_all[2]::text],
    '1310 A: page one must be the first two of the order: ' || COALESCE(v_ids::text, 'NULL');
  ASSERT (v_r ->> 'total')::int = 5,
    '1310 A: total must be every matching row, got ' || (v_r ->> 'total');

  -- B: walking every page reproduces the whole order, exactly once each.
  FOR v_i IN 0..2 LOOP
    v_r := public.merchant_inventory_page(v_m, 2, v_i * 2);
    SELECT v_walked || COALESCE(array_agg(e.value ->> 'id'), ARRAY[]::text[])
      INTO v_walked
      FROM jsonb_array_elements(v_r -> 'items') e;
  END LOOP;
  ASSERT v_walked = ARRAY[v_all[1]::text, v_all[2]::text, v_all[3]::text,
                         v_all[4]::text, v_all[5]::text],
    '1310 B: walking the pages must reproduce the order once each, got ' || v_walked::text;

  -- C: a page past the end is empty, and the total is still the truth.
  v_r := public.merchant_inventory_page(v_m, 2, 99);
  ASSERT jsonb_array_length(v_r -> 'items') = 0,
    '1310 C: a page past the end must carry no items, found ' || (v_r ->> 'items');
  ASSERT (v_r ->> 'total')::int = 5,
    '1310 C: a page past the end must still report the true total, got ' || (v_r ->> 'total');

  -- D: search, and the total follows the search rather than the catalogue.
  v_r := public.merchant_inventory_page(v_m, 50, 0, 'coffee');
  ASSERT jsonb_array_length(v_r -> 'items') = 1 AND (v_r ->> 'total')::int = 1,
    '1310 D: a name search must return one row and one total: ' || v_r::text;
  v_r := public.merchant_inventory_page(v_m, 50, 0, 'قهو');
  ASSERT jsonb_array_length(v_r -> 'items') = 1 AND (v_r ->> 'total')::int = 1,
    '1310 D: an Arabic name search must return one row and one total: ' || v_r::text;
  v_r := public.merchant_inventory_page(v_m, 50, 0, '6221');
  ASSERT jsonb_array_length(v_r -> 'items') = 2 AND (v_r ->> 'total')::int = 2,
    '1310 D: a barcode substring must match both barcodes: ' || v_r::text;

  -- E: the clamp is the contract, not an accident.
  v_r := public.merchant_inventory_page(v_m, 5000, 0);
  ASSERT (v_r ->> 'limit')::int = 200,
    '1310 E: p_limit 5000 must report the clamp of 200, got ' || (v_r ->> 'limit');
  ASSERT jsonb_array_length(v_r -> 'items') = 5,
    '1310 E: the clamp must not drop rows that exist, found '
      || jsonb_array_length(v_r -> 'items');

  -- F: a product with no stock row is not inventory.
  SELECT count(*) INTO v_n
    FROM jsonb_array_elements(v_r -> 'items') e
   WHERE e.value ->> 'id' = v_untracked::text;
  ASSERT v_n = 0, '1310 F: a product with a NULL stock_quantity appeared on the page';

  -- G: another merchant's products never appear.
  SELECT count(*) INTO v_n
    FROM jsonb_array_elements(v_r -> 'items') e
   WHERE (e.value ->> 'name') LIKE 'other shop%';
  ASSERT v_n = 0, '1310 G: another merchant''s product appeared on the page, ' || v_n || ' of them';
  -- The other shop sees its own two rows, read as its own owner: the guard is the same
  -- door for everyone, so reading it as this merchant's owner would only re-prove case H.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_other, 'role', 'authenticated')::text, true);
  v_r2 := public.merchant_inventory_page(v_m2, 50, 0);
  ASSERT (v_r2 ->> 'total')::int = 2,
    '1310 G: the other shop must see its own two rows, got ' || (v_r2 ->> 'total');
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- H: a caller who does not own the shop is refused, and gets no rows with the refusal.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_other, 'role', 'authenticated')::text, true);
  BEGIN
    v_r := public.merchant_inventory_page(v_m, 10, 0);
    v_bad := v_bad || 'H: a non-owner read succeeded and returned '
      || COALESCE(jsonb_array_length(v_r -> 'items'), -1) || ' rows';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%Not authorized%' THEN
      v_bad := v_bad || ('H: refused with the wrong reason: ' || SQLERRM);
    END IF;
  END;
  ASSERT COALESCE(array_length(v_bad, 1), 0) = 0, '1310: ' || array_to_string(v_bad, ' | ');

  -- I: the privilege that matters is the one anon must not have.
  ASSERT has_function_privilege('authenticated',
    'public.merchant_inventory_page(uuid, integer, integer, text)', 'EXECUTE'),
    '1310 I: authenticated must be able to execute the page read';
  ASSERT NOT has_function_privilege('anon',
    'public.merchant_inventory_page(uuid, integer, integer, text)', 'EXECUTE'),
    '1310 I: anon must not be able to execute the page read';

  -- J: a blank search is no search.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_r := public.merchant_inventory_page(v_m, 50, 0, '   ');
  ASSERT (v_r ->> 'total')::int = 5,
    '1310 J: a blank search must not filter, got total ' || (v_r ->> 'total');
  ASSERT (v_r -> 'search') = 'null'::jsonb,
    '1310 J: a blank search must be reported as no search, got ' || (v_r ->> 'search');
END
$t$;
ROLLBACK;
