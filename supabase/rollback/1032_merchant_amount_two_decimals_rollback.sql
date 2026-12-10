-- Rollback of 1032_merchant_amount_two_decimals.
--
-- Drops the two constraints and puts public.merchant_request_payout(numeric, uuid, text) back to 417's
-- body, the one that accepted any scale. It refuses if the body it finds is not the one 1032 installed,
-- because restoring an unread body over a body that something else has since replaced would discard
-- that change.
--
-- Nothing is destroyed: no row is changed, no amount rounded, no column altered. After this rollback the
-- code path accepts 10.005 again, which is what rolling back a decision means. The two amount checks the
-- baseline installed (amount >= 0, amount > 0) are untouched by both directions.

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
  IF to_regprocedure('public.merchant_request_payout(numeric, uuid, text)') IS NULL THEN
    RAISE NOTICE '1032 rolled back: constraints dropped, merchant_request_payout(numeric, uuid, text) is absent so there is no body to restore';
    RETURN;
  END IF;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public.merchant_request_payout(numeric, uuid, text)'::regprocedure;
  IF v_md5 <> 'b24328214042a2d9c9f506c2ddc3f6a3' THEN
    RAISE EXCEPTION '1032 rollback refused: merchant_request_payout body is %, not the body 1032 installed (%).', v_md5, 'b24328214042a2d9c9f506c2ddc3f6a3';
  END IF;

CREATE OR REPLACE FUNCTION public.merchant_request_payout(p_amount numeric, p_merchant_id uuid DEFAULT NULL::uuid, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant public.merchants%ROWTYPE;
  v_balance numeric;
  v_id uuid;
  v_amount numeric;
  v_status text;
  v_owned int;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  -- 417 v2: bound the optional idempotency key (nonempty after trim,
  -- length-capped) before it is stored or indexed.
  IF p_idempotency_key IS NOT NULL
     AND (btrim(p_idempotency_key) = '' OR length(p_idempotency_key) > 128) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_IDEMPOTENCY_KEY');
  END IF;

  -- 417 v2 (NO-GO #126): explicit merchant selection with ownership check.
  -- Lock the merchants row FOR UPDATE FIRST (lock order: merchants ->
  -- merchant_payout_requests -> merchant_ledger), held for the whole
  -- check + insert. The pre-417 body did SELECT ... then EXISTS-check ...
  -- then INSERT with no lock; v1 added this lock but silently picked the
  -- first owned merchant. Now an explicit p_merchant_id must name a
  -- merchant the caller owns, and the one-arg form only auto-resolves when
  -- exactly one merchant is owned.
  IF p_merchant_id IS NOT NULL THEN
    SELECT * INTO v_merchant FROM public.merchants
     WHERE id = p_merchant_id
     FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    IF v_merchant.owner_user_id IS DISTINCT FROM auth.uid() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSE
    -- One-arg compat path. Lock FIRST, then decide: a count-then-select
    -- here races an ownership transfer (count says 1, transfer commits,
    -- the select picks arbitrarily or finds nothing). SELECT ... FOR
    -- UPDATE returns the newest committed row version after any wait, so
    -- re-check FOUND and ownership under the lock, then count: a second
    -- owned merchant committed before this point is seen and refused as
    -- AMBIGUOUS_MERCHANT instead of an arbitrary pick.
    SELECT * INTO v_merchant FROM public.merchants
     WHERE owner_user_id = auth.uid()
     ORDER BY created_at, id
     LIMIT 1
     FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    IF v_merchant.owner_user_id IS DISTINCT FROM auth.uid() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    SELECT count(*) INTO v_owned FROM public.merchants
     WHERE owner_user_id = auth.uid();
    IF v_owned > 1 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'AMBIGUOUS_MERCHANT',
                                'owned_merchants', v_owned);
    END IF;
  END IF;

  -- 417: idempotent retry. A client retry (timeout, app restart) with the
  -- same key and the same amount returns the original request instead of
  -- creating a second one. The same key with a different amount is a
  -- conflict, not a silent replay.
  IF p_idempotency_key IS NOT NULL THEN
    SELECT r.id, r.amount, r.status INTO v_id, v_amount, v_status
      FROM public.merchant_payout_requests r
     WHERE r.merchant_id = v_merchant.id AND r.idempotency_key = p_idempotency_key;
    IF FOUND THEN
      IF v_amount <> p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT',
                                  'id', v_id, 'amount', v_amount, 'status', v_status);
      END IF;
      RETURN jsonb_build_object('ok', true, 'id', v_id, 'duplicate', true,
                                'amount', v_amount, 'status', v_status);
    END IF;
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
  INSERT INTO public.merchant_payout_requests (merchant_id, amount, requested_by, idempotency_key)
  VALUES (v_merchant.id, p_amount, auth.uid(), p_idempotency_key)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public.merchant_request_payout(numeric, uuid, text)'::regprocedure;
  IF v_md5 <> '7eb04906cf5ec635e000a019d302794d' THEN
    RAISE EXCEPTION '1032 rollback: the restored body is %, expected %', v_md5, '7eb04906cf5ec635e000a019d302794d';
  END IF;
  RAISE NOTICE '1032 rolled back: both constraints dropped and merchant_request_payout accepts any scale again';
END
$rollback$;
