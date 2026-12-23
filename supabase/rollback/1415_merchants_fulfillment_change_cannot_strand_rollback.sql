-- Rollback for 1415. No BEGIN/COMMIT: the applier wraps this.
--
-- THIS ROLLBACK RESTORES THE DISCLOSURE. Read that again before running it: 1415 stopped the helper from
-- returning merchant_id and merchant_name for the other stores in a basket, and undoing 1415 puts them back,
-- so every MERCHANT_EDIT caller of 1408's two RPCs sees other merchants' names again. That is the old state,
-- restored on purpose - a rollback that silently put a leak back would be worse than one that says so - and
-- the NOTICE below says it to whoever is at the keyboard, because a person rolling this back at 2am is
-- firefighting and will not read this header.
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

DO $notice$
BEGIN
  RAISE NOTICE '1415 rolled back. public._fulfillment_open_baskets is back to 1408''s definition: it returns the full stores payload again (merchant_id, merchant_name) and keeps a group on > now() - 30 minutes. The disclosure is restored, not merely un-fixed.';
END
$notice$;
