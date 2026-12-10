-- 1303: an admin with no region assignment is scoped to nothing, a promotion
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
-- Rolled back. Fixtures are named zz1303w so nothing collides.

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
  v_state    text;
  v_err      text;
  v_bool     boolean;
  v_seen     bigint;
  v_fail     text[] := '{}';
BEGIN
  -- ── fixtures ───────────────────────────────────────────────────────────────
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,   v_owner::text   || '@zz1303w.invalid'),
    (v_admin_a, v_admin_a::text || '@zz1303w.invalid'),
    (v_admin_0, v_admin_0::text || '@zz1303w.invalid'),
    (v_admin_2, v_admin_2::text || '@zz1303w.invalid'),
    (v_member,  v_member::text  || '@zz1303w.invalid'),
    (v_member2, v_member2::text || '@zz1303w.invalid')
    ON CONFLICT DO NOTHING;

  INSERT INTO public.users(id, email, role) VALUES
    (v_owner,   v_owner::text   || '@zz1303w.invalid', 'owner'),
    (v_admin_a, v_admin_a::text || '@zz1303w.invalid', 'admin'),
    (v_admin_0, v_admin_0::text || '@zz1303w.invalid', 'admin'),
    (v_admin_2, v_admin_2::text || '@zz1303w.invalid', 'admin'),
    (v_member,  v_member::text  || '@zz1303w.invalid', 'customer'),
    (v_member2, v_member2::text || '@zz1303w.invalid', 'customer');

  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id) VALUES
    (v_region_a,  'zz1303w-a',  'governorate', 'zz1303w A',  'zz1303w A',  NULL),
    (v_region_a1, 'zz1303w-a1', 'center',      'zz1303w A1', 'zz1303w A1', v_region_a),
    (v_region_b,  'zz1303w-b',  'governorate', 'zz1303w B',  'zz1303w B',  NULL);

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
    (v_admin_a, v_owner,   true, v_owner),
    (v_admin_0, v_owner,   true, v_owner),
    (v_admin_2, v_admin_a, true, v_owner);

  -- admin_a runs root A and its descendants; admin_0 runs nothing at all;
  -- admin_2 is under admin_a and holds no assignment of their own yet.
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (v_admin_a, v_region_a, 'descendants', v_owner);

  -- The promotion below must fail on the region rule, not on the grant rule.
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id) VALUES
    (v_admin_a, 'ADMIN_CREATE', v_owner, NULL);

  -- ── 1. an admin with no assignments is scoped to nothing ───────────────────
  SELECT public._region_in_scope(v_admin_0, v_region_b) INTO v_bool;
  IF v_bool IS DISTINCT FROM false THEN
    v_fail := v_fail || format('1303: an admin with no region assignment is in scope of root B (%s) - that is the fallback that makes an unassigned admin universal', v_bool);
  END IF;
  SELECT public._region_in_scope(v_admin_0, v_region_a) INTO v_bool;
  IF v_bool IS DISTINCT FROM false THEN
    v_fail := v_fail || format('1303: an admin with no region assignment is in scope of root A (%s)', v_bool);
  END IF;
  -- the owner branch must survive the tightening
  SELECT public._region_in_scope(v_owner, v_region_b) INTO v_bool;
  IF v_bool IS DISTINCT FROM true THEN
    v_fail := v_fail || '1303: the owner is no longer unconditional in _region_in_scope - the tightening removed the wrong branch';
  END IF;

  -- ── 2. as the country admin of root A ──────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_admin_a::text, true);
  PERFORM set_config('role', 'authenticated', true);

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.assign_admin_role(v_member::text || '@zz1303w.invalid', 'admin', NULL::uuid);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '22023' THEN
    v_fail := v_fail || format('1303: promoting a member to admin without a branch was not refused with REGION_REQUIRED (state %s, error %s) - an admin minted this way has no assignment, and defect 1 then makes them global',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%REGION_REQUIRED%' THEN
    v_fail := v_fail || format('1303: the promotion was refused with 22023 but not for the region (%s)', v_err);
  END IF;

  -- the demotion path through the same RPC still works with no region
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.assign_admin_role(v_admin_2::text || '@zz1303w.invalid', 'driver', NULL::uuid);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1303: assign_admin_role no longer demotes (state %s, error %s) - the wrapper must refuse only the create branch', v_state, v_err);
  END IF;
  -- put the fixture back for the rest of the file
  UPDATE public.users SET role = 'admin', user_type = 'admin' WHERE id = v_admin_2;

  -- the promotion with a branch inside the caller's scope succeeds
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.assign_admin_role(v_member::text || '@zz1303w.invalid', 'admin', v_region_a1);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1303: a country admin could not promote with a branch inside their scope (state %s, error %s)', v_state, v_err);
  ELSE
    SELECT public._region_in_scope(v_member, v_region_a1) INTO v_bool;
    IF v_bool IS DISTINCT FROM true THEN
      v_fail := v_fail || '1303: the promoted admin is not in scope of the branch they were given';
    END IF;
    SELECT public._region_in_scope(v_member, v_region_b) INTO v_bool;
    IF v_bool IS DISTINCT FROM false THEN
      v_fail := v_fail || '1303: the promoted admin is in scope of root B, which nobody gave them';
    END IF;
  END IF;

  -- the widening moves through the region RPC
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(v_admin_a::text || '@zz1303w.invalid', v_region_b);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1303: a country admin of root A could assign THEMSELVES root B (state %s, error %s) - the self-widening path is still open through admin_assign_region_by_id',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(v_admin_2::text || '@zz1303w.invalid', v_region_b);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1303: a country admin of root A could assign another admin root B (state %s, error %s)',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  SELECT count(*) INTO v_seen FROM public.admin_region_assignments WHERE region_id = v_region_b;
  IF v_seen <> 0 THEN
    v_fail := v_fail || format('1303: %s assignment rows on root B survived the two refusals', v_seen);
  END IF;

  -- and the in-scope assignment still works
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(v_admin_2::text || '@zz1303w.invalid', v_region_a1);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1303: a country admin could not assign a branch inside their own scope (state %s, error %s) - the fix must not close the legitimate path', v_state, v_err);
  END IF;
  SELECT count(*) INTO v_seen
    FROM public.admin_region_assignments
   WHERE admin_id = v_admin_2 AND region_id = v_region_a1;
  IF v_seen <> 1 THEN
    v_fail := v_fail || format('1303: the in-scope assignment did not land (%s rows)', v_seen);
  END IF;

  -- ── 3. the owner ───────────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_assign_region_by_id(v_owner::text || '@zz1303w.invalid', v_region_b);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1303: the owner could not change their own scope (state %s, error %s) - the self-target refusal must exempt the owner', v_state, v_err);
  END IF;

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.assign_admin_role(v_member2::text || '@zz1303w.invalid', 'admin', v_region_b);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1303: the owner could not promote into root B (state %s, error %s)', v_state, v_err);
  END IF;

  -- ── the comment stripper, proved by a negative control ─────────────────────
  -- The postcheck matches code, so a body carrying the tokens only in comments
  -- must come back without them; without this case "the check is comment-proof"
  -- is a sentence rather than a measurement. The positive control is the other
  -- half: the same tokens as real code must survive, or the stripper would make
  -- the postcheck refuse a correct body.
  BEGIN
    CREATE OR REPLACE FUNCTION public.zz1303_probe() RETURNS void LANGUAGE plpgsql AS $p$
    BEGIN
      -- REGION_REQUIRED _admin_exec_region
      NULL;
    END;
    $p$;
    IF position('REGION_REQUIRED' in public._strip_sql_comments(pg_get_functiondef('public.zz1303_probe()'::regprocedure))) > 0
       OR position('_admin_exec_region' in public._strip_sql_comments(pg_get_functiondef('public.zz1303_probe()'::regprocedure))) > 0 THEN
      v_fail := v_fail || '1303: the comment stripper left a token that appears only in a comment, so the postcheck can be satisfied by prose';
    END IF;

    CREATE OR REPLACE FUNCTION public.zz1303_probe2() RETURNS void LANGUAGE plpgsql AS $p$
    BEGIN
      PERFORM public._admin_exec_region(auth.uid(), auth.uid(), NULL, 'self');
    END;
    $p$;
    IF position('_admin_exec_region' in public._strip_sql_comments(pg_get_functiondef('public.zz1303_probe2()'::regprocedure))) = 0 THEN
      v_fail := v_fail || '1303: the comment stripper removed real code, so the postcheck would refuse a correct body';
    END IF;

    DROP FUNCTION public.zz1303_probe();
    DROP FUNCTION public.zz1303_probe2();
  END;

  IF array_length(v_fail, 1) IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'assert_failure',
      MESSAGE = format('1303: %s assertion(s) failed', array_length(v_fail, 1)),
      DETAIL  = array_to_string(v_fail, E'\n');
  END IF;
END
$$;

ROLLBACK;
