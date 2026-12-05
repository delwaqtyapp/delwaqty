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
-- shops are back-filled, with the stamped rows recorded in
-- migration_771_branch_backfill so the assignment can be undone exactly.
-- The branch_id foreign key becomes ON DELETE SET NULL, so a stamped order
-- no longer blocks branch or merchant deletion. staff_can_branch is NOT changed.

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

-- ── Deleting a merchant (or one of its branches) must not be blocked by the
--    orders it stamped. The branch_id FK was NO ACTION, so a stamped order
--    turned branch and merchant deletion into a foreign-key error — a real
--    break, not a style point. Re-point it at ON DELETE SET NULL: the order
--    keeps its history, the branch reference clears. Recreated by definition
--    (never by a guessed constraint name).
DO $fk$
DECLARE c RECORD;
BEGIN
  FOR c IN SELECT con.conname
             FROM pg_constraint con
            WHERE con.conrelid = 'public.orders'::regclass
              AND con.contype = 'f'
              AND con.confrelid = 'public.branches'::regclass
              AND con.conkey = ARRAY[(SELECT attnum FROM pg_attribute
                                       WHERE attrelid = 'public.orders'::regclass
                                         AND attname = 'branch_id')] LOOP
    EXECUTE format('ALTER TABLE public.orders DROP CONSTRAINT %I', c.conname);
  END LOOP;
END
$fk$;
-- NOT VALID on purpose: adding a foreign key scans every existing order while
-- holding a lock that blocks writes to orders and branches, and checkout or an
-- order-status update can stall for as long as that scan runs. The constraint
-- still enforces every new and updated row; 793 validates the existing rows in
-- its own transaction, where the lock is short and nothing queues behind a
-- long scan inside this file.
ALTER TABLE public.orders
  ADD CONSTRAINT orders_branch_id_fkey FOREIGN KEY (branch_id)
  REFERENCES public.branches(id) ON DELETE SET NULL NOT VALID;

-- ── Provenance for the back-fill: which rows this migration stamped, so an
--    automated assignment can be undone exactly (and so a later reader can
--    tell an inferred branch from a chosen one).
CREATE TABLE IF NOT EXISTS public.migration_771_branch_backfill (
  order_id uuid PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  branch_id uuid NOT NULL,
  merchant_id uuid,
  applied_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE public.migration_771_branch_backfill FROM PUBLIC, anon, authenticated;
ALTER TABLE public.migration_771_branch_backfill ENABLE ROW LEVEL SECURITY;

-- Back-fill: unattributed orders of shops that have exactly one active branch.
-- updated_at is advanced on purpose: the stamp is a real change and anything
-- that syncs on updated_at (realtime, caches, exports) must see it.
WITH upd AS (
  UPDATE public.orders o
     SET branch_id = x.branch_id, updated_at = now()
    FROM (SELECT b.merchant_id, min(b.id::text)::uuid AS branch_id
            FROM public.branches b
           WHERE COALESCE(b.is_active, true) AND b.merchant_id IS NOT NULL
           GROUP BY b.merchant_id
          HAVING count(*) = 1) x
   WHERE o.branch_id IS NULL AND o.merchant_id = x.merchant_id
  RETURNING o.id, o.branch_id, o.merchant_id
)
INSERT INTO public.migration_771_branch_backfill (order_id, branch_id, merchant_id)
SELECT id, branch_id, merchant_id FROM upd
ON CONFLICT (order_id) DO NOTHING;

-- Undo, for the record: resets exactly the rows this migration stamped and
-- leaves a branch an operator or create_order chose alone.
CREATE OR REPLACE FUNCTION public._771_rollback_branch_backfill()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_n integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  WITH back AS (
    DELETE FROM public.migration_771_branch_backfill b
     USING public.orders o
     WHERE o.id = b.order_id AND o.branch_id = b.branch_id
    RETURNING b.order_id
  )
  UPDATE public.orders o SET branch_id = NULL, updated_at = now()
   WHERE o.id IN (SELECT order_id FROM back);
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END;
$function$;
REVOKE ALL ON FUNCTION public._771_rollback_branch_backfill() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._771_rollback_branch_backfill() TO authenticated;

DO $post$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'orders_a_default_branch') THEN
    RAISE EXCEPTION '771 postcheck: orders_a_default_branch missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.orders'::regclass
                   AND contype = 'f' AND confrelid = 'public.branches'::regclass
                   AND confdeltype = 'n') THEN
    RAISE EXCEPTION '771 postcheck: the branch_id FK does not clear on delete';
  END IF;
  RAISE NOTICE '771 postcheck: OK';
END $post$;

-- ── Merchant deletion must survive a stamped order. delete_user_data (583)
--    nulls orders.merchant_id in its merchant block and leaves branch_id
--    set; the orders_branch_match trigger then fires, finds no branch for the
--    NULL merchant and raises 'branch ... does not belong to merchant ...',
--    so deleting a merchant with one stamped order aborts and every retry
--    fails the same way. 771 made that reachable for ordinary orders of a
--    single-branch shop, so 771 clears the branch in the same update. The
--    validator only runs for a non-NULL branch_id, so the cleared rows skip
--    it and every other write keeps the same-merchant check.
DO $del$
DECLARE
  v_def text;
  v_a constant text := $q$    UPDATE public.orders SET merchant_id = NULL WHERE merchant_id = ANY (v_merchant_ids);$q$;
  v_r constant text := $q$    -- 771: clear the branch in the same statement. Orders stamped by
    -- _orders_default_branch would otherwise trip orders_branch_match on the
    -- way to a NULL merchant and abort the deletion.
    UPDATE public.orders SET merchant_id = NULL, branch_id = NULL WHERE merchant_id = ANY (v_merchant_ids);$q$;
BEGIN
  v_def := pg_get_functiondef('public.delete_user_data(uuid)'::regprocedure);
  IF position('branch_id = NULL WHERE merchant_id' in v_def) > 0 THEN
    RAISE NOTICE '771: delete_user_data already clears the branch';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '771: delete_user_data merchant anchor not found exactly once (body drifted)';
  END IF;
  v_def := replace(v_def, v_a, v_r);
  EXECUTE v_def;
  IF position('branch_id = NULL WHERE merchant_id' in
              pg_get_functiondef('public.delete_user_data(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '771 postcheck: delete_user_data still leaves a stamped branch behind';
  END IF;
END
$del$;
