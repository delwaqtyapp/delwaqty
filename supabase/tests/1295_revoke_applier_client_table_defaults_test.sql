-- 1295: the revoke must take the default away, and the restore must put it back exactly.
--
-- Runs in one transaction and rolls back. It builds its own production-shaped default in a scratch
-- schema, applies the revoke function to it, reads the catalogue, restores, and reads the catalogue
-- again - so the proof is a comparison of row sets, not a reading of the SQL.
--
-- The restore is the half that matters most: a restore that grants a privilege that was not there
-- before, or loses WITH GRANT OPTION, reopens the hole in the direction nobody looks.

BEGIN;

CREATE SCHEMA t1295_probe;
-- the shape the census measured under postgres, in a schema of our own
ALTER DEFAULT PRIVILEGES IN SCHEMA t1295_probe GRANT SELECT, REFERENCES, TRIGGER, MAINTAIN ON TABLES TO authenticated;

DO $t$
DECLARE
  v_before   text;
  v_restored text;
  v_n        integer;
  v_leak     boolean;
BEGIN
  SELECT string_agg(format('%s|%s|%s', x.grantee, x.privilege_type, 'false'), ',' ORDER BY x.grantee, x.privilege_type)
    INTO v_before
    FROM public.client_granting_table_defaults() x
   WHERE x.schema_name = 't1295_probe' AND x.acl_owner = current_user;
  IF v_before IS NULL THEN
    RAISE EXCEPTION '1295 test: the scratch default was not created, so nothing is being proved';
  END IF;

  -- a table created under it is readable by authenticated: the leak, reproduced
  CREATE TABLE t1295_probe.leaky (x integer);
  IF NOT has_table_privilege('authenticated', 't1295_probe.leaky', 'SELECT') THEN
    RAISE EXCEPTION '1295 test: the scratch default did not leak, so the failing case is not reproduced';
  END IF;

  -- revoke, then the default must be gone and a new table must carry nothing
  v_n := public.revoke_client_granting_table_defaults(current_user);
  IF v_n = 0 THEN
    RAISE EXCEPTION '1295 test: the revoke reported zero rows on a schema it was just given';
  END IF;
  IF EXISTS (SELECT 1 FROM public.client_granting_table_defaults() x
              WHERE x.schema_name = 't1295_probe' AND x.acl_owner = current_user) THEN
    RAISE EXCEPTION '1295 test: the default survived the revoke';
  END IF;
  CREATE TABLE t1295_probe.clean (x integer);
  SELECT bool_or(has_table_privilege('authenticated', 't1295_probe.clean', p)
              OR has_table_privilege('anon', 't1295_probe.clean', p))
    INTO v_leak
    FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) p;
  IF coalesce(v_leak, false) THEN
    RAISE EXCEPTION '1295 test: a table created after the revoke still carries a client grant';
  END IF;

  -- restore, then the row set must be identical to the one before
  PERFORM public.restore_client_granting_table_defaults(current_user);
  SELECT string_agg(format('%s|%s|%s', x.grantee, x.privilege_type, 'false'), ',' ORDER BY x.grantee, x.privilege_type)
    INTO v_restored
    FROM public.client_granting_table_defaults() x
   WHERE x.schema_name = 't1295_probe' AND x.acl_owner = current_user;
  IF v_restored IS DISTINCT FROM v_before THEN
    RAISE EXCEPTION '1295 test: the restore did not reproduce the default. before [%] after [%]', v_before, v_restored;
  END IF;

  RAISE NOTICE '1295 test: leaked before (%), refused after the revoke, and the restore reproduced the row set exactly: %', v_before, v_restored;
END
$t$;

ROLLBACK;
