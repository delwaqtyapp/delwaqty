-- Run after migrations 875 and 876. Every fixture and resulting row is rolled back.
-- An admin can hold several level roles at once, and one permission can be
-- denied to one admin without touching anyone else.
--
-- The level roles carry no copied codes: they name a level and the codes are
-- read from _level_default_permissions, so the last assertion pins the single
-- source and the rest exercise the composition.
--
-- Mutation, in words: make _admin_role_permissions_for return an empty array and
-- assertions 2 and 3 fail, because the role stops adding anything. Drop the
-- denial check from has_permission and 7 fails. Make the lift in
-- grant_admin_permission fire for any actor instead of the owner only, and 13
-- fails: the supervisor's refused grant lifts the denial. Delete the lift from
-- the idempotent branch and 19 fails: the re-grant reports success and leaves
-- the code denied. Drop the role-assignment cleanup from either lifecycle path
-- and 24 or 35 fails. Widen either SELECT policy back to USING (true) and 36 or
-- 37 fails. Drop the denial arm from _has_explicit_grant and 45 fails: the
-- denied admin's retained grant row authorizes again. Delete the denied_at arm
-- from the lift's DELETE and 29 fails: a stale replay clears the newer denial.
BEGIN;

SELECT plan(55);

CREATE FUNCTION pg_temp.as_uid(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

DO $fx$
DECLARE
  o uuid := '00000000-0000-4000-8000-000000000001';
  v uuid := '00000000-0000-4000-8000-0000000000c1'; -- village-region admin
  g uuid := '00000000-0000-4000-8000-0000000000c2'; -- governorate-region admin
  rg uuid := '00000000-0000-4000-8000-0000000000e1';
  rv uuid := '00000000-0000-4000-8000-0000000000e3';
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (o, '876-owner@example.invalid'),
    (v, '876-village@example.invalid'),
    (g, '876-governorate@example.invalid');
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin', account_status = 'active' WHERE id IN (v, g);
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
    VALUES (v, o, true, o), (g, o, true, o);
  -- 1007: one root region only. The governorate hangs under the platform root
  -- and the village under the governorate, which is the shape the test
  -- describes; g keeps country status by holding his 'descendants' assignment
  -- on the root.
-- The subquery is repeated here rather than factored into a helper on purpose: a shared
-- helper would have to live in a migration, and a fixture-only function in the schema is
-- worse than one line repeated.
  INSERT INTO public.regions(id, code, type, name_ar, parent_region_id) VALUES
    (rg, '876-GOV', 'governorate', 'محافظة ٨٧٦', (SELECT id FROM public.regions WHERE parent_region_id IS NULL)),
    (rv, '876-VIL', 'village', 'قرية ٨٧٦', rg);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, created_by, scope) VALUES
    (v, rv, o, 'self'),
    (g, (SELECT id FROM public.regions WHERE parent_region_id IS NULL), o, 'descendants');
END $fx$;

-- ---- a village admin given the governorate role ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT is(public.owner_assign_admin_role('00000000-0000-4000-8000-0000000000c1',
           'governorate_admin', '876 test') ->> 'level',
          'governorate',
          '876 owner assigns the governorate role and it resolves to the governorate level');

SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000c1');

SELECT ok(public.has_permission('MEMBER_MODERATE', NULL, NULL),
          '876 the role adds a code his own village level does not give');
SELECT ok((public.get_admin_permissions('00000000-0000-4000-8000-0000000000c1')
           -> 'effective') ? 'MEMBER_MODERATE',
          '876 and the panel reports it in the effective set');

SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT is(jsonb_array_length(public.owner_revoke_admin_role('00000000-0000-4000-8000-0000000000c1',
           'governorate_admin', '876 test') -> 'codes_removed'),
          0,
          '876 removing a level role removes no grants, because it wrote none');

SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000c1');

SELECT ok(NOT public.has_permission('MEMBER_MODERATE', NULL, NULL),
          '876 with the role gone the code is gone');

-- ---- denying one code to one governorate admin ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT lives_ok($q$SELECT public.owner_deny_admin_permission(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_MODERATE', 'not for him')$q$,
          '876 owner denies MEMBER_MODERATE to the governorate admin');

SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000c2');

SELECT ok(NOT public.has_permission('MEMBER_MODERATE', NULL, NULL),
          '876 the denied code is refused even though his level gives it');
SELECT ok(NOT ((public.get_admin_permissions('00000000-0000-4000-8000-0000000000c2')
                -> 'effective') ? 'MEMBER_MODERATE'),
          '876 and it is absent from the effective set');
SELECT ok((public.get_admin_permissions('00000000-0000-4000-8000-0000000000c2')
           -> 'denied') ? 'MEMBER_MODERATE',
          '876 while the panel shows it as denied');

-- ---- the owner cannot be denied, and the seeded catalog is not open yet ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT throws_ok($q$SELECT public.owner_deny_admin_permission(
           '00000000-0000-4000-8000-000000000001', 'ORDER_VIEW', 'no')$q$,
          '22023', 'OWNER_CANNOT_BE_DENIED',
          '876 the owner cannot be denied anything');
SELECT throws_ok($q$SELECT public.owner_assign_admin_role(
           '00000000-0000-4000-8000-0000000000c2', 'regional_admin', 'no')$q$,
          '22023', 'ROLE_NOT_AVAILABLE_YET',
          '876 a role carrying the old vocabulary is refused rather than silently empty');

-- ---- a supervisor cannot lift the owner's denial (review R6) ----
DO $fx2$
DECLARE
  o  uuid := '00000000-0000-4000-8000-000000000001';
  c2 uuid := '00000000-0000-4000-8000-0000000000c2';
  s  uuid := '00000000-0000-4000-8000-0000000000c3';
  d1 uuid := '00000000-0000-4000-8000-0000000000c4';
  d2 uuid := '00000000-0000-4000-8000-0000000000c5';
  rg uuid := '00000000-0000-4000-8000-0000000000e1';
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (s,  '876-supervisor@example.invalid'),
    (d1, '876-demote@example.invalid'),
    (d2, '876-deactivate@example.invalid');
  UPDATE public.users SET role = 'admin', account_status = 'active' WHERE id IN (s, d1, d2);
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
    VALUES (s, o, true, o), (d1, o, true, o), (d2, o, true, o);
  -- the supervisor of the denied admin, holding a delegable code by explicit grant
  UPDATE public.admin_management SET supervisor_id = s WHERE admin_id = c2;
  INSERT INTO public.admin_region_assignments(admin_id, region_id, created_by, scope)
    VALUES (s, rg, o, 'self');
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (s, 'MEMBER_WARN', o, rg);
END $fx2$;

SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT lives_ok($q$SELECT public.owner_deny_admin_permission(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN', 'not for him')$q$,
          '876 owner denies a delegable code to the governorate admin');

SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000c3');

SELECT throws_ok($q$SELECT public.grant_admin_permission(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN',
           '00000000-0000-4000-8000-0000000000e1')$q$,
          '42501', NULL,
          '876 a supervisor cannot lift the owner denial: his grant is refused, not silently dropped');
SELECT is((SELECT count(*) FROM public.admin_permission_denials
            WHERE admin_id = '00000000-0000-4000-8000-0000000000c2'
              AND permission = 'MEMBER_WARN'),
          1::bigint,
          '876 and the owner denial still stands after the supervisor attempt');

-- ---- a grant never lifts the owner's denial; the explicit lift does (review batch 4) ----
-- A denial that a grant can clear is advisory: a region-scoped grant cleared a
-- global denial, and a retry of an earlier grant cleared a newer one. The rule
-- now is that only owner_lift_admin_permission_denial takes a denial back.
SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT throws_ok($q$SELECT public.grant_admin_permission(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN', NULL)$q$,
          '42501', NULL,
          '876 even the owner does not clear a denial by granting: the call is refused');

SELECT is((SELECT count(*) FROM public.admin_permission_denials
            WHERE admin_id = '00000000-0000-4000-8000-0000000000c2'
              AND permission = 'MEMBER_WARN'),
          1::bigint,
          '876 and the denial stands after the refused grant');

SELECT is((SELECT count(*) FROM public.admin_permission_grants
            WHERE admin_id = '00000000-0000-4000-8000-0000000000c2'
              AND permission = 'MEMBER_WARN'),
          0::bigint,
          '876 and no grant row was written that the denial would nullify');

SELECT throws_ok($q$SELECT public.grant_admin_permission(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN',
           '00000000-0000-4000-8000-0000000000e1')$q$,
          '42501', NULL,
          '876 a region-scoped grant does not clear a global denial either');

SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000c2');

SELECT ok(NOT public.has_permission('MEMBER_WARN', NULL, NULL),
          '876 and the denied code still does not work for him');

SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT lives_ok($q$SELECT public.owner_lift_admin_permission_denial(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN', 'restored',
           (SELECT denied_at FROM public.admin_permission_denials
             WHERE admin_id = '00000000-0000-4000-8000-0000000000c2'
               AND permission = 'MEMBER_WARN'))$q$,
          '876 the owner lifts the denial explicitly');

SELECT lives_ok($q$SELECT public.grant_admin_permission(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN', NULL)$q$,
          '876 and the grant then lands');

SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000c2');

SELECT ok(public.has_permission('MEMBER_WARN', NULL, NULL),
          '876 the code works again for the admin it was denied to');

-- a retry is not a decision: the row already exists, so repeating the earlier
-- grant inserts nothing and must not take back the denial made after it
SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT lives_ok($q$SELECT public.owner_deny_admin_permission(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN', 'again')$q$,
          '876 owner denies it a second time');

SELECT throws_ok($q$SELECT public.grant_admin_permission(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN', NULL)$q$,
          '42501', NULL,
          '876 re-granting the row that already exists does not clear the newer denial');

SELECT is((SELECT count(*) FROM public.admin_permission_denials
            WHERE admin_id = '00000000-0000-4000-8000-0000000000c2'
              AND permission = 'MEMBER_WARN'),
          1::bigint,
          '876 and the newer denial stands');

SELECT lives_ok($q$SELECT public.owner_lift_admin_permission_denial(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN', 'for the rest of the file',
           (SELECT denied_at FROM public.admin_permission_denials
             WHERE admin_id = '00000000-0000-4000-8000-0000000000c2'
               AND permission = 'MEMBER_WARN'))$q$,
          '876 the owner lifts it again so the rest of this file runs on a granted code');

-- ---- a lift clears the denial it names, not whichever one matches now (review R7) ----
-- There is one row per (admin, code) and a re-deny overwrites it in place, so a
-- replayed lift would delete the newer denial. The lift takes the denied_at the
-- owner was shown and refuses when the row in the table is newer.
SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT lives_ok($q$SELECT public.owner_deny_admin_permission(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_RESTRICT', 'first')$q$,
          '876 owner denies MEMBER_RESTRICT (denial A)');

CREATE TEMP TABLE IF NOT EXISTS t876_denial_a(denied_at timestamptz);
DELETE FROM t876_denial_a;
INSERT INTO t876_denial_a
SELECT denied_at FROM public.admin_permission_denials
 WHERE admin_id = '00000000-0000-4000-8000-0000000000c2' AND permission = 'MEMBER_RESTRICT';

SELECT pg_sleep(0.01);

SELECT lives_ok($q$SELECT public.owner_deny_admin_permission(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_RESTRICT', 'replaced')$q$,
          '876 a second denial (B) replaces A in place');

SELECT throws_ok(format($q$SELECT public.owner_lift_admin_permission_denial(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_RESTRICT', 'stale replay',
           %L::timestamptz)$q$, (SELECT denied_at FROM t876_denial_a)),
          '40001', 'DENIAL_REPLACED',
          '876 replaying the lift authorized against A does not clear B');

SELECT is((SELECT reason FROM public.admin_permission_denials
            WHERE admin_id = '00000000-0000-4000-8000-0000000000c2'
              AND permission = 'MEMBER_RESTRICT'),
          'replaced'::text,
          '876 and B is still the denial in the table');

SELECT lives_ok($q$SELECT public.owner_lift_admin_permission_denial(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_RESTRICT', 'lift B',
           (SELECT denied_at FROM public.admin_permission_denials
             WHERE admin_id = '00000000-0000-4000-8000-0000000000c2'
               AND permission = 'MEMBER_RESTRICT'))$q$,
          '876 the lift naming B clears it');

SELECT is((SELECT count(*) FROM public.admin_permission_denials
            WHERE admin_id = '00000000-0000-4000-8000-0000000000c2'
              AND permission = 'MEMBER_RESTRICT'),
          0::bigint,
          '876 and the row is gone');

SELECT lives_ok($q$SELECT public.owner_lift_admin_permission_denial(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_RESTRICT', 'retry',
           (SELECT denied_at FROM t876_denial_a))$q$,
          '876 a retry of a lift that already ran is a no-op, not an error');

SELECT throws_ok($q$SELECT public.owner_lift_admin_permission_denial(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_RESTRICT', 'no timestamp')$q$,
          '22023', 'DENIAL_NOT_IDENTIFIED',
          '876 a lift that names no denial is refused rather than clearing whatever matches');

-- ---- a denied supervisor cannot confer the code he is denied (review M1) ----
SELECT lives_ok($q$SELECT public.owner_deny_admin_permission(
           '00000000-0000-4000-8000-0000000000c3', 'MEMBER_WARN', 'not for him either')$q$,
          '876 owner denies MEMBER_WARN to the supervisor himself');

SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000c3');

SELECT throws_ok($q$SELECT public.grant_admin_permission(
           '00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN',
           '00000000-0000-4000-8000-0000000000e1')$q$,
          '42501', NULL,
          '876 a supervisor denied the code no longer holds it, so he cannot confer it');

-- ---- demotion and deactivation take the role assignments with the grants (review R4) ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT lives_ok($q$SELECT public.owner_assign_admin_role(
           '00000000-0000-4000-8000-0000000000c4', 'governorate_admin', 'lifecycle')$q$,
          '876 the owner gives an admin a level role');
SELECT lives_ok($q$SELECT public._admin_exec_role(
           '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-0000000000c4',
           'customer', 'demotion test')$q$,
          '876 the admin is demoted out of the admin role');
SELECT is((SELECT count(*) FROM public.admin_role_assignments
            WHERE admin_id = '00000000-0000-4000-8000-0000000000c4'),
          0::bigint,
          '876 demotion takes the role assignments, so a re-promotion starts empty');

SELECT lives_ok($q$SELECT public.owner_assign_admin_role(
           '00000000-0000-4000-8000-0000000000c5', 'center_admin', 'lifecycle')$q$,
          '876 the owner gives a second admin a level role');
SELECT lives_ok($q$SELECT public._admin_exec_deactivate(
           '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-0000000000c5',
           'deactivation test')$q$,
          '876 the admin is deactivated');
SELECT is((SELECT count(*) FROM public.admin_role_assignments
            WHERE admin_id = '00000000-0000-4000-8000-0000000000c5'),
          0::bigint,
          '876 deactivation takes the role assignments, so a reactivation starts empty');

-- ---- a plain signed-in account cannot read the admin records (review R5) ----
-- A row has to exist for the isolation assertion to mean anything. Every
-- assignment above was removed by the lifecycle tests, so a policy widened to
-- USING (true) would still return 0 and the assertion would pass while covering
-- nothing (PR 739 review). Leave one in place first.
SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

-- Written directly rather than through owner_assign_admin_role: this file has
-- already assigned and revoked roles above, and a fixture that depends on that
-- history is the kind of test that passes for the wrong reason.
INSERT INTO public.admin_role_assignments(admin_id, role_key, assigned_by, reason)
VALUES ('00000000-0000-4000-8000-0000000000c1', 'governorate_admin',
        '00000000-0000-4000-8000-000000000001', 'isolation fixture')
ON CONFLICT DO NOTHING;

SELECT ok((SELECT count(*) FROM public.admin_role_assignments) >= 1,
          '876 a role assignment stands while the customer read-isolation check runs');

INSERT INTO auth.users(id, email) VALUES
  ('00000000-0000-4000-8000-0000000000c6', '876-customer@example.invalid');
UPDATE public.users SET role = 'customer', account_status = 'active'
 WHERE id = '00000000-0000-4000-8000-0000000000c6';

SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000c6');
SET LOCAL ROLE authenticated;

SELECT is((SELECT count(*) FROM public.admin_permission_denials), 0::bigint,
          '876 a plain signed-in account reads no denial records');
SELECT is((SELECT count(*) FROM public.admin_role_assignments), 0::bigint,
          '876 and no role assignments either');

RESET ROLE;
SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000c3');
SET LOCAL ROLE authenticated;

-- two rows, and both arms of the predicate: the denial against him (he is the
-- subject) and the earlier MEMBER_MODERATE denial against his subordinate, which
-- this file never lifted.
SELECT is((SELECT count(*) FROM public.admin_permission_denials), 2::bigint,
          '876 a supervisor reads the denial against himself and the one against his subordinate');

RESET ROLE;
SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;

SELECT ok((SELECT count(*) FROM public.admin_permission_denials) >= 1,
          '876 while the owner still reads them');

RESET ROLE;

-- ---- one source, two readers ----
SELECT is(public._default_admin_permissions_for('00000000-0000-4000-8000-0000000000c1'),
          public._level_default_permissions(
            public._admin_level_uid('00000000-0000-4000-8000-0000000000c1')),
          '876 the per-admin set is the level set, not a second copy');

-- ---- the denial reaches the predicates that authorize beside has_permission --
-- A denial that only has_permission honours is advisory. start_live_share
-- authorizes on public._has_explicit_grant alone, so a denied admin still minted
-- a live-share token (PR 739 review). These assertions pin the shared predicate
-- and the arm it feeds into every grant-path authorizer.
SELECT is(public._admin_denied('00000000-0000-4000-8000-0000000000c2', 'MEMBER_MODERATE'), true,
          '876 the denial predicate answers for a denied admin');

SELECT is(public._admin_denied('00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN'), false,
          '876 and answers false for a code he was not denied');

SELECT is(public._has_explicit_grant('00000000-0000-4000-8000-0000000000c2', 'MEMBER_WARN',
                                     '00000000-0000-4000-8000-0000000000e1'), true,
          '876 the grant predicate still allows a code that was granted and not denied');

-- The grant row is written directly, the way a hand grant would have left it, so
-- the only thing that can refuse the call is the denial.
INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
VALUES ('00000000-0000-4000-8000-0000000000c2', 'MEMBER_MODERATE', NULL,
        '00000000-0000-4000-8000-000000000001');

SELECT is(public._has_explicit_grant('00000000-0000-4000-8000-0000000000c2', 'MEMBER_MODERATE',
                                     '00000000-0000-4000-8000-0000000000e1'), false,
          '876 a denied code is refused by the grant predicate although the grant row exists');

-- The row-policy authorizer is the one path has_permission cannot cover: its
-- unresolved-row branch reads the grant table itself (PR 739 review).
SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000c2');

SELECT is(public.admin_has_row_permission('MEMBER_MODERATE'), false,
          '876 a denied code does not authorize an unresolved row, though the unscoped grant is there');
SELECT is(public.admin_has_row_permission('MEMBER_WARN'), true,
          '876 and the same call still allows the code he holds and was not denied');

-- The tree, not a comment: every function that can authorize off the grant table
-- asks the denial predicate. A function that calls has_permission on one branch
-- and reads the grant table on another is not covered by that call, which is how
-- admin_has_row_permission slipped past the first version of this assertion.
SELECT is(
  (SELECT coalesce(array_agg(p.proname::text ORDER BY p.proname), ARRAY[]::text[])
     FROM pg_proc p
     JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prokind = 'f'
      AND position('admin_permission_grants' in pg_get_functiondef(p.oid)) > 0
      AND position('_admin_denied' in pg_get_functiondef(p.oid)) = 0
      AND p.proname IN ('_has_explicit_grant', '_exec_requires_grant',
                        '_can_grant_verified_badge', '_can_review_applications',
                        'admin_has_row_permission', 'has_permission')),
  ARRAY[]::text[],
  '876 every grant-path authorizer consults the denial predicate, so none authorizes beside it');

SELECT * FROM finish();
ROLLBACK;
