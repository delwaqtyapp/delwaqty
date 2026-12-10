-- 1313_public_default_acl_client_writes.sql
--
-- WHAT THIS FILE IS. A guard, not a fix. It refuses, by name, when public's DEFAULT
-- privileges would hand a client role a write on the next table or sequence created there.
-- It creates one function and nothing else, and it changes no default.
--
-- WHAT IT DOES NOT DO, SAID PLAINLY SO NOBODY READS IT AS THE FIX. It notices the default
-- moving. It does not notice an object created beneath an unchanged default: a migration
-- that creates a table in public under today's supabase_admin defaults changes nothing in
-- pg_default_acl, so this guard stays silent while the table is born writable. The control
-- for that is a chain-level assertion on the built database (no table in public owned by
-- supabase_admin except spatial_ref_sys) and a review-time rule on the file that creates it.
-- This file is the third thing, not the first two.
--
-- WHY IT IS NEEDED, MEASURED. The default-ACL census read from production
-- bttnlkmwhorjamzemwda on 2026-12-09 at 18:04:06Z (291 rows, kept at
-- /downloads/default-acl-census-2026-12-09-5b028025.txt) says that in public, for role
-- supabase_admin, a NEW TABLE is granted to anon and to authenticated each of
--   DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE
-- and a NEW SEQUENCE is granted SELECT, UPDATE and USAGE to the same two roles. UPDATE on a
-- sequence is nextval and setval: a client-writable counter, not a read.
--
-- THE FOUR STALE PLACES THIS FILE EXISTS BECAUSE OF. Each of them states the residue as
-- REFERENCES and TRIGGER, two privileges of the eight, and none of them names a write:
--   supabase/migrations/906_references_trigger_client_surface.sql:139, :152, :574, :591, :651
--   supabase/migrations/1236_references_trigger_client_surface.sql:199, :212, :643, :660, :720
--   docs/SECURITY.md:40
-- Those line numbers are the nspname predicates of the two sweeps; 906:651 and 1236:720 add
-- graphql and graphql_public to the list. The sweeps revoke what they name, the document
-- records what they revoke, and INSERT, UPDATE, DELETE and TRUNCATE have never been named in
-- either. That is why this is a new number rather than a widening of 1236.
--
-- WHY A REFUSAL AND NOT A REVOKE. Measured and recorded at docs/SECURITY.md:40: ALTER DEFAULT
-- PRIVILEGES FOR ROLE supabase_admin ... REVOKE fails with SQLSTATE 42501, permission denied
-- to change default privileges, and the row count stayed at 4 in public, graphql,
-- graphql_public and supabase_functions. postgres is not a member of supabase_admin
-- (pg_has_role = false; supabase_admin is the only superuser in the image), and the applier
-- cannot connect as supabase_admin. So nothing reachable from this repository can alter those
-- defaults, and the only honest remedy at apply time is to say so loudly.
--
-- WHAT THE WIDENED CENSUS FOUND ON PRODUCTION, AND WHO READ IT. The predicate above now covers
-- global defaults, and the first read of production through it returned 83 rows, every one in
-- schema public and NONE with schema '*': 48 granted by supabase_admin (the tolerated set below),
-- 35 by postgres, exactly one of which is a client grantee holding a write privilege - the
-- public sequence default granting UPDATE to authenticated, which 1309 revokes. No table write
-- privilege reaches anon or authenticated from the postgres grantor, and no row anywhere has
-- grantee PUBLIC. So the inner join that dropped globals hid nothing on this database, and the
-- finding is about the method rather than this instance: the census of 2026-12-09 that the pinned
-- set was built from used the same inner join, so "nothing else is in pg_default_acl" was never
-- established for globals. The widening stays because an environment created tomorrow can carry a
-- global default and this guard would not have seen it.
--
-- THAT READ WAS NOT MADE HERE. It was taken on production on 2026-12-10 by the lane that holds
-- the production connection and reported to this one; the query is the one in this file's own
-- predicate shape, run with LEFT JOIN and defaclnamespace = 0 included. Recorded with its date so
-- the next reader knows what this file was checked against rather than inferring that it was.

-- WHAT THE EXPECTED SET IS, AND WHY IT IS A LITERAL. The four table privileges and the one
-- sequence privilege above, for owner supabase_admin, grantees anon and authenticated, are
-- the state measured on 2026-12-09. This file pins exactly that set: a row inside it is
-- reported by the census and tolerated, a row outside it is a refusal. The point is the
-- second kind - a default that appears later, from a role that should not carry one, or a
-- privilege nobody has written down. Asserting "no write to a client role" instead would
-- refuse every apply in production from the day it landed, which is a wall and not a guard.
--
-- WHAT IT DOES NOT DO. It does not close the present: any public table or sequence that
-- supabase_admin has already created carries those grants, and closing that is a separate
-- file with its own census. It does not touch existing objects, and it does not change a
-- default.
--
-- Rollback: supabase/rollback/1313_public_default_acl_client_writes_rollback.sql drops both
-- functions. It restores no body, because this file defines no object that existed before it.

-- The rows that are NOT the measured state. Empty means nothing has moved.
--
-- ORDER: 1309 APPLIES BEFORE THIS FILE, AND THIS FILE'S PINNED SET IS CORRECT ONLY AFTER IT.
-- 1313's expected set was built from this repository's sweeps and then run against production for
-- the first time on 2026-12-10, which found one write entry the tree does not show: the
-- postgres-grantor sequence default in public granted UPDATE to authenticated, which is setval().
-- That row is now revoked by 1309 rather than tolerated here, because it is the one default this
-- repository can actually change - the supabase_admin rows this file pins are the ones nothing we
-- hold can alter (42501). If this file runs before 1309 in a chain, it refuses on that row, and
-- that refusal is correct: it means the chain is out of order.
CREATE OR REPLACE FUNCTION public._1313_unexpected_default_writes()
RETURNS TABLE (
  schema_name text,
  object_kind text,
  acl_owner   text,
  grantee     text,
  privilege   text
)
LANGUAGE sql
STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $f$
  -- THE JOIN IS LEFT AND THE PREDICATE NAMES THE GLOBAL CASE, and that is the whole of the fix
  -- for the blind spot this function shipped with. A default with defaclnamespace = 0 applies to
  -- every schema, public included, so a global default granting a client role a write on new
  -- tables is exactly the case this guard exists for - and an inner join to pg_namespace drops
  -- it silently, because oid 0 is not a schema. The guard then reported clean on its own worst
  -- case. The schema column reads '*' for a global row so a refusal can say which kind it found.
  SELECT coalesce(n.nspname, '*'),
         CASE d.defaclobjtype WHEN 'r' THEN 'table' WHEN 'S' THEN 'sequence' END,
         pg_get_userbyid(d.defaclrole),
         CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
         a.privilege_type
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) a
   WHERE (d.defaclnamespace = 0 OR n.nspname = 'public')
     AND d.defaclobjtype IN ('r', 'S')
     -- aclexplode reports PUBLIC as grantee 0 and no role has oid 0, so a join to pg_roles
     -- would drop it silently. It is named here instead.
     AND (a.grantee = 0 OR pg_get_userbyid(a.grantee) IN ('anon', 'authenticated'))
     AND a.privilege_type IN ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE')
     -- The measured set, written out: four table privileges and one sequence privilege, for
     -- owner supabase_admin, grantee anon or authenticated. Anything else is the finding.
     AND NOT (
           pg_get_userbyid(d.defaclrole) = 'supabase_admin'
           AND pg_get_userbyid(a.grantee) IN ('anon', 'authenticated')
           AND (   (d.defaclobjtype = 'r'
                    AND a.privilege_type IN ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE'))
                OR (d.defaclobjtype = 'S' AND a.privilege_type = 'UPDATE'))
         )
$f$;

REVOKE ALL ON FUNCTION public._1313_unexpected_default_writes() FROM PUBLIC;
DO $revoke$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public._1313_unexpected_default_writes() FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public._1313_unexpected_default_writes() FROM authenticated';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public._1313_unexpected_default_writes() FROM service_role';
  END IF;
END
$revoke$;

-- The refusal. Separate from the query so a test can call it and read the message, which is
-- the only way to prove a guard names what it found instead of asserting that it exists.
CREATE OR REPLACE FUNCTION public._1313_assert_no_unexpected_default_writes()
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $f$
DECLARE
  v_rows   text;
  v_counts text;
BEGIN
  SELECT string_agg(format('%s %s: owner %s grants %s to %s',
                           object_kind, schema_name, acl_owner, privilege, grantee),
                    E'\n' ORDER BY acl_owner, object_kind, grantee, privilege)
    INTO v_rows
    FROM public._1313_unexpected_default_writes();
  IF v_rows IS NOT NULL THEN
    -- The size of what is already there, per offending owner. A refusal that names the row
    -- and not the scale is a page; one that says "owner supabase_admin already owns 0
    -- relations in public" tells the operator they are looking at a nuisance, and a count in
    -- the hundreds tells them it is a hole.
    SELECT string_agg(format('owner %s already owns %s relation(s) in public',
                             o.acl_owner, x.owned), E'\n')
      INTO v_counts
      FROM (SELECT DISTINCT acl_owner FROM public._1313_unexpected_default_writes()) o
      CROSS JOIN LATERAL (
        SELECT count(*) AS owned
          FROM pg_class c
          JOIN pg_namespace n ON n.oid = c.relnamespace
         WHERE n.nspname = 'public'
           AND c.relkind IN ('r', 'p', 'S', 'v', 'm')
           AND pg_get_userbyid(c.relowner) = o.acl_owner
      ) x;
    RAISE EXCEPTION
      -- RAISE substitutes at a bare %, and %% is a literal percent, so a run of placeholders
      -- in a row is read as escapes rather than arguments. One placeholder, one argument:
      -- the first draft used %s, which plpgsql reads as a bare % followed by a literal s, and
      -- the message came out as "stable public" and "to anons".
      'REFUSED_1313: public default privileges grant a client role a write this file does not recognise, so the next object created in public would be writable by it. Nothing reachable from this repository can change supabase_admin''s defaults (42501, measured at docs/SECURITY.md:40). Create the object as postgres, or revoke on the object in the same file that creates it. Offending default(s): %',
      E'\n' || v_rows || E'\n' || v_counts
      USING ERRCODE = '42501';
  END IF;
END
$f$;

REVOKE ALL ON FUNCTION public._1313_assert_no_unexpected_default_writes() FROM PUBLIC;
DO $revoke$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public._1313_assert_no_unexpected_default_writes() FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public._1313_assert_no_unexpected_default_writes() FROM authenticated';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public._1313_assert_no_unexpected_default_writes() FROM service_role';
  END IF;
END
$revoke$;

-- Run it now, on this database, before anything else in this transaction is allowed to matter.
DO $guard$
BEGIN
  PERFORM public._1313_assert_no_unexpected_default_writes();
END
$guard$;

-- What exists afterwards is what this file meant, or it fails here.
DO $post$
DECLARE
  v_missing text;
BEGIN
  SELECT string_agg(f, ', ') INTO v_missing
    FROM unnest(ARRAY['public._1313_unexpected_default_writes()',
                      'public._1313_assert_no_unexpected_default_writes()']) f
   WHERE to_regprocedure(f) IS NULL;
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'REFUSED_1313: the postcheck cannot find % after the file ran', v_missing;
  END IF;

  IF EXISTS (
    SELECT 1 FROM unnest(ARRAY['anon', 'authenticated']) r
     WHERE EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r)
       AND has_function_privilege(r, 'public._1313_unexpected_default_writes()', 'EXECUTE')
  ) THEN
    RAISE EXCEPTION 'REFUSED_1313: a client role still holds EXECUTE on the census function';
  END IF;

  IF EXISTS (
    SELECT 1 FROM unnest(ARRAY['anon', 'authenticated']) r
     WHERE EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r)
       AND has_function_privilege(r, 'public._1313_assert_no_unexpected_default_writes()', 'EXECUTE')
  ) THEN
    RAISE EXCEPTION 'REFUSED_1313: a client role still holds EXECUTE on the refusal function';
  END IF;
END
$post$;
