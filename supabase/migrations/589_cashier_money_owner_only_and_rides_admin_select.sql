-- 589: (A) POS/cashier money RPCs: owner only, not any in-scope admin.
--      (B) rides: region-scoped admin SELECT (admin deliveries screens were empty for region admins).
-- Idempotent. No top-level BEGIN/COMMIT.
--
-- (A) is_merchant_owner(m) = owner OR _admin_write_scope(region of m). These RPCs write sales,
-- stock, shifts and commission rows as the merchant, so an in-scope admin could forge POS sales.
-- 471's _cashier_actor already uses _is_merchant_owner_only for the same reason. Each function is
-- rewritten from its live definition (exactly one is_merchant_owner call is replaced); a function
-- that already uses _is_merchant_owner_only is skipped, any other shape aborts the migration.
DO $$
DECLARE
  v_names text[] := ARRAY['pos_create_sale','cashier_sync_push','cashier_sync_pull','cashier_daily_close',
                          'cashier_shortage_list','cashier_set_reorder_level','cashier_apply_moh_prices',
                          'pos_insurance_statement'];
  v_n text; v_oid regprocedure; v_def text; v_new text; v_cnt int;
BEGIN
  FOREACH v_n IN ARRAY v_names LOOP
    FOR v_oid IN SELECT p.oid::regprocedure FROM pg_proc p
                  WHERE p.pronamespace = 'public'::regnamespace AND p.proname = v_n LOOP
      v_def := pg_get_functiondef(v_oid);
      v_cnt := (length(v_def) - length(replace(v_def, 'public.is_merchant_owner(', ''))) / length('public.is_merchant_owner(');
      IF v_cnt = 0 AND position('_is_merchant_owner_only(' in v_def) > 0 THEN
        CONTINUE;  -- already patched
      ELSIF v_cnt <> 1 THEN
        RAISE EXCEPTION '589: % has % is_merchant_owner calls, expected 1', v_oid, v_cnt;
      END IF;
      v_new := replace(v_def, 'public.is_merchant_owner(', 'public._is_merchant_owner_only(');
      EXECUTE v_new;  -- CREATE OR REPLACE keeps grants, owner and search_path (in the def)
    END LOOP;
  END LOOP;
END $$;

-- (B) region admins read rides in their scope (same scope helper as the UPDATE policy and
-- _ride_region from 374), gated by ORDER_VIEW like the orders admin policy.
DROP POLICY IF EXISTS rides_select_scoped_admin ON public.rides;
CREATE POLICY rides_select_scoped_admin ON public.rides
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (public.admin_has_permission('ORDER_VIEW')
         AND public._admin_write_scope(public._ride_region(id)));
