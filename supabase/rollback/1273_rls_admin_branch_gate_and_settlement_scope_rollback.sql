-- Rollback of 1273: restore the four policies to their pre-1273 text, then drop the two helpers
-- this migration created. Order matters: the settlements policy references
-- _admin_scope_region_ids(), so it is restored to is_admin_for_region() before the function is
-- dropped, or the DROP would fail on the dependency.
ALTER POLICY "Admins can view all orders" ON public.orders
  USING (admin_has_row_permission('ORDER_VIEW'::text, _merchant_region_id(merchant_id)) AND _admin_write_scope(_merchant_region_id(merchant_id)));
ALTER POLICY "Admins can update any order" ON public.orders
  USING (admin_has_row_permission('ORDER_MANAGE'::text, _merchant_region_id(merchant_id)) AND _admin_write_scope(_merchant_region_id(merchant_id)))
  WITH CHECK (admin_has_row_permission('ORDER_MANAGE'::text, _merchant_region_id(merchant_id)) AND _admin_write_scope(_merchant_region_id(merchant_id)));
ALTER POLICY order_payments_select ON public.order_payments
  USING (EXISTS (SELECT 1 FROM public.orders o WHERE o.id = order_payments.order_id
    AND (o.user_id = (SELECT auth.uid()) OR _is_merchant_owner_only(o.merchant_id)
         OR (admin_has_row_permission('ORDER_VIEW'::text, _merchant_region_id(o.merchant_id)) AND _admin_write_scope(_merchant_region_id(o.merchant_id))))));
ALTER POLICY settlements_admin_region ON public.platform_settlements
  USING (_is_country_admin_uid(auth.uid()) OR (_is_active_admin_uid(auth.uid()) AND region_id IS NOT NULL AND is_admin_for_region(region_id)));
DROP FUNCTION IF EXISTS public._admin_scope_region_ids();
DROP FUNCTION IF EXISTS public._rls_admin_gate_ok();
