-- Rollback for 589: put is_merchant_owner back in the eight RPCs, drop the rides policy.
DO $$
DECLARE
  v_names text[] := ARRAY['pos_create_sale','cashier_sync_push','cashier_sync_pull','cashier_daily_close',
                          'cashier_shortage_list','cashier_set_reorder_level','cashier_apply_moh_prices',
                          'pos_insurance_statement'];
  v_n text; v_oid regprocedure; v_def text;
BEGIN
  FOREACH v_n IN ARRAY v_names LOOP
    FOR v_oid IN SELECT p.oid::regprocedure FROM pg_proc p
                  WHERE p.pronamespace = 'public'::regnamespace AND p.proname = v_n LOOP
      v_def := pg_get_functiondef(v_oid);
      IF position('public._is_merchant_owner_only(' in v_def) > 0 THEN
        EXECUTE replace(v_def, 'public._is_merchant_owner_only(', 'public.is_merchant_owner(');
      END IF;
    END LOOP;
  END LOOP;
END $$;
DROP POLICY IF EXISTS rides_select_scoped_admin ON public.rides;
