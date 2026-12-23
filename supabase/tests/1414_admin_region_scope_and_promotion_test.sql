-- 1414: an admin with no region assignment is scoped to nothing, a promotion
-- without a branch is refused, and the region RPC cannot widen a caller.
--
-- The three defects this file pins, each with the assertion that fails before
-- the migration and passes after:
--
--   1. `_region_in_scope` returned TRUE for an admin with no assignments
--      (baseline 2947-2954). Asserted false for an admin with no rows in
--      admin_region_assignments, and asserted that the owner is still
--      unconditional so the tightening cannot have been done by removing the
--      owner branch.
--   2. `assign_admin_role` promoted a member with no region, minting an admin
--      that defect 1 then treated as global. Asserted that the three-argument
--      call now raises REGION_REQUIRED (SQLSTATE 22023) when the target is not
--      already an admin, and that the same call with a branch in the caller's
--      scope succeeds and produces an admin scoped to that branch and
--      its descendants only.
--   3. `admin_assign_region_by_id` wrote admin_region_assignments directly with
--      `is_admin()` as its only guard. Asserted that a country admin cannot
--      assign themselves a region outside their scope, cannot assign another
--      admin a region outside their scope, and can assign one inside it.
--   4. The 658 ADMIN_REGION_ASSIGN guard inside `_admin_exec_region` is
--      wiped by the rewrite: the file rebuilds the body from the bare
--      baseline, which does not carry the line 658 injected, and the
--      rollback restores the same bare body. Asserted that the line is in
--      the body after the migration (catalog) and that a supervisor who
--      holds the code for one region cannot assign in another (behaviour),
--      while the same supervisor can assign inside the region the code
--      covers. The rollback file's own postcheck pins the line in the
--      restored body; `1414_admin_region_scope_and_promotion_rollback_test.sql`
--      proves it by running the rollback.
--
-- Fixture repairs, so the file runs on a database the baseline built:
-- handle_new_user writes the public.users rows on the auth.users insert
-- (roles are set with UPDATE, as 658's test does); region A1 is a 'markaz',
-- not a 'center' (the regions type check does not know 'center', and the
-- level it carries is 'center' either way); and the demotion's "put the
-- fixture back" restores the supervisor row the demotion removed, not just
-- the role.
--
-- The positive controls are the other side: a demotion through the
-- three-argument form still works, an in-scope assignment still works, and the
-- owner can do all of it including changing their own scope - so a version of
-- this that simply refused everything would fail here rather than pass.
--
-- Not asserted here, and named so nobody thinks it is: the explicit
-- ADMIN_CREATE grant check inside `_admin_exec_create`. The fixture holds an
-- unscoped ADMIN_CREATE grant precisely so that check is satisfied and the
-- region rule is what this file measures.
--
-- Rolled back. Fixtures are named zz1414w so nothing collides.

BEGIN;

DO $$
DECLARE
  v_owner    uuid := gen_random_uuid();
  v_admin_a  uuid := gen_random_uuid();
  v_admin_0  uuid := gen_random_uuid();
  v_admin_2  uuid := gen_random_uuid();
  v_member   uuid := gen_random_uuid();
  v_member2  uuid := gen_random_uuid();
  v_region_a  uuid := gen_random_uuid();
  v_region_a1 uuid := gen_random_uuid();
  v_region_b  uuid := gen_random_uuid();
  v_admin_c   uuid := gen_random_uuid();
  v_admin_3   uuid := gen_random_uuid();
  v_region_c  uuid := gen_random_uuid();
  v_region_d  uuid := gen_random_uuid();
  v_region_e  uuid := gen_random_uuid();
  v_body      text;
  v_state    text;
  v_err      text;
  v_bool     boolean;
  v_seen     bigint;
  v_fail     text[] := '{}';
BEGIN
  -- ── fixtures ───────────────────────────────────────────────────────────────
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,   v_owner::text   || '@zz1414w.invalid'),
    (v_admin_a, v_admin_a::text || '@zz1414w.invalid'),
    (v_admin_0, v_admin_0::text || '@zz1414w.invalid'),
    (v_admin_2, v_admin_2::text || '@zz1414w.invalid'),
    (v_member,  v_member::text  || '@zz1414w.invalid'),
    (v_member2, v_member2::text || '@zz1414w.invalid')
    ON CONFLICT DO NOTHING;

  -- handle_new_user fires on the auth.users insert above and writes the
  -- public.users rows, so the roles are set with UPDATE (an explicit INSERT
  -- here conflicts with the rows the trigger just wrote).
  INSERT INTO public.users(id, email, role)
    SELECT id, email, 'customer' FROM auth.users
     WHERE id IN (v_owner, v_admin_a, v_admin_0, v_admin_2, v_member, v_member2)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = v_owner;
  UPDATE public.users SET role = 'admin' WHERE id IN (v_admin_a, v_admin_0, v_admin_2);

  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id) VALUES
    (v_region_a,  'zz1414w-a',  'governorate', 'zz1414w A',  'zz1414w A',  NULL),
    (v_region_a1, 'zz1414w-a1', 'markaz',      'zz1414w A1', 'zz1414w A1', v_region_a),
    (v_region_b,  'zz1414w-b',  'governorate', 'zz1414w B',  'zz1414w B',  NULL);

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
    (v_admin_a, v_owner,   true, v_owner),
    (v_admin_0, v_owner,   true, v_owner),
    (v_admin_2, v_admin_a, true, v_owner);

  -- admin_a runs root A and its descendants; admin_0 runs nothing at all;
  -- admin_2 is under admin_a and holds no assignment of their own yet.
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (v_admin_a, v_region_a, 'descendants', v_owner);

  -- The promotion below must fail on the region rule, not on the grant rule.
  -- admin_a holds ADMIN_CREATE (unscoped, for the promotion path) and
  -- ADMIN_REGION_ASSIGN for A (for the region-assignment path): the 658
  -- guard inside _admin_exec_region requires the code covering the target
  -- region, so the in-scope assignment below needs the grant for A, and a
  -- fixture without it would fail on the guard instead of measuring 1414.
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id) VALUES
    (v_admin_a, 'ADMIN_CREATE', v_owner, NULL),
    (v_admin_a, 'ADMIN_REGION_ASSIGN', v_owner, v_region_a),
    -- 885 gated the role-assign wrappers on ADMIN_ROLE_ASSIGN: without it the
    -- demotion in section 2 is refused by the gate, the tree row survives, and
    -- the re-insert below dies on a duplicate key instead of reporting a case.
    (v_admin_a, 'ADMIN_ROLE_ASSIGN', v_owner, v_region_a);

  -- ── 1. an admin with no assignments is scoped to nothing ───────────────────
  SELECT public._region_in_scope(v_admin_0, v_region_b) INTO v_bool;
  IF v_bool IS DISTINCT FROM false THEN
    v_fail := v_fail || format('1414: an admin with no region assignment is in scope of root B (%s) - that is the fallback that makes an unassigned admin universal', v_bool);
  END IF;
  SELECT public._region_in_scope(v_admin_0, v_region_a) INTO v_bool;
  IF v_bool IS DISTINCT FROM false THEN
    v_fail := v_fail || format('1414: an admin with no region assignment is in scope of root A (%s)', v_bool);
  END IF;
  -- the owner branch must survive the tightening
  SELECT public._region_in_scope(v_owner, v_region_b) INTO v_bool;
  IF v_bool IS DISTINCT FROM true THEN
    v_fail := v_fail || '1414: the owner is no longer unconditional in _region_in_scope - the tightening removed the wrong branch';
  END IF;

  -- ── 2. as the country admin of root A ──────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_admin_a::text, true);
  PERFORM set_config('role', 'authenticated', true);

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.assign_admin_role(v_member::text || '@zz1414w.invalid', 'admin', NULL::uuid);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '22023' THEN
    v_fail := v_fail || format('1414: promoting a member to admin without a branch was not refused with REGION_REQUIRED (state %s, error %s) - an admin minted this way has no assignment, and defect 1 then makes them global',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%REGION_REQUIRED%' THEN
    v_fail := v_fail || format('1414: the promotion was refused with 22023 but not for the region (%s)', v_err);
  END IF;

  -- the demotion path through the same RPC still works with no region
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.assign_admin_role(v_admin_2::text || '@zz1414w.invalid', 'driver', NULL::uuid);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1414: assign_admin_role no longer demotes (state %s, error %s) - the wrapper must refuse only the create branch', v_state, v_err);
  END IF;
  -- put the fixture back for the rest of the file. The demotion removed the
  -- tree row as well as the role, and the region RPC below needs the
  -- supervisor row to recognise admin_a as admin_2's supervisor, so the row
  -- comes back with the role. The UPDATE runs as postgres: the users guard
  -- trigger refuses role and user_type writes from an authenticated session,
  -- and this section runs as one.
  PERFORM set_config('role', 'postgres', true);
  UPDATE public.users SET role = 'admin', user_type = 'admin' WHERE id = v_admin_2;
  -- ON CONFLICT DO NOTHING: if the demotion above is refused for any reason the
  -- tree row is still there, and this must leave the failure in v_fail rather
  -- than abort the whole probe with a duplicate key.
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
  VALUES (v_admin_2, v_admin_a, true, v_owner)
  ON CONFLICT DO NOTHING;
  PERFORM set_config('role', 'authenticated', true);

  -- the promotion with a branch inside the caller's scope succeeds
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.assign_admin_role(v_member::text || '@zz1414w.invalid', 'admin', v_region_a1);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1414: a country admin could not promote with a branch inside their scope (state %s, error %s)', v_state, v_err);
  ELSE
    SELECT public._region_in_scope(v_member, v_region_a1) INTO v_bool;
    IF v_bool IS DISTINCT FROM true THEN
      v_fail := v_fail || '1414: the promoted admin is not in scope of the branch they were given';
    END IF;
    SELECT public._region_in_scope(v_member, v_region_b) INTO v_bool;
    IF v_bool IS DISTINCT FROM false THEN
      v_fail := v_fail || '1414: the promoted admin is in scope of root B, which nobody gave them';
    END IF;
  END IF;

  -- the widening moves through the region RPC
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(v_admin_a::text || '@zz1414w.invalid', v_region_b);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1414: a country admin of root A could assign THEMSELVES root B (state %s, error %s) - the self-widening path is still open through admin_assign_region_by_id',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(v_admin_2::text || '@zz1414w.invalid', v_region_b);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1414: a country admin of root A could assign another admin root B (state %s, error %s)',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  SELECT count(*) INTO v_seen FROM public.admin_region_assignments WHERE region_id = v_region_b;
  IF v_seen <> 0 THEN
    v_fail := v_fail || format('1414: %s assignment rows on root B survived the two refusals', v_seen);
  END IF;

  -- and the in-scope assignment still works
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(v_admin_2::text || '@zz1414w.invalid', v_region_a1);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1414: a country admin could not assign a branch inside their own scope (state %s, error %s) - the fix must not close the legitimate path', v_state, v_err);
  END IF;
  SELECT count(*) INTO v_seen
    FROM public.admin_region_assignments
   WHERE admin_id = v_admin_2 AND region_id = v_region_a1;
  IF v_seen <> 1 THEN
    v_fail := v_fail || format('1414: the in-scope assignment did not land (%s rows)', v_seen);
  END IF;

  -- ── 3. the owner ───────────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(v_owner::text || '@zz1414w.invalid', v_region_b);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1414: the owner could not change their own scope (state %s, error %s) - the self-target refusal must exempt the owner', v_state, v_err);
  END IF;

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.assign_admin_role(v_member2::text || '@zz1414w.invalid', 'admin', v_region_b);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1414: the owner could not promote into root B (state %s, error %s)', v_state, v_err);
  END IF;

  -- ── 4. the 658 guard survives the rewrite ────────────────────────────────
  -- Catalog: the line 658 injected is in the body this migration wrote.
  SELECT prosrc INTO v_body
    FROM pg_proc WHERE oid = 'public._admin_exec_region(uuid,uuid,uuid,text)'::regprocedure;
  IF position('/* 658 */' in v_body) = 0 THEN
    v_fail := v_fail || format('%s', '1414: _admin_exec_region no longer carries the 658 marker - the rewrite wiped the ADMIN_REGION_ASSIGN guard');
  END IF;
  IF position('_exec_requires_grant' in v_body) = 0
     OR position('ADMIN_REGION_ASSIGN' in v_body) = 0 THEN
    v_fail := v_fail || format('%s', '1414: _admin_exec_region does not require the ADMIN_REGION_ASSIGN code for the target region');
  END IF;

  -- Behaviour: a supervisor who holds the code for one region, and runs a
  -- country that contains two governorates, cannot assign in the one the
  -- code does not cover - and can assign in the one it does. Scope alone
  -- (_region_in_scope) passes both, so this pair is the guard, not the scope.
  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id) VALUES
    (v_region_c, 'zz1414w-c', 'country',     'zz1414w C', 'zz1414w C', NULL),
    (v_region_d, 'zz1414w-d', 'governorate', 'zz1414w D', 'zz1414w D', v_region_c),
    (v_region_e, 'zz1414w-e', 'governorate', 'zz1414w E', 'zz1414w E', v_region_c);
  -- the new users are created as postgres, for the same guard reason as
  -- the "put the fixture back" UPDATE above.
  PERFORM set_config('role', 'postgres', true);
  INSERT INTO auth.users(id, email) VALUES
    (v_admin_c, v_admin_c::text || '@zz1414w.invalid'),
    (v_admin_3, v_admin_3::text || '@zz1414w.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role)
    SELECT id, email, 'customer' FROM auth.users
     WHERE id IN (v_admin_c, v_admin_3)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'admin' WHERE id IN (v_admin_c, v_admin_3);
  -- The fixture rows are written as the fixture owner, not as a client role: admin_management
  -- carries no INSERT grant for authenticated, and a fixture that needs one is asking for a
  -- widened grant to make a test pass. The role switch moves below the inserts, which is what
  -- the earlier block in this file already does.
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
    (v_admin_c, v_owner,   true, v_owner),
    (v_admin_3, v_admin_c, true, v_owner);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (v_admin_c, v_region_c, 'descendants', v_owner);
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id) VALUES
    (v_admin_c, 'ADMIN_REGION_ASSIGN', v_owner, v_region_d);
  PERFORM set_config('role', 'authenticated', true);

  PERFORM set_config('request.jwt.claim.sub', v_admin_c::text, true);

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(v_admin_3::text || '@zz1414w.invalid', v_region_e);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1414: a supervisor holding ADMIN_REGION_ASSIGN for D could assign in E (state %s, error %s) - the 658 guard is gone and scope alone lets the assignment through',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%ADMIN_REGION_ASSIGN%has not been granted%' THEN
    v_fail := v_fail || format('1414: the E assignment was refused with 42501 but not by the grant guard (%s)', v_err);
  END IF;
  SELECT count(*) INTO v_seen FROM public.admin_region_assignments WHERE admin_id = v_admin_3 AND region_id = v_region_e;
  IF v_seen <> 0 THEN
    v_fail := v_fail || format('1414: %s assignment rows on E survived the refusal', v_seen);
  END IF;

  -- and the assignment inside the covered region still works
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(v_admin_3::text || '@zz1414w.invalid', v_region_d);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1414: a supervisor could not assign inside the region their code covers (state %s, error %s) - the guard must refuse only the uncovered region', v_state, v_err);
  END IF;
  SELECT count(*) INTO v_seen
    FROM public.admin_region_assignments
   WHERE admin_id = v_admin_3 AND region_id = v_region_d;
  IF v_seen <> 1 THEN
    v_fail := v_fail || format('1414: the covered assignment did not land (%s rows)', v_seen);
  END IF;

  -- The postcheck's presence checks mean code, not prose, and that rests on the
  -- stripper. Three assertions, because a stripper that removed everything would
  -- pass a "comment is gone" case while destroying the check it exists to serve:
  -- a line comment goes, a block comment goes, and code survives.
  --
  -- These run as the session's own role, not as a client: 1414 revokes
  -- _strip_sql_comments from PUBLIC, anon and authenticated on purpose (it is an
  -- internal helper, and the revoke is asserted by the migration's own comment),
  -- so calling it as authenticated would test the revoke, not the stripper.
  RESET ROLE;
  -- The revoke is the point of the function, and until now nothing held it: the
  -- assertions below prove what the stripper does to a comment, not who may call
  -- it. Both directions, so a revoke that went too far fails this file as well as
  -- one that did nothing (the shape 1304 uses for the dead admin RPCs).
  IF has_function_privilege('authenticated', 'public._strip_sql_comments(text)', 'EXECUTE') THEN
    v_fail := v_fail || '1414: authenticated still holds EXECUTE on _strip_sql_comments';
  END IF;
  IF has_function_privilege('anon', 'public._strip_sql_comments(text)', 'EXECUTE') THEN
    v_fail := v_fail || '1414: anon still holds EXECUTE on _strip_sql_comments';
  END IF;
  -- service_role, not current_user: the pgTAP runner is a superuser, and a superuser
  -- holds EXECUTE on every function whatever the ACL says, so asking about
  -- current_user would pass for a revoke that stripped every role. This is the role
  -- the migration's own grant list names as the one that keeps it.
  IF NOT has_function_privilege('service_role', 'public._strip_sql_comments(text)', 'EXECUTE') THEN
    v_fail := v_fail || '1414: the revoke went too far - service_role lost _strip_sql_comments';
  END IF;
  IF position('gone' in public._strip_sql_comments(E'SELECT 1; -- gone\n')) > 0 THEN
    v_fail := v_fail || '1414: the stripper left a line comment in place';
  END IF;
  IF position('region_id IS NOT DISTINCT FROM p_region_id'
              in public._strip_sql_comments(
                   '/* region_id IS NOT DISTINCT FROM p_region_id */ SELECT 1;')) > 0 THEN
    v_fail := v_fail || '1414: a block comment survived the stripper and could satisfy a presence check';
  END IF;
  IF position('SELECT 1' in public._strip_sql_comments(E'SELECT 1; -- gone\n')) = 0 THEN
    v_fail := v_fail || '1414: the stripper removed code as well as comments';
  END IF;
  PERFORM set_config('role', 'authenticated', true);
  -- The control, asserted rather than described: the line-only substitution this
  -- file used before the function IS satisfied by a block comment. If that ever
  -- stops being true, the case justifying the function has changed and section 5
  -- needs re-reading.
  IF position('region_id IS NOT DISTINCT FROM p_region_id'
              in regexp_replace('/* region_id IS NOT DISTINCT FROM p_region_id */ SELECT 1;',
                                '--[^' || chr(10) || ']*', '', 'g')) = 0 THEN
    v_fail := v_fail || '1414: the line-only strip no longer demonstrates the defect the stripper fixes';
  END IF;

  IF array_length(v_fail, 1) IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'assert_failure',
      MESSAGE = format('1414: %s assertion(s) failed', array_length(v_fail, 1)),
      DETAIL  = array_to_string(v_fail, E'\n');
  END IF;
END
$$;

ROLLBACK;

