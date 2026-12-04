-- 733 rollback: drop the counter trigger + function. The backfill is
-- one-way by design: it only set counters to their true delivered counts,
-- and reverting it would reintroduce the stuck-at-zero lie.
DROP TRIGGER IF EXISTS trg_sync_merchant_total_orders ON public.orders;
DROP FUNCTION IF EXISTS public.sync_merchant_total_orders();
NOTIFY pgrst, 'reload schema';
