-- Rollback for 644: back to 640's customer-only policies and no helper.
DROP POLICY IF EXISTS order_number_shares_owner_insert ON public.order_number_shares;
CREATE POLICY order_number_shares_owner_insert ON public.order_number_shares
  FOR INSERT TO authenticated WITH CHECK (
    user_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.orders o
       WHERE o.id = order_number_shares.order_id AND o.user_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS order_number_shares_owner_update ON public.order_number_shares;
CREATE POLICY order_number_shares_owner_update ON public.order_number_shares
  FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (
    user_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.orders o
       WHERE o.id = order_number_shares.order_id AND o.user_id = auth.uid()
    )
  );

DROP FUNCTION IF EXISTS public._is_order_captain(uuid);
