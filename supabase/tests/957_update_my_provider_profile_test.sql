-- Run after 957. Fixtures rolled back. Runs as the real authenticated role.
--   A. grants: authenticated EXECUTE, anon and PUBLIC not.
--   B. partial update changes only what was passed; identity/money columns kept.
--   C. refusals: unauthenticated, no profile, empty name, half a location.
--   D. in-region move allowed; cross-region move refused and row unchanged.
--   E. direct table UPDATE still denied to authenticated (the RPC is the path).
BEGIN;
CREATE TEMP TABLE t957 AS SELECT
  'fb957000-0000-4000-8000-000000000001'::uuid AS prov_id,
  'fb957000-0000-4000-8000-000000000002'::uuid AS other_id,
  'fb957000-0000-4000-8000-000000000003'::uuid AS noprof_id,
  NULL::float8 AS in_lat, NULL::float8 AS in_lon, NULL::float8 AS out_lat, NULL::float8 AS out_lon;
GRANT SELECT, UPDATE ON t957 TO PUBLIC;

-- Find a point inside a region, and a point whose region differs from it.
DO $find$
DECLARE la float8; lo float8; r uuid; r2 uuid; fl float8; fo float8; ol float8; oo float8;
BEGIN
  FOR la IN SELECT x FROM generate_series(22.0, 32.0, 0.25) x LOOP
    FOR lo IN SELECT y FROM generate_series(25.0, 36.0, 0.25) y LOOP
      r := public._point_region_id(la, lo);
      IF r IS NOT NULL THEN fl := la; fo := lo; EXIT; END IF;
    END LOOP;
    EXIT WHEN fl IS NOT NULL;
  END LOOP;
  ASSERT fl IS NOT NULL, 'fixture: no point with a region found; seed geo regions first';
  -- (0,0) is open sea: no region, so distinct from any real region.
  ASSERT public._point_region_id(0, 0) IS NULL, 'fixture: (0,0) expected to have no region';
  UPDATE t957 SET in_lat = fl, in_lon = fo, out_lat = 0, out_lon = 0;
END
$find$;

INSERT INTO auth.users(id,email,raw_user_meta_data) VALUES
 ('fb957000-0000-4000-8000-000000000001','zz957-prov@example.invalid','{"user_type":"customer"}'),
 ('fb957000-0000-4000-8000-000000000002','zz957-other@example.invalid','{"user_type":"customer"}'),
 ('fb957000-0000-4000-8000-000000000003','zz957-noprof@example.invalid','{"user_type":"customer"}');
INSERT INTO public.service_providers(user_id,name,category_type,description,city,latitude,longitude,tags,is_verified,is_available,rating,rating_count,hourly_rate,fixed_price_min,fixed_price_max)
  SELECT prov_id,'zz957-orig','plumbing','orig-desc','OrigCity',in_lat,in_lon,'{a}',true,true,4.5,10,50,60,90 FROM t957;
INSERT INTO public.service_providers(user_id,name,category_type,city,latitude,longitude,is_verified,is_available)
  SELECT other_id,'zz957-other','plumbing','OtherCity',in_lat,in_lon,true,true FROM t957;

DO $t$
BEGIN
  ASSERT has_function_privilege('authenticated','public.update_my_provider_profile(text,text,text,text,double precision,double precision,text[])','EXECUTE'), 'A: authenticated can execute';
  ASSERT NOT has_function_privilege('anon','public.update_my_provider_profile(text,text,text,text,double precision,double precision,text[])','EXECUTE'), 'A: anon cannot execute';
END
$t$;

SET LOCAL ROLE authenticated;

-- C: unauthenticated
SELECT set_config('request.jwt.claim.sub','',true);
DO $t$
BEGIN
  ASSERT (public.update_my_provider_profile(p_name=>'x')->>'code') = 'UNAUTHENTICATED', 'C: unauthenticated refused';
END
$t$;

-- C: no profile
SELECT set_config('request.jwt.claim.sub','fb957000-0000-4000-8000-000000000003',true);
DO $t$
BEGIN
  ASSERT (public.update_my_provider_profile(p_name=>'x')->>'code') = 'NO_PROVIDER_PROFILE', 'C: no profile refused';
END
$t$;

-- B: partial update
SELECT set_config('request.jwt.claim.sub','fb957000-0000-4000-8000-000000000001',true);
DO $t$
DECLARE r jsonb;
BEGIN
  r := public.update_my_provider_profile(p_name=>'  zz957-new  ', p_tags=>'{x,y}');
  ASSERT (r->>'ok')::boolean, 'B: update ok';
END
$t$;
RESET ROLE;
DO $t$
BEGIN
  ASSERT EXISTS(SELECT 1 FROM public.service_providers sp, t957 t WHERE sp.user_id=t.prov_id
    AND sp.name='zz957-new' AND sp.tags='{x,y}' AND sp.description='orig-desc' AND sp.city='OrigCity'
    AND sp.latitude=t.in_lat AND sp.longitude=t.in_lon), 'B: only name and tags changed';
  ASSERT EXISTS(SELECT 1 FROM public.service_providers sp, t957 t WHERE sp.user_id=t.prov_id
    AND sp.category_type='plumbing' AND sp.is_verified AND sp.is_available AND sp.rating=4.5
    AND sp.rating_count=10 AND sp.hourly_rate=50 AND sp.fixed_price_min=60 AND sp.fixed_price_max=90), 'B: identity and money columns untouched';
  ASSERT EXISTS(SELECT 1 FROM public.service_providers sp, t957 t WHERE sp.user_id=t.other_id AND sp.name='zz957-other'), 'B: other provider untouched';
END
$t$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','fb957000-0000-4000-8000-000000000001',true);
-- C: refusals leave the row alone
DO $t$
BEGIN
  ASSERT (public.update_my_provider_profile(p_name=>'   ')->>'code') = 'INVALID_NAME', 'C: blank name refused';
  ASSERT (public.update_my_provider_profile(p_latitude=>30.0)->>'code') = 'INVALID_LOCATION', 'C: half location refused';
  ASSERT (public.update_my_provider_profile(p_latitude=>95, p_longitude=>31)->>'code') = 'INVALID_LOCATION', 'C: out-of-range refused';
END
$t$;
-- D: in-region move allowed
DO $t$
DECLARE t record; r jsonb;
BEGIN
  SELECT in_lat, in_lon INTO t FROM t957;
  r := public.update_my_provider_profile(p_latitude=>t.in_lat, p_longitude=>t.in_lon);
  ASSERT (r->>'ok')::boolean, 'D: same-point (same region) update allowed';
END
$t$;
-- D: cross-region move refused
DO $t$
DECLARE t record; r jsonb;
BEGIN
  SELECT out_lat, out_lon INTO t FROM t957;
  r := public.update_my_provider_profile(p_city=>'Moved', p_latitude=>t.out_lat, p_longitude=>t.out_lon);
  ASSERT NOT (r->>'ok')::boolean AND (r->>'code') = 'REGION_CHANGE_NEEDS_ADMIN', 'D: region change refused';
END
$t$;
-- E: direct write stays denied
DO $t$
BEGIN
  BEGIN
    UPDATE public.service_providers SET name='zz957-direct' WHERE user_id = auth.uid();
    RAISE EXCEPTION 'E: direct UPDATE succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END
$t$;
RESET ROLE;
DO $t$
BEGIN
  ASSERT EXISTS(SELECT 1 FROM public.service_providers sp, t957 t WHERE sp.user_id=t.prov_id
    AND sp.city='OrigCity' AND sp.latitude=t.in_lat AND sp.name='zz957-new'), 'D: refused move did not change the row';
END
$t$;
ROLLBACK;
