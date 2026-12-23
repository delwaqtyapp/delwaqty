-- 1420_merchants_closed_and_revokes_test.sql
--
-- The behaviour that matters is a client session's, so the test becomes one: SET ROLE authenticated, then
-- try the read that used to work and the reads that must keep working. Catalog assertions carry the rest,
-- because a grant can be restored by a later file and the catalog is what a future reader will check.

SELECT plan(10);

SELECT ok(NOT pg_catalog.has_table_privilege('authenticated', 'public.merchants', 'SELECT'),
  'authenticated holds no SELECT on public.merchants');
SELECT ok(NOT pg_catalog.has_table_privilege('anon', 'public.merchants', 'SELECT'),
  'anon holds no SELECT on public.merchants');
SELECT ok(NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_policies
     WHERE schemaname = 'public' AND tablename = 'merchants'
       AND policyname = 'Merchants readable by signed-in users'),
  'the permissive SELECT policy that leaked the table is gone');
SELECT is(
  (SELECT count(*)::int FROM pg_catalog.pg_policies
    WHERE schemaname = 'public' AND tablename = 'merchants'
      AND policyname IN ('merchants_no_pharmacy_to_anon', 'merchants_no_pharmacy_to_customers')),
  2,
  'both restrictive pharmacy policies are still there');

SELECT ok(NOT pg_catalog.has_function_privilege('authenticated', 'public._order_chat_counterpart(uuid)', 'EXECUTE'),
  'authenticated cannot execute _order_chat_counterpart');
SELECT ok(NOT pg_catalog.has_function_privilege('authenticated', 'public._member_region_id(uuid)', 'EXECUTE'),
  'authenticated cannot execute _member_region_id');
SELECT ok(NOT pg_catalog.has_table_privilege('authenticated', 'public.financial_permissions', 'INSERT')
       AND NOT pg_catalog.has_table_privilege('authenticated', 'public.financial_permissions', 'UPDATE')
       AND NOT pg_catalog.has_table_privilege('authenticated', 'public.financial_permissions', 'DELETE'),
  'authenticated holds no INSERT, UPDATE or DELETE on financial_permissions');

-- ─── as a client ───────────────────────────────────────────────────────────────────────────
SET ROLE authenticated;

SELECT throws_ok('SELECT 1 FROM public.merchants LIMIT 1', '42501', NULL,
  'a signed-in client cannot select from public.merchants');

SELECT lives_ok('SELECT 1 FROM public.merchants_public LIMIT 1',
  'the client can still read merchants_public');

SELECT lives_ok('SELECT 1 FROM public.nearby_merchants(30.0444, 31.2357, 1)',
  'the anon storefront path still returns rows through nearby_merchants');

RESET ROLE;

SELECT * FROM finish();
