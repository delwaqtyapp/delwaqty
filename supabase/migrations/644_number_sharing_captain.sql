-- 644: the captain chooses too.
--
-- 640 gave a person a standing preference (users.share_phone_with_orders) and
-- per-order rows in order_number_shares, but the policies only let the order's
-- own customer write one. The owner's model is that every person chooses for
-- themselves (عرض الرقم باختيار كل واحد), so the captain assigned to an order
-- gets the same one-tap answer: share or decline, per order.
--
-- Two traps this file exists to avoid, both proved live by security:
--   * orders.driver_id holds a drivers.id, not a users.id, so comparing it to
--     auth.uid() is always false for a captain.
--   * orders has no SELECT policy for a captain, so an EXISTS on orders inside
--     a policy subquery sees zero rows for them no matter how the join is
--     written. The captain check therefore lives in a SECURITY DEFINER helper.
--
-- get_support_room_contact and the contact feeds already honour the
-- counterparty's flag and row in both directions through
-- _order_number_shared, so nothing changes there: a captain's number reaches
-- the customer only when the captain opted in, and a customer's number
-- reaches the captain only when the customer did.

CREATE OR REPLACE FUNCTION public._is_order_captain(p_order uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1
      FROM public.orders o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.id = p_order
       AND d.user_id = auth.uid()
  );
$function$;

REVOKE EXECUTE ON FUNCTION public._is_order_captain(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._is_order_captain(uuid) TO authenticated;

DROP POLICY IF EXISTS order_number_shares_owner_insert ON public.order_number_shares;
CREATE POLICY order_number_shares_owner_insert ON public.order_number_shares
  FOR INSERT TO authenticated WITH CHECK (
    user_id = auth.uid()
    AND (
      EXISTS (
        SELECT 1 FROM public.orders o
         WHERE o.id = order_number_shares.order_id AND o.user_id = auth.uid()
      )
      OR public._is_order_captain(order_number_shares.order_id)
    )
  );

DROP POLICY IF EXISTS order_number_shares_owner_update ON public.order_number_shares;
CREATE POLICY order_number_shares_owner_update ON public.order_number_shares
  FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (
    user_id = auth.uid()
    AND (
      EXISTS (
        SELECT 1 FROM public.orders o
         WHERE o.id = order_number_shares.order_id AND o.user_id = auth.uid()
      )
      OR public._is_order_captain(order_number_shares.order_id)
    )
  );

-- Select and delete stay owner-only (640): a person manages only their own
-- rows, and nobody can read who else answered for an order.

COMMENT ON TABLE public.order_number_shares IS
  'Per-order number-sharing answers (share/decline). Written by either side of the order - the customer or the assigned captain - and readable only by its owner (640, 644).';
