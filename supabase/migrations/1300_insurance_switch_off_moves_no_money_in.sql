-- 1300_insurance_switch_off_moves_no_money_in.sql
--
-- WHAT THIS ENFORCES, in the product's own words. 853:108 (the insurance row of
-- platform_features, off_effect_ar):
--
--   "محفظة التأمين تختفي، ومفيش شحن ولا تغطية ولا خصم جديد. اللي رصيده أكبر من صفر
--    يفضل يقدر يطلب تسوية ويسحب فلوسه."
--
-- "The insurance wallet disappears; there is no top-up, no cover, no new deduction.
--  Whoever has a balance above zero can still request a settlement and withdraw his
--  money." That sentence has two halves and this file implements both of them, which
-- is why it looks asymmetric: money in is refused, money out is allowed.
--
-- WHY A NEW FILE. 749 is frozen - an applied file is never edited, and the notes that
-- would have gone in it go in this header instead. Every body below is 749's body,
-- byte for byte, with the edits named in the comment beside each one.
--
-- THE FOUR DEFECTS THIS CLOSES, each measured against the applied bodies before it was
-- written:
--
--  1. captain_confirm_remittance_qr wrote a merchant_cash_ledger row of kind
--     'merchant_borne_excess' while the switch was OFF. _driver_insurance_consume
--     returns 0 when the feature is off (908's kill-switch guard), so v_excess was the
--     whole shortfall and the branch fired on every under-insured scan with the product
--     closed. Now: no excess row while off; the confirm still completes and the
--     obligation is still settled with the shortfall it always recorded.
--  2. the same block raised an owner notification 'نقص تأمين — حالة نزاع' whose
--     off-branch announced that row. Deleted, not gated: with (1) in place the off
--     branch has nothing to announce, and the on branch announces a row the merchant
--     can already read in merchant_cash_ledger.
--  3. the captain's 'سلّمت الفلوس للتاجر' message said "محفظة التأمين اتشحنت تاني" on
--     every scan, including scans where the release found nothing to release. The
--     sentence is now tied to _driver_insurance_release returning true, which happens
--     only when it wrote a 'release' ledger row - a movement that exists, not a state
--     that was assumed.
--  4. the top-up family, and it is narrower than it first looked. REQUESTS were already
--     blocked: 853 put a BEFORE INSERT trigger on both top-up tables and 1227 re-pointed
--     it at each side's own flag, so an insert while off raises INSURANCE_DISABLED with
--     SQLSTATE P0001. What the trigger does not cover is the APPROVAL: that is an UPDATE
--     of status plus an UPDATE of the balance, and the trigger is INSERT-only, so an
--     owner could approve a pending top-up while the feature was off and credit a closed
--     wallet. This file refuses the approval with a code, and gives the request RPCs the
--     same refusal so the caller reads {ok:false, code:INSURANCE_DISABLED} instead of an
--     exception - a code on top of the trigger that already held the line. The merchant
--     side reads _merchant_insurance_enabled(), not the captain's flag. The two
--     withdrawals are deliberately left open and say so in their own bodies.
--
-- THE IN-FLIGHT CASE, DECIDED AND STATED. A top-up requested while the switch was on and
-- approved after it went off is REFUSED at approval. The approval is the moment the
-- money moves, so the state that governs is the state at approval, not the state at
-- request. Approving it would put the captain's cash into a wallet the product has
-- closed and write a 'topup' ledger row for a deposit that cannot be spent, and the
-- owner would have taken money for a feature that is off. The request is left pending,
-- not rejected, so it can be approved unchanged if the feature returns.
--
-- THE ONE-WAY SHAPE, AND THE ONE OTHER PATH THAT CREDITS THE WALLET. With both
-- withdrawals open and both top-ups closed, the switch-off state moves money out and
-- never in: a captain or merchant can always take his balance back and can never add to
-- it. That is 853:108 exactly, and it means the invariant is "the insurance wallet can
-- only shrink while the feature is off".
--
-- CHECKED, and it does not hold cleanly. Every writer of driver_insurance_accounts and
-- merchant_insurance_accounts in the applied tree, read at 7dcf2d14b over files numbered
-- 1296 and below: the only two statements that increase either balance are this file's
-- approval bodies (refused while off, above) and 855's owner_adjust_insurance_balance,
-- which sets balance = v_after from an owner-supplied delta, writes a ledger row of kind
-- 'adjust' plus an audit row, and is bounded by insurance_adjust_ceiling. It is NOT gated
-- on the switch. So an owner adjustment can still increase an insurance balance while the
-- feature is off, and the one-way invariant is true of every path a captain or merchant
-- can reach, not of every path in the database. Every other writer decreases: withdraw
-- (both ledgers), guarantee_payout and reserve/release (driver), refund_payout (merchant).
-- WHAT BOUNDS 855, because "not gated" on its own reads as unbounded. The delta is
-- owner-supplied; it must be non-zero and not NaN or an infinity; abs(amount) above
-- platform_settings.insurance_adjust_ceiling refuses; the result may not fall below zero,
-- nor below a driver's reserved amount; and it writes a ledger row of kind 'adjust' plus an
-- INSURANCE_ADJUST audit row carrying the before and after balance, the actor, the reason
-- and whether the feature was on when it ran.
--
-- AND THE BOUND IS NOMINAL TODAY, which makes this a recorded DEFECT and not a recorded
-- tool. 855 adds insurance_adjust_ceiling as a nullable column whose CHECK explicitly
-- permits NULL, and nothing in the tree ever sets it - the only writer is the owner's
-- set_insurance_adjust_ceiling. The guard reads
--   IF v_ceiling IS NOT NULL AND abs(v_amt) > v_ceiling
-- so with the column unset the ceiling check is skipped and any adjustment up to
-- numeric(12,2) passes, including while the switch is off. Not fixed here: 855 is applied,
-- the fix is a seeded ceiling or a NOT NULL, and that is a decision about the feature's
-- defaults for whoever owns them, not a side effect of this migration.
--
-- AND THE REMEDY IS NOT "SET IT BY HAND". set_insurance_adjust_ceiling (855:121-140)
-- refuses zero, negatives, NaN and the infinities, but it accepts NULL ON PURPOSE - its
-- own comment reads "Owner sets or clears the ceiling. NULL clears it" - and the clear is
-- audited as INSURANCE_ADJUST_CEILING with the old and new value. So the ceiling is a
-- value the owner can remove at will, which is a design and not an oversight: NULL means
-- "no bound" rather than "unset". The defect is therefore both the default and the
-- meaning of NULL, and neither a seed nor a hand-set value fixes it. The fix is a NOT
-- NULL on the column plus a refusal of NULL in the setter, or a separate explicit flag
-- for clearing - an owner decision about what an unbounded adjustment is for.
--
-- NOT CHECKED: paths outside these two tables' writers - a restore, a manual SQL session,
-- or any future function that credits them. Recorded as a finding, not fixed: gating 855
-- was not in this item's scope and 855 is an applied file.

-- NUMBER. 1300, allocated 2026-12-10 10:33 EET. Floor = max(tree top, production's
-- applied high-water) + 1: master 7dcf2d14b15e25a5dc1c54fcf77c8490d02761c8 has numeric
-- top 1296 and production's registry high-water is 1285, so the floor is 1297. 1297 is
-- held by name by the tool/1297-prosrc-drift-report lane; 1298 and 1299 are held by
-- pushed files on open pull requests #1624 and #1626. 1300 is claimed by nothing on any
-- ref in the clone.
--
-- NOT APPLIED. This file is written and waits for its window; it changes money paths and
-- nothing here has run against production.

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
  v_released integer := 0;   -- 1300: releases that actually moved the wallet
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
      -- 1300: WHILE THE SWITCH IS OFF NO EXCESS IS WRITTEN. _driver_insurance_consume
      -- returns 0 when the feature is off (908's guard), so v_excess was the whole
      -- shortfall and this branch wrote a merchant_borne_excess row on every
      -- under-insured scan with the product closed. The merchant still bore the
      -- shortfall - that is arithmetic, not a policy - but the ledger no longer
      -- records it as a decision anybody made while the feature was off.
      IF v_excess > 0 AND NOT v_ins_off THEN
        INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
        SELECT v_m, 'merchant_borne_excess', ob.order_id, v_excess,
               COALESCE((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = v_m), 0),
               'merchant bore the excess: accepted the under-insured captain for this batch', NULL
         WHERE NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                            WHERE order_id = ob.order_id AND kind = 'merchant_borne_excess');
        -- 1300: the owner's 'نقص تأمين — حالة نزاع' notification is DELETED, not
        -- gated. Its off-branch announced an excess that this migration no longer
        -- writes, and its on-branch announced a row the merchant can already see in
        -- merchant_cash_ledger. A notification whose only content is the row it
        -- points at does not need a second state to be right about.
      END IF;
      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0);
    END IF;
    -- Auto-recharge (§4n): the reservation releases, capacity comes back.
    IF ob.order_id IS NOT NULL THEN
      -- 1300: the release returns true only when it found a held reservation and
      -- wrote a 'release' ledger row. The captain's message below claims the
      -- wallet was charged again, so it is tied to this count, not to the switch.
      IF public._driver_insurance_release(v_d, ob.order_id) THEN
        v_released := v_released + 1;
      END IF;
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
          'سلّمت الفلوس للتاجر — تم خصم عمولة ' || round(v_dc_total, 2)::text || ' جنيه' ||
          CASE WHEN v_released > 0 THEN ' — محفظة التأمين اتشحنت تاني.' ELSE '.' END,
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
  -- 1300: 853:108 says a closed feature has no top-up. Refused here, before any
  -- row exists, so the owner never has a request to approve for money the
  -- product is not taking.
  IF NOT public._insurance_enabled() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_DISABLED');
  END IF;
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
  -- 1300: THE APPROVAL IS THE MOMENT THE MONEY MOVES, so the switch is read here
  -- and not at request time. A request raised while the feature was on and
  -- approved after it went off is REFUSED: the captain's money would otherwise
  -- enter a wallet the product has closed, and the ledger would say 'topup' for a
  -- deposit nobody can spend. The request stays pending and can be approved in
  -- the window if the feature comes back. A rejection is always allowed - a
  -- refusal costs the captain nothing and must not be blocked by the switch.
  IF p_approve AND NOT public._insurance_enabled() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_DISABLED');
  END IF;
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
  -- 1300: DELIBERATELY NOT GATED ON THE SWITCH. 853:108: "اللي رصيده أكبر من
  -- صفر يفضل يقدر يطلب تسوية ويسحب فلوسه" - a captain holding a balance must be
  -- able to take his money back while the feature is off. Blocking this would
  -- strand his cash behind a switch he cannot flip.
  -- (this comment is the whole change to this body)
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
  -- 1300: 853:108, merchant half - a closed feature has no top-up. The merchant side
  -- reads ITS OWN switch: 1227 split one flag into two and _insurance_enabled() is the
  -- captain's. Reading the wrong one would refuse a merchant top-up because the
  -- captain's feature is off, or accept it because the captain's is on.
  IF NOT public._merchant_insurance_enabled() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_DISABLED');
  END IF;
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
  -- 1300: the approval is the moment the money moves; same rule and same reason
  -- as the captain's leg above. Rejection stays open in both states.
  IF p_approve AND NOT public._merchant_insurance_enabled() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_DISABLED');
  END IF;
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
  -- 1300: DELIBERATELY NOT GATED ON THE SWITCH - the merchant half of 853:108's
  -- sentence. A merchant holding a balance must be able to take his money back
  -- while the feature is off.
  -- (this comment is the whole change to this body)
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
