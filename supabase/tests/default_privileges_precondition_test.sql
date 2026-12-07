-- DISPOSABLE-DATABASE-ONLY. Rolled back at the bottom.
--
-- This file asserts the state the rest of the suite assumes and nothing checks.
--
-- 000_baseline sets ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin granting anon
-- and authenticated INSERT, SELECT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER and
-- MAINTAIN on new public tables - inside a DO block that catches
-- insufficient_privilege and returns NULL. On a database where the applying role
-- cannot set a default for supabase_admin, the block is skipped, the baseline still
-- reports success, and every table created afterwards arrives with no anon grants.
--
-- Where that happened, a deny assertion on a post-baseline table holds because
-- nothing was ever granted, not because a migration revoked anything. The suite has
-- 27 such assertions on real tables (788, 629, 669, 522, 929, 856, 444, 609, 744,
-- 448, 653). They are not wrong; they are conditional on a precondition nothing
-- asserted. This file asserts it once, by name, so the failure is one line that says
-- which block was skipped instead of a wall of green that means nothing.
--
-- It also asserts the spatial tables carry anon writes, because 1049b's authority
-- refusal only fires where they do: on a database where anon has SELECT alone, that
-- file takes its "nothing to revoke" route and the guard is never reached.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $$
DECLARE
  v_tables   aclitem[];
  v_funcs    aclitem[];
  v_seq      aclitem[];
  v_can      boolean;
  v_probe    boolean;
  v_anon     oid := (SELECT oid FROM pg_roles WHERE rolname = 'anon');
  v_auth     oid := (SELECT oid FROM pg_roles WHERE rolname = 'authenticated');
BEGIN
  SELECT d.defaclacl INTO v_tables FROM pg_default_acl d
    JOIN pg_roles r ON r.oid = d.defaclrole
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
   WHERE r.rolname = 'supabase_admin' AND n.nspname = 'public' AND d.defaclobjtype = 'r';

  -- A. the default for tables exists at all
  ASSERT v_tables IS NOT NULL,
    'A: public has no default ACL for tables created by supabase_admin. 000_baseline''s ALTER DEFAULT PRIVILEGES block was skipped on this database - it swallows insufficient_privilege and the baseline still reports success - so every table created after the baseline arrived with no anon grants, and the deny assertions that depend on one are decoration rather than evidence.';

  ASSERT EXISTS (SELECT 1 FROM aclexplode(v_tables) x
                  WHERE x.grantee = v_anon AND x.privilege_type = 'INSERT'),
    'A: the supabase_admin default for tables does not give anon INSERT: ' || array_to_string(v_tables, ' | ');

  ASSERT EXISTS (SELECT 1 FROM aclexplode(v_tables) x
                  WHERE x.grantee = v_auth AND x.privilege_type = 'INSERT'),
    'A: the supabase_admin default for tables does not give authenticated INSERT: ' || array_to_string(v_tables, ' | ');

  -- B. the default for functions and sequences, which is the same block and the
  --    same failure. anon EXECUTE on every new function is the wider surface.
  SELECT d.defaclacl INTO v_funcs FROM pg_default_acl d
    JOIN pg_roles r ON r.oid = d.defaclrole
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
   WHERE r.rolname = 'supabase_admin' AND n.nspname = 'public' AND d.defaclobjtype = 'f';
  ASSERT v_funcs IS NOT NULL
     AND EXISTS (SELECT 1 FROM aclexplode(v_funcs) x
                  WHERE x.grantee = v_anon AND x.privilege_type = 'EXECUTE'),
    'B: public has no default EXECUTE for anon on functions created by supabase_admin - the same skipped block, one object class over';

  SELECT d.defaclacl INTO v_seq FROM pg_default_acl d
    JOIN pg_roles r ON r.oid = d.defaclrole
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
   WHERE r.rolname = 'supabase_admin' AND n.nspname = 'public' AND d.defaclobjtype = 'S';
  ASSERT v_seq IS NOT NULL,
    'B: public has no default ACL for sequences created by supabase_admin - the same skipped block';

  -- C. the default actually applies: create a table the way supabase_admin creates
  --    one and read the privilege off it. Only possible where this role can act as
  --    supabase_admin; where it cannot, A and B above are the whole check and the
  --    skip is reported rather than hidden.
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_admin') THEN
    v_can := coalesce((SELECT rolsuper FROM pg_roles WHERE rolname = current_user), false)
             OR pg_has_role(current_user, 'supabase_admin', 'MEMBER');
  ELSE
    v_can := false;
  END IF;
  IF v_can THEN
    SET LOCAL ROLE supabase_admin;
    CREATE TABLE public.zz_default_privilege_probe (id int);
    RESET ROLE;
    SELECT has_table_privilege('anon', 'public.zz_default_privilege_probe', 'INSERT') INTO v_probe;
    ASSERT v_probe,
      'C: a table created by supabase_admin arrived without anon INSERT, so the default in A does not apply to new tables on this database';
    DROP TABLE public.zz_default_privilege_probe;
  ELSE
    RAISE NOTICE 'C: skipped - this role can neither act as supabase_admin nor create a table as it; A and B carry the check';
  END IF;

  -- D. the spatial tables carry anon writes, which is the state 1049b is written
  --    against. Without it that file's "nothing to revoke" route runs and its
  --    authority refusal is never reached.
  ASSERT has_table_privilege('anon', 'public.spatial_ref_sys', 'INSERT')
     AND has_table_privilege('anon', 'public.spatial_ref_sys', 'UPDATE')
     AND has_table_privilege('anon', 'public.spatial_ref_sys', 'DELETE'),
    'D: anon has no write on public.spatial_ref_sys on this database - the spatial tables were created without the anon writes production has, so 1049b takes its nothing-to-revoke route and its guard cannot fire';
  ASSERT has_table_privilege('anon', 'public.geometry_columns', 'INSERT')
     AND has_table_privilege('anon', 'public.geometry_columns', 'UPDATE')
     AND has_table_privilege('anon', 'public.geometry_columns', 'DELETE'),
    'D: anon has no write on public.geometry_columns on this database';
  ASSERT has_table_privilege('anon', 'public.geography_columns', 'INSERT')
     AND has_table_privilege('anon', 'public.geography_columns', 'UPDATE')
     AND has_table_privilege('anon', 'public.geography_columns', 'DELETE'),
    'D: anon has no write on public.geography_columns on this database';
END $$;

ROLLBACK;
