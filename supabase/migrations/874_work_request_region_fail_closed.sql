-- 874: the application read gate fails closed for a region-scoped reviewer.
--
-- WHY. _can_review_applications (555) passed every request whose region is NULL
-- for every reviewer, because its gate was
--   p_region_id IS NULL OR g.region_id IS NULL OR g.region_id = p_region_id
-- and work_requests.region_id is written in exactly one place on master
-- (525_area_admin.sql line 242, the area_admin flow). A member's own application
-- never carries one. So a governorate admin holding a MEMBER_MODERATE grant on
-- Giza read every member application in the country - in the review list, in the
-- pending counts, and in the detail read. 555's own header says it: "region
-- scoping is inert while work_requests.region_id is NULL".
--
-- WHAT. One predicate, in the one gate all three readers call:
--   * an unscoped grant (g.region_id IS NULL) still reads every request;
--   * a grant that names a region reads only requests whose region equals it;
--   * a request with no region is visible to the owner and to unscoped
--     reviewers, and to nobody else.
--
-- WHAT THIS MAKES TRUE AND WHAT IT DOES NOT. Region scoping now fails closed: a
-- reviewer whose grant names a region sees nothing he cannot place in it. It
-- stays empty for member applications until an application carries a region,
-- because nothing on master writes work_requests.region_id for one. This
-- migration stops the over-visibility; it does not create the data, and nobody
-- should read it later as scoping working end to end.
--
-- WHO CAN REACH IT, BEFORE AND AFTER. The same callers, fewer rows. No grant, no
-- new code path, no caller gains a row: narrowing only.
--
-- The decision surface needs no change here. decide_work_request (525) refuses
-- everyone but the owner before it reads the row, so a region-scoped reviewer
-- cannot decide anything today; the test pins that rather than assuming it.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF to_regprocedure('public._can_review_applications(uuid)') IS NULL
     OR to_regclass('public.admin_permission_grants') IS NULL
     OR to_regclass('public.admin_management') IS NULL THEN
    RAISE EXCEPTION '874 aborted: 555 gate objects missing';
  END IF;
END $a0$;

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
               AND (g.region_id IS NULL
                    OR (p_region_id IS NOT NULL AND g.region_id = p_region_id))
          ));
$f$;
REVOKE ALL ON FUNCTION public._can_review_applications(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._can_review_applications(uuid) TO service_role;
