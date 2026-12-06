-- Run after 470. Synthetic fixtures, rolled back.
BEGIN;
INSERT INTO auth.users(id,email) VALUES ('fb047000-0000-4000-8000-000000000001','zz470-owner@example.invalid');
INSERT INTO public.users(id,email,role,user_type,verification_status) VALUES
('fb047000-0000-4000-8000-000000000001','zz470-owner@example.invalid','customer','merchant','approved') ON CONFLICT(id) DO UPDATE SET role=EXCLUDED.role,user_type=EXCLUDED.user_type,verification_status=EXCLUDED.verification_status;
INSERT INTO public.merchants(id,name,owner_user_id,latitude,longitude) VALUES ('fb047000-0000-4000-8000-000000000002','zz470-shop','fb047000-0000-4000-8000-000000000001',30.0444,31.2357);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','fb047000-0000-4000-8000-000000000001',true);
DO $$
DECLARE n int; r text;
BEGIN
  -- B) the owner can still edit the shop, but not id or created_at
  UPDATE public.merchants SET name='zz470-renamed' WHERE id='fb047000-0000-4000-8000-000000000002';
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, '470 b0: owner can no longer edit own merchant';
  BEGIN
    UPDATE public.merchants SET id='fb047000-0000-4000-8000-000000000099' WHERE id='fb047000-0000-4000-8000-000000000002';
    RAISE EXCEPTION '470 b1: id was writable';
  EXCEPTION
    WHEN insufficient_privilege THEN NULL; -- RLS WITH CHECK already refuses a changed id
    WHEN raise_exception THEN
      IF SQLERRM NOT LIKE '%immutable%' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE public.merchants SET created_at=now()-interval '10 years' WHERE id='fb047000-0000-4000-8000-000000000002';
    RAISE EXCEPTION '470 b2: created_at was writable';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%immutable%' THEN RAISE; END IF;
  END;
END $$;
RESET ROLE;

-- A) spatial_ref_sys is read-only for clients (skipped when PostGIS lives elsewhere)
DO $$
DECLARE r text; s text; reached boolean;
BEGIN
  IF to_regclass('public.spatial_ref_sys') IS NULL THEN RETURN; END IF;
  FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP
    FOREACH s IN ARRAY ARRAY[
      'UPDATE public.spatial_ref_sys SET srtext = srtext WHERE srid = 4326',
      'DELETE FROM public.spatial_ref_sys WHERE srid = 4326',
      'INSERT INTO public.spatial_ref_sys(srid,auth_name,auth_srid,srtext,proj4text) VALUES (999999,''zz470'',1,''x'',''x'')',
      'TRUNCATE public.spatial_ref_sys'] LOOP
      reached := false;
      EXECUTE format('SET LOCAL ROLE %I', r);
      BEGIN
        EXECUTE s;
        reached := true;
      EXCEPTION WHEN insufficient_privilege THEN NULL;
      END;
      RESET ROLE;
      ASSERT NOT reached, '470 a: ' || r || ' could run ' || s;
    END LOOP;
  END LOOP;
  -- reads still work for clients, writes still work for the owner role
  EXECUTE 'SET LOCAL ROLE anon';
  ASSERT (SELECT count(*) FROM public.spatial_ref_sys WHERE srid = 4326) = 1, '470 a: anon lost SELECT';
  RESET ROLE;
  UPDATE public.spatial_ref_sys SET srtext = srtext WHERE srid = 4326;
END $$;
ROLLBACK;
