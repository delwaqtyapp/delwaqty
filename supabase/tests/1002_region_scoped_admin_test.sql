-- 1002 pgTAP: an admin is not a country.
-- Run after migration 1002. Every fixture and resulting row is rolled back.
--
-- Three policies are in scope, and the assertions are per policy, positive as well as
-- negative: each persona block states what a region's admin MAY read and what an
-- out-of-region admin may NOT, so a policy that admits nobody fails as loudly as one
-- that admits everybody. Personas: the platform owner, a country admin, an admin
-- assigned to the merchant's region, an admin assigned to another region, an admin
-- with no assignment at all, and the merchant's own owner.
--
-- Mutation, in words: put a bare `is_admin()` back on any of the three and the
-- out-of-region admin and the unassigned admin both start reading that table, and the
-- assertion naming the table fails. Drop the owner arm and the merchant owner's
-- assertions fail. The staff arms 442 and 563 already had are kept verbatim: narrowing
-- them here would be a second change inside a security fix.
--
-- Fixtures are inserted with session_replication_role = replica: the subject here is
-- RLS, not the write paths, and those have their own suites. It also keeps the guard
-- triggers out of a fixture that is rolled back anyway.
--
-- The five pos_* owners this suite used to assert are not here, because 1002 no longer
-- touches them: 359 closed them with the same predicate inside a DO loop, so they were
-- already scoped, and rewriting them would have weakened the owner arm.

-- The NULL-region path is not duplicated here. 617_platform_discovery_8_25_test.sql:399-427
-- already pins it for a merchant with no coordinates, and every fixture in this suite has
-- coordinates so its region resolves normally. What this suite pins is the arm that
-- changed: an admin outside the merchant's region reads nothing.
--
BEGIN;
-- Assertions must be forced on, not inherited: with plpgsql.check_asserts off every ASSERT below is
-- a no-op and this file goes green having checked nothing. 984, 985, 999, 1000 and 1001 set it; this
-- one relied on the server default, which is the same blind-green pattern from the other side.
SET LOCAL plpgsql.check_asserts = on;

SELECT plan(3); -- three trailing ok()s over the policy text; every assertion above them is an ASSERT

CREATE FUNCTION pg_temp.as_uid(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

DO $fx$
DECLARE
  o     uuid := '00000000-0000-4000-8000-000000000001'; -- platform owner
  ac    uuid := '00000000-0000-4000-8000-0000000000a1'; -- country admin
  a1    uuid := '00000000-0000-4000-8000-0000000000b1'; -- admin, region 1
  a2    uuid := '00000000-0000-4000-8000-0000000000c1'; -- admin, region 2
  an    uuid := '00000000-0000-4000-8000-0000000000d1'; -- admin, no assignment
  own1  uuid := '00000000-0000-4000-8000-000000000011';
  own2  uuid := '00000000-0000-4000-8000-000000000012';
  r1    uuid := '00000000-0000-4000-8000-000000000021';
  r2    uuid := '00000000-0000-4000-8000-000000000022';
  m1    uuid := '00000000-0000-4000-8000-000000000031'; -- active, region 1
  m2    uuid := '00000000-0000-4000-8000-000000000032'; -- active, region 2
  br1   uuid := '00000000-0000-4000-8000-000000000041';
  br2   uuid := '00000000-0000-4000-8000-000000000042';
  din1  uuid := '00000000-0000-4000-8000-000000000091';
  din2  uuid := '00000000-0000-4000-8000-000000000092';
  evt1  bigint := 1002; -- merchant_staff_events.id is bigint GENERATED ALWAYS AS IDENTITY
  inv1  uuid := '00000000-0000-4000-8000-000000000151';
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (o,    '1002-owner@example.invalid'),
    (ac,   '1002-country@example.invalid'),
    (a1,   '1002-region1@example.invalid'),
    (a2,   '1002-region2@example.invalid'),
    (an,   '1002-unassigned@example.invalid'),
    (own1, '1002-m1-owner@example.invalid'),
    (own2, '1002-m2-owner@example.invalid');
  -- handle_new_user pre-creates these as customers; force the fixture roles
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (ac, a1, a2, an);
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
    VALUES (ac, o, true, o), (a1, o, true, o), (a2, o, true, o), (an, o, true, o);

  -- two regions, both root; the country admin is the one with 'descendants' on a
  -- root region, which is what _is_country_admin_uid reads.
  INSERT INTO public.regions(id, code, type, name_ar) VALUES
    (r1, '1002-R1', 'governorate', 'منطقة ١٠٠٢ الأولى'),
    (r2, '1002-R2', 'governorate', 'منطقة ١٠٠٢ الثانية');
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES
    (ac, r1, 'descendants'),
    (a1, r1, 'self'),
    (a2, r2, 'self');
  -- boundaries in the South Pacific so no real governorate contains the points
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref) VALUES
    (r1, 1, ST_Multi(ST_GeomFromText('POLYGON((-140.05 -45.05, -139.95 -45.05, -139.95 -44.95, -140.05 -44.95, -140.05 -45.05))', 4326)), 'test', '1002'),
    (r2, 1, ST_Multi(ST_GeomFromText('POLYGON((-139.05 -45.05, -138.95 -45.05, -138.95 -44.95, -139.05 -44.95, -139.05 -45.05))', 4326)), 'test', '1002');

  SET LOCAL session_replication_role = replica;

  INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
                               latitude, longitude, delivery_fee, min_order, delivery_time_min)
    VALUES
    (m1, own1, '1002 region 1 store', '1002-m1@example.invalid', 'restaurant', 'active', true, -45.0, -140.0, 10, 0, 30),
    (m2, own2, '1002 region 2 store', '1002-m2@example.invalid', 'restaurant', 'active', true, -45.0, -139.0, 10, 0, 30);

  INSERT INTO public.branches(id, merchant_id, name) VALUES
    (br1, m1, '1002 branch m1'), (br2, m2, '1002 branch m2');
  INSERT INTO public.dine_in_tables(id, merchant_id, branch_id, label) VALUES
    (din1, m1, br1, 'T1'), (din2, m2, br2, 'T2');
  INSERT INTO public.merchant_staff_events(id, merchant_id, kind) OVERRIDING SYSTEM VALUE VALUES (evt1, m1, 'created');
  IF to_regclass('public.product_inventory') IS NOT NULL THEN
    INSERT INTO public.product_inventory(id, merchant_id) VALUES (inv1, m1);
  END IF;

  SET LOCAL session_replication_role = origin;
END $fx$;

-- ---- the three policies: six personas, one row per surface ----
-- Expected: platform owner 1, country admin 1, region-1 admin 1, region-2 admin 0,
-- unassigned admin 0, merchant owner 1.
DO $t$
DECLARE
  n bigint; i int; k int;
  tables text[] := ARRAY['dine_in_tables','merchant_staff_events'];
  ids text[] := ARRAY['00000000-0000-4000-8000-000000000091',
                      '1002'];
  uids uuid[] := ARRAY['00000000-0000-4000-8000-000000000001'::uuid,
                       '00000000-0000-4000-8000-0000000000a1'::uuid,
                       '00000000-0000-4000-8000-0000000000b1'::uuid,
                       '00000000-0000-4000-8000-0000000000c1'::uuid,
                       '00000000-0000-4000-8000-0000000000d1'::uuid,
                       '00000000-0000-4000-8000-000000000011'::uuid];
  labels text[] := ARRAY['the platform owner','a country admin',
                         'an admin assigned to the merchant''s region',
                         'an admin assigned to another region',
                         'an admin with no region assignment',
                         'the merchant''s own owner'];
  wants bigint[] := ARRAY[1,1,1,0,0,1];
BEGIN
  FOR i IN 1..array_length(tables, 1) LOOP
    FOR k IN 1..array_length(uids, 1) LOOP
      PERFORM pg_temp.as_uid(uids[k]);
      SET LOCAL ROLE authenticated;
      EXECUTE format('SELECT count(*) FROM public.%I WHERE id = %L', tables[i], ids[i]) INTO n;
      RESET ROLE;
      ASSERT n = wants[k],
        format('1002: %s read %s rows from %s (expected %s)', labels[k], n, tables[i], wants[k]);
    END LOOP;
  END LOOP;
END $t$;

-- ---- the positive control: the wrong-region admin still reads his own region ----
-- Without this, a policy that admits nobody would pass every assertion above.
DO $p$
DECLARE n bigint;
BEGIN
  PERFORM pg_temp.as_uid('00000000-0000-4000-8000-0000000000c1');
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.dine_in_tables WHERE id = '00000000-0000-4000-8000-000000000092';
  ASSERT n = 1, format('1002: the region-2 admin cannot read his own region''s dine-in table (%s rows)', n);
  RESET ROLE;
  PERFORM pg_temp.as_uid('00000000-0000-4000-8000-0000000000b1');
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.dine_in_tables WHERE id = '00000000-0000-4000-8000-000000000092';
  ASSERT n = 0, format('1002: the region-1 admin read the region-2 dine-in table (%s rows)', n);
  RESET ROLE;
END $p$;

-- ---- the pins: this migration re-pinned product_inventory and nothing else drifted ----
DO $pin$
DECLARE v_drift text;
BEGIN
  SELECT string_agg(d, ', ') INTO v_drift FROM public.cashier_policy_pin_drift() AS d;
  ASSERT v_drift IS NULL, format('1002: cashier policy pins drifted: %s', v_drift);
END $pin$;

-- ---- product_inventory: skipped, not silently passed, when 989 has dropped it ----
DO $i$
DECLARE n bigint;
BEGIN
  IF to_regclass('public.product_inventory') IS NULL THEN
    RAISE NOTICE '1002: product_inventory is gone (989 has run), inventory_select_merchant is not asserted here';
  ELSE
    PERFORM pg_temp.as_uid('00000000-0000-4000-8000-0000000000c1');
    SET LOCAL ROLE authenticated;
    SELECT count(*) INTO n FROM public.product_inventory
     WHERE id = '00000000-0000-4000-8000-000000000151';
    ASSERT n = 0, format('1002: the region-2 admin read a region-1 inventory row (%s rows)', n);
    RESET ROLE;
    PERFORM pg_temp.as_uid('00000000-0000-4000-8000-0000000000b1');
    SET LOCAL ROLE authenticated;
    SELECT count(*) INTO n FROM public.product_inventory
     WHERE id = '00000000-0000-4000-8000-000000000151';
    ASSERT n = 1, format('1002: the region-1 admin could not read his own inventory row (%s rows)', n);
    RESET ROLE;
  END IF;
END $i$;

-- ---- the pgTAP result: what the policy text says, not that the file ran ----
-- ok(true) here would be green with every ASSERT above it skipped and with the hole reopened, so
-- these three measure the text the migration installs. Each one names a mutation that turns it red:
-- a bare is_admin() put back, the scoped arm dropped, or is_merchant_owner given its admin branch
-- back - which is what would make the arm redundant and the other two assertions pass for the
-- wrong reason.
SELECT ok(
  (SELECT count(*) FROM pg_policies
    WHERE schemaname = 'public'
      AND policyname IN ('dine_in_tables_read','merchant_staff_events_owner_read','inventory_select_merchant')
      AND position('is_admin()' in qual) > 0) = 0,
  '1002: no bare is_admin() survives on the three policies');

SELECT ok(
  (SELECT count(*) FROM pg_policies
    WHERE schemaname = 'public'
      AND policyname IN ('dine_in_tables_read','merchant_staff_events_owner_read')
      AND position('_admin_write_scope' in qual) > 0) = 2,
  '1002: the two always-present policies carry the scoped admin arm');

SELECT ok(
  position('_admin_write_scope' in
    pg_get_functiondef(to_regprocedure('public.is_merchant_owner(uuid)'))) = 0,
  '1002: is_merchant_owner is owner-only since 617:418-429, so the admin reach on these policies is their own arm and not an inherited one');

SELECT * FROM finish();
ROLLBACK;
