-- 880_acl_tightening_rollback_test.sql
--
-- The rollback must restore the state it found, not the state we assumed it
-- found. This test builds the case the old rollback got wrong: a database where
-- _storage_doc_admin_scope had NO PUBLIC grant and a direct grant to
-- authenticated instead. The old file granted PUBLIC and then asserted anon had
-- it, so on this database it made the function more open and reported success.
--
-- It runs the real rollback file with psql's \i rather than a copy of its logic,
-- because a test of a copy proves the copy. Everything happens inside the test
-- transaction, which is rolled back at the end.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap;
SELECT plan(5);

-- The captured pre-state this migration wrote on a normal database, kept aside.
CREATE TEMP TABLE saved_prestate ON COMMIT DROP AS
  SELECT * FROM public._acl_tightening_880_prestate;

-- Replace it with this test's deliberately different pre-state: no PUBLIC on
-- _storage_doc_admin_scope, a direct grant to authenticated.
DELETE FROM public._acl_tightening_880_prestate;
INSERT INTO public._acl_tightening_880_prestate(function_name, grantee, privilege_type)
SELECT p.oid::regprocedure::text, r.oid::text, 'EXECUTE'
  FROM pg_proc p
  JOIN pg_roles r ON r.rolname = 'authenticated'
 WHERE p.oid IN (
         'public._storage_doc_admin_scope(uuid,text)'::regprocedure,
         'public.is_admin(uuid)'::regprocedure,
         'public.is_supervisor_of(uuid,uuid)'::regprocedure,
         'public._is_global_admin_uid(uuid)'::regprocedure);

SELECT is((SELECT count(*)::int FROM public._acl_tightening_880_prestate), 4,
  '880 rollback: the test pre-state has four captured grants');

-- Put the live ACL into a state the rollback must change: PUBLIC holds EXECUTE
-- on _storage_doc_admin_scope, and authenticated does not hold it directly.
REVOKE ALL ON FUNCTION public._storage_doc_admin_scope(uuid, text) FROM authenticated;
GRANT EXECUTE ON FUNCTION public._storage_doc_admin_scope(uuid, text) TO PUBLIC;

SELECT ok(has_function_privilege('anon', 'public._storage_doc_admin_scope(uuid, text)', 'EXECUTE'),
  '880 rollback: the pre-rollback state reaches anon through PUBLIC');

-- The real file, not a copy of it.
\i supabase/rollback/880_acl_tightening_rollback.sql

SELECT ok(NOT has_function_privilege('anon', 'public._storage_doc_admin_scope(uuid, text)', 'EXECUTE'),
  '880 rollback: anon lost _storage_doc_admin_scope, because the captured pre-state had no PUBLIC');
SELECT ok(has_function_privilege('authenticated', 'public._storage_doc_admin_scope(uuid, text)', 'EXECUTE'),
  '880 rollback: authenticated kept _storage_doc_admin_scope, as the captured pre-state recorded');

-- Nothing invented and nothing lost: the live ACL equals the captured rows.
SELECT is((
  SELECT count(*)::int FROM (
    SELECT p.oid::regprocedure::text AS f, a.grantee::text AS g, a.privilege_type AS t
      FROM pg_proc p
      CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
     WHERE p.oid IN (
             'public._storage_doc_admin_scope(uuid,text)'::regprocedure,
             'public.is_admin(uuid)'::regprocedure,
             'public.is_supervisor_of(uuid,uuid)'::regprocedure,
             'public._is_global_admin_uid(uuid)'::regprocedure)
       AND a.privilege_type = 'EXECUTE'
  ) live
  FULL JOIN public._acl_tightening_880_prestate saved
    ON saved.function_name = live.f
   AND saved.grantee = live.g
   AND saved.privilege_type = live.t
  WHERE live.f IS NULL OR saved.function_name IS NULL
), 0, '880 rollback: the live ACL equals the captured pre-state in both directions');

SELECT * FROM finish();
ROLLBACK;
