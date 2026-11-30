-- 537 (needs A0 + review gates): hardening of the 531 delivery-proof objects.
-- Numbers 533, 535 and 536 are reserved for the held payment and delegation work.
--  1. Evidence guard: a client can no longer set or change delivery_proof_url in any
--     direction (INSERT with a value, NULL to value, value to anything), whatever the
--     proof method (531 guarded photo_no_code only). Only server paths write it
--     (complete_delivery_no_code). Clients never write this column today (lib/ only reads it).
--  2. Header comment of the guard function corrected (it guards fields, it does not
--     stamp; the stamp is zz_stamp_verified_dropoff_code).
--  3. Upload count: at most 5 objects per ride and captain folder in delivery-proofs.
--     SOFT cap: READ COMMITTED with no lock, so concurrent uploads can overshoot slightly.
--     Segments are compared as parsed uuids, so uppercase paths count too.
--  4. Audit reads: admin_get_delivery_proof logs every call (admin, owner) in
--     delivery_proof_access_log. No client grants, RLS on, no photo path in the log.
--     Append-only (update, delete and truncate are blocked by triggers). The owner reads it
--     through owner_list_delivery_proof_access. No purge: it is evidence, kept indefinitely.

-- 1 + 2 ----------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._stamp_proof_method_code()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- Guards the proof fields against direct client writes. It does not stamp the
-- proof method; the 'code' stamp is done by zz_stamp_verified_dropoff_code.
-- NOT security definer on purpose: current_user is the caller's role for a
-- direct client UPDATE, and the function owner inside the definer RPCs.
BEGIN
  IF current_user IN ('authenticated', 'anon')
     AND ((TG_OP = 'INSERT' AND (NEW.proof_method IS NOT NULL OR NEW.no_code_reason IS NOT NULL))
       OR (TG_OP = 'UPDATE' AND (NEW.proof_method IS DISTINCT FROM OLD.proof_method
          OR NEW.no_code_reason IS DISTINCT FROM OLD.no_code_reason))) THEN
    RAISE EXCEPTION 'proof fields are set by the server only';
  END IF;
  IF current_user IN ('authenticated','anon')
     AND ((TG_OP = 'INSERT' AND NEW.delivery_proof_url IS NOT NULL)
       OR (TG_OP = 'UPDATE' AND NEW.delivery_proof_url IS DISTINCT FROM OLD.delivery_proof_url)) THEN
    RAISE EXCEPTION 'recorded delivery evidence is immutable';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._stamp_proof_method_code() FROM PUBLIC, anon, authenticated;

-- 3 --------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._delivery_proof_upload_count_ok(p_name text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
 -- Only the caller's own folder (no count oracle for other folders). Parsed uuid
 -- segments are compared, so an uppercase path cannot dodge the count.
 SELECT public._storage_uuid_segment(p_name,2) = auth.uid()
    AND (SELECT count(*) FROM storage.objects o
          WHERE o.bucket_id = 'delivery-proofs'
            AND public._storage_uuid_segment(o.name,1) = public._storage_uuid_segment(p_name,1)
            AND public._storage_uuid_segment(o.name,2) = public._storage_uuid_segment(p_name,2)) < 5;
$function$;
REVOKE ALL ON FUNCTION public._delivery_proof_upload_count_ok(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._delivery_proof_upload_count_ok(text) TO authenticated;

DROP POLICY IF EXISTS delivery_proofs_insert_driver ON storage.objects;
CREATE POLICY delivery_proofs_insert_driver ON storage.objects
  AS PERMISSIVE FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'delivery-proofs'::text
    AND public._storage_uuid_segment(name, 2) = auth.uid()
    AND public._delivery_proof_upload_count_ok(name)
    AND EXISTS (
      SELECT 1 FROM public.rides r JOIN public.drivers d ON d.id = r.driver_id
       WHERE r.id = public._storage_uuid_segment(name, 1)
         AND d.user_id = auth.uid()
         AND r.status = 'inTrip' AND r.service_type IS NOT NULL AND r.service_type <> 'ride')
  );

-- 4 --------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.delivery_proof_access_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  ride_id uuid NOT NULL,
  actor_id uuid NOT NULL,
  accessed_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE public.delivery_proof_access_log FROM PUBLIC, anon, authenticated;
ALTER TABLE public.delivery_proof_access_log ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public._delivery_proof_log_append_only()
 RETURNS trigger LANGUAGE plpgsql
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'delivery proof access log is append-only';
END;
$function$;
REVOKE ALL ON FUNCTION public._delivery_proof_log_append_only() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS dpal_no_update_delete ON public.delivery_proof_access_log;
CREATE TRIGGER dpal_no_update_delete BEFORE UPDATE OR DELETE ON public.delivery_proof_access_log
  FOR EACH ROW EXECUTE FUNCTION public._delivery_proof_log_append_only();
DROP TRIGGER IF EXISTS dpal_no_truncate ON public.delivery_proof_access_log;
CREATE TRIGGER dpal_no_truncate BEFORE TRUNCATE ON public.delivery_proof_access_log
  FOR EACH STATEMENT EXECUTE FUNCTION public._delivery_proof_log_append_only();

CREATE OR REPLACE FUNCTION public.owner_list_delivery_proof_access(p_ride_id uuid DEFAULT NULL, p_limit integer DEFAULT 100)
 RETURNS TABLE(ride_id uuid, actor_id uuid, accessed_at timestamptz)
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY SELECT l.ride_id, l.actor_id, l.accessed_at FROM public.delivery_proof_access_log l
   WHERE p_ride_id IS NULL OR l.ride_id = p_ride_id
   ORDER BY l.accessed_at DESC LIMIT LEAST(GREATEST(COALESCE(p_limit,100),1),500);
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_list_delivery_proof_access(uuid,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_list_delivery_proof_access(uuid,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_get_delivery_proof(p_ride_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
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
  INSERT INTO public.delivery_proof_access_log(ride_id, actor_id) VALUES (p_ride_id, auth.uid());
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

-- Kept on the 535 gate list: admin_get_delivery_proof still gates on is_admin() plus region scope.
