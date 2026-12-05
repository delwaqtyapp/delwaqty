-- 808: list_work_requests without a filter returns all requests (R4-07).
-- Fixtures rolled back. Counts are scoped to the fixture user ids: other
-- suites' rows must not affect the assertions.
BEGIN;
SELECT plan(6);

-- Fixtures: an owner caller (passes _can_review_applications) and three
-- applicants with one request each: two approved, one pending. (The live
-- case was 3 approved, 0 pending; the pending row proves the explicit
-- 'pending' filter still narrows.)
INSERT INTO auth.users(id, email) VALUES
  ('49500444-1111-4444-8444-111111111749', 'r4-749-owner@example.com'),
  ('49500444-2222-4444-8444-111111111749', 'r4-749-a@example.com'),
  ('49500444-3333-4444-8444-111111111749', 'r4-749-b@example.com'),
  ('49500444-4444-4444-8444-111111111749', 'r4-749-c@example.com');
-- The auth.users insert above already creates these rows (handle_new_user
-- trigger); upsert so the fixture never fails on duplicate email.
INSERT INTO public.users(id, email, role, account_status, verification_status)
VALUES
  ('49500444-1111-4444-8444-111111111749', 'r4-749-owner@example.com', 'owner', 'active', 'approved'),
  ('49500444-2222-4444-8444-111111111749', 'r4-749-a@example.com', 'customer', 'active', 'approved'),
  ('49500444-3333-4444-8444-111111111749', 'r4-749-b@example.com', 'customer', 'active', 'approved'),
  ('49500444-4444-4444-8444-111111111749', 'r4-749-c@example.com', 'customer', 'active', 'approved')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role,
  account_status = EXCLUDED.account_status,
  verification_status = EXCLUDED.verification_status;
INSERT INTO public.work_requests(id, user_id, account_type, service, display_name, status)
VALUES
  ('49500444-aaaa-4444-8444-111111111749', '49500444-2222-4444-8444-111111111749', 'merchant', 'grocery', 'Shop A', 'approved'),
  ('49500444-bbbb-4444-8444-111111111749', '49500444-3333-4444-8444-111111111749', 'driver', 'motorcycle', 'Captain B', 'approved'),
  ('49500444-cccc-4444-8444-111111111749', '49500444-4444-4444-8444-111111111749', 'provider', 'plumbing', 'Provider C', 'pending');

SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub',
                  '49500444-1111-4444-8444-111111111749', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"49500444-1111-4444-8444-111111111749","role":"authenticated"}',
  true);

-- 1: no argument now returns all three (before 808 it returned only the
-- one pending row).
SELECT is(
  (SELECT count(*) FROM public.list_work_requests()
    WHERE user_id IN ('49500444-2222-4444-8444-111111111749',
                      '49500444-3333-4444-8444-111111111749',
                      '49500444-4444-4444-8444-111111111749')),
  3::bigint,
  '808: list_work_requests with no argument returns all requests');

-- 2-4: explicit filters still narrow.
SELECT is(
  (SELECT count(*) FROM public.list_work_requests(p_status => 'pending')
    WHERE user_id IN ('49500444-2222-4444-8444-111111111749',
                      '49500444-3333-4444-8444-111111111749',
                      '49500444-4444-4444-8444-111111111749')),
  1::bigint,
  '749: explicit pending still returns only pending');
SELECT is(
  (SELECT count(*) FROM public.list_work_requests(p_status => 'approved')
    WHERE user_id IN ('49500444-2222-4444-8444-111111111749',
                      '49500444-3333-4444-8444-111111111749',
                      '49500444-4444-4444-8444-111111111749')),
  2::bigint,
  '749: explicit approved still returns only approved');
SELECT is(
  (SELECT count(*) FROM public.list_work_requests(p_status => 'all')
    WHERE user_id IN ('49500444-2222-4444-8444-111111111749',
                      '49500444-3333-4444-8444-111111111749',
                      '49500444-4444-4444-8444-111111111749')),
  3::bigint,
  '749: explicit all still returns all');

SELECT set_config('role', 'postgres', true);

-- 5-6: the definition carries the fix and keeps its review gate.
SELECT ok(
  position('DEFAULT ''all''' in
    pg_get_functiondef('public.list_work_requests(text)'::regprocedure)) > 0,
  '808: list_work_requests carries the all default');
SELECT ok(
  position('_can_review_applications' in
    pg_get_functiondef('public.list_work_requests(text)'::regprocedure)) > 0,
  '808: list_work_requests keeps its review gate');

SELECT * FROM finish();
ROLLBACK;
