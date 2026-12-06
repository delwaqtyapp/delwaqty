-- Rollback for 896. Restores both bodies 896 rewrites and removes the two things
-- it adds.
--
-- 896 changes four things:
--   captain_confirm_delivery_code    replaced whole (the code path locks the
--                                    insurance account first and releases the
--                                    hold after it settles)
--   captain_confirm_remittance_qr    patched at two anchors: the obligation set
--                                    is locked before the total is read, and a
--                                    leftover that applied to nothing refuses the
--                                    scan instead of being dropped
--   _896_lock_message_ar             added, the Arabic lock message
--   orders.delivery_code_attempts    added, with delivery_code_locked_until
--
-- So this restores two bodies and drops two objects. It does not touch
-- confirm_handoff: 896 splices the insurance-account lock into that body only
-- when the body does not already take it first, and 894 rewrites the body to take
-- it first, so on any chain built in the approved order (894 before 896) the
-- splice never ran. The guard accepts both 894's body and the pre-894 body, which
-- lets this file and 894's rollback run in either order; both orders were
-- rehearsed and converge on the same catalogue.
--
-- The two restored bodies are the ones 896 replaced, read out of a database
-- carrying 749 and 894 in that order:
--   captain_confirm_delivery_code   md5 920c4f29a4d8fc1f3e4854e66f1b8740 (1999)
--   captain_confirm_remittance_qr   md5 0c8635e516db5a4e958e824e789bf444 (8730)
-- Both carry the id tiebreaker in the pre-lock ORDER BY from 749 as amended by
-- #844. Without it 896's own postcheck fails, because due_at and created_at are
-- not unique and a sort is not stable. On a chain where 749 predates #844 the
-- restored bodies are the amended ones: a strict improvement, not byte-identical
-- to what 896 replaced.
--
-- Read this before running it. Rolling 896 back puts the code path back to
-- settling before it locks the insurance account and back to not releasing the
-- hold, and puts the QR scan back to reading the obligation total before it locks
-- the set and to dropping a leftover silently. Dropping the two columns discards
-- the attempt counters and any open lock window on every order; the token table
-- and its used marks are untouched, but the counters do not come back.
--
-- It refuses rather than half-applying. The installed bodies must be 896's own
-- (captain_confirm_delivery_code md5 efb1d73e4e8d9a111e57cc9feb181ad1, 7504
-- bytes; captain_confirm_remittance_qr md5 300a16685f51c80588f4618995e2debb,
-- 9445 bytes), the helper must exist and both columns must be on orders. If a
-- later file has patched either body - 913 replaces both whole - the guard raises
-- and nothing is dropped. Roll 913 back first.
--
-- No BEGIN/COMMIT here: scripts/run_rollback.sh opens the transaction
-- (psql --single-transaction, ON_ERROR_STOP). Run it through the runner.
--
-- Postcheck at the end: each body reads back at the md5 pinned for what this file
-- installs, the helper and both columns are gone, confirm_handoff has not moved,
-- and the execute privileges on the code path are the ones 749 left.

DO $r896_guard$
DECLARE
  v_code text;
  v_qr   text;
  v_h    text;
BEGIN
  IF to_regprocedure('public.captain_confirm_delivery_code(uuid,text)') IS NULL
     OR to_regprocedure('public.captain_confirm_remittance_qr(text)') IS NULL THEN
    RAISE EXCEPTION '896 rollback refused: a function this file restores does not exist. Nothing was dropped.';
  END IF;
  IF to_regprocedure('public._896_lock_message_ar(integer)') IS NULL THEN
    RAISE EXCEPTION '896 rollback refused: the lock message helper is missing, so this database is not carrying 896. Nothing was dropped.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'delivery_code_attempts')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                     WHERE table_schema = 'public' AND table_name = 'orders'
                       AND column_name = 'delivery_code_locked_until') THEN
    RAISE EXCEPTION '896 rollback refused: the delivery-code columns are not both on orders, so this database is not carrying 896. Nothing was dropped.';
  END IF;
  v_code := md5(pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure));
  IF v_code <> 'efb1d73e4e8d9a111e57cc9feb181ad1' THEN
    RAISE EXCEPTION '896 rollback refused: the installed captain_confirm_delivery_code is not 896''s (md5 %, % bytes). Nothing was dropped.', v_code, length(pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure));
  END IF;
  v_qr := md5(pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure));
  IF v_qr <> '300a16685f51c80588f4618995e2debb' THEN
    RAISE EXCEPTION '896 rollback refused: the installed captain_confirm_remittance_qr is not 896''s revision (md5 %, % bytes). Nothing was dropped. If 913 has landed, roll that back first.', v_qr, length(pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure));
  END IF;
  IF to_regprocedure('public.confirm_handoff(uuid)') IS NULL THEN
    RAISE EXCEPTION '896 rollback refused: confirm_handoff does not exist. Nothing was dropped.';
  END IF;
  v_h := md5(pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure));
  IF v_h NOT IN ('7d7b3b5b7b000122901b0537069ffc91', '9476a77f5cf4fbc9f8b9aa636b9fa2a2') THEN
    RAISE EXCEPTION '896 rollback refused: confirm_handoff reads back at md5 %, which is neither 894''s body nor the pre-894 body 894''s own rollback restores. Nothing was dropped.', v_h;
  END IF;
END $r896_guard$;

-- 749's captain_confirm_delivery_code, verbatim.
CREATE OR REPLACE FUNCTION public.captain_confirm_delivery_code(p_order_id uuid, p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_d uuid; v_scanned boolean; v_m_user uuid; v_d_user uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, user_id INTO v_d, v_d_user FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF o.delivery_code IS NULL OR o.delivery_code <> btrim(COALESCE(p_code, '')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CODE');
  END IF;
  IF o.delivery_code_used_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CODE_ALREADY_USED');
  END IF;
  UPDATE public.orders SET delivery_code_used_at = now() WHERE id = p_order_id;
  -- Penalty: no trip-start scan for this batch.
  v_scanned := false;
  IF o.batch_id IS NOT NULL THEN
    v_scanned := EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                          WHERE batch_id = o.batch_id AND used_at IS NOT NULL);
  END IF;
  -- The charge itself lives in _749_no_scan_penalty, shared with the two ride
  -- completion routes: confirming the code is not the only way a delivery
  -- closes, and the photo route never reaches this function. penalty_applied
  -- keeps its meaning — a penalty is due for this order — whether or not this
  -- call was the one that charged it.
  IF o.batch_id IS NOT NULL AND NOT v_scanned THEN
    PERFORM public._749_no_scan_penalty(p_order_id);
  END IF;
  RETURN jsonb_build_object('ok', true, 'penalty_applied', (o.batch_id IS NOT NULL AND NOT v_scanned));
END;
$function$;

-- 749's captain_confirm_remittance_qr, verbatim, before 896 patched it.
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

-- The helper goes, then the columns it was added for.
DROP FUNCTION IF EXISTS public._896_lock_message_ar(integer);
ALTER TABLE public.orders DROP COLUMN IF EXISTS delivery_code_locked_until;
ALTER TABLE public.orders DROP COLUMN IF EXISTS delivery_code_attempts;

DO $r896_post$
DECLARE
  v_code text := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  v_qr   text := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
BEGIN
  IF md5(v_code) <> '920c4f29a4d8fc1f3e4854e66f1b8740' THEN
    RAISE EXCEPTION '896 rollback postcheck: captain_confirm_delivery_code reads back at md5 % (% bytes), not the pinned 749 body', md5(v_code), length(v_code);
  END IF;
  IF md5(v_qr) <> '0c8635e516db5a4e958e824e789bf444' THEN
    RAISE EXCEPTION '896 rollback postcheck: captain_confirm_remittance_qr reads back at md5 % (% bytes), not the pinned 749 body', md5(v_qr), length(v_qr);
  END IF;
  IF to_regprocedure('public._896_lock_message_ar(integer)') IS NOT NULL THEN
    RAISE EXCEPTION '896 rollback postcheck: the lock message helper survived the drop';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'orders'
                AND column_name IN ('delivery_code_attempts','delivery_code_locked_until')) THEN
    RAISE EXCEPTION '896 rollback postcheck: a delivery-code column survived the drop';
  END IF;
  IF md5(pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure))
     NOT IN ('7d7b3b5b7b000122901b0537069ffc91', '9476a77f5cf4fbc9f8b9aa636b9fa2a2') THEN
    RAISE EXCEPTION '896 rollback postcheck: confirm_handoff moved, and this file must not touch it';
  END IF;
  IF has_function_privilege('anon','public.captain_confirm_delivery_code(uuid,text)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.captain_confirm_delivery_code(uuid,text)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.captain_confirm_delivery_code(uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION '896 rollback postcheck: the execute privileges on captain_confirm_delivery_code are not the ones 749 left';
  END IF;
  IF position('896: lock the obligation set BEFORE reading the total' in v_qr) > 0
     OR position('applied to nothing; the scan is refused' in v_qr) > 0 THEN
    RAISE EXCEPTION '896 rollback postcheck: the restored QR body still carries an 896 patch';
  END IF;
END $r896_post$;
