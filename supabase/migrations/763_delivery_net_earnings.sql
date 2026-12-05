-- 763 (R4-CAP-10): the completion message says what the captain
-- actually earned.
--
-- Live hole, proven on prod 2026-12-04 (Round 4, captain team): a
-- delivery completes, the app shows "you earned 15 EGP" — but the net
-- is 13.95 EGP after the 7% platform commission. Both complete_delivery
-- and complete_delivery_no_code return 'fare', r.fare (the gross), while
-- _record_delivery_earnings already wrote the net (fare minus
-- commission) as the 'trip' row in driver_earnings for that ride.
--
-- Fix: after _record_delivery_earnings, read the 'trip' row back and
-- return it as 'net_earnings' alongside the unchanged 'fare' (kept for
-- back-compat). When the order-scoped accrual already ran (172
-- trigger), the row carries order_id instead of ride_id, so the read
-- matches either; it falls back to the gross fare if no row exists —
-- never worse than today. The captain app shows the net when present
-- and falls back to the fare.
--
-- Pre-images, pinned: the live 614 bodies were reproduced byte-for-byte
-- from supabase/migrations/614_driver_operational_gates.sql —
-- complete_delivery prosrc md5 3ab563a452b91f944ef01189e1be3b59 (len
-- 1495), complete_delivery_no_code prosrc md5
-- ca9b7090a286177dafd176ef56819917 (len 2217). The gates below abort on
-- any drift, so this file can never patch bodies it was not written
-- against. Security reviewer to confirm the pins against live prod
-- before apply. CREATE OR REPLACE keeps the existing grants (614 set
-- none of its own).
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Apply order: after 681. Rollback:
-- supabase/rollback/763_delivery_net_earnings_rollback.sql.

DO $pre763$
DECLARE
  v_cd text;
  v_cdn text;
BEGIN
  SELECT prosrc INTO v_cd FROM pg_proc
   WHERE oid = 'public.complete_delivery(uuid,uuid,text,numeric,text)'::regprocedure;
  IF md5(v_cd) <> '3ab563a452b91f944ef01189e1be3b59' THEN
    RAISE EXCEPTION '763 aborted: complete_delivery pre-image md5 mismatch - re-pin from prod';
  END IF;
  SELECT prosrc INTO v_cdn FROM pg_proc
   WHERE oid = 'public.complete_delivery_no_code(uuid,uuid,text,text,numeric)'::regprocedure;
  IF md5(v_cdn) <> 'ca9b7090a286177dafd176ef56819917' THEN
    RAISE EXCEPTION '763 aborted: complete_delivery_no_code pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$pre763$;

CREATE OR REPLACE FUNCTION public.complete_delivery(p_ride_id uuid, p_driver_id uuid, p_proof_url text DEFAULT NULL::text, p_final_distance numeric DEFAULT NULL::numeric, p_recipient_otp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.rides%ROWTYPE; v_net numeric;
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
 -- 763: the completion message must show what the captain actually
 -- earned, not the gross fare. _record_delivery_earnings just wrote
 -- the net (fare minus the platform commission) as the 'trip' row for
 -- this ride; read it back. When the order-scoped accrual already ran
 -- (172 trigger), the row carries order_id instead of ride_id, so
 -- match either. Fall back to the gross fare — never worse than today.
 SELECT amount INTO v_net FROM public.driver_earnings
  WHERE driver_id = p_driver_id AND type = 'trip'
    AND (ride_id = p_ride_id OR order_id = r.order_id)
  ORDER BY created_at DESC LIMIT 1;
 RETURN jsonb_build_object('success',true,'ride_id',p_ride_id,'fare',r.fare,'net_earnings',COALESCE(v_net, r.fare));
END; $function$;

CREATE OR REPLACE FUNCTION public.complete_delivery_no_code(p_ride_id uuid, p_driver_id uuid, p_photo_path text, p_reason text, p_final_distance numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.rides%ROWTYPE; v_reason text := btrim(COALESCE(p_reason, '')); v_net numeric;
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
  -- 763: same net read as complete_delivery (see the comment there).
  SELECT amount INTO v_net FROM public.driver_earnings
   WHERE driver_id = p_driver_id AND type = 'trip'
     AND (ride_id = p_ride_id OR order_id = r.order_id)
   ORDER BY created_at DESC LIMIT 1;
  RETURN jsonb_build_object('success', true, 'ride_id', p_ride_id, 'fare', r.fare, 'net_earnings', COALESCE(v_net, r.fare), 'flagged', true);
END;
$function$;
