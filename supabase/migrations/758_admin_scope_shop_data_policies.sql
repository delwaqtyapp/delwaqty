-- 758: regional scope on the shop and cashier data the 362/367/603 sweeps missed.
--
-- Eleven policies still gave every active admin — a village admin included —
-- access to data outside his area through a bare is_admin() with no region and
-- no permission code:
--   pos_customers, pos_debt_ledger, pos_shifts, pos_stock_moves,
--   pos_price_history .................. FOR ALL, i.e. read AND write
--   merchant_staff_events, dine_in_tables, product_inventory,
--   service_reviews .................... admin SELECT
--
-- Two of the eleven are deliberately left alone, with the evidence:
--   * suggestions (428) — its own header records the decision: "Suggestions
--     are platform-wide ideas, so there is no regional scoping". Product
--     decision, not an oversight.
--   * platform_settings (564) — one global row with no region to scope; 564
--     already narrowed it from every signed-in user to admins, and the admin
--     app reads feature flags and chat toggles from it (extra roles, support
--     chat, sanctions). Gating it on SETTINGS_VIEW would blank those reads for
--     admins the owner has not granted it to. Hiding the settlement figures
--     from regional admins is a separate decision (a view or column grants),
--     not a scope fix, so it is not taken here.
--
-- Shape, the 358/362/617/652 pattern: a read needs the code with the row's own
-- region (admin_has_row_permission, 655); a write needs the code plus the
-- region inside the admin's write scope. A row whose region cannot be resolved
-- (a merchant with no map pin) falls back to owner and country-level admins
-- only — the existing fail-closed rule, not a new one.
--
-- Permission codes: MERCHANT_VIEW for reads, MERCHANT_EDIT for the POS writes
-- (shop financial data: customers, debts, shifts, stock, price history).
-- Neither is in the default matrix except MERCHANT_VIEW, so a regional admin
-- needs an explicit grant for POS writes — intended: that is money-adjacent
-- shop data.
--
-- No client changes: nothing in lib/ reads these tables (checked), the cashier
-- reaches them as the merchant through the is_merchant_owner arm, and every
-- server path is SECURITY DEFINER.
--
-- Re-runnable: each policy is dropped by name and recreated. The guard refuses
-- to run against a body that is neither the pinned pre-image nor this one.
-- Rollback: supabase/rollback/758_admin_scope_shop_data_policies_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $g758$
DECLARE
  r record;
  v_qual text;
  v_check text;
BEGIN
  IF to_regprocedure('public.admin_has_row_permission(text,uuid,uuid)') IS NULL
     OR to_regprocedure('public._merchant_region_id(uuid)') IS NULL
     OR to_regprocedure('public._provider_region_id(uuid)') IS NULL
     OR to_regprocedure('public._admin_write_scope(uuid)') IS NULL
     OR to_regprocedure('public.has_permission(text,uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '758 aborted: a permission helper is missing';
  END IF;

  FOR r IN
    SELECT * FROM (VALUES
      ('pos_customers',        'pos_customers_owner'),
      ('pos_debt_ledger',      'pos_debt_ledger_owner'),
      ('pos_shifts',           'pos_shifts_owner'),
      ('pos_stock_moves',      'pos_stock_moves_owner'),
      ('pos_price_history',    'pos_price_history_owner'),
      ('merchant_staff_events','merchant_staff_events_owner_read'),
      ('dine_in_tables',       'dine_in_tables_read'),
      ('product_inventory',    'inventory_select_merchant'),
      ('service_reviews',      'service_reviews_select_admin')
    ) v(tbl, pol)
  LOOP
    IF to_regclass('public.' || r.tbl) IS NULL THEN
      RAISE EXCEPTION '758 aborted: table public.% is missing', r.tbl;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                    WHERE n.nspname = 'public' AND c.relname = r.tbl AND c.relrowsecurity) THEN
      RAISE EXCEPTION '758 aborted: RLS is off on public.%', r.tbl;
    END IF;
    SELECT qual, with_check INTO v_qual, v_check FROM pg_policies
     WHERE schemaname = 'public' AND tablename = r.tbl AND policyname = r.pol;
    IF FOUND THEN
      -- pre-image (is_admin()) or this migration's own body; anything else is
      -- drift and must be reconciled before the drop.
      IF coalesce(v_qual, '') NOT LIKE '%is_admin()%'
         AND coalesce(v_qual, '') NOT LIKE '%admin_has_row_permission%'
         AND coalesce(v_qual, '') NOT LIKE '%has_permission(%' THEN
        RAISE EXCEPTION '758 aborted: policy public.%.% drifted from the pinned pre-image (qual %)',
          r.tbl, r.pol, v_qual;
      END IF;
    END IF;
  END LOOP;
END
$g758$;

-- ---------------------------------------------------------------- POS tables --
-- One FOR ALL policy each becomes four, so a read needs MERCHANT_VIEW and a
-- write needs MERCHANT_EDIT. The merchant arm is unchanged.

DROP POLICY IF EXISTS pos_customers_owner ON public.pos_customers;
CREATE POLICY pos_customers_admin_select ON public.pos_customers
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.admin_has_row_permission('MERCHANT_VIEW', public._merchant_region_id(merchant_id)));
CREATE POLICY pos_customers_admin_insert ON public.pos_customers
  FOR INSERT TO authenticated
  WITH CHECK (public.is_merchant_owner(merchant_id)
              OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
                  AND public._admin_write_scope(public._merchant_region_id(merchant_id))));
CREATE POLICY pos_customers_admin_update ON public.pos_customers
  FOR UPDATE TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
             AND public._admin_write_scope(public._merchant_region_id(merchant_id))))
  WITH CHECK (public.is_merchant_owner(merchant_id)
              OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
                  AND public._admin_write_scope(public._merchant_region_id(merchant_id))));
CREATE POLICY pos_customers_admin_delete ON public.pos_customers
  FOR DELETE TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
             AND public._admin_write_scope(public._merchant_region_id(merchant_id))));

DROP POLICY IF EXISTS pos_debt_ledger_owner ON public.pos_debt_ledger;
CREATE POLICY pos_debt_ledger_admin_select ON public.pos_debt_ledger
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.admin_has_row_permission('MERCHANT_VIEW', public._merchant_region_id(merchant_id)));
CREATE POLICY pos_debt_ledger_admin_insert ON public.pos_debt_ledger
  FOR INSERT TO authenticated
  WITH CHECK (public.is_merchant_owner(merchant_id)
              OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
                  AND public._admin_write_scope(public._merchant_region_id(merchant_id))));
CREATE POLICY pos_debt_ledger_admin_update ON public.pos_debt_ledger
  FOR UPDATE TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
             AND public._admin_write_scope(public._merchant_region_id(merchant_id))))
  WITH CHECK (public.is_merchant_owner(merchant_id)
              OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
                  AND public._admin_write_scope(public._merchant_region_id(merchant_id))));
CREATE POLICY pos_debt_ledger_admin_delete ON public.pos_debt_ledger
  FOR DELETE TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
             AND public._admin_write_scope(public._merchant_region_id(merchant_id))));

DROP POLICY IF EXISTS pos_shifts_owner ON public.pos_shifts;
CREATE POLICY pos_shifts_admin_select ON public.pos_shifts
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.admin_has_row_permission('MERCHANT_VIEW', public._merchant_region_id(merchant_id)));
CREATE POLICY pos_shifts_admin_insert ON public.pos_shifts
  FOR INSERT TO authenticated
  WITH CHECK (public.is_merchant_owner(merchant_id)
              OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
                  AND public._admin_write_scope(public._merchant_region_id(merchant_id))));
CREATE POLICY pos_shifts_admin_update ON public.pos_shifts
  FOR UPDATE TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
             AND public._admin_write_scope(public._merchant_region_id(merchant_id))))
  WITH CHECK (public.is_merchant_owner(merchant_id)
              OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
                  AND public._admin_write_scope(public._merchant_region_id(merchant_id))));
CREATE POLICY pos_shifts_admin_delete ON public.pos_shifts
  FOR DELETE TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
             AND public._admin_write_scope(public._merchant_region_id(merchant_id))));

DROP POLICY IF EXISTS pos_stock_moves_owner ON public.pos_stock_moves;
CREATE POLICY pos_stock_moves_admin_select ON public.pos_stock_moves
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.admin_has_row_permission('MERCHANT_VIEW', public._merchant_region_id(merchant_id)));
CREATE POLICY pos_stock_moves_admin_insert ON public.pos_stock_moves
  FOR INSERT TO authenticated
  WITH CHECK (public.is_merchant_owner(merchant_id)
              OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
                  AND public._admin_write_scope(public._merchant_region_id(merchant_id))));
CREATE POLICY pos_stock_moves_admin_update ON public.pos_stock_moves
  FOR UPDATE TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
             AND public._admin_write_scope(public._merchant_region_id(merchant_id))))
  WITH CHECK (public.is_merchant_owner(merchant_id)
              OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
                  AND public._admin_write_scope(public._merchant_region_id(merchant_id))));
CREATE POLICY pos_stock_moves_admin_delete ON public.pos_stock_moves
  FOR DELETE TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
             AND public._admin_write_scope(public._merchant_region_id(merchant_id))));

DROP POLICY IF EXISTS pos_price_history_owner ON public.pos_price_history;
CREATE POLICY pos_price_history_admin_select ON public.pos_price_history
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.admin_has_row_permission('MERCHANT_VIEW', public._merchant_region_id(merchant_id)));
CREATE POLICY pos_price_history_admin_insert ON public.pos_price_history
  FOR INSERT TO authenticated
  WITH CHECK (public.is_merchant_owner(merchant_id)
              OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
                  AND public._admin_write_scope(public._merchant_region_id(merchant_id))));
CREATE POLICY pos_price_history_admin_update ON public.pos_price_history
  FOR UPDATE TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
             AND public._admin_write_scope(public._merchant_region_id(merchant_id))))
  WITH CHECK (public.is_merchant_owner(merchant_id)
              OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
                  AND public._admin_write_scope(public._merchant_region_id(merchant_id))));
CREATE POLICY pos_price_history_admin_delete ON public.pos_price_history
  FOR DELETE TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR (public.has_permission('MERCHANT_EDIT', public._merchant_region_id(merchant_id))
             AND public._admin_write_scope(public._merchant_region_id(merchant_id))));

-- ------------------------------------------------------------ shop reads --

DROP POLICY IF EXISTS merchant_staff_events_owner_read ON public.merchant_staff_events;
CREATE POLICY merchant_staff_events_owner_read ON public.merchant_staff_events
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.admin_has_row_permission('MERCHANT_VIEW', public._merchant_region_id(merchant_id)));

DROP POLICY IF EXISTS dine_in_tables_read ON public.dine_in_tables;
CREATE POLICY dine_in_tables_read ON public.dine_in_tables
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.admin_has_row_permission('MERCHANT_VIEW', public._merchant_region_id(merchant_id))
         OR public.staff_pos_read_ok(merchant_id, branch_id));

DROP POLICY IF EXISTS inventory_select_merchant ON public.product_inventory;
CREATE POLICY inventory_select_merchant ON public.product_inventory
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.is_active_staff(merchant_id)
         OR public.admin_has_row_permission('MERCHANT_VIEW', public._merchant_region_id(merchant_id)));

-- Service provider reviews: the row's region is the provider's, resolved from
-- its own coordinates (449). A review whose provider has no coordinates has no
-- resolvable region and stays owner / country-admin only.
DROP POLICY IF EXISTS service_reviews_select_admin ON public.service_reviews;
CREATE POLICY service_reviews_select_admin ON public.service_reviews
  FOR SELECT TO authenticated
  USING (public.admin_has_row_permission('MERCHANT_VIEW', public._provider_region_id(provider_id)));

DO $p758$
DECLARE
  v_missing text;
  v_bare text;
BEGIN
  SELECT string_agg(t || '.' || p, ', ') INTO v_missing
    FROM (VALUES
      ('pos_customers','pos_customers_admin_select'),
      ('pos_debt_ledger','pos_debt_ledger_admin_select'),
      ('pos_shifts','pos_shifts_admin_select'),
      ('pos_stock_moves','pos_stock_moves_admin_select'),
      ('pos_price_history','pos_price_history_admin_select')
    ) v(t, p)
   WHERE NOT EXISTS (SELECT 1 FROM pg_policies
                      WHERE schemaname='public' AND tablename=v.t AND policyname=v.p);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '758 postcheck: missing policies %', v_missing;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_policies
              WHERE schemaname='public' AND tablename='pos_customers'
                AND policyname='pos_customers_owner') THEN
    RAISE EXCEPTION '758 postcheck: the old pos_customers_owner policy is still present';
  END IF;

  SELECT string_agg(tablename || '.' || policyname, ', ') INTO v_bare
    FROM pg_policies
   WHERE schemaname='public'
     AND tablename IN ('pos_customers','pos_debt_ledger','pos_shifts','pos_stock_moves',
                       'pos_price_history','merchant_staff_events','dine_in_tables',
                       'product_inventory','service_reviews')
     AND coalesce(qual,'') LIKE '%is_admin()%';
  IF v_bare IS NOT NULL THEN
    RAISE EXCEPTION '758 postcheck: a bare is_admin() arm survived in %', v_bare;
  END IF;
END
$p758$;
