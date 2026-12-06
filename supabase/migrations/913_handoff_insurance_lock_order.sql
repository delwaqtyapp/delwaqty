-- 913: one lock order for the handoff, the insurance pair and the commission.
--
-- THE ORDER, once, for every path that settles an order:
--   orders -> driver_obligations -> driver_insurance_accounts ->
--   driver_insurance_reservations -> direct_handoffs ->
--   merchant_commission_accounts -> merchant wallet -> driver wallet.
-- A row earlier in that list is taken before a row later in it, always, and a
-- path that needs a later row takes the earlier ones first even when it will
-- not use them until the end.
--
-- confirm_handoff was the outlier, and 894's header said the fix was in flight:
-- "This order is not yet taken by confirm_handoff (it takes the handoff row
-- before the insurance pair); the fix is in flight, and this line goes with
-- it." This is that fix. It goes one row past that sentence, because the
-- insurance pair is two rows and the reservation is the one the QR path holds
-- while it waits for the handoff.
--
-- The rule is the direction of travel, not yet the whole map:
-- merchant_stop_remittance, admin_settle_from_insurance and the QR scan do not
-- take the orders row first, and merchant_cash_balances (through
-- _merchant_cash_credit) is still taken before the commission accounts on the
-- shortfall branch. Naming the gap is the point. A path that ignores the list
-- can still deadlock with one that follows it, so those are the next ones.
--
-- This migration replaces whole function bodies with a drift guard instead of
-- patching anchored text, deliberately: three collisions today came from
-- anchors. 894 and 896 each spliced confirm_handoff by string position, and
-- each splice was correct only against the exact text the one before it left,
-- so the final body could not be read from any file and three reviewers read it
-- three different ways. A body written whole cannot collide with a body written
-- whole. The guard below refuses to run when the database is not in the state
-- this file was written against, and names the marker that is missing.
--
-- What changes, in these two functions only:
--   confirm_handoff: the captain comes from an unlocked read of the handoff
--     row, then the insurance account, then the reservation, then the handoff
--     row under its lock with the state re-checked, then settle, then release.
--   captain_confirm_remittance_qr: the insurance account, the reservation and
--     the handoff row are taken at the top of each obligation's turn, before
--     any money moves for it. Before this, a short obligation took the
--     reservation and then the commission account while a whole one took the
--     commission account and then the reservation.
--
-- Both paths resolve the insurance holder through _driver_insurance_payer(order)
-- rather than through the handoff's captain, because after a reassignment those
-- are different captains (908). The fallback to the local value keeps the
-- unreassigned case identical. This file therefore requires 908; the drift guard
-- refuses to run without it.
--
-- Nothing else moves: same arithmetic, same ledger rows, same notifications,
-- same return values, same grants.

BEGIN;

-- Drift guard: the bodies this file replaces are the 533+894+896 result and the
-- 749+896 result. If either is not that, stop and name what is missing rather
-- than overwriting someone's newer work.
DO $drift$
DECLARE
  v_h text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_q text := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
BEGIN
  IF to_regprocedure('public._driver_insurance_payer(uuid)') IS NULL THEN
    RAISE EXCEPTION '913 requires 908: public._driver_insurance_payer(uuid) does not exist';
  END IF;
  IF position('-- 913' in v_h) > 0 AND position('-- 913' in v_q) > 0 THEN
    RAISE NOTICE '913: already applied; both bodies carry the 913 marker, nothing rewritten';
    RETURN;
  END IF;
  IF position('handoff_confirmed' in v_h) = 0 THEN
    RAISE EXCEPTION '913 drift: confirm_handoff is missing 894 settlement block';
  END IF;
  IF position('PERFORM 1 FROM public.driver_obligations' in v_h) = 0 THEN
    RAISE EXCEPTION '913 drift: confirm_handoff is missing 894 obligation pre-lock';
  END IF;
  IF position('driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE' in v_h) = 0 THEN
    RAISE EXCEPTION '913 drift: confirm_handoff is missing 896 insurance-account lock';
  END IF;
  IF position('UPDATE public.merchant_remittance_tokens SET used_at' in v_q) = 0 THEN
    RAISE EXCEPTION '913 drift: captain_confirm_remittance_qr is not the 896 revision';
  END IF;
  IF position('896: lock the obligation set BEFORE reading the total' in v_q) = 0 THEN
    RAISE EXCEPTION '913 drift: captain_confirm_remittance_qr is missing 896 obligation pre-lock';
  END IF;

  EXECUTE $ddl913$

CREATE OR REPLACE FUNCTION public.confirm_handoff(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;
  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;   -- 894
  v_pre_drv uuid;                                                -- 913
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  -- 913: the captain is written on the handoff row and nowhere else this
  -- function can reach before locking, so it is read unlocked here, the
  -- insurance pair is locked for it, and the handoff row is taken under its own
  -- lock below with the two checked against each other.
  SELECT driver_id INTO v_pre_drv FROM public.direct_handoffs WHERE order_id = p_order_id;
  -- 913: on a reassigned order the hold belongs to the captain who placed it, not
  -- to the one the handoff now names (908). Lock the pair for the holder.
  v_pre_drv := COALESCE(public._driver_insurance_payer(p_order_id), v_pre_drv);
  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  IF v_pre_drv IS NOT NULL THEN
    PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_pre_drv FOR UPDATE;
    PERFORM 1 FROM public.driver_insurance_reservations
     WHERE order_id = p_order_id AND driver_id = v_pre_drv FOR UPDATE;
  END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- 913: a reassignment between the unlocked read and the lock would leave the
  -- settle below taking a pair this transaction does not hold, which is the
  -- order this migration exists to remove. Take the new captain's pair now.
  IF h.driver_id IS DISTINCT FROM v_pre_drv AND h.driver_id IS NOT NULL THEN
    PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = h.driver_id FOR UPDATE;
    PERFORM 1 FROM public.driver_insurance_reservations
     WHERE order_id = p_order_id AND driver_id = h.driver_id FOR UPDATE;
  END IF;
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
      IF v_drv IS NOT NULL THEN
        PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE;
      END IF;
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);
      -- the order's insurance hold is the captain's money, and an order that is
      -- settled must not keep holding it (review on #759). The QR path releases
      -- it in the same breath; this path settles the same obligation, so it
      -- releases it too. _driver_insurance_release is idempotent.
      IF v_drv IS NOT NULL THEN
        PERFORM public._driver_insurance_release(v_pre_drv, p_order_id);
      END IF;
      RETURN jsonb_build_object('ok', true, 'settled', true, 'settled_amount', v_ob_amount);
    END IF;
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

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
  v_holder uuid;                                               -- 913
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
   ORDER BY due_at ASC, created_at ASC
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
    -- 913: the insurance pair and the handoff row, in the global order, before
    -- any money moves for this order. The consume and the release below re-take
    -- the same two rows in the same order, which is why they can follow either
    -- branch: a short obligation and a whole one now walk the same path.
    IF ob.order_id IS NOT NULL THEN
      -- 913: the hold belongs to the captain who placed it, which after a
      -- reassignment is not v_d (908). Resolve the holder, fall back to v_d when
      -- the order carries no hold and no obligation captain.
      v_holder := COALESCE(public._driver_insurance_payer(ob.order_id), v_d);
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_holder FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_reservations
       WHERE order_id = ob.order_id AND driver_id = v_holder FOR UPDATE;
      UPDATE public.direct_handoffs SET merchant_confirmed_at = COALESCE(merchant_confirmed_at, now()),
        driver_confirmed_at = COALESCE(driver_confirmed_at, now()), state = 'both_confirmed'
       WHERE order_id = ob.order_id AND state NOT IN ('both_confirmed', 'complaint', 'resolved');
    END IF;
    IF v_short = 0 THEN
      PERFORM public._749_settle_obligation(ob.id, 'merchant_qr_scan', v_cash, ob.amount, 0, 0);
    ELSE
      -- Stop-remittance path (a): the shortfall moves from the captain's
      -- insurance directly to the merchant's wallet, CAPPED at the captain's
      -- available insurance (RESOLVED 01:21 EET — the excess is the
      -- merchant's loss; the platform bears nothing; admin notified of the
      -- dispute, but the merchant is NOT credited the excess).
      v_consumed := public._driver_insurance_consume(v_holder, ob.order_id, v_short);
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
               'insurance_shortfall_dispute', jsonb_build_object('driver_id', v_holder, 'merchant_id', v_m, 'order_id', ob.order_id, 'excess', v_excess), 'high', true
          FROM public.users u WHERE u.role = 'owner';
      END IF;
      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0);
    END IF;
    -- Auto-recharge (§4n): the reservation releases, capacity comes back.
    IF ob.order_id IS NOT NULL THEN
      PERFORM public._driver_insurance_release(v_holder, ob.order_id);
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

-- Postcheck: the order this file exists to establish, read back from the
-- deployed bodies rather than assumed. Positions are compared inside the body
-- only, because the DECLARE line names the same tables.
$ddl913$;
END $drift$;

DO $check913$
DECLARE
  v_h text; v_q text; v_hb text; v_qb text; v_bad text[] := ARRAY[]::text[];
BEGIN
  v_h := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_q := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  v_hb := substr(v_h, position('BEGIN' in v_h));
  v_qb := substr(v_q, position('BEGIN' in v_q));

  IF position('driver_insurance_reservations' in v_hb) = 0
     OR position('driver_insurance_reservations' in v_hb) > position('direct_handoffs WHERE order_id = p_order_id FOR UPDATE' in v_hb) THEN
    v_bad := array_append(v_bad, 'confirm_handoff takes the handoff row before the insurance reservation');
  END IF;
  IF position('driver_insurance_accounts' in v_hb) > position('direct_handoffs WHERE order_id = p_order_id FOR UPDATE' in v_hb) THEN
    v_bad := array_append(v_bad, 'confirm_handoff takes the handoff row before the insurance account');
  END IF;
  IF position('driver_obligations' in v_hb) > position('driver_insurance_accounts' in v_hb) THEN
    v_bad := array_append(v_bad, 'confirm_handoff takes the insurance account before the obligations');
  END IF;

  IF position('driver_insurance_reservations' in v_qb) = 0
     OR position('driver_insurance_reservations' in v_qb) > position('UPDATE public.direct_handoffs' in v_qb) THEN
    v_bad := array_append(v_bad, 'captain_confirm_remittance_qr takes the handoff before the insurance reservation');
  END IF;
  IF position('UPDATE public.direct_handoffs' in v_qb) > position('public._749_settle_obligation' in v_qb) THEN
    v_bad := array_append(v_bad, 'captain_confirm_remittance_qr settles before it takes the handoff');
  END IF;

  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '913 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check913$;

COMMIT;
