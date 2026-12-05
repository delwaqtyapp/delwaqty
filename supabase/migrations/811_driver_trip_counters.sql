-- 811 (R4-CAP-14): the trips counter moves when a trip is earned.
--
-- Live hole, proven on prod 2026-12-04 (Round 4, captain team):
-- drivers.total_trips / total_deliveries stay 0 despite successful
-- deliveries. Nothing ever bumps them: _record_delivery_earnings writes
-- the 'trip' row in driver_earnings (the one place a completed trip is
-- recorded exactly once) and stops there, and the 413 guard rightly
-- blocks direct writes ("managed by the delivery/trip engine") — but
-- there is no engine code behind the guard. The stats RPCs (225) read
-- the ledger, so the dashboard's ledger numbers were right while the
-- counters were stale by design.
--
-- Fix:
--   * a trigger on driver_earnings INSERT (type='trip', ride_id NOT
--     NULL) bumps drivers.total_trips by 1, and total_deliveries by 1
--     when the ride is a delivery (service_type IS DISTINCT FROM
--     'ride' — a passenger ride counts as a trip, not a delivery).
--     The trigger function is SECURITY DEFINER: it IS the delivery/trip
--     engine, so the 413 guard (which blocks authenticated/anon) lets
--     it through, while direct writes from clients stay blocked.
--   * a one-time backfill sets both counters from completed rides, so
--     the captains who already delivered stop showing 0. The ledger
--     (completed rides) is the source of truth; any existing value was
--     stale by design.
--
-- No function is redefined here, so there is no pre-image to pin. The
-- backfill runs as the migration owner, which the 413 guard allows.
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Apply order: after 686. Rollback:
-- supabase/rollback/811_driver_trip_counters_rollback.sql.
--
-- Number: renumbered 688 -> 811. 688 belongs to #549 (delegable gates);
-- 811 is the next free number above 807.

CREATE OR REPLACE FUNCTION public._bump_driver_trip_counters()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_is_delivery boolean;
BEGIN
  SELECT service_type IS DISTINCT FROM 'ride' INTO v_is_delivery
    FROM public.rides WHERE id = NEW.ride_id;
  UPDATE public.drivers
     SET total_trips = COALESCE(total_trips, 0) + 1,
         total_deliveries = COALESCE(total_deliveries, 0)
           + CASE WHEN COALESCE(v_is_delivery, true) THEN 1 ELSE 0 END,
         updated_at = now()
   WHERE id = NEW.driver_id;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS driver_earnings_bump_trip_counters ON public.driver_earnings;
CREATE TRIGGER driver_earnings_bump_trip_counters
  AFTER INSERT ON public.driver_earnings
  FOR EACH ROW
  WHEN (NEW.type = 'trip' AND NEW.ride_id IS NOT NULL)
  EXECUTE FUNCTION public._bump_driver_trip_counters();

-- Backfill: completed rides are the source of truth.
UPDATE public.drivers d
   SET total_trips = (
         SELECT count(*) FROM public.rides r
          WHERE r.driver_id = d.id AND r.status = 'completed'
       ),
       total_deliveries = (
         SELECT count(*) FROM public.rides r
          WHERE r.driver_id = d.id AND r.status = 'completed'
            AND r.service_type IS DISTINCT FROM 'ride'
       );
