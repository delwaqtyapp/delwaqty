-- Rollback for 1260. Removes SELECT on sequences in public from the two backup roles, and the default
-- that would have granted it on future sequences. This returns the dump to failing at the first
-- sequence on production; that is what the schema looked like before 1260, on purpose.
DO $rb$
DECLARE
  v_role text;
BEGIN
  FOREACH v_role IN ARRAY ARRAY['backup', 'backup_ro'] LOOP
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_role) THEN
      EXECUTE format('REVOKE SELECT ON ALL SEQUENCES IN SCHEMA public FROM %I', v_role);
      EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE SELECT ON SEQUENCES FROM %I', v_role);
    END IF;
  END LOOP;
END
$rb$;
