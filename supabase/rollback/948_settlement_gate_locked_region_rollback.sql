-- 948 rollback: the seven settlement gates go back to resolving the region unlocked.
--
-- Restore first, drop last, one DO block: the runner applies this with
-- --single-transaction, and a COMMIT here would end its transaction early.
--
-- What 948 did: replaced seven bodies so each gate resolves the region through a
-- resolver that locks the account's users row FOR SHARE, and added those seven
-- resolvers. What this undoes: puts the seven bodies back exactly as 749 and 887
-- leave them, and drops the seven _948 resolvers.
--
-- The bodies are restored by their exact source text, which is the text that
-- produced the pinned md5(prosrc) in the first place - the same offline method the
-- migration used, verified there two ways. The guard refuses unless the installed
-- body is 948's (it must call a _948 resolver), so this file cannot overwrite a
-- later fix, and the postcheck asserts the restored body's prosrc md5 against the
-- pin, so it can only pass by restoring the body 948 actually replaced.
--
--
-- THE SEVEN PINS THIS FILE RESTORES, AND THE STATE EACH ONE DESCRIBES
--
--   function                                              prosrc md5 it must read back at
--   admin_review_withdrawal                               4f055e867be9e03b0bbf524332c2ee74   (887, on master)
--   admin_review_driver_insurance_withdraw                f63f3d5f2e4ed4c30dac55e6bcd9420b   (749)
--   admin_settle_from_insurance                           55d8a7c40d1da3e36b757a2f2dd4c1f2   (749; 908 re-emits it when #812 merges, so this pin moves then)
--   owner_decide_settlement_request                       049a0cfe2d91df80ef2b393b727918dd   (749)
--   admin_review_merchant_insurance_withdraw              3bb865b8553650cde8cd8f9697a4f136   (749)
--   admin_settle_customer_refund_from_merchant_insurance  3d3461957e8a21343368b19b98d048fe   (749)
--   admin_settle_customer_refusal                         f12016fed35d8f62200b8307207bf114   (749)
--
-- Two re-pins, not drift, in both directions: 908 re-emits admin_settle_from_insurance,
-- so this file's pin for that function moves when #812 merges; and when 948 lands,
-- 908's pin moves again. Each is a re-pin against a body the other change wrote.
--
-- The lock those resolvers took goes away with them: after this file no gate
-- locks the account row before it authorizes, which is the gap 948 exists to
-- close. Rolling back re-opens it deliberately.
DO $rb948$
DECLARE
  v_src text;
  v_bad text[] := ARRAY[]::text[];
BEGIN

  -- admin_review_withdrawal
  v_src := pg_get_functiondef('public.admin_review_withdrawal'::regprocedure);
  IF position('_948_' in v_src) = 0 THEN
    RAISE NOTICE '948 rollback: admin_review_withdrawal is already the pre-948 body';
  ELSE
    EXECUTE $rbadmin_revi$CREATE OR REPLACE FUNCTION public.admin_review_withdrawal(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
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
$function$;$rbadmin_revi$;
    IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_review_withdrawal'::regprocedure)) <> '4f055e867be9e03b0bbf524332c2ee74' THEN
      v_bad := array_append(v_bad, 'admin_review_withdrawal');
    END IF;
  END IF;

  -- admin_review_driver_insurance_withdraw
  v_src := pg_get_functiondef('public.admin_review_driver_insurance_withdraw'::regprocedure);
  IF position('_948_' in v_src) = 0 THEN
    RAISE NOTICE '948 rollback: admin_review_driver_insurance_withdraw is already the pre-948 body';
  ELSE
    EXECUTE $rbadmin_revi$CREATE OR REPLACE FUNCTION public.admin_review_driver_insurance_withdraw(p_withdrawal_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE w public.driver_insurance_withdrawals%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE; v_user uuid; v_grace integer;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): the grant must cover the region of the ACCOUNT
  -- THE MONEY LEAVES (the captain's), not a NULL region that accepts any grant
  -- row. An unresolvable region refuses loudly; it never falls back to NULL.
  IF public._749_driver_withdrawal_region(p_withdrawal_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the withdrawal''s captain region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_driver_withdrawal_region(p_withdrawal_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO w FROM public.driver_insurance_withdrawals WHERE id = p_withdrawal_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF w.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  SELECT user_id INTO v_user FROM public.drivers WHERE id = w.driver_id;
  IF p_approve THEN
    SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = w.driver_id FOR UPDATE;
    IF a.balance - a.reserved < w.amount THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_RESERVED',
        'available', a.balance - a.reserved, 'requested', w.amount);
    END IF;
    v_grace := public._resolve_grace_hours('driver', w.driver_id, public._driver_region(w.driver_id));
    UPDATE public.driver_insurance_accounts SET balance = balance - w.amount, updated_at = now() WHERE driver_id = w.driver_id;
    INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason, actor_id)
    VALUES (w.driver_id, 'withdraw', NULL, -w.amount, a.balance - w.amount, a.reserved, 'insurance settlement payout', auth.uid());
    UPDATE public.driver_insurance_withdrawals SET status = 'paid', reviewed_by = auth.uid(), reviewed_at = now(),
      review_reason = left(p_reason, 300), paid_at = now(),
      recharge_grace_ends_at = now() + make_interval(hours => v_grace)
     WHERE id = p_withdrawal_id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user, 'تم تحويل فلوس التأمين', 'اتحول ' || w.amount::text || ' جنيه على الرقم اللي بعتّه. قدامك ' || v_grace::text || ' ساعة تشحن تاني وإلا الحساب هيبقى أوفلاين.',
            'insurance_settlement_paid', jsonb_build_object('withdrawal_id', w.id, 'grace_hours', v_grace), 'high', true);
  ELSE
    UPDATE public.driver_insurance_withdrawals SET status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now(),
      review_reason = left(p_reason, 300) WHERE id = p_withdrawal_id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user, 'تم رفض تحويل فلوس التأمين', 'تحويل فلوس التأمين اترفض.', 'insurance_settlement_paid',
            jsonb_build_object('withdrawal_id', w.id, 'approved', false), 'normal', true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;$rbadmin_revi$;
    IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_review_driver_insurance_withdraw'::regprocedure)) <> 'f63f3d5f2e4ed4c30dac55e6bcd9420b' THEN
      v_bad := array_append(v_bad, 'admin_review_driver_insurance_withdraw');
    END IF;
  END IF;

  -- admin_settle_from_insurance
  v_src := pg_get_functiondef('public.admin_settle_from_insurance'::regprocedure);
  IF position('_948_' in v_src) = 0 THEN
    RAISE NOTICE '948 rollback: admin_settle_from_insurance is already the pre-948 body';
  ELSE
    EXECUTE $rbadmin_sett$CREATE OR REPLACE FUNCTION public.admin_settle_from_insurance(p_obligation_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  ob public.driver_obligations%ROWTYPE; v_consumed numeric; v_excess numeric;
  v_d_user uuid; v_m_user uuid;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the obligation's
  -- captain (the insurance account debited), merchant as fallback.
  IF public._749_obligation_region(p_obligation_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the obligation''s captain or merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_obligation_region(p_obligation_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF ob.status = 'settled' THEN RETURN jsonb_build_object('ok', true, 'already', true, 'settled_via', ob.settled_via); END IF;
  IF ob.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF ob.kind <> 'goods' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_KIND'); END IF;
  v_consumed := public._driver_insurance_consume(ob.driver_id, ob.order_id, ob.amount);
  v_excess := ob.amount - v_consumed;
  -- RESOLVED 01:21 EET: the merchant's credit is CAPPED at the captain's
  -- available insurance; the excess is the MERCHANT's loss (he accepted the
  -- under-insured captain after BOTH notifications — warning + floating).
  -- The platform bears NOTHING.
  PERFORM public._merchant_cash_credit(ob.merchant_id, v_consumed, ob.order_id, 'guarantee_payout',
    'guarantee payout — ' || public._749_clean_text(p_reason), auth.uid());
  IF v_excess > 0 THEN
    INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    SELECT ob.merchant_id, 'merchant_borne_excess', ob.order_id, v_excess,
           COALESCE((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = ob.merchant_id), 0),
           'merchant bore the excess: accepted the under-insured captain for this batch', auth.uid()
     WHERE NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                        WHERE order_id = ob.order_id AND kind = 'merchant_borne_excess');
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT u.id, 'نقص تأمين — حالة نزاع', 'ضمان تاجر: التأمين مش مغطي المبلغ (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.',
           'insurance_shortfall_dispute', jsonb_build_object('driver_id', ob.driver_id, 'merchant_id', ob.merchant_id, 'order_id', ob.order_id, 'excess', v_excess), 'high', true
      FROM public.users u WHERE u.role = 'owner';
  END IF;
  PERFORM public._749_settle_obligation(ob.id, 'insurance_guarantee', 0, v_consumed, v_excess, 0);
  IF ob.order_id IS NOT NULL THEN
    PERFORM public._driver_insurance_release(ob.driver_id, ob.order_id);
    UPDATE public.direct_handoffs SET merchant_confirmed_at = COALESCE(merchant_confirmed_at, now()),
      driver_confirmed_at = COALESCE(driver_confirmed_at, now()), state = 'both_confirmed'
     WHERE order_id = ob.order_id AND state NOT IN ('both_confirmed', 'complaint', 'resolved');
    -- ASSUMPTION A12: the sale is complete, so both commissions post.
    PERFORM public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);
  END IF;
  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = ob.driver_id;
  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = ob.merchant_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_m_user, 'تم تعويضك من فلوس تأمين الكابتن', 'تم تعويضك ' || v_consumed::text || ' جنيه من فلوس تأمين الكابتن.' ||
          CASE WHEN v_excess > 0 THEN ' النقص اللي فوق تأمين الكابتن (' || v_excess::text || ' جنيه) عليك — انت وافقت على الكابتن بعد التنبيهين.' ELSE '' END,
          'insurance_guarantee', jsonb_build_object('obligation_id', ob.id, 'merchant_borne_excess', v_excess), true);
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_d_user, 'تم خصم من فلوس التأمين', 'تم خصم ' || v_consumed::text || ' جنيه من فلوس التأمين عشان ما وردتش فلوس التاجر.',
          'insurance_guarantee', jsonb_build_object('obligation_id', ob.id), true);
  RETURN jsonb_build_object('ok', true, 'paid', v_consumed, 'consumed_from_insurance', v_consumed, 'merchant_borne_excess', v_excess);
END;
$function$;$rbadmin_sett$;
    IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_settle_from_insurance'::regprocedure)) <> '55d8a7c40d1da3e36b757a2f2dd4c1f2' THEN
      v_bad := array_append(v_bad, 'admin_settle_from_insurance');
    END IF;
  END IF;

  -- owner_decide_settlement_request
  v_src := pg_get_functiondef('public.owner_decide_settlement_request'::regprocedure);
  IF position('_948_' in v_src) = 0 THEN
    RAISE NOTICE '948 rollback: owner_decide_settlement_request is already the pre-948 body';
  ELSE
    EXECUTE $rbowner_deci$CREATE OR REPLACE FUNCTION public.owner_decide_settlement_request(p_request_id uuid, p_decision text, p_reason text DEFAULT NULL, p_transfer_window text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r public.settlement_requests%ROWTYPE; v_user uuid; v_wid uuid; v_grace integer;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the requesting
  -- account (the account the money leaves).
  IF public._749_settlement_request_region(p_request_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the requesting account''s region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_settlement_request_region(p_request_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_decision NOT IN ('approved', 'postponed') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION'); END IF;
  SELECT * INTO r FROM public.settlement_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF r.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF p_decision = 'postponed' AND char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF p_decision = 'approved' AND char_length(btrim(COALESCE(p_transfer_window, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TRANSFER_WINDOW_REQUIRED');
  END IF;
  IF r.requester_type = 'driver' THEN
    SELECT user_id INTO v_user FROM public.drivers WHERE id = r.requester_id;
  ELSE
    SELECT owner_user_id INTO v_user FROM public.merchants WHERE id = r.requester_id;
  END IF;
  -- 749 review fix (security): no self-approval. A country admin who also owns
  -- the requesting account holds FINANCIAL_SETTLEMENT_APPROVE for his own
  -- region, so without this line he approves his own settlement request and the
  -- region-scoped grant above is satisfied by the same person on both sides.
  IF v_user IS NOT NULL AND v_user = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'detail', 'self_approval_blocked');
  END IF;
  IF p_decision = 'approved' THEN
    UPDATE public.settlement_requests SET status = 'approved', decided_by = auth.uid(), decided_at = now(),
      promised_transfer_window = left(btrim(p_transfer_window), 120) WHERE id = p_request_id;
    -- Payout leg (ASSUMPTION A4): a row in the corresponding
    -- *_insurance_withdrawals table, 'pending' until the money is sent;
    -- the transfer goes to payout_account_number.
    IF r.requester_type = 'driver' THEN
      INSERT INTO public.driver_insurance_withdrawals (driver_id, amount, status, requested_by, settlement_request_id)
      VALUES (r.requester_id, r.amount, 'pending', v_user, p_request_id) RETURNING id INTO v_wid;
      v_grace := public._resolve_grace_hours('driver', r.requester_id, public._driver_region(r.requester_id));
    ELSE
      INSERT INTO public.merchant_insurance_withdrawals (merchant_id, amount, status, requested_by, settlement_request_id)
      VALUES (r.requester_id, r.amount, 'pending', v_user, p_request_id) RETURNING id INTO v_wid;
      v_grace := public._resolve_grace_hours('merchant', r.requester_id, public._merchant_region(r.requester_id));
    END IF;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user, 'تمت الموافقة على طلب التسوية',
            'هنحوّل لك فلوس التأمين خلال ' || btrim(p_transfer_window) || '. قدامك ' || v_grace::text || ' ساعة تشحن تاني بعد التحويل وإلا الحساب هيبقى أوفلاين.',
            'settlement_approved', jsonb_build_object('request_id', p_request_id, 'withdrawal_id', v_wid, 'transfer_window', p_transfer_window), 'high', true);
    RETURN jsonb_build_object('ok', true, 'withdrawal_id', v_wid);
  ELSE
    UPDATE public.settlement_requests SET status = 'postponed', decided_by = auth.uid(), decided_at = now(),
      postponement_reason = left(btrim(p_reason), 300) WHERE id = p_request_id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user, 'تم تأجيل طلب التسوية', 'تم تأجيل طلب التسوية: ' || left(btrim(p_reason), 300),
            'settlement_postponed', jsonb_build_object('request_id', p_request_id), 'normal', true);
    RETURN jsonb_build_object('ok', true);
  END IF;
END;
$function$;$rbowner_deci$;
    IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.owner_decide_settlement_request'::regprocedure)) <> '049a0cfe2d91df80ef2b393b727918dd' THEN
      v_bad := array_append(v_bad, 'owner_decide_settlement_request');
    END IF;
  END IF;

  -- admin_review_merchant_insurance_withdraw
  v_src := pg_get_functiondef('public.admin_review_merchant_insurance_withdraw'::regprocedure);
  IF position('_948_' in v_src) = 0 THEN
    RAISE NOTICE '948 rollback: admin_review_merchant_insurance_withdraw is already the pre-948 body';
  ELSE
    EXECUTE $rbadmin_revi$CREATE OR REPLACE FUNCTION public.admin_review_merchant_insurance_withdraw(p_withdrawal_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE w public.merchant_insurance_withdrawals%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_owner uuid; v_grace integer;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the merchant account
  -- the money leaves.
  IF public._749_merchant_withdrawal_region(p_withdrawal_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the withdrawal''s merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_merchant_withdrawal_region(p_withdrawal_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO w FROM public.merchant_insurance_withdrawals WHERE id = p_withdrawal_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF w.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  SELECT owner_user_id INTO v_owner FROM public.merchants WHERE id = w.merchant_id;
  IF p_approve THEN
    SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = w.merchant_id FOR UPDATE;
    IF COALESCE(a.balance, 0) < w.amount THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_INSURANCE',
        'balance', COALESCE(a.balance, 0), 'requested', w.amount);
    END IF;
    v_grace := public._resolve_grace_hours('merchant', w.merchant_id, public._merchant_region(w.merchant_id));
    UPDATE public.merchant_insurance_accounts SET balance = balance - w.amount, updated_at = now() WHERE merchant_id = w.merchant_id;
    INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (w.merchant_id, 'withdraw', NULL, -w.amount, a.balance - w.amount, 'insurance settlement payout', auth.uid());
    UPDATE public.merchant_insurance_withdrawals SET status = 'paid', reviewed_by = auth.uid(), reviewed_at = now(),
      review_reason = left(p_reason, 300), paid_at = now(),
      recharge_grace_ends_at = now() + make_interval(hours => v_grace)
     WHERE id = p_withdrawal_id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_owner, 'تم تحويل فلوس التأمين', 'اتحول ' || w.amount::text || ' جنيه على الرقم اللي بعتّه. قدامك ' || v_grace::text || ' ساعة تشحن تاني.',
            'insurance_settlement_paid', jsonb_build_object('withdrawal_id', w.id, 'grace_hours', v_grace), 'high', true);
  ELSE
    UPDATE public.merchant_insurance_withdrawals SET status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now(),
      review_reason = left(p_reason, 300) WHERE id = p_withdrawal_id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_owner, 'تم رفض تحويل فلوس التأمين', 'تحويل فلوس التأمين اترفض.', 'insurance_settlement_paid',
            jsonb_build_object('withdrawal_id', w.id, 'approved', false), 'normal', true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;$rbadmin_revi$;
    IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_review_merchant_insurance_withdraw'::regprocedure)) <> '3bb865b8553650cde8cd8f9697a4f136' THEN
      v_bad := array_append(v_bad, 'admin_review_merchant_insurance_withdraw');
    END IF;
  END IF;

  -- admin_settle_customer_refund_from_merchant_insurance
  v_src := pg_get_functiondef('public.admin_settle_customer_refund_from_merchant_insurance'::regprocedure);
  IF position('_948_' in v_src) = 0 THEN
    RAISE NOTICE '948 rollback: admin_settle_customer_refund_from_merchant_insurance is already the pre-948 body';
  ELSE
    EXECUTE $rbadmin_sett$CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_prev numeric;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the merchant account
  -- the money leaves.
  IF public._749_order_merchant_region(p_order_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the order''s merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_order_merchant_region(p_order_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.merchant_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- F2 FIX (trio security review, #611): idempotency guard — a second call
  -- for the same order must NOT deduct again. The ledger insert below is
  -- swallowed by ON CONFLICT DO NOTHING, so without this guard the balance
  -- drops twice with no second ledger row. 'refund_payout' is written only
  -- by this RPC, so its presence means this order was already refunded.
  SELECT amount INTO v_prev FROM public.merchant_insurance_ledger
   WHERE order_id = p_order_id AND kind = 'refund_payout' ORDER BY created_at DESC LIMIT 1;
  IF v_prev IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'refunded', -v_prev);
  END IF;
  -- 749 review fix (security): the refund is capped at the ORDER TOTAL. It was
  -- bounded only by the merchant's insurance balance, so an admin could refund
  -- far more than the customer ever paid. orders.total_amount is the order's
  -- own total (subtotal + delivery_fee + tax - discount, NOT NULL).
  IF round(p_amount, 2) > o.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_ORDER_TOTAL',
      'amount', round(p_amount, 2), 'order_total', o.total_amount);
  END IF;
  -- 749 review fix (second pass): only a PAID order can be refunded. Debiting
  -- the merchant's insurance for a refund that never happened is a quiet loss
  -- with no row the merchant can see, so this refuses outright rather than
  -- debiting and merely skipping the status flip.
  IF o.payment_status IS DISTINCT FROM 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAID', 'payment_status', o.payment_status);
  END IF;
  SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = o.merchant_id FOR UPDATE;
  IF COALESCE(a.balance, 0) < round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_INSURANCE',
      'balance', COALESCE(a.balance, 0), 'shortfall', round(p_amount, 2) - COALESCE(a.balance, 0));
  END IF;
  UPDATE public.merchant_insurance_accounts SET balance = balance - round(p_amount, 2), updated_at = now()
   WHERE merchant_id = o.merchant_id;
  INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (o.merchant_id, 'refund_payout', p_order_id, -round(p_amount, 2), a.balance - round(p_amount, 2),
          'customer refund — ' || public._749_clean_text(p_reason), auth.uid())
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  -- The status flip stays conditional as belt and braces (749 review fix): only
  -- an order that is PAID and not already refunded becomes 'refunded'. The
  -- ORDER_NOT_PAID guard above is what actually stops an unpaid refund; this
  -- clause keeps the write itself from ever claiming one.
  UPDATE public.orders SET payment_status = 'refunded' WHERE id = p_order_id AND payment_status = 'paid';
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id, 'تم خصم استرداد من فلوس التأمين',
         'اتخصم ' || round(p_amount, 2)::text || ' جنيه من فلوس تأمين المحل — استرداد عميل.',
         'insurance_refund', jsonb_build_object('order_id', p_order_id, 'amount', p_amount), 'normal', true
    FROM public.merchants m WHERE m.id = o.merchant_id;
  RETURN jsonb_build_object('ok', true, 'refunded', round(p_amount, 2));
END;
$function$;$rbadmin_sett$;
    IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_settle_customer_refund_from_merchant_insurance'::regprocedure)) <> '3d3461957e8a21343368b19b98d048fe' THEN
      v_bad := array_append(v_bad, 'admin_settle_customer_refund_from_merchant_insurance');
    END IF;
  END IF;

  -- admin_settle_customer_refusal
  v_src := pg_get_functiondef('public.admin_settle_customer_refusal'::regprocedure);
  IF position('_948_' in v_src) = 0 THEN
    RAISE NOTICE '948 rollback: admin_settle_customer_refusal is already the pre-948 body';
  ELSE
    EXECUTE $rbadmin_sett$CREATE OR REPLACE FUNCTION public.admin_settle_customer_refusal(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_consumed numeric; v_excess numeric; v_d_user uuid; v_m_user uuid; v_prev numeric;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the captain whose
  -- insurance is debited, merchant as fallback.
  IF public._749_order_debit_region(p_order_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the order''s captain or merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_order_debit_region(p_order_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.driver_id IS NULL OR o.merchant_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- F2 FIX (trio security review, #611): idempotency guard — a second call
  -- for the same order must NOT deduct again. The driver-side ledger insert
  -- inside _driver_insurance_consume is swallowed by ON CONFLICT DO NOTHING,
  -- so without this guard the insurance balance drops twice with no second
  -- ledger row. The merchant_cash_ledger 'customer_refusal' row is written
  -- only by this RPC (via _merchant_cash_credit), so its presence means
  -- this order was already settled as a refusal. The status check covers
  -- the zero-consume case (no ledger row is written when the driver had no
  -- balance to consume). ROUND-22 FIX: the status is 'cancelled', NOT
  -- 'returned' — the live orders_status_check allows only
  -- pending/confirmed/preparing/ready/delivering/delivered/cancelled
  -- (migration 383), so 'returned' raised 23514 (21st CI failure).
  SELECT amount INTO v_prev FROM public.merchant_cash_ledger
   WHERE order_id = p_order_id AND kind = 'customer_refusal' ORDER BY created_at DESC LIMIT 1;
  IF v_prev IS NOT NULL OR o.status = 'cancelled' THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'deducted', COALESCE(v_prev, 0));
  END IF;
  -- 749 review fix (security): the deduction is capped at the ORDER TOTAL. The
  -- RPC accepted any p_amount above zero, so a country admin could deduct
  -- 10,000 against a 50 EGP order. orders.total_amount is the order's own
  -- total (subtotal + delivery_fee + tax - discount, NOT NULL) — the amount the
  -- customer was charged. _order_goods_value (the goods subtotal) is the wrong
  -- ceiling here: it excludes delivery, which the customer also paid.
  -- 749 review fix (second pass): the ceiling is GREATEST(total_amount,
  -- delivery_fee), not total_amount alone. A fully discounted order has
  -- total_amount 0 but can still owe the 15 EGP delivery fee on a refusal — the
  -- owner's rule (customer who refuses pays the delivery fee only) — so a hard
  -- ceiling at total_amount would refuse the one charge that is actually owed.
  -- The refund RPC keeps total_amount: a refund can never exceed what the
  -- customer paid.
  IF round(p_amount, 2) > GREATEST(o.total_amount, COALESCE(o.delivery_fee, 0)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_ORDER_TOTAL',
      'amount', round(p_amount, 2),
      'order_total', GREATEST(o.total_amount, COALESCE(o.delivery_fee, 0)));
  END IF;
  v_consumed := public._driver_insurance_consume(o.driver_id, p_order_id, round(p_amount, 2));
  v_excess := round(p_amount, 2) - v_consumed;
  PERFORM public._merchant_cash_credit(o.merchant_id, v_consumed, p_order_id, 'customer_refusal',
    'customer refusal — ' || public._749_clean_text(p_reason), auth.uid());
  IF v_excess > 0 THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT u.id, 'نقص تأمين — حالة نزاع', 'رفض عميل: التأمين مش مغطي المبلغ (' || v_excess::text || ' جنيه).',
           'insurance_shortfall_dispute', jsonb_build_object('driver_id', o.driver_id, 'merchant_id', o.merchant_id, 'order_id', p_order_id, 'excess', v_excess), 'high', true
      FROM public.users u WHERE u.role = 'owner';
  END IF;
  -- ASSUMPTION A11 (CORRECTED round 22): a refused order is marked
  -- 'cancelled' — 'returned' is NOT a legal order status (orders_status_check,
  -- migration 383). The refusal is identified by the 'customer_refusal'
  -- ledger row (primary) or the cancelled status (zero-consume case, above).
  UPDATE public.orders SET status = 'cancelled' WHERE id = p_order_id;
  PERFORM public._driver_insurance_release(o.driver_id, p_order_id);
  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = o.driver_id;
  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = o.merchant_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_d_user, 'تم خصم من فلوس التأمين', 'تم خصم ' || v_consumed::text || ' جنيه من فلوس التأمين — الطلب كان مفتوح والعميل رفض يستلمه.',
          'customer_refusal', jsonb_build_object('order_id', p_order_id, 'amount', v_consumed), true);
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_m_user, 'تم تعويضك من فلوس تأمين الكابتن', 'تم تعويضك ' || v_consumed::text || ' جنيه من فلوس تأمين الكابتن.',
          'customer_refusal', jsonb_build_object('order_id', p_order_id, 'amount', v_consumed), true);
  RETURN jsonb_build_object('ok', true, 'deducted', v_consumed, 'uncovered_excess', v_excess);
END;
$function$;$rbadmin_sett$;
    IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_settle_customer_refusal'::regprocedure)) <> 'f12016fed35d8f62200b8307207bf114' THEN
      v_bad := array_append(v_bad, 'admin_settle_customer_refusal');
    END IF;
  END IF;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION '948 rollback postcheck: these did not read back as the pre-948 body: %', array_to_string(v_bad, ', ');
  END IF;
  -- the resolvers, dropped last: nothing that restores a body depends on them
  DROP FUNCTION IF EXISTS public._948_withdrawal_request_region_locked(uuid);
  DROP FUNCTION IF EXISTS public._948_driver_withdrawal_region_locked(uuid);
  DROP FUNCTION IF EXISTS public._948_obligation_region_locked(uuid);
  DROP FUNCTION IF EXISTS public._948_settlement_request_region_locked(uuid);
  DROP FUNCTION IF EXISTS public._948_merchant_insurance_withdraw_region_locked(uuid);
  DROP FUNCTION IF EXISTS public._948_order_merchant_region_locked(uuid);
  DROP FUNCTION IF EXISTS public._948_order_debit_region_locked(uuid);
  IF EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
              WHERE n.nspname = 'public' AND p.proname LIKE '\_948\_%') THEN
    RAISE EXCEPTION '948 rollback postcheck: a _948 resolver is still there';
  END IF;
  RAISE NOTICE '948 rollback: the seven bodies are the pre-948 ones and the resolvers are gone';
END $rb948$;
