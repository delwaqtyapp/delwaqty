-- Rollback for 602_admin_update_delivery_status.sql. Restores the pre-602
-- state: the RPC is dropped (it did not exist before 602 -- the admin
-- deliveries page did direct PostgREST updates on `rides`) and
-- rides_cancelled_by_check goes back to the baseline list
-- (000_baseline.sql:399: 'rider'/'driver'/'system', no 'admin').
-- Apply only to a database that has 602 applied.
--
-- NOT undone (data written through the 602 RPC stays in place):
--   * rides rows whose status/timestamps the RPC moved keep their values;
--     only the RPC entry point and the CHECK are removed.
--   * DELIVERY_STATUS_UPDATE audit rows written by the RPC stay.
--   * Rides cancelled through the RPC carry cancelled_by='admin'; the
--     rollback relabels them to 'system' before restoring the CHECK.
-- The admin deliveries page in the #387 branch calls this RPC, so rolling
-- the database back without reverting the app leaves that page failing
-- until the page is reverted too.


-- Precondition 1: 602 must actually be applied. Fail loudly instead of
-- silently succeeding on a database that never had it (or had it rolled
-- back already).
DO $r602_precond_fn$
BEGIN
  IF to_regprocedure('public.admin_update_delivery_status(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '602 rollback: admin_update_delivery_status(uuid,text,text) not present -- 602 is not applied (or was already rolled back)';
  END IF;
END
$r602_precond_fn$;

-- Rides cancelled through the 602 RPC carry cancelled_by='admin', which the
-- 3-value CHECK below refuses. Map them to 'system' (the closest baseline
-- value) so the CHECK can be restored; the audit_log DELIVERY_STATUS_UPDATE
-- row of each cancel keeps the admin attribution. The count is reported.
DO $r602_relabel$
DECLARE
  v_n integer;
BEGIN
  UPDATE public.rides SET cancelled_by = 'system' WHERE cancelled_by = 'admin';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RAISE NOTICE '602 rollback: relabelled % rides row(s) cancelled_by admin -> system', v_n;
END
$r602_relabel$;

-- Drop the function 602 added (its REVOKE/GRANT go with it).
DROP FUNCTION public.admin_update_delivery_status(uuid, text, text);

-- Restore the baseline rides_cancelled_by_check (000_baseline.sql:399).
ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_cancelled_by_check;
ALTER TABLE public.rides ADD CONSTRAINT rides_cancelled_by_check
  CHECK ((cancelled_by = ANY (ARRAY['rider'::text, 'driver'::text, 'system'::text])));


NOTIFY pgrst, 'reload schema';
