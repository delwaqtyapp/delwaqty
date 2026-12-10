-- Rollback for 1278: put the unscoped disjunction back, exactly as 1239 wrote it.
--
-- 1278 changes one authorisation line inside pos_stock_apply and recreates five policies. This reverses
-- both: the anchored replacement runs the other way, and the five policies come back with 1239's own
-- predicates (1239:196-223), commands and both halves unchanged.
--
-- No BEGIN;/COMMIT; in this file: the runner applies a rollback inside one transaction with
-- ON_ERROR_STOP set.
--
-- PROVEN IS NOT THE SAME AS SAFE. This file restores the unscoped predicate, which is the hole 1278
-- closes: after this rollback a region-scoped admin can read and write stock for a merchant in any
-- region again. That is what a rollback is for, and it means a rollback of 1278 is a security
-- decision and not a routine one. If it is ever run in production, the hole is open from the moment
-- it commits until 1278 is re-applied.

DO $rb$
DECLARE
  v_sig regprocedure;
  v_def text;
  v_scoped text := 'IF NOT (public._merchant_owner_or_scoped_admin(p_merchant_id)) THEN';
  v_orig text := 'IF NOT (public.is_merchant_owner(p_merchant_id) OR public.is_admin()) THEN';
  v_n int;
BEGIN
  SELECT oid::regprocedure INTO v_sig FROM pg_proc
   WHERE proname = 'pos_stock_apply' AND pronamespace = 'public'::regnamespace;

  v_def := pg_get_functiondef(v_sig);
  IF position(v_orig in v_def) > 0 AND position(v_scoped in v_def) = 0 THEN
    RAISE NOTICE '1278 rollback: pos_stock_apply already carries the original authorisation line';
  ELSE
    v_n := (length(v_def) - length(replace(v_def, v_scoped, ''))) / length(v_scoped);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1278 rollback: the scoped authorisation line appears % times in pos_stock_apply, expected exactly once; nothing changed', v_n;
    END IF;
    EXECUTE replace(v_def, v_scoped, v_orig);
    IF position(v_orig in pg_get_functiondef(v_sig)) = 0 THEN
      RAISE EXCEPTION '1278 rollback: pos_stock_apply did not get the original authorisation line back';
    END IF;
  END IF;

  DROP POLICY IF EXISTS pos_stock_batches_owner ON public.pos_stock_batches;
  CREATE POLICY pos_stock_batches_owner ON public.pos_stock_batches FOR ALL TO authenticated
    USING (public.is_merchant_owner(merchant_id) OR public.is_admin())
    WITH CHECK (public.is_merchant_owner(merchant_id) OR public.is_admin());

  DROP POLICY IF EXISTS pos_stock_receipts_owner ON public.pos_stock_receipts;
  CREATE POLICY pos_stock_receipts_owner ON public.pos_stock_receipts FOR ALL TO authenticated
    USING (public.is_merchant_owner(merchant_id) OR public.is_admin())
    WITH CHECK (public.is_merchant_owner(merchant_id) OR public.is_admin());

  DROP POLICY IF EXISTS pos_stock_levels_owner ON public.pos_stock_levels;
  CREATE POLICY pos_stock_levels_owner ON public.pos_stock_levels FOR SELECT TO authenticated
    USING (EXISTS (SELECT 1 FROM public.pos_stock_batches b
                    WHERE b.id = pos_stock_levels.batch_id
                      AND (public.is_merchant_owner(b.merchant_id) OR public.is_admin())));

  DROP POLICY IF EXISTS pos_stock_ops_owner ON public.pos_stock_ops;
  CREATE POLICY pos_stock_ops_owner ON public.pos_stock_ops FOR SELECT TO authenticated
    USING (public.is_merchant_owner(merchant_id) OR public.is_admin());

  DROP POLICY IF EXISTS pos_alert_dismissals_owner ON public.pos_alert_dismissals;
  CREATE POLICY pos_alert_dismissals_owner ON public.pos_alert_dismissals FOR ALL TO authenticated
    USING (public.is_merchant_owner(merchant_id) OR public.is_admin())
    WITH CHECK (public.is_merchant_owner(merchant_id) OR public.is_admin());

  RAISE NOTICE '1278 rollback: pos_stock_apply and the five policies carry 1239 predicates again';
END
$rb$;
