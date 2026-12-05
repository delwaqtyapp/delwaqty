-- 823: a merchant is credited for what they sold whatever the customer paid with, and an approved
-- payout has somewhere to go.
--
-- PROVENANCE. The body patched here is _record_order_settlement as defined by
-- 595_settlement_fail_loud.sql, which is the live definition on master at the time of this cut
-- (533 defined it, 595 re-emitted it). Both defects below were re-checked against that body, not
-- against 533's, and both are true of it.
--
--   1. The merchant sale credit (merchant_ledger, entry_type 'credit') sits INSIDE the cash branch.
--      A non-cash platform-model order therefore never credits the merchant: the commission row
--      exists and the money they are owed does not. The block moves out of the cash branch, keeping
--      the direct-model exclusion (a direct-model merchant is paid at handoff and must not be
--      credited again) and keeping the order id and entry_type, so the partial unique index still
--      makes a second credit for one order impossible.
--   2. merchant_payout_requests could be approved and then had nowhere to go: no paid status, no
--      paid_by/paid_at/reference, no RPC. Approving moved nothing, and because the merchant balance
--      is computed from merchant_ledger, a payout that does not debit the ledger leaves the balance
--      inflated and the same money requestable again. Marking paid debits the ledger; that debit is
--      the point of the function rather than an afterthought.
--
-- THE PRECEDENT THIS IS WRITTEN TO. 417's merchant_request_payout holds the merchants row FOR UPDATE
-- across the whole check-then-insert, which is what makes its PENDING_EXISTS answer safe instead of
-- racy, and 533's topup cap does the same. The mark-paid path below follows that standard: the
-- request row is locked, the state is re-read under the lock, and the status guard is repeated in
-- the UPDATE's WHERE clause so a concurrent change cannot slip between the check and the write.
--
-- NOT BUILT HERE, because they are already true of the live bodies: 417 already returns
-- INVALID_AMOUNT on a NULL amount and PENDING_EXISTS, and it is the only live writer of
-- merchant_payout_requests.

-- ---------- 1. the merchant credit is not a cash concept ----------
DO $p1$
DECLARE
  v_def text; v_new text; v_hits int;
  v_block constant text := $q$        -- Platform model: platform owes the merchant goods minus commission.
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
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_record_order_settlement';
  IF v_def IS NULL THEN RAISE EXCEPTION '823: _record_order_settlement not found'; END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_block, ''))) / length(v_block);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '823: expected exactly 1 merchant credit block inside the cash branch, found %', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '823: expected exactly 1 non-cash subsidy anchor, found %', v_hits;
  END IF;
  v_new := replace(v_def, v_block, '');
  v_new := replace(v_new, v_anchor, v_moved || v_anchor);
  EXECUTE v_new;
  SELECT pg_get_functiondef(p.oid) INTO v_new
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_record_order_settlement';
  IF v_new NOT LIKE '%823: the merchant''s sale credit moved out of the cash branch%' THEN
    RAISE EXCEPTION '823: the moved credit block is not in the new body';
  END IF;
  IF v_new LIKE '%-- Platform model: platform owes the merchant goods minus commission.%' THEN
    RAISE EXCEPTION '823: the old in-cash credit block is still present';
  END IF;
END $p1$;

-- ---------- 2. an approved payout can be paid ----------
ALTER TABLE public.merchant_payout_requests
  ADD COLUMN IF NOT EXISTS paid_by uuid,
  ADD COLUMN IF NOT EXISTS paid_at timestamptz,
  ADD COLUMN IF NOT EXISTS payment_reference text
    CHECK (payment_reference IS NULL OR length(payment_reference) <= 120);

DO $status$
BEGIN
  ALTER TABLE public.merchant_payout_requests DROP CONSTRAINT IF EXISTS merchant_payout_requests_status_check;
  ALTER TABLE public.merchant_payout_requests
    ADD CONSTRAINT merchant_payout_requests_status_check
    CHECK (status IN ('pending', 'approved', 'rejected', 'paid'));
END $status$;

CREATE OR REPLACE FUNCTION public.owner_mark_merchant_payout_paid(p_request_id uuid, p_reference text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
BEGIN
  IF NOT public.has_permission('PLATFORM_REVENUE', NULL) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_reference IS NULL OR length(btrim(p_reference)) < 3 THEN
    RAISE EXCEPTION 'REFERENCE_REQUIRED: a payout needs the transfer reference that proves it happened';
  END IF;
  SELECT * INTO v_req FROM public.merchant_payout_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'REQUEST_NOT_FOUND: %', p_request_id;
  END IF;
  IF v_req.status = 'paid' THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'paid_at', v_req.paid_at,
                              'reference', v_req.payment_reference);
  END IF;
  IF v_req.status <> 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_req.status);
  END IF;

  UPDATE public.merchant_payout_requests
     SET status = 'paid', paid_by = auth.uid(), paid_at = now(),
         payment_reference = left(btrim(p_reference), 120)
   WHERE id = p_request_id AND status = 'approved';
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', 'changed');
  END IF;

  -- The debit is why this function exists: the balance is computed from this ledger, so a payout
  -- that does not debit it leaves the same money requestable again.
  INSERT INTO public.merchant_ledger
    (merchant_id, order_id, entry_type, amount, currency, description, created_by)
  VALUES (v_req.merchant_id, NULL, 'payout', v_req.amount, v_req.currency,
          'Payout ' || left(btrim(p_reference), 120), auth.uid());

  PERFORM public.write_audit('MERCHANT_PAYOUT_PAID', 'merchant_payout_requests', p_request_id::text,
    jsonb_build_object('merchant_id', v_req.merchant_id, 'amount', v_req.amount,
                       'currency', v_req.currency, 'reference', left(btrim(p_reference), 120)));

  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id,
         'تم تحويل مستحقاتك',
         'تحويل ' || v_req.amount::text || ' ' || v_req.currency ||
           ' اتنفذ. المرجع: ' || left(btrim(p_reference), 120),
         'merchant_payout_paid',
         jsonb_build_object('request_id', p_request_id, 'amount', v_req.amount,
                            'currency', v_req.currency),
         'normal', true
    FROM public.merchants m
   WHERE m.id = v_req.merchant_id AND m.owner_user_id IS NOT NULL;

  RETURN jsonb_build_object('ok', true, 'status', 'paid', 'amount', v_req.amount);
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_mark_merchant_payout_paid(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_mark_merchant_payout_paid(uuid, text) TO authenticated;
