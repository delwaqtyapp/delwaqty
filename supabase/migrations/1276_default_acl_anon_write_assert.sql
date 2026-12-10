-- 1276: the anon write default-ACL is an invariant, and this file is where it gets checked.
--
-- What 448 does today (448_db_hardening_anon_surface.sql:773-783): it tries to revoke the table
-- write bits from anon's default ACL for the supabase_admin role, inside a DO block whose
-- EXCEPTION WHEN OTHERS turns the failure into a NOTICE. On a target where the migration role is
-- not a member of supabase_admin - production is one, postgres is not a superuser there and holds
-- no membership - the ALTER raises insufficient_privilege, the handler swallows it, and the
-- migration reports success while the default ACL stays permissive. A statement that cannot tell
-- you it failed is not a guard; it is a comment that runs.
--
-- Why this is a new file and not an edit to 448: 448 has been applied. A migration's identity is
-- its number and its blob, and the only safe moment to edit a migration's text is before it is
-- applied anywhere. Editing that DO block would change the blob of a file every target has already
-- run, which is exactly what the applier refuses.
--
-- What it asserts, exactly: every pg_default_acl row whose object type is a TABLE ('r'), whose
-- namespace is public or global (defaclnamespace = 0 applies to every schema), exploded through
-- aclexplode, for INSERT, UPDATE, DELETE, TRUNCATE or TRIGGER granted to anon or to PUBLIC
-- (grantee 0, which includes anon). SELECT and REFERENCES are not write bits and are not flagged.
-- authenticated's write bits are not flagged either: RLS gates that role by design and the
-- platform's own defaults grant them.
--
-- What it does not look at, so the edge of the check is written down rather than assumed: per-table
-- grants on tables that already exist (448's section 2 owns those), sequence and function default
-- ACLs (the same hole on different object types, not this file), and a role that is a member of
-- supabase_admin without being the migration role itself.
--
-- On failure it names the role holding the default ACL, the scope, the privilege, current_user, and
-- pg_has_role(current_user,'supabase_admin','MEMBER'), so the message says which role applied the
-- migration and whether that role could have revoked anything. There is no EXCEPTION handler: the
-- point of the file is that a failure stays a failure.
--
-- On success it raises a NOTICE carrying the counts it examined, so "clean" comes with a
-- denominator instead of being an absence.
--
-- The check is a function and not an inline DO block for one reason: a DO block can only be run by
-- applying the migration, so no test could ever watch it refuse. The test in
-- supabase/tests/1276_default_acl_anon_write_assert_test.sql builds a permissive default ACL,
-- calls this function, and asserts it raises with anon, current_user and the membership in the
-- message; then removes the grant and asserts it passes. That is the only shape of test that goes
-- red when the check is weakened.

BEGIN;

CREATE OR REPLACE FUNCTION public.assert_no_anon_default_acl_writes()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_rows int := 0;
  v_public int := 0;
  v_global int := 0;
  v_bad int := 0;
  v_first text;
  v_anon oid;
  v_is_member boolean := false;
  r record;
BEGIN
  SELECT oid INTO v_anon FROM pg_roles WHERE rolname = 'anon';
  v_is_member := COALESCE((SELECT pg_has_role(current_user, oid, 'MEMBER')
                             FROM pg_roles WHERE rolname = 'supabase_admin'), false);

  -- the denominator: what this run actually examined
  SELECT count(*),
         count(*) FILTER (WHERE defaclnamespace = 'public'::regnamespace),
         count(*) FILTER (WHERE defaclnamespace = 0)
    INTO v_rows, v_public, v_global
    FROM pg_default_acl
   WHERE defaclobjtype = 'r';

  FOR r IN
    SELECT pg_get_userbyid(d.defaclrole) AS owner_role,
           CASE WHEN d.defaclnamespace = 0 THEN 'ALL SCHEMAS'
                ELSE d.defaclnamespace::regnamespace::text END AS scope,
           CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END AS grantee_name,
           a.privilege_type
      FROM pg_default_acl d
      CROSS JOIN LATERAL aclexplode(d.defaclacl) a
     WHERE d.defaclobjtype = 'r'
       AND (d.defaclnamespace = 0 OR d.defaclnamespace = 'public'::regnamespace)
       AND a.privilege_type IN ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'TRIGGER')
       AND (a.grantee = 0 OR (v_anon IS NOT NULL AND a.grantee = v_anon))
     ORDER BY 1, 2, 3, 4
  LOOP
    v_bad := v_bad + 1;
    IF v_first IS NULL THEN
      v_first := format('owner=%I scope=%s grantee=%s privilege=%s',
                        r.owner_role, r.scope, r.grantee_name, r.privilege_type);
    END IF;
    RAISE NOTICE '1276: offending default ACL entry: %',
      format('owner=%I scope=%s grantee=%s privilege=%s',
             r.owner_role, r.scope, r.grantee_name, r.privilege_type);
  END LOOP;

  IF v_bad > 0 THEN
    RAISE EXCEPTION USING MESSAGE = format(
      '1276: %s default ACL grant(s) still give anon table writes. first=%s. current_user=%s '
      'supabase_admin_member=%s pg_has_role(current_user,%L,%L)=%s. '
      'fix, as a role that can alter that role''s default ACL: '
      'ALTER DEFAULT PRIVILEGES FOR ROLE <owner shown above> IN SCHEMA public '
      'REVOKE INSERT, UPDATE, DELETE, TRUNCATE, TRIGGER ON TABLES FROM anon;',
      v_bad, v_first, current_user, v_is_member, 'supabase_admin', 'MEMBER', v_is_member);
  END IF;

  RAISE NOTICE '1276: no default ACL gives anon table writes (examined % default-ACL row(s) for tables: % in schema public, % global)',
    v_rows, v_public, v_global;
END;
$fn$;

-- an assert is not an RPC: nothing in the app may call it
REVOKE ALL ON FUNCTION public.assert_no_anon_default_acl_writes() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.assert_no_anon_default_acl_writes() FROM anon;
REVOKE ALL ON FUNCTION public.assert_no_anon_default_acl_writes() FROM authenticated;

COMMENT ON FUNCTION public.assert_no_anon_default_acl_writes() IS
  '1276: raises if any pg_default_acl row for tables grants INSERT/UPDATE/DELETE/TRUNCATE/TRIGGER to anon or PUBLIC, in public or globally. Replaces 448''s best-effort revoke, which swallowed its own failure.';

-- run it on this target, at this point in the chain
SELECT public.assert_no_anon_default_acl_writes();

COMMIT;
