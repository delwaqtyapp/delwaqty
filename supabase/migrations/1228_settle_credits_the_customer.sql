-- 1228_settle_credits_the_customer.sql
--
-- The merchant-insurance settle now does the whole refund in one transaction:
-- debit the merchant's insurance, write the refund_payout ledger row, credit
-- the customer through _wallet_credit under reference ('refund', order_id),
-- close a live refund request as approved, then flip the order to refunded.
-- The flip never happens without the credit.
--
-- Why the reference is ('refund', order_id): _wallet_credit dedupes on
-- (wallet, reference_type, reference_id), so the ORDER is the idempotency key.
-- A settle followed by a cancel credits once, and a second settle is a no-op.
--
-- Partials are allowed and the FLIP is what tells the truth. A merchant
-- refunding 150 of 165 is a normal shop event, so refusing it was the wrong
-- rule; what must never happen is an order marked refunded when only part of
-- the money came back. The order flips only when the amount refunded reaches
-- the order total; a partial leaves it paid.
--
-- One refund per order is the current limit, and it is structural rather than
-- chosen here: this function returns 'already' when a refund_payout row exists
-- for the order (the #611 idempotency guard), the ledger's ON CONFLICT keys on
-- (order_id, kind), and _wallet_credit dedupes the customer credit on
-- ('refund', order_id). So a second partial settle cannot reach this body, and
-- a cumulative cap here would be a guard that can never fire. When multiple
-- refunds per order become a requirement, the key has to change in all three
-- places at once, and that is a design of its own.
--
-- PREREQUISITE: 1227_two_insurance_switches.sql (PR #836) installs the body
-- this patches, the one that reads public._merchant_insurance_enabled().
-- Against the 749 body the drift guard below refuses and names 1227. The number
-- is load-bearing: 1227 sorts above 1224, so a copy of this file numbered below
-- it would run first, find the 749 body, and refuse.
--
-- Nothing is applied by writing this file; it applies on the normal chain.
-- Agent: money-chain

DO $drift$
DECLARE v_body text; v_len int; v_md5 text;
BEGIN
  IF to_regprocedure('public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)') IS NULL THEN
    RAISE EXCEPTION '1228 requires public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text); 749_settlement_fix.sql creates it';
  END IF;
  SELECT p.prosrc, length(p.prosrc), md5(p.prosrc) INTO v_body, v_len, v_md5
    FROM pg_proc p
   WHERE p.oid = 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)'::regprocedure;
  IF v_body IS NULL OR position('_merchant_insurance_enabled' in v_body) = 0 THEN
    RAISE EXCEPTION '1228 requires the body that reads public._merchant_insurance_enabled(), which 1227_two_insurance_switches.sql (PR #836) installs. Apply 1227 first; this migration does not apply to the pre-1227 body.';
  END IF;
  IF position('_wallet_credit' in v_body) > 0 THEN
    RAISE EXCEPTION '1228 is already applied: the installed body already credits the customer through _wallet_credit';
  END IF;
  IF position('refund_payout' in v_body) = 0 OR position('payment_status = ''refunded''' in v_body) = 0 THEN
    RAISE EXCEPTION '1228 patches a body that debits the insurance (refund_payout) and flips the order (payment_status = ''refunded''); the installed body does not, so it is not the body this migration was written against';
  END IF;
  IF v_md5 <> '77a3b3647163c57cd97e430655ecb7b3' OR v_len <> 4842 THEN
    RAISE EXCEPTION '1228 pins the #836 body at md5 77a3b3647163c57cd97e430655ecb7b3 length 4842; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END $drift$;

CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_prev numeric; v_credit jsonb; v_closed integer; v_closed_row integer; v_balance_after numeric; v_ledger_row integer; v_flipped_row integer;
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
  IF NOT public._merchant_insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.merchant_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- 1228: there is nobody to credit without a customer, and a debit with no
  -- credit is the quiet loss this migration exists to stop.
  IF o.user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'ORDER_HAS_NO_CUSTOMER'); END IF;
  -- F2 FIX (trio security review, #611): idempotency guard - a second call for
  -- the same order must NOT deduct again. 'refund_payout' is written only by
  -- this RPC, so its presence means this order was already refunded.
  SELECT amount INTO v_prev FROM public.merchant_insurance_ledger
   WHERE order_id = p_order_id AND kind = 'refund_payout' ORDER BY created_at DESC LIMIT 1;
  IF v_prev IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'refunded', -v_prev);
  END IF;
  -- 749 review fix (security): the refund is capped at the ORDER TOTAL.
  IF round(p_amount, 2) > o.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_ORDER_TOTAL',
      'amount', round(p_amount, 2), 'order_total', o.total_amount);
  END IF;

  -- 749 review fix (second pass): only a PAID order can be refunded.
  IF o.payment_status IS DISTINCT FROM 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAID', 'payment_status', o.payment_status);
  END IF;
  SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = o.merchant_id FOR UPDATE;
  IF COALESCE(a.balance, 0) < round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_INSURANCE',
      'balance', COALESCE(a.balance, 0), 'shortfall', round(p_amount, 2) - COALESCE(a.balance, 0));
  END IF;
  -- 1228 review fix (blocking): a credit for ('refund', order_id) may already
  -- exist, written by the cancellation path, which uses the same reference key.
  -- _wallet_credit answers that with ok:true AND duplicate:true and credits
  -- nothing, so a guard that reads only ok passes and this function would then
  -- debit the merchant, write the ledger row, flip the order and report a
  -- credit it never made. The refund_payout guard above does not cover it: it
  -- looks for a ledger row this path writes, not for a wallet credit another
  -- path already wrote. Checked BEFORE the debit, and the call below is fatal
  -- if it still reports a duplicate.
  -- The type='credit' filter is deliberate and it is _wallet_credit's own
  -- predicate (wallet, type='credit', reference_type, reference_id), so this
  -- refuses exactly the cases where the credit below would be skipped. A wider
  -- filter would refuse a settle whose credit would actually be made, which
  -- blocks a real refund to prevent nothing. Nothing in the tree writes a
  -- refund credit under another label: every refund reference is
  -- ('refund', order_id) written as type 'credit' (000:1997, 395:592, 403:414,
  -- 601:632, 849:215), and 601:164's wallet_transactions_credit_ref_uniq is a
  -- unique index over that key, so a second credit row cannot be written at all.
  -- A row under some other label would not be caught by the backstop either,
  -- because _wallet_credit would not report it as a duplicate; that would be a
  -- _wallet_credit question for every caller, not a settle question.
  IF EXISTS (SELECT 1 FROM public.wallet_transactions wt
              WHERE wt.reference_type = 'refund' AND wt.reference_id = p_order_id
                AND wt.type = 'credit') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFUND_ALREADY_CREDITED',
      'order_id', p_order_id, 'amount', round(p_amount, 2));
  END IF;
  -- money_rowcount: the debit proves itself with RETURNING, not with a ROW_COUNT
  -- counter. NULL here means no insurance row was touched, so no money moved.
  UPDATE public.merchant_insurance_accounts SET balance = balance - round(p_amount, 2), updated_at = now()
   WHERE merchant_id = o.merchant_id
   RETURNING balance INTO v_balance_after;
  IF v_balance_after IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_INSURANCE_NOT_DEBITED: no merchant_insurance_accounts row for merchant %; refusing to credit a customer from a debit that did not happen', o.merchant_id;
  END IF;
  INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (o.merchant_id, 'refund_payout', p_order_id, -round(p_amount, 2), a.balance - round(p_amount, 2),
          'customer refund - ' || public._749_clean_text(p_reason), auth.uid())
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING 1 INTO v_ledger_row;
  IF v_ledger_row IS NULL THEN
    RAISE EXCEPTION 'REFUND_LEDGER_ROW_MISSING: the refund_payout ledger insert for order % wrote nothing, so the debit has no row; refusing the whole refund', p_order_id;
  END IF;
  -- 1228: the customer is credited in the SAME transaction as the debit, under
  -- the reference ('refund', order_id) - the same key the cancellation path
  -- uses, so the order is the single idempotency key for the money and a later
  -- cancel cannot credit twice. _wallet_credit refuses unless the internal flag
  -- is on in this transaction (1166), set here the way 601's
  -- admin_review_refund sets it.
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v_credit := public._wallet_credit(o.user_id, round(p_amount, 2),
    'Refund for order ' || p_order_id::text, 'refund', p_order_id);
  IF COALESCE((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
  END IF;
  -- ok:true with duplicate:true means nothing was credited. Raising rolls the
  -- debit back with it; returning would commit a debit for a credit that was
  -- never made.
  IF COALESCE((v_credit ->> 'duplicate')::boolean, false) THEN
    RAISE EXCEPTION 'REFUND_ALREADY_CREDITED: a wallet credit for (refund, %) already exists and this call credited nothing; refusing to debit the merchant for it. %', p_order_id, v_credit;
  END IF;
  -- 1228: a live request for this order is closed here, in the same transaction
  -- and after the credit, so the settle never leaves a request pending behind it
  -- and never needs the review door to finish its own work.
  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = round(p_amount, 2),
         reviewed_by = auth.uid(), reviewed_at = now(),
         review_note = COALESCE(review_note, 'closed by merchant-insurance settle')
   WHERE order_id = p_order_id AND status = 'pending'
   RETURNING 1 INTO v_closed_row;
  v_closed := CASE WHEN v_closed_row IS NULL THEN 0 ELSE 1 END;
  -- 1228: the flip is the statement that the customer got their money back, so
  -- it happens only when the refunds for this order reach the total. A partial
  -- leaves the order paid. The WHERE clause stays as belt and braces (749
  -- review fix): only an order that is PAID becomes 'refunded'.
  IF round(p_amount, 2) >= o.total_amount THEN
    UPDATE public.orders SET payment_status = 'refunded' WHERE id = p_order_id AND payment_status = 'paid'
     RETURNING 1 INTO v_flipped_row;
  ELSE
    v_flipped_row := NULL;
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id, 'تم خصم استرداد من فلوس التأمين',
         'اتخصم ' || round(p_amount, 2)::text || ' جنيه من فلوس تأمين المحل — استرداد عميل.',
         'insurance_refund', jsonb_build_object('order_id', p_order_id, 'amount', p_amount), 'normal', true
    FROM public.merchants m WHERE m.id = o.merchant_id;
  RETURN jsonb_build_object('ok', true, 'refunded', round(p_amount, 2), 'credited', true,
    'closed_requests', v_closed, 'order_refunded', v_flipped_row IS NOT NULL);
END;
$function$;
-- 1228 review fix (blocking): 749 grants this RPC to authenticated and revokes
-- PUBLIC and anon. The first gate in the body needs a non-null auth.uid(), which
-- only an authenticated caller has, so revoking authenticated made the function
-- callable by nobody: authenticated got permission denied and service role got
-- FORBIDDEN. Restated exactly as 749 set it.
REVOKE ALL ON FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text) TO authenticated;

-- postcheck: the installed body is the one this file wrote, and the credit sits
-- BEFORE the flip, because a flip without a credit is the bug.
DO $post$
DECLARE v_body text; v_credit int; v_flip int;
BEGIN
  SELECT prosrc INTO v_body FROM pg_proc
   WHERE oid = 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)'::regprocedure;
  IF v_body IS NULL THEN
    RAISE EXCEPTION '1228 postcheck: the function is absent after CREATE OR REPLACE';
  END IF;
  v_credit := position('_wallet_credit(' in v_body);
  v_flip   := position('payment_status = ''refunded''' in v_body);
  IF v_credit = 0 THEN RAISE EXCEPTION '1228 postcheck: the installed body does not credit the customer'; END IF;
  IF position('>= o.total_amount' in v_body) = 0 THEN RAISE EXCEPTION '1228 postcheck: the flip is not gated on the amount reaching the order total, so a partial would mark the order refunded'; END IF;
  IF position('''refund'', p_order_id' in v_body) = 0 THEN RAISE EXCEPTION '1228 postcheck: the credit reference is not (''refund'', order_id), so a cancel could credit twice'; END IF;
  IF position('REFUND_ALREADY_CREDITED' in v_body) = 0 THEN RAISE EXCEPTION '1228 postcheck: the duplicate-credit refusal is missing, so a credit another path already made would still debit the merchant'; END IF;
  IF position('''duplicate''' in v_body) = 0 THEN RAISE EXCEPTION '1228 postcheck: the body does not read the duplicate flag that _wallet_credit returns'; END IF;
  IF v_flip = 0 OR v_credit > v_flip THEN
    RAISE EXCEPTION '1228 postcheck: the credit (at %) does not precede the status flip (at %); the flip must never happen without the credit', v_credit, v_flip;
  END IF;
END $post$;
