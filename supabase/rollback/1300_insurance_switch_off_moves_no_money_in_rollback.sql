-- 1300_insurance_switch_off_moves_no_money_in_rollback.sql
--
-- Restores the seven bodies exactly as 749_settlement_fix.sql defines them, so a
-- rollback of 1300 leaves the database holding the text it held before 1300 ran.
--
-- This does NOT un-send anything. The notification 1300 deletes is a statement inside a
-- body, not a stored object, so putting the body back puts the statement back; rows it
-- would have written in the meantime were never written and are not restored.

CREATE OR REPLACE FUNCTION public.captain_confirm_remittance_qr(p_token text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  tok public.merchant_remittance_tokens%ROWTYPE;
  v_d uuid; v_m uuid; v_m_user uuid; v_d_user uuid;
  v_total numeric := 0; v_cash_left numeric; v_settled numeric := 0;
  v_short_total numeric := 0; v_consumed_total numeric := 0; v_excess_total numeric := 0;
  ob RECORD; v_cash numeric; v_short numeric; v_consumed numeric; v_excess numeric;
  v_ins jsonb; v_ins_off boolean;
  v_comm jsonb; v_mc_total numeric := 0; v_dc_total numeric := 0;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, user_id INTO v_d, v_d_user FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  -- 749 (round 26, LESSON-040): the toggle state at scan time — when OFF
  -- there is no warning path (driver_accept_batch short-circuits), so the
  -- shortfall texts must not claim the merchant accepted after warnings.
  v_ins_off := NOT public._insurance_enabled();
  IF p_token IS NULL OR btrim(p_token) = '' THEN RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_INVALID'); END IF;
  SELECT * INTO tok FROM public.merchant_remittance_tokens WHERE token = btrim(p_token) FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_INVALID'); END IF;
  -- Idempotent: a second scan of the same token is a no-op.
  IF tok.used_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'amount', tok.amount, 'merchant_id', tok.merchant_id);
  END IF;
  IF tok.expires_at < now() THEN RETURN jsonb_build_object('ok', false, 'code', 'TOKEN_EXPIRED'); END IF;
  v_m := tok.merchant_id;
  SELECT COALESCE(sum(amount), 0) INTO v_total FROM public.driver_obligations
   WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open';
  IF v_total <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_OPEN_OBLIGATIONS'); END IF;
  IF tok.amount > v_total THEN RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_TOO_HIGH', 'open_total', v_total); END IF;

  UPDATE public.merchant_remittance_tokens SET used_at = now() WHERE id = tok.id;
  v_cash_left := tok.amount;

  FOR ob IN SELECT * FROM public.driver_obligations
             WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
             ORDER BY due_at ASC, created_at ASC FOR UPDATE LOOP
    v_cash := LEAST(v_cash_left, ob.amount);
    v_short := ob.amount - v_cash;
    v_cash_left := v_cash_left - v_cash;
    v_settled := v_settled + ob.amount;
    IF v_short = 0 THEN
      PERFORM public._749_settle_obligation(ob.id, 'merchant_qr_scan', v_cash, ob.amount, 0, 0);
    ELSE
      -- Stop-remittance path (a): the shortfall moves from the captain's
      -- insurance directly to the merchant's wallet, CAPPED at the captain's
      -- available insurance (RESOLVED 01:21 EET — the excess is the
      -- merchant's loss; the platform bears nothing; admin notified of the
      -- dispute, but the merchant is NOT credited the excess).
      v_consumed := public._driver_insurance_consume(v_d, ob.order_id, v_short);
      v_excess := v_short - v_consumed;
      v_consumed_total := v_consumed_total + v_consumed;
      v_short_total := v_short_total + v_short;
      v_excess_total := v_excess_total + v_excess;
      PERFORM public._merchant_cash_credit(v_m, v_consumed, ob.order_id, 'stop_remittance_shortfall',
        'stop remittance shortfall — QR scan', NULL);
      IF v_excess > 0 THEN
        INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
        SELECT v_m, 'merchant_borne_excess', ob.order_id, v_excess,
               COALESCE((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = v_m), 0),
               'merchant bore the excess: accepted the under-insured captain for this batch', NULL
         WHERE NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                            WHERE order_id = ob.order_id AND kind = 'merchant_borne_excess');
        INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
        SELECT u.id, 'نقص تأمين — حالة نزاع', CASE WHEN v_ins_off THEN 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — ميزة التأمين مغلقة حالياً والتاجر مش مغطى بالتأمين.' ELSE 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.' END,
               'insurance_shortfall_dispute', jsonb_build_object('driver_id', v_d, 'merchant_id', v_m, 'order_id', ob.order_id, 'excess', v_excess), 'high', true
          FROM public.users u WHERE u.role = 'owner';
      END IF;
      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0);
    END IF;
    -- Auto-recharge (§4n): the reservation releases, capacity comes back.
    IF ob.order_id IS NOT NULL THEN
      PERFORM public._driver_insurance_release(v_d, ob.order_id);
      UPDATE public.direct_handoffs SET merchant_confirmed_at = COALESCE(merchant_confirmed_at, now()),
        driver_confirmed_at = COALESCE(driver_confirmed_at, now()), state = 'both_confirmed'
       WHERE order_id = ob.order_id AND state NOT IN ('both_confirmed', 'complaint', 'resolved');
      -- Merchant receipt confirmation → the merchant's 3% posts (§4c/§4e).
      -- Q2 (owner 2026-12-05 12:19:44,
      -- wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUNDQ0U1QkZFMEIwMUVCRTJBQkY4QjI5N0Y3QkQwQjAA):
      -- the notification below must claim the deduction ONLY if it actually
      -- posted — read the returned merchant_commission, never assume it.
      v_comm := public._749_post_remittance_commissions(v_d, v_m, ob.order_id, ob.amount);
      v_mc_total := v_mc_total + COALESCE((v_comm->>'merchant_commission')::numeric, 0);
      v_dc_total := v_dc_total + COALESCE((v_comm->>'driver_commission')::numeric, 0);
    END IF;
  END LOOP;

  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_m_user, 'استلمت فلوسك من الكابتن',
          'استلمت ' || (tok.amount + v_consumed_total)::text || ' جنيه من الكابتن' ||
          CASE WHEN v_mc_total > 0 THEN ' — تم خصم عمولة ' || round(v_mc_total, 2)::text || ' جنيه.' ELSE ' — لم يتم خصم عمولة.' END ||
          CASE WHEN v_excess_total > 0 THEN CASE WHEN v_ins_off THEN ' النقص (' || v_excess_total::text || ' جنيه) عليك — ميزة التأمين مغلقة حالياً والتاجر مش مغطى بالتأمين.' ELSE ' النقص اللي فوق تأمين الكابتن (' || v_excess_total::text || ' جنيه) عليك — انت وافقت على الكابتن بعد التنبيهين.' END ELSE '' END,
          'remittance_received', jsonb_build_object('driver_id', v_d, 'settled_total', v_settled, 'merchant_borne_excess', v_excess_total), true);
  -- The captain's 7% claim stays unconditional (Q2): the driver leg posts
  -- unconditionally at the top of _749_post_remittance_commissions for
  -- every settled obligation (ob.amount > 0, so the skipped path cannot
  -- occur here) — the claim is always true, unlike the merchant leg.
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_d_user, 'سلّمت الفلوس للتاجر',
          'سلّمت الفلوس للتاجر — تم خصم عمولة ' || round(v_dc_total, 2)::text || ' جنيه — محفظة التأمين اتشحنت تاني.',
          'remittance_delivered', jsonb_build_object('merchant_id', v_m, 'settled_total', v_settled), true);
  SELECT jsonb_build_object('ok', true, 'settled_total', v_settled,
    'cash_received', tok.amount, 'shortfall_from_insurance', v_short_total,
    'merchant_borne_excess', v_excess_total,
    'insurance', jsonb_build_object('balance', (SELECT o_balance FROM public._driver_insurance_available(v_d)),
      'reserved', (SELECT o_reserved FROM public._driver_insurance_available(v_d)),
      'available', (SELECT o_available FROM public._driver_insurance_available(v_d)))) INTO v_ins;
  RETURN v_ins;
END;
$function$;
CREATE OR REPLACE FUNCTION public.driver_insurance_topup_request(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid; v_id uuid; v_min numeric; v_bal numeric;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_proof_path IS NULL OR btrim(p_proof_path) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROOF_REQUIRED');
  END IF;
  IF split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  SELECT captain_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  v_min := COALESCE(v_min, 500);
  SELECT COALESCE(balance, 0) INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id = v_d;
  IF COALESCE(v_bal, 0) + round(p_amount, 2) < v_min THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_BELOW_MINIMUM', 'minimum', v_min);
  END IF;
  IF (SELECT count(*) FROM public.driver_insurance_topups WHERE driver_id = v_d AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.driver_insurance_topups (driver_id, amount, reference, proof_path, requested_by)
  VALUES (v_d, round(p_amount, 2), left(p_reference, 120), left(p_proof_path, 300), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن فلوس تأمين من كابتن', 'كابتن طلب شحن فلوس التأمين ' || round(p_amount, 2)::text || ' جنيه.',
         'insurance_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;
CREATE OR REPLACE FUNCTION public.owner_review_driver_insurance_topup(p_topup_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE t public.driver_insurance_topups%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE; v_user uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO t FROM public.driver_insurance_topups WHERE id = p_topup_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT user_id INTO v_user FROM public.drivers WHERE id = t.driver_id;
  IF v_user = auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF t.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.driver_insurance_topups SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
    reviewed_by = auth.uid(), reviewed_at = now(), review_reason = left(p_reason, 300) WHERE id = p_topup_id;
  IF p_approve THEN
    -- Same-day re-deposit (§4n): the balance is the SUM of all approved
    -- top-ups — a new deposit NEVER overwrites the previous one (no 'drop').
    INSERT INTO public.driver_insurance_accounts (driver_id, balance) VALUES (t.driver_id, 0)
    ON CONFLICT (driver_id) DO NOTHING;
    SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = t.driver_id FOR UPDATE;
    UPDATE public.driver_insurance_accounts SET balance = balance + t.amount, updated_at = now() WHERE driver_id = t.driver_id;
    INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason, actor_id)
    VALUES (t.driver_id, 'topup', NULL, t.amount, a.balance + t.amount, a.reserved, 'insurance topup ' || left(t.id::text, 8), auth.uid());
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_user, CASE WHEN p_approve THEN 'تم شحن فلوس التأمين' ELSE 'تم رفض طلب شحن التأمين' END,
          CASE WHEN p_approve THEN 'تم شحن فلوس التأمين — ' || t.amount::text || ' جنيه — تقدر تبدأ شغل.' ELSE 'طلب شحن التأمين اترفض.' END,
          'insurance_topup', jsonb_build_object('topup_id', t.id, 'approved', p_approve), 'normal', true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;
CREATE OR REPLACE FUNCTION public.admin_review_driver_insurance_withdraw(p_withdrawal_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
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
$function$;
CREATE OR REPLACE FUNCTION public.merchant_insurance_topup_request(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_id uuid; v_min numeric; v_bal numeric;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_proof_path IS NULL OR btrim(p_proof_path) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROOF_REQUIRED');
  END IF;
  IF split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  SELECT merchant_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  v_min := COALESCE(v_min, 200);
  SELECT COALESCE(balance, 0) INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = v_m;
  IF COALESCE(v_bal, 0) + round(p_amount, 2) < v_min THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_BELOW_MINIMUM', 'minimum', v_min);
  END IF;
  IF (SELECT count(*) FROM public.merchant_insurance_topups WHERE merchant_id = v_m AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.merchant_insurance_topups (merchant_id, amount, reference, proof_path, requested_by)
  VALUES (v_m, round(p_amount, 2), left(p_reference, 120), left(p_proof_path, 300), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن تأمين تاجر', 'تاجر طلب شحن فلوس التأمين ' || round(p_amount, 2)::text || ' جنيه.',
         'insurance_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;
CREATE OR REPLACE FUNCTION public.owner_review_merchant_insurance_topup(p_topup_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE t public.merchant_insurance_topups%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_owner uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO t FROM public.merchant_insurance_topups WHERE id = p_topup_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT owner_user_id INTO v_owner FROM public.merchants WHERE id = t.merchant_id;
  IF v_owner = auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF t.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.merchant_insurance_topups SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
    reviewed_by = auth.uid(), reviewed_at = now(), review_reason = left(p_reason, 300) WHERE id = p_topup_id;
  IF p_approve THEN
    INSERT INTO public.merchant_insurance_accounts (merchant_id, balance) VALUES (t.merchant_id, 0)
    ON CONFLICT (merchant_id) DO NOTHING;
    SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = t.merchant_id FOR UPDATE;
    UPDATE public.merchant_insurance_accounts SET balance = balance + t.amount, updated_at = now() WHERE merchant_id = t.merchant_id;
    INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (t.merchant_id, 'topup', NULL, t.amount, a.balance + t.amount, 'insurance topup ' || left(t.id::text, 8), auth.uid());
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_owner, CASE WHEN p_approve THEN 'تم شحن فلوس التأمين' ELSE 'تم رفض طلب شحن التأمين' END,
          CASE WHEN p_approve THEN 'اتضاف ' || t.amount::text || ' جنيه لفلوس تأمين المحل.' ELSE 'طلب شحن التأمين اترفض.' END,
          'insurance_topup', jsonb_build_object('topup_id', t.id, 'approved', p_approve), 'normal', true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;
CREATE OR REPLACE FUNCTION public.admin_review_merchant_insurance_withdraw(p_withdrawal_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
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
$function$;
