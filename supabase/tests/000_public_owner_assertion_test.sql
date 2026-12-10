-- 000: no table in public is owned by supabase_admin, except the one PostGIS table.
--
-- WHY THIS IS AN ASSERTION AND NOT A MIGRATION. Migration 1309 pins the default privileges in
-- public: it refuses when a default that would make the NEXT table writable by a client role
-- appears or changes. It cannot see a table created beneath an unchanged default, and that is
-- the shape the hole would take - a migration creates a table in public, supabase_admin owns it
-- through the applier's role, and the default grants anon INSERT, UPDATE, DELETE and TRUNCATE
-- with nothing in the tree saying so. This test is the half that catches that, with no human
-- reading a diff.
--
-- MEASURED, production bttnlkmwhorjamzemwda, 2026-12-10, read-only, and this file was RUN there
-- on that date: 266 ordinary tables in public, 265 owned by postgres, and exactly one owned by
-- supabase_admin - spatial_ref_sys, installed by postgis 3.3.7, 8,500 rows, no RLS, ACL
-- arwdDxtm to anon and authenticated. Nothing we hold can revoke it: postgres is not a member
-- of supabase_admin and not a superuser, so table REVOKE, RLS and ALTER DEFAULT PRIVILEGES all
-- fail 42501. It is a Supabase support action, and it is the one table exception this test names.
--
-- AND TWO RELATIONS THAT ARE NOT TABLES: public.geography_columns and public.geometry_columns,
-- both views, both owned by supabase_admin, both members of the postgis extension. The first
-- version of this file required that no sequence, view or materialized view be owned by
-- supabase_admin and production failed it - correctly, because the clause had no exception for
-- what an extension installs. So for those relkinds the rule is extension membership, not a
-- second list of names: whatever an installed extension legitimately owns is accepted, and a
-- hand-made object is not. A name list would go stale the moment an extension was upgraded.
--
-- THE ASSERTION IS ON THE EXCEPTION, NOT ON A COUNT. "Only spatial_ref_sys may be
-- supabase_admin-owned" fails the moment a second appears. "The count is 1" passes when one
-- appears and another is dropped, which is the wrong answer at the wrong time.
--
-- PLAIN SQL, NO pgTAP, ON PURPOSE. It has to run where the risk is, and that is production,
-- over an ordinary psql connection, with nothing installed to make it go. pgtap is created by
-- the CI step, not by this repository, and no one has established that production carries it;
-- a test that cannot run where the risk is would be a test of the test. psql exit status is
-- the gate: 0 when the assertions held, non-zero when one failed, and the last row says which
-- of the two it was.
--
-- THE ROLE MAY NOT EXIST, AND THAT IS A SKIP, NOT A PASS. Nothing in this tree creates
-- supabase_admin: 000_baseline grants to it inside blocks that swallow undefined_object. On a
-- database built from the migrations alone the role is absent, ownership by it is impossible,
-- and every assertion below would pass without testing anything - the exact defect shape that
-- makes a green board worthless. So when the role is absent the file says UNPROVEN in words
-- and asserts nothing. A pass is a claim; a skip is honest. It has teeth on production and on
-- any Supabase-shaped copy that carries the role, and that is where it should be run.
--
-- WHAT IT DOES NOT DO. The exception is by NAME, so a table deliberately named
-- spatial_ref_sys and owned by supabase_admin would pass the first assertion; the second
-- narrows that by requiring PostGIS to be installed whenever the name is present. The third
-- assertion accepts any sequence, view or materialized view an installed extension owns and
-- fails a hand-made one. It reads ownership and the catalog, not privileges: a postgres-owned
-- table granted to anon is 1309's subject, not this file's.

-- ON_ERROR_STOP TRAVELS WITH THE FILE, NOT WITH THE CALLER. CI supplies it; a person running
-- this by hand on production at night does not, and without it a failed assertion prints its
-- error, psql carries on to the last line, and that line says ENFORCED. A check that prints its
-- own success after its own failure is worse than no check. This is a psql meta-command, so it
-- takes effect for `psql -f`; the last line also refuses to claim anything unless the block above
-- reached its end, which covers the same hole if this line is ever stripped.
\set ON_ERROR_STOP on

DO $public_owner_assertion$
DECLARE
  v_has_role boolean;
  v_bad      text;
  v_kind     text;
  v_srs      boolean;
  v_postgis  boolean;
  v_tables   integer;
BEGIN
  SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_admin') INTO v_has_role;

  IF NOT v_has_role THEN
    RAISE NOTICE 'SKIP (UNPROVEN): role supabase_admin does not exist on this database, so ownership by it cannot occur here and none of these three assertions proves anything. This is not a pass. Run this file against a database that has the role; production does.';
    PERFORM set_config('zz000.public_owner_assertion', 'skip', false);
    RETURN;
  END IF;

  -- 1 of 3: no table in public owned by supabase_admin, except spatial_ref_sys.
  SELECT string_agg(format('%s (owner %s, acl %s)',
                           c.relname, pg_get_userbyid(c.relowner),
                           coalesce(array_to_string(c.relacl, ' '), 'NULL')),
                    ', ' ORDER BY c.relname)
    INTO v_bad
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND c.relkind IN ('r', 'p')
     AND pg_get_userbyid(c.relowner) = 'supabase_admin'
     AND c.relname <> 'spatial_ref_sys';

  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'public owner assertion 1 of 3 failed: table(s) in public owned by supabase_admin other than spatial_ref_sys: %', v_bad;
  END IF;

  -- 2 of 3: the exception is PostGIS's own table, or the name is not there at all.
  SELECT EXISTS (SELECT 1 FROM pg_class c
                   JOIN pg_namespace n ON n.oid = c.relnamespace
                  WHERE n.nspname = 'public' AND c.relname = 'spatial_ref_sys') INTO v_srs;
  SELECT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'postgis') INTO v_postgis;

  IF v_srs AND NOT v_postgis THEN
    RAISE EXCEPTION 'public owner assertion 2 of 3 failed: public.spatial_ref_sys exists but postgis is not installed, so the named exception is not PostGIS''s own table and the first assertion no longer means what it says';
  END IF;

  -- 3 of 3: a sequence, view or materialized view owned by supabase_admin that is NOT a member
  -- of an installed extension. Membership comes from pg_depend, not from a list of names: postgis
  -- owns geography_columns and geometry_columns on production and either may change at upgrade,
  -- while a view somebody creates by hand is not an extension member and fails here.
  SELECT string_agg(format('%s (%s, owner %s)', c.relname, c.relkind,
                           pg_get_userbyid(c.relowner)), ', ' ORDER BY c.relname)
    INTO v_kind
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND c.relkind IN ('S', 'v', 'm')
     AND pg_get_userbyid(c.relowner) = 'supabase_admin'
     AND NOT EXISTS (SELECT 1 FROM pg_depend d
                      WHERE d.classid = 'pg_class'::regclass
                        AND d.objid = c.oid
                        AND d.deptype = 'e');

  IF v_kind IS NOT NULL THEN
    RAISE EXCEPTION 'public owner assertion 3 of 3 failed: sequence, view or materialized view in public owned by supabase_admin that is not a member of an installed extension: %', v_kind;
  END IF;

  SELECT count(*) INTO v_tables
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p');

  RAISE NOTICE 'OK: 3 of 3 public owner assertions held on a database that has the role (% ordinary tables in public, exception spatial_ref_sys present: %).', v_tables, v_srs;
  PERFORM set_config('zz000.public_owner_assertion', 'ok', false);
END
$public_owner_assertion$;

-- The last line may only claim what the block above actually did. It reads the marker the block
-- sets on its last statement, not the presence of the role: a run that failed an assertion never
-- reaches the marker, so it can never print ENFORCED, whether or not ON_ERROR_STOP was in force.
SELECT CASE coalesce(current_setting('zz000.public_owner_assertion', true), '')
         WHEN 'ok'   THEN 'ENFORCED: 3 of 3 public owner assertions held'
         WHEN 'skip' THEN 'UNPROVEN: role supabase_admin is absent, nothing was asserted'
         ELSE 'NOT ENFORCED: the assertion block did not reach its end, so an assertion above failed or the block never ran. If you are reading this line, psql ran without ON_ERROR_STOP and the exit status is not the gate.'
       END AS result;
