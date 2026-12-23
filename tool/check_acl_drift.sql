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
-- The cells are the same ones supabase/tests/1422_acl_drift_880.sql asserts, plus service_role on
-- is_admin(uuid) and the _is_country_admin_uid grant, so the two instruments check one list rather
-- than two lists that agree by accident.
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
      CROSS JOIN LATERAL aclexplode(COALESCE(pr.proacl, acldefault('f', pr.proowner))) a
     WHERE pr.oid = to_regprocedure(p.fn)
       AND a.privilege_type = 'EXECUTE'
       AND a.grantee = CASE WHEN p.role_name = 'PUBLIC' THEN 0
                            ELSE p.role_name::regrole::oid END
     LIMIT 1
  ) g ON true
 WHERE COALESCE(g.holds, false) <> p.should_execute
 ORDER BY p.fn, p.role_name;
