-- Run after migration 758.
-- Four shop-side SELECT policies passed every active admin through a bare
-- is_admin(): merchant_staff_events, dine_in_tables, product_inventory,
-- service_reviews. Proved here on the final state:
--   A. structure: those four policies carry the region-aware helper and no
--      bare is_admin() arm. dine_in_tables is asserted structurally only - a
--      row there needs a branch, and its admin arm is the same helper call the
--      three row-level tables below exercise with real rows.
--   B. a regional admin reads only his own region's rows (staff audit rows,
--      inventory, provider reviews via the provider's coordinates); a plain
--      member sees none of them.
--   C. the country admin and the platform owner keep full sight; the merchant
--      owner keeps his own shop.
--   D. the ADR-143 NULL-region arm added by this migration: a merchant or
--      provider with no map pin keeps exactly the access its own write policy
--      gives - the owner and the country level, never a regional admin.
-- The POS tables are not touched by 758 (359 already scoped them) and are not
-- asserted here.
--
-- The synthetic regions sit on open ocean at 0,0 and -1,-1 with level-3
-- polygons, so no real boundary contains the fixture points and the depth-3
-- child refinement never applies. The premise ASSERTS name a broken fixture
-- instead of leaving a 0 count to be blamed on the policy.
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
  pn   uuid := gen_random_uuid();  -- service provider with no coordinates
  proda uuid := gen_random_uuid();
  prodb uuid := gen_random_uuid();
  prodn uuid := gen_random_uuid();
  reva uuid := gen_random_uuid();
  revb uuid := gen_random_uuid();
  revn uuid := gen_random_uuid();
  n int;
  bad text;
BEGIN
  -- ------------------------------------------------------------ A. structure --
  SELECT string_agg(tablename || '.' || policyname, ', ') INTO bad
    FROM pg_policies
   WHERE schemaname = 'public'
     AND ((tablename = 'merchant_staff_events' AND policyname = 'merchant_staff_events_owner_read')
       OR (tablename = 'dine_in_tables' AND policyname = 'dine_in_tables_read')
       OR (tablename = 'product_inventory' AND policyname = 'inventory_select_merchant')
       OR (tablename = 'service_reviews' AND policyname = 'service_reviews_select_admin'))
     AND (coalesce(qual, '') LIKE '%is_admin()%'
          OR coalesce(qual, '') NOT LIKE '%admin_has_row_permission%');
  ASSERT bad IS NULL, '758: policy still on the bare is_admin() arm: ' || bad;
  ASSERT (SELECT count(*) FROM pg_policies WHERE schemaname = 'public'
            AND tablename = 'product_inventory' AND policyname = 'inventory_select_merchant') = 1,
    '758: inventory_select_merchant missing';

  -- ------------------------------------------------------------- fixtures --
  -- The same root region _ops_scope_region(NULL) uses, so the NULL-region arm
  -- and the country admin's assignment cannot disagree about which root it is.
  SELECT public._ops_scope_region(NULL) INTO root;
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

  INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
    delivery_fee, min_order, delivery_time_min, rating, latitude, longitude) VALUES
    (ma, sh, 'zz758 store A', 'zz758-a@zz758.invalid', 'restaurant', 'active', true, 15, 0, 30, 5.0, 0.01, 0.01),
    (mb, sh, 'zz758 store B', 'zz758-b@zz758.invalid', 'restaurant', 'active', true, 15, 0, 30, 5.0, -0.99, -0.99),
    (mn, ow, 'zz758 store no pin', 'zz758-np@zz758.invalid', 'restaurant', 'active', true, 15, 0, 30, 5.0, NULL, NULL);

  INSERT INTO public.service_providers(id, user_id, name, category_type, latitude, longitude) VALUES
    (pa, sh, 'zz758 provider A', 'plumbing', 0.015, 0.015),
    (pb, sh, 'zz758 provider B', 'plumbing', -0.985, -0.985),
    (pn, sh, 'zz758 provider no pin', 'plumbing', NULL, NULL);

  INSERT INTO public.products(id, merchant_id, name, price, is_available) VALUES
    (proda, ma, 'zz758 product A', 10, true),
    (prodb, mb, 'zz758 product B', 10, true),
    (prodn, mn, 'zz758 product no pin', 10, true);
  -- product_inventory rows come from trg_auto_sync_product_inventory on the
  -- products insert above (unique on product_id, so they are never inserted
  -- by hand).

  INSERT INTO public.merchant_staff_events(merchant_id, kind, detail) VALUES
    (ma, 'created', '{}'::jsonb), (mb, 'created', '{}'::jsonb), (mn, 'created', '{}'::jsonb);

  INSERT INTO public.service_reviews(id, user_id, category_type, provider_id, rating, comment) VALUES
    (reva, sh, 'plumbing', pa, 5, 'zz758 review A'),
    (revb, sh, 'plumbing', pb, 4, 'zz758 review B'),
    (revn, sh, 'plumbing', pn, 3, 'zz758 review no pin');

  -- --------------------------------------------------- premise: the fixtures --
  -- Region resolution is geospatial, so a fixture that stops resolving turns
  -- every count below into a 0 that looks like a policy failure. Name it here.
  ASSERT public._merchant_region_id(ma) = ra,
    format('758 premise: merchant A resolves to %s, not region A', coalesce(public._merchant_region_id(ma)::text, 'NULL'));
  ASSERT public._merchant_region_id(mb) = rb,
    format('758 premise: merchant B resolves to %s, not region B', coalesce(public._merchant_region_id(mb)::text, 'NULL'));
  ASSERT public._merchant_region_id(mn) IS NULL,
    '758 premise: the pin-less merchant resolved to a region';
  ASSERT public._provider_region_id(pa) = ra,
    format('758 premise: provider A resolves to %s, not region A', coalesce(public._provider_region_id(pa)::text, 'NULL'));
  ASSERT public._provider_region_id(pn) IS NULL,
    '758 premise: the pin-less provider resolved to a region';
  ASSERT (SELECT count(*) FROM public.merchant_staff_events WHERE merchant_id IN (ma, mb, mn)) = 3,
    '758 premise: the staff audit rows were not created';
  ASSERT (SELECT count(*) FROM public.product_inventory WHERE merchant_id IN (ma, mb, mn)) = 3,
    '758 premise: the products trigger did not create three inventory rows';
  ASSERT (SELECT count(*) FROM public.service_reviews WHERE comment LIKE 'zz758 review%') = 3,
    '758 premise: the review rows were not created';

  -- ----------------------------------------------------- B. the regional admin --
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT public.admin_has_row_permission('MERCHANT_VIEW', ra),
    '758 premise: admin A does not hold MERCHANT_VIEW in his own region';
  ASSERT NOT public.admin_has_row_permission('MERCHANT_VIEW', rb),
    '758 premise: admin A holds MERCHANT_VIEW outside his region';

  SELECT count(*) INTO n FROM public.merchant_staff_events WHERE merchant_id IN (ma, mb, mn);
  ASSERT n = 1, format('758: admin A sees %s staff audit rows, expected 1', n);
  ASSERT EXISTS (SELECT 1 FROM public.merchant_staff_events WHERE merchant_id = ma),
    '758: admin A lost his own region''s staff audit row';
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_staff_events WHERE merchant_id = mn),
    '758: admin A saw the pin-less merchant''s staff audit row';

  SELECT count(*) INTO n FROM public.product_inventory WHERE merchant_id IN (ma, mb, mn);
  ASSERT n = 1, format('758: admin A sees %s inventory rows, expected 1', n);
  ASSERT EXISTS (SELECT 1 FROM public.product_inventory WHERE merchant_id = ma),
    '758: admin A lost his own region''s inventory row';
  ASSERT NOT EXISTS (SELECT 1 FROM public.product_inventory WHERE merchant_id = mn),
    '758: admin A saw the pin-less merchant''s inventory row';

  SELECT count(*) INTO n FROM public.service_reviews WHERE comment LIKE 'zz758 review%';
  ASSERT n = 1, format('758: admin A sees %s provider reviews, expected 1', n);
  ASSERT EXISTS (SELECT 1 FROM public.service_reviews WHERE id = reva),
    '758: admin A lost his own region''s provider review';
  ASSERT NOT EXISTS (SELECT 1 FROM public.service_reviews WHERE id = revn),
    '758: admin A saw the pin-less provider''s review';

  -- ----------------------------------------------------- C. country admin --
  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  SELECT count(*) INTO n FROM public.merchant_staff_events WHERE merchant_id IN (ma, mb, mn);
  ASSERT n = 3, format('758: country admin sees %s staff audit rows, expected 3', n);
  ASSERT EXISTS (SELECT 1 FROM public.merchant_staff_events WHERE merchant_id = mn),
    '758: the country admin cannot see the pin-less merchant''s staff audit row (ADR-143)';
  SELECT count(*) INTO n FROM public.product_inventory WHERE merchant_id IN (ma, mb, mn);
  ASSERT n = 3, format('758: country admin sees %s inventory rows, expected 3', n);
  SELECT count(*) INTO n FROM public.service_reviews WHERE comment LIKE 'zz758 review%';
  ASSERT n = 3, format('758: country admin sees %s provider reviews, expected 3', n);

  -- ----------------------------------------------------- C. platform owner --
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  SELECT count(*) INTO n FROM public.merchant_staff_events WHERE merchant_id IN (ma, mb, mn);
  ASSERT n = 3, format('758: the platform owner sees %s staff audit rows, expected 3', n);

  -- ------------------------------------------- C. merchant owner, untouched --
  PERFORM set_config('request.jwt.claim.sub', sh::text, true);
  SELECT count(*) INTO n FROM public.merchant_staff_events WHERE merchant_id IN (ma, mb, mn);
  ASSERT n = 2, format('758: the merchant owner sees %s of his own staff audit rows, expected 2', n);
  SELECT count(*) INTO n FROM public.product_inventory WHERE merchant_id IN (ma, mb, mn);
  ASSERT n = 2, format('758: the merchant owner sees %s of his own inventory rows, expected 2', n);

  -- ------------------------------------------------------------ plain member --
  PERFORM set_config('request.jwt.claim.sub', pl::text, true);
  SELECT count(*) INTO n FROM public.merchant_staff_events WHERE merchant_id IN (ma, mb, mn);
  ASSERT n = 0, format('758: a plain member sees %s staff audit rows, expected 0', n);
  SELECT count(*) INTO n FROM public.product_inventory WHERE merchant_id IN (ma, mb, mn);
  ASSERT n = 0, format('758: a plain member sees %s inventory rows, expected 0', n);
  SELECT count(*) INTO n FROM public.service_reviews WHERE comment LIKE 'zz758 review%';
  ASSERT n = 0, format('758: a plain member sees %s provider reviews, expected 0', n);
END $$;

SELECT 'PASS758: shop-side reads follow the admin region' AS result;
ROLLBACK;
