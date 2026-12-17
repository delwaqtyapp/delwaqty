-- Test for 1040: 875's test, verbatim.
--
-- MEASURED IN CI, not here: this environment has the psql client and no server
-- binary, so the suite cannot run locally. The pgTAP job ran this file at
-- d147aa1d59dadcd60460ba5c631b493fd7fe1bb5 (job 146683567581, run 47834741610):
-- `psql <- supabase/tests/1040_admin_default_permissions_by_level_test.sql` among
-- 304 files, no failing assertion, and no `_level_default_permissions is absent`
-- notice in the log. If it fails under a later head, the remedy is to leave the
-- test out rather than to adjust it: a test for a file that exists only to fill a
-- hole is a test of the hole, not of the feature. Provenance:
-- supabase/tests/875_admin_default_permissions_by_level_test.sql at origin/master.
--
-- The one 1040-specific addition is at the end: three assertions on the restored
-- 876 wrapper, and they test the branch where 876 IS present. 1040's body is 875's
-- verbatim, and 875's version of _default_admin_permissions_for held its own copy of
-- the level table, so applying 1040 after 876 replaced 876's wrapper and gave an
-- owner the country set again. The three assertions measure the owner's empty set, a
-- village admin's set through the same function, and that the function delegates.
-- The other branch - 876 absent, where the migration raises a notice and leaves
-- 875's body in place - is not tested here and is not reachable in this repo's
-- chain.

-- Run after migration 875. Every fixture and resulting row is rolled back.
-- The default permission set follows the admin's level, so a village admin is
-- what the owner described: orders in his village, nothing above it.
--
-- Mutation, in words: point has_permission back at the flat
-- _default_admin_permissions() and assertions 2 to 5 fail, because the village
-- admin holds the appointing and member-management codes again. Give the
-- village level the center array and 1 and 5 fail. Drop ADMIN_ASSIGN from the
-- center level and 7 fails, because a center admin appoints village admins. Put
-- MEMBER_VIEW_CHAT_HISTORY or OFFER_CREATE back into the governorate array and
-- 12 or 13 fails. Put ADMIN_ASSIGN back into the center or governorate array
-- and 7 or 9 fails.
BEGIN;

SELECT plan(24);

CREATE FUNCTION pg_temp.as_uid(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

DO $fx$
DECLARE
  o  uuid := '00000000-0000-4000-8000-000000000001';
  v  uuid := '00000000-0000-4000-8000-0000000000b1'; -- village admin
  c  uuid := '00000000-0000-4000-8000-0000000000b2'; -- center admin
  g  uuid := '00000000-0000-4000-8000-0000000000b3'; -- governorate admin
  rg uuid := '00000000-0000-4000-8000-0000000000e1'; -- governorate region
  rc uuid := '00000000-0000-4000-8000-0000000000e2'; -- markaz region
  rv uuid := '00000000-0000-4000-8000-0000000000e3'; -- village region
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (o, '875-owner@example.invalid'),
    (v, '875-village@example.invalid'),
    (c, '875-center@example.invalid'),
    (g, '875-governorate@example.invalid');
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin', account_status = 'active' WHERE id IN (v, c, g);
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
    VALUES (v, g, true, o), (c, g, true, o), (g, o, true, o);
  INSERT INTO public.regions(id, code, type, name_ar) VALUES
    (rg, '875-GOV', 'governorate', 'محافظة ٨٧٥'),
    (rc, '875-MKZ', 'markaz', 'مركز ٨٧٥'),
    (rv, '875-VIL', 'village', 'قرية ٨٧٥');
  INSERT INTO public.admin_region_assignments(admin_id, region_id, created_by, scope) VALUES
    (v, rv, o, 'self'), (c, rc, o, 'self'), (g, rg, o, 'descendants');
END $fx$;

-- ---- the village admin: orders in his village, and nothing above it ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000b1');

SELECT ok(public.has_permission('ORDER_VIEW', NULL, NULL),
          '875 village: keeps ORDER_VIEW');
SELECT ok(NOT public.has_permission('ADMIN_ASSIGN', NULL, NULL),
          '875 village: cannot appoint');
SELECT ok(NOT public.has_permission('MEMBER_SUSPEND', NULL, NULL),
          '875 village: cannot suspend a member');
SELECT ok(NOT public.has_permission('MEMBER_VIEW_CHAT_HISTORY', NULL, NULL),
          '875 village: cannot read a member''s chat history');
SELECT ok(NOT public.has_permission('MEMBER_VIEW_LOCATION', NULL, NULL),
          '875 village: cannot read a member''s location');

-- ---- the center admin: the center set, and appoints village admins ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000b2');

SELECT ok(public.has_permission('MEMBER_VIEW', NULL, NULL),
          '875 center: can view members');
SELECT ok(NOT public.has_permission('ADMIN_ASSIGN', NULL, NULL),
          '875 center: no appointing code, because creating an admin is owner-only');
SELECT ok(NOT public.has_permission('ADMIN_ROLE_ASSIGN', NULL, NULL),
          '875 center: cannot assign roles');

-- ---- the governorate admin: all operations inside his governorate ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000b3');

SELECT ok(NOT public.has_permission('ADMIN_ASSIGN', NULL, NULL),
          '875 governorate: no appointing code, because every appointing RPC is owner-only');
SELECT ok(public.has_permission('OFFER_REVIEW', NULL, NULL),
          '875 governorate: reviews the offers a merchant submits');
SELECT ok(NOT public.has_permission('MEMBER_VIEW_LOCATION', NULL, NULL),
          '875 governorate: cannot read a member''s live location');
SELECT ok(NOT public.has_permission('MEMBER_VIEW_CHAT_HISTORY', NULL, NULL),
          '875 governorate: cannot read a member''s private conversations');
SELECT ok(NOT public.has_permission('OFFER_CREATE', NULL, NULL),
          '875 governorate: cannot create a discount the platform pays for');
SELECT ok(NOT public.has_permission('ADMIN_SUSPEND', NULL, NULL),
          '875 governorate: cannot suspend an admin');
SELECT ok(NOT public.has_permission('MEMBER_SUSPEND', NULL, NULL),
          '875 governorate: cannot suspend a member');

-- No level holds an appointing code. 885 re-gated the five appointing wrappers
-- (region-assign and role-assign) on the action's own code plus the hierarchy,
-- so a codeless admin is now refused with APPOINT_NO_PERMISSION instead of
-- "forbidden: owner only" - the refusal stands, only its code moved, and this
-- review is the one the pin below was written to force. Creation stays
-- owner-only: 885's first draft gated it on ADMIN_CREATE, and this test's
-- refusal to move is what narrowed it back.
SELECT throws_ok(
  $q$SELECT public.admin_assign_region_by_id('nobody@example.invalid',
        '00000000-0000-4000-8000-0000000000e2'::uuid, 'self')$q$,
  '42501', 'APPOINT_NO_PERMISSION',
  '875 governorate: a Giza admin does not hold the region-assign code, so the 885 gate refuses the call');
SELECT throws_ok(
  $q$SELECT public.create_admin_account('00000000-0000-4000-8000-0000000000b1'::uuid,
        NULL, NULL, 'self')$q$,
  '42501', 'forbidden: owner only',
  '875 governorate: creating an admin stays owner-only');

-- ---- nobody gains: every level's set is inside the flat 22 ----
SELECT ok(NOT EXISTS (
         SELECT 1 FROM unnest(ARRAY[
           '00000000-0000-4000-8000-0000000000b1',
           '00000000-0000-4000-8000-0000000000b2',
           '00000000-0000-4000-8000-0000000000b3']::uuid[]) u(uid),
           unnest(public._default_admin_permissions_for(u.uid)) code
          WHERE code <> ALL (public._default_admin_permissions())),
       '875 every level default is a code that was already in the flat 22');

-- ---- the panel tells the truth about this admin ----
SELECT ok(NOT ((public.get_admin_permissions('00000000-0000-4000-8000-0000000000b1')
                -> 'effective') ? 'ADMIN_ASSIGN'),
          '875 village: get_admin_permissions reports no appointing code');
SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000b1');

SELECT is(public.get_permission_matrix() -> 'defaults',
          '["ORDER_VIEW"]'::jsonb,
          '875 village: the matrix shows him the defaults he actually has');

-- ---- the owner is untouched ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT ok((public.get_admin_permissions('00000000-0000-4000-8000-000000000001')
           -> 'effective') ? 'PLATFORM_REVENUE',
          '875 owner: still holds every code');

-- ---- 1040: the restored 876 wrapper, measured rather than assumed ----
SELECT is(public._default_admin_permissions_for('00000000-0000-4000-8000-000000000001'::uuid),
          '{}'::text[],
          '1040 owner: no default set, because his authority comes from _is_owner_uid');
SELECT is(public._default_admin_permissions_for('00000000-0000-4000-8000-0000000000b1'::uuid),
          ARRAY['ORDER_VIEW']::text[],
          '1040 village: still gets the village set through the restored wrapper');
SELECT ok(position('_level_default_permissions'
                   in pg_get_functiondef('public._default_admin_permissions_for(uuid)'::regprocedure)) > 0,
          '1040: the per-admin function delegates to _level_default_permissions, so 876 was not reverted');

SELECT * FROM finish();
ROLLBACK;
