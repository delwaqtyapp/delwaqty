-- 774 — a cancelled order leaves the dispatch queue.
--
-- _finalize_order_cancel set status = 'cancelled' and driver_id = null but
-- left orders.dispatch_status alone. A cancelled order therefore kept
-- dispatch_status = 'ASSIGNED' (or OFFERED / ACCEPTED) with no driver on
-- it: it reads as an order still being dispatched, with nobody carrying it,
-- in every list and count that filters on dispatch_status.
--
-- The fix needs a value that says "cancelled", and the CHECK did not have
-- one, so it is extended. Additive only: every existing value still works.
-- No top-level BEGIN/COMMIT.

DO $ck$
DECLARE c RECORD;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.orders'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%PENDING_DISPATCH%' LOOP
    EXECUTE format('ALTER TABLE public.orders DROP CONSTRAINT %I', c.conname);
  END LOOP;
END
$ck$;

ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_dispatch_status_check;
ALTER TABLE public.orders ADD CONSTRAINT orders_dispatch_status_check
  CHECK (dispatch_status IN ('PENDING_DISPATCH', 'OFFERED', 'ASSIGNED', 'ACCEPTED',
                             'EXPIRED', 'DECLINED', 'RETURNED', 'CANCELLED'));

DO $p_dispatch$
DECLARE
  v_def text;
  v_new text;
  v_a constant text := $q$         stock_decremented = false,
         driver_id = null,$q$;
  v_r constant text := $q$         stock_decremented = false,
         -- 774: a cancelled order must not sit in the dispatch queue as
         -- ASSIGNED with no driver. Its dispatch is cancelled too.
         dispatch_status = 'CANCELLED',
         driver_id = null,$q$;
BEGIN
  v_def := pg_get_functiondef('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure);
  IF position('774: a cancelled order must not sit' in v_def) > 0 THEN
    RAISE NOTICE '774: _finalize_order_cancel already clears dispatch_status';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '774: _finalize_order_cancel anchor (order update) not found exactly once — review by hand';
  END IF;
  v_new := replace(v_def, v_a, v_r);
  EXECUTE v_new;
END
$p_dispatch$;

DO $post$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure);
  IF position('774: a cancelled order must not sit' in v_def) = 0 THEN
    RAISE EXCEPTION '774 postcheck: dispatch_status was not set in _finalize_order_cancel';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.orders'::regclass AND contype = 'c'
       AND pg_get_constraintdef(oid) LIKE '%CANCELLED%') THEN
    RAISE EXCEPTION '774 postcheck: orders.dispatch_status still refuses CANCELLED';
  END IF;
END
$post$;
