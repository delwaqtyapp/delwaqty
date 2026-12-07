-- Rollback of 1023: drop the caps and restore the two RPC bodies.
--
-- merchant_request_payout goes back to the 417 body and admin_review_payout to
-- the 1022 body (owner-only, no caps). The helpers and admin_payout_limits()
-- are dropped: nothing else calls them, and leaving them behind would leave the
-- panel showing a limit the server does not enforce.

ALTER TABLE public.merchant_payout_requests
  DROP CONSTRAINT IF EXISTS merchant_payout_requests_approved_reviewed;
DROP FUNCTION IF EXISTS public.admin_payout_limits();
DROP FUNCTION IF EXISTS public._payout_daily_used(uuid, uuid);
DROP FUNCTION IF EXISTS public._payout_daily_used(uuid);
DROP FUNCTION IF EXISTS public._payout_day_start();
DROP FUNCTION IF EXISTS public._payout_daily_limit();
DROP FUNCTION IF EXISTS public._payout_request_limit();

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

-- ─── admin_review_payout: take the caps back out, in place ────────────────
-- 1023 inserts the cap checks at one anchor and rewrites nothing else, so the
-- rollback removes exactly what it inserted. Re-emitting the pre-1023 body here
-- instead would restore a copy taken before 971 and take the verified-region
-- read and the authority columns with it - the same mistake, in the file whose
-- job is to undo the migration safely.
DO $rb1023_approve$
DECLARE
  v_oid oid := to_regprocedure('public.admin_review_payout(uuid,boolean,text)');
  v_def text;
  v_cnt integer;
  v_anchor text := $a$  IF p_approve THEN
    -- Re-evaluate available funds at approve time, under the merchant lock.$a$;
  v_new text := $b$  IF p_approve THEN
    -- 1023: the caps apply at approval too. A request created before this
    -- migration, or by any path that bypasses merchant_request_payout, must not
    -- be approvable over the limit.
    IF v_req.amount > public._payout_request_limit() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'OVER_REQUEST_LIMIT',
                                'limit', public._payout_request_limit());
    END IF;
    -- Measured on the day of approval, not the day of the request. The request
    -- being approved is taken out of the sum and its amount added back, so a request
    -- carried over from an earlier day is counted in full today rather than counted
    -- twice or not at all.
    IF public._payout_daily_used(v_req.merchant_id, v_req.id) + v_req.amount
         > public._payout_daily_limit() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'OVER_DAILY_LIMIT',
                                'limit', public._payout_daily_limit(),
                                'used', public._payout_daily_used(v_req.merchant_id, v_req.id) + v_req.amount,
                                'remaining', GREATEST(public._payout_daily_limit() - public._payout_daily_used(v_req.merchant_id, v_req.id), 0));
    END IF;
    -- Re-evaluate available funds at approve time, under the merchant lock.$b$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '1023 rollback: admin_review_payout is not installed; nothing to restore';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('1023: the caps apply at approval' in v_def) = 0 THEN
    RAISE NOTICE '1023 rollback: admin_review_payout does not carry the caps';
    RETURN;
  END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '1023 rollback: the inserted cap block matched % times, expected exactly 1 (md5=%)', v_cnt, md5(v_def);
  END IF;
  EXECUTE replace(v_def, v_new, v_anchor);
  v_def := pg_get_functiondef(v_oid);
  IF position('1023: the caps apply at approval' in v_def) > 0 THEN
    RAISE EXCEPTION '1023 rollback: the cap block is still in admin_review_payout';
  END IF;
  RAISE NOTICE '1023 rollback: admin_review_payout is back to the body it had before the caps';
END
$rb1023_approve$;
