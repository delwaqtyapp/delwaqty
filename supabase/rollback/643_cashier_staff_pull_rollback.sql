-- Rollback for 643: drop the staff pull RPC. Nothing else changed.
--
-- ALSO REMOVE the 643 test line from the CI list, in the same change:
--   sed -i '/643_cashier_staff_pull_test/d' .github/workflows/ci.yml
DO $r$
BEGIN
  IF to_regprocedure('public.cashier_staff_pull(uuid, uuid, text)') IS NULL THEN
    RAISE EXCEPTION '643 rollback: 643 not applied';
  END IF;
END $r$;

DROP FUNCTION IF EXISTS public.cashier_staff_pull(uuid, uuid, text);
