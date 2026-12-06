-- 880_acl_tightening_rollback_test.sql
--
-- The rollback must restore the state it found, not the state we assumed it
-- found. This test builds the case the old rollback got wrong: a database where
-- _storage_doc_admin_scope had NO PUBLIC grant and a direct grant to
-- authenticated instead. The old file granted PUBLIC and then asserted anon had
-- it, so on this database it made the function more open and reported success.
--
-- The fixture is the LIVE ACL with that one difference applied, not a short list
-- of the rows we happen to think of. A fixture that omits live grants tests a
-- shape the rollback never sees, and a test that under-represents the state is
-- the same defect as a test that cannot see a failure.
--
-- It runs the real rollback file with psql's \i rather than a copy of its logic,
-- because a test of a copy proves the copy. Everything happens inside the test
-- transaction, which is rolled back at the end.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap;
SELECT plan(5);

CREATE TEMP TABLE saved_prestate ON COMMIT DROP AS
  SELECT * FROM public._acl_tightening_880_prestate;

-- The fixture: every live EXECUTE grant on the four functions, by role name,
-- then the deliberate difference - no PUBLIC on _storage_doc_admin_scope, a
-- direct grant to authenticated.
DELETE FROM public._acl_tightening_880_prestate;
INSERT INTO public._acl_tightening_880_prestate(apply_id, function_name, grantee, privilege_type)
SELECT gen_random_uuid(), p.oid::regprocedure::text,
       COALESCE(r.rolname, 'PUBLIC'), a.privilege_type
  FROM pg_proc p
  CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
  LEFT JOIN pg_roles r ON r.oid = a.grantee
 WHERE p.oid IN (
         'public._storage_doc_admin_scope(uuid,text)'::regprocedure,
         'public.is_admin(uuid)'::regprocedure,
         'public.is_supervisor_of(uuid,uuid)'::regprocedure,
         'public._is_global_admin_uid(uuid)'::regprocedure)
   AND a.privilege_type = 'EXECUTE';

-- One apply cycle, as the migration writes it.
UPDATE public._acl_tightening_880_prestate
   SET apply_id = (SELECT apply_id FROM public._acl_tightening_880_prestate LIMIT 1);

DELETE FROM public._acl_tightening_880_prestate
 WHERE function_name = 'public._storage_doc_admin_scope(uuid,text)'
   AND grantee = 'PUBLIC';
INSERT INTO public._acl_tightening_880_prestate(apply_id, function_name, grantee, privilege_type)
SELECT apply_id, 'public._storage_doc_admin_scope(uuid,text)', 'authenticated', 'EXECUTE'
  FROM public._acl_tightening_880_prestate LIMIT 1
ON CONFLICT DO NOTHING;

SELECT ok(EXISTS (SELECT 1 FROM public._acl_tightening_880_prestate
                   WHERE function_name = 'public._storage_doc_admin_scope(uuid,text)'
                     AND grantee = 'authenticated')
          AND NOT EXISTS (SELECT 1 FROM public._acl_tightening_880_prestate
                           WHERE function_name = 'public._storage_doc_admin_scope(uuid,text)'
                             AND grantee = 'PUBLIC'),
  '880 rollback: the fixture has the direct authenticated grant and no PUBLIC on _storage_doc_admin_scope');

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
-- Compared by oid (function oid, grantee oid where 0 is PUBLIC, privilege), not by
-- name: a quoted role name and regprocedure::text both depend on context, so a
-- text join can pass while the grants differ.
SELECT is((
  SELECT count(*)::int FROM (
    SELECT p.oid AS f_oid, a.grantee AS g_oid, a.privilege_type AS t
      FROM pg_proc p
      CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
     WHERE p.oid IN (
             'public._storage_doc_admin_scope(uuid,text)'::regprocedure,
             'public.is_admin(uuid)'::regprocedure,
             'public.is_supervisor_of(uuid,uuid)'::regprocedure,
             'public._is_global_admin_uid(uuid)'::regprocedure)
       AND a.privilege_type = 'EXECUTE'
  ) live
  FULL JOIN (
    SELECT DISTINCT to_regprocedure(s.function_name)::oid AS f_oid,
           CASE WHEN s.grantee = 'PUBLIC' THEN 0
                ELSE (SELECT r.oid FROM pg_roles r WHERE r.rolname = s.grantee)
           END AS g_oid,
           s.privilege_type AS t
      FROM public._acl_tightening_880_prestate s
  ) saved
    ON saved.f_oid = live.f_oid
   AND saved.g_oid = live.g_oid
   AND saved.t = live.t
  WHERE live.f_oid IS NULL OR saved.f_oid IS NULL
), 0, '880 rollback: the live ACL equals the captured pre-state in both directions');

SELECT * FROM finish();
ROLLBACK;
