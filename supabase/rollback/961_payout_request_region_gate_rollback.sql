-- Rollback for 961: remove the request-time region gate. After this a
-- merchant with no region can again create a payout request that only the
-- owner can review (610 REGION_UNKNOWN).
DROP TRIGGER IF EXISTS merchant_payout_requests_961_region_gate ON public.merchant_payout_requests;
DROP FUNCTION IF EXISTS public._961_payout_request_region_gate();

DO $rb_961$
BEGIN
  IF to_regprocedure('public._961_payout_request_region_gate()') IS NOT NULL THEN
    RAISE EXCEPTION 'rollback verify: function still present';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'merchant_payout_requests_961_region_gate') THEN
    RAISE EXCEPTION 'rollback verify: trigger still present';
  END IF;
END
$rb_961$;
