-- Rollback for 801 (the shop's own cancel after it accepted the order).
--
-- merchant_cancel_order did not exist before 801, so the rollback drops it.
-- Nothing else changed: no column, no policy, no grant, no setting, and no
-- order is uncancelled (those cancellations are real business events).
--
-- No BEGIN/COMMIT: the applier wraps a rollback in its own transaction.

DROP FUNCTION IF EXISTS public.merchant_cancel_order(uuid, text);

DO $post$
BEGIN
  IF to_regprocedure('public.merchant_cancel_order(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '801 rollback: merchant_cancel_order still exists';
  END IF;
  -- the path the app has to fall back on must still be there
  IF to_regprocedure('public.merchant_reject_order(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '801 rollback: merchant_reject_order disappeared';
  END IF;
  IF to_regprocedure('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)') IS NULL THEN
    RAISE EXCEPTION '801 rollback: _finalize_order_cancel disappeared';
  END IF;
  RAISE NOTICE '801 rollback: merchant_cancel_order dropped; the reject path is intact';
END $post$;
