-- Rollback for 1415. No BEGIN/COMMIT: the applier wraps this.
DROP TRIGGER IF EXISTS trg_merchants_fulfillment_change_cannot_strand ON public.merchants;
DROP FUNCTION IF EXISTS public.merchants_fulfillment_change_cannot_strand();
