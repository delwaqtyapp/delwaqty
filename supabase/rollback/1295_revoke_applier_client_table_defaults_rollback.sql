-- Rollback for 1295_revoke_applier_client_table_defaults.sql.
--
-- Puts the applier's table default back exactly as it was recorded when the revoke ran, privilege by
-- privilege, including WITH GRANT OPTION where the original row had it. The rows come from
-- public._1295_default_before, which this file wrote before it removed anything, so the restore is a
-- replay and not a guess at what the default used to be.
--
-- This reopens the hole 1295 closed: after it, a table created by the applier in public or storage is
-- readable by every authenticated user again. Run it to undo 1295 deliberately, not as a tidy-up.
--
-- The restore is proved by re-reading the catalogue, not by reading this file: the test applies the
-- revoke and the restore and compares the row set before and after.

DO $r$
DECLARE v_restored integer;
BEGIN
  IF to_regprocedure('public.restore_client_granting_table_defaults(name)') IS NULL THEN
    RAISE EXCEPTION '1295 rollback: the restore function is missing, so the default cannot be put back from the record';
  END IF;
  IF to_regclass('public._1295_default_before') IS NULL THEN
    RAISE EXCEPTION '1295 rollback: the pre-image table is missing, so the default cannot be put back from the record';
  END IF;

  v_restored := public.restore_client_granting_table_defaults('postgres');

  RAISE NOTICE '1295 rollback: % default row(s) restored for postgres from the pre-image', v_restored;

  DROP FUNCTION IF EXISTS public.restore_client_granting_table_defaults(name);
  DROP FUNCTION IF EXISTS public.revoke_client_granting_table_defaults(name);
  DROP TABLE IF EXISTS public._1295_default_before;
  -- The probe table exists only inside 1295's postcheck, which drops it in the same block. It is
  -- dropped here too, so that a run that failed between the CREATE and the DROP leaves nothing behind
  -- and this rollback covers every object the migration can create.
  DROP TABLE IF EXISTS public._1295_probe;
END
$r$;
