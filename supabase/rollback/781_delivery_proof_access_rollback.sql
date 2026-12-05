-- Rollback for 781: the proof read gate goes back to the 531 body (is_admin()
-- plus scope, no permission, no merchant clause), the bucket policy goes back
-- to calling it directly, and the logging wrapper and its index are dropped.
--
-- Not reversible: the access-log rows the wrapper wrote stay. They are
-- evidence and the table is append-only; nothing here deletes them.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $r781$
BEGIN
  IF to_regprocedure('public._delivery_proof_read_allowed(text)') IS NULL THEN
    RAISE EXCEPTION '781 rollback aborted: _delivery_proof_read_allowed(text) is missing';
  END IF;
END
$r781$;

DROP FUNCTION IF EXISTS public._delivery_proof_read_and_log(text);
DROP INDEX IF EXISTS public.ix_dpal_ride_actor_time;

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
