-- 1312: the unified promotion RPC calls assign_admin_role by name.
--
-- The defects this file pins, each with the assertion that fails before the
-- migration and passes after:
--
--   1. The positional call resolved the string 'Configured from Member
--      Operations Center' into `p_region_id uuid`, so every promotion
--      through the RPC died with `invalid input syntax for type uuid`
--      (22P02). Asserted that a promotion with a region succeeds and the
--      region lands exactly once, and that the catalog carries the named
--      call and not the positional one.
--   2. A promotion without a region for a new admin must refuse with
--      REGION_REQUIRED (22023) - the meaningful refusal - not with the cast
--      error. Asserted on a fresh member.
--   3. The RPC's own region call must still assign for an existing admin:
--      assign_admin_role takes the role-update path for them and assigns no
--      region, so the RPC call is what assigns theirs. Asserted by
--      promoting the same admin into a second region and counting both rows.
--
-- The positive control is the other side: a promotion with a region works,
-- a promotion into a second region works, and the region a new admin was
-- given is assigned exactly once - so a version that simply skipped the
-- second call would fail here rather than pass.
--
-- Rolled back. Fixtures are named zz1312w so nothing collides.

BEGIN;

DO $$
DECLARE
  v_owner   uuid := gen_random_uuid();
  v_admin_c uuid := gen_random_uuid();
  v_member  uuid := gen_random_uuid();
  v_member2 uuid := gen_random_uuid();
  v_region_c uuid := gen_random_uuid();
  v_region_d uuid := gen_random_uuid();
  v_region_e uuid := gen_random_uuid();
  v_state   text;
  v_err     text;
  v_role    text;
  v_seen    bigint;
  v_fail    text[] := '{}';
BEGIN
  -- ── fixtures ───────────────────────────────────────────────────────────────
  -- handle_new_user fires on the auth.users insert and writes the
  -- public.users rows, so the roles are set with UPDATE (as 658's test does).
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,   v_owner::text   || '@zz1312w.invalid'),
    (v_admin_c, v_admin_c::text || '@zz1312w.invalid'),
    (v_member,  v_member::text  || '@zz1312w.invalid'),
    (v_member2, v_member2::text || '@zz1312w.invalid')
    ON CONFLICT DO NOTHING;

  INSERT INTO public.users(id, email, role)
    SELECT id, email, 'customer' FROM auth.users
     WHERE id IN (v_owner, v_admin_c, v_member, v_member2)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = v_owner;
  UPDATE public.users SET role = 'admin' WHERE id = v_admin_c;

  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id) VALUES
    (v_region_c, 'zz1312w-c', 'country',     'zz1312w C', 'zz1312w C', NULL),
    (v_region_d, 'zz1312w-d', 'governorate', 'zz1312w D', 'zz1312w D', v_region_c),
    (v_region_e, 'zz1312w-e', 'governorate', 'zz1312w E', 'zz1312w E', v_region_c);

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
    (v_admin_c, v_owner, true, v_owner);

  -- admin_c runs the whole country C, and holds both codes the promotion
  -- path asks for: ADMIN_CREATE for the create, ADMIN_REGION_ASSIGN for the
  -- region, both covering the country so both governorates are covered.
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (v_admin_c, v_region_c, 'descendants', v_owner);
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id) VALUES
    (v_admin_c, 'ADMIN_CREATE', v_owner, NULL),
    (v_admin_c, 'ADMIN_REGION_ASSIGN', v_owner, v_region_c);

  PERFORM set_config('request.jwt.claim.sub', v_admin_c::text, true);
  PERFORM set_config('role', 'authenticated', true);

  -- ── 1. a promotion with a region works, and the region lands once ─────────
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_promote_and_configure_member(v_member, 'admin', v_region_d, NULL);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1312: promoting a member to admin with a region failed (state %s, error %s) - the named call did not fix the promotion',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSE
    SELECT role INTO v_role FROM public.users WHERE id = v_member;
    IF v_role IS DISTINCT FROM 'admin' THEN
      v_fail := v_fail || format('1312: the promoted member does not hold role admin (%s)', coalesce(v_role, 'null'));
    END IF;
    SELECT count(*) INTO v_seen
      FROM public.admin_region_assignments
     WHERE admin_id = v_member AND region_id = v_region_d;
    IF v_seen <> 1 THEN
      v_fail := v_fail || format('1312: the promoted admin holds %s assignment rows on the region - the region must land exactly once, not zero times and not twice', v_seen);
    END IF;
  END IF;

  -- ── 2. a promotion without a region refuses with REGION_REQUIRED ───────────
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_promote_and_configure_member(v_member2, 'admin', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '22023' THEN
    v_fail := v_fail || format('1312: promoting a member without a region was not refused with REGION_REQUIRED (state %s, error %s) - before 1312 this was the invalid-uuid cast error, and a silent success would mint an admin with no region',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%REGION_REQUIRED%' THEN
    v_fail := v_fail || format('1312: the promotion was refused with 22023 but not for the region (%s)', v_err);
  END IF;

  -- ── 3. an existing admin can be promoted into a second region ─────────────
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_promote_and_configure_member(v_member, 'admin', v_region_e, NULL);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_fail := v_fail || format('1312: promoting an existing admin into a second region failed (state %s, error %s) - the RPC call after the promotion is what assigns theirs',
                               coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSE
    SELECT count(*) INTO v_seen
      FROM public.admin_region_assignments
     WHERE admin_id = v_member AND region_id IN (v_region_d, v_region_e);
    IF v_seen <> 2 THEN
      v_fail := v_fail || format('1312: the admin holds %s assignment rows across the two regions, expected 2', v_seen);
    END IF;
  END IF;

  -- ── 4. the catalog carries the named call, not the positional one ─────────
  -- (format, not a bare literal: text[] || text needs a typed right side,
  -- and a bare literal resolves to text[] and fails as an array literal.)
  IF position('p_email =>' in (SELECT regexp_replace(prosrc, '\s+', ' ', 'g') FROM pg_proc WHERE oid = 'public.admin_promote_and_configure_member(uuid,text,uuid,text[])'::regprocedure)) = 0 THEN
    v_fail := v_fail || format('%s', '1312: admin_promote_and_configure_member does not call assign_admin_role by name');
  END IF;
  IF position('assign_admin_role(p_member_id::text, p_role, ''Configured' in (SELECT regexp_replace(prosrc, '\s+', ' ', 'g') FROM pg_proc WHERE oid = 'public.admin_promote_and_configure_member(uuid,text,uuid,text[])'::regprocedure)) > 0 THEN
    v_fail := v_fail || format('%s', '1312: the positional call is still in admin_promote_and_configure_member');
  END IF;

  IF array_length(v_fail, 1) IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'assert_failure',
      MESSAGE = format('1312: %s assertion(s) failed', array_length(v_fail, 1)),
      DETAIL  = array_to_string(v_fail, E'\n');
  END IF;
END
$$;

ROLLBACK;
