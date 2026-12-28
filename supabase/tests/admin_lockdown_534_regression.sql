-- Run after migration 534. Every fixture and resulting row is rolled back.
-- Verifies: a non-owner admin cannot write the admin tables directly, cannot call any of the 14
-- legacy admin mutators (all return 42501), cannot call the renamed _legacy_ bodies, still reads
-- the tables, and the owner passes the gate.
-- 885: the five wrappers it re-gated (region-assign x3, role-assign x2) deny a codeless
-- admin with APPOINT_NO_PERMISSION; the rest still say 'forbidden: owner only'. The per-wrapper
-- expectation lives in section 1.
-- 1304: create_admin_account and admin_apply_role_template are revoked from authenticated, so
-- those two are refused at the door ('permission denied for function') instead of by their guard.
-- The owner's own call is refused the same way in section 4, and that is asserted rather than
-- tolerated.
BEGIN;
DO $$
DECLARE
  a uuid := gen_random_uuid();
  t uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  rg uuid := gen_random_uuid();
  r text := '';
  n int;
  f text;
  v_expected text;
  calls text[] := ARRAY[
    $q$SELECT public.assign_admin_role('%A%'::uuid,'admin',null)$q$,
    -- 1414 dropped the three-argument text form; an untyped positional call now
    -- matches both remaining overloads and fails with 42725 before any privilege
    -- check. The call names the four-argument form so the refusal is the ACL's.
    $q$SELECT public.assign_admin_role('x@example.invalid'::text,'admin'::text,null::uuid,'regression'::text)$q$,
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

  -- 1414: a promotion carries the branch the admin will run. The region is created here so the
  -- promotion below can name it; the tree row is still created by the promotion and not by an
  -- insert, which is what the case at the top of this file asserts is refused.
  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
  VALUES (rg, 'zz534-r', 'country', 'zz534 R', 'zz534 R', NULL);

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
      -- 1304: create_admin_account and admin_apply_role_template are revoked from
      -- authenticated, so those two are refused at the door and never reach their
      -- guard. Both are 42501, so the expected message is what separates them, and
      -- the guard behind the door is asserted in 885 case 9 and in the 1304 test.
      IF f NOT LIKE '%_legacy_%' THEN
        v_expected := CASE
          WHEN f ~ 'create_admin_account|admin_apply_role_template'
            THEN 'permission denied for function'
          WHEN f ~ 'admin_assign_region_by_id|assign_admin_region\(|admin_set_user_role'
            THEN 'APPOINT_NO_PERMISSION'
          -- 1414 rewords this one refusal. The rule is unchanged - a non-owner admin
          -- is refused - but the four-argument assign_admin_role raises
          -- 'Not authorized' where 534 raised 'forbidden: owner only'. Two wordings
          -- for one rule is deliberate and is not to be harmonised: the wrappers
          -- 534 still covers keep its wording, and the form 1414 defines carries
          -- its own. A caller told 'forbidden: owner only' by a function whose gate
          -- is owner-or-country-admin would be told something untrue.
          WHEN f ~ 'assign_admin_role\(''x@example'
            THEN 'Not authorized'
          ELSE 'forbidden: owner only'
        END;
        IF position(v_expected in SQLERRM) = 0 THEN
          RAISE EXCEPTION 'wrong denial for %: % (expected %)', f, SQLERRM, v_expected;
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
      -- any error raised after the gate is fine here; the gate's own denial is not.
      -- 1304 revoked EXECUTE on create_admin_account and admin_apply_role_template
      -- from authenticated, and the owner is authenticated like any other client,
      -- so for those two the ACL refusal is the expected outcome. It is asserted
      -- as such rather than tolerated: before this, the check only raised on the
      -- exact string 'forbidden: owner only', so a permission-denied refusal would
      -- have read as "the gate let the owner through" and gone vacuous.
      IF f ~ 'create_admin_account|admin_apply_role_template' THEN
        IF SQLERRM NOT LIKE '%permission denied for function%' THEN
          RAISE EXCEPTION '1304: the owner was refused % by something other than the revoked grant: %', f, SQLERRM;
        END IF;
      ELSIF SQLERRM = 'forbidden: owner only' OR SQLERRM = 'APPOINT_NO_PERMISSION' THEN
        RAISE EXCEPTION 'owner blocked by gate: % (%)', f, SQLERRM;
      END IF;
    END;
  END LOOP;
  -- the owner reaches the legacy body through the wrapper and the work happens (grant row written)
  PERFORM public.grant_admin_permission(a, 'MEMBER_VIEW');
  IF NOT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id = a AND permission = 'MEMBER_VIEW') THEN
    RAISE EXCEPTION 'owner grant did not land';
  END IF;

  -- the owner promotes a member, and the tree row lands. After 1414 the promotion route is
  -- admin_promote_and_configure_member with the branch the admin will run: the three-argument
  -- assign_admin_role cannot carry a region, so it no longer creates an admin that is not one.
  PERFORM public.admin_promote_and_configure_member(t, 'admin', rg, NULL);
  -- and the three-argument wrapper still reaches the tree for a member who is already an admin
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
