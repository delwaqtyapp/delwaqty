-- Run after 564. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  a uuid := gen_random_uuid(); ow uuid := gen_random_uuid(); c uuid := gen_random_uuid(); n int; v numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (a,a::text||'@example.invalid'),(c,c::text||'@example.invalid'),(ow,ow::text||'@example.invalid');
  UPDATE public.users SET role='admin' WHERE id=a;
  UPDATE public.users SET role='owner' WHERE id=ow;
  -- a real admin also has an active admin_management row
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (a, ow, true);
  INSERT INTO public.platform_settings(id) VALUES ('default') ON CONFLICT (id) DO NOTHING;

  -- customer: the narrow view works, the base table is empty
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*), max(discovery_radius_km) INTO n, v FROM public.platform_public_config;
  ASSERT n = 1 AND v > 0, '564: customer cannot read platform_public_config';
  SELECT count(*) INTO n FROM public.platform_settings;
  ASSERT n = 0, '564: customer reads platform_settings';
  -- the view cannot leak other columns
  BEGIN
    PERFORM whatsapp_otp_number FROM public.platform_public_config;
    RAISE EXCEPTION 'ZZ564' USING ERRCODE='ZZ564';
  EXCEPTION WHEN undefined_column THEN NULL; END;
  RESET ROLE;

  -- anon: the view only
  SET LOCAL ROLE anon;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  SELECT count(*) INTO n FROM public.platform_public_config;
  ASSERT n = 1, '564: anon cannot read platform_public_config';
  SELECT count(*) INTO n FROM public.platform_settings;
  ASSERT n = 0, '564: anon reads platform_settings';
  RESET ROLE;

  -- admin: full row
  PERFORM set_config('request.jwt.claim.sub', a::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.platform_settings WHERE id='default';
  ASSERT n = 1, '564: admin cannot read platform_settings';
  RESET ROLE;
  -- owner: full row too
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',ow,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.platform_settings WHERE id='default';
  ASSERT n = 1, '564: owner cannot read platform_settings';
  RESET ROLE;

  -- owner-run public view still works
  SET LOCAL ROLE anon;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM count(*) FROM public.app_public_config;
  RESET ROLE;
END $$;
ROLLBACK;
