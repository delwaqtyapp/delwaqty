-- 778 — a cash order can be refunded, and the money comes from the merchant.
--
-- Today request_refund refuses a cash order: payment_status is 'pending' until
-- the captain's cash is remitted, so the main payment method in the country has
-- no refund route at all. Owner model (voice 13:39 EET 2026-12-05, corrected
-- 13:51):
--
--   * refundable once the captain's cash for that order is SETTLED
--     (driver_obligations.status = 'settled'). Before that the platform has
--     collected nothing, so there is nothing to give back.
--   * the refund lands in the customer's PLATFORM CREDIT account (the 395
--     tables, the balance create_order spends at checkout) — never thin air.
--   * the money is taken from the merchant's goods-cash balance
--     (merchant_cash_balances), because the merchant is holding that cash.
--     The balance may go below zero down to a platform_settings limit; the
--     remainder is recorded as OWED instead of blocking the refund.
--   * commission is REVERSED: the exact amounts actually charged for that
--     order are read from the ledger rows and negated. Nothing is recomputed
--     from a rate — the captain's 7% base is still undecided by the owner and
--     will change, and a reversal that recomputes would then disagree with
--     what was taken.
--   * the captain's delivery fee is NOT touched: he did the trip.
--   * the refund cap is goods only (subtotal less discount). The delivery fee
--     is never refunded; a captain who never delivered is the no-show path,
--     not this one.
--   * customer requests, merchant or admin approves, money moves only on
--     approval; 12 hours with no answer escalates to admin; the customer is
--     told at every step.
--   * a partial refund does NOT reverse commission: reversing the whole
--     charge would over-reverse, and a proportional share would be a
--     recomputation. The exact charge is reversed once, when the approved
--     refunds on the order reach the full goods amount.
--   * the statement shows the refund as its own negative line and a reversed
--     commission as reversed.
--
-- Applies after 777: 778 owns the final merchant_statement, the five-argument
-- signature 777 introduced plus the refund line, the reversed commission and the
-- goods-cash side below. No top-level BEGIN/COMMIT.

-- ─── 1. settings and the negative-balance floor ───────────────────────────
ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS merchant_cash_negative_limit numeric NOT NULL DEFAULT 500,
  ADD COLUMN IF NOT EXISTS merchant_cash_warn_threshold numeric NOT NULL DEFAULT -200,
  ADD COLUMN IF NOT EXISTS refund_escalation_hours integer NOT NULL DEFAULT 12;

-- The goods-cash balance was CHECK (balance >= 0). A refund can push it below
-- zero; the floor is now enforced in the function that debits it, because a
-- CHECK cannot read platform_settings.
DO $ck$
DECLARE c RECORD;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.merchant_cash_balances'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%balance >= %' LOOP
    EXECUTE format('ALTER TABLE public.merchant_cash_balances DROP CONSTRAINT %I', c.conname);
  END LOOP;
END
$ck$;

-- What the merchant still owes the platform after a refund went below the
-- floor. A later credit pays this down before it becomes spendable balance,
-- so owed money cannot be spent twice.
ALTER TABLE public.merchant_cash_balances
  ADD COLUMN IF NOT EXISTS owed numeric(12,2) NOT NULL DEFAULT 0 CHECK (owed >= 0);

-- A refund row is keyed per REQUEST, not per order: an order can take more
-- than one partial refund, so the (order_id, kind) uniqueness that protects
-- every other kind must not apply to these two.
DROP INDEX IF EXISTS public.merchant_cash_ledger_order_kind_uidx;
CREATE UNIQUE INDEX IF NOT EXISTS merchant_cash_ledger_order_kind_uidx
  ON public.merchant_cash_ledger (order_id, kind)
  WHERE order_id IS NOT NULL AND kind NOT IN ('refund','refund_owed');

ALTER TABLE public.merchant_cash_ledger DROP CONSTRAINT IF EXISTS merchant_cash_ledger_kind_check;
ALTER TABLE public.merchant_cash_ledger ADD CONSTRAINT merchant_cash_ledger_kind_check
  CHECK (kind IN ('stop_remittance_shortfall', 'guarantee_payout', 'customer_refusal',
                  'merchant_borne_excess', 'adjust', 'payout', 'platform_coupon',
                  'refund', 'refund_owed'));

-- ─── 2. platform credit can carry a refund ────────────────────────────────
ALTER TABLE public.platform_credit_ledger DROP CONSTRAINT IF EXISTS platform_credit_ledger_kind_check;
ALTER TABLE public.platform_credit_ledger ADD CONSTRAINT platform_credit_ledger_kind_check
  CHECK (kind IN ('grant', 'spend', 'restore', 'refund'));

-- One grant/spend/restore per order stays; a refund is keyed per REQUEST
-- instead, so a second partial refund on the same order is a second real
-- credit rather than a silent skip.
DROP INDEX IF EXISTS public.platform_credit_ledger_order_kind_uniq;
CREATE UNIQUE INDEX IF NOT EXISTS platform_credit_ledger_order_kind_uniq
  ON public.platform_credit_ledger (order_id, kind)
  WHERE order_id IS NOT NULL AND kind <> 'refund';

-- ─── 3. the request learns about the cash path ────────────────────────────
ALTER TABLE public.refund_requests
  ADD COLUMN IF NOT EXISTS goods_cap numeric(12,2),
  ADD COLUMN IF NOT EXISTS funded_by text CHECK (funded_by IS NULL OR funded_by IN ('merchant_cash','platform')),
  ADD COLUMN IF NOT EXISTS decided_by_role text CHECK (decided_by_role IS NULL OR decided_by_role IN ('merchant','admin')),
  ADD COLUMN IF NOT EXISTS escalated_at timestamptz,
  ADD COLUMN IF NOT EXISTS credited_at timestamptz,
  ADD COLUMN IF NOT EXISTS credit_ledger_id uuid,
  ADD COLUMN IF NOT EXISTS commission_reversed boolean NOT NULL DEFAULT false;

DO $st$
DECLARE c RECORD;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.refund_requests'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%pending%approved%rejected%' LOOP
    EXECUTE format('ALTER TABLE public.refund_requests DROP CONSTRAINT %I', c.conname);
  END LOOP;
END
$st$;
ALTER TABLE public.refund_requests ADD CONSTRAINT refund_requests_status_check
  CHECK (status IN ('pending','approved','rejected','escalated'));

-- ─── 4. is this cash order refundable yet? ────────────────────────────────
CREATE OR REPLACE FUNCTION public._order_cash_settled(p_order uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.driver_obligations ob
                  WHERE ob.order_id = p_order AND ob.status = 'settled');
$function$;
REVOKE ALL ON FUNCTION public._order_cash_settled(uuid) FROM PUBLIC, anon, authenticated;

-- Goods the customer actually paid for: subtotal less the coupon/discount.
-- Never the delivery fee.
CREATE OR REPLACE FUNCTION public._order_goods_paid(p_order uuid)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
  SELECT round(GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0), 0), 2)
    FROM public.orders o WHERE o.id = p_order;
$function$;
REVOKE ALL ON FUNCTION public._order_goods_paid(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 5. credit the customer's platform credit, once per request ───────────
CREATE OR REPLACE FUNCTION public._refund_credit_customer(p_user uuid, p_order uuid, p_amount numeric, p_request uuid)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_bal numeric; v_id uuid;
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN NULL; END IF;
  INSERT INTO public.platform_credit_accounts (user_id, balance) VALUES (p_user, 0)
  ON CONFLICT (user_id) DO NOTHING;
  SELECT balance INTO v_bal FROM public.platform_credit_accounts WHERE user_id = p_user FOR UPDATE;
  v_bal := COALESCE(v_bal, 0) + p_amount;
  UPDATE public.platform_credit_accounts SET balance = v_bal, updated_at = now() WHERE user_id = p_user;
  INSERT INTO public.platform_credit_ledger (user_id, order_id, kind, amount, balance_after, note)
  VALUES (p_user, p_order, 'refund', p_amount, v_bal, 'refund request ' || p_request::text)
  RETURNING id INTO v_id;
  PERFORM public.write_audit('PLATFORM_CREDIT_REFUND', 'refund_requests', p_request::text,
    jsonb_build_object('amount', p_amount, 'order_id', p_order, 'user_id', p_user, 'balance_after', v_bal));
  RETURN v_id;
END;
$function$;
REVOKE ALL ON FUNCTION public._refund_credit_customer(uuid, uuid, numeric, uuid) FROM PUBLIC, anon, authenticated;

-- ─── 5b. a merchant that no longer exists ─────────────────────────────────
-- The customer is still paid. The shortfall is then a platform loss, not a
-- debt owed to an id with no owner: it is recorded here, with its own kind,
-- and shown in a report so nobody chases a ghost and nobody quietly eats it.
CREATE TABLE IF NOT EXISTS public.platform_refund_losses (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id uuid,
  merchant_id uuid,
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS platform_refund_losses_created_idx
  ON public.platform_refund_losses (created_at DESC);
REVOKE ALL ON TABLE public.platform_refund_losses FROM PUBLIC, anon, authenticated;
ALTER TABLE public.platform_refund_losses ENABLE ROW LEVEL SECURITY;

-- ─── 6. take it out of the merchant's goods cash ──────────────────────────
-- Debits what the balance can carry down to the floor and records the rest as
-- owed. Never blocks a refund the owner approved.
CREATE OR REPLACE FUNCTION public._refund_debit_merchant(p_merchant uuid, p_order uuid, p_amount numeric, p_actor uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_bal numeric; v_owed numeric; v_floor numeric; v_limit numeric;
        v_take numeric; v_rest numeric; v_after numeric; v_warn numeric; v_before numeric;
        v_id bigint; v_user uuid;
BEGIN
  IF p_merchant IS NULL OR p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_merchant) THEN
    INSERT INTO public.platform_refund_losses (order_id, merchant_id, amount, note)
    VALUES (p_order, p_merchant, p_amount, public._749_clean_text(p_reason));
    PERFORM public.write_audit('PLATFORM_REFUND_LOSS', 'orders', p_order::text,
      jsonb_build_object('amount', p_amount, 'merchant_id', p_merchant, 'reason', p_reason));
    RETURN jsonb_build_object('ok', true, 'debited', 0, 'owed', 0,
                              'platform_loss', p_amount, 'balance', NULL);
  END IF;
  SELECT COALESCE(merchant_cash_negative_limit, 500) INTO v_limit FROM public.platform_settings LIMIT 1;
  SELECT COALESCE(merchant_cash_warn_threshold, -200) INTO v_warn FROM public.platform_settings LIMIT 1;
  v_floor := -COALESCE(v_limit, 500);

  INSERT INTO public.merchant_cash_balances (merchant_id) VALUES (p_merchant)
  ON CONFLICT (merchant_id) DO NOTHING;
  SELECT balance, owed INTO v_bal, v_owed FROM public.merchant_cash_balances
   WHERE merchant_id = p_merchant FOR UPDATE;
  v_before := COALESCE(v_bal, 0);
  v_take := LEAST(p_amount, GREATEST(v_before - v_floor, 0));
  v_rest := round(p_amount - v_take, 2);
  v_after := round(v_before - v_take, 2);

  IF v_take > 0 THEN
    INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (p_merchant, 'refund', p_order, -v_take, v_after, public._749_clean_text(p_reason), p_actor)
    RETURNING id INTO v_id;
  END IF;
  IF v_rest > 0 THEN
    INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (p_merchant, 'refund_owed', p_order, -v_rest, v_after,
            public._749_clean_text(COALESCE(p_reason, '') || ' — below the floor, owed by the merchant'), p_actor);
    v_owed := COALESCE(v_owed, 0) + v_rest;
  END IF;
  UPDATE public.merchant_cash_balances
     SET balance = v_after, owed = COALESCE(v_owed, 0), updated_at = now()
   WHERE merchant_id = p_merchant;

  -- Admin warning as the merchant crosses the warning line, so it is noticed
  -- before it becomes a receivable.
  IF v_after < v_warn AND v_before >= v_warn THEN
    SELECT owner_user_id INTO v_user FROM public.merchants WHERE id = p_merchant;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT u.id, 'رصيد كاش تاجر تحت الحد',
           'رصيد كاش التاجر وصل ' || v_after::text || ' جنيه (الحد ' || v_warn::text || ').',
           'merchant_cash_negative',
           jsonb_build_object('merchant_id', p_merchant, 'balance', v_after, 'owed', COALESCE(v_owed,0)),
           'high', true
      FROM public.users u WHERE u.role = 'owner';
  END IF;

  RETURN jsonb_build_object('ok', true, 'debited', v_take, 'owed', v_rest,
                            'balance', v_after, 'owed_total', COALESCE(v_owed, 0),
                            'merchant_user', v_user);
END;
$function$;
REVOKE ALL ON FUNCTION public._refund_debit_merchant(uuid, uuid, numeric, uuid, text) FROM PUBLIC, anon, authenticated;

-- A credit now pays outstanding refund debt down before it becomes spendable.
CREATE OR REPLACE FUNCTION public._merchant_cash_credit(p_merchant uuid, p_amount numeric, p_order uuid, p_kind text, p_reason text, p_actor uuid)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_new numeric; v_id bigint; v_owed numeric; v_pay numeric; v_reason text;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  INSERT INTO public.merchant_cash_balances (merchant_id) VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  SELECT balance, COALESCE(owed, 0) INTO v_new, v_owed FROM public.merchant_cash_balances
   WHERE merchant_id = p_merchant FOR UPDATE;
  v_new := COALESCE(v_new, 0);
  v_pay := LEAST(v_owed, GREATEST(p_amount, 0));
  v_reason := public._749_clean_text(p_reason);
  IF v_pay > 0 THEN
    v_owed := v_owed - v_pay;
    v_reason := COALESCE(v_reason, '') || ' — paid down ' || v_pay::text || ' of owed refund debt';
  END IF;
  v_new := v_new + p_amount - v_pay;
  INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (p_merchant, p_kind, p_order, p_amount, v_new, v_reason, p_actor)
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN NULL; END IF;
  UPDATE public.merchant_cash_balances SET balance = v_new, owed = v_owed, updated_at = now()
   WHERE merchant_id = p_merchant;
  RETURN v_new;
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_cash_credit(uuid, numeric, uuid, text, text, uuid) FROM PUBLIC, anon, authenticated;

-- ─── 7. reverse exactly what was charged ──────────────────────────────────
-- Reads the ledger rows for that order. No rate, no recomputation. An order
-- whose commission was never charged produces nothing at all.
CREATE OR REPLACE FUNCTION public._refund_reverse_commission(p_order uuid, p_actor uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE r RECORD; v_m numeric := 0; v_d numeric := 0;
BEGIN
  FOR r IN SELECT merchant_id, amount FROM public.merchant_commission_ledger
            WHERE order_id = p_order AND kind = 'commission' LOOP
    IF public._mwallet_post(r.merchant_id, 'commission_reversal', -r.amount, p_order,
                            'refund reversal', p_actor) IS NOT NULL THEN
      v_m := v_m + (-r.amount);
    END IF;
  END LOOP;
  FOR r IN SELECT driver_id, amount FROM public.driver_commission_ledger
            WHERE order_id = p_order AND kind = 'commission' LOOP
    IF public._dwallet_post(r.driver_id, 'commission_reversal', -r.amount, p_order,
                            'refund reversal', p_actor) IS NOT NULL THEN
      v_d := v_d + (-r.amount);
    END IF;
  END LOOP;
  UPDATE public.platform_commissions SET status = 'reversed'
   WHERE reference_type = 'order' AND reference_id = p_order AND status <> 'reversed';
  RETURN jsonb_build_object('merchant_reversed', v_m, 'driver_reversed', v_d);
END;
$function$;
REVOKE ALL ON FUNCTION public._refund_reverse_commission(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- ─── 8. request_refund, now open to a settled cash order ──────────────────
CREATE OR REPLACE FUNCTION public.request_refund(
  p_order_id uuid, p_reason_code text, p_details text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_amount numeric;
  v_cap numeric;
  v_approved numeric;
  v_cash boolean;
  v_id uuid;
  v_merchant_user uuid;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_reason_code IS NULL OR p_reason_code NOT IN
     ('missing_item','wrong_item','quality','late','damaged','other') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REASON');
  END IF;
  IF p_details IS NOT NULL AND char_length(p_details) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DETAILS_TOO_LONG');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.user_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_order.status <> 'delivered' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DELIVERED', 'status', v_order.status);
  END IF;

  v_cash := (v_order.payment_method = 'cash');
  IF v_cash THEN
    -- Cash is refundable only once the captain's cash for this order is
    -- settled: before that the platform holds nothing to give back.
    IF NOT public._order_cash_settled(p_order_id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'CASH_NOT_SETTLED');
    END IF;
  ELSIF v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE', 'payment_status', v_order.payment_status);
  END IF;

  IF v_order.created_at < now() - interval '14 days' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WINDOW_EXPIRED');
  END IF;
  IF (SELECT count(*) FROM public.refund_requests WHERE order_id = p_order_id) >= 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_REQUESTS');
  END IF;
  IF EXISTS (SELECT 1 FROM public.refund_requests
              WHERE order_id = p_order_id AND status IN ('pending','approved','escalated')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REQUESTED');
  END IF;

  -- The cap is goods only, less whatever was already approved on this order.
  v_cap := public._order_goods_paid(p_order_id);
  SELECT COALESCE(sum(approved_amount), 0) INTO v_approved
    FROM public.refund_requests WHERE order_id = p_order_id AND status = 'approved';
  v_cap := GREATEST(round(v_cap - v_approved, 2), 0);
  IF v_cap <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTHING_LEFT_TO_REFUND');
  END IF;
  v_amount := round(COALESCE(p_amount, v_cap), 2);
  IF v_amount IS NULL OR v_amount <= 0 OR v_amount > v_cap THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_cap);
  END IF;

  INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, details, goods_cap, funded_by)
  VALUES (p_order_id, v_uid, v_amount, p_reason_code, nullif(btrim(p_details), ''), v_cap,
          CASE WHEN v_cash THEN 'merchant_cash' ELSE 'platform' END)
  RETURNING id INTO v_id;

  PERFORM public.write_audit('REFUND_REQUESTED', 'refund_requests', v_id::text,
    jsonb_build_object('order_id', p_order_id, 'amount', v_amount, 'reason_code', p_reason_code,
                       'cash', v_cash, 'cap', v_cap));

  -- The merchant is asked first when they can approve it.
  SELECT m.owner_user_id INTO v_merchant_user FROM public.merchants m WHERE m.id = v_order.merchant_id;
  IF v_cash AND v_merchant_user IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_merchant_user, 'طلب استرداد جديد',
            'العميل طلب استرداد ' || v_amount::text || ' جنيه على أوردر كاش. محتاج ردك.',
            'refund_request',
            jsonb_build_object('refund_request_id', v_id, 'order_id', p_order_id, 'amount', v_amount),
            'high', true);
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_uid, 'تم استلام طلب الاسترداد',
          'طلبك وصل، ومحتاج موافقة. هنبلغك أول ما يتقرر.',
          'order', jsonb_build_object('refund_request_id', v_id, 'order_id', p_order_id, 'status', 'pending'), true);

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'request_id', v_id, 'amount', v_amount, 'cap', v_cap);
END $$;
REVOKE ALL ON FUNCTION public.request_refund(uuid, text, text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_refund(uuid, text, text, numeric) TO authenticated;

-- ─── 9. the one settlement path both approvers use ────────────────────────
CREATE OR REPLACE FUNCTION public._refund_settle(p_request_id uuid, p_amount numeric, p_actor uuid, p_role text, p_note text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE r public.refund_requests%ROWTYPE; v_order public.orders%ROWTYPE;
        v_cap numeric; v_approved numeric; v_credit uuid; v_debit jsonb; v_rev jsonb;
        v_cash boolean; v_full boolean; v_ledger uuid;
BEGIN
  SELECT * INTO r FROM public.refund_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF r.status NOT IN ('pending','escalated') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', r.status);
  END IF;
  IF r.credited_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_CREDITED');
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = r.order_id FOR UPDATE;
  v_cash := (v_order.payment_method = 'cash');
  v_cap := COALESCE(r.goods_cap, public._order_goods_paid(r.order_id));
  SELECT COALESCE(sum(approved_amount), 0) INTO v_approved
    FROM public.refund_requests WHERE order_id = r.order_id AND status = 'approved';
  v_cap := GREATEST(round(v_cap - v_approved, 2), 0);
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > v_cap THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_cap);
  END IF;

  IF v_cash THEN
    IF NOT public._order_cash_settled(r.order_id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'CASH_NOT_SETTLED');
    END IF;
    v_credit := public._refund_credit_customer(r.user_id, r.order_id, p_amount, r.id);
    IF v_credit IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'CREDIT_FAILED'); END IF;
    v_debit := public._refund_debit_merchant(v_order.merchant_id, r.order_id, p_amount, p_actor,
                                             'refund on order ' || r.order_id::text);
    IF COALESCE((v_debit ->> 'ok')::boolean, false) IS NOT TRUE THEN
      RAISE EXCEPTION 'REFUND_DEBIT_FAILED: %', v_debit;
    END IF;
    v_full := (round(v_approved + p_amount, 2) >= round(COALESCE(r.goods_cap, v_cap + v_approved), 2));
    IF v_full THEN
      v_rev := public._refund_reverse_commission(r.order_id, p_actor);
      UPDATE public.refund_requests SET commission_reversed = true WHERE id = r.id;
    END IF;
  ELSE
    -- Online-paid order: the platform holds the money, so the existing wallet
    -- credit stands, and nothing is taken from the merchant.
    IF public._wallet_credit(r.user_id, p_amount, 'Refund for order ' || r.order_id::text,
                             'refund_request', r.id) IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'CREDIT_FAILED');
    END IF;
    v_credit := NULL;
  END IF;

  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = p_amount, review_note = nullif(btrim(p_note), ''),
         reviewed_by = p_actor, reviewed_at = now(), decided_by_role = p_role,
         credited_at = now(), credit_ledger_id = v_credit
   WHERE id = r.id;
  IF v_cash AND round(v_approved + p_amount, 2) >= round(COALESCE(r.goods_cap, 0), 2) THEN
    UPDATE public.orders SET payment_status = 'refunded', updated_at = now() WHERE id = r.order_id;
  ELSIF NOT v_cash AND p_amount = v_order.total_amount THEN
    UPDATE public.orders SET payment_status = 'refunded', updated_at = now() WHERE id = r.order_id;
  END IF;

  PERFORM public.write_audit('REFUND_APPROVED', 'refund_requests', r.id::text,
    jsonb_build_object('order_id', r.order_id, 'amount', p_amount, 'requested', r.amount,
                       'cash', v_cash, 'by_role', p_role, 'debit', v_debit));

  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (r.user_id, 'تم قبول طلب الاسترداد',
          'تمت إضافة ' || p_amount::text || ' جنيه رصيد هدايا لحسابك، تقدر تستخدمه في أوردرك الجاي.',
          'order', jsonb_build_object('order_id', r.order_id, 'refund_request_id', r.id, 'status', 'approved'), true);
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'approved', 'amount', p_amount,
                            'debit', v_debit);
END;
$function$;
REVOKE ALL ON FUNCTION public._refund_settle(uuid, numeric, uuid, text, text) FROM PUBLIC, anon, authenticated;

-- ─── 10. merchant approval ────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.merchant_review_refund(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); r public.refund_requests%ROWTYPE; v_m uuid; v_amt numeric;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO r FROM public.refund_requests WHERE id = p_request_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT o.merchant_id INTO v_m FROM public.orders o WHERE o.id = r.order_id;
  IF NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = v_m AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF r.status NOT IN ('pending','escalated') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', r.status);
  END IF;
  IF NOT COALESCE(p_approve, false) THEN
    IF p_note IS NULL OR btrim(p_note) = '' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
    END IF;
    UPDATE public.refund_requests
       SET status = 'rejected', review_note = btrim(p_note), reviewed_by = v_uid,
           reviewed_at = now(), decided_by_role = 'merchant'
     WHERE id = p_request_id;
    PERFORM public.write_audit('REFUND_REJECTED', 'refund_requests', p_request_id::text,
      jsonb_build_object('order_id', r.order_id, 'note', btrim(p_note), 'by_role', 'merchant'));
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (r.user_id, 'تم رفض طلب الاسترداد', btrim(p_note), 'order',
            jsonb_build_object('order_id', r.order_id, 'refund_request_id', p_request_id, 'status', 'rejected'), true);
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'rejected');
  END IF;
  v_amt := round(COALESCE(p_amount, r.amount), 2);
  RETURN public._refund_settle(p_request_id, v_amt, v_uid, 'merchant', p_note);
END $$;
REVOKE ALL ON FUNCTION public.merchant_review_refund(uuid, boolean, text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_review_refund(uuid, boolean, text, numeric) TO authenticated;

-- ─── 11. admin approval, now routed through the same settlement ───────────
CREATE OR REPLACE FUNCTION public.admin_review_refund(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
  v_amount numeric;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'review_refund') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_approve IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST'); END IF;
  IF p_note IS NOT NULL AND char_length(p_note) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG');
  END IF;
  SELECT * INTO v_req FROM public.refund_requests WHERE id = p_request_id FOR UPDATE;
  IF v_req.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF v_req.user_id = v_uid THEN RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED'); END IF;
  IF v_req.status NOT IN ('pending','escalated') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', v_req.status);
  END IF;
  IF NOT p_approve THEN
    IF p_note IS NULL OR btrim(p_note) = '' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
    END IF;
    UPDATE public.refund_requests
       SET status = 'rejected', review_note = btrim(p_note), reviewed_by = v_uid,
           reviewed_at = now(), decided_by_role = 'admin'
     WHERE id = p_request_id;
    PERFORM public.write_audit('REFUND_REJECTED', 'refund_requests', p_request_id::text,
      jsonb_build_object('order_id', v_req.order_id, 'note', btrim(p_note), 'by_role', 'admin'));
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_req.user_id, 'تم رفض طلب الاسترداد', btrim(p_note), 'order',
            jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'rejected'), true);
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'rejected');
  END IF;
  v_amount := round(COALESCE(p_amount, v_req.amount), 2);
  RETURN public._refund_settle(p_request_id, v_amount, v_uid, 'admin', p_note);
END $$;
REVOKE ALL ON FUNCTION public.admin_review_refund(uuid, boolean, text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_refund(uuid, boolean, text, numeric) TO authenticated;

-- ─── 12. 12 hours of silence escalates to admin ───────────────────────────
CREATE OR REPLACE FUNCTION public._refund_escalation_sweep()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_hours integer; v_n integer := 0; r RECORD;
BEGIN
  SELECT COALESCE(refund_escalation_hours, 12) INTO v_hours FROM public.platform_settings LIMIT 1;
  FOR r IN SELECT * FROM public.refund_requests
            WHERE status = 'pending' AND escalated_at IS NULL
              AND created_at < now() - make_interval(hours => COALESCE(v_hours, 12))
            FOR UPDATE SKIP LOCKED LOOP
    UPDATE public.refund_requests SET status = 'escalated', escalated_at = now() WHERE id = r.id;
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT u.id, 'طلب استرداد محتاج قرار',
           'طلب استرداد ' || r.amount::text || ' جنيه على أوردر ' || r.order_id::text || ' عدّى ' || v_hours::text || ' ساعة من غير رد.',
           'refund_request',
           jsonb_build_object('refund_request_id', r.id, 'order_id', r.order_id, 'amount', r.amount),
           'high', true
      FROM public.users u WHERE u.role = 'owner';
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (r.user_id, 'طلب الاسترداد تحت المراجعة',
            'طلبك اتحوّل لفريق المنصة بعد ما التاجر مردّش. هنبلغك بالقرار.',
            'order', jsonb_build_object('order_id', r.order_id, 'refund_request_id', r.id, 'status', 'escalated'), true);
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END;
$function$;
REVOKE ALL ON FUNCTION public._refund_escalation_sweep() FROM PUBLIC, anon, authenticated;

DO $cron$
BEGIN
  IF to_regproc('cron.schedule') IS NOT NULL THEN
    PERFORM cron.schedule('refund-escalation-sweep', '*/10 * * * *', $cmd$SELECT public._refund_escalation_sweep()$cmd$);
  END IF;
END
$cron$;

-- ─── 13. postcheck ────────────────────────────────────────────────────────
DO $post$
BEGIN
  IF to_regprocedure('public.merchant_review_refund(uuid,boolean,text,numeric)') IS NULL THEN
    RAISE EXCEPTION '778 postcheck: merchant_review_refund is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.merchant_cash_balances'::regclass
                   AND contype = 'c' AND pg_get_constraintdef(oid) LIKE '%owed >= %') THEN
    RAISE EXCEPTION '778 postcheck: merchant_cash_balances.owed is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.merchant_cash_balances'::regclass
               AND contype = 'c' AND pg_get_constraintdef(oid) LIKE '%balance >= 0%') THEN
    RAISE EXCEPTION '778 postcheck: the balance >= 0 check is still there';
  END IF;
  IF position('paid down' in pg_get_functiondef('public._merchant_cash_credit(uuid,numeric,uuid,text,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '778 postcheck: _merchant_cash_credit does not pay owed down';
  END IF;
END
$post$;

-- ─── 14. the platform's refund loss, visible ──────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_platform_refund_losses(p_from date DEFAULT NULL, p_to date DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid(); v_from timestamptz; v_to timestamptz;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'review_refund') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  v_from := COALESCE(p_from, (now() AT TIME ZONE 'Africa/Cairo')::date - 30)::timestamp AT TIME ZONE 'Africa/Cairo';
  v_to := (COALESCE(p_to, (now() AT TIME ZONE 'Africa/Cairo')::date) + 1)::timestamp AT TIME ZONE 'Africa/Cairo';
  RETURN jsonb_build_object('ok', true, 'code', 'OK',
    'total', COALESCE((SELECT sum(amount) FROM public.platform_refund_losses
                        WHERE created_at >= v_from AND created_at < v_to), 0),
    'count', COALESCE((SELECT count(*) FROM public.platform_refund_losses
                        WHERE created_at >= v_from AND created_at < v_to), 0),
    'rows', COALESCE((SELECT jsonb_agg(jsonb_build_object(
                        'id', l.id, 'order_id', l.order_id, 'merchant_id', l.merchant_id,
                        'amount', l.amount, 'note', l.note, 'created_at', l.created_at) ORDER BY l.created_at)
                        FROM public.platform_refund_losses l
                       WHERE l.created_at >= v_from AND l.created_at < v_to), '[]'::jsonb));
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_platform_refund_losses(date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_platform_refund_losses(date, date) TO authenticated;

-- ─── 15. the statement: 777's paging plus the refund, the reversal and the
--         goods-cash side ─────────────────────────────────────────────────
-- 777 introduced merchant_statement(merchant, from, to, limit, offset) with a
-- page object. 778 owns the final body: this is the only definition a database
-- ends up with when both migrations have run, and it keeps both halves. A
-- refund is its own negative line, a reversed commission reads as reversed
-- instead of as an order with no commission, and the goods-cash ledger is in
-- the statement so a merchant can reconcile it against their own order book.
DROP FUNCTION IF EXISTS public.merchant_statement(uuid, date, date);

CREATE OR REPLACE FUNCTION public.merchant_statement(
  p_merchant_id uuid, p_from date, p_to date, p_limit integer DEFAULT 200, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_from timestamptz;
  v_to timestamptz;
  v_rows jsonb;
  v_tot jsonb;
  v_pay jsonb;
  v_led jsonb;
  v_cash jsonb;
  v_cash_bal numeric;
  v_cash_owed numeric;
  v_limit integer;
  v_offset integer;
  v_total integer;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF p_from IS NULL OR p_to IS NULL OR p_to < p_from OR p_to - p_from > 366 THEN
    RAISE EXCEPTION 'INVALID_RANGE';
  END IF;
  -- 652/655's guard, kept: the permission is checked against the merchant's own
  -- region through the row helper, so a grant scoped to another region cannot
  -- read this merchant's money, and the write-scope check stays as the second
  -- half of the gate.
  IF NOT (public._is_merchant_owner_only(p_merchant_id)
          OR (public.admin_has_row_permission('FINANCIAL_VIEW',
                                             public._merchant_region_id(p_merchant_id)) /* 652 */
              AND public._admin_write_scope(public._merchant_region_id(p_merchant_id)))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  v_limit := least(greatest(COALESCE(p_limit, 200), 1), 500);
  v_offset := greatest(COALESCE(p_offset, 0), 0);
  v_from := p_from::timestamp AT TIME ZONE 'Africa/Cairo';
  v_to := (p_to + 1)::timestamp AT TIME ZONE 'Africa/Cairo';

  -- The latest commission row, reversed or not, so a reversed charge shows as
  -- reversed on its own order line. The totals below leave reversed rows out of
  -- commission and net and report them in commission_reversed instead.
  WITH base AS (
    SELECT o.id, o.created_at, o.payment_method, o.payment_status,
           COALESCE(c.gross_amount, o.subtotal, 0) AS goods, COALESCE(o.delivery_fee, 0) AS delivery_fee,
           c.commission_amount, c.net_amount, c.status AS commission_status,
           (o.payment_status = 'refunded') AS refunded,
           COALESCE(rf.amount, 0) AS refunded_amount
      FROM public.orders o
      LEFT JOIN LATERAL (SELECT pc.* FROM public.platform_commissions pc
                          WHERE pc.reference_type = 'order' AND pc.reference_id = o.id
                          ORDER BY pc.created_at DESC LIMIT 1) c ON true
      LEFT JOIN LATERAL (SELECT COALESCE(sum(rr.approved_amount), 0) AS amount
                           FROM public.refund_requests rr
                          WHERE rr.order_id = o.id AND rr.status = 'approved') rf ON true
     WHERE o.merchant_id = p_merchant_id AND o.status = 'delivered'
       AND o.created_at >= v_from AND o.created_at < v_to
  )
  -- Totals are over the whole range, never over the page, so a paged read
  -- cannot change a total.
  SELECT COALESCE((SELECT jsonb_agg(jsonb_build_object(
                     'order_id', b.id, 'date', b.created_at, 'payment_method', b.payment_method,
                     'goods', b.goods, 'delivery_fee', b.delivery_fee,
                     'commission', b.commission_amount, 'net', b.net_amount,
                     'commission_status', COALESCE(b.commission_status, 'pending'),
                     'refunded', b.refunded,
                     'refund', CASE WHEN b.refunded_amount > 0 THEN -b.refunded_amount ELSE 0 END)
                     ORDER BY b.created_at, b.id)
                     FROM (SELECT * FROM base ORDER BY created_at, id LIMIT v_limit OFFSET v_offset) b), '[]'::jsonb),
         jsonb_build_object('orders', (SELECT count(*) FROM base WHERE NOT refunded),
                            'goods', (SELECT COALESCE(sum(goods), 0) FROM base WHERE NOT refunded),
                            'delivery_fee', (SELECT COALESCE(sum(delivery_fee), 0) FROM base WHERE NOT refunded),
                            'commission', (SELECT COALESCE(sum(commission_amount), 0) FROM base
                                            WHERE NOT refunded AND COALESCE(commission_status, '') <> 'reversed'),
                            'net', (SELECT COALESCE(sum(net_amount), 0) FROM base
                                     WHERE NOT refunded AND COALESCE(commission_status, '') <> 'reversed'),
                            'orders_without_commission', (SELECT count(*) FROM base
                                                           WHERE NOT refunded AND commission_amount IS NULL),
                            'refunded_orders', (SELECT count(*) FROM base WHERE refunded),
                            'refunds', (SELECT COALESCE(sum(-refunded_amount), 0) FROM base WHERE refunded_amount > 0),
                            'commission_reversed', (SELECT COALESCE(sum(commission_amount), 0) FROM base
                                                     WHERE commission_status = 'reversed'),
                            'net_after_refunds', (SELECT COALESCE(sum(net_amount), 0) FROM base
                                                   WHERE NOT refunded AND COALESCE(commission_status, '') <> 'reversed')
                                                 - (SELECT COALESCE(sum(refunded_amount), 0) FROM base),
                            'truncated', (SELECT count(*)::bigint > v_offset::bigint + v_limit::bigint FROM base)),
         (SELECT count(*) FROM base)
    INTO v_rows, v_tot, v_total;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', r.id, 'amount', r.amount, 'status', r.status, 'created_at', r.created_at)
                            ORDER BY r.created_at), '[]'::jsonb)
    INTO v_pay FROM public.merchant_payout_requests r
   WHERE r.merchant_id = p_merchant_id AND r.created_at >= v_from AND r.created_at < v_to;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', l.id, 'order_id', l.order_id, 'entry_type', l.entry_type,
                            'amount', l.amount, 'description', l.description, 'created_at', l.created_at)
                            ORDER BY l.created_at), '[]'::jsonb)
    INTO v_led FROM public.merchant_ledger l
   WHERE l.merchant_id = p_merchant_id AND l.created_at >= v_from AND l.created_at < v_to;

  -- The goods-cash side: refunds, what is still owed, coupon credits, payouts.
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', cl.id, 'kind', cl.kind, 'order_id', cl.order_id,
                            'amount', cl.amount, 'balance_after', cl.balance_after,
                            'reason', cl.reason, 'created_at', cl.created_at) ORDER BY cl.created_at), '[]'::jsonb)
    INTO v_cash FROM public.merchant_cash_ledger cl
   WHERE cl.merchant_id = p_merchant_id AND cl.created_at >= v_from AND cl.created_at < v_to;
  SELECT COALESCE(balance, 0), COALESCE(owed, 0) INTO v_cash_bal, v_cash_owed
    FROM public.merchant_cash_balances WHERE merchant_id = p_merchant_id;

  RETURN jsonb_build_object('merchant_id', p_merchant_id, 'from', p_from, 'to', p_to, 'currency', 'EGP',
                            'kind', 'sales_report', 'orders', v_rows, 'totals', v_tot,
                            'page', jsonb_build_object(
                              'limit', v_limit, 'offset', v_offset,
                              'returned', COALESCE(jsonb_array_length(v_rows), 0),
                              'total', COALESCE(v_total, 0),
                              'has_more', COALESCE(v_total, 0)::bigint > v_offset::bigint + v_limit::bigint,
                              -- bigint on purpose: p_offset may be up to 2^31-1 and
                              -- integer addition of it plus a limit overflows.
                              'next_offset', CASE WHEN COALESCE(v_total, 0)::bigint > v_offset::bigint + v_limit::bigint
                                                  THEN (v_offset::bigint + v_limit::bigint)::integer ELSE NULL END),
                            'payout_requests', v_pay, 'ledger_entries', v_led,
                            'cash_entries', v_cash,
                            'cash_balance', COALESCE(v_cash_bal, 0),
                            'cash_owed', COALESCE(v_cash_owed, 0));
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_statement(uuid, date, date, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_statement(uuid, date, date, integer, integer) TO authenticated;

DO $post_statement$
BEGIN
  IF position('cash_owed' in pg_get_functiondef('public.merchant_statement(uuid,date,date,integer,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '778 postcheck: merchant_statement does not carry the cash side';
  END IF;
  IF position('commission_reversed' in pg_get_functiondef('public.merchant_statement(uuid,date,date,integer,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '778 postcheck: merchant_statement hides reversed commission';
  END IF;
  IF position('next_offset' in pg_get_functiondef('public.merchant_statement(uuid,date,date,integer,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '778 postcheck: merchant_statement lost 777''s paging';
  END IF;
  IF to_regprocedure('public.merchant_statement(uuid,date,date)') IS NOT NULL THEN
    RAISE EXCEPTION '778 postcheck: the 3-argument statement still exists and would make calls ambiguous';
  END IF;
END
$post_statement$;
