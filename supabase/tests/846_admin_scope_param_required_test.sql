-- Run after migration 846. Fixtures rolled back.
--   A. no function that writes admin_region_assignments still defaults p_scope to 'descendants'.
--   B. omitting scope raises SCOPE_REQUIRED and writes nothing (all five public entry points
--      and the two executors).
--   C. an explicit scope still works: 'self' on a root is not country, 'descendants' on a root is.
--   D. _admin_exec_create with no region still needs no scope (584 shape).
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

DO $$
DECLARE
  o  uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();
  a2 uuid := gen_random_uuid();
  t1 uuid := gen_random_uuid();
  t2 uuid := gen_random_uuid();
  t3 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  sig text;
  q text;
  n int;
  guards int := 0;
  m text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[o,a1,a2,t1,t2,t3]) x;
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,a1,a2,t1,t2,t3)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (a1,a2);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by)
    VALUES (a1,o,true,o),(a2,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id)
    VALUES (r1,'T846-1','city','اختبار ٨٤٦',NULL);

  -- A
  FOREACH sig IN ARRAY ARRAY[
    'public._admin_exec_create(uuid,uuid,uuid,uuid,text)',
    'public._admin_exec_region(uuid,uuid,uuid,text)',
    'public.admin_assign_region_by_id(text,uuid,text)',
    'public._legacy_admin_assign_region_by_id(text,uuid,text)',
    'public.assign_admin_region(uuid,uuid,text)',
    'public._legacy_assign_admin_region(uuid,uuid,text)',
    'public.assign_admin_region(text,text,text)',
    'public._legacy_assign_admin_region(text,text,text)',
    'public.create_admin_account(uuid,uuid,uuid,text)',
    'public._legacy_create_admin_account(uuid,uuid,uuid,text)'] LOOP
    IF pg_get_function_arguments(to_regprocedure(sig)) ILIKE '%descendants%' THEN
      RAISE EXCEPTION '846 A: % still defaults scope to descendants', sig;
    END IF;
    guards := guards + 1;
  END LOOP;

  -- B: owner, no scope argument anywhere
  PERFORM pg_temp.as_user(o);
  FOREACH q IN ARRAY ARRAY[
    format('SELECT public.assign_admin_region(%L::uuid,%L::uuid)', a1, r1),
    format('SELECT public.assign_admin_region(%L::text,%L::text)', a1::text, 'T846-1'),
    format('SELECT public.admin_assign_region_by_id(%L,%L::uuid)', a1::text, r1),
    format('SELECT public.create_admin_account(%L::uuid,NULL,%L::uuid)', t1, r1),
    format('SELECT public._admin_exec_region(%L::uuid,%L::uuid,%L::uuid)', o, a1, r1),
    format('SELECT public._admin_exec_create(%L::uuid,%L::uuid,NULL,%L::uuid)', o, t1, r1),
    format('SELECT public.assign_admin_region(%L::uuid,%L::uuid,NULL)', a1, r1),
    format('SELECT public._admin_exec_region(%L::uuid,%L::uuid,%L::uuid,NULL)', o, a1, r1)] LOOP
    m := NULL;
    BEGIN
      EXECUTE q;
    EXCEPTION WHEN OTHERS THEN
      m := SQLERRM;
    END;
    IF m IS NULL OR m NOT LIKE 'SCOPE_REQUIRED%' THEN
      RAISE EXCEPTION '846 B: expected SCOPE_REQUIRED from [%], got [%]', q, COALESCE(m,'no error');
    END IF;
    guards := guards + 1;
  END LOOP;
  SELECT count(*) INTO n FROM public.admin_region_assignments WHERE region_id = r1;
  IF n <> 0 THEN
    RAISE EXCEPTION '846 B: omitted scope must write nothing, found % rows', n;
  END IF;
  IF EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t1) THEN
    RAISE EXCEPTION '846 B: create without scope must not create the admin';
  END IF;

  -- B2: the 4-argument promote (old app builds) still exists and refuses a region without scope, readably, writing nothing
  m := NULL;
  BEGIN
    PERFORM public.admin_promote_and_configure_member(a1, 'admin', r1, NULL);
  EXCEPTION WHEN OTHERS THEN
    m := SQLERRM;
  END;
  IF m IS NULL OR m NOT LIKE 'SCOPE_REQUIRED%' THEN
    RAISE EXCEPTION '846 B2: promote with a region and no scope must raise SCOPE_REQUIRED, got [%]', COALESCE(m,'no error');
  END IF;
  SELECT count(*) INTO n FROM public.admin_region_assignments WHERE region_id = r1;
  IF n <> 0 THEN
    RAISE EXCEPTION '846 B2: promote without scope must write nothing, found % rows', n;
  END IF;
  guards := guards + 1;
  -- the old 4-argument signature is still there (not a missing function)
  IF to_regprocedure('public.admin_promote_and_configure_member(uuid,text,uuid,text[])') IS NULL THEN
    RAISE EXCEPTION '846 B2: the 4-argument promote must still exist as a wrapper';
  END IF;
  -- and with no region it still works as before
  PERFORM public.admin_promote_and_configure_member(a2, 'admin', NULL, NULL);
  guards := guards + 1;

  -- C: explicit scopes
  PERFORM public.assign_admin_region(a1, r1, 'self');
  IF public._is_country_admin_uid(a1) THEN
    RAISE EXCEPTION '846 C: self on a root must not be country level';
  END IF;
  PERFORM public.assign_admin_region(a2, r1, 'descendants');
  IF NOT public._is_country_admin_uid(a2) THEN
    RAISE EXCEPTION '846 C: descendants on a root must be country level';
  END IF;
  guards := guards + 2;
  -- promote with an explicit self: one region, not country
  DELETE FROM public.admin_region_assignments WHERE admin_id = a1;
  PERFORM public.admin_promote_and_configure_member(a1, 'admin', r1, NULL, 'self');
  IF public._is_country_admin_uid(a1) THEN
    RAISE EXCEPTION '846 C: promote with self on a root must not be country level';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_region_assignments WHERE admin_id = a1 AND region_id = r1 AND scope = 'self') THEN
    RAISE EXCEPTION '846 C: promote with self must write a self row';
  END IF;
  guards := guards + 1;

  -- D: no region, no scope needed
  PERFORM public._admin_exec_create(o, t2);
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t2) THEN
    RAISE EXCEPTION '846 D: create without region must still work';
  END IF;
  PERFORM public._admin_exec_create(o, t3, NULL, r1, 'self');
  IF public._is_country_admin_uid(t3) THEN
    RAISE EXCEPTION '846 D: created with self must not be country level';
  END IF;
  guards := guards + 2;

  RAISE NOTICE '846 scope-required test: all assertions passed (% guards)', guards;
END $$;

ROLLBACK;
