-- Rollback for 563: restore the open authenticated SELECT policy.
DROP POLICY IF EXISTS inventory_select_merchant ON public.product_inventory;
CREATE POLICY inventory_select_merchant ON public.product_inventory
  AS PERMISSIVE FOR SELECT TO authenticated USING (true);
