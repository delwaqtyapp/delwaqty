-- Rollback for 758: the nine shop and cashier tables go back to the bare
-- is_admin() arms they carried before 758.
--
-- This re-opens the cross-region hole on purpose (that is what a rollback
-- means): every active admin, a village admin included, again reads every
-- merchant's POS customers, debts, shifts, stock and price history, and writes
-- the five pos_* tables. Use it only to get out of a broken forward apply.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).
-- Rollback of this file: re-apply supabase/migrations/758_admin_scope_shop_data_policies.sql.

DO $r758$
DECLARE
  v_n int;
BEGIN
  -- Pre-flight: either 758 is applied (the new names exist) or the pre-image
  -- is already in place (nothing to do). Anything else is drift.
  SELECT count(*) INTO v_n FROM pg_policies
   WHERE schemaname = 'public'
     AND ((tablename = 'pos_customers' AND policyname = 'pos_customers_admin_select')
       OR (tablename = 'pos_customers' AND policyname = 'pos_customers_owner'));
  IF v_n = 0 THEN
    RAISE EXCEPTION '758 rollback: pos_customers carries neither the 758 policies nor the pre-image';
  END IF;
END
$r758$;

-- ---------------------------------------------------------------- POS tables --
DROP POLICY IF EXISTS pos_customers_admin_select ON public.pos_customers;
DROP POLICY IF EXISTS pos_customers_admin_insert ON public.pos_customers;
DROP POLICY IF EXISTS pos_customers_admin_update ON public.pos_customers;
DROP POLICY IF EXISTS pos_customers_admin_delete ON public.pos_customers;
CREATE POLICY pos_customers_owner ON public.pos_customers FOR ALL TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin())
  WITH CHECK (public.is_merchant_owner(merchant_id) OR public.is_admin());

DROP POLICY IF EXISTS pos_debt_ledger_admin_select ON public.pos_debt_ledger;
DROP POLICY IF EXISTS pos_debt_ledger_admin_insert ON public.pos_debt_ledger;
DROP POLICY IF EXISTS pos_debt_ledger_admin_update ON public.pos_debt_ledger;
DROP POLICY IF EXISTS pos_debt_ledger_admin_delete ON public.pos_debt_ledger;
CREATE POLICY pos_debt_ledger_owner ON public.pos_debt_ledger FOR ALL TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin())
  WITH CHECK (public.is_merchant_owner(merchant_id) OR public.is_admin());

DROP POLICY IF EXISTS pos_shifts_admin_select ON public.pos_shifts;
DROP POLICY IF EXISTS pos_shifts_admin_insert ON public.pos_shifts;
DROP POLICY IF EXISTS pos_shifts_admin_update ON public.pos_shifts;
DROP POLICY IF EXISTS pos_shifts_admin_delete ON public.pos_shifts;
CREATE POLICY pos_shifts_owner ON public.pos_shifts FOR ALL TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin())
  WITH CHECK (public.is_merchant_owner(merchant_id) OR public.is_admin());

DROP POLICY IF EXISTS pos_stock_moves_admin_select ON public.pos_stock_moves;
DROP POLICY IF EXISTS pos_stock_moves_admin_insert ON public.pos_stock_moves;
DROP POLICY IF EXISTS pos_stock_moves_admin_update ON public.pos_stock_moves;
DROP POLICY IF EXISTS pos_stock_moves_admin_delete ON public.pos_stock_moves;
CREATE POLICY pos_stock_moves_owner ON public.pos_stock_moves FOR ALL TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin())
  WITH CHECK (public.is_merchant_owner(merchant_id) OR public.is_admin());

DROP POLICY IF EXISTS pos_price_history_admin_select ON public.pos_price_history;
DROP POLICY IF EXISTS pos_price_history_admin_insert ON public.pos_price_history;
DROP POLICY IF EXISTS pos_price_history_admin_update ON public.pos_price_history;
DROP POLICY IF EXISTS pos_price_history_admin_delete ON public.pos_price_history;
CREATE POLICY pos_price_history_owner ON public.pos_price_history FOR ALL TO authenticated
  USING (public.is_merchant_owner(merchant_id) OR public.is_admin())
  WITH CHECK (public.is_merchant_owner(merchant_id) OR public.is_admin());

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
