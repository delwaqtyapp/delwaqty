-- Rollback for 874: restore the 555 gate exactly as it was, so a request with no
-- region passes for every reviewer again.

CREATE OR REPLACE FUNCTION public._can_review_applications(p_region_id uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT auth.uid() IS NOT NULL
     AND (public._is_owner_uid(auth.uid())
          OR EXISTS (
            SELECT 1
              FROM public.admin_permission_grants g
              JOIN public.admin_management m
                ON m.admin_id = g.admin_id AND m.is_active
             WHERE g.admin_id = auth.uid()
               AND g.permission = 'MEMBER_MODERATE'
               AND (p_region_id IS NULL
                    OR g.region_id IS NULL
                    OR g.region_id = p_region_id)
          ));
$f$;
REVOKE ALL ON FUNCTION public._can_review_applications(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._can_review_applications(uuid) TO service_role;
