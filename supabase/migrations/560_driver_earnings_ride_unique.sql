-- 560: one driver_earnings row per ride.
--
-- Security finding (LOW): the delivery settlement functions guard against
-- paying a ride twice with `IF EXISTS (SELECT 1 FROM driver_earnings WHERE
-- ride_id = ...)` and then INSERT. Two concurrent settlements can both pass
-- the check. A unique partial index on ride_id closes the race: the second
-- insert fails with 23505 and its transaction rolls back, so the ride is
-- credited once. (driver_earnings_order_uidx already does this for order_id.)
--
-- Index: UNIQUE (ride_id) WHERE ride_id IS NOT NULL, as requested. Rows with
-- no ride (withdrawals, order-based earnings, the complete_delivery row)
-- are unaffected. Prod has 0 duplicate ride_id groups (security,
-- 2026-12-01); the apply aborts if any exist. No function changes.
-- Rollback: rollback/560_driver_earnings_ride_unique_rollback.sql

DO $a0$
BEGIN
  IF EXISTS (SELECT 1 FROM public.driver_earnings
              WHERE ride_id IS NOT NULL
              GROUP BY ride_id HAVING count(*) > 1) THEN
    RAISE EXCEPTION '560 aborted: duplicate ride_id rows exist in driver_earnings';
  END IF;
  IF to_regclass('public.driver_earnings_ride_uidx') IS NOT NULL THEN
    RAISE EXCEPTION '560 aborted: driver_earnings_ride_uidx already exists';
  END IF;
END
$a0$;

CREATE UNIQUE INDEX driver_earnings_ride_uidx
  ON public.driver_earnings (ride_id)
  WHERE ride_id IS NOT NULL;
