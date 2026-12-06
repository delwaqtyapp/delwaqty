-- 805: admin_review_withdrawal resolves the captain's region before the gate.
--
-- 601 (H1) gated this RPC with has_permission('FINANCIAL_SETTLEMENT_APPROVE')
-- and ONE argument. That is the p_region_id DEFAULT NULL overload, and 648's
-- grant check treats a NULL region as "any grant row counts", so a country
-- admin whose grant covers one region approved withdrawals for captains in
-- another. This is the same shape 749 closed on the six settlement RPCs; 749
-- left this RPC alone because it only re-ran its balance recompute.
--
-- The region is the region of the account the money leaves (the captain).
-- An unresolvable account region falls back to the root region, exactly as 749
-- does: the root is country scope, so a root-scoped grant satisfies it and a
-- governorate-scoped grant does not. The caller refuses only when even the root
-- cannot be resolved, rather than passing NULL on to has_permission.
--
-- Pre-image: md5(prosrc) of admin_review_withdrawal(uuid,boolean,text) as 749
-- leaves it (e675e70647a8983c240ec74416ea9c14). A replay (4f055e867be9e03b0bbf524332c2ee74) is allowed and idempotent; any other
-- body aborts instead of overwriting a later fix.
-- It does NOT reuse 749's _749_driver_withdrawal_region: that resolver reads
-- public.driver_insurance_withdrawals, a different table from the wallet
-- withdrawal_requests this RPC reviews, so pointing it here would resolve
-- the wrong row and answer for the wrong captain. 805 therefore brings its
-- own one-line resolver over withdrawal_requests.
-- Stacks on 749 and must not merge before it. No BEGIN/COMMIT.

DO $gate$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(p.prosrc) INTO v_md5 FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.admin_review_withdrawal(uuid,boolean,text)');
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '805 abort: admin_review_withdrawal(uuid,boolean,text) is missing';
  END IF;
  IF v_md5 IS DISTINCT FROM 'e675e70647a8983c240ec74416ea9c14' AND v_md5 IS DISTINCT FROM '4f055e867be9e03b0bbf524332c2ee74' THEN
    RAISE EXCEPTION '805 abort: admin_review_withdrawal md5 %, re-pin before applying', v_md5;
  END IF;
END
$gate$;

CREATE OR REPLACE FUNCTION public._withdrawal_request_region(p_request_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_region uuid;
BEGIN
  SELECT public._driver_region(w.driver_id) INTO v_region
    FROM public.withdrawal_requests w WHERE w.id = p_request_id;
  RETURN public._ops_scope_region(v_region);
END;
$function$;
REVOKE ALL ON FUNCTION public._withdrawal_request_region(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_review_withdrawal(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.withdrawal_requests%ROWTYPE;
  v_driver_id uuid;
  v_driver public.drivers%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 601 (H1): approving or rejecting a withdrawal moves driver money, so it
  -- needs the financial-settlement approve permission (has_permission lets
  -- the owner through; any other admin needs an explicit grant), exactly
  -- like admin_review_payout (557).
  -- 805: the region of the captain whose money moves. A NULL region on the
  -- account falls back to the root region (country scope), so a root-scoped
  -- grant satisfies it and a governorate-scoped grant does not. Refuse only
  -- when even the root cannot be resolved; never pass NULL to has_permission,
  -- because 648 treats a NULL region as "any grant row counts".
  IF public._withdrawal_request_region(p_request_id) IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNRESOLVED');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._withdrawal_request_region(p_request_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_approve IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION');
  END IF;
  -- A rejection without a reason leaves the driver (and the audit row)
  -- with no explanation for why their held money was returned.
  IF NOT p_approve AND (p_reason IS NULL OR btrim(p_reason) = '') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Lock order (423): drivers row FIRST, request row second, so a review
  -- and a concurrent new request serialize instead of deadlocking.
  SELECT r.driver_id INTO v_driver_id
    FROM public.withdrawal_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_driver FROM public.drivers WHERE id = v_driver_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;

  SELECT * INTO v_req FROM public.withdrawal_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.driver_id IS DISTINCT FROM v_driver_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_RETARGETED');
  END IF;
  -- 601 (H1): the driver must never review their own withdrawal, even when
  -- they also hold the settlement-approve permission.
  IF v_driver.user_id = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
  END IF;

  IF p_approve THEN
    UPDATE public.withdrawal_requests
       SET status = 'approved', processed_at = now(),
           reviewed_by = auth.uid(), rejection_reason = NULL
     WHERE id = p_request_id;
    PERFORM public.log_admin_action(
      'WITHDRAWAL_APPROVED', 'withdrawal_request', p_request_id::text, NULL,
      jsonb_build_object('amount', v_req.amount, 'driver_id', v_req.driver_id),
      p_reason, 'GLOBAL');
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_driver.user_id, 'Withdrawal approved',
      'Your withdrawal request was approved.', 'withdrawal',
      jsonb_build_object('withdrawal_request_id', p_request_id, 'amount', v_req.amount, 'status', 'approved'), true);
  ELSE
    -- 601 (H1): the request-time hold is reversed here. request_withdrawal
    -- (423) deducted the amount up front (negative driver_earnings row +
    -- drivers.earnings_balance); until this migration a rejection left the
    -- money deducted with no coded path to return it. The compensating
    -- row restores the ledger, and the cached balance is recomputed from
    -- the ledger (the same SUM definition 423 uses for its balance check).
    INSERT INTO public.driver_earnings (driver_id, type, amount, description)
    VALUES (v_req.driver_id, 'withdrawal', v_req.amount,
            'Withdrawal request rejected: hold released (' || p_request_id::text || ')');
    UPDATE public.drivers
       SET earnings_balance = public._driver_withdrawable_balance(v_req.driver_id)
     WHERE id = v_req.driver_id;
    UPDATE public.withdrawal_requests
       SET status = 'rejected', processed_at = now(),
           reviewed_by = auth.uid(), rejection_reason = btrim(p_reason)
     WHERE id = p_request_id;
    PERFORM public.log_admin_action(
      'WITHDRAWAL_REJECTED', 'withdrawal_request', p_request_id::text, NULL,
      jsonb_build_object('amount', v_req.amount, 'driver_id', v_req.driver_id),
      p_reason, 'GLOBAL');
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_driver.user_id, 'Withdrawal rejected',
      btrim(p_reason), 'withdrawal',
      jsonb_build_object('withdrawal_request_id', p_request_id, 'amount', v_req.amount, 'status', 'rejected'), true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.admin_review_withdrawal(uuid, boolean, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_withdrawal(uuid, boolean, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_review_withdrawal(uuid, boolean, text) TO service_role;
REVOKE ALL ON FUNCTION public.admin_review_withdrawal(uuid, boolean, text) FROM PUBLIC;
