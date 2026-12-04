-- 733: the shop orders counter finally moves (R4-M09).
--
-- The gap (verified live 2026-12-04): merchants.total_orders is NEVER
-- incremented by any writer — the guard (trg_merchant_guard_sensitive)
-- says it is "managed by the order engine", but no engine writes it.
-- A shop with delivered + paid orders shows "0 orders". The admin side
-- reads the same column (merchants_public view), so this one fix covers
-- both the merchant and the admin displays; no second counter fix must
-- be built anywhere else.
--
-- Fix: a trigger on orders AFTER UPDATE OF status. The delivery
-- transition (any status -> delivered) increments the merchant's
-- total_orders by one; the reverse transition (delivered -> anything)
-- decrements it (floor 0), so the column stays equal to the count of
-- delivered orders even if a row is ever moved out of delivered by hand.
-- A repeat write of the same status changes nothing.
-- The function is SECURITY DEFINER, so the merchants guard (which only
-- blocks current_user 'authenticated'/'anon' non-admins) lets the update
-- through — the same mechanism update_my_storefront already relies on.
-- The backfill below sets every merchant's counter to its true delivered
-- count. Semantic: delivered orders count (fulfilment complete); payment
-- status is a settlement concern, not a track-record one.
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Rollback: supabase/rollback/733_merchant_total_orders_rollback.sql
-- (drops the trigger + function; the backfill is one-way by design).

CREATE OR REPLACE FUNCTION public.sync_merchant_total_orders()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.status = 'delivered' AND OLD.status IS DISTINCT FROM 'delivered' THEN
    UPDATE public.merchants
       SET total_orders = total_orders + 1
     WHERE id = NEW.merchant_id;
  ELSIF OLD.status = 'delivered' AND NEW.status IS DISTINCT FROM 'delivered' THEN
    UPDATE public.merchants
       SET total_orders = GREATEST(total_orders - 1, 0)
     WHERE id = NEW.merchant_id;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_sync_merchant_total_orders ON public.orders;
CREATE TRIGGER trg_sync_merchant_total_orders
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.sync_merchant_total_orders();

-- Backfill: every merchant's counter equals its true delivered count.
UPDATE public.merchants m
   SET total_orders = s.cnt
  FROM (SELECT merchant_id, count(*) AS cnt
          FROM public.orders WHERE status = 'delivered' GROUP BY merchant_id) s
 WHERE m.id = s.merchant_id
   AND m.total_orders IS DISTINCT FROM s.cnt;

UPDATE public.merchants m
   SET total_orders = 0
 WHERE m.total_orders <> 0
   AND NOT EXISTS (SELECT 1 FROM public.orders o
                    WHERE o.merchant_id = m.id AND o.status = 'delivered');

NOTIFY pgrst, 'reload schema';
