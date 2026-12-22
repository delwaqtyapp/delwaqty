-- Rollback for 1411: the five policies go back to the expressions 449 left, and
-- the helper goes with them.
--
-- This is a reversal of five first arms plus one dropped function, so it puts back
-- exactly the text 1411 replaced. It is a rollback for a guard, not for a defect:
-- after it runs, a merchant reading his own ledger and a driver reading his own
-- obligation again evaluate the region resolver as the first arm of the OR, which
-- is the state 1411 exists to remove.
--
-- Order matters: the five policies are restored before the helper is dropped, so
-- no policy is left naming a function that is gone.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

-- --- A0: this rollback recognises 1411's shape before restoring over it --------
DO $pin$
DECLARE
  v_expr text;
  v_bad text[] := ARRAY[]::text[];
  r record;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('merchant_ledger', 'merchant_ledger_read_own'),
      ('merchant_payout_requests', 'merchant_payout_requests_read_own'),
      ('driver_obligations', 'driver_obligations_read_own'),
      ('order_tracking', 'ot_insert_participants'),
      ('order_tracking', 'ot_view_participants')
    ) AS t(tbl, pol)
  LOOP
    SELECT COALESCE(pg_get_expr(p.polqual, p.polrelid),
                    pg_get_expr(p.polwithcheck, p.polrelid)) INTO v_expr
      FROM pg_policy p
      JOIN pg_class c ON c.oid = p.polrelid
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relname = r.tbl AND p.polname = r.pol;
    IF v_expr IS NULL OR position('_admin_scope_guard' in v_expr) = 0 THEN
      v_bad := v_bad || (r.tbl || '.' || r.pol);
    END IF;
  END LOOP;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '1411 rollback: these policies do not carry 1411''s guard, so this rollback is not restoring over the expressions it was written against: %', v_bad;
  END IF;
END
$pin$;

-- --- 1. the five expressions, verbatim as 449 leaves them ---------------------
ALTER POLICY merchant_ledger_read_own ON public.merchant_ledger
  USING ((public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))))
         OR public._owns_merchant_row(merchant_id));

ALTER POLICY merchant_payout_requests_read_own ON public.merchant_payout_requests
  USING ((public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))))
         OR public._owns_merchant_row(merchant_id));

ALTER POLICY driver_obligations_read_own ON public.driver_obligations
  USING ((public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))))
         OR (EXISTS (SELECT 1 FROM drivers d
                      WHERE d.id = driver_obligations.driver_id
                        AND d.user_id = auth.uid()))
         OR public._owns_merchant_row(merchant_id));

ALTER POLICY ot_insert_participants ON public.order_tracking
  WITH CHECK ((EXISTS (SELECT 1 FROM orders oa
                WHERE oa.id = order_tracking.order_id
                  AND public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(oa.merchant_id)))))
              OR (EXISTS (SELECT 1 FROM orders o
                   WHERE o.id = order_tracking.order_id
                     AND (public._owns_merchant_row(o.merchant_id)
                          OR o.driver_id IN (SELECT d.id FROM drivers d
                                              WHERE d.user_id = auth.uid())))));

ALTER POLICY ot_view_participants ON public.order_tracking
  USING ((EXISTS (SELECT 1 FROM orders oa
           WHERE oa.id = order_tracking.order_id
             AND public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(oa.merchant_id)))))
         OR (EXISTS (SELECT 1 FROM orders o
              WHERE o.id = order_tracking.order_id
                AND (o.user_id = auth.uid()
                     OR public._owns_merchant_row(o.merchant_id)
                     OR o.driver_id IN (SELECT d.id FROM drivers d
                                         WHERE d.user_id = auth.uid())))));

-- --- 2. the helper, once nothing names it ------------------------------------
DROP FUNCTION IF EXISTS public._admin_scope_guard(uuid);

-- --- 3. nothing still names it ----------------------------------------------
DO $post$
DECLARE
  v_left integer;
BEGIN
  SELECT count(*) INTO v_left
    FROM pg_policy p
    JOIN pg_class c ON c.oid = p.polrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND COALESCE(pg_get_expr(p.polqual, p.polrelid),
                  pg_get_expr(p.polwithcheck, p.polrelid)) LIKE '%_admin_scope_guard%';
  IF v_left > 0 THEN
    RAISE EXCEPTION '1411 rollback: % policy(ies) still name _admin_scope_guard after the restore', v_left;
  END IF;
END
$post$;
