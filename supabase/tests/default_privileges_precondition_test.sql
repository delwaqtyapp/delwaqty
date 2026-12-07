-- DISPOSABLE-DATABASE-ONLY. Rolled back at the bottom.
--
-- The suite has 27 deny assertions on tables created after the baseline - 788, 629,
-- 669, 522, 929, 856, 444, 609, 744, 448, 653 among them. Each of them is true for the
-- same reason: a table created by the role the chain runs as arrives with no anon
-- grant at all, so the deny is the default rather than a revocation, and the assertion
-- cannot tell a migration that revoked from a table that never had the grant. Nothing
-- in the suite asserted that reason. This file asserts it once, so the failure is one
-- line naming the cause instead of twenty-seven assertions quietly changing meaning.
--
-- THE FIRST VERSION OF THIS FILE ASKED THE WRONG QUESTION, and the reason is worth
-- keeping. It asserted that supabase_admin's default ACL still gave anon INSERT after
-- the chain. That is the state before 448, which tries to revoke exactly that
-- (448:774-783, inside a DO that swallows the error and only raises a notice), and it
-- is the state production is stuck in, because the same statement returns 42501 there
-- (906:41-46 measured it). Asserting it from a position after the chain answers a
-- question about a different moment than the one the file runs in, and the answer would
-- be green or red for reasons that have nothing to do with the code under test.
--
-- So the supabase_admin defaults are REPORTED below, not asserted. On a database where
-- the ALTER cannot be made they are not the chain's to change, and a red test there
-- would blame the chain for a wall that belongs to the platform. What is asserted is
-- the invariant the chain does control and the deny assertions do depend on.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $$
DECLARE
  v_acl      aclitem[];
  v_probe    boolean;
  v_anon     oid := (SELECT oid FROM pg_roles WHERE rolname = 'anon');
  v_auth     oid := (SELECT oid FROM pg_roles WHERE rolname = 'authenticated');
  v_sa_tab   text;
  v_sa_anon  text;
  v_spatial  text;
BEGIN
  -- A. the invariant: the defaults for the role the chain runs as give anon nothing on
  --    tables it creates. Read from pg_default_acl for current_user, which is the role
  --    that creates the tables this suite tests.
  SELECT d.defaclacl INTO v_acl
    FROM pg_default_acl d
    JOIN pg_roles r ON r.oid = d.defaclrole
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
   WHERE r.rolname = current_user AND n.nspname = 'public' AND d.defaclobjtype = 'r';

  ASSERT NOT EXISTS (
           SELECT 1 FROM aclexplode(coalesce(v_acl, '{}'::aclitem[])) x
            WHERE x.grantee = v_anon
              AND x.privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE')),
    'A: the default ACL for tables created by ' || current_user || ' gives anon a write (' ||
    coalesce(array_to_string(v_acl, ' | '), 'no default ACL row') ||
    '). Every deny assertion in this suite on a table created after the baseline assumes it does not, so those assertions stop meaning what they say.';

  -- B. the same fact measured on a table rather than on the ACL: create one the way the
  --    chain creates them and read anon's privilege off it. TRUNCATE is in this list
  --    because A reads only the PUBLIC-SCOPED default row: a global (schema-less)
  --    default ACL is invisible to A's join on pg_namespace, so B is the only block
  --    that can see one, and a probe that skips a privilege is a gap A cannot cover.
  --    Measured on staging: with a global default granting anon TRUNCATE, A still reads
  --    the public-scoped row (anon absent from it) and this probe returns false when
  --    TRUNCATE is left out, so both blocks pass while every table the chain creates is
  --    truncatable by anon. With TRUNCATE in the list the same default fails this block.
  CREATE TABLE public.zz_precondition_probe (id int);
  SELECT has_table_privilege('anon', 'public.zz_precondition_probe', 'INSERT')
     OR has_table_privilege('anon', 'public.zz_precondition_probe', 'UPDATE')
     OR has_table_privilege('anon', 'public.zz_precondition_probe', 'DELETE')
     OR has_table_privilege('anon', 'public.zz_precondition_probe', 'TRUNCATE')
    INTO v_probe;
  DROP TABLE public.zz_precondition_probe;
  ASSERT NOT v_probe,
    'B: a table created by ' || current_user || ' arrived writable by anon, so the deny assertions on post-baseline tables are being satisfied by a grant rather than by the absence of one';

  -- C. REPORTED, not asserted: what supabase_admin's defaults say, and what the spatial
  --    tables currently give anon. 1049b's authority refusal only fires where anon holds
  --    writes on those tables, and on a database where the ALTER DEFAULT PRIVILEGES
  --    cannot be made - production is one - nothing in the chain changes this. Printed
  --    with counts so "no writes" and "could not read" cannot be confused.
  SELECT d.defaclacl::text INTO v_sa_tab
    FROM pg_default_acl d
    JOIN pg_roles r ON r.oid = d.defaclrole
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
   WHERE r.rolname = 'supabase_admin' AND n.nspname = 'public' AND d.defaclobjtype = 'r';

  SELECT coalesce(string_agg(p, ','), 'none') INTO v_sa_anon
    FROM unnest(ARRAY['INSERT','UPDATE','DELETE','TRUNCATE']) p
   WHERE EXISTS (
           SELECT 1 FROM pg_default_acl d
             JOIN pg_roles r ON r.oid = d.defaclrole
             JOIN pg_namespace n ON n.oid = d.defaclnamespace
             CROSS JOIN LATERAL aclexplode(d.defaclacl) x
            WHERE r.rolname = 'supabase_admin' AND n.nspname = 'public'
              AND d.defaclobjtype = 'r'
              AND x.grantee = v_anon AND x.privilege_type = p);

  SELECT coalesce(string_agg(t || ':' || p, ' '), 'none') INTO v_spatial
    FROM (VALUES ('spatial_ref_sys'), ('geometry_columns'), ('geography_columns')) v(t)
    CROSS JOIN unnest(ARRAY['INSERT','UPDATE','DELETE']) p
   WHERE to_regclass('public.' || t) IS NOT NULL
     AND has_table_privilege('anon', 'public.' || t, p);

  RAISE NOTICE 'precondition report: supabase_admin table defaults = % (anon writes: %)', coalesce(v_sa_tab, 'no row'), v_sa_anon;
  RAISE NOTICE 'precondition report: anon writes on the spatial tables = %', v_spatial;
END $$;

ROLLBACK;
