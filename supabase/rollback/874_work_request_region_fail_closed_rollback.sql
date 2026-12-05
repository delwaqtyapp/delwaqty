-- Rollback for 874: restore the 555 gate exactly as it was, so a request with no
-- region passes for every reviewer again.

-- The restore runs inside the same block as the check that the live body is the
-- 874 one and the check that the restored body is the 555 one.

-- _can_review_applications: the fail-closed predicate comes back out, 555 returns.
DO $r874$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public._can_review_applications(uuid)') IS NULL THEN
    RAISE EXCEPTION 'r874: public._can_review_applications(uuid) is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public._can_review_applications(uuid)'::regprocedure);
  IF position('p_region_id IS NOT NULL AND g.region_id = p_region_id' in v_def) = 0 THEN
    RAISE EXCEPTION 'r874: the live body is not the one this rollback undoes (no % in it), nothing restored', 'p_region_id IS NOT NULL AND g.region_id = p_region_id';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public._can_review_applications(p_region_id uuid DEFAULT NULL::uuid)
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
$ddl$;
  v_def := pg_get_functiondef('public._can_review_applications(uuid)'::regprocedure);
  IF position('p_region_id IS NOT NULL AND g.region_id = p_region_id' in v_def) > 0 THEN
    RAISE EXCEPTION 'r874 postcheck: the restored body still carries %', 'p_region_id IS NOT NULL AND g.region_id = p_region_id';
  END IF;
  IF position('p_region_id IS NULL' in v_def) = 0 THEN
    RAISE EXCEPTION 'r874 postcheck: the restored body lost %', 'p_region_id IS NULL';
  END IF;
END $r874$;
