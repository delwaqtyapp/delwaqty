-- Rollback for 721_products_category_from_merchant_type.sql (R4-09).
-- Drops the insert trigger and its function. Categories filled by the
-- backfill or the trigger stay as they are (they are real data now, and the
-- merchant can edit them); the rollback only stops new products from
-- inheriting a category. Re-runnable.
DROP TRIGGER IF EXISTS trg_products_fill_category ON public.products;
DROP FUNCTION IF EXISTS public.products_fill_category_from_merchant();
