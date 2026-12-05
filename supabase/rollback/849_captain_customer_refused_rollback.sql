-- Rollback for 849 (the captain reports that the customer refused the delivery).
--
-- captain_report_customer_refused did not exist before 849, so the rollback
-- drops it. The ledger type stays if any row already uses it: narrowing the
-- check under real compensation rows would either fail or relabel money that
-- was actually paid, and neither is a rollback's job. When no row uses it, the
-- five-value check is restored exactly as it was.
--
-- No BEGIN/COMMIT: the applier wraps a rollback in its own transaction.

DROP FUNCTION IF EXISTS public.captain_report_customer_refused(uuid, text);

DO $post$
BEGIN
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '849 rollback: captain_report_customer_refused still exists';
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_earnings WHERE type = 'cancellation_compensation') THEN
    RAISE NOTICE '849 rollback: compensation rows exist, driver_earnings_type_check left widened';
  ELSE
    ALTER TABLE public.driver_earnings DROP CONSTRAINT IF EXISTS driver_earnings_type_check;
    ALTER TABLE public.driver_earnings ADD CONSTRAINT driver_earnings_type_check
      CHECK (type = ANY (ARRAY['trip'::text, 'bonus'::text, 'tip'::text,
                               'withdrawal'::text, 'adjustment'::text]));
  END IF;
  -- the paths this replaces must still be there
  IF to_regprocedure('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)') IS NULL THEN
    RAISE EXCEPTION '849 rollback: _finalize_order_cancel disappeared';
  END IF;
  IF to_regprocedure('public._wallet_credit(uuid,numeric,text,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '849 rollback: _wallet_credit disappeared';
  END IF;
  RAISE NOTICE '849 rollback: the captain refusal path is gone; refunds and the finalizer are intact';
END $post$;
