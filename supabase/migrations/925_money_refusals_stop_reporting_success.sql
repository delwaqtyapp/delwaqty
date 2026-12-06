-- 925: a money action that did not happen must not answer ok:true
--
-- The shape this removes: a function answers {"ok": true, "insurance_disabled": true}
-- and does nothing. Every caller we have throws only on ok != true - the app's
-- _ok() (lib/features/insurance/data/insurance_api.dart:39-42) and every SQL
-- reader that looks at the flag - so the answer renders as success. On a refund
-- that is the worst failure a payment product can have: the admin sees success,
-- the merchant sees nothing, and nothing raises anywhere.
--
-- This was measured before it was written. A sweep of every function under
-- supabase/migrations that returns ok:true beside a did-nothing flag found 18
-- return paths across 14 functions. This file changes the seven that are money
-- actions a person asked for, and nothing else:
--
--   admin_settle_customer_refund_from_merchant_insurance  merchant refund
--   merchant_accept_order_shortfall                       merchant accepts a shortfall
--   admin_settle_customer_refusal                         admin settles a refusal
--   admin_settle_from_insurance                           admin settles from cover
--   driver_accept_batch                                   captain accepts a batch
--   driver_reserve_for_order                              captain reserves for an order
--   merchant_accept_underinsured_captain                  merchant accepts an under-insured captain
--
-- Deliberately NOT changed, with the reason, so the next sweep does not reopen them:
--
--   order_insurance_cover 'applies', false - a read. "No cover applies" is the answer
--     to the question, not a refusal.
--   set_platform_feature 'unchanged', true - an idempotent set: the switch is already
--     what the caller asked for.
--   driver_release_insurance_for_order 'released', false with code NOTHING_HELD - there
--     was nothing to release and it already carries a code.
--   _749_post_remittance_commissions 'skipped', true - internal. Its callers PERFORM it
--     or read merchant_commission with COALESCE(...,0), and the skipped path needs a
--     null or non-positive goods total that no caller passes. Nobody sees it.
--   already / duplicate / idempotent / idempotent_replay / replayed / already_voided /
--     already_lifetime - the end state the caller asked for holds, so success is honest.
--
-- The codes: CAPTAIN_INSURANCE_OFF where the captain switch is the reason - the same
-- code 921 already uses for the shortfall hold - and MERCHANT_INSURANCE_OFF where the
-- merchant switch is. Both are ok:false, so _ok() throws and the screen shows an error
-- instead of a success that did not happen.
--
-- Order: applies after 749, 853 and 921. Two of the bodies it replaces are 921's (the
-- merchant refund and the merchant shortfall), so it refuses if 921 is not applied
-- rather than installing a body that reads a function nobody created.
--
-- Each body below is the installed version with exactly one line changed. The guard
-- refuses to replace a body that is not the version this file was written against, so
-- a later patch to any of the seven fails loudly here instead of being silently
-- reverted. Reverse: supabase/rollback/925_money_refusals_stop_reporting_success_rollback.sql

-- ── precondition: the switch readers these bodies call must exist ──────────
DO $do$
BEGIN
  IF to_regprocedure('public._merchant_insurance_enabled()') IS NULL THEN
    RAISE EXCEPTION '925 requires 921: public._merchant_insurance_enabled() does not exist. Two of the bodies below are 921''s, so applying this file first would install a refund and a shortfall body that read a function nobody created.';
  END IF;
  IF to_regprocedure('public._insurance_enabled()') IS NULL THEN
    RAISE EXCEPTION '925 requires 749: public._insurance_enabled() does not exist.';
  END IF;
END $do$;

-- ── guard: replace only the bodies this file was written against ───────────
DO $do$
DECLARE
  v_sig text; v_frag text; v_def text;
BEGIN
  FOR v_sig, v_frag IN
    SELECT * FROM (VALUES
    ('admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)', 'IF NOT public._merchant_insurance_enabled() THEN RETURN jsonb_build_object(''ok'', true, ''insurance_disabled'', true); END IF;'),
    ('merchant_accept_order_shortfall(uuid)', 'IF NOT public._merchant_insurance_enabled() THEN RETURN jsonb_build_object(''ok'', true, ''insurance_disabled'', true); END IF;'),
    ('admin_settle_customer_refusal(uuid,numeric,text)', 'IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object(''ok'', true, ''insurance_disabled'', true); END IF;'),
    ('admin_settle_from_insurance(uuid,text)', 'IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object(''ok'', true, ''insurance_disabled'', true); END IF;'),
    ('driver_accept_batch(uuid)', 'IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object(''ok'', true, ''insurance_disabled'', true); END IF;'),
    ('driver_reserve_for_order(uuid)', 'RETURN jsonb_build_object(''ok'', true, ''insurance_disabled'', true);'),
    ('merchant_accept_underinsured_captain(uuid,uuid)', 'IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object(''ok'', true, ''insurance_disabled'', true); END IF;')
    ) AS t(sig, frag)
  LOOP
    IF to_regprocedure('public.' || v_sig) IS NULL THEN
      RAISE EXCEPTION '925: public.% is missing. This file replaces it; it will not create a body another migration owns.', v_sig;
    END IF;
    v_def := pg_get_functiondef(('public.' || v_sig)::regprocedure);
    IF position(v_frag IN v_def) = 0 THEN
      RAISE EXCEPTION '925: public.% is not the version this file was written against (no [%]). Either a later migration changed it - in which case this file must be rebuilt on that body rather than revert it - or it is a different function. Nothing has been changed by this attempt.', v_sig, v_frag;
    END IF;
  END LOOP;
END $do$;

-- ── admin_settle_customer_refund_from_merchant_insurance ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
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
  IF NOT public._merchant_insurance_enabled() THEN RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_INSURANCE_OFF'); END IF;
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
$function$;

-- ── merchant_accept_order_shortfall ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.merchant_accept_order_shortfall(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_m uuid; v_m_user uuid; v_goods numeric; v_held numeric; v_cov numeric; v_short numeric;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, owner_user_id INTO v_m, v_m_user FROM public.merchants WHERE owner_user_id = auth.uid() ORDER BY created_at LIMIT 1;
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  -- Off: nothing to accept, same shape as the 749 batch acceptance when off.
  IF NOT public._merchant_insurance_enabled() THEN RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_INSURANCE_OFF'); END IF;
  -- The hold this acceptance creates is taken from the CAPTAIN's cover, so the
  -- captain's switch decides it, not the merchant's. With merchant on and captain
  -- off, accepting here would reserve money the owner switched off and reduce
  -- what the captain can withdraw. Refuse, and say which switch stopped it.
  IF NOT public._insurance_enabled() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_INSURANCE_OFF');
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.merchant_id IS DISTINCT FROM v_m THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF o.driver_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_CAPTAIN'); END IF;
  IF o.batch_id IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'USE_BATCH_ACCEPTANCE'); END IF;
  IF lower(COALESCE(o.payment_method, '')) <> 'cash' THEN RETURN jsonb_build_object('ok', true, 'non_cash', true); END IF;
  IF o.status IN ('delivered', 'cancelled', 'refunded') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF EXISTS (SELECT 1 FROM public.order_insurance_acceptances WHERE order_id = p_order_id) THEN
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  v_goods := public._order_goods_value(p_order_id);
  SELECT amount INTO v_held FROM public.driver_insurance_reservations
   WHERE order_id = p_order_id AND driver_id = o.driver_id AND status = 'held';
  IF v_held IS NOT NULL THEN v_cov := v_held;
  ELSE v_cov := public._driver_insurance_reserve_capped(o.driver_id, p_order_id, v_goods); END IF;
  v_short := GREATEST(v_goods - COALESCE(v_cov, 0), 0);
  IF v_short <= 0 THEN RETURN jsonb_build_object('ok', true, 'fully_covered', true, 'covered', v_cov); END IF;
  INSERT INTO public.order_insurance_acceptances (order_id, merchant_id, driver_id, goods_value, covered, shortfall, accepted_by)
  VALUES (p_order_id, v_m, o.driver_id, v_goods, COALESCE(v_cov, 0), v_short, auth.uid());
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT d.user_id, 'التأمين مش مغطي الطلب كله',
         'تأمينك بيغطي ' || COALESCE(v_cov, 0)::text || ' من ' || v_goods::text || ' جنيه، والتاجر وافق على الفرق ' || v_short::text || ' جنيه.',
         'insurance_warning', jsonb_build_object('order_id', p_order_id, 'shortfall', v_short), 'high', true
    FROM public.drivers d WHERE d.id = o.driver_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_m_user, 'وافقت على كابتن تأمينه مش مغطي الطلب',
          'النقص ' || v_short::text || ' جنيه عليك لو الكابتن ورّد أقل.',
          'insurance_warning', jsonb_build_object('order_id', p_order_id, 'shortfall', v_short), 'high', true);
  RETURN jsonb_build_object('ok', true, 'goods', v_goods, 'covered', COALESCE(v_cov, 0), 'shortfall', v_short);
END;
$function$;

-- ── admin_settle_customer_refusal ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_settle_customer_refusal(p_order_id uuid, p_amount numeric, p_reason text)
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
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_INSURANCE_OFF'); END IF;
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
$function$;

-- ── admin_settle_from_insurance ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_settle_from_insurance(p_obligation_id uuid, p_reason text)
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
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_INSURANCE_OFF'); END IF;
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
$function$;

-- ── driver_accept_batch ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.driver_accept_batch(p_batch_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE b public.delivery_batches%ROWTYPE; v_d uuid; o RECORD; v_total numeric := 0; v_avail numeric;
  v_code text; v_tries integer;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO b FROM public.delivery_batches WHERE id = p_batch_id FOR UPDATE;
  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF b.status <> 'assigned' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_INSURANCE_OFF'); END IF;
  SELECT COALESCE(sum(subtotal), 0) INTO v_total FROM public.orders
   WHERE batch_id = p_batch_id AND lower(COALESCE(payment_method, '')) = 'cash';
  SELECT o_available INTO v_avail FROM public._driver_insurance_available(v_d);
  IF COALESCE(v_avail, 0) < v_total AND NOT b.insurance_warning_accepted THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_INSUFFICIENT',
      'needed', v_total, 'shortfall', v_total - COALESCE(v_avail, 0));
  END IF;
  FOR o IN SELECT id FROM public.orders WHERE batch_id = p_batch_id
            AND lower(COALESCE(payment_method, '')) = 'cash' ORDER BY created_at LOOP
    IF b.insurance_warning_accepted THEN
      PERFORM public._driver_insurance_reserve_capped(v_d, o.id, public._order_goods_value(o.id));
    ELSE
      IF NOT public._driver_insurance_reserve(v_d, o.id, public._order_goods_value(o.id)) THEN
        RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_INSUFFICIENT', 'order_id', o.id);
      END IF;
    END IF;
    -- 6-digit delivery code per order (§4t); batch orders may not carry
    -- driver_id yet, so the code is generated here, not via
    -- driver_reserve_for_order (which requires the assigned driver).
    IF NOT EXISTS (SELECT 1 FROM public.orders WHERE id = o.id AND delivery_code IS NOT NULL) THEN
      v_tries := 0;
      LOOP
        v_code := lpad((floor(random() * 900000) + 100000)::int::text, 6, '0');
        UPDATE public.orders SET delivery_code = v_code WHERE id = o.id AND delivery_code IS NULL
          AND NOT EXISTS (SELECT 1 FROM public.orders x WHERE x.delivery_code = v_code);
        EXIT WHEN FOUND;
        v_tries := v_tries + 1;
        IF v_tries > 20 THEN RETURN jsonb_build_object('ok', false, 'code', 'CODE_GEN_FAILED'); END IF;
      END LOOP;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'batch_id', p_batch_id, 'goods_total', v_total);
END;
$function$;

-- ── driver_reserve_for_order ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.driver_reserve_for_order(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_d uuid; v_goods numeric; v_ok boolean; v_code text; v_tries integer := 0;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF NOT public._insurance_enabled() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_INSURANCE_OFF');
  END IF;
  IF lower(COALESCE(o.payment_method, '')) <> 'cash' THEN
    RETURN jsonb_build_object('ok', true, 'non_cash', true);
  END IF;
  v_goods := public._order_goods_value(p_order_id);
  v_ok := public._driver_insurance_reserve(v_d, p_order_id, v_goods);
  IF NOT v_ok THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSURANCE_INSUFFICIENT',
      'needed', v_goods,
      'shortfall', v_goods - COALESCE((SELECT o_available FROM public._driver_insurance_available(v_d)), 0));
  END IF;
  -- 6-digit delivery code, random, unique, one-time use, never repeats (§4t).
  IF o.delivery_code IS NULL THEN
    LOOP
      v_code := lpad((floor(random() * 900000) + 100000)::int::text, 6, '0');
      UPDATE public.orders SET delivery_code = v_code WHERE id = p_order_id AND delivery_code IS NULL;
      EXIT WHEN FOUND;
      v_tries := v_tries + 1;
      IF v_tries > 20 THEN RETURN jsonb_build_object('ok', false, 'code', 'CODE_GEN_FAILED'); END IF;
    END LOOP;
  END IF;
  RETURN jsonb_build_object('ok', true, 'reserved', v_goods);
END;
$function$;

-- ── merchant_accept_underinsured_captain ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.merchant_accept_underinsured_captain(p_batch_id uuid, p_driver_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE b public.delivery_batches%ROWTYPE; v_m uuid; v_m_user uuid; v_goods numeric; v_avail numeric;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, owner_user_id INTO v_m, v_m_user FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  -- 749 (round 26, LESSON-040): recording a warning-acceptance for a
  -- closed feature is incoherent — its flags are inert while OFF
  -- (driver_accept_batch short-circuits).
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_INSURANCE_OFF'); END IF;
  SELECT * INTO b FROM public.delivery_batches WHERE id = p_batch_id FOR UPDATE;
  IF NOT FOUND OR b.merchant_id <> v_m THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- F3 FIX (trio security review, #611): batch-status check — only a batch
  -- still awaiting assignment (status 'assigned') can be (re)assigned to a
  -- captain. Without it this RPC could overwrite driver_id on a batch
  -- already delivering / completed / cancelled. Same guard as
  -- driver_accept_batch.
  IF b.status <> 'assigned' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_driver_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT COALESCE(sum(subtotal), 0) INTO v_goods FROM public.orders WHERE batch_id = p_batch_id;
  SELECT o_available INTO v_avail FROM public._driver_insurance_available(p_driver_id);
  UPDATE public.delivery_batches SET driver_id = p_driver_id,
    insurance_warning_accepted = true, insurance_shortfall = GREATEST(v_goods - COALESCE(v_avail, 0), 0)
   WHERE id = p_batch_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT d.user_id, 'التأمين مش مغطي المبلغ',
         'المبلغ أعلى من فلوس التأمين اللي في محفظتك بـ ' || GREATEST(v_goods - COALESCE(v_avail, 0), 0)::text || ' جنيه — وافقت تتحمل المخاطرة.',
         'insurance_warning', jsonb_build_object('batch_id', p_batch_id, 'shortfall', GREATEST(v_goods - COALESCE(v_avail, 0), 0)), 'high', true
    FROM public.drivers d WHERE d.id = p_driver_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_m_user, 'وافقت على كابتن تأمينه مش مغطي المبلغ',
          'وافقت على الكابتن ده وتأمينه مش مغطي المبلغ — النقص ' || GREATEST(v_goods - COALESCE(v_avail, 0), 0)::text || ' جنيه عليك لو الكابتن ورد أقل.',
          'insurance_warning', jsonb_build_object('batch_id', p_batch_id, 'shortfall', GREATEST(v_goods - COALESCE(v_avail, 0), 0)), 'high', true);
  RETURN jsonb_build_object('ok', true, 'goods_total', v_goods, 'available', COALESCE(v_avail, 0),
    'shortfall', GREATEST(v_goods - COALESCE(v_avail, 0), 0));
END;
$function$;

-- ── postcheck: every changed body refuses with its code, and nothing else ───
DO $do$
DECLARE
  v_sig text; v_frag text; v_def text;
BEGIN
  FOR v_sig, v_frag IN
    SELECT * FROM (VALUES
    ('admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)', 'RETURN jsonb_build_object(''ok'', false, ''code'', ''MERCHANT_INSURANCE_OFF'');'),
    ('merchant_accept_order_shortfall(uuid)', 'RETURN jsonb_build_object(''ok'', false, ''code'', ''MERCHANT_INSURANCE_OFF'');'),
    ('admin_settle_customer_refusal(uuid,numeric,text)', 'RETURN jsonb_build_object(''ok'', false, ''code'', ''CAPTAIN_INSURANCE_OFF'');'),
    ('admin_settle_from_insurance(uuid,text)', 'RETURN jsonb_build_object(''ok'', false, ''code'', ''CAPTAIN_INSURANCE_OFF'');'),
    ('driver_accept_batch(uuid)', 'RETURN jsonb_build_object(''ok'', false, ''code'', ''CAPTAIN_INSURANCE_OFF'');'),
    ('driver_reserve_for_order(uuid)', 'RETURN jsonb_build_object(''ok'', false, ''code'', ''CAPTAIN_INSURANCE_OFF'');'),
    ('merchant_accept_underinsured_captain(uuid,uuid)', 'RETURN jsonb_build_object(''ok'', false, ''code'', ''CAPTAIN_INSURANCE_OFF'');')
    ) AS t(sig, frag)
  LOOP
    v_def := pg_get_functiondef(('public.' || v_sig)::regprocedure);
    IF position(v_frag IN v_def) = 0 THEN
      RAISE EXCEPTION '925 postcheck: public.% does not refuse with [%]', v_sig, v_frag;
    END IF;
    IF position('insurance_disabled' IN v_def) > 0 THEN
      RAISE EXCEPTION '925 postcheck: public.% still answers insurance_disabled', v_sig;
    END IF;
  END LOOP;
  IF position('''applies'', false' IN pg_get_functiondef('public.order_insurance_cover(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '925 postcheck: order_insurance_cover must still answer applies=false; it is a read, not a refusal';
  END IF;
  IF position('''unchanged'', true' IN pg_get_functiondef('public.set_platform_feature(text,boolean,text,boolean)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '925 postcheck: set_platform_feature must still answer unchanged=true; an idempotent set is not a refusal';
  END IF;
END $do$;
