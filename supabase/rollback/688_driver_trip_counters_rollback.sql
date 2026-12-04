-- Rollback for 688: the trip-counter trigger and its function are dropped.
--
-- The backfill is NOT reversed: the counters keep the values the backfill
-- computed (completed rides are the truth), they just stop moving on new
-- trips — which is the pre-688 behaviour for new trips. Resetting them to
-- 0 would destroy the corrected history. Run as the migration owner
-- (postgres). No top-level BEGIN/COMMIT.

DROP TRIGGER IF EXISTS driver_earnings_bump_trip_counters ON public.driver_earnings;
DROP FUNCTION IF EXISTS public._bump_driver_trip_counters();
