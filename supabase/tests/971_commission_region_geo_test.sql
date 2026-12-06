-- 971: the order and ride fallback resolves through the real boundary data.
--
-- This file was NOT run on the machine that wrote it: that database has no PostGIS
-- and no geo chain, so it cannot resolve a point to a region at all. It is written
-- as a real assertion rather than skipped or stubbed, which means it runs only
-- where the boundary tables exist, and it fails loudly where they do not. That is
-- deliberate: a database that cannot resolve a point to a region cannot prove any
-- regional money path, and that is worth knowing rather than skipping past.
--
-- The boundary is the file's own fixture, so it does not depend on production
-- boundary data being present. Everything else is rolled back.
BEGIN;

DO $$
DECLARE
  v_region uuid := gen_random_uuid();
  v_merchant uuid := gen_random_uuid();
  v_order uuid := gen_random_uuid();
  v_member uuid := gen_random_uuid();
  v_resolved uuid;
BEGIN
  IF to_regclass('public.geo_admin_boundaries') IS NULL THEN
    RAISE EXCEPTION '971: public.geo_admin_boundaries does not exist, so this database cannot resolve a point to a region and no regional money path can be proven on it';
  END IF;

  INSERT INTO public.regions(id,code,parent_region_id,type,name_ar,name_en)
  VALUES (v_region,'971-GEO-G',NULL,'governorate','971 geo','971 Geo');

  -- A one-hundredth-of-a-degree square at level 1 (governorate) around (30.05, 31.25).
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref)
  VALUES (v_region, 1,
    ST_Multi(ST_GeomFromText('POLYGON((31.24 30.04, 31.26 30.04, 31.26 30.06, 31.24 30.06, 31.24 30.04))', 4326)),
    '971 test fixture', '971 test fixture');

  INSERT INTO public.merchants(id, name, latitude, longitude)
  VALUES (v_merchant, '971 geo merchant', 30.05, 31.25);
  INSERT INTO public.orders(id, merchant_id, subtotal, total_amount)
  VALUES (v_order, v_merchant, 100, 100);
  INSERT INTO public.users(id, email, role, user_type)
  VALUES (v_member, v_member::text||'@example.invalid', 'driver', 'driver');

  -- No recorded region, so it has to resolve through the order.
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, region_id)
  VALUES (v_member, 'order', v_order, 100, 10, 10, 90, 'EGP', 'computed', NULL);

  v_resolved := public._commission_region(NULL, 'order', v_order);
  IF v_resolved IS DISTINCT FROM v_region THEN
    RAISE EXCEPTION '971: an order inside the governorate boundary resolved to %, expected %', v_resolved, v_region;
  END IF;

  IF (public._commission_region_totals(ARRAY[v_region])->>'assigned')::numeric < 10 THEN
    RAISE EXCEPTION '971: the commission resolved to the region but the aggregation did not count it there (assigned %)',
      public._commission_region_totals(ARRAY[v_region])->>'assigned';
  END IF;

  RAISE NOTICE '971_commission_region_geo_test: all assertions passed';
END $$;

SELECT 'PASS: 971_commission_region_geo_test.sql' AS result;
ROLLBACK;
