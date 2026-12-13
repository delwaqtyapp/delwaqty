-- Rollback for 1296_sequence_client_privilege_scope.sql.
--
-- Puts authenticated's sequence grants back exactly as they were recorded when the revoke ran,
-- privilege by privilege, including WITH GRANT OPTION where the original row had it. The rows come
-- from public._1296_sequence_before, which this file wrote before it removed anything, so the
-- restore is a replay and not a guess at what the grants used to be.
--
-- This reopens the hole 1296 closed: after it, an authenticated client can setval the 36 sequences
-- again and read their current values. Run it to undo 1296 deliberately, not as a tidy-up.
--
-- The restore is proved by re-reading the catalogue, not by reading this file: the test applies the
-- revoke and the restore and compares the privilege set before and after.

DO $r$
DECLARE v_restored integer;
BEGIN
  IF to_regprocedure('public.restore_client_sequence_privileges()') IS NULL THEN
    RAISE EXCEPTION '1296 rollback: the restore function is missing, so the grants cannot be put back from the record';
  END IF;
  IF to_regclass('public._1296_sequence_before') IS NULL THEN
    RAISE EXCEPTION '1296 rollback: the pre-image table is missing, so the grants cannot be put back from the record';
  END IF;

  v_restored := public.restore_client_sequence_privileges();

  RAISE NOTICE '1296 rollback: % grant(s) restored for authenticated from the pre-image', v_restored;

  DROP FUNCTION IF EXISTS public.restore_client_sequence_privileges();
  DROP FUNCTION IF EXISTS public.revoke_client_sequence_privileges(text);
  DROP TABLE IF EXISTS public._1296_sequence_before;
END
$r$;
