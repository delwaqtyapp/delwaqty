-- Rollback for 823. The body patch is reversed first, then the payout columns and status.
DO $r1$
DECLARE
  v_def text; v_new text; v_hits int;
  v_moved constant text := $q$        -- 823: the merchant's sale credit moved out of the cash branch. It is owed on
        -- every platform-model order, whatever the customer paid with.
        IF v_merchant_model IS DISTINCT FROM 'direct' THEN
          INSERT INTO public.merchant_ledger
            (merchant_id, order_id, entry_type, amount, currency, description)
          VALUES
            (o.merchant_id, p_order_id, 'credit',
             v_gross - v_commission, v_currency,
             'Order goods ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
          ON CONFLICT (order_id, entry_type)
            WHERE order_id IS NOT NULL AND entry_type = 'credit'
            DO NOTHING;
        END IF;
$q$;
  v_anchor constant text := $q$        -- 395: non-cash credited orders carry no remittance, so the gift$q$;
  v_back constant text := $q$        -- Platform model: platform owes the merchant goods minus commission.
        IF v_merchant_model IS DISTINCT FROM 'direct' THEN
          INSERT INTO public.merchant_ledger
            (merchant_id, order_id, entry_type, amount, currency, description)
          VALUES
            (o.merchant_id, p_order_id, 'credit',
             v_gross - v_commission, v_currency,
             'Order goods ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
          ON CONFLICT (order_id, entry_type)
            WHERE order_id IS NOT NULL AND entry_type = 'credit'
            DO NOTHING;
        END IF;
$q$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='_record_order_settlement';
  IF v_def IS NULL THEN RETURN; END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_moved, ''))) / length(v_moved);
  IF v_hits <> 1 THEN RAISE EXCEPTION '823 rollback: expected 1 moved credit block, found %', v_hits; END IF;
  v_new := replace(v_def, v_moved, '');
  v_new := replace(v_new, v_anchor, v_back || v_anchor);
  EXECUTE v_new;
END $r1$;

DROP FUNCTION IF EXISTS public.owner_mark_merchant_payout_paid(uuid, text);
DELETE FROM public.merchant_ledger WHERE entry_type = 'payout';
UPDATE public.merchant_payout_requests SET status = 'approved', paid_by = NULL, paid_at = NULL, payment_reference = NULL WHERE status = 'paid';
ALTER TABLE public.merchant_payout_requests DROP CONSTRAINT IF EXISTS merchant_payout_requests_status_check;
ALTER TABLE public.merchant_payout_requests
  ADD CONSTRAINT merchant_payout_requests_status_check
  CHECK (status IN ('pending', 'approved', 'rejected'));
ALTER TABLE public.merchant_payout_requests
  DROP COLUMN IF EXISTS payment_reference,
  DROP COLUMN IF EXISTS paid_at,
  DROP COLUMN IF EXISTS paid_by;
