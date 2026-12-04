-- 719: the default template no longer promises owner-only codes (R4-06).
-- Fixtures rolled back.
BEGIN;
SELECT plan(10);

-- Fixtures: an owner and one active admin with a region assignment, so the
-- default matrix is reachable for the admin (has_permission denies an
-- admin with no region assignment outright).
INSERT INTO auth.users(id, email) VALUES
  ('48200444-1111-4444-8444-111111111719', 'r4-719-owner@example.com'),
  ('48200444-2222-4444-8444-111111111719', 'r4-719-admin@example.com');
INSERT INTO public.users(id, email, role, account_status, verification_status)
VALUES
  ('48200444-1111-4444-8444-111111111719', 'r4-719-owner@example.com', 'owner', 'active', 'approved'),
  ('48200444-2222-4444-8444-111111111719', 'r4-719-admin@example.com', 'admin', 'active', 'approved');
INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
VALUES ('48200444-3333-4444-8444-111111111719', 'T719-1', 'city', 'اختبار ٦٨٢', 'Test 719', NULL);
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
VALUES ('48200444-2222-4444-8444-111111111719', '48200444-1111-4444-8444-111111111719', true);
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
VALUES ('48200444-2222-4444-8444-111111111719', '48200444-3333-4444-8444-111111111719', 'descendants', '48200444-1111-4444-8444-111111111719');

SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub',
                  '48200444-2222-4444-8444-111111111719', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"48200444-2222-4444-8444-111111111719","role":"authenticated"}',
  true);

-- 1: the template no longer lists any of the five owner-only codes.
SELECT ok(
  NOT ('ADMIN_ASSIGN' = ANY (public._default_admin_permissions()))
  AND NOT ('ADMIN_ROLE_ASSIGN' = ANY (public._default_admin_permissions()))
  AND NOT ('ADMIN_REGION_ASSIGN' = ANY (public._default_admin_permissions()))
  AND NOT ('ADMIN_SUPERVISOR_ASSIGN' = ANY (public._default_admin_permissions()))
  AND NOT ('ADMIN_SUSPEND' = ANY (public._default_admin_permissions())),
  '719: the default template lists no owner-only code');

-- 2-6: a non-owner admin no longer passes the five codes by default (each
-- was true before 719 through the default matrix).
SELECT ok(
  NOT public.has_permission('ADMIN_ASSIGN', NULL),
  '719: ADMIN_ASSIGN is no longer a default');
SELECT ok(
  NOT public.has_permission('ADMIN_ROLE_ASSIGN', NULL),
  '719: ADMIN_ROLE_ASSIGN is no longer a default');
SELECT ok(
  NOT public.has_permission('ADMIN_REGION_ASSIGN', NULL),
  '719: ADMIN_REGION_ASSIGN is no longer a default');
SELECT ok(
  NOT public.has_permission('ADMIN_SUPERVISOR_ASSIGN', NULL),
  '719: ADMIN_SUPERVISOR_ASSIGN is no longer a default');
SELECT ok(
  NOT public.has_permission('ADMIN_SUSPEND', NULL),
  '719: ADMIN_SUSPEND is no longer a default');

-- 7: a real default still works for the same admin.
SELECT ok(
  public.has_permission('MEMBER_VIEW', NULL),
  '719: MEMBER_VIEW is still a default');

-- 8: the permission matrix exposes the trimmed defaults.
SELECT ok(
  NOT ('ADMIN_ASSIGN' = ANY (SELECT jsonb_array_elements_text(
    public.get_permission_matrix() -> 'defaults'))),
  '719: the permission matrix defaults exclude ADMIN_ASSIGN');

SELECT set_config('request.jwt.claim.sub',
                  '48200444-1111-4444-8444-111111111719', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"48200444-1111-4444-8444-111111111719","role":"authenticated"}',
  true);

-- 9: the owner is unaffected.
SELECT ok(
  public.has_permission('ADMIN_ASSIGN', NULL),
  '719: the owner still holds ADMIN_ASSIGN');

SELECT set_config('role', 'postgres', true);

-- 10: the definition carries the fix.
SELECT ok(
  position('ADMIN_ASSIGN' in
    pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) = 0,
  '719: _default_admin_permissions carries no owner-only code');

SELECT * FROM finish();
ROLLBACK;
