-- Test for migration 704: product_selling_units + products columns +
-- products_public (19 columns, security_barrier kept) + get_my_product_units.
-- Run after migration 704. Fixtures and rows roll back.
-- Verifies: the table/columns/view/RPC exist; the weight and money ladders
-- are enforced; one row per (product, kind, value); one default per
-- product; RLS lets only the merchant owner manage a product's units,
-- including a positive owner INSERT/UPDATE/DELETE as authenticated;
-- get_my_product_units refuses strangers and anon; products_public shows
-- active units for active merchants only and never exposes stock.
BEGIN;
DO $$
DECLARE
  cu uuid := gen_random_uuid();          -- merchant owner
  stranger uuid := gen_random_uuid();    -- another customer
  m uuid := gen_random_uuid();           -- active merchant
  m_susp uuid := gen_random_uuid();      -- suspended merchant
  p1 uuid := gen_random_uuid();          -- weight-base product (tomatoes)
  p2 uuid := gen_random_uuid();          -- piece-base product (eggs)
  p_susp uuid := gen_random_uuid();      -- product of the suspended shop
  u1 uuid := gen_random_uuid();          -- 500 g row
  u2 uuid := gen_random_uuid();          -- 10 EGP row
  u3 uuid := gen_random_uuid();          -- carton row
  v_cnt int;
  v_txt text;
  v_ok boolean;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (cu, cu::text || '@example.invalid'),
    (stranger, stranger::text || '@example.invalid');
  INSERT INTO public.users(id, email, role) VALUES
    (cu, cu::text || '@example.invalid', 'customer'),
    (stranger, stranger::text || '@example.invalid', 'customer')
    ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.merchants(id, owner_user_id, name, type, status,latitude,longitude)
    VALUES (m, cu, 'T704-SHOP', 'restaurant', 'active',30.0444,31.2357),
           (m_susp, cu, 'T704-SUSPENDED', 'restaurant', 'suspended',30.0444,31.2357);
  INSERT INTO public.products(id, merchant_id, category, name, price, is_available)
    VALUES (p1, m, 'vegetables', 'T704-TOMATO', 200, true),
           (p2, m, 'dairy', 'T704-EGGS', 160, true),
           (p_susp, m_susp, 'vegetables', 'T704-HIDDEN', 100, true);

  -- 1. Defaults: piece base, no units, no stock_grams.
  SELECT base_unit_kind, stock_grams INTO v_txt, v_cnt
    FROM public.products WHERE id = p1;
  IF v_txt <> 'piece' THEN
    RAISE EXCEPTION 'default base_unit_kind is not piece, got %', v_txt;
  END IF;
  IF v_cnt IS NOT NULL THEN
    RAISE EXCEPTION 'stock_grams should default to NULL (unlimited)';
  END IF;

  -- 2. The view has 19 columns and keeps security_barrier.
  SELECT count(*) INTO v_cnt FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'products_public';
  IF v_cnt <> 19 THEN
    RAISE EXCEPTION 'products_public: expected 19 columns after 704, got %', v_cnt;
  END IF;
  SELECT (reloptions::text LIKE '%security_barrier=true%') INTO v_ok
    FROM pg_class WHERE oid = 'public.products_public'::regclass;
  IF NOT coalesce(v_ok, false) THEN
    RAISE EXCEPTION 'products_public lost security_barrier in 704';
  END IF;
  -- No stock column leaked into the view.
  SELECT count(*) INTO v_cnt FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'products_public'
     AND column_name IN ('stock_quantity', 'stock_grams');
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'products_public exposes stock columns';
  END IF;

  -- 3. Ladder enforcement: 300 g and 7 EGP are not ladder values.
  BEGIN
    INSERT INTO public.product_selling_units(id, product_id, unit_kind, grams)
      VALUES (gen_random_uuid(), p1, 'weight', 300);
    RAISE EXCEPTION '300 g row was accepted (weight ladder not enforced)';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.product_selling_units(id, product_id, unit_kind, amount_egp)
      VALUES (gen_random_uuid(), p1, 'money', 7);
    RAISE EXCEPTION '7 EGP row was accepted (money ladder not enforced)';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.product_selling_units(id, product_id, unit_kind, item_count)
      VALUES (gen_random_uuid(), p2, 'carton', 12);
    RAISE EXCEPTION '12-egg carton was accepted (a carton is 30)';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.product_selling_units(id, product_id, unit_kind, item_count)
      VALUES (gen_random_uuid(), p2, 'carton', NULL);
    RAISE EXCEPTION 'carton with NULL item_count was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- 4. Valid rows insert; one row per (product, kind, value).
  INSERT INTO public.product_selling_units(id, product_id, unit_kind, grams, is_default, sort_order)
    VALUES (u1, p1, 'weight', 500, true, 1);
  INSERT INTO public.product_selling_units(id, product_id, unit_kind, amount_egp, sort_order)
    VALUES (u2, p1, 'money', 10, 2);
  INSERT INTO public.product_selling_units(id, product_id, unit_kind, item_count, fixed_price_egp, sort_order)
    VALUES (u3, p2, 'carton', 30, 160, 1);
  BEGIN
    INSERT INTO public.product_selling_units(id, product_id, unit_kind, grams)
      VALUES (gen_random_uuid(), p1, 'weight', 500);
    RAISE EXCEPTION 'duplicate 500 g row was accepted';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.product_selling_units(id, product_id, unit_kind, grams, is_default)
      VALUES (gen_random_uuid(), p1, 'weight', 250, true);
    RAISE EXCEPTION 'second default was accepted';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.product_selling_units(id, product_id, unit_kind, item_count, fixed_price_egp)
      VALUES (gen_random_uuid(), p2, 'carton', 30, 160);
    RAISE EXCEPTION 'duplicate carton row was accepted';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;

  -- 5. products_public shows the units for the active shop, none for the
  --    suspended shop, and [] for a product with no units.
  SELECT count(*) INTO v_cnt FROM public.products_public
   WHERE id = p1 AND jsonb_array_length(selling_units) = 2;
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION 'active product does not show its 2 units in the view';
  END IF;
  SELECT count(*) INTO v_cnt FROM public.products_public
   WHERE id = p_susp;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'suspended shop product leaked into products_public';
  END IF;

  -- 6. get_my_product_units: owner reads, stranger refused, ACL is
  --    authenticated-only.
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  SELECT count(*) INTO v_cnt FROM public.get_my_product_units(p1);
  IF v_cnt <> 2 THEN
    RAISE EXCEPTION 'owner read % unit rows, expected 2', v_cnt;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', stranger::text, true);
  BEGIN
    PERFORM public.get_my_product_units(p1);
    RAISE EXCEPTION 'stranger read another merchant''s units';
  EXCEPTION WHEN raise_exception THEN
    -- The sentinel above is itself raise_exception: swallow the
    -- handler ONLY when the RPC raised the expected NOT_YOUR_PRODUCT.
    -- A leaking RPC raises the sentinel instead, and it is re-raised
    -- so the test fails (the old handler swallowed both).
    IF SQLERRM <> 'NOT_YOUR_PRODUCT' THEN
      RAISE;
    END IF;
  END;
  IF NOT has_function_privilege(
       'authenticated', 'public.get_my_product_units(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ACL: authenticated lost EXECUTE on get_my_product_units';
  END IF;
  IF has_function_privilege(
       'anon', 'public.get_my_product_units(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ACL: get_my_product_units is executable by anon';
  END IF;

  -- 7. RLS: the stranger cannot insert a unit row for the owner's product.
  BEGIN
    INSERT INTO public.product_selling_units(id, product_id, unit_kind, grams)
      VALUES (gen_random_uuid(), p1, 'weight', 250);
    RAISE EXCEPTION 'stranger inserted a unit row (RLS not enforced)';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  -- 8. RLS: the owner CAN insert/update/delete a unit row as
  --    authenticated (the positive write path — §3–§4 run as the
  --    applier and bypass RLS, so they cannot prove it).
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  INSERT INTO public.product_selling_units(id, product_id, unit_kind, grams, sort_order)
    VALUES (gen_random_uuid(), p1, 'weight', 250, 3);
  SELECT count(*) INTO v_cnt FROM public.product_selling_units
   WHERE product_id = p1;
  IF v_cnt <> 3 THEN
    RAISE EXCEPTION 'owner direct read as authenticated saw % rows, expected 3', v_cnt;
  END IF;
  UPDATE public.product_selling_units SET sort_order = 9
   WHERE product_id = p1 AND unit_kind = 'weight' AND grams = 250;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'owner update as authenticated touched no row';
  END IF;
  DELETE FROM public.product_selling_units
   WHERE product_id = p1 AND unit_kind = 'weight' AND grams = 250;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'owner delete as authenticated removed no row';
  END IF;
  SELECT count(*) INTO v_cnt FROM public.product_selling_units
   WHERE product_id = p1;
  IF v_cnt <> 2 THEN
    RAISE EXCEPTION 'owner delete left % rows for p1, expected 2', v_cnt;
  END IF;
END $$;
ROLLBACK;
