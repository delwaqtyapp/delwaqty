-- 1421_public_truncate_sweep_test.sql
--
-- The sweep and both halves of the rollback, driven directly. The sweep runs once at apply time, against
-- whatever the schema holds then, and no table in this tree carries a PUBLIC-derived TRUNCATE - so the
-- branch that records one is never taken by the apply itself. A test that only created such a table
-- afterwards would certify the text rather than the code, so 1421 exposes the sweep as a function and
-- this file calls it.
--
-- The second case is the one that matters most: a database where 1419 already took the grant and wrote
-- no row. A re-sweep must find nothing there and invent nothing, or the log becomes a record of what the
-- file hoped it had done.

SELECT plan(11);

SELECT is(
  (SELECT count(*)::int
     FROM (VALUES ('public._acl_truncate_revoke(text,text,text,text)'),
                  ('public._acl_truncate_restore(text,text,text)'),
                  ('public._acl_truncate_sweep(text)')) v(f)
    WHERE to_regprocedure(v.f) IS NOT NULL),
  3,
  '1421 creates the revoke, restore and sweep helpers');

SELECT is(
  (SELECT count(*)::int
     FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'acl_truncate_revocations'
      AND column_name = 'swept_by'
      AND is_nullable = 'NO'),
  1,
  'the log records which sweep wrote each row, and every row names one');

-- ─── case one: a table carrying a PUBLIC-derived TRUNCATE ────────────────────────────────────
-- Dropped first, so a run that died before its cleanup does not fail the next run on
-- "relation already exists".
DROP TABLE IF EXISTS public.zz_1421_pub_probe;
CREATE TABLE public.zz_1421_pub_probe (id integer PRIMARY KEY);
ALTER TABLE public.zz_1421_pub_probe ENABLE ROW LEVEL SECURITY;
GRANT TRUNCATE ON public.zz_1421_pub_probe TO PUBLIC;

SELECT ok(pg_catalog.has_table_privilege('anon', 'public.zz_1421_pub_probe', 'TRUNCATE'),
  'the probe starts with a PUBLIC-derived TRUNCATE - the case 1419 could not record');

SELECT cmp_ok(public._acl_truncate_sweep('1421'), '>=', 1,
  'the sweep reports the grant it took');

SELECT is(
  (SELECT count(*)::int
     FROM public.acl_truncate_revocations
    WHERE table_name = 'zz_1421_pub_probe'
      AND grantee = 'PUBLIC'
      AND swept_by = '1421'),
  1,
  'the PUBLIC revoke is logged under PUBLIC, naming the sweep that took it');

SELECT ok(NOT EXISTS (
         SELECT 1
           FROM pg_catalog.aclexplode(
                  (SELECT relacl FROM pg_catalog.pg_class
                    WHERE oid = 'public.zz_1421_pub_probe'::regclass)) a
          WHERE a.grantee = 0 AND a.privilege_type = 'TRUNCATE'),
  'the PUBLIC grant left the catalogue, which is what the log row is allowed to claim');

SELECT lives_ok(
  $$SELECT public._acl_truncate_restore('public', 'zz_1421_pub_probe', 'PUBLIC')$$,
  'the rollback restores a row whose grantee is PUBLIC');

SELECT ok(EXISTS (
         SELECT 1
           FROM pg_catalog.aclexplode(
                  (SELECT relacl FROM pg_catalog.pg_class
                    WHERE oid = 'public.zz_1421_pub_probe'::regclass)) a
          WHERE a.grantee = 0 AND a.privilege_type = 'TRUNCATE'),
  'the grant comes back as PUBLIC, which is where it came from - a GRANT to a role named PUBLIC would not');

-- ─── case two: a database where 1419 already took the grant, unlogged ───────────────────────
REVOKE ALL ON public.zz_1421_pub_probe FROM PUBLIC;

SELECT is(
  (SELECT count(*)::int FROM public.acl_truncate_revocations WHERE table_name = 'zz_1421_pub_probe'),
  1,
  'a grant removed outside the sweep adds no row: the log records what the code did, not what it found');

DELETE FROM public.acl_truncate_revocations WHERE table_name = 'zz_1421_pub_probe';

DO $sweep$
BEGIN
  PERFORM public._acl_truncate_sweep('1421');
END
$sweep$;

SELECT is(
  (SELECT count(*)::int FROM public.acl_truncate_revocations WHERE table_name = 'zz_1421_pub_probe'),
  0,
  'a re-sweep over a table with nothing left to take invents no row for it');

SELECT is(
  (SELECT count(*)::int
     FROM (VALUES ('public._acl_truncate_revoke(text,text,text,text)'),
                  ('public._acl_truncate_restore(text,text,text)'),
                  ('public._acl_truncate_sweep(text)')) v(f)
    WHERE pg_catalog.has_function_privilege('authenticated', v.f, 'EXECUTE')),
  0,
  'no client can execute the helpers: they run DDL, and a client that could call them could re-grant TRUNCATE anywhere');

DROP TABLE IF EXISTS public.zz_1421_pub_probe;
DELETE FROM public.acl_truncate_revocations WHERE table_name = 'zz_1421_pub_probe';

SELECT * FROM finish();
