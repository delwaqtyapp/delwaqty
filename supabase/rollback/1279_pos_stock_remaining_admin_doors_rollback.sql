-- Rollback for 1279: put the unscoped doors back, exactly as 1239/1240/1242/1243 wrote them.
--
-- PROVEN IS NOT THE SAME AS SAFE. This restores `is_admin() OR is_merchant_owner(...)` on four live
-- functions and two policies, and it puts back the admin-only read of pos_stock_backfill_log. After
-- this rollback an admin assigned to one region can read and write another region's stock again, and
-- a platform-wide backfill log is readable by every authenticated user with an admin role. A rollback
-- of 1279 is a security decision, not a routine one.
--
-- cashier_shortage_list goes back to `is_admin() OR _is_merchant_owner_only(...)`, which is what
-- 1240:245 wrote, not to is_merchant_owner: reversing it to the wrong helper would widen the door
-- beyond what the file it came from had.
--
-- No BEGIN;/COMMIT; in this file: the runner applies a rollback inside one transaction with
-- ON_ERROR_STOP set.

DO $rb$
DECLARE
  v_fn  text;
  v_sig regprocedure;
  v_def text;
  v_n   int;
  rep   text := 'public._merchant_owner_or_scoped_admin(p_merchant_id)';
  v_orig text;
BEGIN
  FOREACH v_fn IN ARRAY ARRAY['cashier_inventory_board','cashier_alert_dismiss','cashier_shortage_list','cashier_stock_reconcile_resolve'] LOOP
    SELECT oid::regprocedure INTO v_sig FROM pg_proc
     WHERE proname = v_fn AND pronamespace = 'public'::regnamespace;
    IF v_sig IS NULL THEN
      RAISE EXCEPTION '1279 rollback: % is missing', v_fn;
    END IF;
    v_def := pg_get_functiondef(v_sig);

    IF v_fn = 'cashier_shortage_list' THEN
      v_orig := 'public.is_admin() OR public._is_merchant_owner_only(p_merchant_id)';
    ELSE
      v_orig := 'public.is_admin() OR public.is_merchant_owner(p_merchant_id)';
    END IF;

    v_n := (length(v_def) - length(replace(v_def, rep, ''))) / length(rep);
    IF v_n = 0 AND position(v_orig in v_def) > 0 THEN
      RAISE NOTICE '1279 rollback: % already carries its original authorisation line', v_fn;
      CONTINUE;
    END IF;
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1279 rollback: % carries the scoped helper % times, expected exactly one; nothing changed for it', v_fn, v_n;
    END IF;
    EXECUTE replace(v_def, rep, v_orig);

    IF position(v_orig in pg_get_functiondef(v_sig)) = 0 THEN
      RAISE EXCEPTION '1279 rollback: % did not get its original authorisation line back', v_fn;
    END IF;
  END LOOP;

  DROP POLICY IF EXISTS pos_stock_reconcile_read ON public.pos_stock_reconcile;
  CREATE POLICY pos_stock_reconcile_read ON public.pos_stock_reconcile FOR SELECT TO authenticated
    USING (public.is_admin() OR public.is_merchant_owner(merchant_id));

  DROP POLICY IF EXISTS pos_stock_flags_read ON public.pos_stock_flags;
  CREATE POLICY pos_stock_flags_read ON public.pos_stock_flags FOR SELECT TO authenticated
    USING (public.is_merchant_owner(merchant_id) OR public.is_admin());

  -- 1239:919-920, restored as written: an admin-only read of a platform-wide table.
  DROP POLICY IF EXISTS pos_stock_backfill_log_admin ON public.pos_stock_backfill_log;
  CREATE POLICY pos_stock_backfill_log_admin ON public.pos_stock_backfill_log FOR SELECT TO authenticated
    USING (public.is_admin());

  RAISE NOTICE '1279 rollback: four functions, two policies and the backfill log read are back to their unscoped predicates';
END
$rb$;
