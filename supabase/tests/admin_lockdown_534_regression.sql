-- Run after migration 534. Every fixture and resulting row is rolled back.
-- Verifies: a non-owner admin cannot write the admin tables directly, cannot call any of the 14
-- legacy admin mutators (all return 42501), cannot call the renamed _legacy_ bodies, still reads
-- the tables, and the owner passes the gate.
-- 885: the five wrappers it re-gated (region-assign x3, role-assign x2) deny a codeless
-- admin with APPOINT_NO_PERMISSION; the creation wrappers and the rest still say
-- 'forbidden: owner only'. The per-wrapper expectation lives in section 1.
BEGIN;
DO $$
DECLARE
  a uuid := gen_random_uuid();
  t uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  r text := '';
  n int;
  f text;
  v_expected text;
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
    $q$SELECT public.admin_promote_and_configure_member('%T%'::uuid,'admin',null,null)$q$,
    $q$SELECT public.admin_apply_role_template('%T%'::uuid,'x',null)$q$,
    $q$SELECT public._legacy_grant_admin_permission('%T%'::uuid,'MEMBER_VIEW')$q$];
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o,o::text||'@example.invalid'),(a,a::text||'@example.invalid'),(t,t::text||'@example.invalid');
  INSERT INTO public.users(id,email,role) VALUES (o,o::text||'@example.invalid','customer'),(a,a::text||'@example.invalid','admin'),(t,t::text||'@example.invalid','customer')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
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
      -- 885: the five appointing wrappers it re-gated refuse with APPOINT_NO_PERMISSION
      -- (the action's own code is missing); creation and the rest stay owner-only.
      IF f NOT LIKE '%_legacy_%' THEN
        v_expected := CASE
          WHEN f ~ 'admin_assign_region_by_id|assign_admin_region\(|admin_set_user_role|admin_apply_role_template'
            THEN 'APPOINT_NO_PERMISSION'
          ELSE 'forbidden: owner only'
        END;
        IF SQLERRM <> v_expected THEN
          RAISE EXCEPTION 'wrong denial for %: %', f, SQLERRM;
        END IF;
      END IF;
    END;
  END LOOP;

  -- 2. direct writes on the three tables are denied
  BEGIN INSERT INTO public.admin_permission_grants(admin_id,permission) VALUES (a,'MEMBER_VIEW'); RAISE EXCEPTION 'grant insert allowed';
  EXCEPTION WHEN insufficient_privilege OR check_violation OR raise_exception THEN
    IF SQLERRM = 'grant insert allowed' THEN RAISE; END IF; END;
  BEGIN INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) SELECT a, id, 'descendants' FROM public.regions LIMIT 1; RAISE EXCEPTION 'region insert allowed';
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
      -- The owner must get past the gate. What this may not be is the gate's own
      -- denial, or an error that says the call never reached a body: a missing
      -- function or column, a feature the server refuses, or an internal error.
      -- Tolerating any error here would let a wrapper that cannot run at all read
      -- as "the owner got through".
      IF SQLSTATE = '42501' OR SQLERRM = 'forbidden: owner only' THEN
        RAISE EXCEPTION '534: the owner was blocked by the gate on %: %', f, SQLERRM;
      END IF;
      IF SQLSTATE LIKE '42%' OR SQLSTATE LIKE '0A%' OR SQLSTATE LIKE 'XX%' OR SQLSTATE = '55000' THEN
        RAISE EXCEPTION '534: % did not reach its body: % (%)', f, SQLERRM, SQLSTATE;
      END IF;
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
