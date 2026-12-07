-- Rollback for 1002: the three policies go back to a bare `is_admin()`.
--
-- This restores the pre-1002 text of every policy the migration rewrote, and
-- re-pins `product_inventory` afterwards. It is a deliberate security regression:
-- after it, any active admin, assigned to a region or not, reads these three
-- surfaces again. That is what a rollback is for, and it is why the file is not run
-- casually.
--
-- `inventory_select_merchant` is guarded because 989 drops `product_inventory` on the
-- pos-stock stack: on a database where the table is gone, the policy went with it and
-- there is nothing to restore.
--
-- No top-level BEGIN/COMMIT: the runner applies this inside one transaction, and a
-- file that commits its own would leave the statements after the guard unprotected.

-- ---------- dine-in tables ----------
DROP POLICY IF EXISTS dine_in_tables_read ON public.dine_in_tables;
CREATE POLICY dine_in_tables_read ON public.dine_in_tables FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin()
         OR public.staff_pos_read_ok(merchant_id, branch_id));

-- ---------- staff events ----------
DROP POLICY IF EXISTS merchant_staff_events_owner_read ON public.merchant_staff_events;
CREATE POLICY merchant_staff_events_owner_read ON public.merchant_staff_events FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin());

-- ---------- inventory, when the table is still there ----------
DO $rbi1002$
BEGIN
  IF to_regclass('public.product_inventory') IS NULL THEN
    RAISE NOTICE 'rollback 1002: product_inventory is gone (989 has run), so inventory_select_merchant is not restored';
    RETURN;
  END IF;

  DROP POLICY IF EXISTS inventory_select_merchant ON public.product_inventory;
  CREATE POLICY inventory_select_merchant ON public.product_inventory
    FOR SELECT TO authenticated
    USING (public.is_merchant_owner(merchant_id)
           OR public.is_active_staff(merchant_id)
           OR public.is_admin());

  INSERT INTO public.cashier_policy_pins(table_name, pin)
  VALUES ('product_inventory', public._cashier_policy_set_md5('product_inventory'))
  ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
END
$rbi1002$;

-- ---------- postcheck: nothing else moved ----------
DO $rpost1002$
DECLARE
  v_drift text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  -- RAISE, never ASSERT: plpgsql.check_asserts is a session setting the runner can leave off, and
  -- a postcheck that can be switched off is not a postcheck (985:68-71 says the same of this file).
  IF v_drift IS NOT NULL THEN
    RAISE EXCEPTION 'rollback 1002 postcheck: a cashier policy pin drifted: %', v_drift;
  END IF;
END
$rpost1002$;
