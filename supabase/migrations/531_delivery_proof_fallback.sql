-- 531 (needs A0 + review gates): proof of delivery fallback (#16).
--
-- The code check (delivery_handoff_challenges, complete_delivery 5-arg,
-- _verify_delivery_handoff) already exists. This adds:
--  1. proof_method / no_code_reason on rides, so every completed delivery
--     records HOW it was proven ('code' or 'photo_no_code').
--  2. complete_delivery_no_code(ride, driver, photo_path, reason): the
--     captain finishes with a door photo + reason when the customer is
--     absent or the code fails. Not blocking, always flagged.
--  3. private bucket delivery-proofs, path <ride_id>/<driver_user_id>/<file>.
--     Only the assigned captain can upload; the delivery customer's region admin,
--     owner, and the ride's customer can read.
--  4. admin_get_delivery_proof(ride): method, reason, verified_at, photo path
--     for scoped admins (dispute view).
-- Existing complete_delivery stays unchanged and still stamps 'code'.

ALTER TABLE public.rides
  ADD COLUMN IF NOT EXISTS proof_method text,
  ADD COLUMN IF NOT EXISTS no_code_reason text;
ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_proof_method_check;
ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_no_code_reason_check;
ALTER TABLE public.rides
  ADD CONSTRAINT rides_proof_method_check
    CHECK (proof_method IS NULL OR proof_method IN ('code', 'photo_no_code')),
  ADD CONSTRAINT rides_no_code_reason_check
    CHECK (no_code_reason IS NULL OR char_length(btrim(no_code_reason)) BETWEEN 3 AND 300);

-- Stamps 'code' on the existing completion path without rewriting
-- complete_delivery, and blocks direct client writes to the new columns.
-- NOT security definer on purpose: current_user is the caller's role for a
-- direct client UPDATE, and the function owner inside the definer RPCs.
CREATE OR REPLACE FUNCTION public._stamp_proof_method_code()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user IN ('authenticated', 'anon')
     AND ((TG_OP = 'INSERT' AND (NEW.proof_method IS NOT NULL OR NEW.no_code_reason IS NOT NULL))
       OR (TG_OP = 'UPDATE' AND (NEW.proof_method IS DISTINCT FROM OLD.proof_method
          OR NEW.no_code_reason IS DISTINCT FROM OLD.no_code_reason))) THEN
    RAISE EXCEPTION 'proof fields are set by the server only';
  END IF;
  IF TG_OP = 'UPDATE' AND current_user IN ('authenticated','anon')
     AND OLD.proof_method = 'photo_no_code'
     AND NEW.delivery_proof_url IS DISTINCT FROM OLD.delivery_proof_url THEN
    RAISE EXCEPTION 'recorded delivery evidence is immutable';
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_stamp_proof_method_code ON public.rides;
CREATE TRIGGER trg_stamp_proof_method_code
  BEFORE INSERT OR UPDATE ON public.rides
  FOR EACH ROW EXECUTE FUNCTION public._stamp_proof_method_code();
REVOKE ALL ON FUNCTION public._stamp_proof_method_code() FROM PUBLIC, anon, authenticated;

-- Runs after the invoker guard (trigger names sort alphabetically).
-- Trigger-only DEFINER can inspect challenges without a client SELECT grant.
CREATE OR REPLACE FUNCTION public._stamp_verified_dropoff_code()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.status = 'completed' AND OLD.status IS DISTINCT FROM 'completed'
     AND NEW.proof_method IS NULL AND NEW.service_type IS DISTINCT FROM 'ride'
     AND EXISTS (SELECT 1 FROM public.delivery_handoff_challenges c WHERE c.ride_id=NEW.id AND c.stage='dropoff' AND c.verified_at IS NOT NULL) THEN
    NEW.proof_method := 'code';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._stamp_verified_dropoff_code() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS zz_stamp_verified_dropoff_code ON public.rides;
CREATE TRIGGER zz_stamp_verified_dropoff_code BEFORE UPDATE ON public.rides
 FOR EACH ROW EXECUTE FUNCTION public._stamp_verified_dropoff_code();

CREATE OR REPLACE FUNCTION public.complete_delivery_no_code(
  p_ride_id uuid,
  p_driver_id uuid,
  p_photo_path text,
  p_reason text,
  p_final_distance numeric DEFAULT NULL::numeric
)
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
REVOKE ALL ON FUNCTION public.complete_delivery_no_code(uuid, uuid, text, text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.complete_delivery_no_code(uuid, uuid, text, text, numeric) TO authenticated;

-- ---------- bucket + policies ----------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('delivery-proofs', 'delivery-proofs', false, 10485760, ARRAY['image/jpeg','image/png','image/webp'])
ON CONFLICT (id) DO NOTHING;
UPDATE storage.buckets SET public = false WHERE id = 'delivery-proofs' AND public IS DISTINCT FROM false;

-- Path: <ride_id>/<driver user id>/<file>.
DROP POLICY IF EXISTS delivery_proofs_insert_driver ON storage.objects;
CREATE POLICY delivery_proofs_insert_driver ON storage.objects
  AS PERMISSIVE FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'delivery-proofs'::text
    AND public._storage_uuid_segment(name, 2) = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.rides r JOIN public.drivers d ON d.id = r.driver_id
       WHERE r.id = public._storage_uuid_segment(name, 1)
         AND d.user_id = auth.uid()
         AND r.status = 'inTrip' AND r.service_type IS NOT NULL AND r.service_type <> 'ride')
  );

-- SECURITY DEFINER avoids caller RLS on users/ride joins hiding scoped proof access.
CREATE OR REPLACE FUNCTION public._delivery_proof_read_allowed(p_name text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
 SELECT auth.uid() IS NOT NULL AND EXISTS (
   SELECT 1 FROM public.rides r LEFT JOIN public.users u ON u.id=r.rider_id
   WHERE r.id=public._storage_uuid_segment(p_name,1) AND (
     r.rider_id=auth.uid() OR public._is_owner_uid(auth.uid())
     OR EXISTS(SELECT 1 FROM public.drivers d WHERE d.id=r.driver_id AND d.user_id=auth.uid()
         AND public._storage_uuid_segment(p_name,2)=auth.uid())
     OR (public.is_admin() AND public._admin_scope_allows(u.region_id))
   )
 );
$function$;
REVOKE ALL ON FUNCTION public._delivery_proof_read_allowed(text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public._delivery_proof_read_allowed(text) TO authenticated;
DROP POLICY IF EXISTS delivery_proofs_select ON storage.objects;
CREATE POLICY delivery_proofs_select ON storage.objects AS PERMISSIVE FOR SELECT TO authenticated
 USING (bucket_id='delivery-proofs' AND public._delivery_proof_read_allowed(name));
-- No UPDATE/DELETE policy: proofs are immutable evidence.

-- ---------- admin dispute view ----------
CREATE OR REPLACE FUNCTION public.admin_get_delivery_proof(p_ride_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.rides%ROWTYPE; c public.delivery_handoff_challenges%ROWTYPE; v_region uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.rides WHERE id = p_ride_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'delivery not found' USING ERRCODE = 'P0002';
  END IF;
  SELECT u.region_id INTO v_region FROM public.users u WHERE u.id = r.rider_id;
  IF NOT public._admin_scope_allows(v_region) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO c FROM public.delivery_handoff_challenges
   WHERE ride_id = p_ride_id AND stage = 'dropoff';
  -- The code itself is never returned.
  RETURN jsonb_build_object(
    'ride_id', p_ride_id,
    'proof_method', r.proof_method,
    'no_code_reason', r.no_code_reason,
    'delivered_at', r.delivered_at,
    'code_verified_at', c.verified_at,
    'code_attempts', c.attempts,
    'photo_path', CASE WHEN r.proof_method = 'photo_no_code' THEN r.delivery_proof_url END);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_get_delivery_proof(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_delivery_proof(uuid) TO authenticated;

