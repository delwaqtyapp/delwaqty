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
-- denial check from has_permission and 7 fails. Drop the AFTER INSERT trigger
-- and 12 and 13 fail, because the hand grant no longer lifts the denial.
BEGIN;

SELECT plan(14);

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
  INSERT INTO public.regions(id, code, type, name_ar) VALUES
    (rg, '876-GOV', 'governorate', 'محافظة ٨٧٦'),
    (rv, '876-VIL', 'village', 'قرية ٨٧٦');
  INSERT INTO public.admin_region_assignments(admin_id, region_id, created_by, scope) VALUES
    (v, rv, o, 'self'), (g, rg, o, 'descendants');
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

-- ---- a later hand grant lifts the denial ----
INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by)
VALUES ('00000000-0000-4000-8000-0000000000c2', 'MEMBER_MODERATE',
        '00000000-0000-4000-8000-000000000001');

SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000c2');

SELECT ok(public.has_permission('MEMBER_MODERATE', NULL, NULL),
          '876 a hand grant gives the code back, his most recent act winning');
SELECT is((SELECT count(*) FROM public.admin_permission_denials
            WHERE admin_id = '00000000-0000-4000-8000-0000000000c2'
              AND permission = 'MEMBER_MODERATE'),
          0::bigint,
          '876 and the denial row is gone in the same transaction');

-- ---- one source, two readers ----
SELECT is(public._default_admin_permissions_for('00000000-0000-4000-8000-0000000000c1'),
          public._level_default_permissions(
            public._admin_level_uid('00000000-0000-4000-8000-0000000000c1')),
          '876 the per-admin set is the level set, not a second copy');

SELECT * FROM finish();
ROLLBACK;
