-- 758: regional scope on the shop-side reads the 362/367/603 sweeps missed.
--
-- Four SELECT policies still gave every active admin, a village admin
-- included, sight of data outside his area through a bare is_admin() with no
-- region and no permission code:
--   merchant_staff_events (staff audit trail), dine_in_tables,
--   product_inventory (stock levels), service_reviews (provider reviews).
--
-- Not touched, with the evidence:
--   * pos_customers, pos_debt_ledger, pos_shifts, pos_stock_moves,
--     pos_price_history: 359 already replaced the bare arm with
--     _is_merchant_owner_only OR _admin_write_scope(_merchant_region_id(..))
--     in a DO loop (format()-built, so a text scan of the migrations misses
--     it). First CI run of this PR proved it: the guard read that body on a
--     fresh database. Scoped by region, no permission-code gate; leaving as is.
--   * suggestions (428) - its own header records the decision: "Suggestions
--     are platform-wide ideas, so there is no regional scoping".
--   * platform_settings (564) - one global row with no region to scope; 564
--     already narrowed it from every signed-in user to admins, and the admin
--     app reads feature flags and chat toggles from it. Hiding the settlement
--     figures from regional admins is a separate decision (a view or column
--     grants), not a scope fix.
--
-- Shape, the 358/362/617/652 pattern: a read needs MERCHANT_VIEW with the
-- row's own region (admin_has_row_permission, 655). A row whose region cannot
-- be resolved (a merchant or provider with no map pin) keeps exactly the access
-- its own write policy gives: the coarse permission plus _admin_write_scope
-- over _ops_scope_region(NULL), the ADR-143 NULL-region decision 617 pinned.
-- The read must never be narrower than the write, or an admin could fix a row
-- and then be unable to see it (that is what broke 617's inventory check).
-- The merchant and staff arms are unchanged.
--
-- No client changes: nothing in lib/ reads these tables as an admin that
-- needs the wider view (checked), and every server path is SECURITY DEFINER.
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

-- ------------------------------------------------------------ shop reads --

DROP POLICY IF EXISTS merchant_staff_events_owner_read ON public.merchant_staff_events;
CREATE POLICY merchant_staff_events_owner_read ON public.merchant_staff_events
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR (public._merchant_region_id(merchant_id) IS NOT NULL
             AND public.admin_has_row_permission('MERCHANT_VIEW', public._merchant_region_id(merchant_id)))
         OR (public._merchant_region_id(merchant_id) IS NULL
             AND public.admin_has_permission('MERCHANT_VIEW')
             AND public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id)))));

DROP POLICY IF EXISTS dine_in_tables_read ON public.dine_in_tables;
CREATE POLICY dine_in_tables_read ON public.dine_in_tables
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.staff_pos_read_ok(merchant_id, branch_id)
         OR (public._merchant_region_id(merchant_id) IS NOT NULL
             AND public.admin_has_row_permission('MERCHANT_VIEW', public._merchant_region_id(merchant_id)))
         OR (public._merchant_region_id(merchant_id) IS NULL
             AND public.admin_has_permission('MERCHANT_VIEW')
             AND public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id)))));

DROP POLICY IF EXISTS inventory_select_merchant ON public.product_inventory;
CREATE POLICY inventory_select_merchant ON public.product_inventory
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.is_active_staff(merchant_id)
         OR (public._merchant_region_id(merchant_id) IS NOT NULL
             AND public.admin_has_row_permission('MERCHANT_VIEW', public._merchant_region_id(merchant_id)))
         OR (public._merchant_region_id(merchant_id) IS NULL
             AND public.admin_has_permission('MERCHANT_VIEW')
             AND public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id)))));

-- Service provider reviews: the row's region is the provider's, resolved from
-- its own coordinates (449). A provider with no coordinates has no resolvable
-- region, and gets the same country-level fallback the merchant tables use, so
-- a review is never invisible to the level that owns it.
DROP POLICY IF EXISTS service_reviews_select_admin ON public.service_reviews;
CREATE POLICY service_reviews_select_admin ON public.service_reviews
  FOR SELECT TO authenticated
  USING ((public._provider_region_id(provider_id) IS NOT NULL
          AND public.admin_has_row_permission('MERCHANT_VIEW', public._provider_region_id(provider_id)))
         OR (public._provider_region_id(provider_id) IS NULL
             AND public.admin_has_permission('MERCHANT_VIEW')
             AND public._admin_write_scope(public._ops_scope_region(public._provider_region_id(provider_id)))));

-- --------------------------------------------------------------- re-pin --
-- product_inventory is one of the 13 tables 471 pins (cashier_policy_pins),
-- and that pin hashes every policy body, so rewriting
-- inventory_select_merchant drifts it. Re-pinning is the deliberate act here,
-- the 752 / 704 / 757 pattern. The other three tables are not pinned.
INSERT INTO public.cashier_policy_pins(table_name, pin)
SELECT 'product_inventory', public._cashier_policy_set_md5('product_inventory')
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

DO $p758$
DECLARE
  v_bare text;
BEGIN
  SELECT string_agg(tablename || '.' || policyname, ', ') INTO v_bare
    FROM pg_policies
   WHERE schemaname='public'
     AND ((tablename='merchant_staff_events' AND policyname='merchant_staff_events_owner_read')
       OR (tablename='dine_in_tables' AND policyname='dine_in_tables_read')
       OR (tablename='product_inventory' AND policyname='inventory_select_merchant')
       OR (tablename='service_reviews' AND policyname='service_reviews_select_admin'))
     AND (coalesce(qual,'') LIKE '%is_admin()%'
          OR coalesce(qual,'') NOT LIKE '%admin_has_row_permission%');
  IF v_bare IS NOT NULL THEN
    RAISE EXCEPTION '758 postcheck: policy not rewritten: %', v_bare;
  END IF;
  SELECT string_agg(d, ', ') INTO v_bare FROM public.cashier_policy_pin_drift() d;
  IF v_bare IS NOT NULL THEN
    RAISE EXCEPTION '758 postcheck: the 471 pin still drifts on %', v_bare;
  END IF;
END
$p758$;
