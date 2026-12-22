-- Rollback for 1413: restore the baseline GRANTs on finalize_driver_earnings and
-- clear the three comments 1413 sets.
--
-- The baseline ACL is {postgres, authenticated, service_role} (000_baseline:24212-24214
-- grant authenticated and service_role; 25109 revokes PUBLIC). Restoring it puts
-- the hand-run path back, which is the point of a rollback: the fence is
-- reversible and the body was never touched.
--
-- Postcheck: authenticated must hold EXECUTE again and the function comment must
-- be gone, so a rollback that half-applies fails here instead of reporting
-- success.
-- Idempotent: GRANT and COMMENT are. No top-level transaction control.
GRANT EXECUTE ON FUNCTION public.finalize_driver_earnings(timestamp with time zone)
  TO authenticated, service_role;

COMMENT ON FUNCTION public.finalize_driver_earnings(timestamp with time zone) IS NULL;
COMMENT ON COLUMN public.platform_commissions.net_amount IS NULL;
COMMENT ON COLUMN public.driver_earnings.amount IS NULL;

DO $post$
BEGIN
  IF NOT has_function_privilege('authenticated',
        'public.finalize_driver_earnings(timestamp with time zone)', 'execute') THEN
    RAISE EXCEPTION '1413 rollback postcheck: authenticated did not get EXECUTE back';
  END IF;
  IF obj_description('public.finalize_driver_earnings(timestamp with time zone)'::regprocedure) IS NOT NULL THEN
    RAISE EXCEPTION '1413 rollback postcheck: the function comment survived';
  END IF;
END
$post$;
