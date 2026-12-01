-- Rollback for 587 (additive half): drops what 587 added. geo_test_alpha/beta (unused
-- test stubs) are intentionally NOT restored.
DROP POLICY IF EXISTS order_items_select_merchant_owner ON public.order_items;
DROP POLICY IF EXISTS order_items_select_admin ON public.order_items;
DROP POLICY IF EXISTS service_reviews_select_own ON public.service_reviews;
DROP POLICY IF EXISTS service_reviews_select_admin ON public.service_reviews;
DROP VIEW IF EXISTS public.service_reviews_public;
