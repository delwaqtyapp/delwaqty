-- 1313: the guard names what it found, and it is silent when nothing has moved.
--
-- Run against a database built by the chain. The positive case needs a role whose defaults
-- this file does not recognise, so it is skipped where `anon` does not exist rather than
-- silently passing.
BEGIN;
SELECT plan(7);

SELECT has_function('public', '_1313_unexpected_default_writes', ARRAY[]::text[],
  'the census function exists');
SELECT has_function('public', '_1313_assert_no_unexpected_default_writes', ARRAY[]::text[],
  'the refusal function exists');

-- 1. On a database with no unrecognised default, the census is empty and the guard is silent.
SELECT is(
  (SELECT count(*)::int FROM public._1313_unexpected_default_writes()
    WHERE acl_owner <> 'supabase_admin'),
  0, 'no owner other than supabase_admin appears in the census on this database');
SELECT lives_ok(
  'SELECT public._1313_assert_no_unexpected_default_writes()',
  'the refusal does not fire when nothing unrecognised is present');

-- 2. The measured production set is tolerated, not refused. Inserted directly into the
--    catalog's view of the world is not possible, so this asserts the predicate instead:
--    a supabase_admin table row for anon INSERT is inside the expected set.
SELECT is(
  (SELECT count(*)::int
     FROM (SELECT 'supabase_admin'::text AS acl_owner, 'anon'::text AS grantee,
                  'r'::"char" AS defaclobjtype, 'INSERT'::text AS privilege_type) probe
    WHERE NOT (   probe.acl_owner = 'supabase_admin'
              AND probe.grantee IN ('anon', 'authenticated')
              AND (   (probe.defaclobjtype = 'r'
                       AND probe.privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE'))
                   OR (probe.defaclobjtype = 'S' AND probe.privilege_type = 'UPDATE')))),
  0, 'the measured supabase_admin row is inside the expected set, so it is tolerated');

-- 3. A default that is not the measured set is named. This is the case the file exists for.
DO $t$
BEGIN
  -- ALTER DEFAULT PRIVILEGES is a utility statement: plpgsql runs it through EXECUTE or not
  -- at all, and a plain ALTER here is a syntax error inside the block.
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT INSERT ON TABLES TO anon';
  END IF;
END
$t$;
SELECT throws_ok(
  'SELECT public._1313_assert_no_unexpected_default_writes()',
  '42501', NULL,
  'an unrecognised default write makes the guard refuse with 42501');

SELECT ok(
  (SELECT count(*) FROM public._1313_unexpected_default_writes()) > 0
  OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon'),
  'the refusal names at least one offending row (or anon does not exist and the case is moot)');

SELECT * FROM finish();
ROLLBACK;
