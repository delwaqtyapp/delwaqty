-- 1034_admin_scope_guard_rollback.sql
--
-- Restores the five policy expressions verbatim and drops the guard. "Verbatim" here
-- means the exact text that was stored before the migration, which the migration's
-- preflight pinned by md5; the restored expressions are the same text, not a
-- re-derivation from the intent.
--
-- Re-runnable: ALTER POLICY to the same expression twice is a no-op, and DROP
-- FUNCTION IF EXISTS is one too. If the guard is already gone the restore still runs,
-- so an operator who ran this twice is not left with half a rollback.
--
-- The ledger is not this file's to touch: if the 1034 row stays in
-- supabase_migrations.schema_migrations, a pending-only deployment will not re-apply
-- 1034. The notice at the bottom says so, in the same shape 892's rollback uses.

-- ---------- restore the five admin arms exactly ----------
ALTER POLICY "merchant_ledger_read_own" ON public.merchant_ledger
  USING ((_admin_write_scope(_ops_scope_region(_merchant_region_id(merchant_id))) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "merchant_payout_requests_read_own" ON public.merchant_payout_requests
  USING ((_admin_write_scope(_ops_scope_region(_merchant_region_id(merchant_id))) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "driver_obligations_read_own" ON public.driver_obligations
  USING ((_admin_write_scope(_ops_scope_region(_merchant_region_id(merchant_id))) OR (EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_obligations.driver_id) AND (d.user_id = auth.uid())))) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "ot_insert_participants" ON public.order_tracking
  WITH CHECK (((EXISTS ( SELECT 1
   FROM orders oa
  WHERE ((oa.id = order_tracking.order_id) AND _admin_write_scope(_ops_scope_region(_merchant_region_id(oa.merchant_id)))))) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_tracking.order_id) AND (_owns_merchant_row(o.merchant_id) OR (o.driver_id IN ( SELECT d.id
           FROM drivers d
          WHERE (d.user_id = auth.uid())))))))));

ALTER POLICY "ot_view_participants" ON public.order_tracking
  USING (((EXISTS ( SELECT 1
   FROM orders oa
  WHERE ((oa.id = order_tracking.order_id) AND _admin_write_scope(_ops_scope_region(_merchant_region_id(oa.merchant_id)))))) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_tracking.order_id) AND ((o.user_id = auth.uid()) OR _owns_merchant_row(o.merchant_id) OR (o.driver_id IN ( SELECT d.id
           FROM drivers d
          WHERE (d.user_id = auth.uid())))))))));

DROP FUNCTION IF EXISTS public._admin_scope_guard(uuid);

DO $pre1034notice$
BEGIN
  RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: it restored the five policy expressions and did NOT touch supabase_migrations.schema_migrations. If the 1034 row is still there, the next pending-only deployment WILL NOT re-apply 1034, so a merchant with no coordinates is readable again by nobody until it does - the old shape returns with the raise. Remove the 1034 row before the next deployment if you want the fix back, and confirm this rollback committed first: if the connection died at COMMIT, removing the row now leaves the old expressions installed while the ledger says 1034 is applied. This file is re-runnable, so re-run it rather than guessing.';
END
$pre1034notice$;
