-- Rollback for 1415. No BEGIN/COMMIT: the applier wraps this.
--
-- The helper is RESTORED to 1408's exact definition - `>` and the full stores payload - rather than dropped:
-- 1408's two RPCs still call it, and a rollback that drops a function another applied migration depends on is
-- worse than no rollback at all.
CREATE OR REPLACE FUNCTION public._fulfillment_open_baskets(
  p_merchant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT coalesce(jsonb_agg(basket ORDER BY started_at), '[]'::jsonb)
    FROM (
      SELECT min(o.created_at) AS started_at,
             jsonb_build_object(
               'checkout_group_id', o.checkout_group_id,
               'started_at', min(o.created_at),
               'stores', jsonb_agg(jsonb_build_object(
                           'merchant_id', o.merchant_id,
                           'merchant_name', o.merchant_name) ORDER BY o.created_at)
             ) AS basket
        FROM public.orders o
       WHERE o.checkout_group_id IN (
               SELECT s.checkout_group_id
                 FROM public.orders s
                WHERE s.merchant_id = p_merchant_id
                  AND s.checkout_group_id IS NOT NULL)
       GROUP BY o.checkout_group_id
      HAVING min(o.created_at) > now() - interval '30 minutes'
    ) open_baskets;
$function$;

REVOKE ALL ON FUNCTION public._fulfillment_open_baskets(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._fulfillment_open_baskets(uuid) TO service_role;

DROP TRIGGER IF EXISTS trg_merchants_fulfillment_change_cannot_strand ON public.merchants;
DROP FUNCTION IF EXISTS public.merchants_fulfillment_change_cannot_strand();
