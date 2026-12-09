-- 1270: the default privileges stop granting client writes on future tables.
--
-- WHICH ROLE CREATES OBJECTS, AND WHAT EACH ENVIRONMENT'S DEFAULT ACL WAS. The deploy lane read
-- pg_default_acl on both databases on 2026-12-09; these are their measurements, not inferences:
--
--   STAGING     postgres | r | {postgres=arwdDxtm, anon=arwdDxtm, authenticated=arwdDxtm, service_role=arwdDxtm}
--   PRODUCTION  postgres | r | {postgres=arwdDxtm, authenticated=rxtm, service_role=arwdDxtm, backup=r}
--
-- Read them twice, because they invert the assumption everyone makes. STAGING is the permissive
-- one: every table postgres creates there is writable by anon and authenticated until something
-- revokes it. PRODUCTION has already been narrowed to rxtm for authenticated and carries no anon
-- entry at all. So a restore proven on staging proves a different ACL surface than production
-- has, on exactly the class of object that produced three separate money findings today.
--
-- The local chain this file was proved on matches neither: there the postgres role's table
-- default is {authenticated=r, ...} with no anon, and it is supabase_admin's default that still
-- carries authenticated=arwdDxt. That is why this file targets BOTH roles. A file that narrowed
-- only the role in front of it would be a correct statement about a default nobody is using.
--
-- WHY THE DEFAULT EXISTS AND WHY IT IS BEING NARROWED. 000_baseline.sql:25373 onward sets, FOR
-- ROLE supabase_admin, defaults granting anon and authenticated DELETE, INSERT, UPDATE, TRUNCATE,
-- REFERENCES, TRIGGER, MAINTAIN and SELECT on TABLES, each inside `DO $$ ... EXCEPTION WHEN
-- insufficient_privilege THEN NULL`. The postgres role's defaults are set at 25339 onward and in
-- the platform bootstrap. Deliberate at the time, for the tables that existed then. The mistake
-- was letting a default apply to tables nobody had thought about yet: every table created
-- afterwards is born write-open unless somebody notices, and the tree cannot say which of these
-- ever applied, because the failures were swallowed.
--
-- WHAT THIS FILE DOES NOT DO. It does not revoke a single existing grant: the security lane is
-- producing the list of tables where a client role holds write grants and which of those are
-- written directly by a client rather than through a definer function, and that list decides the
-- past. It leaves the REFERENCES, TRIGGER, MAINTAIN, SELECT and sequence defaults alone. Same
-- class, different change, and it belongs on that list. A decision, not an oversight.
--
-- AND IT DOES NOT SWALLOW THE ERROR. There is no exception handler here: if the applier cannot
-- act for a role, the statement raises and the migration fails. A default privilege that might
-- not have applied is worse than one that fails.

DO $guard$
BEGIN
  IF to_regnamespace('public') IS NULL THEN
    RAISE EXCEPTION '1270: schema public does not exist; refusing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'postgres') THEN
    RAISE EXCEPTION '1270: role postgres does not exist on this database; refusing rather than reporting a change that could not have happened';
  END IF;
END
$guard$;

CREATE TABLE IF NOT EXISTS public._1270_default_acl_before (
  role_name text NOT NULL,
  grantee   text NOT NULL,
  privilege text NOT NULL,
  PRIMARY KEY (role_name, grantee, privilege)
);
DELETE FROM public._1270_default_acl_before;
INSERT INTO public._1270_default_acl_before(role_name, grantee, privilege)
SELECT r.rolname, g.rolname, p.privilege_type
  FROM pg_default_acl d
  JOIN pg_roles r ON r.oid = d.defaclrole
  CROSS JOIN LATERAL aclexplode(d.defaclacl) p
  LEFT JOIN pg_roles g ON g.oid = p.grantee
 WHERE r.rolname IN ('postgres', 'supabase_admin')
   AND d.defaclobjtype = 'r'
   AND d.defaclnamespace = 'public'::regnamespace
   AND g.rolname IN ('anon', 'authenticated')
   AND p.privilege_type IN ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE');

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLES FROM anon, authenticated;

DO $sa$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_admin') THEN
    EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLES FROM anon, authenticated';
  ELSE
    RAISE NOTICE '1270: role supabase_admin is absent here, so its defaults were not narrowed - nothing to narrow';
  END IF;
END
$sa$;

DO $post$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(r.rolname || '->' || coalesce(g.rolname, 'PUBLIC') || ':' || p.privilege_type, ', ' ORDER BY 1)
    INTO v_bad
    FROM pg_default_acl d
    JOIN pg_roles r ON r.oid = d.defaclrole
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE r.rolname IN ('postgres', 'supabase_admin')
     AND d.defaclobjtype = 'r'
     AND d.defaclnamespace = 'public'::regnamespace
     AND g.rolname IN ('anon', 'authenticated')
     AND p.privilege_type IN ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1270: a client role still holds a write default on future tables (%), so the revoke did not take', v_bad;
  END IF;
  RAISE NOTICE '1270: neither postgres nor supabase_admin defaults INSERT/UPDATE/DELETE/TRUNCATE on future tables in public for anon or authenticated';
END
$post$;
