-- 1007_ops_scope_region_single_root_rollback.sql
--
-- Restores 361's body exactly: a NULL region resolves to the oldest root region by
-- created_at, with no check that there is only one. After this runs, a database
-- with two roots silently picks one again.
--
-- The function's signature, volatility, SECURITY DEFINER, search_path and ACL are
-- unchanged by both the migration and this rollback, so the ACL the function
-- already carries is what it keeps. Proved by running the round trip: the body md5
-- before the migration and after the rollback are the same string.

CREATE OR REPLACE FUNCTION public._ops_scope_region(p_region uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- NULL entity region: scope-check against the root region, which only the
  -- owner and country-level admins cover.
  SELECT COALESCE(p_region, (
    SELECT r.id FROM public.regions r
    WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1));
$function$;
