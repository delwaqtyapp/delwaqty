-- 614: security audit finding C1 (verified on live prod). The delivery
-- lifecycle RPCs driver_arrive, start_trip, complete_delivery (5-arg),
-- complete_delivery_no_code and the delegating complete_delivery_for_driver
-- checked only that the caller owns the driver row: a captain whose account
-- is suspended (users.account_status) or whose driver row is deactivated
-- (drivers.is_active) could still progress trips, finish deliveries and earn
-- via _record_delivery_earnings. Each RPC now requires
-- _driver_operational(p_driver_id) right after the ownership check, before
-- any ride-state read (no state oracle for suspended captains).
-- Only 'suspended' and 'banned' accounts are blocked (the set create_order
-- blocks); 'restricted' and 'deactivated' accounts are deliberately not
-- blocked (decision 2026-12-02).
-- complete_delivery_for_driver delegates to the gated 5-arg function, so it
-- needs no change. complete_delivery(p_order_id) is the retired owner-only
-- surface (LEGACY_RETIRED for non-owners) and is unchanged.
-- _record_delivery_earnings is unchanged on purpose: its only callers are
-- the two gated completion RPCs, it is not executable by authenticated, and
-- a blocking raise inside it would roll back an already-finished delivery
-- when a captain is suspended mid-trip.
-- Function bodies are the live prod definitions with only these changes.
-- Signatures, SECURITY DEFINER, search_path and existing grants are unchanged
-- (CREATE OR REPLACE keeps the ACL). Precondition pins the live bodies by
-- prosrc md5, so drift aborts the migration. Re-runnable. No top-level
-- BEGIN/COMMIT.
DO $a0$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure))
       <> '28788d1e57ca995851482f5787ab0824'
     AND position('614:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '614 A0: driver_arrive changed since review';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.start_trip(uuid,uuid,text)'::regprocedure))
       <> 'e44f836d4c8c6d347d5771f4d7317af8'
     AND position('614:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.start_trip(uuid,uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '614 A0: start_trip changed since review';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.complete_delivery(uuid,uuid,text,numeric,text)'::regprocedure))
       <> 'deed58cf5e04d64ac0c3e0d0630651bd'
     AND position('614:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.complete_delivery(uuid,uuid,text,numeric,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '614 A0: complete_delivery changed since review';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.complete_delivery_no_code(uuid,uuid,text,text,numeric)'::regprocedure))
       <> '98a65ef2f87c446ba3d9e6822ac3024e'
     AND position('614:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.complete_delivery_no_code(uuid,uuid,text,text,numeric)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '614 A0: complete_delivery_no_code changed since review';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public._driver_operational(p_driver_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 614: one operational predicate for the delivery lifecycle: the captain's
  -- account is not suspended/banned (the set create_order blocks) and the
  -- driver row is active (driver_set_online_state's is_active check).
  SELECT EXISTS (
    SELECT 1
      FROM public.drivers d
      JOIN public.users u ON u.id = d.user_id
     WHERE d.id = p_driver_id
       AND d.is_active
       AND u.account_status NOT IN ('suspended','banned')
  );
$function$;
REVOKE ALL ON FUNCTION public._driver_operational(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._driver_operational(uuid) TO postgres, service_role;

CREATE OR REPLACE FUNCTION public.driver_arrive(p_ride_id uuid, p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r rides%ROWTYPE;
  v_owner UUID;
BEGIN
  SELECT user_id INTO v_owner FROM drivers WHERE id = p_driver_id;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  -- 614: a suspended or deactivated captain cannot progress a trip.
  IF NOT public._driver_operational(p_driver_id) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_operational');
  END IF;
  SELECT * INTO r FROM rides WHERE id = p_ride_id FOR UPDATE;
  IF r.driver_id IS DISTINCT FROM p_driver_id THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_your_ride');
  END IF;
  IF r.status <> 'matched' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_transition');
  END IF;
  UPDATE rides SET status = 'arrived', arrived_at = NOW(),
    driver_arrived_confirmed = true WHERE id = p_ride_id;
  INSERT INTO trip_events (ride_id, event_type, actor) VALUES (p_ride_id, 'driver_arrived', 'driver');
  RETURN jsonb_build_object('success', true, 'status', 'arrived');
END;
$function$;

CREATE OR REPLACE FUNCTION public.start_trip(p_ride_id uuid, p_driver_id uuid, p_otp text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r rides%ROWTYPE;
  v_owner UUID;
BEGIN
  SELECT user_id INTO v_owner FROM drivers WHERE id = p_driver_id;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  -- 614: a suspended or deactivated captain cannot progress a trip.
  IF NOT public._driver_operational(p_driver_id) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_operational');
  END IF;
  SELECT * INTO r FROM rides WHERE id = p_ride_id FOR UPDATE;
  IF r.driver_id IS DISTINCT FROM p_driver_id THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_your_ride');
  END IF;
  IF r.status <> 'arrived' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_transition');
  END IF;
  IF NOT public._verify_delivery_handoff(p_ride_id,'pickup',p_otp) THEN
    RETURN jsonb_build_object('success',false,'reason','INVALID_OR_LOCKED_PICKUP_CODE');
  END IF;
  UPDATE rides SET status = 'inTrip', started_at = NOW(), picked_up_at = NOW()
    WHERE id = p_ride_id;
  INSERT INTO trip_events (ride_id, event_type, actor) VALUES (p_ride_id, 'picked_up', 'driver');
  RETURN jsonb_build_object('success', true, 'status', 'inTrip');
END;
$function$;

CREATE OR REPLACE FUNCTION public.complete_delivery(p_ride_id uuid, p_driver_id uuid, p_proof_url text DEFAULT NULL::text, p_final_distance numeric DEFAULT NULL::numeric, p_recipient_otp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.rides%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM public.drivers WHERE id=p_driver_id AND user_id=auth.uid()) THEN
   RETURN jsonb_build_object('success',false,'reason','forbidden');
 END IF;
 -- 614: a suspended or deactivated captain cannot finish or earn.
 IF NOT public._driver_operational(p_driver_id) THEN
   RETURN jsonb_build_object('success',false,'reason','driver_not_operational');
 END IF;
 SELECT * INTO r FROM public.rides WHERE id=p_ride_id FOR UPDATE;
 IF NOT FOUND OR r.driver_id IS DISTINCT FROM p_driver_id THEN
   RETURN jsonb_build_object('success',false,'reason','not_your_delivery');
 END IF;
 IF r.service_type='ride' OR r.status IS DISTINCT FROM 'inTrip' THEN
   RETURN jsonb_build_object('success',false,'reason','invalid_transition');
 END IF;
 IF NOT public._verify_delivery_handoff(p_ride_id,'dropoff',p_recipient_otp) THEN
   RETURN jsonb_build_object('success',false,'reason','INVALID_OR_LOCKED_RECIPIENT_CODE');
 END IF;
 UPDATE public.rides SET status='completed',completed_at=now(),delivered_at=now(),
   delivery_proof_url=COALESCE(p_proof_url,delivery_proof_url) WHERE id=p_ride_id;
 UPDATE public.driver_locations SET ride_id=NULL WHERE driver_id=p_driver_id AND ride_id=p_ride_id;
 INSERT INTO public.trip_events(ride_id,event_type,actor) VALUES(p_ride_id,'delivered','driver');
 PERFORM public._record_delivery_earnings(p_ride_id);
 RETURN jsonb_build_object('success',true,'ride_id',p_ride_id,'fare',r.fare);
END; $function$;

CREATE OR REPLACE FUNCTION public.complete_delivery_no_code(p_ride_id uuid, p_driver_id uuid, p_photo_path text, p_reason text, p_final_distance numeric DEFAULT NULL::numeric)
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
  -- 614: a suspended or deactivated captain cannot finish or earn.
  IF NOT public._driver_operational(p_driver_id) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_operational');
  END IF;
  IF char_length(v_reason) < 3 OR char_length(v_reason) > 300 THEN
    RETURN jsonb_build_object('success', false, 'reason', 'REASON_REQUIRED');
  END IF;
  -- Photo must sit in this ride's folder, under this captain's uid segment.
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
