-- Rollback for 1083: drops the pending-device credential store.
--
-- It refuses while the table holds any row. A pending credential is a live secret for a
-- shop that exists only on someone's PC: dropping it does not just remove a table, it
-- invalidates the enrolment every one of those tills is holding, and the till finds out
-- when its claim is refused. An operator who really means it deletes the rows first, in
-- front of them, rather than behind a rollback.
-- No top-level BEGIN/COMMIT.

DO $guard$
DECLARE
  v_rows integer;
BEGIN
  IF to_regclass('public.cashier_pending_devices') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM public.cashier_pending_devices' INTO v_rows;
    IF v_rows > 0 THEN
      RAISE EXCEPTION
        '1083 rollback: cashier_pending_devices holds % row(s) - each one is a live device credential for a shop on a PC. Delete them deliberately first; this rollback will not invalidate them quietly.',
        v_rows;
    END IF;
  END IF;
END
$guard$;

DROP FUNCTION IF EXISTS public.cashier_enrol_pending_device(text, text);
DROP TABLE IF EXISTS public.cashier_pending_devices;
