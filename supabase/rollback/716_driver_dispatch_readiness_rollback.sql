-- Rollback for 716: get_driver_dispatch_readiness goes away.
--
-- The hub readiness card and the dashboard "ready for orders" subtitle fall
-- back to hiding (provider error -> no card; dashboard keeps the old
-- optimistic text), exactly as before 716. No other object depends on the
-- function. Run as the migration owner (postgres). No top-level
-- BEGIN/COMMIT.

DROP FUNCTION IF EXISTS public.get_driver_dispatch_readiness(uuid);
