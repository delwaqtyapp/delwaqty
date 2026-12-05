-- Rollback for 758: the four shop-side SELECT policies go back to the bare
-- is_admin() arm they carried before 758.
--
-- This re-opens the cross-region read on purpose (that is what a rollback
-- means): every active admin, a village admin included, again reads staff
-- audit rows, dine-in tables, inventory and provider reviews of every region.
-- Use it only to get out of a broken forward apply.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).
-- To go forward again, re-apply supabase/migrations/758_admin_scope_shop_data_policies.sql.

-- -------------------------------------------------------------- shop reads --
DROP POLICY IF EXISTS merchant_staff_events_owner_read ON public.merchant_staff_events;
CREATE POLICY merchant_staff_events_owner_read ON public.merchant_staff_events
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin());

DROP POLICY IF EXISTS dine_in_tables_read ON public.dine_in_tables;
CREATE POLICY dine_in_tables_read ON public.dine_in_tables FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin()
         OR public.staff_pos_read_ok(merchant_id, branch_id));

DROP POLICY IF EXISTS inventory_select_merchant ON public.product_inventory;
CREATE POLICY inventory_select_merchant ON public.product_inventory
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.is_active_staff(merchant_id)
         OR public.is_admin());

DROP POLICY IF EXISTS service_reviews_select_admin ON public.service_reviews;
CREATE POLICY service_reviews_select_admin ON public.service_reviews
  AS PERMISSIVE FOR SELECT TO authenticated USING (public.is_admin());

-- product_inventory is pinned by 471 and the pin hashes policy bodies, so
-- restoring the old body drifts it: re-pin here too (752 / 704 / 757 pattern).
INSERT INTO public.cashier_policy_pins(table_name, pin)
SELECT 'product_inventory', public._cashier_policy_set_md5('product_inventory')
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
