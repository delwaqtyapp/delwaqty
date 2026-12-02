-- Rollback for 618: drops the one-per-customer-per-product index. The
-- per-order unique index from 545 (reviews_one_per_order_product) stays.
-- No BEGIN/COMMIT: the applier owns the transaction.
DROP INDEX IF EXISTS public.reviews_one_per_user_product;
