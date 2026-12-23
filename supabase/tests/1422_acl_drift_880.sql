-- 1422_acl_drift_880.sql
--
-- THE TEST THAT WOULD HAVE CAUGHT THIS. 880's mechanism is all apply-time: four revokes, ten asserts
-- and a prestate table, none of which is ever read again. On production the grant to authenticated on
-- public.is_admin(uuid) came back afterwards and nothing in the repository could see it; the only
-- reason anyone looked is that a production read happened to list the function. This reads the ACL of
-- all four functions 880 pinned on every run of this suite and fails on any deviation in either
-- direction, so the next re-grant is a red build rather than a finding six weeks later.
--
-- What it cannot see, said plainly: this runs against the chain-built database in CI, not against
-- production. It catches a migration, a rollback or a dynamic grant loop that moves one of these ACLs
-- on the way up the chain. It cannot catch a GRANT typed into production's SQL editor, because no test
-- in this repository runs there. The production read is what covers that half, and 1422's header says
-- so rather than implying this file closes it.
--
-- Every cell below is 880's own intent, not this file's opinion of it:
--   _storage_doc_admin_scope(uuid,text)  anon NO, authenticated YES (the storage policies in 405,
--                                        411 and 412 call it as authenticated; 880:134 asserts it)
--   is_admin(uuid)                       PUBLIC NO, authenticated NO, service_role YES
--   is_supervisor_of(uuid,uuid)          PUBLIC NO, authenticated NO
--   _is_global_admin_uid(uuid)           PUBLIC NO, authenticated NO
--   _is_country_admin_uid(uuid)          authenticated YES (48 policies need it)

SELECT plan(12);

-- 1-4: the four revokes, asserted per role rather than through one "any client" boolean, so a
-- failure names the function and the role that moved.
SELECT is(has_function_privilege('authenticated', 'public.is_admin(uuid)', 'EXECUTE'), false,
  'A1: authenticated cannot execute public.is_admin(uuid) - the grant that came back on production, and the reason this file exists');

SELECT is(has_function_privilege('anon', 'public.is_admin(uuid)', 'EXECUTE'), false,
  'A2: PUBLIC cannot execute public.is_admin(uuid)');

SELECT is(has_function_privilege('authenticated', 'public.is_supervisor_of(uuid,uuid)', 'EXECUTE'), false,
  'A3: authenticated cannot execute public.is_supervisor_of(uuid,uuid)');

SELECT is(has_function_privilege('authenticated', 'public._is_global_admin_uid(uuid)', 'EXECUTE'), false,
  'A4: authenticated cannot execute public._is_global_admin_uid(uuid)');

-- 5-6: the two halves that must NOT be tightened. A drift detector that only looked for grants that
-- came back would pass on a drop-and-recreate that removed these, which is the other way this breaks.
SELECT is(has_function_privilege('anon', 'public._storage_doc_admin_scope(uuid,text)', 'EXECUTE'), false,
  'A5: anon cannot execute public._storage_doc_admin_scope(uuid,text)');

SELECT is(has_function_privilege('authenticated', 'public._storage_doc_admin_scope(uuid,text)', 'EXECUTE'), true,
  'A6: authenticated CAN still execute public._storage_doc_admin_scope(uuid,text) - seventeen storage-policy references depend on it');

SELECT is(has_function_privilege('authenticated', 'public._is_country_admin_uid(uuid)', 'EXECUTE'), true,
  'A7: authenticated CAN still execute public._is_country_admin_uid(uuid), which 48 policies need');

SELECT is(has_function_privilege('service_role', 'public.is_admin(uuid)', 'EXECUTE'), true,
  'A8: service_role CAN still execute public.is_admin(uuid), the grant 880 pinned deliberately');

-- 9-11: the same three cells read from aclexplode rather than has_function_privilege, because
-- has_function_privilege answers "can this role call it", which folds in PUBLIC and role membership.
-- The ACL itself says which grant exists, and that is what a future GRANT would move.
SELECT is(
  (SELECT COALESCE(pg_catalog.string_agg(DISTINCT CASE WHEN a.grantee = 0 THEN 'PUBLIC'
                                                       ELSE pg_catalog.pg_get_userbyid(a.grantee) END, ', '), '')
     FROM pg_proc p CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
    WHERE p.oid = 'public.is_admin(uuid)'::regprocedure
      AND a.privilege_type = 'EXECUTE'
      AND a.grantee IN (0, 'anon'::regrole::oid, 'authenticated'::regrole::oid)),
  '',
  'A9: the ACL of public.is_admin(uuid) names no client grantee for EXECUTE at all');

SELECT is(
  (SELECT COALESCE(pg_catalog.string_agg(CASE WHEN a.grantee = 0 THEN 'PUBLIC'
                                              ELSE pg_catalog.pg_get_userbyid(a.grantee) END, ', '
                            ORDER BY a.grantee), '')
     FROM pg_proc p CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
    WHERE p.oid = 'public.is_admin(uuid)'::regprocedure
      AND a.privilege_type = 'EXECUTE'),
  'postgres, service_role',
  'A10: EXECUTE on public.is_admin(uuid) is held by exactly postgres and service_role, which is the state 880 left and 1422 restores');

SELECT is(
  (SELECT count(*)::int
     FROM pg_proc p CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
    WHERE p.oid IN ('public.is_admin(uuid)'::regprocedure,
                    'public.is_supervisor_of(uuid,uuid)'::regprocedure,
                    'public._is_global_admin_uid(uuid)'::regprocedure)
      AND a.privilege_type = 'EXECUTE'
      AND a.grantee IN (0, 'anon'::regrole::oid, 'authenticated'::regrole::oid)),
  0,
  'A11: none of the three admin predicates 880 closed to clients has a client grantee for EXECUTE - one assertion over the set, so a future re-grant to any of them reds here');

-- A12. THE SAME CELL AS A6, READ WITH THE STRONGER INSTRUMENT. A6 uses has_function_privilege,
-- which answers "can this role call it" and is satisfied by a PUBLIC grant: in a database whose
-- default privileges granted PUBLIC EXECUTE, the explicit authenticated entry could be gone and A6
-- would still pass. In this chain it does go red on that - a recreated function takes the default
-- ACL, 000_baseline:14-15 revokes ALL from authenticated and PUBLIC for postgres and :25341-25342
-- grant only postgres and service_role - but the instrument is what makes A6 the weakest of the
-- twelve, so the strongest statement in this file is made with the same instrument as A9-A11: the
-- ACL itself, naming the grantee.
SELECT is(
  (SELECT count(*)::int
     FROM pg_proc p CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
    WHERE p.oid = 'public._storage_doc_admin_scope(uuid,text)'::regprocedure
      AND a.privilege_type = 'EXECUTE'
      AND a.grantee = 'authenticated'::regrole::oid),
  1,
  'A12: authenticated holds EXECUTE on public._storage_doc_admin_scope as an explicit ACL entry, which a PUBLIC grant cannot satisfy');

SELECT * FROM finish(true);
