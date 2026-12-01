-- 557: admin_review_payout requires the financial-settlement approve permission.
--
-- Security finding (MEDIUM): admin_review_payout only checked
-- _is_country_admin_uid, so any country-level admin could approve or reject
-- a merchant payout, which debits the merchant ledger, without holding any
-- financial permission. Now it also requires has_permission(
-- 'FINANCIAL_SETTLEMENT_APPROVE'): the owner always passes (has_permission
-- returns true for the owner), every other admin needs an explicit grant
-- (the code is not in the default in-scope matrix and is owner-only to
-- delegate under 554).
--
-- Nothing else changes: same signature, same locks, same return codes. A
-- refused caller gets the same {ok:false, code:'FORBIDDEN'} as before.
-- admin_list_payout_requests (458, read-only) gets the same gate so the
-- queue and the action agree.
--
-- Pre-image md5(prosrc) = the 417 body; same value on the migration chain
-- and on prod (security, 2026-12-01):
--   a0f6ed2386d86fce5f086d385f1a5e39  admin_review_payout(uuid,boolean,text)
--   925836469aa10b88901c86a9c4ed4d1d  admin_list_payout_requests(text,integer)
--     (computed from the 458 body; security to confirm on prod)
-- Rollback: rollback/557_admin_review_payout_permission_rollback.sql
-- Apply order: no dependency on other open PRs.

DO $a0$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.admin_review_payout(uuid,boolean,text)'::regprocedure)
     <> 'a0f6ed2386d86fce5f086d385f1a5e39' THEN
    RAISE EXCEPTION '557 aborted: admin_review_payout pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.admin_list_payout_requests(text,integer)'::regprocedure)
     <> '925836469aa10b88901c86a9c4ed4d1d' THEN
    RAISE EXCEPTION '557 aborted: admin_list_payout_requests pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$a0$;

CREATE OR REPLACE FUNCTION public.admin_review_payout(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_balance numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 557: approving or rejecting a payout moves merchant money, so it needs
  -- the financial-settlement approve permission (has_permission lets the
  -- owner through; any other admin needs an explicit grant).
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A NULL decision must not silently act as a rejection.
  IF p_approve IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION');
  END IF;

  -- Resolve the merchant without a lock, then lock in the shared order:
  -- merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  PERFORM 1 FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;

  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  -- Re-checked under both locks: a privileged delete between the unlocked
  -- lookup and the lock, or a review that landed in between, lands here.
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  -- A privileged retarget between lookup and lock must not debit the
  -- merchant we locked for a request that now belongs to another.
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;

  IF p_approve THEN
    -- Re-evaluate available funds at approve time, under the merchant lock.
    -- Balance = credits - debits; pending requests hold no ledger rows, so
    -- this reflects only committed entries.
    SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
      INTO v_balance
      FROM public.merchant_ledger WHERE merchant_id = v_req.merchant_id;
    IF v_req.amount > v_balance THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE',
                                'balance', v_balance);
    END IF;
  END IF;

  UPDATE public.merchant_payout_requests
     SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
         reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason
   WHERE id = p_request_id;
  IF p_approve THEN
    INSERT INTO public.merchant_ledger
      (merchant_id, entry_type, amount, currency, description, created_by)
    VALUES
      (v_req.merchant_id, 'debit', v_req.amount, v_req.currency,
       'Payout request ' || p_request_id::text, auth.uid());
  END IF;
  PERFORM public.log_admin_action(
    CASE WHEN p_approve THEN 'PAYOUT_APPROVED' ELSE 'PAYOUT_REJECTED' END,
    'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'reason', p_reason), p_reason, 'GLOBAL');
  RETURN jsonb_build_object('ok', true);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.admin_review_payout(uuid, boolean, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_payout(uuid, boolean, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_review_payout(uuid, boolean, text) TO service_role;
REVOKE ALL ON FUNCTION public.admin_review_payout(uuid, boolean, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.admin_list_payout_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 557: same permission as admin_review_payout, so the list and the action agree.
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('all','pending','approved','rejected') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'requests', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at) FROM (
      SELECT r.id, r.merchant_id, m.name AS merchant_name, r.amount, r.currency, r.status,
             r.created_at, r.reviewed_at, r.rejection_reason,
             (SELECT COALESCE(sum(CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END), 0)
                FROM public.merchant_ledger l WHERE l.merchant_id = r.merchant_id) AS merchant_balance
        FROM public.merchant_payout_requests r
        JOIN public.merchants m ON m.id = r.merchant_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;

REVOKE ALL ON FUNCTION public.admin_list_payout_requests(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_payout_requests(text, integer) TO authenticated;
