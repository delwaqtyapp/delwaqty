-- Run after migration 534. Every fixture and resulting row is rolled back.
-- Verifies: a non-owner admin cannot write the admin tables directly, cannot call any of the 14
-- legacy admin mutators (all return 42501), cannot call the renamed _legacy_ bodies, still reads
-- the tables, and the owner passes the gate.
BEGIN;
DO $$
DECLARE
  a uuid := gen_random_uuid();
  t uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  r text := '';
  n int;
  f text;
  calls text[] := ARRAY[
    $q$SELECT public.assign_admin_role('%A%'::uuid,'admin',null)$q$,
    $q$SELECT public.assign_admin_role('x@example.invalid','admin',null)$q$,
    $q$SELECT public.assign_admin_region('%A%'::uuid,'%A%'::uuid,'descendants')$q$,
    $q$SELECT public.assign_admin_region('x@example.invalid','x','descendants')$q$,
    $q$SELECT public.admin_assign_region_by_id('x@example.invalid','%A%'::uuid,'descendants')$q$,
    $q$SELECT public.create_admin_account('%T%'::uuid,null,null,'descendants')$q$,
    -- 554: grant/revoke_admin_permission are no longer owner-only wrappers;
    -- their delegation gates are covered by user_roles_554_regression.sql.
    $q$SELECT public.change_admin_supervisor('%T%'::uuid,'%A%'::uuid,null)$q$,
    $q$SELECT public.deactivate_admin('%T%'::uuid,null)$q$,
    $q$SELECT public.reactivate_admin('%T%'::uuid,null)$q$,
    $q$SELECT public.admin_set_user_role('%T%'::uuid,'admin')$q$,
    -- 534 fix: admin_promote_and_configure_member is NOT in this loop. Now that
    -- `a` is a real active admin, that wrapper lets him through and refuses on
    -- 'an appointment needs a region' instead of 'owner only', so its denial is
    -- not an owner-only denial at all. Its delegation gates live in
    -- 767_delegable_appointment_test.sql, the same way 554 moved
    -- grant/revoke_admin_permission out of this file.
    $q$SELECT public.admin_apply_role_template('%T%'::uuid,'x',null)$q$,
    $q$SELECT public._legacy_grant_admin_permission('%T%'::uuid,'MEMBER_VIEW')$q$];
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o,o::text||'@example.invalid'),(a,a::text||'@example.invalid'),(t,t::text||'@example.invalid');
  INSERT INTO public.users(id,email,role) VALUES (o,o::text||'@example.invalid','customer'),(a,a::text||'@example.invalid','admin'),(t,t::text||'@example.invalid','customer')
    ON CONFLICT(id) DO NOTHING;
  -- handle_new_user already created all three rows as 'customer' when the
  -- auth.users rows landed, so the insert above is a no-op for every one of
  -- them. The roles have to be SET. Without this, `a` was a customer and every
  -- 42501 below was the stranger's denial, not the admin's.
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = a;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES (a,o,true,o);

  PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', a::text, true);
  SET LOCAL ROLE authenticated;

  -- 1. every mutator is forbidden for a non-owner admin (and the legacy body is not callable)
  FOREACH f IN ARRAY calls LOOP
    BEGIN
      EXECUTE replace(replace(f,'%A%',a::text),'%T%',t::text);
      RAISE EXCEPTION 'allowed: %', f;
    EXCEPTION WHEN insufficient_privilege THEN
      -- wrappers must fail on their own gate, not inside the legacy body; the _legacy_ call fails on EXECUTE privilege
      IF f NOT LIKE '%_legacy_%' AND SQLERRM <> 'forbidden: owner only' THEN
        RAISE EXCEPTION 'wrong denial for %: %', f, SQLERRM;
      END IF;
    END;
  END LOOP;

  -- 2. direct writes on the three tables are denied
  BEGIN INSERT INTO public.admin_permission_grants(admin_id,permission) VALUES (a,'MEMBER_VIEW'); RAISE EXCEPTION 'grant insert allowed';
  EXCEPTION WHEN insufficient_privilege OR check_violation OR raise_exception THEN
    IF SQLERRM = 'grant insert allowed' THEN RAISE; END IF; END;
  BEGIN INSERT INTO public.admin_region_assignments(admin_id,region_id) SELECT a, id FROM public.regions LIMIT 1; RAISE EXCEPTION 'region insert allowed';
  EXCEPTION WHEN insufficient_privilege OR check_violation OR raise_exception THEN
    IF SQLERRM = 'region insert allowed' THEN RAISE; END IF; END;
  BEGIN INSERT INTO public.admin_management(admin_id,supervisor_id) VALUES (t,a); RAISE EXCEPTION 'tree insert allowed';
  EXCEPTION WHEN insufficient_privilege OR check_violation OR raise_exception THEN
    IF SQLERRM = 'tree insert allowed' THEN RAISE; END IF; END;
  BEGIN UPDATE public.admin_management SET supervisor_id = a WHERE admin_id = a; GET DIAGNOSTICS n = ROW_COUNT;
    IF n <> 0 THEN RAISE EXCEPTION 'tree update allowed'; END IF;
  EXCEPTION WHEN insufficient_privilege OR raise_exception THEN
    IF SQLERRM = 'tree update allowed' THEN RAISE; END IF; END;
  BEGIN DELETE FROM public.admin_management WHERE admin_id = o; GET DIAGNOSTICS n = ROW_COUNT;
    IF n <> 0 THEN RAISE EXCEPTION 'owner row delete allowed'; END IF;
  EXCEPTION WHEN insufficient_privilege OR raise_exception THEN
    IF SQLERRM = 'owner row delete allowed' THEN RAISE; END IF; END;
  BEGIN UPDATE public.admin_roles SET description = 'x'; RAISE EXCEPTION 'roles update allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  -- 3. reads still work for the admin
  SELECT count(*) INTO n FROM public.admin_management;
  IF n < 1 THEN RAISE EXCEPTION 'admin cannot read tree'; END IF;

  -- 4. the owner passes the gate on every wrapper: no 42501 (any other outcome, including an error
  --    raised later by the legacy body, proves the gate let the owner through)
  PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  FOREACH f IN ARRAY calls LOOP
    CONTINUE WHEN f LIKE '%_legacy_%';
    BEGIN
      EXECUTE replace(replace(f,'%A%',a::text),'%T%',t::text);
    EXCEPTION WHEN OTHERS THEN
      -- any error raised after the gate is fine here; the gate's own denial is not
      IF SQLERRM = 'forbidden: owner only' THEN RAISE EXCEPTION 'owner blocked by gate: %', f; END IF;
    END;
  END LOOP;
  -- the owner reaches the legacy body through the wrapper and the work happens (grant row written)
  PERFORM public.grant_admin_permission(a, 'MEMBER_VIEW');
  IF NOT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id = a AND permission = 'MEMBER_VIEW') THEN
    RAISE EXCEPTION 'owner grant did not land';
  END IF;

  -- the owner promotes a member through assign_admin_role and the tree row lands
  PERFORM public.assign_admin_role(t, 'admin', 'regression');
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t) THEN
    RAISE EXCEPTION 'owner promote did not land';
  END IF;

  -- 5. anon cannot call any wrapper
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  SET LOCAL ROLE anon;
  FOREACH f IN ARRAY calls LOOP
    BEGIN
      EXECUTE replace(replace(f,'%A%',a::text),'%T%',t::text);
      RAISE EXCEPTION 'anon allowed: %', f;
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
  END LOOP;
  RESET ROLE;
END;
$$;
ROLLBACK;
