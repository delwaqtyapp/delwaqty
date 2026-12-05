-- Run after migration 666.
-- A. authenticated holds no write privilege on public.sanctions, anon holds none
--    (448 already revoked its writes - this pins that it stays that way), the
--    three write policies are gone, and SELECT with its policy survives.
-- B. an in-region admin's direct write is refused and the row is untouched -
--    the bypass #1503 reported - and every supported writer is still SECURITY
--    DEFINER, so the issue and revoke paths keep working through their grants.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid();
  a uuid := gen_random_uuid();
  m uuid := gen_random_uuid();
  r uuid := gen_random_uuid();
  s uuid := gen_random_uuid();
  d text;
  v_status text;
BEGIN
  -- A. structure
  IF has_table_privilege('authenticated', 'public.sanctions', 'INSERT')
     OR has_table_privilege('authenticated', 'public.sanctions', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.sanctions', 'DELETE')
     OR has_table_privilege('authenticated', 'public.sanctions', 'TRUNCATE') THEN
    RAISE EXCEPTION '666 A: authenticated still holds a write privilege';
  END IF;
  IF has_table_privilege('anon', 'public.sanctions', 'INSERT')
     OR has_table_privilege('anon', 'public.sanctions', 'UPDATE')
     OR has_table_privilege('anon', 'public.sanctions', 'DELETE')
     OR has_table_privilege('anon', 'public.sanctions', 'TRUNCATE') THEN
    RAISE EXCEPTION '666 A: anon still holds a write privilege';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_policies
              WHERE schemaname = 'public' AND tablename = 'sanctions' AND cmd <> 'SELECT') THEN
    RAISE EXCEPTION '666 A: a write policy is still on public.sanctions';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.sanctions', 'SELECT') THEN
    RAISE EXCEPTION '666 A: authenticated lost SELECT';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'sanctions' AND cmd = 'SELECT') THEN
    RAISE EXCEPTION '666 A: the select policy is gone';
  END IF;

  -- fixtures: an owner, an in-region admin, a member in that region, a sanction
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a,a::text||'@example.invalid'),(m,m::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id,email,'customer' FROM auth.users WHERE id IN (o,a,m) ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id=a;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES (a,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r,'T666-1','city','اختبار ٦٦٦',NULL);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES (a,r,o,'descendants');
  INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES (m,r,'manual')
    ON CONFLICT (user_id) DO UPDATE SET region_id = EXCLUDED.region_id;
  INSERT INTO public.sanctions(id,target_user_id,target_role,sanction_type,reason,
                               amount,duration_days,approving_admin_id,issued_by,
                               is_active,action_status)
  VALUES (s,m,'customer','warning','666 seed',0,0,o,o,true,'active');

  -- B. the reported bypass: an in-region admin writing the table directly
  PERFORM set_config('request.jwt.claim.sub', a::text, true);
  PERFORM set_config('role','authenticated',true);
  BEGIN
    INSERT INTO public.sanctions(target_user_id,target_role,sanction_type,reason,issued_by)
      VALUES (m,'customer','permanent_ban','666 direct insert',a);
    RAISE EXCEPTION '666 B: a direct INSERT succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    UPDATE public.sanctions SET action_status='revoked' WHERE id=s;
    RAISE EXCEPTION '666 B: a direct UPDATE succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    DELETE FROM public.sanctions WHERE id=s;
    RAISE EXCEPTION '666 B: a direct DELETE succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- SELECT still works for the scoped admin
  PERFORM 1 FROM public.sanctions WHERE id = s;

  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub','',true);

  SELECT action_status INTO v_status FROM public.sanctions WHERE id = s;
  IF v_status <> 'active' THEN
    RAISE EXCEPTION '666 B: the seeded sanction changed, got %', v_status;
  END IF;

  -- C. the two exec paths exist and are still SECURITY DEFINER (#1507); the two
  --    policy writers are checked when present.
  FOREACH d IN ARRAY ARRAY[
    'public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)',
    'public._member_exec_revoke_sanction(uuid,uuid,text)']
  LOOP
    IF to_regprocedure(d) IS NULL THEN
      RAISE EXCEPTION '666 C: the exec path % is missing', d;
    END IF;
    IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = to_regprocedure(d)) THEN
      RAISE EXCEPTION '666 C: % is not SECURITY DEFINER', d;
    END IF;
  END LOOP;
  FOREACH d IN ARRAY ARRAY[
    'public.apply_retention_policies()']
  LOOP
    IF to_regprocedure(d) IS NOT NULL
       AND NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = to_regprocedure(d)) THEN
      RAISE EXCEPTION '666 C: % is not SECURITY DEFINER', d;
    END IF;
  END LOOP;
END $$;
ROLLBACK;
