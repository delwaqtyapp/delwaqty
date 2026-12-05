-- 841: finalize_driver_earnings lets in the owner and the NULL-uid system path,
-- and nobody else. The old second arm, has_permission('SETTLE'), could never be
-- true (SETTLE is not in _valid_permission()), so this pins the real gate and
-- shows that no admin grant, SETTLE included, opens it.
--
-- Built as the schema allows: the admin is an active admin_management row with
-- a region assignment, so has_permission() would reach the grant check if the
-- code were valid. The refusal is asserted by its reason, FORBIDDEN.
BEGIN;

CREATE TEMP TABLE t841 (own uuid, adm uuid, reg uuid) ON COMMIT DROP;
INSERT INTO t841 VALUES (gen_random_uuid(), gen_random_uuid(), gen_random_uuid());

INSERT INTO auth.users(id, email)
  SELECT own, 'z841.owner@example.invalid' FROM t841
  UNION ALL SELECT adm, 'z841.admin@example.invalid' FROM t841;

-- handle_new_user creates both rows as 'customer', so the role is an UPDATE
UPDATE public.users SET role = 'owner' WHERE id = (SELECT own FROM t841);
UPDATE public.users SET role = 'admin' WHERE id = (SELECT adm FROM t841);

INSERT INTO public.regions(id, code, type, name_ar, name_en)
  SELECT reg, 'T841', 'governorate', 'اختبار ٨٤١', 'T841' FROM t841;
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
  SELECT adm, own, true, own FROM t841;
INSERT INTO public.admin_region_assignments(admin_id, region_id, created_by)
  SELECT adm, reg, own FROM t841;
-- the explicit SETTLE grant a delegating owner might have tried to give
INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
  SELECT adm, 'SETTLE', NULL, own FROM t841;

SELECT set_config('z841.own', own::text, true),
       set_config('z841.adm', adm::text, true)
  FROM t841;

-- the fixture is real: this admin is active, so the refusal below is the gate
DO $$
BEGIN
  ASSERT public._is_active_admin_uid(current_setting('z841.adm')::uuid),
         '841 fixture: the admin must be an active admin before any refusal is asserted';
  ASSERT NOT public._valid_permission('SETTLE'),
         '841 fixture: SETTLE is expected to be outside the vocabulary';
END $$;

-- 1: an active admin holding an explicit SETTLE grant is refused
SELECT set_config('request.jwt.claims',
  json_build_object('sub', current_setting('z841.adm'), 'role', 'authenticated')::text, true);
SELECT set_config('request.jwt.claim.sub', current_setting('z841.adm'), true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r jsonb;
BEGIN
  r := public.finalize_driver_earnings();
  ASSERT r ->> 'reason' = 'FORBIDDEN',
         '841 1: an admin with a SETTLE grant must be FORBIDDEN, got ' || r::text;
END $$;
RESET ROLE;

-- 2: the owner is not refused
SELECT set_config('request.jwt.claims',
  json_build_object('sub', current_setting('z841.own'), 'role', 'authenticated')::text, true);
SELECT set_config('request.jwt.claim.sub', current_setting('z841.own'), true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r jsonb;
BEGIN
  r := public.finalize_driver_earnings();
  ASSERT coalesce(r ->> 'reason', '') <> 'FORBIDDEN',
         '841 2: the owner must not be refused, got ' || r::text;
END $$;
RESET ROLE;

-- 3: the NULL-uid system path (pg_cron / service_role) is not refused
SELECT set_config('request.jwt.claims', '', true);
SELECT set_config('request.jwt.claim.sub', '', true);
DO $$
DECLARE r jsonb;
BEGIN
  ASSERT auth.uid() IS NULL, '841 3: expected a NULL uid';
  r := public.finalize_driver_earnings();
  ASSERT coalesce(r ->> 'reason', '') <> 'FORBIDDEN',
         '841 3: the system path must not be refused, got ' || r::text;
  RAISE NOTICE '841 finalize_driver_earnings gate: all assertions passed';
END $$;

ROLLBACK;
