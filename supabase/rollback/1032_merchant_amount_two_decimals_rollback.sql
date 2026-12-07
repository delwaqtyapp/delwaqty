-- Rollback of 1032_merchant_amount_two_decimals.
--
-- Drops the two constraints and puts merchant_request_payout back to the body that accepted any scale.
-- It refuses if that body is not the one 1032 installed, because restoring an unread body over it would
-- discard whatever that body does.
--
-- Nothing is destroyed: no row is changed, no amount rounded, no column altered. After this rollback
-- the code path accepts 10.005 again, which is what rolling back a decision means.

DO $rollback$
DECLARE
  v_md5 text;
BEGIN
  IF to_regclass('public.merchant_payout_requests') IS NOT NULL THEN
    ALTER TABLE public.merchant_payout_requests DROP CONSTRAINT IF EXISTS merchant_payout_requests_amount_two_decimals;
  END IF;
  IF to_regclass('public.merchant_ledger') IS NOT NULL THEN
    ALTER TABLE public.merchant_ledger DROP CONSTRAINT IF EXISTS merchant_ledger_amount_two_decimals;
  END IF;
  IF to_regprocedure('public.merchant_request_payout(numeric)') IS NULL THEN
    RAISE NOTICE '1032 rolled back: constraints dropped, merchant_request_payout is absent so there is no body to restore';
    RETURN;
  END IF;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public.merchant_request_payout(numeric)'::regprocedure;
  IF v_md5 <> 'aaa544659f5dc02fc694aa4d0a45aae6' THEN
    RAISE EXCEPTION '1032 rollback refused: merchant_request_payout body is %, not the body 1032 installed (%).', v_md5, 'aaa544659f5dc02fc694aa4d0a45aae6';
  END IF;
  CREATE OR REPLACE FUNCTION public.merchant_request_payout(p_amount numeric)
   RETURNS jsonb
   LANGUAGE plpgsql
   SECURITY DEFINER
   SET search_path TO 'public', 'pg_temp'
  AS $function$
DECLARE
  v_merchant public.merchants%ROWTYPE;
  v_balance numeric;
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants
   WHERE owner_user_id = auth.uid() LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
    INTO v_balance
    FROM public.merchant_ledger WHERE merchant_id = v_merchant.id;
  IF p_amount > v_balance THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE', 'balance', v_balance);
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.merchant_payout_requests
     WHERE merchant_id = v_merchant.id AND status = 'pending'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PENDING_EXISTS');
  END IF;
  INSERT INTO public.merchant_payout_requests (merchant_id, amount, requested_by)
  VALUES (v_merchant.id, p_amount, auth.uid())
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$
  ;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public.merchant_request_payout(numeric)'::regprocedure;
  IF v_md5 <> 'd0aec41d4ad3959174fc0f2032d61de6' THEN
    RAISE EXCEPTION '1032 rollback: the restored body is %, expected %', v_md5, 'd0aec41d4ad3959174fc0f2032d61de6';
  END IF;
  RAISE NOTICE '1032 rolled back: both constraints dropped and merchant_request_payout accepts any scale again';
END
$rollback$;
