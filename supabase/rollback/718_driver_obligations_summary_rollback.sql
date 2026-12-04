-- Rollback for 718: get_driver_obligations_summary goes away.
--
-- The finance-centre debt card and the admin per-captain finances view fall
-- back to hiding (provider error -> no card / error text), exactly as before
-- 718. No other object depends on the function. Run as the migration owner
-- (postgres). No top-level BEGIN/COMMIT.

DROP FUNCTION IF EXISTS public.get_driver_obligations_summary(uuid);
