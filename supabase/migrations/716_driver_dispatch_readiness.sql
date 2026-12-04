-- 716: the captain can see why he gets zero orders (R4-CAP-02 / C3).
--
-- Live hole, proven in code: dispatch_delivery (011) offers a delivery ride
-- only when status = 'online' AND is_verified AND an active vehicle exists
-- AND accepts_deliveries AND coordinates are present — but nothing in the app
-- ever shows the captain which of those checks fails. The delivery-hub
-- Settings sheet even labels the accepts_deliveries switch "online", so a
-- captain can look "online and ready" while dispatch silently skips him.
-- complete_driver_onboarding (416) sets accepts_deliveries = true on first
-- completion, so a new captain starts eligible — the gap bites the moment he
-- (or any flow) flips the switch off. Rating, region and service_types are
-- NOT in the dispatch predicate, so they are not checks here.
--
-- Fix: a read-only RPC evaluating the driver-level half of the 011 predicate
-- and returning per-check booleans plus the first failing check. The hub
-- shows the failing check with its fix action; the dashboard stops claiming
-- "ready for orders" while any check fails. The per-ride half of the
-- predicate (vehicle category match, radius) needs a ride, so it is out of
-- scope here and is noted in the result contract, not silently pretended.
-- Gate is self-or-owner, mirroring get_driver_wallet_detail (225).
-- Rollback: supabase/rollback/716_driver_dispatch_readiness_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

CREATE OR REPLACE FUNCTION public.get_driver_dispatch_readiness(p_driver_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_driver public.drivers%ROWTYPE;
  v_online boolean;
  v_verified boolean;
  v_has_vehicle boolean;
  v_accepts boolean;
  v_has_location boolean;
  v_blocker text;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_driver FROM public.drivers WHERE id = p_driver_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF NOT (v_driver.user_id = auth.uid() OR public._is_owner_uid(auth.uid())) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- The 011 predicate, driver-level half: dispatch requires
  -- active_vehicle_id NOT NULL and an active vehicle row for the driver, so
  -- both are checked (an active row alone does not make dispatch offer).
  -- Category match and radius are per-ride and not evaluated here.
  v_online := v_driver.status = 'online';
  v_verified := COALESCE(v_driver.is_verified, false);
  v_has_vehicle := v_driver.active_vehicle_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.vehicles v
     WHERE v.id = v_driver.active_vehicle_id
       AND v.driver_id = p_driver_id
       AND v.is_active = true
  );
  v_accepts := COALESCE(v_driver.accepts_deliveries, false);
  v_has_location := v_driver.current_latitude IS NOT NULL
    AND v_driver.current_longitude IS NOT NULL;
  v_blocker := CASE
    WHEN NOT v_online THEN 'offline'
    WHEN NOT v_verified THEN 'not_verified'
    WHEN NOT v_has_vehicle THEN 'no_vehicle'
    WHEN NOT v_accepts THEN 'deliveries_off'
    WHEN NOT v_has_location THEN 'no_location'
    ELSE NULL
  END;
  RETURN jsonb_build_object(
    'ok', true,
    'eligible', v_blocker IS NULL,
    'online', v_online,
    'verified', v_verified,
    'has_active_vehicle', v_has_vehicle,
    'accepts_deliveries', v_accepts,
    'has_location', v_has_location,
    'first_blocker', v_blocker
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.get_driver_dispatch_readiness(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_driver_dispatch_readiness(uuid) TO authenticated;
