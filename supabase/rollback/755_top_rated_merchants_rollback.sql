-- Rollback for 755 (top-rated merchants in the customer's area).
-- Drops the RPC only. The §1 backfill is deliberately NOT reversed: it is a
-- data correction (recomputing rating/total_reviews from the reviews table);
-- reversing it would reintroduce the legacy fake 5.0 ratings (V1-047).
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
DROP FUNCTION IF EXISTS public.top_rated_merchants(double precision, double precision, double precision, integer, integer);
