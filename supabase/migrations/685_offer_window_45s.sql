-- 685 (R4-CAP-12): a delivery offer stays open 45 seconds, not 20.
--
-- Live hole, proven on prod 2026-12-04 (Round 4, captain team): a
-- delivery offer gives the captain 20 seconds to read it and decide —
-- and it hides both addresses until he accepts. 20 seconds is not
-- enough to read the offer, check the area and decide, so offers expire
-- unseen and the order goes back to searching.
--
-- Fix: the offer window is 45 seconds in both places that set it —
-- _dispatch_delivery_internal (the INSERT and the re-offer UPDATE) and
-- the ride_requests.expires_at column default, so any path that creates
-- an offer without an explicit expiry gets 45s too. The address part
-- of the finding is covered by open PR #351 (migration 581, offer RPC
-- returns area-only); this PR is the window extension only.
--
-- Why 45: long enough to read the offer and the area and decide, short
-- enough that a non-responding captain does not hold the order hostage
-- (the redispatch loop re-offers to the next captains after expiry).
--
-- Pre-image, pinned: 706 (master) already rewrote this function to allow a
-- captain to carry more than one order, so the body this file patches is
-- 706's output, not the 000_baseline body — prosrc md5
-- b6e410fe87bdf7dbbd716672154e5a53, length 4889 (reproduced from 000_baseline
-- plus 706's two busy-queries). The gate below aborts on any drift, so this
-- file can never patch a body it was not written against. It must run after
-- 706; 706 pins the baseline body as its own pre-image, so the two files
-- cannot both be pinned to 000_baseline. This file's output is prosrc md5
-- 505abca0c2efc9fc37a2faeda63c003d, length 4889, pinned again by the
-- post-check at the end of this file. CREATE OR REPLACE keeps the
-- existing grants (the baseline set none of its own for this function).
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Apply order: after 684. Rollback:
-- supabase/rollback/685_offer_window_45s_rollback.sql.

DO $pre685$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure))
     <> 'b6e410fe87bdf7dbbd716672154e5a53' THEN
    RAISE EXCEPTION '685 aborted: _dispatch_delivery_internal pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$pre685$;

ALTER TABLE public.ride_requests
  ALTER COLUMN expires_at SET DEFAULT (now() + '00:00:45'::interval);

CREATE OR REPLACE FUNCTION public._dispatch_delivery_internal(p_ride_id uuid, p_radius_km numeric DEFAULT 10, p_limit integer DEFAULT 5)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ride RECORD;
  v_driver RECORD;
  v_offered_count INTEGER := 0;
  v_found_any BOOLEAN := false;
  v_is_cash BOOLEAN := false;
  v_ceiling numeric;
BEGIN
  SELECT * INTO v_ride FROM public.rides WHERE id = p_ride_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'ride_not_found');
  END IF;
  IF v_ride.status != 'searching' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_searching');
  END IF;

  v_is_cash := lower(COALESCE(v_ride.payment_method, '')) = 'cash'
    OR EXISTS (
      SELECT 1 FROM public.orders o
       WHERE o.id = v_ride.order_id AND lower(COALESCE(o.payment_method,'')) = 'cash'
    );
  IF v_is_cash THEN
    SELECT settlement_driver_cash_ceiling INTO v_ceiling
      FROM public._settlement_settings();
    v_ceiling := COALESCE(v_ceiling, 1000);
  END IF;

  UPDATE public.ride_requests SET status='expired',responded_at=now()
    WHERE ride_id=p_ride_id AND status='offered' AND expires_at <= now();

  FOR v_driver IN
    SELECT d.id, d.user_id,
      haversine_km(v_ride.pickup_latitude, v_ride.pickup_longitude,
                   d.current_latitude, d.current_longitude) AS dist_km
    FROM drivers d
    WHERE d.status = 'online'
      AND d.location_updated_at > now() - interval '2 minutes'
      AND d.is_verified = true
      AND d.is_active = true
      -- Only active engagements exclude: an offer that EXPIRED unanswered may
      -- be re-offered (automatic retry); a rejected, accepted or cancelled
      -- one may not.
      AND NOT EXISTS (SELECT 1 FROM public.ride_requests previous WHERE previous.ride_id=p_ride_id AND previous.driver_id=d.id AND previous.status IN ('offered','accepted','rejected','cancelled'))
      -- 706: a captain may carry more than one order from the SAME merchant:
      -- an active ride only excludes the driver when it belongs to another
      -- merchant (or to no merchant at all, e.g. a courier ride).
      AND NOT EXISTS (SELECT 1 FROM public.rides busy WHERE busy.driver_id=d.id AND busy.status IN ('matched','arrived','inTrip') AND (v_ride.merchant_id IS NULL OR busy.merchant_id IS DISTINCT FROM v_ride.merchant_id))
      -- 706: same-merchant rides are capped at three active at once.
      AND (v_ride.merchant_id IS NULL OR (SELECT count(*) FROM public.rides same WHERE same.driver_id=d.id AND same.status IN ('matched','arrived','inTrip') AND same.merchant_id = v_ride.merchant_id) < 3)
      AND d.active_vehicle_id IS NOT NULL
      AND d.active_vehicle_id IN (
        SELECT v.id FROM vehicles v
        WHERE v.driver_id = d.id
          AND v.is_active = true
          AND (v.category = v_ride.ride_type OR v_ride.service_type != 'ride')
      )
      AND (d.accepts_deliveries = true OR v_ride.service_type = 'ride')
      AND d.current_latitude IS NOT NULL
      AND d.current_longitude IS NOT NULL
      AND haversine_km(v_ride.pickup_latitude, v_ride.pickup_longitude,
                       d.current_latitude, d.current_longitude) <= p_radius_km
      -- Settlement gate (cash only): no overdue open obligation and the
      -- weighted open total (open=1x, disputed=0.5x) stays within the ceiling.
      AND (
        NOT v_is_cash
        OR (
          NOT EXISTS (
            SELECT 1 FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status = 'open' AND ob.due_at < now()
          )
          AND COALESCE((
            SELECT sum(CASE WHEN ob.status = 'open' THEN ob.amount ELSE ob.amount / 2 END)
              FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status IN ('open','disputed')
          ), 0) <= v_ceiling
        )
      )
    ORDER BY dist_km ASC
    LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 5), 30))
  LOOP
    -- The (ride_id, driver_id) uniqueness means a re-offer revives the
    -- expired row with a fresh window instead of inserting a twin.
    INSERT INTO ride_requests (ride_id, driver_id, status, distance_km, offered_at, expires_at)
    VALUES (
      p_ride_id, v_driver.id, 'offered', v_driver.dist_km,
      NOW(), NOW() + interval '45 seconds'
    )
    ON CONFLICT (ride_id, driver_id) DO UPDATE
      SET status = 'offered', distance_km = EXCLUDED.distance_km,
          offered_at = NOW(), expires_at = NOW() + interval '45 seconds',
          responded_at = NULL;
    v_offered_count := v_offered_count + 1;
    v_found_any := true;
  END LOOP;

  IF NOT v_found_any AND EXISTS (
    SELECT 1 FROM public.ride_requests WHERE ride_id=p_ride_id
      AND status='offered' AND expires_at > now()
  ) THEN
    RETURN jsonb_build_object('success', true, 'offered_to', 0, 'reason', 'offers_pending');
  END IF;
  IF NOT v_found_any THEN
    RETURN jsonb_build_object('success', false, 'reason', 'no_drivers_available');
  END IF;

  RETURN jsonb_build_object('success', true, 'offered_to', v_offered_count);
END;
$function$;

-- Post-check: this file's own output is pinned too, so a silent drift fails
-- here instead of at the next file that touches this function.
DO $post685$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure))
     <> '505abca0c2efc9fc37a2faeda63c003d' THEN
    RAISE EXCEPTION '685 post-check: _dispatch_delivery_internal output md5 mismatch - re-pin from the applied body';
  END IF;
END
$post685$;
