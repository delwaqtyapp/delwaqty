-- 1419_truncate_and_pos_guard_test.sql
--
-- Three questions, in the order the migration answers them:
--   1. does any table in public still let anon or authenticated TRUNCATE it;
--   2. is the record of what was taken complete, and closed to clients;
--   3. do the four POS money tables carry the guard, and does it key off current_user.
--
-- The catalog answers all three without a client session: the guard's behaviour under SET ROLE depends on
-- rows in those tables that this file does not own, so what is asserted here is that the guard exists on
-- each table and that its body refuses the two client roles - not a live UPDATE that would need fixtures.

SELECT plan(7);

SELECT is(
  (SELECT count(*)::int
     FROM pg_catalog.pg_class c
     JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
     CROSS JOIN (VALUES ('anon'), ('authenticated')) AS g(grantee)
    WHERE c.relkind IN ('r', 'p')
      AND n.nspname = 'public'
      AND pg_catalog.has_table_privilege(g.grantee, c.oid, 'TRUNCATE')),
  0,
  'no table in public grants TRUNCATE to anon or authenticated');

SELECT ok(to_regclass('public.acl_truncate_revocations') IS NOT NULL,
  'the record of revoked TRUNCATE grants exists');

SELECT is(
  (SELECT count(*)::int FROM public.acl_truncate_revocations r
    WHERE NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_class c
        JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = r.schema_name AND c.relname = r.table_name)),
  0,
  'every logged revocation names a table that exists');

SELECT ok(NOT pg_catalog.has_table_privilege('anon', 'public.acl_truncate_revocations', 'SELECT'),
  'anon cannot read the revocation log');

SELECT is(
  (SELECT count(*)::int
     FROM pg_catalog.pg_trigger tg
     JOIN pg_catalog.pg_class c ON c.oid = tg.tgrelid
     JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname IN ('pos_debt_ledger', 'pos_price_history', 'pos_insurance_sales', 'pos_insurance_companies')
      AND tg.tgname = 'zz_1419_client_write_guard'
      AND NOT tg.tgisinternal),
  4,
  'all four POS money tables carry the client write guard');

SELECT is(
  (SELECT count(*)::int
     FROM pg_catalog.pg_proc p
     JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'pos_money_row_client_guard'),
  1,
  'the guard function exists once');

SELECT ok(
  (SELECT pg_catalog.pg_get_functiondef('public.pos_money_row_client_guard()'::regprocedure) LIKE '%current_user NOT IN (%authenticated%, %anon%)%'),
  'the guard keys off current_user, so a DEFINER RPC and the backend are not refused');

SELECT * FROM finish();
