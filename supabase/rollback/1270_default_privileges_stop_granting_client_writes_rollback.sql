-- 1270_default_privileges_stop_granting_client_writes_rollback.sql
-- Puts back exactly what 1270 took, and nothing more.
--
-- It restores the (role, grantee, privilege) rows 1270 recorded in
-- public._1270_default_acl_before, not the rows a baseline file intended. They are not the same
-- set: on the chain this was proved on, the postgres role held no client write defaults while
-- supabase_admin held authenticated=arwdDxt; on production the postgres role holds
-- authenticated=rxtm and no anon at all. Re-running 000_baseline's grants would hand roles
-- defaults they never had - a new security change dressed as a restore.
--
-- What the undo costs: every table created in public by postgres or supabase_admin after this
-- rollback is write-open to whichever client roles are recorded here, which is the state 1270
-- exists to end. This file is for a bad apply, not for a preference.

DO $restore$
DECLARE
  v_sql text;
BEGIN
  IF to_regclass('public._1270_default_acl_before') IS NULL THEN
    RAISE EXCEPTION '1270 rollback: public._1270_default_acl_before is missing, so there is no record of what 1270 removed. Refusing to guess, because guessing means granting defaults a role never had.';
  END IF;
  FOR v_sql IN
    SELECT format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA public GRANT %s ON TABLES TO %I;', x.role_name, x.privilege, x.grantee)
      FROM public._1270_default_acl_before x
     WHERE EXISTS (SELECT 1 FROM pg_roles WHERE rolname = x.role_name)
     ORDER BY x.role_name, x.grantee, x.privilege
  LOOP
    EXECUTE v_sql;
  END LOOP;
END
$restore$;

DO $post$
DECLARE
  v_missing text;
BEGIN
  SELECT string_agg(x.role_name || '->' || x.grantee || ':' || x.privilege, ', ' ORDER BY 1)
    INTO v_missing
    FROM public._1270_default_acl_before x
   WHERE EXISTS (SELECT 1 FROM pg_roles WHERE rolname = x.role_name)
     AND NOT EXISTS (
           SELECT 1
             FROM pg_default_acl d
             JOIN pg_roles r ON r.oid = d.defaclrole
             CROSS JOIN LATERAL aclexplode(d.defaclacl) p
             LEFT JOIN pg_roles g ON g.oid = p.grantee
            WHERE r.rolname = x.role_name
              AND d.defaclobjtype = 'r'
              AND d.defaclnamespace = 'public'::regnamespace
              AND g.rolname = x.grantee
              AND p.privilege_type = x.privilege);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '1270 rollback: these recorded defaults are not back (%); the restore did not take', v_missing;
  END IF;
  RAISE NOTICE '1270 rollback: the % recorded default(s) are back, and nothing else was granted', (SELECT count(*) FROM public._1270_default_acl_before);
END
$post$;

DROP TABLE IF EXISTS public._1270_default_acl_before;
