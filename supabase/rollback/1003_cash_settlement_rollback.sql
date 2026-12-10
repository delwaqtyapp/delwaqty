-- Rollback for 1003: drop the cash settlement doors and the record they write.
--
-- IT REFUSES TO RUN WHILE A SETTLED ROW EXISTS. Dropping cash_reference and
-- settled_in_cash_at would erase the only record that money was handed over, and
-- a settled row would silently become an approved or pending one with no trace of
-- the payment. If this rollback is needed while such rows exist, export them
-- first, then delete this guard deliberately.
--
-- WHICH DATABASE THIS IS WRITTEN FOR. It restores the two status CHECKs to the
-- definitions this migration replaced: refund_requests from 457, topup_requests
-- from the 000 baseline. Both are at or below 877.

DO $rb_1003_guard$
DECLARE
  v_refunds integer;
  v_topups integer;
BEGIN
  SELECT count(*) INTO v_refunds FROM public.refund_requests WHERE status = 'settled_cash';
  SELECT count(*) INTO v_topups FROM public.topup_requests WHERE status = 'settled_cash';
  IF v_refunds > 0 OR v_topups > 0 THEN
    RAISE EXCEPTION 'rollback 1003 abort: % refund(s) and % top-up(s) are settled in cash; dropping the columns would erase the record of that money. Export them first.',
      v_refunds, v_topups;
  END IF;
END
$rb_1003_guard$;

DROP FUNCTION IF EXISTS public.admin_settle_refund_in_cash(uuid, text, numeric, text);
DROP FUNCTION IF EXISTS public.admin_settle_topup_in_cash(uuid, text, numeric, text);

ALTER TABLE public.refund_requests DROP CONSTRAINT IF EXISTS refund_requests_cash_settled_chk;
ALTER TABLE public.refund_requests DROP COLUMN IF EXISTS settled_in_cash_at;
ALTER TABLE public.refund_requests DROP COLUMN IF EXISTS settled_in_cash_by;
ALTER TABLE public.refund_requests DROP COLUMN IF EXISTS cash_reference;
ALTER TABLE public.refund_requests DROP CONSTRAINT IF EXISTS refund_requests_status_check;
ALTER TABLE public.refund_requests ADD CONSTRAINT refund_requests_status_check
  CHECK (status IN ('pending','approved','rejected'));

ALTER TABLE public.topup_requests DROP CONSTRAINT IF EXISTS topup_requests_cash_settled_chk;
ALTER TABLE public.topup_requests DROP COLUMN IF EXISTS settled_in_cash_at;
ALTER TABLE public.topup_requests DROP COLUMN IF EXISTS settled_in_cash_by;
ALTER TABLE public.topup_requests DROP COLUMN IF EXISTS cash_reference;
ALTER TABLE public.topup_requests DROP COLUMN IF EXISTS settlement_note;
ALTER TABLE public.topup_requests DROP CONSTRAINT IF EXISTS topup_requests_status_check;
ALTER TABLE public.topup_requests ADD CONSTRAINT topup_requests_status_check
  CHECK (status = ANY (ARRAY['pending','under_review','approved','rejected','cancelled']));
