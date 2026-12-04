-- 680: the member file shows the member's real region, not the scoped
-- root (R4-04). Fixtures rolled back.
BEGIN;
SELECT plan(12);

-- Fixtures: an owner caller; m1 has no region preference at all; m2 has a
-- real region (Alexandria); m3's preference IS the root region (the
-- default, not a real region). The root is whatever _ops_scope_region(NULL)
-- maps to on this database (the earliest root region); one is created when
-- the database has none yet.
DO $$
DECLARE
  v_root uuid;
BEGIN
  v_root := public._ops_scope_region(NULL);
  IF v_root IS NULL THEN
    INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
    VALUES (gen_random_uuid(), 'T680-ROOT', 'country', 'مصر', NULL, NULL);
    v_root := public._ops_scope_region(NULL);
  END IF;
  INSERT INTO auth.users(id, email) VALUES
    ('48000444-1111-4444-8444-111111111680', 'r4-680-owner@example.com'),
    ('48000444-2222-4444-8444-111111111680', 'r4-680-m1@example.com'),
    ('48000444-3333-4444-8444-111111111680', 'r4-680-m2@example.com'),
    ('48000444-4444-4444-8444-111111111680', 'r4-680-m3@example.com');
  INSERT INTO public.users(id, email, role, account_status, verification_status)
  VALUES
    ('48000444-1111-4444-8444-111111111680', 'r4-680-owner@example.com', 'owner', 'active', 'approved'),
    ('48000444-2222-4444-8444-111111111680', 'r4-680-m1@example.com', 'customer', 'active', 'pending'),
    ('48000444-3333-4444-8444-111111111680', 'r4-680-m2@example.com', 'customer', 'active', 'approved'),
    ('48000444-4444-4444-8444-111111111680', 'r4-680-m3@example.com', 'customer', 'active', 'approved');
  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
  VALUES ('48000444-5555-4444-8444-111111111680', 'T680-1', 'city', 'الإسكندرية', 'Alexandria', NULL);
  INSERT INTO public.user_region_preferences(user_id, region_id, source)
  VALUES
    ('48000444-3333-4444-8444-111111111680', '48000444-5555-4444-8444-111111111680', 'manual'),
    ('48000444-4444-4444-8444-111111111680', v_root, 'manual');
END $$;

SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub',
                  '48000444-1111-4444-8444-111111111680', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"48000444-1111-4444-8444-111111111680","role":"authenticated"}',
  true);

-- 1-2: a member with no preference shows NO region (before 680 the file
-- showed the Egypt root with an empty name).
SELECT ok(
  (public.get_member_profile('48000444-2222-4444-8444-111111111680') -> 'location' ->> 'region_id') IS NULL,
  '680: region-less member shows no region id');
SELECT ok(
  (public.get_member_profile('48000444-2222-4444-8444-111111111680') -> 'location' ->> 'region_name') IS NULL,
  '680: region-less member shows no region name');

-- 3-4: a member with a real region is unchanged.
SELECT is(
  public.get_member_profile('48000444-3333-4444-8444-111111111680') -> 'location' ->> 'region_id',
  '48000444-5555-4444-8444-111111111680',
  '680: regioned member keeps its region id');
SELECT is(
  public.get_member_profile('48000444-3333-4444-8444-111111111680') -> 'location' ->> 'region_name',
  'Alexandria',
  '680: regioned member keeps its region name');

-- 5-6: a preference of the root region itself is the default, not a real
-- region, so it also shows no region.
SELECT ok(
  (public.get_member_profile('48000444-4444-4444-8444-111111111680') -> 'location' ->> 'region_id') IS NULL,
  '680: root-preference member shows no region id');
SELECT ok(
  (public.get_member_profile('48000444-4444-4444-8444-111111111680') -> 'location' ->> 'region_name') IS NULL,
  '680: root-preference member shows no region name');

-- 7-8: the drawer RPC (get_member_ops_profile) reports no region object for
-- a region-less member and for a root-preference member (before 680 the
-- latter rendered as "Egypt").
SELECT ok(
  (public.get_member_ops_profile('48000444-2222-4444-8444-111111111680') -> 'region') IS NULL,
  '680: ops profile has no region for a region-less member');
SELECT ok(
  (public.get_member_ops_profile('48000444-4444-4444-8444-111111111680') -> 'region') IS NULL,
  '680: ops profile has no region for a root-preference member');

-- 9-10: the drawer RPC keeps the real region for a regioned member.
SELECT is(
  public.get_member_ops_profile('48000444-3333-4444-8444-111111111680') -> 'region' ->> 'region_id',
  '48000444-5555-4444-8444-111111111680',
  '680: ops profile keeps the region id for a regioned member');
SELECT is(
  public.get_member_ops_profile('48000444-3333-4444-8444-111111111680') -> 'region' ->> 'label',
  'Alexandria',
  '680: ops profile keeps the region label for a regioned member');

SELECT set_config('role', 'postgres', true);

-- 11-12: the definitions carry the fix.
SELECT ok(
  position('v_real_region' in
    pg_get_functiondef('public.get_member_profile(uuid)'::regprocedure)) > 0,
  '680: get_member_profile carries the real-region display');
SELECT ok(
  position('IS DISTINCT FROM public._ops_scope_region(NULL)' in
    pg_get_functiondef('public.get_member_ops_profile(uuid)'::regprocedure)) > 0,
  '680: get_member_ops_profile carries the root exclusion');

SELECT * FROM finish();
ROLLBACK;
