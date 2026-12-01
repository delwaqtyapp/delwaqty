-- Rollback for 563: restore the open authenticated SELECT policy.
DROP POLICY IF EXISTS inventory_select_merchant ON public.product_inventory;
CREATE POLICY inventory_select_merchant ON public.product_inventory
  AS PERMISSIVE FOR SELECT TO authenticated USING (true);

-- re-pin product_inventory to the restored (pre-563) open-read surface so the
-- 471 pin check passes again (556 rollback pattern).
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('product_inventory', public._cashier_policy_set_md5('product_inventory'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
