-- 587 (a, additive): safe to apply BEFORE the combined build is published.
-- Old app builds keep working: nothing is revoked or dropped from existing readers.
-- 587 (b) is migration 588 (destructive part), applied only after adoption.
-- Idempotent. No top-level BEGIN/COMMIT (applier wraps).

-- T3b (additive half): service_reviews public list through a view without
-- user_id/booking_id. Owner-definer view (no security_invoker) so it reads the
-- base table past RLS. The old public SELECT policy on the base table stays
-- until 588, so old builds keep reading the table.
CREATE OR REPLACE VIEW public.service_reviews_public
  WITH (security_barrier = true) AS
  SELECT id, category_type, provider_id, user_name, rating, comment, created_at, updated_at
    FROM public.service_reviews;
REVOKE ALL ON public.service_reviews_public FROM PUBLIC;
GRANT SELECT ON public.service_reviews_public TO anon, authenticated, service_role;

-- Own/admin SELECT policies (additive; they become the only base-table readers in 588).
DROP POLICY IF EXISTS service_reviews_select_own ON public.service_reviews;
DROP POLICY IF EXISTS service_reviews_select_admin ON public.service_reviews;
CREATE POLICY service_reviews_select_own ON public.service_reviews
  AS PERMISSIVE FOR SELECT TO authenticated USING (auth.uid() = user_id);
CREATE POLICY service_reviews_select_admin ON public.service_reviews
  AS PERMISSIVE FOR SELECT TO authenticated USING (public.is_admin());

-- T5: leftover test stubs (unused by client, tests or migrations), executable by authenticated.
DROP FUNCTION IF EXISTS public.geo_test_alpha(double precision, double precision);
DROP FUNCTION IF EXISTS public.geo_test_beta(double precision, double precision, integer, double precision);

-- F1: order_items had only the customer-own SELECT policy, so the merchant dashboard's
-- orders + order_items(...) embed returned empty item lists. Same access as the orders policies:
-- merchant owner (_owns_merchant_row, as orders) and scoped admin (ORDER_VIEW + region scope).
-- Staff and drivers get no direct policy: orders has none for them either (staff use staff_* RPCs,
-- drivers use delivery RPCs), so a policy here would not make any embed work.
DROP POLICY IF EXISTS order_items_select_merchant_owner ON public.order_items;
CREATE POLICY order_items_select_merchant_owner ON public.order_items
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.orders o
                  WHERE o.id = order_items.order_id
                    AND public._owns_merchant_row(o.merchant_id)));
DROP POLICY IF EXISTS order_items_select_admin ON public.order_items;
CREATE POLICY order_items_select_admin ON public.order_items
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.orders o
                  WHERE o.id = order_items.order_id
                    AND public.admin_has_permission('ORDER_VIEW')
                    AND public._admin_write_scope(public._merchant_region_id(o.merchant_id))));
