-- 1263: no table in schema public is owned by a role whose default privileges mint client writes.
--
-- WHAT THIS FILE IS. A postcheck, and only that. It performs no ALTER, no GRANT and no revoke, and
-- it has no EXCEPTION handler anywhere in it. When the invariant is false it raises; when it holds
-- it says so in a notice, so a silent pass cannot be mistaken for a check that never ran.
--
-- THE DEFECT IT STANDS IN FRONT OF. 000_baseline.sql:25339-25368 sets default privileges FOR ROLE
-- postgres IN SCHEMA public: authenticated gets SELECT, MAINTAIN, REFERENCES and TRIGGER, anon gets
-- nothing on tables, and the writes stay with postgres and service_role. Immediately after that, a
-- run of 48 statements sets the same list FOR ROLE supabase_admin and this time grants anon and
-- authenticated DELETE, INSERT, UPDATE and TRUNCATE as well, each one inside a block that swallows
-- the failure:
--
--   DO $$ BEGIN EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT
--   INSERT ON TABLES TO anon;'; EXCEPTION WHEN insufficient_privilege THEN NULL; END $$;
--
-- That statement cannot fail and cannot be read. If the applier is a member of supabase_admin the
-- default is created; if it is not, the block swallows insufficient_privilege and the migration goes
-- green either way, with nothing in the database recording which happened. This file asks the
-- question where the answer is stored, and asks it about the object that can be hurt.
--
-- WHAT PRODUCTION HAS, from the read recorded in the 1258 draft's header (2026-12-09 10:35-10:44
-- EET, project bttnlkmwhorjamzemwda, read-only): six default rows in public, and the one this file is
-- about is creating role supabase_admin, tables - anon=arwdDxtm and authenticated=arwdDxtm, which is
-- INSERT, SELECT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER and MAINTAIN to both client roles. So
-- the block was not skipped there; the default is live. Of 246 tables in public exactly one is owned
-- by a role holding such a default, and it is spatial_ref_sys, which belongs to an extension
-- (pg_depend.deptype = 'e'), so it is excluded and the other 245 are owned by roles whose defaults
-- grant no client write. Production is green on this check today.
--
-- WHY IT ASSERTS ON THE TABLE AND NOT ON THE DEFAULT. A default is harmless while no table of that
-- shape exists. A check that refuses the default itself cannot go green on production, because the
-- revoke that would satisfy it needs a connection we do not hold - a wall, not a guard, and a wall
-- gets commented out. The harm is a table that arrived writable, so that is what is refused: the
-- check is green on the only database that matters as it stands, and red the moment the harm is real.
-- The chain cannot produce such a table on its own, because migrations are created by postgres, whose
-- table default gives anon nothing; the only way it happens is a table created through the Studio as
-- supabase_admin, which is exactly the event this file is placed to catch.
--
-- WHY THE MESSAGE NAMES current_user AND THE MEMBERSHIP TEST. The fix is a per-role default, and a
-- default can only be altered by a member of the creating role. Measured on production in the same
-- read: the platform's only superuser is supabase_admin, pg_auth_members holds no member of it at
-- all, postgres is not a superuser, pg_has_role('postgres','supabase_admin','USAGE') is false, and no
-- credential in the vault can become it - what the vault holds for production is the owner's
-- application login and a read-only backup_ro pooler login. So the raise reports who is asking and
-- whether that session could have fixed what it found, rather than implying the applier can close a
-- hole it cannot reach. A reader who finds this check should not spend an hour looking for a revoke
-- this repository never ran.
--
-- THE RECOMMENDED FIX, to be run once by someone holding a supabase_admin connection:
--
--   ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public
--     REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLES FROM anon, authenticated;
--
-- It changes no existing table - a default applies only to objects created after it changes - and it
-- is a no-op where the grant was never made. It does not touch SELECT, REFERENCES, TRIGGER or
-- MAINTAIN, which is a separate question. And it needs a connection this platform does not give the
-- applier, which is why it is recorded here rather than performed below. The table that already
-- arrived writable still needs its own revoke; this check is what makes the next one fail the chain
-- instead of arriving quietly.
--
-- WHAT IT READS. Tables in public, ordinary tables only, excluding members of an extension. A table
-- is refused when its owner holds a table default - scoped IN SCHEMA public or database-wide
-- (defaclnamespace = 0), which covers public just the same - that grants anon or authenticated
-- INSERT, UPDATE, DELETE or TRUNCATE, for every creating role and not supabase_admin alone, so a role
-- that gains a default later does not arrive with the same hole and no check. SELECT, REFERENCES,
-- TRIGGER and MAINTAIN are deliberately not asserted on: the postgres row grants those to
-- authenticated on purpose (baseline 25345, 25348, 25355), and a check that fails on the intended
-- shape teaches the next reader to disable it. Sequences and functions are not asserted on either;
-- the postgres sequence default grants anon and authenticated USAGE, SELECT and UPDATE deliberately.
--
-- NO ROLLBACK FILE. There is nothing to undo: this file creates no object and changes no setting.
-- Reverting it means deleting it.
--
-- Its harness, supabase/harness/1263_default_acl_postcheck_harness.sh, proves it refuses: a table
-- created under a dirty default is refused by name; the same table is refused when the applier is a
-- member of the creating role, so the check is about the table and not about who is asking; the same
-- table attached to an extension is excluded, which is what keeps spatial_ref_sys out; a clean
-- database passes with a notice that says what was checked; and after a refusal the table and the
-- default are read back unchanged, which is what "asserts and does not perform" means.

DO $post$
DECLARE
  v_bad     text;
  v_member  text;
BEGIN
  SELECT string_agg(format('%I owned by %s, whose table default in public grants %s',
                           c.relname, pg_get_userbyid(c.relowner), w.privs),
                    '; ' ORDER BY c.relname)
    INTO v_bad
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL (
      SELECT string_agg(DISTINCT format('%s to %s', a.privilege_type, pg_get_userbyid(a.grantee)),
                        ', ' ORDER BY format('%s to %s', a.privilege_type, pg_get_userbyid(a.grantee))) AS privs
        FROM pg_default_acl d
        CROSS JOIN LATERAL aclexplode(d.defaclacl) a
       WHERE d.defaclrole = c.relowner
         AND d.defaclobjtype = 'r'
         AND (d.defaclnamespace = 0 OR d.defaclnamespace = n.oid)
         AND a.grantee <> 0
         AND pg_get_userbyid(a.grantee) IN ('anon', 'authenticated')
         AND a.privilege_type IN ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE')
    ) w
   WHERE n.nspname = 'public'
     AND c.relkind = 'r'
     AND NOT EXISTS (SELECT 1 FROM pg_depend dp WHERE dp.objid = c.oid AND dp.deptype = 'e')
     AND w.privs IS NOT NULL;

  IF v_bad IS NOT NULL THEN
    v_member := CASE
                  WHEN EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_admin')
                  THEN pg_has_role(current_user, 'supabase_admin', 'MEMBER')::text
                  ELSE 'unknown: there is no role named supabase_admin here'
                END;

    RAISE EXCEPTION '1263: a table in schema public is owned by a role whose table default grants a client role a write, so it arrived writable by anon or authenticated: %. current_user is %, and pg_has_role(current_user, ''supabase_admin'', ''MEMBER'') is %. This check changes nothing, by design: the one-time ALTER DEFAULT PRIVILEGES revoke in this file''s header is the fix for the next table, it needs a connection that is a member of the creating role, and this platform''s only superuser is supabase_admin with no member and no credential in the vault that can become it. Revoke the client write on the table above as well - it has already arrived.',
      v_bad, current_user, v_member;
  END IF;

  RAISE NOTICE '1263: no table in schema public is owned by a role whose table default grants a client role a write';
END
$post$;
