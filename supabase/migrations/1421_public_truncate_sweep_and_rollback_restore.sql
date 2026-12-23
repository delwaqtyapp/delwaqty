-- 1421 - sweep TRUNCATE through a helper that records what it actually took, PUBLIC included, and give
-- the rollback a way to put a PUBLIC-derived grant back.
--
-- WHAT WAS WRONG IN 1419. 1419's sweep revokes TRUNCATE FROM PUBLIC first and then from anon and
-- authenticated, and it writes a log row only for a named role whose privilege the catalogue confirms is
-- gone. The PUBLIC revoke had no row of its own. 1419's rollback re-grants from that table, so a
-- TRUNCATE that arrived through PUBLIC was taken and unrecorded, and the rollback's promise to restore
-- exactly what was taken held only for the named roles.
--
-- WHY IT IS UNREACHABLE IN PRACTICE, AND WHY THAT IS THE REASON TO FIX IT. No tree we hold carries a
-- GRANT TRUNCATE ... TO PUBLIC anywhere: the client TRUNCATE grants in this repository are the named-role
-- ones 344_cashier_pro_table_grants.sql writes and supabase_admin's default privileges, which name roles.
-- So the branch was never taken by any database we can see. A path that cannot be reached is not found by
-- testing; it is found by reading, and then by whoever needs the rollback at the moment they need it.
--
-- WHY A NEW MIGRATION RATHER THAN AN EDIT TO 1419. 1419 is on master. The applier records a version, its
-- statements and its name in supabase_migrations.schema_migrations, which has no checksum column, and
-- apply mode refuses an already-recorded version without comparing the file to what ran. An in-place edit
-- is therefore invisible to every database that already applied the old text: it keeps the unlogged
-- revoke forever and nobody is told. 1419 stays exactly as master carries it and the correction arrives
-- here.
--
-- WHY A SECOND SWEEP AND NOT ONLY THE HELPERS. The sweep is what runs, so the sweep is what has to move.
-- On a database that has not applied 1419, 1419 applies first and this file re-sweeps a schema 1419 has
-- already swept: it finds nothing and records nothing. On a database that already ran 1419's sweep, the
-- grants it took are gone and recorded; this sweep finds nothing new, and anything that survived because
-- 1419 could not take it - or that arrived since - is taken and recorded now. In both cases the outcome
-- is the catalogue's, never the file's intention.
--
-- HOW THIS COMPOSES WITH 1419's ROLLBACK. Both rollbacks read the same table, so this migration adds a
-- column naming the sweep that wrote a row: swept_by, defaulting to '1419' for the rows already there,
-- '1421' for rows written here. 1421's rollback re-grants and deletes only its own rows, then drops the
-- three functions and the column. 1419's rollback is unchanged - it re-grants whatever rows remain and
-- drops the table. Rolled back in the applier's reverse order, 1421 first and then 1419, each restores
-- exactly what its own sweep took. Rolled back in the other order, 1419's rollback re-grants 1421's rows
-- too and drops the table: the grants come back, but 1421's functions are left behind, so the reverse
-- order is the supported one and this paragraph is why.
--
-- THE FUNCTIONS ARE NOT FOR CLIENTS. They run DDL. Every one of them is revoked from PUBLIC, anon and
-- authenticated below, and each pins search_path the way pos_money_row_client_guard does in 1419.

DO $require$
BEGIN
  IF to_regclass('public.acl_truncate_revocations') IS NULL THEN
    RAISE EXCEPTION '1421 requires 1419: public.acl_truncate_revocations does not exist'
      USING ERRCODE = '42P01';
  END IF;
END
$require$;

ALTER TABLE public.acl_truncate_revocations
  ADD COLUMN IF NOT EXISTS swept_by text NOT NULL DEFAULT '1419';

COMMENT ON COLUMN public.acl_truncate_revocations.swept_by IS
  '1421: which sweep wrote this row. 1419 for rows 1419 wrote, 1421 for rows this migration wrote. Each rollback restores and deletes only its own.';

CREATE OR REPLACE FUNCTION public._acl_truncate_revoke(p_schema text, p_table text, p_grantee text, p_swept_by text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $revoke$
DECLARE
  v_rel oid;
BEGIN
  v_rel := format('%I.%I', p_schema, p_table)::regclass;

  IF p_grantee = 'PUBLIC' THEN
    -- grantee 0 is PUBLIC in an aclitem, and a NULL relacl is a table with no explicit grants at all,
    -- which aclexplode turns into no rows rather than into an error.
    IF NOT EXISTS (SELECT 1
                     FROM pg_catalog.aclexplode(
                            (SELECT relacl FROM pg_catalog.pg_class WHERE oid = v_rel)) a
                    WHERE a.grantee = 0 AND a.privilege_type = 'TRUNCATE') THEN
      RETURN false;                    -- never held it through PUBLIC; nothing to take, nothing to log
    END IF;
    EXECUTE format('REVOKE TRUNCATE ON TABLE %I.%I FROM PUBLIC', p_schema, p_table);
    IF EXISTS (SELECT 1
                 FROM pg_catalog.aclexplode(
                        (SELECT relacl FROM pg_catalog.pg_class WHERE oid = v_rel)) a
                WHERE a.grantee = 0 AND a.privilege_type = 'TRUNCATE') THEN
      RAISE WARNING '1421: PUBLIC still holds TRUNCATE on %.% after the REVOKE and is not logged', p_schema, p_table;
      RETURN false;
    END IF;
  ELSE
    IF NOT pg_catalog.has_table_privilege(p_grantee, v_rel, 'TRUNCATE') THEN
      RETURN false;                    -- never held it; nothing to take and nothing to log
    END IF;
    EXECUTE format('REVOKE TRUNCATE ON TABLE %I.%I FROM %I', p_schema, p_table, p_grantee);
    IF pg_catalog.has_table_privilege(p_grantee, v_rel, 'TRUNCATE') THEN
      RAISE WARNING '1421: % still holds TRUNCATE on %.% after the REVOKE and is not logged', p_grantee, p_schema, p_table;
      RETURN false;
    END IF;
  END IF;

  -- Reached only when the catalogue above says the privilege is gone, so the row records an outcome.
  INSERT INTO public.acl_truncate_revocations (schema_name, table_name, grantee, swept_by)
       VALUES (p_schema, p_table, p_grantee, p_swept_by)
  ON CONFLICT (schema_name, table_name, grantee) DO NOTHING;
  RETURN true;
END
$revoke$;

COMMENT ON FUNCTION public._acl_truncate_revoke(text, text, text, text) IS
  '1421: revoke TRUNCATE from one grantee and record it under the sweep that took it, or record nothing and warn if the catalogue says the privilege survived. Returns true only when a row was written.';

CREATE OR REPLACE FUNCTION public._acl_truncate_restore(p_schema text, p_table text, p_grantee text)
RETURNS void
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $restore$
BEGIN
  -- `TO PUBLIC` is a keyword form rather than a role name, so it cannot go through %I and a role
  -- literally called PUBLIC is a different thing that this platform does not have.
  IF p_grantee = 'PUBLIC' THEN
    EXECUTE format('GRANT TRUNCATE ON TABLE %I.%I TO PUBLIC', p_schema, p_table);
  ELSE
    EXECUTE format('GRANT TRUNCATE ON TABLE %I.%I TO %I', p_schema, p_table, p_grantee);
  END IF;
END
$restore$;

COMMENT ON FUNCTION public._acl_truncate_restore(text, text, text) IS
  '1421: put back one TRUNCATE grant a sweep took, including a PUBLIC-derived one. The rollbacks call this per row of acl_truncate_revocations.';

CREATE OR REPLACE FUNCTION public._acl_truncate_sweep(p_swept_by text)
RETURNS integer
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $sweep$
DECLARE
  r         record;
  v_n       integer := 0;
  v_grantee text;
BEGIN
  FOR r IN
    SELECT n.nspname AS sch,
           c.relname AS tbl,
           c.oid     AS rel
      FROM pg_catalog.pg_class c
      JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
     WHERE c.relkind IN ('r', 'p')
       AND n.nspname = 'public'
       -- The same exclusion 1419's sweep carries, for the same reason: spatial_ref_sys is PostGIS's
       -- table, owned by the extension's role, and a REVOKE on a table this session does not own warns
       -- and changes nothing.
       AND c.relname <> 'spatial_ref_sys'
       AND (pg_catalog.has_table_privilege('anon', c.oid, 'TRUNCATE')
         OR pg_catalog.has_table_privilege('authenticated', c.oid, 'TRUNCATE'))
     ORDER BY c.relname
  LOOP
    IF public._acl_truncate_revoke(r.sch, r.tbl, 'PUBLIC', p_swept_by) THEN
      v_n := v_n + 1;
    END IF;

    FOREACH v_grantee IN ARRAY ARRAY['anon', 'authenticated']
    LOOP
      CONTINUE WHEN NOT pg_catalog.has_table_privilege(v_grantee, r.rel, 'TRUNCATE');
      IF public._acl_truncate_revoke(r.sch, r.tbl, v_grantee, p_swept_by) THEN
        v_n := v_n + 1;
      END IF;
    END LOOP;
  END LOOP;

  RETURN v_n;
END
$sweep$;

COMMENT ON FUNCTION public._acl_truncate_sweep(text) IS
  '1421: sweep every table in public for client TRUNCATE and record each grant it actually takes under the sweep name given. Returns the number of rows written.';

REVOKE ALL ON FUNCTION public._acl_truncate_revoke(text, text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._acl_truncate_revoke(text, text, text, text) FROM anon;
REVOKE ALL ON FUNCTION public._acl_truncate_revoke(text, text, text, text) FROM authenticated;
REVOKE ALL ON FUNCTION public._acl_truncate_restore(text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._acl_truncate_restore(text, text, text) FROM anon;
REVOKE ALL ON FUNCTION public._acl_truncate_restore(text, text, text) FROM authenticated;
REVOKE ALL ON FUNCTION public._acl_truncate_sweep(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._acl_truncate_sweep(text) FROM anon;
REVOKE ALL ON FUNCTION public._acl_truncate_sweep(text) FROM authenticated;

DO $run$
DECLARE
  v_n integer;
BEGIN
  v_n := public._acl_truncate_sweep('1421');
  RAISE NOTICE '1421: re-swept public and recorded % (table, grantee) pair(s) that 1419 left behind', v_n;
END
$run$;
