-- The ACL cells 880 and 1422 pin, read from production. Zero rows means every cell is where it
-- should be; any row is a deviation and names it. Read-only: this file contains one SELECT.
--
-- Why a scheduled production read exists at all, given supabase/tests/1422_acl_drift_880.sql:
-- that test runs against the chain-built database in CI, so it catches a migration, a rollback or a
-- grant loop that moves one of these ACLs on the way up the chain. It cannot catch a GRANT typed
-- into production outside the applier, which is exactly what happened to public.is_admin(uuid) on
-- 2026-12-07 - and with a 26-hour log retention, such a change is answerable for one day and
-- unanswerable after it. This read is the only thing that sees it while it is still catchable.
--
-- It repairs nothing on purpose. A job that fixed drift would be the same out-of-registry change
-- that caused this, with a cron on it.
--
-- THE TWO LISTS ARE THE SAME SET, EXPRESSED TWO WAYS, AND NOTHING COMPARES THEM. This file names
-- thirteen (function, role) cells. supabase/tests/1422_acl_drift_880.sql asserts the same thirteen
-- through twelve assertions, eight of which name a cell and four of which are set-level: A9 and A11
-- cover the PUBLIC and anon cells of is_supervisor_of and _is_global_admin_uid without naming them,
-- A10 covers the holder set of is_admin(uuid), and A7 and A8 name _is_country_admin_uid and
-- service_role-on-is_admin directly. So there is no delta - an earlier version of this comment
-- claimed the read added cells the test did not assert, and that was wrong. What is true is the
-- risk that follows: two hand-maintained lists describing one set drift silently, because nothing
-- reads both. Until a comparison between them exists, a change to one has to change the other in
-- the same commit, and that is the only thing holding them together.
--
-- WHAT IT CANNOT SEE: it reads four grantees - PUBLIC, anon, authenticated and service_role. A
-- grant to any other role is invisible here, and so is a grant with a GRANT OPTION, which
-- aclexplode reports as its own row with is_grantable true and which this query does not
-- distinguish. The chain test's A12 does distinguish it.
WITH pinned(fn, role_name, should_execute) AS (VALUES
  ('public.is_admin(uuid)',                        'PUBLIC',        false),
  ('public.is_admin(uuid)',                        'anon',          false),
  ('public.is_admin(uuid)',                        'authenticated', false),
  ('public.is_admin(uuid)',                        'service_role',  true),
  ('public.is_supervisor_of(uuid,uuid)',           'PUBLIC',        false),
  ('public.is_supervisor_of(uuid,uuid)',           'anon',          false),
  ('public.is_supervisor_of(uuid,uuid)',           'authenticated', false),
  ('public._is_global_admin_uid(uuid)',            'PUBLIC',        false),
  ('public._is_global_admin_uid(uuid)',            'anon',          false),
  ('public._is_global_admin_uid(uuid)',            'authenticated', false),
  ('public._storage_doc_admin_scope(uuid,text)',   'anon',          false),
  ('public._storage_doc_admin_scope(uuid,text)',   'authenticated', true),
  ('public._is_country_admin_uid(uuid)',           'authenticated', true)
)
SELECT p.fn,
       p.role_name,
       p.should_execute AS should_hold_execute,
       COALESCE(g.holds, false) AS holds_execute
  FROM pinned p
  LEFT JOIN LATERAL (
    SELECT true AS holds
      FROM pg_proc pr
      CROSS JOIN LATERAL pg_catalog.aclexplode(
           COALESCE(pr.proacl, pg_catalog.acldefault('f', pr.proowner))) a
     WHERE pr.oid = to_regprocedure(p.fn)
       AND a.privilege_type = 'EXECUTE'
       AND a.grantee = CASE WHEN p.role_name = 'PUBLIC' THEN 0
                            ELSE p.role_name::regrole::oid END
     LIMIT 1
  ) g ON true
 -- The first clause is the one that matters, and its absence was this check failing open for two of
 -- the five functions: to_regprocedure returns NULL when a function is gone, the lateral matches
 -- nothing, COALESCE(g.holds,false) is false, and a cell that expects NO grant then reads as fine.
 -- is_supervisor_of and _is_global_admin_uid have only cells that expect false, so dropping either
 -- in production returned zero rows and printed the all-clear.
 WHERE pg_catalog.to_regprocedure(p.fn) IS NULL
    OR COALESCE(g.holds, false) <> p.should_execute
 ORDER BY p.fn, p.role_name;
