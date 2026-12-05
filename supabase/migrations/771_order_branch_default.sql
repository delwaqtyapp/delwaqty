-- 771: orders get a branch at creation, so branch-scoped staff can see them.
-- create_order never set orders.branch_id. staff_can_branch(merchant, NULL)
-- is manager-only (442, unattributed rows), so for a cashier or kitchen
-- user every online order of a single-branch shop was invisible:
-- kitchen_order_queue came back empty and staff_advance_order_status raised
-- "order belongs to another branch".
-- Fix: a BEFORE INSERT trigger on orders stamps branch_id when it is NULL
-- and the merchant has exactly ONE active branch. A shop with several
-- branches still needs the order assigned to one (an unattributed order
-- stays manager-only, as 442 designed). No change to create_order, so no
-- md5-pinned body is touched. Existing NULL-branch orders of single-branch
-- shops are back-filled. staff_can_branch is NOT changed.

CREATE OR REPLACE FUNCTION public._orders_default_branch()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_branch uuid; v_n integer;
BEGIN
  IF NEW.branch_id IS NOT NULL OR NEW.merchant_id IS NULL THEN
    RETURN NEW;
  END IF;
  SELECT count(*), min(b.id::text)::uuid INTO v_n, v_branch
    FROM public.branches b
   WHERE b.merchant_id = NEW.merchant_id AND COALESCE(b.is_active, true);
  IF v_n = 1 THEN
    NEW.branch_id := v_branch;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._orders_default_branch() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS orders_a_default_branch ON public.orders;
CREATE TRIGGER orders_a_default_branch
  BEFORE INSERT ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._orders_default_branch();

-- Back-fill: unattributed orders of shops that have exactly one active branch.
UPDATE public.orders o
   SET branch_id = x.branch_id
  FROM (SELECT b.merchant_id, min(b.id::text)::uuid AS branch_id
          FROM public.branches b
         WHERE COALESCE(b.is_active, true) AND b.merchant_id IS NOT NULL
         GROUP BY b.merchant_id
        HAVING count(*) = 1) x
 WHERE o.branch_id IS NULL AND o.merchant_id = x.merchant_id;

DO $post$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'orders_a_default_branch') THEN
    RAISE EXCEPTION '771 postcheck: orders_a_default_branch missing';
  END IF;
  RAISE NOTICE '771 postcheck: OK';
END $post$;

