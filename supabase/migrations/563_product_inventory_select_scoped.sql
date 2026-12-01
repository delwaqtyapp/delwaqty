-- 563: product_inventory SELECT scoped to the merchant side.
--
-- Pre-image (baseline): inventory_select_merchant FOR SELECT TO authenticated
-- USING (true), so any signed-in user could read every merchant's stock,
-- reserved quantities and low-stock thresholds.
-- New rule: the merchant owner (is_merchant_owner also covers an admin in
-- write scope, as the write policies already do), an active staff member of
-- that merchant, or an admin.
-- App audit (lib/): product_inventory is read only by the merchant stock page
-- (owner, filtered by merchant_id, plus its realtime stream; both keep
-- working). The customer InventoryRepository/SupabaseInventoryDataSource is
-- defined but never consumed by any screen. The customer storefront reads
-- availability from products_public.is_available (kept in sync with
-- product_inventory.is_in_stock by trg_auto_sync_product_inventory), so no
-- is_in_stock view column is added.
-- Write policies are untouched.

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='product_inventory'
              AND policyname='inventory_select_merchant' AND cmd='SELECT'
              AND roles='{authenticated}' AND qual='true') THEN
    NULL; -- pre-image
  ELSIF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='product_inventory'
              AND policyname='inventory_select_merchant' AND qual ~ 'is_active_staff') THEN
    NULL; -- already applied
  ELSE
    RAISE EXCEPTION '563 A0: inventory_select_merchant drifted from the pinned pre-image';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.product_inventory'::regclass) THEN
    RAISE EXCEPTION '563 A0: RLS is off on product_inventory';
  END IF;
  IF to_regprocedure('public.is_active_staff(uuid)') IS NULL
     OR to_regprocedure('public.is_merchant_owner(uuid)') IS NULL
     OR to_regprocedure('public.is_admin()') IS NULL THEN
    RAISE EXCEPTION '563 A0: a helper function is missing';
  END IF;
  -- the helpers must be callable by authenticated or the policy would error
  IF NOT (has_function_privilege('authenticated','public.is_active_staff(uuid)','EXECUTE')
          AND has_function_privilege('authenticated','public.is_merchant_owner(uuid)','EXECUTE')
          AND has_function_privilege('authenticated','public.is_admin()','EXECUTE')) THEN
    RAISE EXCEPTION '563 A0: authenticated lacks EXECUTE on a policy helper';
  END IF;
END $$;

DROP POLICY IF EXISTS inventory_select_merchant ON public.product_inventory;
CREATE POLICY inventory_select_merchant ON public.product_inventory
  FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public.is_active_staff(merchant_id)
         OR public.is_admin());

DO $$
BEGIN
  ASSERT (SELECT count(*) FROM pg_policies WHERE schemaname='public' AND tablename='product_inventory'
           AND cmd='SELECT') = 1, '563: expected exactly one SELECT policy';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='product_inventory'
           AND cmd IN ('SELECT','ALL') AND (qual = 'true' OR roles <> '{authenticated}')),
    '563: an open or non-authenticated read policy remains';
END $$;

-- ─── 471 pin: re-pin product_inventory after the policy change ─────────
-- The SELECT policy body changed, so the 471 snapshot drifts. A pin update is
-- a deliberate, reviewed act (556 pattern); without it
-- cashier_policy_pin_drift() reports product_inventory forever.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('product_inventory', public._cashier_policy_set_md5('product_inventory'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
