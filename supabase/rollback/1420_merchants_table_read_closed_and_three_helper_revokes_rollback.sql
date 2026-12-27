-- Rollback for 1420. No BEGIN/COMMIT: the applier wraps this.
--
-- Restores exactly what 1420 took: the two SELECT grants, the permissive policy in the form 232 left
-- deployed, the two EXECUTE grants, and INSERT/UPDATE/DELETE on financial_permissions for authenticated.
-- The pharmacy restrictive policies were never touched, so they need nothing here.

GRANT SELECT ON TABLE public.merchants TO anon;
GRANT SELECT ON TABLE public.merchants TO authenticated;

DROP POLICY IF EXISTS "Merchants readable by signed-in users" ON public.merchants;
CREATE POLICY "Merchants readable by signed-in users" ON public.merchants
  FOR SELECT USING (
    status = 'active'
    OR owner_user_id = auth.uid()
    OR public.is_admin()
  );

GRANT EXECUTE ON FUNCTION public._order_chat_counterpart(uuid) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public._order_chat_counterpart(uuid) TO authenticated;

GRANT EXECUTE ON FUNCTION public._member_region_id(uuid) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public._member_region_id(uuid) TO authenticated;

GRANT INSERT, UPDATE, DELETE ON TABLE public.financial_permissions TO authenticated;
