-- Run after migration 767. Fixtures rolled back.
-- The dead end this pins shut: a delegate holding an explicit ADMIN_ASSIGN
-- grant and the appointment rights can appoint, and cannot do anything the
-- 744 guards forbid.
--   P.  Positive: the delegate appoints a member into a direct child region.
--       The new admin carries the appointer as supervisor, the region
--       assignment, the requested grants in that region, and an audit row.
--   N.  Negatives, all 42501: peer-branch region, the actor's own region,
--       no region, a role other than admin, self appointment, no explicit
--       ADMIN_ASSIGN grant, an inactive admin, a permission with no
--       appointment right (744 R1), a permission set that would equal the
--       appointer's (744 R5).
--   S.  The replace-set stays inside the configured region: a grant in the
--       parent region that the delegate did not select survives (603 H6 rule).
--   O.  The owner path is unchanged: unscoped root appointment and demotion
--       to a non-admin role still work through the legacy body.
--   R.  Regression pin: the 534 wrappers left owner-only still refuse a
--       delegate (admin_set_user_role, change_admin_supervisor,
--       admin_assign_region_by_id).
-- Fixture region tree: country r0 -> governorate r1 -> center r1c -> village
-- r1v; second governorate r2 -> center r2c (peer branch).
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

-- Runs a statement that MUST fail with the expected SQLSTATE (default 42501).
CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT '42501') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

DO $$
DECLARE
  o    uuid := gen_random_uuid();  -- owner
  d1   uuid := gen_random_uuid();  -- delegate: ADMIN_ASSIGN + rights, region r1
  d2   uuid := gen_random_uuid();  -- delegate: NO explicit ADMIN_ASSIGN, region r1
  d3   uuid := gen_random_uuid();  -- delegate: inactive, region r1
  m1   uuid := gen_random_uuid();  -- member, appointed in P, holds a parent-region grant (S)
  m2   uuid := gen_random_uuid();  -- member, peer-branch negative + owner root case
  m3   uuid := gen_random_uuid();  -- member, own-region negative
  m4   uuid := gen_random_uuid();  -- member, no-region negative
  m5   uuid := gen_random_uuid();  -- member, non-admin role negative
  m6   uuid := gen_random_uuid();  -- member, no-ADMIN_ASSIGN negative
  m7   uuid := gen_random_uuid();  -- member, R1 negative (and must stay a non-admin)
  m8   uuid := gen_random_uuid();  -- member, R5 negative
  r0   uuid := gen_random_uuid();
  r1   uuid := gen_random_uuid();
  r1c  uuid := gen_random_uuid();
  r1v  uuid := gen_random_uuid();
  r2   uuid := gen_random_uuid();
  r2c  uuid := gen_random_uuid();
  n int;
  v_role text;
  v_sup uuid;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT u, u::text||'@example.invalid'
      FROM unnest(ARRAY[o,d1,d2,d3,m1,m2,m3,m4,m5,m6,m7,m8]) u;
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users
     WHERE id IN (o,d1,d2,d3,m1,m2,m3,m4,m5,m6,m7,m8)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (d1,d2,d3);

  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r0,'T767-0','country','اختبار ٧٦٧ ٠',NULL),
    (r1,'T767-1','governorate','اختبار ٧٦٧ ١',r0),
    (r1c,'T767-1C','markaz','اختبار ٧٦٧ ١ج',r1),
    (r1v,'T767-1V','village','اختبار ٧٦٧ ١ق',r1c),
    (r2,'T767-2','governorate','اختبار ٧٦٧ ٢',r0),
    (r2c,'T767-2C','markaz','اختبار ٧٦٧ ٢ج',r2);

  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (d1,o,true,o),(d2,o,true,o),(d3,o,false,o);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope,created_by) VALUES
    (d1,r1,'descendants',o),(d2,r1,'descendants',o),(d3,r1,'descendants',o);

  -- d1 holds ADMIN_ASSIGN by an explicit grant (the gate) plus two codes it
  -- can hand on; d2 deliberately holds none, which is the discriminator for
  -- the explicit-grant rule (ADMIN_ASSIGN is in _default_admin_permissions(),
  -- so has_permission() alone would have let d2 through).
  -- 649: creating an admin requires an explicit ADMIN_CREATE grant, and it is
  -- not in _default_admin_permissions(), so the delegating fixture needs both
  -- the capability (ADMIN_CREATE) and the gate for appointing others
  -- (ADMIN_ASSIGN). Without this the P1 appointment below is refused by
  -- _admin_exec_create before 767's own guard is ever reached.
  -- Section S then reconfigures m1 after P1 has made it an admin, and that
  -- branch of the wrapper goes through _admin_exec_region, which requires an
  -- explicit ADMIN_REGION_ASSIGN grant covering the region. Like ADMIN_ASSIGN
  -- it is in _default_admin_permissions(), so has_permission() answers true
  -- and the explicit-grant rule still refuses d1. Without this row S is
  -- refused before it can prove the replace-set stays inside r1c.
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (d1,'ADMIN_CREATE',r1,o),
    (d1,'ADMIN_REGION_ASSIGN',r1,o),
    (d1,'ADMIN_ASSIGN',r1,o),
    (d1,'MEMBER_VIEW',r1,o),
    (d1,'MEMBER_WARN',r1,o),
    (d2,'MEMBER_VIEW',r1,o),
    (m1,'MEMBER_VIEW',r1,o);

  -- Appointment rights are owner-sourced (744 R1). d1 may hand on MEMBER_VIEW
  -- and MEMBER_WARN; it has no right for ORDER_VIEW (R1 negative).
  PERFORM pg_temp.as_user(o);
  PERFORM public.grant_appointment_right(d1,'MEMBER_VIEW',r1);
  PERFORM public.grant_appointment_right(d1,'MEMBER_WARN',r1);

  -- Fixture guard: the trigger on auth.users already creates these public.users
  -- rows as 'customer', so every role above has to come from an UPDATE, and an
  -- insert with ON CONFLICT DO NOTHING would silently leave a fixture a
  -- customer. Assert the authority helpers agree before anything else runs, or
  -- every negative below could pass for the wrong reason. That is exactly how
  -- admin_lockdown_534_regression came to pin a denial for a customer while
  -- calling it an admin.
  IF NOT public._is_owner_uid(o) THEN
    RAISE EXCEPTION '767 fixture: the owner fixture is not the owner';
  END IF;
  IF NOT public._is_active_admin_uid(d1) OR NOT public._is_active_admin_uid(d2) THEN
    RAISE EXCEPTION '767 fixture: a delegating admin is not an active admin (role UPDATE did not land?)';
  END IF;
  IF public._is_active_admin_uid(d3) THEN
    RAISE EXCEPTION '767 fixture: d3 is meant to be the inactive admin';
  END IF;

  -- ===================== P. the delegate appoints =====================
  PERFORM pg_temp.as_user(d1);
  PERFORM public.admin_promote_and_configure_member(m1,'admin',r1c,ARRAY['MEMBER_VIEW','MEMBER_WARN']);

  SELECT role INTO v_role FROM public.users WHERE id = m1;
  IF v_role IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION '767 P1: the appointee must become an admin, got %', v_role;
  END IF;
  SELECT supervisor_id INTO v_sup FROM public.admin_management WHERE admin_id = m1;
  IF v_sup IS DISTINCT FROM d1 THEN
    RAISE EXCEPTION '767 P1: the appointer must be the supervisor, got %', v_sup;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = m1 AND is_active) THEN
    RAISE EXCEPTION '767 P1: the appointment must create an active tree row';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_region_assignments WHERE admin_id = m1 AND region_id = r1c) THEN
    RAISE EXCEPTION '767 P2: the appointment must carry the region assignment';
  END IF;
  SELECT count(*) INTO n FROM public.admin_permission_grants
   WHERE admin_id = m1 AND region_id = r1c AND granted_by = d1
     AND permission IN ('MEMBER_VIEW','MEMBER_WARN');
  IF n <> 2 THEN
    RAISE EXCEPTION '767 P3: both requested grants must land in the appointed region by the appointer, got %', n;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.activity_logs
     WHERE action = 'ADMIN_APPOINTED_BY_DELEGATE' AND resource_id = m1::text
  ) THEN
    RAISE EXCEPTION '767 P4: the appointment must be audited';
  END IF;

  -- ===================== N. the guards =====================
  PERFORM pg_temp.as_user(d1);
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_promote_and_configure_member(%L,%L,%L,NULL)', m2,'admin',r2c),
    '767 N1: peer-branch region');
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_promote_and_configure_member(%L,%L,%L,NULL)', m3,'admin',r1),
    '767 N2: the actor''s own region');
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_promote_and_configure_member(%L,%L,NULL,NULL)', m4,'admin'),
    '767 N3: no region');
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_promote_and_configure_member(%L,%L,%L,NULL)', m5,'governorate_admin',r1c),
    '767 N4: a role other than admin');
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_promote_and_configure_member(%L,%L,%L,NULL)', d1,'admin',r1c),
    '767 N5: self appointment');
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_promote_and_configure_member(%L,%L,%L,%L)', m7,'admin',r1c, ARRAY['ORDER_VIEW']),
    '767 N6: a permission with no appointment right (744 R1)');
  IF EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = m7) THEN
    RAISE EXCEPTION '767 N6: a refused grant must roll the whole appointment back';
  END IF;

  PERFORM pg_temp.as_user(d2);
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_promote_and_configure_member(%L,%L,%L,NULL)', m6,'admin',r1c),
    '767 N7: no explicit ADMIN_ASSIGN grant');

  PERFORM pg_temp.as_user(d3);
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_promote_and_configure_member(%L,%L,%L,NULL)', m6,'admin',r1c),
    '767 N8: an inactive admin');

  -- R5: d1 holds ADMIN_ASSIGN, MEMBER_VIEW, MEMBER_WARN. Appointing m8 with
  -- the two codes d1 also holds leaves m8 lacking only ADMIN_ASSIGN, so the
  -- second grant still passes; the refusal is pinned through the direct
  -- grant RPC instead (744 R5 owns that rule).
  PERFORM pg_temp.as_user(d1);
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_admin_permission(%L,%L,%L)', m8,'ADMIN_ASSIGN',r1c),
    '767 N9: a delegate cannot hand on the appointment gate itself');

  -- ===================== S. the replace-set stays in its region =====================
  PERFORM pg_temp.as_user(d1);
  PERFORM public.admin_promote_and_configure_member(m1,'admin',r1c,ARRAY['MEMBER_WARN']);
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_permission_grants
     WHERE admin_id = m1 AND permission = 'MEMBER_VIEW' AND region_id = r1
  ) THEN
    RAISE EXCEPTION '767 S1: configuring r1c must not touch the parent-region grant';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.admin_permission_grants
     WHERE admin_id = m1 AND permission = 'MEMBER_VIEW' AND region_id = r1c
  ) THEN
    RAISE EXCEPTION '767 S2: a code left out of the replace-set must be removed in the configured region';
  END IF;

  -- ===================== O. the owner path is unchanged =====================
  PERFORM pg_temp.as_user(o);
  PERFORM public.admin_promote_and_configure_member(m2,'admin',NULL,NULL);
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = m2 AND is_active) THEN
    RAISE EXCEPTION '767 O1: the owner must still appoint at root level';
  END IF;
  PERFORM public.admin_promote_and_configure_member(m1,'customer',NULL,NULL);
  SELECT role INTO v_role FROM public.users WHERE id = m1;
  IF v_role IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION '767 O2: the owner must still demote, got %', v_role;
  END IF;

  -- ===================== R. owner-only wrappers stay closed =====================
  PERFORM pg_temp.as_user(d1);
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_set_user_role(%L,%L)', m2,'admin'),
    '767 R1: admin_set_user_role stays owner-only');
  PERFORM pg_temp.must_fail(
    format('SELECT public.change_admin_supervisor(%L,%L,NULL)', m2,d1),
    '767 R2: change_admin_supervisor stays owner-only');
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_assign_region_by_id(%L,%L,%L)', m2::text,r1c,'descendants'),
    '767 R3: admin_assign_region_by_id stays owner-only');

  RAISE NOTICE '767: all checks passed';
END $$;

ROLLBACK;
