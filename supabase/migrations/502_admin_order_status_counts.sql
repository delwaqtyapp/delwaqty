-- 502: read-only order counts by status for the admin orders screen (stat cards).
--  * Admin only: a caller that is not an active admin gets 'forbidden'.
--  * SECURITY INVOKER on purpose: the orders RLS policy ("Admins can view all orders", ORDER_VIEW plus regional
--    write scope) filters the rows, so the counts always equal what that admin can list. A SECURITY DEFINER
--    version would need to re-implement the scope rule and could leak counts outside it.
--  * Returns only a status label and two counts: no order, user or merchant data.
--  * "today" is the current day in Africa/Cairo (platform timezone, currency EGP).
--  * search_path pinned; execute revoked from PUBLIC and anon, granted to authenticated only.
CREATE OR REPLACE FUNCTION public.admin_order_status_counts()
 RETURNS TABLE(status text, total bigint, today bigint)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_day_start timestamptz :=
    date_trunc('day', now() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo';
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
    SELECT o.status::text,
           count(*)::bigint,
           (count(*) FILTER (WHERE o.created_at >= v_day_start))::bigint
      FROM public.orders o
     GROUP BY o.status;
END
$function$;

REVOKE ALL ON FUNCTION public.admin_order_status_counts() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_order_status_counts() FROM anon;
GRANT EXECUTE ON FUNCTION public.admin_order_status_counts() TO authenticated;
