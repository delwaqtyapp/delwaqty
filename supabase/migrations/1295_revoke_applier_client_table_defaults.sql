-- 1295: revoke the applier's own table default, so a new table is not client-readable the moment it exists.
--
-- WHY THIS FILE EXISTS. The census of 2026-12-09 (docs/MIGRATION_NUMBERS.md, "The default-ACL census,
-- measured on production 2026-12-09") found 56 default-ACL table entries that grant a client role.
-- Forty-eight are `supabase_admin`'s, in `public`, `graphql` and `graphql_public`, and nothing this
-- repository can reach is able to revoke them - that wall is measured in 1294's header. The other
-- EIGHT are `postgres`'s, and they are ours:
--
--   public   -> authenticated: SELECT, REFERENCES, TRIGGER, MAINTAIN
--   storage  -> authenticated: SELECT, REFERENCES, TRIGGER, MAINTAIN
--
-- They were written by `000_baseline.sql:25345-25351` and nothing has taken them back. `SELECT` to
-- `authenticated` on every table the applier creates in `public` means the only thing between a new
-- table and a signed-in user reading it is whether somebody remembered to enable row level security.
-- Revoking the default turns "forgot RLS" from a silent read of customer data into a 42501 at the
-- first request, which is a failure somebody fixes instead of a leak nobody notices.
--
-- THE RULE THIS FILE MAKES, and it is the rule and not a preference: **every new table declares its
-- own grants in the migration that creates it.** Nothing is inherited from a table default any more. A
-- migration that creates a table and relies on the old default now produces a table no client can
-- reach, and its test goes red - that redness is this file working, not this file breaking.
--
-- WHY `postgres` IS NAMED AND NOT `current_user`, which is the defect that let the same rows survive
-- 906: 906 ran `ALTER DEFAULT PRIVILEGES FOR ROLE %I ... REVOKE ...` with `current_user`, then
-- asserted `v_after = 0` counting the same `pg_get_userbyid(d.defaclrole) = current_user` rows. An
-- assertion filtered by `current_user` cannot see a default held by another role, so it reported a
-- clean database while the rows it was meant to remove were still there. This file names the owner in
-- both the statement and the postcheck, and it refuses to pass if the acting role cannot act as that
-- owner - a 42501 here is the honest outcome, not a reason to fall back to `current_user`.
--
-- WHAT IT DOES NOT DO. It does not touch `supabase_admin`'s 48 rows; the postcheck counts every other
-- owner's rows before and after and refuses if the number moved. It does not change any grant on an
-- existing table - only the default that future tables would inherit. It does not revoke anything
-- from `anon`, which these defaults never granted to.
-- SCOPE, NAMED: this file and the detector it counts are table-scoped by nature. The revoke is `ON TABLES` only, and `client_granting_table_defaults()` filters `defaclobjtype = 'r'`, so the postcheck's "0 remain" means zero table rows. Neither covers sequences or functions.
-- GAP, NAMED: postgres's SEQUENCE and FUNCTION defaults are untouched; they are visible only through 1294's wide detector `client_granting_default_privileges()`. The sequence defaults are revoked by the follow-on migration (number assigned by the keeper), the function defaults by another after it.
--
-- WHAT THIS CHANGES FOR EXISTING TABLES: nothing. Every table in production already carries a
-- materialised ACL - 266 in `public` and 10 in `storage`, with `relacl` null on none of them, read
-- 2026-12-09 - because the default was expanded into each table's own ACL when that table was
-- created. The grants those tables carry live on the tables, and revoking the default does not reach
-- them. This file governs only tables created AFTER it runs. (That the ACL is materialised is the
-- deploy lane's measurement; how many of the 266 would have been unreadable had the default never
-- existed is the census's 56-before, 48-after, and the two numbers answer different questions.)
--
-- THE REDNESS TO EXPECT is therefore one table at a time, in the migration that creates it, and the
-- list is short enough to name each one. A red test on a table that already existed before this file
-- ran is NOT this file doing its job - it is a different defect, and should be read as one rather
-- than as the blast radius.
--
-- SAFE TO RE-RUN AT ITS OWN ENTRY, without relying on the runner. The pre-image table is created at
-- the top and is the only record of what was taken away, so it is dropped at entry ONLY when it holds
-- nothing. Dropping it unconditionally would be the obvious way to make a failed run leave no trace,
-- and it loses grants: measured on a fixture where a non-transactional run recorded 8 rows and then
-- revoked 4 before failing, an unconditional drop at entry re-recorded the 4 that were left, and the
-- rollback restored 4 - the other 4 were gone for good. With the conditional drop the original 8 stay
-- recorded, the re-run revokes what is left, and the rollback restores all 8.
--
-- HOW THE ROLLBACK IS PROVED, because a rollback that restores a grant wrongly reopens the hole in
-- the direction nobody looks: it is applied and the default is re-read, not inspected. The pre-image
-- this file records is replayed by `restore_client_granting_table_defaults`, and the test applies the
-- revoke and the restore in turn and compares the catalogue row set before and after, privilege by
-- privilege. The before and after figures are measured on a database built to the census's shape -
-- 56 client-granting rows, 8 under `postgres` - and the measurement is in the report that carried
-- this patch, not in this comment.
--
-- WHY THE NUMBER IS 1295, by the rule: tree top 1286, production's applied high-water 1285, and
-- 1287 to 1294 claimed by pushed files as of 2026-12-09 20:20 EET (1294 is this lane's guard). If a
-- pushed file holds 1295 by the time this is pushed, this file renumbers and says so here.
--
-- Predecessor: none
-- Not a predecessor: supabase/migrations/906_references_trigger_client_surface.sql (it tried this
-- revoke with `current_user` and its assert could not see the rows that survived; nothing is replaced
-- here, the rows are simply revoked by name). Depends on 1294 for the detector it postchecks with.

-- A failed run can leave this table behind. An empty leftover is junk and is dropped here; a
-- populated one is the rollback's only record of what was taken away and is kept. See the header for
-- the measurement that makes the unconditional version wrong.
DO $entry$
BEGIN
  -- Nested rather than one AND: on a database where the table does not exist yet, the subquery in a
  -- single expression is planned anyway and fails with "relation does not exist". Each statement in
  -- plpgsql is planned when it is first reached, so nesting keeps the read off the plan.
  IF to_regclass('public._1295_default_before') IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public._1295_default_before) THEN
      DROP TABLE public._1295_default_before;
    END IF;
  END IF;
END
$entry$;

CREATE TABLE IF NOT EXISTS public._1295_default_before (
  acl_owner      name    NOT NULL,
  schema_name    text    NOT NULL,
  grantee        text    NOT NULL,
  privilege_type text    NOT NULL,
  is_grantable   boolean NOT NULL,
  recorded_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (acl_owner, schema_name, grantee, privilege_type)
);

-- A record of what was taken away is not client data and must not be client-readable. The default
-- this file revokes is what would have granted access to it a moment ago, so it is revoked explicitly
-- and RLS is on with no policy.
REVOKE ALL ON TABLE public._1295_default_before FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE public._1295_default_before ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.revoke_client_granting_table_defaults(p_owner name)
RETURNS integer
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  r        record;
  v_count  integer := 0;
BEGIN
  IF p_owner IS NULL THEN
    RAISE EXCEPTION '1295: the owner is required; there is no default, because a revoke about the wrong role is worse than none'
      USING ERRCODE = '22023';
  END IF;

  -- REFUSE RATHER THAN PRETEND (added on main's 17:47 word). A schema-global default privilege
  -- (defaclnamespace = 0) is invisible to everything below: the pre-image INSERT joins
  -- pg_default_acl to pg_namespace, which is an inner join and therefore drops a row that names no
  -- schema, and the revoke is ALTER DEFAULT PRIVILEGES ... IN SCHEMA, which is schema-scoped by
  -- construction. Without this block the function returns a count and reports success having
  -- neither recorded nor revoked such a row. Measured on production 2026-12-10: 291 default-ACL
  -- rows, every one naming a schema, so there is none today and this refusal does not abort there.
  IF EXISTS (
    SELECT 1
      FROM pg_catalog.pg_default_acl d
      CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) a
     WHERE d.defaclobjtype = 'r'
       AND d.defaclnamespace = 0
       AND pg_catalog.pg_get_userbyid(d.defaclrole) = p_owner
       AND (a.grantee = 0 OR pg_catalog.pg_get_userbyid(a.grantee) IN ('anon', 'authenticated'))
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '0A000',
      MESSAGE = pg_catalog.format(
        '1295: refusing to report success - %I carries a schema-global client-granting default privilege, and this function can neither record nor revoke it: the pre-image join on pg_default_acl.defaclnamespace is an inner join, so a row naming no schema is dropped, and the revoke is ALTER DEFAULT PRIVILEGES ... IN SCHEMA, which cannot address a global row. Production carried no such row on 2026-12-10 (291 default-ACL rows, every one naming a schema), which is why this refusal is safe to ship.',
        p_owner),
      HINT = 'Revoke it by hand first, with no IN SCHEMA clause: ALTER DEFAULT PRIVILEGES FOR ROLE <owner> REVOKE <privilege> ON TABLES FROM <grantee>; then re-run this file. Do not edit this function to skip the check: the durable fix is to drive the revoke from pg_default_acl instead of from a schema list and to record a global row with a NULL schema, and until that lands this refusal is the only thing standing between a global default and a success message.';
  END IF;

  INSERT INTO public._1295_default_before (acl_owner, schema_name, grantee, privilege_type, is_grantable)
  SELECT p_owner,
         n.nspname,
         CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_catalog.pg_get_userbyid(a.grantee) END,
         a.privilege_type::text,
         a.is_grantable
    FROM pg_catalog.pg_default_acl d
    JOIN pg_catalog.pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) a
   WHERE d.defaclobjtype = 'r'
     AND pg_catalog.pg_get_userbyid(d.defaclrole) = p_owner
     AND (a.grantee = 0 OR pg_catalog.pg_get_userbyid(a.grantee) IN ('anon', 'authenticated'))
  ON CONFLICT DO NOTHING;

  FOR r IN SELECT * FROM public._1295_default_before WHERE acl_owner = p_owner ORDER BY 1, 2, 3, 4
  LOOP
    BEGIN
      EXECUTE pg_catalog.format(
        'ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA %I REVOKE %s ON TABLES FROM %s',
        p_owner, r.schema_name, r.privilege_type,
        CASE WHEN r.grantee = 'PUBLIC' THEN 'PUBLIC' ELSE pg_catalog.quote_ident(r.grantee) END);
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE EXCEPTION USING
        ERRCODE = '42501',
        MESSAGE = pg_catalog.format('1295: refusing to report success - the acting role cannot alter default privileges for %I, so %s in schema %I is still granted to %s', p_owner, r.privilege_type, r.schema_name, r.grantee),
        HINT = 'Run this file as a role that is a member of the owner named in the statement, or as a superuser. Do not replace the owner with current_user: that is the defect that let these rows survive 906, and it reports success while changing nothing.';
    END;
    v_count := v_count + 1;
  END LOOP;

  RETURN v_count;
END
$fn$;

CREATE OR REPLACE FUNCTION public.restore_client_granting_table_defaults(p_owner name)
RETURNS integer
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  r       record;
  v_count integer := 0;
BEGIN
  IF p_owner IS NULL THEN
    RAISE EXCEPTION '1295: the owner is required to restore a default'
      USING ERRCODE = '22023';
  END IF;

  FOR r IN SELECT * FROM public._1295_default_before WHERE acl_owner = p_owner ORDER BY 1, 2, 3, 4
  LOOP
    EXECUTE pg_catalog.format(
      'ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA %I GRANT %s ON TABLES TO %s%s',
      p_owner, r.schema_name, r.privilege_type,
      CASE WHEN r.grantee = 'PUBLIC' THEN 'PUBLIC' ELSE pg_catalog.quote_ident(r.grantee) END,
      CASE WHEN r.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
    v_count := v_count + 1;
  END LOOP;

  RETURN v_count;
END
$fn$;

REVOKE ALL ON FUNCTION public.revoke_client_granting_table_defaults(name) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.restore_client_granting_table_defaults(name) FROM PUBLIC, anon, authenticated, service_role;

DO $mig$
DECLARE
  v_other_before integer;
  v_other_after  integer;
  v_revoked      integer;
  v_remaining    integer;
  v_leak         boolean;
BEGIN
  SELECT count(*) INTO v_other_before
    FROM public.client_granting_table_defaults() d
   WHERE d.acl_owner <> 'postgres';

  v_revoked := public.revoke_client_granting_table_defaults('postgres');

  SELECT count(*) INTO v_remaining
    FROM public.client_granting_table_defaults() d
   WHERE d.acl_owner = 'postgres';
  IF v_remaining <> 0 THEN
    RAISE EXCEPTION '1295: % client-granting default row(s) under postgres survived the revoke', v_remaining;
  END IF;

  SELECT count(*) INTO v_other_after
    FROM public.client_granting_table_defaults() d
   WHERE d.acl_owner <> 'postgres';
  IF v_other_after <> v_other_before THEN
    RAISE EXCEPTION '1295: the revoke changed another owner''s rows, % before and % after', v_other_before, v_other_after;
  END IF;

  -- The property this file exists for, asserted on a real table rather than argued: a table created
  -- now, by the applier, in public, is not readable, writable or referenceable by a client role.
  CREATE TABLE public._1295_probe (x integer);
  SELECT bool_or(has_table_privilege('authenticated', 'public._1295_probe', p)
              OR has_table_privilege('anon', 'public._1295_probe', p))
    INTO v_leak
    FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) p;
  DROP TABLE public._1295_probe;
  IF coalesce(v_leak, false) THEN
    RAISE EXCEPTION '1295: a table created after the revoke still carries a client grant, so the default is still in force';
  END IF;

  RAISE NOTICE '1295: revoked % default row(s) for postgres, 0 remain, % row(s) under other owners unchanged, and a table created now carries no client grant', v_revoked, v_other_after;
END
$mig$;
