-- Run after migration 554. Everything is rolled back.
-- Verifies:
--   A. multi-role is additive and explicit: flag-off refusal, owner-only
--      grant, primary users.role never changes, no automatic role from the
--      approval flow, my_roles list, app switch limited to held roles,
--      revoke clears the active role;
--   B. single-permission delegation: an admin grants only a permission they
--      hold by EXPLICIT grant AND hold the appointment right for (744 R1:
--      the owner grants the right deliberately; the apply-time backfill
--      cannot cover test-time grants), in their own region, to their own
--      subordinate, never financial/owner-only codes, never to themselves,
--      and one grant or revoke leaves the others untouched.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

-- Runs a statement that MUST fail with the expected SQLSTATE (default 42501,
-- insufficient_privilege); success or a different error aborts the test.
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
  o  uuid := gen_random_uuid();   -- owner
  a1 uuid := gen_random_uuid();   -- regional admin, supervisor of a2 and a3
  a2 uuid := gen_random_uuid();   -- subordinate in r1
  a3 uuid := gen_random_uuid();   -- subordinate in r2 (outside a1 scope)
  a4 uuid := gen_random_uuid();   -- admin directly under the owner
  c1 uuid := gen_random_uuid();   -- customer
  m1 uuid := gen_random_uuid();   -- merchant
  r1 uuid := gen_random_uuid();
  r1c uuid := gen_random_uuid();  -- child of r1
  r2 uuid := gen_random_uuid();
  n int;
  j jsonb;
  v_role text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a1,a1::text||'@example.invalid'),
    (a2,a2::text||'@example.invalid'),(a3,a3::text||'@example.invalid'),
    (a4,a4::text||'@example.invalid'),(c1,c1::text||'@example.invalid'),
    (m1,m1::text||'@example.invalid');
  -- handle_new_user may or may not have created the public rows: upsert
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,a1,a2,a3,a4,c1,m1)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner'    WHERE id = o;
  UPDATE public.users SET role = 'admin'    WHERE id IN (a1,a2,a3,a4);
  UPDATE public.users SET role = 'merchant' WHERE id = m1;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (a1,o,true,o),(a4,o,true,o),(a2,a1,true,o),(a3,a1,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T554-1','city','اختبار ١',NULL),
    (r1c,'T554-1C','district','اختبار ١ج',r1),
    (r2,'T554-2','city','اختبار ٢',NULL);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES
    (a1,r1,o,'descendants'),(a2,r1,o,'descendants'),(a3,r2,o,'descendants'),(a4,r1,o,'descendants');

  -- ===================== A. multi-role =====================
  SELECT count(*) INTO n FROM public.user_roles;
  IF n <> 0 THEN RAISE EXCEPTION 'user_roles must start empty, got %', n; END IF;

  -- flag ships false
  IF COALESCE((SELECT (feature_flags->>'multi_role_enabled')::boolean FROM public.platform_settings LIMIT 1), true) THEN
    RAISE EXCEPTION 'multi_role_enabled must default to false';
  END IF;

  PERFORM pg_temp.as_user(o);
  PERFORM pg_temp.must_fail(format('SELECT public.owner_grant_user_role(%L,%L)', c1, 'merchant'), 'grant with flag off', 'P0001');

  -- owner flips the flag (migration role stands in; the 442 guard allows auth.uid() NULL)
  PERFORM set_config('request.jwt.claims', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  UPDATE public.platform_settings SET feature_flags = feature_flags || '{"multi_role_enabled": true}'::jsonb;

  -- non-owner admin cannot grant a role
  PERFORM pg_temp.as_user(a1);
  PERFORM pg_temp.must_fail(format('SELECT public.owner_grant_user_role(%L,%L)', c1, 'merchant'), 'admin grants role');
  -- a customer cannot grant themselves one
  PERFORM pg_temp.as_user(c1);
  PERFORM pg_temp.must_fail(format('SELECT public.owner_grant_user_role(%L,%L)', c1, 'merchant'), 'self grant');

  PERFORM pg_temp.as_user(o);
  PERFORM public.owner_grant_user_role(c1, 'merchant', 'test');
  SELECT count(*) INTO n FROM public.user_roles WHERE user_id = c1 AND role = 'merchant';
  IF n <> 1 THEN RAISE EXCEPTION 'owner grant should add the row'; END IF;
  SELECT role INTO v_role FROM public.users WHERE id = c1;
  IF v_role <> 'customer' THEN RAISE EXCEPTION 'users.role must not change, got %', v_role; END IF;
  SELECT count(*) INTO n FROM public.audit_log WHERE action = 'USER_ROLE_GRANTED';
  IF n < 1 THEN RAISE EXCEPTION 'grant must be audited'; END IF;
  -- idempotent, and refused for primary / admin / invalid
  PERFORM public.owner_grant_user_role(c1, 'merchant', 'again');
  PERFORM pg_temp.must_fail(format('SELECT public.owner_grant_user_role(%L,%L)', m1, 'merchant'), 'primary role again', 'P0001');
  PERFORM pg_temp.must_fail(format('SELECT public.owner_grant_user_role(%L,%L)', a2, 'merchant'), 'admin target', 'P0001');
  PERFORM pg_temp.must_fail(format('SELECT public.owner_grant_user_role(%L,%L)', c1, 'owner'), 'owner role', 'P0001');
  UPDATE public.users SET role = 'owner' WHERE id = m1;   -- any non-allowlisted primary is refused
  PERFORM pg_temp.must_fail(format('SELECT public.owner_grant_user_role(%L,%L)', m1, 'driver'), 'owner-tier primary', 'P0001');
  UPDATE public.users SET role = 'merchant' WHERE id = m1;
  PERFORM pg_temp.must_fail(format('SELECT public.owner_grant_user_role(%L,%L)', c1, 'admin'), 'admin role', 'P0001');

  -- the client role list and the app switch
  PERFORM pg_temp.as_user(c1);
  j := public.my_roles();
  IF j->>'primary' <> 'customer' OR j->'extra' <> '["merchant"]'::jsonb THEN
    RAISE EXCEPTION 'my_roles wrong: %', j;
  END IF;
  PERFORM public.set_active_app_role('merchant');
  PERFORM public.set_active_app_role('customer');
  PERFORM public.set_active_app_role('merchant');
  PERFORM pg_temp.must_fail('SELECT public.set_active_app_role(''driver'')', 'switch to unheld role');
  PERFORM pg_temp.must_fail('SELECT public.set_active_app_role(''admin'')', 'switch to admin');
  j := public.my_roles();
  IF j->>'active' <> 'merchant' THEN RAISE EXCEPTION 'active role should be merchant: %', j; END IF;
  SELECT role INTO v_role FROM public.users WHERE id = c1;
  IF v_role <> 'customer' THEN RAISE EXCEPTION 'switch must not change users.role'; END IF;
  -- my_roles de-duplicates when an extra row equals the primary role (a later
  -- work-request approval can make the primary role equal an extra one)
  UPDATE public.users SET role = 'merchant' WHERE id = c1;
  j := public.my_roles();
  IF j->>'primary' <> 'merchant' OR j->'extra' <> '[]'::jsonb THEN
    RAISE EXCEPTION 'primary role must not appear in extra: %', j;
  END IF;
  UPDATE public.users SET role = 'customer' WHERE id = c1;

  -- the real path: authenticated role, RLS on, definer RPCs
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.user_roles;
  IF n <> 1 THEN RAISE EXCEPTION 'a user must see exactly their own role rows, got %', n; END IF;
  j := public.my_roles();
  IF j->'extra' <> '["merchant"]'::jsonb THEN RAISE EXCEPTION 'my_roles as authenticated: %', j; END IF;
  PERFORM public.set_active_app_role('customer');
  PERFORM public.set_active_app_role('merchant');
  PERFORM pg_temp.must_fail('SELECT public.set_active_app_role(''driver'')', 'unheld role as authenticated');
  RESET ROLE;
  PERFORM pg_temp.as_user(m1);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.user_roles;
  IF n <> 0 THEN RAISE EXCEPTION 'another user must not see these rows, got %', n; END IF;
  RESET ROLE;
  PERFORM pg_temp.as_user(o);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.user_roles;
  IF n < 1 THEN RAISE EXCEPTION 'owner must see all role rows'; END IF;
  PERFORM public.owner_revoke_user_role(c1, 'driver');   -- no such row: no-op under RLS role
  PERFORM public.owner_grant_user_role(c1, 'merchant', 'again as authenticated');
  RESET ROLE;
  PERFORM pg_temp.as_user(c1);

  -- a user cannot write the tables directly
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.must_fail(format('INSERT INTO public.user_roles(user_id,role) VALUES (%L,%L)', c1, 'driver'), 'direct insert');
  PERFORM pg_temp.must_fail(format('UPDATE public.user_roles SET role = %L WHERE user_id = %L', 'driver', c1), 'direct update');
  PERFORM pg_temp.must_fail(format('DELETE FROM public.user_roles WHERE user_id = %L', c1), 'direct delete');
  RESET ROLE;

  -- revoke clears the active role too
  PERFORM pg_temp.as_user(o);
  PERFORM public.owner_revoke_user_role(c1, 'merchant', 'test');
  SELECT count(*) INTO n FROM public.user_roles WHERE user_id = c1;
  IF n <> 0 THEN RAISE EXCEPTION 'revoke should remove the row'; END IF;
  SELECT count(*) INTO n FROM public.user_active_role WHERE user_id = c1;
  IF n <> 0 THEN RAISE EXCEPTION 'revoke should clear the active role'; END IF;
  PERFORM pg_temp.as_user(a1);
  PERFORM pg_temp.must_fail(format('SELECT public.owner_revoke_user_role(%L,%L)', c1, 'merchant'), 'admin revoke role');

  -- nothing in the approval flow writes user_roles
  IF to_regprocedure('public.decide_work_request(uuid,text,text)') IS NOT NULL THEN
    IF pg_get_functiondef(to_regprocedure('public.decide_work_request(uuid,text,text)')) ILIKE '%user_roles%' THEN
      RAISE EXCEPTION 'decide_work_request must not touch user_roles';
    END IF;
  END IF;

  -- ===================== B. delegation =====================
  PERFORM pg_temp.as_user(o);
  -- owner seeds a1 with explicit grants in r1 (and one owner-only code)
  PERFORM public.grant_admin_permission(a1, 'MEMBER_VIEW', r1);
  PERFORM public.grant_admin_permission(a1, 'OFFER_CREATE', r1);
  PERFORM public.grant_admin_permission(a1, 'FINANCIAL_VIEW', r1);
  -- a1 holds every owner-only code explicitly, so the refusals below come
  -- from the owner-only rule and not from a missing hold
  -- 1433: ADMIN_CREATE is out of this list. grant_admin_permission now refuses
  -- the whole ADMIN_ prefix for everyone, the owner included, so the setup
  -- grant that used to succeed here would abort the fixture before any
  -- assertion ran. The refusal of a delegate granting it is still asserted
  -- below - it now comes from the prefix rule rather than from owner-only.
  PERFORM public.grant_admin_permission(a1, c, r1)
    FROM unnest(ARRAY['VERIFICATION_GRANT','MEMBER_MODERATE','MEMBER_VIEW_DOCUMENTS','MEMBER_VIEW_LOCATION','MEMBER_VIEW_CHAT_HISTORY','AUDIT_LOG_VIEW']) AS c;
  -- 744 R1: a delegate may grant only a code he holds the appointment right
  -- for, so the owner also grants a1 the appointment rights for the two
  -- delegable codes a1 passes on below. Owner-only codes get no appointment
  -- right: the refusals below must still come from their own gates.
  PERFORM public.grant_appointment_right(a1, 'MEMBER_VIEW');
  PERFORM public.grant_appointment_right(a1, 'OFFER_CREATE');
  -- owner can still grant without a region (old behaviour)
  PERFORM public.grant_admin_permission(a2, 'OFFER_REVIEW');

  PERFORM pg_temp.as_user(a1);
  -- ok: held explicitly, own region child, own subordinate
  PERFORM public.grant_admin_permission(a2, 'MEMBER_VIEW', r1c);
  PERFORM public.grant_admin_permission(a2, 'OFFER_CREATE', r1);
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a2 AND granted_by = a1;
  IF n <> 2 THEN RAISE EXCEPTION 'a1 should have granted 2 rows, got %', n; END IF;

  -- not held explicitly (MEMBER_WARN is in the default matrix: must not count)
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'MEMBER_WARN', r1), 'default matrix is not a grant');
  -- financial / owner-only, even though a1 holds FINANCIAL_VIEW
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'FINANCIAL_VIEW', r1), 'financial delegated');
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'MEMBER_BAN', r1), 'ban delegated');
  -- 1433: refused by the ADMIN_ prefix rule, for every caller and every code
  -- under it - not by the owner-only rule this line used to exercise.
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'ADMIN_CREATE', r1), 'admin mgmt delegated (1433 prefix refusal)');
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'VERIFICATION_GRANT', r1), 'verification delegated');
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'MEMBER_MODERATE', r1), 'moderate delegated');
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'MEMBER_VIEW_DOCUMENTS', r1), 'documents delegated');
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'MEMBER_VIEW_LOCATION', r1), 'location delegated');
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'MEMBER_VIEW_CHAT_HISTORY', r1), 'chat history delegated');
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'AUDIT_LOG_VIEW', r1), 'audit log delegated');
  -- outside the actor's region / outside the target's region
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a3, 'MEMBER_VIEW', r2), 'region outside actor scope');
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a3, 'MEMBER_VIEW', r1), 'region outside target scope');
  -- region required for a delegate
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L)', a2, 'MEMBER_VIEW'), 'no region');
  -- self, and a non-subordinate
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a1, 'MEMBER_VIEW', r1), 'self grant', 'P0001');
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a4, 'MEMBER_VIEW', r1), 'not my subordinate');
  -- a subordinate with no appointment right cannot delegate onward
  PERFORM pg_temp.as_user(a2);
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a3, 'MEMBER_VIEW', r1), 'subordinate not supervisor');
  -- a customer cannot call it at all
  PERFORM pg_temp.as_user(c1);
  PERFORM pg_temp.must_fail(format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'MEMBER_VIEW', r1), 'customer');

  -- a grant that cannot land must never look like success (baseline PK is
  -- (admin_id, permission); another scope's row may block the insert)
  PERFORM pg_temp.as_user(o);
  SELECT count(*) INTO n FROM public.audit_log WHERE action = 'ADMIN_PERMISSION_GRANTED';
  PERFORM public.grant_admin_permission(a2, 'MEMBER_VIEW', r1c);   -- exact repeat: no-op, no audit
  IF (SELECT count(*) FROM public.audit_log WHERE action = 'ADMIN_PERMISSION_GRANTED') <> n THEN
    RAISE EXCEPTION 'idempotent repeat must not audit';
  END IF;
  DECLARE ok boolean; BEGIN
    ok := true;
    BEGIN PERFORM public.grant_admin_permission(a2, 'MEMBER_VIEW');   -- unscoped row beside the r1c row
    EXCEPTION WHEN OTHERS THEN ok := false; END;
    IF ok AND NOT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id = a2 AND permission = 'MEMBER_VIEW' AND region_id IS NULL) THEN
      RAISE EXCEPTION 'unscoped grant returned success but wrote nothing';
    END IF;
    ok := true;
    BEGIN PERFORM public.grant_admin_permission(a2, 'MEMBER_VIEW', r2);   -- same permission, second region
    EXCEPTION WHEN OTHERS THEN ok := false; END;
    IF ok AND NOT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id = a2 AND permission = 'MEMBER_VIEW' AND region_id = r2) THEN
      RAISE EXCEPTION 'second-region grant returned success but wrote nothing';
    END IF;
  END;
  -- put a1/the state back for the revoke checks below
  DELETE FROM public.admin_permission_grants WHERE admin_id = a2 AND permission = 'MEMBER_VIEW' AND (region_id IS NULL OR region_id = r2);
  PERFORM pg_temp.as_user(a1);

  -- single revoke leaves the others untouched
  PERFORM pg_temp.as_user(a1);
  PERFORM public.revoke_admin_permission(a2, 'MEMBER_VIEW');
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = a2 AND permission = 'MEMBER_VIEW';
  IF n <> 0 THEN RAISE EXCEPTION 'MEMBER_VIEW should be revoked'; END IF;
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = a2 AND permission IN ('OFFER_CREATE','OFFER_REVIEW');
  IF n <> 2 THEN RAISE EXCEPTION 'other grants must survive, got %', n; END IF;
  -- delegate cannot revoke an unscoped (owner-made) row, nor an owner-only code
  PERFORM pg_temp.must_fail(format('SELECT public.revoke_admin_permission(%L,%L)', a2, 'OFFER_REVIEW'), 'unscoped row is owner-only');
  PERFORM pg_temp.must_fail(format('SELECT public.revoke_admin_permission(%L,%L)', a2, 'FINANCIAL_VIEW'), 'financial revoke');
  PERFORM pg_temp.must_fail(format('SELECT public.revoke_admin_permission(%L,%L)', a4, 'OFFER_CREATE'), 'not my subordinate');
  PERFORM pg_temp.must_fail(format('SELECT public.revoke_admin_permission(%L,%L)', a1, 'OFFER_CREATE'), 'self revoke', 'P0001');
  -- owner can revoke anything, including the unscoped row
  PERFORM pg_temp.as_user(o);
  PERFORM public.revoke_admin_permission(a2, 'OFFER_REVIEW');
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = a2 AND permission = 'OFFER_REVIEW';
  IF n <> 0 THEN RAISE EXCEPTION 'owner revoke should remove the unscoped row'; END IF;
  -- ===================== C. one row per (admin, permission, scope) =====================
  -- the baseline PK (admin_id, permission) is gone
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.admin_permission_grants'::regclass
              AND conname = 'admin_permission_grants_pkey') THEN
    RAISE EXCEPTION 'admin_permission_grants_pkey must be dropped by 554';
  END IF;
  PERFORM pg_temp.as_user(o);
  -- same permission, two regions: both land
  PERFORM public.grant_admin_permission(a4, 'OFFER_CREATE', r1);
  PERFORM public.grant_admin_permission(a4, 'OFFER_CREATE', r2);
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = a4 AND permission = 'OFFER_CREATE';
  IF n <> 2 THEN RAISE EXCEPTION 'two region rows must land, got %', n; END IF;
  -- an unscoped owner row beside the region rows
  PERFORM public.grant_admin_permission(a4, 'OFFER_CREATE');
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = a4 AND permission = 'OFFER_CREATE';
  IF n <> 3 THEN RAISE EXCEPTION 'unscoped row must coexist with region rows, got %', n; END IF;
  -- an exact repeat adds nothing
  PERFORM public.grant_admin_permission(a4, 'OFFER_CREATE', r2);
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = a4 AND permission = 'OFFER_CREATE';
  IF n <> 3 THEN RAISE EXCEPTION 'exact repeat must not add a row, got %', n; END IF;
  -- revoking one scope leaves the others
  PERFORM public.revoke_admin_permission(a4, 'OFFER_CREATE', r1);
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = a4 AND permission = 'OFFER_CREATE';
  IF n <> 2 THEN RAISE EXCEPTION 'revoking r1 must leave 2 rows, got %', n; END IF;
  IF EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id = a4 AND permission = 'OFFER_CREATE' AND region_id = r1) THEN
    RAISE EXCEPTION 'the r1 row should be gone';
  END IF;
  PERFORM public.revoke_admin_permission(a4, 'OFFER_CREATE', r2);
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = a4 AND permission = 'OFFER_CREATE' AND region_id IS NULL;
  IF n <> 1 THEN RAISE EXCEPTION 'the unscoped row must survive a scoped revoke'; END IF;
  -- the dead legacy grant function no longer names the PK either
  PERFORM public._legacy_grant_admin_permission(a3, 'MEMBER_VIEW');
  PERFORM public._legacy_grant_admin_permission(a3, 'MEMBER_VIEW');
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = a3 AND permission = 'MEMBER_VIEW';
  IF n <> 1 THEN RAISE EXCEPTION 'legacy grant repeat must not duplicate, got %', n; END IF;
  -- the owner promote path (named the old PK in ON CONFLICT) still works with rows in place
  PERFORM public.admin_promote_and_configure_member(a4, 'admin', NULL, ARRAY['OFFER_CREATE','MEMBER_VIEW']);
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = a4 AND permission = 'OFFER_CREATE';
  IF n <> 1 THEN RAISE EXCEPTION 'promote must not duplicate an existing grant, got %', n; END IF;
  SELECT count(*) INTO n FROM public.admin_permission_grants WHERE admin_id = a4 AND permission = 'MEMBER_VIEW';
  IF n <> 1 THEN RAISE EXCEPTION 'promote must add a missing grant, got %', n; END IF;

  SELECT count(*) INTO n FROM public.audit_log WHERE action IN ('ADMIN_PERMISSION_GRANTED','ADMIN_PERMISSION_REVOKED');
  IF n < 5 THEN RAISE EXCEPTION 'grants and revokes must be audited, got %', n; END IF;
END
$$;

ROLLBACK;
