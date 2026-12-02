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
--   * Rides cancelled through the RPC carry cancelled_by='admin': the
--     CHECK restore below refuses such rows, so the guard raises first
--     with the count -- relabel those rows (e.g. to 'system') or keep 602.
-- The admin deliveries page in the #387 branch calls this RPC, so rolling
-- the database back without reverting the app leaves that page failing
-- until the page is reverted too.
-- No BEGIN/COMMIT: the applier owns the transaction.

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

-- Precondition 2: no rides row may carry the 'admin' value 602 admitted,
-- or the CHECK restore below would fail with a bare constraint error.
DO $r602_precond_admin$
DECLARE
  v_admin_cancelled integer;
BEGIN
  SELECT count(*) INTO v_admin_cancelled
    FROM public.rides WHERE cancelled_by = 'admin';
  IF v_admin_cancelled > 0 THEN
    RAISE EXCEPTION '602 rollback: % rides row(s) still have cancelled_by=''admin'' -- resolve them first (relabel or keep 602)', v_admin_cancelled;
  END IF;
END
$r602_precond_admin$;

-- Drop the function 602 added (its REVOKE/GRANT go with it).
DROP FUNCTION public.admin_update_delivery_status(uuid, text, text);

-- Restore the baseline rides_cancelled_by_check (000_baseline.sql:399).
ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_cancelled_by_check;
ALTER TABLE public.rides ADD CONSTRAINT rides_cancelled_by_check
  CHECK ((cancelled_by = ANY (ARRAY['rider'::text, 'driver'::text, 'system'::text])));

NOTIFY pgrst, 'reload schema';
