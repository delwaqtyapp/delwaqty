-- 721: the drivers filter matches the driver row, not only the account
-- role (R4-05). Fixtures rolled back. Counts are scoped to the fixture
-- ids: other suites' rows must not affect the assertions.
BEGIN;
SELECT plan(8);

-- Fixtures: an owner caller; u1 is a driver by role AND row; u2 has the
-- legacy role 'delivery' with a driver row; u3 is a customer by role with
-- a driver row; u4 is a driver by role with no driver row; u5 is a plain
-- customer. (The live case was 5 driver rows, 3 shown; here the mix covers
-- every combination.)
INSERT INTO auth.users(id, email) VALUES
  ('48100444-1111-4444-8444-111111111721', 'r4-721-owner@example.com'),
  ('48100444-2222-4444-8444-111111111721', 'r4-721-u1@example.com'),
  ('48100444-3333-4444-8444-111111111721', 'r4-721-u2@example.com'),
  ('48100444-4444-4444-8444-111111111721', 'r4-721-u3@example.com'),
  ('48100444-5555-4444-8444-111111111721', 'r4-721-u4@example.com'),
  ('48100444-6666-4444-8444-111111111721', 'r4-721-u5@example.com');
INSERT INTO public.users(id, email, role, account_status, verification_status)
VALUES
  ('48100444-1111-4444-8444-111111111721', 'r4-721-owner@example.com', 'owner', 'active', 'approved'),
  ('48100444-2222-4444-8444-111111111721', 'r4-721-u1@example.com', 'driver', 'active', 'approved'),
  ('48100444-3333-4444-8444-111111111721', 'r4-721-u2@example.com', 'delivery', 'active', 'approved'),
  ('48100444-4444-4444-8444-111111111721', 'r4-721-u3@example.com', 'customer', 'active', 'approved'),
  ('48100444-5555-4444-8444-111111111721', 'r4-721-u4@example.com', 'driver', 'active', 'approved'),
  ('48100444-6666-4444-8444-111111111721', 'r4-721-u5@example.com', 'customer', 'active', 'approved');
INSERT INTO public.drivers(user_id, full_name)
VALUES
  ('48100444-2222-4444-8444-111111111721', 'Driver One'),
  ('48100444-3333-4444-8444-111111111721', 'Driver Legacy'),
  ('48100444-4444-4444-8444-111111111721', 'Driver Customer');

SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub',
                  '48100444-1111-4444-8444-111111111721', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"48100444-1111-4444-8444-111111111721","role":"authenticated"}',
  true);

-- 1-5: the driver filter returns all four drivers (before 721 it returned
-- only the two with role 'driver').
SELECT is(
  (SELECT count(*) FROM public.member_ops_list(p_role => 'driver')
    WHERE id IN ('48100444-2222-4444-8444-111111111721',
                 '48100444-3333-4444-8444-111111111721',
                 '48100444-4444-4444-8444-111111111721',
                 '48100444-5555-4444-8444-111111111721',
                 '48100444-6666-4444-8444-111111111721')),
  4::bigint,
  '721: driver filter returns all four drivers');
SELECT ok(
  EXISTS (SELECT 1 FROM public.member_ops_list(p_role => 'driver')
           WHERE id = '48100444-3333-4444-8444-111111111721'),
  '721: driver filter finds the legacy-role driver');
SELECT ok(
  EXISTS (SELECT 1 FROM public.member_ops_list(p_role => 'driver')
           WHERE id = '48100444-4444-4444-8444-111111111721'),
  '721: driver filter finds the customer-role driver');
SELECT ok(
  EXISTS (SELECT 1 FROM public.member_ops_list(p_role => 'driver')
           WHERE id = '48100444-5555-4444-8444-111111111721'),
  '721: driver filter still finds a driver with no driver row');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM public.member_ops_list(p_role => 'driver')
               WHERE id = '48100444-6666-4444-8444-111111111721'),
  '721: driver filter still excludes a plain customer');

-- 6-7: unfiltered and customer filters are unchanged (scoped to fixtures).
SELECT is(
  (SELECT count(*) FROM public.member_ops_list()
    WHERE id IN ('48100444-2222-4444-8444-111111111721',
                 '48100444-3333-4444-8444-111111111721',
                 '48100444-4444-4444-8444-111111111721',
                 '48100444-5555-4444-8444-111111111721',
                 '48100444-6666-4444-8444-111111111721')),
  5::bigint,
  '721: unfiltered list still returns all five members');
SELECT is(
  (SELECT count(*) FROM public.member_ops_list(p_role => 'customer')
    WHERE id IN ('48100444-2222-4444-8444-111111111721',
                 '48100444-3333-4444-8444-111111111721',
                 '48100444-4444-4444-8444-111111111721',
                 '48100444-5555-4444-8444-111111111721',
                 '48100444-6666-4444-8444-111111111721')),
  2::bigint,
  '721: customer filter still returns the two customers');

SELECT set_config('role', 'postgres', true);

-- 8: the definition carries the fix.
SELECT ok(
  position('/* 721 */' in
    pg_get_functiondef('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)'::regprocedure)) > 0,
  '721: member_ops_list carries the driver-row clause');

SELECT * FROM finish();
ROLLBACK;
