-- 781: who may read a delivery proof, and a proof read that leaves a trace.
--
-- Three findings on the 531/537 proof objects:
--   1. The admin clause of _delivery_proof_read_allowed was is_admin() plus
--      region scope and no permission at all, so any admin could read any
--      proof in his region whatever he was allowed to do - the same class as
--      779. It now also needs DRIVER_VIEW on the ride's region, held by an
--      explicit owner-sourced grant: the default matrix gives DRIVER_VIEW to
--      every active admin, so has_permission alone would change nothing. Scope
--      is kept as it was.
--   2. There was no merchant clause: the party who paid could not see the
--      evidence when a customer disputed a non-delivery. The merchant who owns
--      the order behind the ride can now read it, and only that merchant.
--   3. delivery_proof_access_log only recorded admin_get_delivery_proof
--      metadata lookups; the photo itself is read through the storage API and
--      left no trace. The bucket's SELECT policy now goes through a wrapper
--      that appends a log row for every allowed read - customer, captain,
--      merchant, admin or owner - deduped to one row per actor per ride per
--      five minutes so a page of thumbnails cannot flood it. A failed log
--      write never fails the read.
--
-- What still cannot be logged, said plainly: a read by service_role or by a
-- server process that bypasses RLS does not pass through the policy, so it
-- leaves no row. Nothing in this migration can change that.
--
-- Not touched: upload authorization, the no-delete/no-update posture, the
-- append-only triggers, and the proof fields guard.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).

-- ------------------------------------------------------------------ preflight --
DO $g781$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public._delivery_proof_read_allowed(text)') IS NULL THEN
    RAISE EXCEPTION '781 aborted: _delivery_proof_read_allowed(text) is missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public._delivery_proof_read_allowed(text)'));
  IF position('_storage_uuid_segment' in v_def) = 0 OR position('_admin_scope_allows' in v_def) = 0 THEN
    RAISE EXCEPTION '781 aborted: _delivery_proof_read_allowed is not the 531 body - reconcile drift first';
  END IF;
  IF to_regclass('public.delivery_proof_access_log') IS NULL THEN
    RAISE EXCEPTION '781 aborted: delivery_proof_access_log is missing';
  END IF;
  IF to_regprocedure('public.owner_list_delivery_proof_access(uuid,integer)') IS NULL THEN
    RAISE EXCEPTION '781 aborted: the owner read of the log is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
              WHERE n.nspname = 'public' AND p.proname = '_delivery_proof_read_and_log') THEN
    RAISE EXCEPTION '781 aborted: _delivery_proof_read_and_log already exists - reconcile first';
  END IF;
END
$g781$;

-- ------------------------------------------- 1 + 2. the read gate, narrowed --
CREATE OR REPLACE FUNCTION public._delivery_proof_read_allowed(p_name text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
 SELECT auth.uid() IS NOT NULL AND EXISTS (
   SELECT 1
     FROM public.rides r
     LEFT JOIN public.users u ON u.id = r.rider_id
    WHERE r.id = public._storage_uuid_segment(p_name,1)
      AND (
        -- the customer the delivery was for
        r.rider_id = auth.uid()
        OR public._is_owner_uid(auth.uid())
        -- the captain who uploaded this very folder
        OR EXISTS (SELECT 1 FROM public.drivers d
                    WHERE d.id = r.driver_id AND d.user_id = auth.uid()
                      AND public._storage_uuid_segment(p_name,2) = auth.uid())
        -- 781: the merchant who owns the order behind the ride, and only him
        OR EXISTS (SELECT 1 FROM public.orders o
                     JOIN public.merchants m ON m.id = o.merchant_id
                    WHERE o.id = r.order_id AND m.owner_user_id = auth.uid())
        -- 781: a dispute reviewer needs DRIVER_VIEW by an explicit,
        -- owner-sourced grant for the ride's region, not by the default
        -- matrix every active admin already has. Same rule as 744 R1 and 767:
        -- the default does not count, so the owner decides who reviews proofs.
        OR (public.is_admin()
            AND public._admin_scope_allows(u.region_id)
            AND EXISTS (SELECT 1 FROM public.admin_permission_grants g
                         WHERE g.admin_id = auth.uid()
                           AND g.permission = 'DRIVER_VIEW'
                           AND (g.region_id IS NULL
                                OR public._region_within(g.region_id, u.region_id))))
      )
 );
$function$;
REVOKE ALL ON FUNCTION public._delivery_proof_read_allowed(text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public._delivery_proof_read_allowed(text) TO authenticated;

-- --------------------------------------------- 3. a proof read leaves a trace --
CREATE INDEX IF NOT EXISTS ix_dpal_ride_actor_time
  ON public.delivery_proof_access_log(ride_id, actor_id, accessed_at DESC);

CREATE OR REPLACE FUNCTION public._delivery_proof_read_and_log(p_name text)
 RETURNS boolean
 LANGUAGE plpgsql
 VOLATILE
 SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  v_ride uuid;
BEGIN
  IF NOT public._delivery_proof_read_allowed(p_name) THEN
    RETURN false;
  END IF;
  v_ride := public._storage_uuid_segment(p_name,1);
  -- The log is evidence: a failure to write it must never break the read, and
  -- one actor reading the same proof repeatedly is one access, not ten.
  BEGIN
    INSERT INTO public.delivery_proof_access_log(ride_id, actor_id)
    SELECT v_ride, auth.uid()
     WHERE v_ride IS NOT NULL
       AND NOT EXISTS (
         SELECT 1 FROM public.delivery_proof_access_log l
          WHERE l.ride_id = v_ride
            AND l.actor_id = auth.uid()
            AND l.accessed_at > now() - interval '5 minutes');
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._delivery_proof_read_and_log(text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public._delivery_proof_read_and_log(text) TO authenticated;

DROP POLICY IF EXISTS delivery_proofs_select ON storage.objects;
CREATE POLICY delivery_proofs_select ON storage.objects AS PERMISSIVE FOR SELECT TO authenticated
 USING (bucket_id = 'delivery-proofs' AND public._delivery_proof_read_and_log(name));
