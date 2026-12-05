-- 758: shop and cashier data follows the admin's own region.
--
-- The eleven policies 758 rewrote were the last bare is_admin() arms in the
-- admin surface: a village admin could read every merchant's POS customers,
-- debts, shifts, stock and price history (the five pos_* tables were FOR ALL,
-- so he could write them too), plus staff audit rows, dine-in tables, product
-- inventory and service-provider reviews.
--
-- Proved here on the final state:
--   A. structure - no bare is_admin() arm is left on the nine tables, and the
--      five pos_* tables carry the four per-command policies.
--   B. a regional admin reads only his own region's rows, on every one of the
--      four read shapes (pos_customers, merchant_staff_events,
--      product_inventory, service_reviews via the provider's coordinates).
--   C. he writes POS rows only in his region and only with MERCHANT_EDIT; a
--      merchant whose region cannot be resolved (no map pin) is refused, and
--      another region is refused.
--   D. the country admin and the platform owner keep full sight; the merchant
--      owner keeps his own shop; a stranger sees nothing.
--
-- The synthetic regions sit on open ocean at 0,0 and -1,-1 with level-3
-- polygons, so no real boundary contains the fixture points and the depth-3
-- child refinement never applies (geo_region_for_point stops at the HIGH
-- polygon match).
BEGIN;

DO $$
DECLARE
  ow   uuid := gen_random_uuid();  -- platform owner
  sh   uuid := gen_random_uuid();  -- merchant owner (plain customer)
  ad   uuid := gen_random_uuid();  -- regional admin, region A
  ca   uuid := gen_random_uuid();  -- country-level admin (root, descendants)
  pl   uuid := gen_random_uuid();  -- plain member, no ties
  root uuid;
  ra   uuid := gen_random_uuid();
  rb   uuid := gen_random_uuid();
  ma   uuid := gen_random_uuid();  -- merchant inside region A
  mb   uuid := gen_random_uuid();  -- merchant inside region B
  mn   uuid := gen_random_uuid();  -- merchant with no pin
  pa   uuid := gen_random_uuid();  -- service provider inside region A
  pb   uuid := gen_random_uuid();  -- service provider inside region B
  proda uuid := gen_random_uuid();
  prodb uuid := gen_random_uuid();
  reva uuid := gen_random_uuid();
  revb uuid := gen_random_uuid();
  n int;
  blocked boolean;
  bad text;
BEGIN
  -- ------------------------------------------------------------ A. structure --
  SELECT string_agg(tablename || '.' || policyname, ', ') INTO bad
    FROM pg_policies
   WHERE schemaname = 'public'
     AND tablename IN ('pos_customers','pos_debt_ledger','pos_shifts','pos_stock_moves',
                       'pos_price_history','merchant_staff_events','dine_in_tables',
                       'product_inventory','service_reviews')
     AND coalesce(qual, '') || ' ' || coalesce(with_check, '') LIKE '%is_admin()%';
  ASSERT bad IS NULL, '758: a bare is_admin() arm survived in ' || bad;

  SELECT string_agg(x, ', ') INTO bad
    FROM (VALUES
      ('pos_customers','pos_customers_admin_select'),
      ('pos_customers','pos_customers_admin_insert'),
      ('pos_customers','pos_customers_admin_update'),
      ('pos_customers','pos_customers_admin_delete'),
      ('pos_debt_ledger','pos_debt_ledger_admin_select'),
      ('pos_debt_ledger','pos_debt_ledger_admin_insert'),
      ('pos_debt_ledger','pos_debt_ledger_admin_update'),
      ('pos_debt_ledger','pos_debt_ledger_admin_delete'),
      ('pos_shifts','pos_shifts_admin_select'),
      ('pos_shifts','pos_shifts_admin_insert'),
      ('pos_shifts','pos_shifts_admin_update'),
      ('pos_shifts','pos_shifts_admin_delete'),
      ('pos_stock_moves','pos_stock_moves_admin_select'),
      ('pos_stock_moves','pos_stock_moves_admin_insert'),
      ('pos_stock_moves','pos_stock_moves_admin_update'),
      ('pos_stock_moves','pos_stock_moves_admin_delete'),
      ('pos_price_history','pos_price_history_admin_select'),
      ('pos_price_history','pos_price_history_admin_insert'),
      ('pos_price_history','pos_price_history_admin_update'),
      ('pos_price_history','pos_price_history_admin_delete')
    ) v(t, p)
   WHERE NOT EXISTS (SELECT 1 FROM pg_policies
                      WHERE schemaname = 'public' AND tablename = v.t AND policyname = v.p);
  ASSERT bad IS NULL, '758: missing per-command policies ' || bad;

  -- ------------------------------------------------------------- fixtures --
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  ASSERT root IS NOT NULL, '758: no root region on this database';

  INSERT INTO auth.users(id, email)
    SELECT z, z::text || '@zz758.invalid'
      FROM unnest(ARRAY[ow, sh, ad, ca, pl]) z;
  INSERT INTO public.users(id, email, role)
    SELECT z, z::text || '@zz758.invalid', 'customer' FROM unnest(ARRAY[ow, sh, ad, ca, pl]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  UPDATE public.users SET role = 'admin' WHERE id IN (ad, ca);

  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id) VALUES
    (ra, 'ZZ758A', 'village', '758 A', 'zz758 A', root),
    (rb, 'ZZ758B', 'village', '758 B', 'zz758 B', root);
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref) VALUES
    (ra, 3, ST_Multi(ST_GeomFromText('POLYGON((0 0, 0.02 0, 0.02 0.02, 0 0.02, 0 0))', 4326)),
         'zz758', 'zz758-a'),
    (rb, 3, ST_Multi(ST_GeomFromText('POLYGON((-1 -1, -0.98 -1, -0.98 -0.98, -1 -0.98, -1 -1))', 4326)),
         'zz758', 'zz758-b');

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
    (ad, ow, true), (ca, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES
    (ad, ra, 'self'), (ca, root, 'descendants');
  -- MERCHANT_VIEW is in the default matrix; MERCHANT_EDIT is not, so a POS write
  -- needs this explicit grant (758's intended split: shop money is not default).
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id) VALUES
    (ad, 'MERCHANT_EDIT', ow, ra);

  INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
    delivery_fee, min_order, delivery_time_min, rating, latitude, longitude) VALUES
    (ma, sh, 'zz758 store A', 'zz758-a@zz758.invalid', 'restaurant', 'active', true, 15, 0, 30, 5.0, 0.01, 0.01),
    (mb, sh, 'zz758 store B', 'zz758-b@zz758.invalid', 'restaurant', 'active', true, 15, 0, 30, 5.0, -0.99, -0.99),
    (mn, ow, 'zz758 store no pin', 'zz758-np@zz758.invalid', 'restaurant', 'active', true, 15, 0, 30, 5.0, NULL, NULL);

  INSERT INTO public.service_providers(id, user_id, name, category_type, latitude, longitude) VALUES
    (pa, sh, 'zz758 provider A', 'plumbing', 0.015, 0.015),
    (pb, sh, 'zz758 provider B', 'plumbing', -0.985, -0.985);

  INSERT INTO public.products(id, merchant_id, name, price, is_available) VALUES
    (proda, ma, 'zz758 product A', 10, true),
    (prodb, mb, 'zz758 product B', 10, true);

  INSERT INTO public.pos_customers(merchant_id, name, phone) VALUES
    (ma, 'zz758 customer A', '01000000001'),
    (mb, 'zz758 customer B', '01000000002'),
    (mn, 'zz758 customer no pin', '01000000003');
  INSERT INTO public.merchant_staff_events(merchant_id, kind, detail) VALUES
    (ma, 'created', '{}'::jsonb), (mb, 'created', '{}'::jsonb);
  -- product_inventory rows come from trg_auto_sync_product_inventory on the
  -- products insert above (unique on product_id, so they are never inserted
  -- by hand).
  INSERT INTO public.service_reviews(id, user_id, category_type, provider_id, rating, comment) VALUES
    (reva, sh, 'plumbing', pa, 5, 'zz758 review A'),
    (revb, sh, 'plumbing', pb, 4, 'zz758 review B');

  -- The POS write path is exercised directly, so the table needs the grant the
  -- policies then filter (RLS, not a missing privilege, must be what refuses).
  GRANT INSERT ON public.pos_customers TO authenticated;

  -- ------------------------------------------------- B/C. the regional admin --
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role', 'authenticated', true);

  SELECT count(*) INTO n FROM public.pos_customers WHERE name LIKE 'zz758 customer%';
  ASSERT n = 1, format('758: admin A sees %s POS customers, expected 1', n);
  ASSERT EXISTS (SELECT 1 FROM public.pos_customers WHERE merchant_id = ma),
    '758: admin A lost his own region''s POS customer';

  SELECT count(*) INTO n FROM public.merchant_staff_events WHERE merchant_id IN (ma, mb);
  ASSERT n = 1, format('758: admin A sees %s staff audit rows, expected 1', n);

  SELECT count(*) INTO n FROM public.product_inventory WHERE merchant_id IN (ma, mb);
  ASSERT n = 1, format('758: admin A sees %s inventory rows, expected 1', n);

  SELECT count(*) INTO n FROM public.service_reviews WHERE comment LIKE 'zz758 review%';
  ASSERT n = 1, format('758: admin A sees %s provider reviews, expected 1', n);
  ASSERT EXISTS (SELECT 1 FROM public.service_reviews WHERE id = reva),
    '758: admin A lost his own region''s provider review';

  INSERT INTO public.pos_customers(merchant_id, name) VALUES (ma, 'zz758 new A');

  blocked := false;
  BEGIN
    INSERT INTO public.pos_customers(merchant_id, name) VALUES (mb, 'zz758 new B');
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  ASSERT blocked, '758: admin A wrote a POS row in another region';

  blocked := false;
  BEGIN
    INSERT INTO public.pos_customers(merchant_id, name) VALUES (mn, 'zz758 new NP');
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  ASSERT blocked, '758: admin A wrote a POS row whose region cannot be resolved';

  -- --------------------------------------- C2. same admin, grant withdrawn --
  PERFORM set_config('role', 'none', true);
  DELETE FROM public.admin_permission_grants
   WHERE admin_id = ad AND permission = 'MERCHANT_EDIT';
  PERFORM set_config('role', 'authenticated', true);

  SELECT count(*) INTO n FROM public.pos_customers WHERE name LIKE 'zz758 customer%';
  ASSERT n = 1, '758: MERCHANT_VIEW (default) stopped reading when MERCHANT_EDIT was withdrawn';
  blocked := false;
  BEGIN
    INSERT INTO public.pos_customers(merchant_id, name) VALUES (ma, 'zz758 no edit');
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  ASSERT blocked, '758: a POS write went through without MERCHANT_EDIT';

  -- ----------------------------------------------------- D. country admin --
  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  SELECT count(*) INTO n FROM public.pos_customers WHERE name LIKE 'zz758 customer%';
  ASSERT n = 3, format('758: country admin sees %s POS customers, expected 3', n);
  SELECT count(*) INTO n FROM public.service_reviews WHERE comment LIKE 'zz758 review%';
  ASSERT n = 2, format('758: country admin sees %s provider reviews, expected 2', n);

  -- ----------------------------------------------------- D. platform owner --
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  SELECT count(*) INTO n FROM public.pos_customers WHERE name LIKE 'zz758 customer%';
  ASSERT n = 3, format('758: the platform owner sees %s POS customers, expected 3', n);

  -- ------------------------------------------- D. merchant owner, untouched --
  PERFORM set_config('request.jwt.claim.sub', sh::text, true);
  SELECT count(*) INTO n FROM public.pos_customers WHERE name LIKE 'zz758 customer%';
  ASSERT n = 2, format('758: the merchant owner sees %s of his own POS customers, expected 2 (A and B)', n);
  ASSERT EXISTS (SELECT 1 FROM public.pos_customers WHERE merchant_id = ma),
    '758: the merchant arm lost the owner''s own shop';

  -- ------------------------------------------------------------ D. stranger --
  PERFORM set_config('request.jwt.claim.sub', pl::text, true);
  SELECT count(*) INTO n FROM public.pos_customers WHERE name LIKE 'zz758 customer%';
  ASSERT n = 0, format('758: a plain member sees %s POS customers, expected 0', n);
  SELECT count(*) INTO n FROM public.product_inventory WHERE merchant_id IN (ma, mb);
  ASSERT n = 0, format('758: a plain member sees %s inventory rows, expected 0', n);
END $$;

SELECT 'PASS758: POS and shop reads follow the admin region, POS writes need MERCHANT_EDIT, unresolved region is country-admin only' AS result;
ROLLBACK;
