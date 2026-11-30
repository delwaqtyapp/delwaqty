-- Restores the 531 bodies. The access log keeps its rows (audit evidence is never dropped).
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
REVOKE ALL ON FUNCTION public._stamp_proof_method_code() FROM PUBLIC, anon, authenticated;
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
DROP FUNCTION IF EXISTS public._delivery_proof_upload_count_ok(text);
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
DROP FUNCTION IF EXISTS public.owner_list_delivery_proof_access(uuid,integer);
-- The access log table, its append-only triggers and rows stay (audit evidence is never dropped).
