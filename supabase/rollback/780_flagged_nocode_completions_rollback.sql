-- Rollback for 780: admin_flagged_no_code_completions is dropped and
-- complete_delivery_no_code goes back to the 614 body (no customer
-- notification).
--
-- Not reversible: the notifications the 780 body already sent stay in
-- public.notifications. Rolling back does not delete them.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $r780$
BEGIN
  IF to_regprocedure('public.complete_delivery_no_code(uuid,uuid,text,text,numeric)') IS NULL THEN
    RAISE EXCEPTION '780 rollback aborted: complete_delivery_no_code is missing';
  END IF;
END
$r780$;

DROP FUNCTION IF EXISTS public.admin_flagged_no_code_completions(timestamp with time zone, timestamp with time zone, integer);

CREATE OR REPLACE FUNCTION public.complete_delivery_no_code(
  p_ride_id uuid,
  p_driver_id uuid,
  p_photo_path text,
  p_reason text,
  p_final_distance numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.rides%ROWTYPE; v_reason text := btrim(COALESCE(p_reason, ''));
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers WHERE id = p_driver_id AND user_id = auth.uid()) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  IF NOT public._driver_operational(p_driver_id) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_operational');
  END IF;
  IF char_length(v_reason) < 3 OR char_length(v_reason) > 300 THEN
    RETURN jsonb_build_object('success', false, 'reason', 'REASON_REQUIRED');
  END IF;
  IF p_photo_path IS NULL
     OR p_photo_path !~ ('^' || p_ride_id::text || '/' || auth.uid()::text || '/[A-Za-z0-9._-]+$') THEN
    RETURN jsonb_build_object('success', false, 'reason', 'PHOTO_REQUIRED');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM storage.objects
                  WHERE bucket_id = 'delivery-proofs' AND name = p_photo_path) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'PHOTO_NOT_UPLOADED');
  END IF;
  SELECT * INTO r FROM public.rides WHERE id = p_ride_id FOR UPDATE;
  IF NOT FOUND OR r.driver_id IS DISTINCT FROM p_driver_id THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_your_delivery');
  END IF;
  IF r.service_type IS NULL OR r.service_type = 'ride' OR r.status IS DISTINCT FROM 'inTrip' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_transition');
  END IF;
  UPDATE public.rides
     SET status = 'completed', completed_at = now(), delivered_at = now(),
         delivery_proof_url = p_photo_path,
         proof_method = 'photo_no_code', no_code_reason = v_reason
   WHERE id = p_ride_id;
  UPDATE public.driver_locations SET ride_id = NULL
   WHERE driver_id = p_driver_id AND ride_id = p_ride_id;
  INSERT INTO public.trip_events(ride_id, event_type, actor)
  VALUES (p_ride_id, 'delivered_no_code', 'driver');
  PERFORM public._record_delivery_earnings(p_ride_id);
  RETURN jsonb_build_object('success', true, 'ride_id', p_ride_id, 'fare', r.fare, 'flagged', true);
END;
$function$;
