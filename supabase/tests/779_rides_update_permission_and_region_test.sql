-- Run after migration 779.
-- The admin rides UPDATE policy had no permission code and resolved its region
-- from the rider's saved preference instead of the ride's own place. Proved
-- here on the final state:
--   A. premise: the fixture rider's preference is region B while his ride is
--      inside region A, so the two resolvers disagree and the test can tell
--      which one the policy uses.
--   B. an admin holding ORDER_DISPATCH over the ride's region can update it,
--      and the update lands.
--   C. an admin in the same region WITHOUT ORDER_DISPATCH is refused.
--   D. an admin with ORDER_DISPATCH in another region is refused.
--   E. a ride outside every regional admin's scope: region admins refused,
--      the country admin and the owner allowed.
--
-- Denials are read back as the owner, because a refused admin may also be
-- unable to SELECT the row, which would make the read-back meaningless.
--
-- The synthetic regions sit on open ocean at 0,0 and -1,-1 with level-3
-- polygons, so no real boundary contains the fixture points.
BEGIN;

DO $$
DECLARE
  ow   uuid := gen_random_uuid();
  ca   uuid := gen_random_uuid();
  ad   uuid := gen_random_uuid();   -- ORDER_DISPATCH in region A
  np   uuid := gen_random_uuid();   -- no ORDER_DISPATCH, same region
  ab   uuid := gen_random_uuid();   -- ORDER_DISPATCH in region B
  rd   uuid := gen_random_uuid();   -- rider, preference in region B
  root uuid;
  ra   uuid := gen_random_uuid();
  rb   uuid := gen_random_uuid();
  ride_a uuid := gen_random_uuid();
  ride_ng uuid := gen_random_uuid();
  v text;
BEGIN
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  ASSERT root IS NOT NULL, '779: no root region on this database';

  INSERT INTO auth.users(id, email)
    SELECT z, z::text || '@zz779.invalid' FROM unnest(ARRAY[ow, ca, ad, np, ab, rd]) z;
  INSERT INTO public.users(id, email, role)
    SELECT z, z::text || '@zz779.invalid', 'customer' FROM unnest(ARRAY[ow, ca, ad, np, ab, rd]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  UPDATE public.users SET role = 'admin' WHERE id IN (ca, ad, np, ab);

  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id) VALUES
    (ra, 'ZZ779A', 'village', '779 A', 'zz779 A', root),
    (rb, 'ZZ779B', 'village', '779 B', 'zz779 B', root);
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref) VALUES
    (ra, 3, ST_Multi(ST_GeomFromText('POLYGON((0 0, 0.02 0, 0.02 0.02, 0 0.02, 0 0))', 4326)),
         'zz779', 'zz779-a'),
    (rb, 3, ST_Multi(ST_GeomFromText('POLYGON((-1 -1, -0.98 -1, -0.98 -0.98, -1 -0.98, -1 -1))', 4326)),
         'zz779', 'zz779-b');

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
    (ca, ow, true), (ad, ow, true), (np, ow, true), (ab, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES
    (ca, root, 'descendants'), (ad, ra, 'self'), (np, ra, 'self'), (ab, rb, 'self');
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id) VALUES
    (ad, 'ORDER_DISPATCH', ow, ra), (ab, 'ORDER_DISPATCH', ow, rb);

  -- The rider's saved preference sits in region B; his ride is in region A.
  INSERT INTO public.user_region_preferences(user_id, region_id, source) VALUES (rd, rb, 'manual');

  INSERT INTO public.rides(id, rider_id, status, ride_type, pickup_latitude, pickup_longitude,
                           dropoff_latitude, dropoff_longitude)
    VALUES (ride_a, rd, 'searching', 'courier', 0.01, 0.01, 0.015, 0.015),
           (ride_ng, rd, 'searching', 'courier', 50, 50, 50.001, 50.001);

  -- ------------------------------------------------------------- A. premise --
  ASSERT public._member_region_id(rd) = rb,
    '779: the fixture rider must prefer region B (the old resolver source)';
  ASSERT public._ride_region(ride_a) = ra,
    '779: the fixture ride must resolve to region A (the new resolver source)';

  -- ------------------------------------------- B. ORDER_DISPATCH, own region --
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role', 'authenticated', true);
  UPDATE public.rides SET status = 'matched' WHERE id = ride_a;
  SELECT status INTO v FROM public.rides WHERE id = ride_a;
  ASSERT v = 'matched', format('779: an ORDER_DISPATCH admin could not update his own region''s ride (status %s)', v);

  -- ---------------------------------------- C. same region, no permission --
  PERFORM set_config('request.jwt.claim.sub', np::text, true);
  UPDATE public.rides SET status = 'completed' WHERE id = ride_a;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  SELECT status INTO v FROM public.rides WHERE id = ride_a;
  ASSERT v = 'matched', '779: an admin without ORDER_DISPATCH updated the ride';

  -- ---------------------------------------------- D. permission, wrong region --
  PERFORM set_config('request.jwt.claim.sub', ab::text, true);
  UPDATE public.rides SET status = 'completed' WHERE id = ride_a;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  SELECT status INTO v FROM public.rides WHERE id = ride_a;
  ASSERT v = 'matched', '779: an ORDER_DISPATCH admin outside the ride''s region updated it';

  -- ------------------------------------- E. ride outside every admin's scope --
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  UPDATE public.rides SET status = 'completed' WHERE id = ride_ng;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  SELECT status INTO v FROM public.rides WHERE id = ride_ng;
  ASSERT v = 'searching', '779: a regional admin updated a ride outside his scope';

  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  UPDATE public.rides SET status = 'completed' WHERE id = ride_ng;
  SELECT status INTO v FROM public.rides WHERE id = ride_ng;
  ASSERT v = 'completed', format('779: the country admin lost the write (status %s)', v);

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  UPDATE public.rides SET status = 'completed' WHERE id = ride_a;
  SELECT status INTO v FROM public.rides WHERE id = ride_a;
  ASSERT v = 'completed', format('779: the owner lost the write (status %s)', v);
END $$;

SELECT 'PASS779: admin rides UPDATE needs ORDER_DISPATCH and follows the ride''s region' AS result;
ROLLBACK;
