-- Rollback for 913. 913 creates nothing: it replaces the whole body of two
-- functions, confirm_handoff and captain_confirm_remittance_qr. So this file is a
-- body restore for each, and nothing is dropped.
--
-- The two restored bodies are the ones 913 replaced, not older copies. The last
-- writer before 913 for each:
--   confirm_handoff           894 (913's own drift guard names 894's settlement
--                             block and obligation pre-lock as what it expects;
--                             896's splice is skipped once 894's body already
--                             takes the insurance account first)
--   captain_confirm_remittance_qr   896 (the obligation-set pre-lock before the
--                             total is read, and the refusal of a leftover)
-- Both were read out of a database carrying 749, 894 and 896 in that order and
-- pinned below, so "restored" is a measurement at both ends.
--
-- The QR body restored here carries the id tiebreaker in its pre-lock ORDER BY
-- (`ORDER BY due_at ASC, created_at ASC, id ASC`). That tiebreaker comes from
-- 749 as amended by #844; without it 896's own postcheck fails, because
-- due_at and created_at are not unique and a sort is not stable, so two
-- obligations sharing both come back unpinned. On a chain where 749 predates
-- #844 the body this file installs is therefore the amended one: a strict
-- improvement, but not byte-identical to what 913 replaced. Rehearsed on the
-- amended chain, which is the chain the approved order builds once #844 lands.
--
-- Read this before running it. Rolling 913 back restores the lock order 913
-- removes: confirm_handoff goes back to taking the handoff row before the
-- insurance pair, and the QR scan goes back to taking the reservation and the
-- commission account in the order each obligation's size happens to produce.
-- The deadlock 913 exists to prevent comes back with it.
--
-- It refuses rather than half-applying. Both installed bodies must be 913's own
-- (confirm_handoff md5 50233f2f22198e702097f1e334ff2086, 4791 bytes;
-- captain_confirm_remittance_qr md5 aa0aad8713bb317b26360a0a674dac72, 10406
-- bytes). If either has moved, the guard raises and neither body is rewritten.
--
-- No BEGIN/COMMIT here: scripts/run_rollback.sh opens the transaction
-- (psql --single-transaction, ON_ERROR_STOP). Run it through the runner.
--
-- Postcheck at the end: each body reads back at the md5 pinned for the body this
-- file installs, and neither carries the 913 marker.

DO $r913_guard$
DECLARE
  v_h text;
  v_q text;
BEGIN
  IF to_regprocedure('public.confirm_handoff(uuid)') IS NULL
     OR to_regprocedure('public.captain_confirm_remittance_qr(text)') IS NULL THEN
    RAISE EXCEPTION '913 rollback refused: a function this file restores does not exist. Nothing was rewritten.';
  END IF;
  v_h := md5(pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure));
  v_q := md5(pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure));
  IF v_h <> '50233f2f22198e702097f1e334ff2086' THEN
    RAISE EXCEPTION '913 rollback refused: confirm_handoff is not 913''s body (md5 %, % bytes). Nothing was rewritten.', v_h, length(pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure));
  END IF;
  IF v_q <> 'aa0aad8713bb317b26360a0a674dac72' THEN
    RAISE EXCEPTION '913 rollback refused: captain_confirm_remittance_qr is not 913''s body (md5 %, % bytes). Nothing was rewritten.', v_q, length(pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure));
  END IF;
END $r913_guard$;

-- 894's confirm_handoff, verbatim.
CREATE OR REPLACE FUNCTION public.confirm_handoff(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;
  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;   -- 894
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  -- 894: the global order, taken in full before the handoff row. The captain is
  -- written on the handoff row and nowhere else this function can reach before
  -- locking, so it is read unlocked here; the handoff row itself is taken under
  -- its own lock at the end of this block, with the two checked against each
  -- other by the confirmation below.
  SELECT driver_id INTO v_drv FROM public.direct_handoffs WHERE order_id = p_order_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  PERFORM 1 FROM public.orders WHERE id = p_order_id FOR UPDATE;
  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  IF v_drv IS NOT NULL THEN
    PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE;
    PERFORM 1 FROM public.driver_insurance_reservations
     WHERE order_id = p_order_id AND driver_id = v_drv FOR UPDATE;
  END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_is_m := EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = h.merchant_id AND m.owner_user_id = v_uid);
  v_is_d := EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = h.driver_id AND d.user_id = v_uid);
  IF NOT v_is_m AND NOT v_is_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF h.state IN ('complaint', 'resolved') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.direct_handoffs SET
    merchant_confirmed_at = CASE WHEN v_is_m THEN COALESCE(merchant_confirmed_at, now()) ELSE merchant_confirmed_at END,
    driver_confirmed_at = CASE WHEN v_is_d THEN COALESCE(driver_confirmed_at, now()) ELSE driver_confirmed_at END
   WHERE order_id = p_order_id
  RETURNING * INTO h;
  UPDATE public.direct_handoffs SET state = CASE
      WHEN h.merchant_confirmed_at IS NOT NULL AND h.driver_confirmed_at IS NOT NULL THEN 'both_confirmed'
      WHEN h.merchant_confirmed_at IS NOT NULL THEN 'merchant_confirmed' ELSE 'driver_confirmed' END
   WHERE order_id = p_order_id;
  -- 894 (the 833 hook from 749's design note): both sides confirmed the
  -- handover, so the order's goods obligation settles here and the commission
  -- is charged once, through the same primitive the QR scan uses. A
  -- half-confirmed handoff never reaches this block.
  SELECT state, driver_id INTO v_state, v_drv FROM public.direct_handoffs WHERE order_id = p_order_id;
  IF v_state = 'both_confirmed' THEN
    SELECT id, amount INTO v_ob_id, v_ob_amount
      FROM public.driver_obligations
     WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
     FOR UPDATE;
    IF v_ob_id IS NOT NULL THEN
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);
      -- the order's insurance hold is the captain's money, and an order that is
      -- settled must not keep holding it (review on #759). The QR path releases
      -- it in the same breath; this path settles the same obligation, so it
      -- releases it too. _driver_insurance_release is idempotent.
      IF v_drv IS NOT NULL THEN
        PERFORM public._driver_insurance_release(v_drv, p_order_id);
      END IF;
      RETURN jsonb_build_object('ok', true, 'settled', true, 'settled_amount', v_ob_amount);
    END IF;
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- 896's captain_confirm_remittance_qr, verbatim.
CREATE OR REPLACE FUNCTION public.captain_confirm_remittance_qr(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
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
  -- 896: lock the obligation set BEFORE reading the total, so the total the
  -- token is validated against is the set this transaction holds. Read first and
  -- lock second, and a concurrent confirmation can settle rows in between: the
  -- token is then consumed against a set that no longer exists. Same rows, same
  -- order as the loop below.
  PERFORM 1 FROM public.driver_obligations
   WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
   ORDER BY due_at ASC, created_at ASC, id ASC
   FOR UPDATE;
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

  IF v_cash_left > 0 THEN
    RAISE EXCEPTION '896: % of the remittance token applied to nothing; the scan is refused and the token is not consumed', v_cash_left;
  END IF;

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

DO $r913_post$
DECLARE
  v_h text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_q text := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
BEGIN
  IF md5(v_h) <> '7d7b3b5b7b000122901b0537069ffc91' THEN
    RAISE EXCEPTION '913 rollback postcheck: confirm_handoff reads back at md5 % (% bytes), not the pinned pre-913 body', md5(v_h), length(v_h);
  END IF;
  IF md5(v_q) <> '300a16685f51c80588f4618995e2debb' THEN
    RAISE EXCEPTION '913 rollback postcheck: captain_confirm_remittance_qr reads back at md5 % (% bytes), not the pinned pre-913 body', md5(v_q), length(v_q);
  END IF;
  IF position('-- 913' in v_h) > 0 OR position('-- 913' in v_q) > 0 THEN
    RAISE EXCEPTION '913 rollback postcheck: a restored body still carries the 913 marker';
  END IF;
  IF position('v_pre_drv' in v_h) > 0 THEN
    RAISE EXCEPTION '913 rollback postcheck: confirm_handoff still carries 913''s unlocked captain read';
  END IF;
  IF position('896: lock the obligation set BEFORE reading the total' in v_q) = 0 THEN
    RAISE EXCEPTION '913 rollback postcheck: the restored QR body lost 896''s obligation pre-lock';
  END IF;
  IF position('applied to nothing; the scan is refused' in v_q) = 0 THEN
    RAISE EXCEPTION '913 rollback postcheck: the restored QR body lost 896''s leftover refusal';
  END IF;
END $r913_post$;
