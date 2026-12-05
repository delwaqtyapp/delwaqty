-- PIN RULE: every md5 pin that names the body this migration INSTALLS must
-- be computed from a clean apply of the migration (md5 of pg_proc.prosrc, or
-- of the text between the function's dollar-quote tags in the migration),
-- never copied from the pre-migration body and never carried over after the
-- migration text changes. Renumbering edits comments inside the body and
-- changes its hash: recompute the pin whenever the migration file changes.
-- Only the pre-image pin comes from the old (live) body.

-- PIN RULE: every md5 pin that names the body this migration INSTALLS must
-- be computed from a clean apply of the migration (md5 of pg_proc.prosrc, or
-- of the text between the function's dollar-quote tags in the migration),
-- never copied from the pre-migration body and never carried over after the
-- migration text changes. Renumbering edits comments inside the body and
-- changes its hash: recompute the pin whenever the migration file changes.
-- Only the pre-image pin comes from the old (live) body.

-- Rollback for 763: complete_delivery and complete_delivery_no_code go
-- back to the pinned live pre-images (614 bodies).
--
-- WARNING: after this rollback the completion message shows the gross
-- fare again (R4-CAP-10 returns): "you earned 15" while the net is
-- 13.95. That is the pre-763 behaviour, restored deliberately.
--
-- Both directions are pinned: the bodies being replaced must be the 763
-- bodies, and the restored bodies must hash back to the live pre-image
-- md5s — complete_delivery 3ab563a452b91f944ef01189e1be3b59 (len 1495),
-- complete_delivery_no_code ca9b7090a286177dafd176ef56819917 (len 2217).
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_oid_cd oid := 'public.complete_delivery(uuid,uuid,text,numeric,text)'::regprocedure;
  v_oid_cdn oid := 'public.complete_delivery_no_code(uuid,uuid,text,text,numeric)'::regprocedure;
  v_src text;
  c_763_cd constant text := '04ae48b7c5fc0fafb15a9d6e3d348193';
  c_763_cdn constant text := '905968566ef5cfc41ed3250abbf8f3a7';
  c_pre_cd constant text := '3ab563a452b91f944ef01189e1be3b59';
  c_pre_cdn constant text := 'ca9b7090a286177dafd176ef56819917';
  v_old_cd text := $fn$CREATE OR REPLACE FUNCTION public.complete_delivery(p_ride_id uuid, p_driver_id uuid, p_proof_url text DEFAULT NULL::text, p_final_distance numeric DEFAULT NULL::numeric, p_recipient_otp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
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
END; $body$;
$fn$;
  v_old_cdn text := $fn$CREATE OR REPLACE FUNCTION public.complete_delivery_no_code(p_ride_id uuid, p_driver_id uuid, p_photo_path text, p_reason text, p_final_distance numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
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
$body$;
$fn$;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid_cd;
  IF md5(v_src) <> c_763_cd THEN
    RAISE EXCEPTION '763 rollback aborted: live complete_delivery is not the 763 body';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid_cdn;
  IF md5(v_src) <> c_763_cdn THEN
    RAISE EXCEPTION '763 rollback aborted: live complete_delivery_no_code is not the 763 body';
  END IF;
  EXECUTE v_old_cd;
  EXECUTE v_old_cdn;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid_cd;
  IF md5(v_src) <> c_pre_cd THEN
    RAISE EXCEPTION '763 rollback aborted: restored complete_delivery does not match the pre-image';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid_cdn;
  IF md5(v_src) <> c_pre_cdn THEN
    RAISE EXCEPTION '763 rollback aborted: restored complete_delivery_no_code does not match the pre-image';
  END IF;
END
$rollback$;
