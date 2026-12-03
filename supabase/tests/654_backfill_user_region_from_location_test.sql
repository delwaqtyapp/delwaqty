-- Run after migration 654. Fixtures rolled back.
--   A. a user with no preference and a HIGH-confidence newest point gets one,
--      source 'detected', resolved to the region that contains that point - and
--      the OLDER point in another region is ignored (last known wins);
--   B. a point with no polygon and no nearby unit (LOW, or nothing at all) is
--      not persisted;
--   C. an invalid point is not persisted;
--   D. an existing manual preference is never overwritten, even with a
--      resolvable location;
--   E. a user with no location row is skipped;
--   F. the outcome that matters: _user_in_regions turns true for A and stays
--      false for B;
--   G. a second run inserts nothing.
BEGIN;

DO $$
DECLARE
  u_high    uuid := gen_random_uuid();
  u_low     uuid := gen_random_uuid();
  u_invalid uuid := gen_random_uuid();
  u_manual  uuid := gen_random_uuid();
  u_noloc   uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  v_first integer;
  v_second integer;
  v_row public.user_region_preferences%ROWTYPE;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (u_high,u_high::text||'@example.invalid'),
    (u_low,u_low::text||'@example.invalid'),
    (u_invalid,u_invalid::text||'@example.invalid'),
    (u_manual,u_manual::text||'@example.invalid'),
    (u_noloc,u_noloc::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users
     WHERE id IN (u_high,u_low,u_invalid,u_manual,u_noloc)
    ON CONFLICT (id) DO NOTHING;

  -- two polygons far outside every seeded boundary: r1 at 60N/10E, r2 at 55N/20E
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T654-1','city','اختبار ٦٥٤أ',NULL),
    (r2,'T654-2','city','اختبار ٦٥٤ب',NULL);
  INSERT INTO public.geo_admin_boundaries(region_id,level,geometry,source,source_ref) VALUES
    (r1,2,ST_Multi(ST_GeomFromText('POLYGON((10 60,10.1 60,10.1 60.1,10 60.1,10 60))',4326)),'test','t654'),
    (r2,2,ST_Multi(ST_GeomFromText('POLYGON((20 55,20.1 55,20.1 55.1,20 55.1,20 55))',4326)),'test','t654');

  -- A: newest point inside r1, older point inside r2
  INSERT INTO public.location_updates(user_id,latitude,longitude,recorded_at) VALUES
    (u_high,55.05,20.05,now() - interval '2 days'),
    (u_high,60.05,10.05,now() - interval '1 hour');
  -- B: nothing anywhere near a boundary
  INSERT INTO public.location_updates(user_id,latitude,longitude,recorded_at) VALUES
    (u_low,0.0,0.0,now() - interval '1 hour');
  -- C: invalid coordinates
  INSERT INTO public.location_updates(user_id,latitude,longitude,recorded_at) VALUES
    (u_invalid,999.0,999.0,now() - interval '1 hour');
  -- D: a manual preference that must survive, plus a resolvable location
  INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES (u_manual,r2,'manual');
  INSERT INTO public.location_updates(user_id,latitude,longitude,recorded_at) VALUES
    (u_manual,60.05,10.05,now() - interval '1 hour');
  -- E: no location row at all

  v_first := public._backfill_user_region_preferences(NULL);

  IF v_first < 1 THEN
    RAISE EXCEPTION '654 A: expected at least one backfilled row, got %', v_first;
  END IF;

  SELECT * INTO v_row FROM public.user_region_preferences WHERE user_id = u_high;
  IF NOT FOUND THEN
    RAISE EXCEPTION '654 A: no preference row written for a HIGH-confidence user';
  END IF;
  IF v_row.region_id <> r1 THEN
    RAISE EXCEPTION '654 A: expected the newest point''s region %, got %', r1, v_row.region_id;
  END IF;
  IF v_row.source <> 'detected' THEN
    RAISE EXCEPTION '654 A: expected source detected, got %', v_row.source;
  END IF;

  IF EXISTS (SELECT 1 FROM public.user_region_preferences WHERE user_id = u_low) THEN
    RAISE EXCEPTION '654 B: a LOW/unresolvable point must not be persisted';
  END IF;
  IF EXISTS (SELECT 1 FROM public.user_region_preferences WHERE user_id = u_invalid) THEN
    RAISE EXCEPTION '654 C: an invalid point must not be persisted';
  END IF;

  SELECT * INTO v_row FROM public.user_region_preferences WHERE user_id = u_manual;
  IF v_row.source <> 'manual' OR v_row.region_id <> r2 THEN
    RAISE EXCEPTION '654 D: a manual preference must survive (got % / %)', v_row.source, v_row.region_id;
  END IF;
  IF EXISTS (SELECT 1 FROM public.user_region_preferences WHERE user_id = u_noloc) THEN
    RAISE EXCEPTION '654 E: a user with no location must be skipped';
  END IF;

  IF NOT public._user_in_regions(u_high, ARRAY[r1]) THEN
    RAISE EXCEPTION '654 F: backfilled user must now count inside their region';
  END IF;
  IF public._user_in_regions(u_low, ARRAY[r1]) THEN
    RAISE EXCEPTION '654 F: an unresolved user must not count inside a region';
  END IF;

  v_second := public._backfill_user_region_preferences(NULL);
  IF v_second <> 0 THEN
    RAISE EXCEPTION '654 G: a second run must insert nothing, inserted %', v_second;
  END IF;
END $$;

ROLLBACK;
