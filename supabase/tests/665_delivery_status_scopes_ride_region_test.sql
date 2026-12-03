-- Run after migration 665 (which requires 655).
-- A. A merchant-less delivery is scoped on the ride's own region, so a grant
--    that does not cover that region is refused - including for a country admin
--    holding the code only for another region, which is the hole 652 left open.
-- B. A delivery that cannot be placed at all needs an unscoped grant (655's
--    rule), not merely country-level write scope.
-- C. A regional admin of the pickup region can act on a merchant-less delivery
--    in their own region (the approved widening), and a delivery with a
--    merchant keeps exactly its old behaviour.
-- D. Structural: the body resolves the ride region once and no longer carries
--    the merchant conditional or the region-less write-scope branch.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid();
  aa uuid := gen_random_uuid();   -- regional admin, region A only
  ba uuid := gen_random_uuid();   -- regional admin, region B only
  ca uuid := gen_random_uuid();   -- country admin, ORDER_CANCEL at region A only
  root uuid; ra uuid := gen_random_uuid(); rb uuid := gen_random_uuid();
  m_b uuid := gen_random_uuid();
  r_ml_b uuid := gen_random_uuid();       -- merchant-less delivery, pickup in B
  r_ml_nowhere uuid := gen_random_uuid(); -- merchant-less, pickup not placeable
  r_m_b uuid := gen_random_uuid();        -- delivery with a merchant in B
  res jsonb;
BEGIN
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF root IS NULL THEN RAISE EXCEPTION 'no root region'; END IF;

  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,aa,ba,ca]) z;
  INSERT INTO public.users(id,email,role)
    SELECT z, z::text||'@example.invalid','customer' FROM unnest(ARRAY[ow,aa,ba,ca]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  UPDATE public.users SET role='admin' WHERE id IN (aa,ba,ca);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES
    (aa,ow,true),(ba,ow,true),(ca,ow,true);

  INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id) VALUES
    (ra,'ZZ665A','area','665A','zz665A',root),
    (rb,'ZZ665B','area','665B','zz665B',root);
  -- _point_region_id asks for depth 2, so the fixtures are level 2 (same shape
  -- as 654's test) and both sit far from every seeded boundary.
  INSERT INTO public.geo_admin_boundaries(region_id,level,geometry,source,source_ref) VALUES
    (ra,2,ST_Multi(ST_GeomFromText('POLYGON((10 60,10.1 60,10.1 60.1,10 60.1,10 60))',4326)),'test','t665'),
    (rb,2,ST_Multi(ST_GeomFromText('POLYGON((20 55,20.1 55,20.1 55.1,20 55.1,20 55))',4326)),'test','t665');
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES
    (aa,ra,'self'),(ba,rb,'self'),(ca,root,'descendants');
  -- ORDER_CANCEL is not in the default matrix, so a grant is the only way to
  -- hold it; ca's grant is deliberately for region A only.
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (aa,'ORDER_CANCEL',ra,ow),(ba,'ORDER_CANCEL',rb,ow),(ca,'ORDER_CANCEL',ra,ow);

  INSERT INTO public.merchants(id,name,latitude,longitude) VALUES
    (m_b,'665 merchant',55.05,20.05);
  INSERT INTO public.rides(id,service_type,status,pickup_latitude,pickup_longitude,
                           dropoff_latitude,dropoff_longitude,payment_status) VALUES
    (r_ml_b,'courier','searching',55.05,20.05,55.06,20.06,'pending'),
    -- 95N is out of range for geo_region_for_point, so the ride has no region
    -- even though pickup_latitude itself is a legal numeric.
    (r_ml_nowhere,'courier','searching',95.0,20.0,95.1,20.1,'pending');
  INSERT INTO public.rides(id,service_type,status,merchant_id,pickup_latitude,pickup_longitude,
                           dropoff_latitude,dropoff_longitude,payment_status) VALUES
    (r_m_b,'food_delivery','searching',m_b,55.05,20.05,55.06,20.06,'pending');

  PERFORM set_config('role','authenticated',true);

  -- A1: a regional admin of another region cannot touch it (write scope)
  PERFORM set_config('request.jwt.claim.sub', aa::text, true);
  res := public.admin_update_delivery_status(r_ml_b,'cancelled','665 test');
  ASSERT res->>'ok' = 'false' AND res->>'code' = 'FORBIDDEN',
    '665: a regional admin of another region cancelled a merchant-less delivery: '||res::text;

  -- A2: the 652 hole - a country admin whose grant covers only region A
  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  res := public.admin_update_delivery_status(r_ml_b,'cancelled','665 test');
  ASSERT res->>'ok' = 'false' AND res->>'code' = 'FORBIDDEN',
    '665: a country admin with an out-of-region grant cancelled a merchant-less delivery: '||res::text;

  -- B1: an unplaceable delivery needs an unscoped grant, not country scope
  res := public.admin_update_delivery_status(r_ml_nowhere,'cancelled','665 test');
  ASSERT res->>'ok' = 'false' AND res->>'code' = 'FORBIDDEN',
    '665: a country admin with a region grant cancelled an unplaceable delivery: '||res::text;

  -- C1: unchanged for a delivery with a merchant outside the admin's region
  PERFORM set_config('request.jwt.claim.sub', aa::text, true);
  res := public.admin_update_delivery_status(r_m_b,'cancelled','665 test');
  ASSERT res->>'ok' = 'false' AND res->>'code' = 'FORBIDDEN',
    '665: a regional admin of another region cancelled a merchant delivery: '||res::text;

  -- C2: the widening - the pickup region's admin can act on a merchant-less one
  PERFORM set_config('request.jwt.claim.sub', ba::text, true);
  res := public.admin_update_delivery_status(r_ml_b,'cancelled','665 test');
  ASSERT res->>'ok' = 'true',
    '665: the pickup region admin was refused a merchant-less delivery: '||res::text;

  -- C3: and still can on a merchant delivery in its own region
  res := public.admin_update_delivery_status(r_m_b,'cancelled','665 test');
  ASSERT res->>'ok' = 'true',
    '665: the region admin lost a merchant delivery in its own region: '||res::text;

  -- C4: the owner is unaffected, including on the unplaceable row
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  res := public.admin_update_delivery_status(r_ml_nowhere,'cancelled','665 test');
  ASSERT res->>'ok' = 'true',
    '665: the owner was refused an unplaceable delivery: '||res::text;

  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
END $$;

-- D: the body resolves the region once and carries neither the merchant
-- conditional nor the region-less write-scope branch.
DO $$
DECLARE d text;
BEGIN
  d := pg_get_functiondef('public.admin_update_delivery_status(uuid,text,text)'::regprocedure);
  IF position('/* 665 */' in d) = 0 THEN
    RAISE EXCEPTION '665: the body was not patched';
  END IF;
  IF position('v_region := public._ride_region(v_ride.id);' in d) = 0 THEN
    RAISE EXCEPTION '665: the body does not resolve the ride region';
  END IF;
  IF position('v_ride.merchant_id IS NOT NULL' in d) > 0 THEN
    RAISE EXCEPTION '665: a merchant conditional is left in the body';
  END IF;
  IF position('_admin_write_scope(NULL)' in d) > 0 THEN
    RAISE EXCEPTION '665: the region-less write-scope branch is left in the body';
  END IF;
END $$;

ROLLBACK;
