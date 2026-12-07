-- 1036_insurance_debit_is_gated_by_its_own_ledger_row.sql
--
-- WHAT WAS WRONG
--   admin_settle_customer_refund_from_merchant_insurance (749, re-bounded by 1024) debits the
--   merchant's insurance account FIRST and writes the merchant_insurance_ledger row second, and
--   that insert is ON CONFLICT (order_id, kind) DO NOTHING. The row is therefore not what stops a
--   second debit. The only thing that does is the SELECT ... FOR UPDATE on the orders row a few
--   lines above the idempotency guard: the guard is a read of a record that is written after the
--   money has moved, and it holds only because a lock taken for another reason happens to sit
--   before it. That is a guard that is correct by position, and the next person who reorders the
--   function removes it without knowing it was load-bearing.
--
-- MEASURED ON PostgreSQL 16.2, bodies exactly as the tree ships them
-- (control: master 398b9f3c4's settle; fixed: the body 1024 installs, which this file replaces).
-- Order total 100.00, paid, delivered, merchant insurance 1000.00.
--
--   A. THE RPC AGAINST ITSELF DOES NOT DOUBLE DEBIT - and this is recorded because it is the
--      reason the fix below is defence and not a rescue. Eight concurrent calls of the RPC for one
--      order: one debit, seven {"already": true}, one ledger row, the account moved once. The
--      orders row lock serialises them, and each later call's guard sees the committed payout row.
--
--   B. THE GUARD IS DEFEATED BY A PAYOUT ROW IT CANNOT SEE. A second session inserts this order's
--      'refund_payout' row and debits the account, and holds both uncommitted. The RPC now passes
--      the guard (the row is not visible to its snapshot), passes the balance check (the debit is
--      not visible either), debits, and then blocks on merchant_insurance_ledger_order_kind_uidx
--      until the other session commits - at which point ON CONFLICT DO NOTHING drops its insert
--      and the call still returns {"ok": true, "refunded": 100.00}. The merchant's balance moved
--      twice, one ledger row exists, and nothing on the ledger says the second debit happened.
--      That is the hazard, and it is reachable by any writer of a payout row that does not hold
--      the orders row lock: a data repair, an ops ledger insert, a future writer. It is not
--      reachable through this RPC alone, because of the lock in A.
--
-- WHAT THIS FILE DOES
--   The ledger row becomes the gate. The insert happens BEFORE the debit, and the debit runs only
--   when the insert reports that it actually inserted:
--
--       INSERT INTO merchant_insurance_ledger (...) VALUES (...)
--       ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
--       GET DIAGNOSTICS v_rows = ROW_COUNT;
--       IF v_rows = 0 THEN RETURN jsonb_build_object('ok', true, 'already', true, ...);
--
--   ON CONFLICT DO NOTHING returns a row count, and that count is the only statement about the
--   money that cannot be wrong. The unique index is now what stops a second debit, so the
--   guarantee survives the orders row lock being moved, weakened or removed. balance_after is
--   computed from the merchant_insurance_accounts row locked for the balance check immediately
--   above, so a row written before its debit still records the balance that debit produces.
--
--   A remainder of zero is refused by name. 1024 refuses an amount larger than what is left, which
--   covered the zero case only as a side effect of "amount > 0 = remaining"; this file says it in
--   its own words, ORDER_FULLY_REFUNDED, with the invoice and the amount already returned, so an
--   operator is not left reading "exceeds the remaining" about an invoice that has nothing left.
--
-- WHAT THIS FILE DOES NOT DO
--   It does not change what the settle pays, when it pays it, or who may call it: the region and
--   permission gates, the ORDER_NOT_PAID refusal, 1024's AMOUNT_EXCEEDS_REFUNDABLE_REMAINING cap,
--   the INSUFFICIENT_INSURANCE refusal, the notification and the conditional status flip are
--   carried across unchanged. It adds one ordering rule and one refusal name.
--   It does not make the customer credit follow the settle. The settle debits the merchant and
--   records the payout; crediting the customer is the refund flow's step, and 1024's header already
--   names that as owed. It stays owed, and it is named again in the PR body's writer map rather
--   than left for the next reader to discover.
--   It does not touch the other writers on the refund path. 1024 owns the cap they share; this
--   file owns only the order in which this one writer moves money against its own record.
--
-- MECHANISM CORRECTIONS KEPT IN THE RECORD
--   Two mechanisms were asserted for this defect area and neither reproduces; both are recorded so
--   the next reader does not re-derive them.
--   1. "A partial refund followed by a cancel pays the invoice twice." It cannot: request_refund
--      refuses anything not delivered (457), and _finalize_order_cancel returns early on delivered
--      (601), so those two writers can never touch the same order. 1024's header listed the cancel
--      among the writers that double-pay; that is corrected in 1024, and the reachable pair there
--      is the refund-request approval and the insurance settle.
--   2. "Two concurrent calls of the settle both debit and one insert is dropped." Measured above
--      as A: it does not reproduce. The orders row lock serialises the calls before the guard runs.
--      The hazard is B, a payout row from a writer without that lock.
--   3. The lockout after the 130.00 is NOT_REFUNDABLE, not ALREADY_REQUESTED, on the body as
--      shipped: request_refund tests payment_status before it tests for a live request, and the
--      settle has already flipped the order to 'refunded'. Measured, not reasoned.
--
-- PINS
--   The body is replaced whole. The pin below is what pg_proc reports for the body 1024 installs,
--   measured on PostgreSQL 16.2 after applying 1024's exact tree text.
--     pre-pin:  admin_settle_... 2c5fb0d4d39842d4d82f69a840048304 / 6254   (1024's body)
--     post-pin: admin_settle_... 2c1f6c015d2aa742e18ce829e86b4e13 / 7741   (this file's body)
--   Re-runnable: this file accepts its own post-pin as a pre-pin, so re-applying it is a no-op
--   rather than an abort.
--
-- ORDERING: needs 749 (the settle, its account and ledger tables), 1024 (refundable_remaining and
-- the AMOUNT_EXCEEDS_REFUNDABLE_REMAINING cap this body keeps). 1036 sorts above both.
--
-- ROLLBACK: supabase/rollback/1036_insurance_debit_is_gated_by_its_own_ledger_row_rollback.sql
-- restores 1024's body to the byte and drops ORDER_FULLY_REFUNDED; the harness's case B goes red
-- again on it, which is the whole point of shipping the rollback.

SET lock_timeout = '5s';

DO $guard$
DECLARE
  v_settle constant text := 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)';
  v_src text;
  v_len integer;
BEGIN
  IF to_regprocedure(v_settle) IS NULL THEN
    RAISE EXCEPTION '1036 aborted: admin_settle_customer_refund_from_merchant_insurance is not installed, so this file is being applied to a database it was not written against';
  END IF;
  IF to_regprocedure('public.refundable_remaining(uuid)') IS NULL THEN
    RAISE EXCEPTION '1036 aborted: public.refundable_remaining is missing, so 1024 has not been applied here - and without it this body would replace a capped settle with an uncapped one';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'merchant_insurance_ledger_order_kind_uidx') THEN
    RAISE EXCEPTION '1036 aborted: merchant_insurance_ledger_order_kind_uidx is missing, so the row count this file gates the debit on cannot be trusted - that index is the gate';
  END IF;
  SELECT prosrc, length(prosrc) INTO v_src, v_len FROM pg_proc WHERE oid = to_regprocedure(v_settle);
  -- 1024's body (the one this file replaces) or this file's own body (re-application).
  IF NOT ( (md5(v_src) = '2c5fb0d4d39842d4d82f69a840048304' AND v_len = 6254)
        OR (md5(v_src) = '2c1f6c015d2aa742e18ce829e86b4e13' AND v_len = 7741) ) THEN
    RAISE EXCEPTION '1036 aborted: the settle body is neither the body 1024 installs (2c5fb0d4d39842d4d82f69a840048304 / 6254) nor the body this file installs (2c1f6c015d2aa742e18ce829e86b4e13 / 7741); live md5 %, length %. Re-read the live body and re-measure - do not widen this pin',
      md5(v_src), v_len;
  END IF;
END
$guard$;

-- ── the settle: the ledger row is written before the money moves ─────────────
CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE;
        v_prev numeric; v_remaining numeric; v_rows integer; v_after numeric;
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
  -- Courtesy read of what this order already carries, so a repeat call answers with the amount
  -- rather than with a refusal. It is NOT the guard: the guard is the INSERT below, which is
  -- what makes "one payout per order" true whatever this read happens to see.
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
  -- 1024: the order total was a bound on this debit on its own, so an approval that already
  -- gave back 30.00 did not stop a 100.00 settle on the same 100.00 invoice: 130.00 out, the
  -- customer holding 30.00, the merchant charged 100.00. The bound is what is LEFT of the
  -- invoice, read here under the order row lock taken above. An amount that fits leaves the
  -- order open; the flip below closes it only when this settle is the last of the invoice.
  v_remaining := public.refundable_remaining(p_order_id);
  -- 1036: nothing left is its own refusal, by name. It was previously covered only as a side
  -- effect of "amount > remaining", which told an operator that a settle exceeded what was left
  -- when in fact there was nothing left to settle.
  IF v_remaining <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_FULLY_REFUNDED',
      'order_total', o.total_amount, 'remaining', 0,
      'hint', 'Nothing is left of this invoice: ' || o.total_amount::text
              || ' has already been returned. Settling it would debit the merchant for a refund the customer already has.');
  END IF;
  IF round(p_amount, 2) > v_remaining THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_REFUNDABLE_REMAINING',
      'amount', round(p_amount, 2), 'remaining', v_remaining, 'order_total', o.total_amount,
      'hint', 'This order has ' || v_remaining::text || ' of its ' || o.total_amount::text
              || ' left to refund. Settle what is left, or refuse the rest on the refund itself.');
  END IF;
  SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = o.merchant_id FOR UPDATE;
  IF COALESCE(a.balance, 0) < round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_INSURANCE',
      'balance', COALESCE(a.balance, 0), 'shortfall', round(p_amount, 2) - COALESCE(a.balance, 0));
  END IF;
  -- 1036: THE GATE. The row is inserted before the money moves, and the debit runs only when the
  -- insert reports a row. ON CONFLICT DO NOTHING returns a row count; that count is the only
  -- statement about the money that cannot be wrong. Before this file the order was reversed and
  -- the dropped insert left a debit with no record of it (see B in the header). balance_after is
  -- the balance the debit below produces, computed from the account row locked above.
  v_after := COALESCE(a.balance, 0) - round(p_amount, 2);
  INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (o.merchant_id, 'refund_payout', p_order_id, -round(p_amount, 2), v_after,
          'customer refund — ' || public._749_clean_text(p_reason), auth.uid())
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    -- Another writer got this order's payout row in first, and it committed while this call was
    -- waiting on the unique index. Nothing has been debited here and nothing will be: the money
    -- that moved is the other writer's, recorded by its own row.
    SELECT amount INTO v_prev FROM public.merchant_insurance_ledger
     WHERE order_id = p_order_id AND kind = 'refund_payout' ORDER BY created_at DESC LIMIT 1;
    RETURN jsonb_build_object('ok', true, 'already', true, 'refunded', COALESCE(-v_prev, 0));
  END IF;
  UPDATE public.merchant_insurance_accounts SET balance = balance - round(p_amount, 2), updated_at = now()
   WHERE merchant_id = o.merchant_id;
  -- The status flip stays conditional as belt and braces (749 review fix): only
  -- an order that is PAID and not already refunded becomes 'refunded'.
  -- 1024: and only when this settle is the last of the invoice. A settle of 30.00 on a 100.00
  -- invoice used to close the order, and the 70.00 that was still owed could then be refunded by
  -- nobody. refundable_remaining already counts the ledger row written above, so the condition is
  -- that nothing is left of the invoice - not that this amount equals what was left before it.
  UPDATE public.orders SET payment_status = 'refunded'
   WHERE id = p_order_id AND payment_status = 'paid'
     AND public.refundable_remaining(p_order_id) = 0;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id, 'تم خصم استرداد من فلوس التأمين',
         'اتخصم ' || round(p_amount, 2)::text || ' جنيه من فلوس تأمين المحل — استرداد عميل.',
         'insurance_refund', jsonb_build_object('order_id', p_order_id, 'amount', p_amount), 'normal', true
    FROM public.merchants m WHERE m.id = o.merchant_id;
  RETURN jsonb_build_object('ok', true, 'refunded', round(p_amount, 2));
END;
$function$;

-- ── verify: the ordering is asserted, not described ─────────────────────────
DO $verify$
DECLARE
  v_settle constant text := 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)';
  v_src text;
  v_insert integer;
  v_debit integer;
  v_gate integer;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_settle);
  v_insert := position('insert into public.merchant_insurance_ledger' IN lower(v_src));
  v_debit  := position('update public.merchant_insurance_accounts set balance' IN lower(v_src));
  v_gate   := position('get diagnostics v_rows = row_count' IN lower(v_src));
  IF v_insert = 0 OR v_debit = 0 OR v_gate = 0 THEN
    RAISE EXCEPTION '1036: the settle body does not carry the insert, the debit and the row-count gate - this is not the body this file installs';
  END IF;
  IF v_insert > v_debit THEN
    RAISE EXCEPTION '1036: the ledger insert comes AFTER the debit (insert at %, debit at %), so the debit is not gated by its own record', v_insert, v_debit;
  END IF;
  IF v_gate < v_insert OR v_gate > v_debit THEN
    RAISE EXCEPTION '1036: the row-count gate is not between the insert and the debit (insert %, gate %, debit %)', v_insert, v_gate, v_debit;
  END IF;
  IF position('on conflict (order_id, kind) where order_id is not null do nothing' IN lower(v_src)) = 0 THEN
    RAISE EXCEPTION '1036: the insert no longer names its conflict target, so ROW_COUNT cannot be read as "did this call write the row"';
  END IF;
  IF position('order_fully_refunded' IN lower(v_src)) = 0 THEN
    RAISE EXCEPTION '1036: the zero-remainder refusal by name is missing from the settle body';
  END IF;
  IF position('refundable_remaining' IN lower(v_src)) = 0 THEN
    RAISE EXCEPTION '1036: the settle no longer reads refundable_remaining, so 1024''s cap has been replaced with an uncapped body';
  END IF;
  IF position('select * into o from public.orders where id = p_order_id for update' IN lower(v_src)) = 0 THEN
    RAISE EXCEPTION '1036: the order row lock is gone; the cap and the balance check are read-then-act without it';
  END IF;
  -- the balance_after the row carries must be the balance the debit produces, not the balance
  -- before it: the row is written first now, so this is the one field that could silently lie.
  IF position('v_after := coalesce(a.balance, 0) - round(p_amount, 2)' IN lower(v_src)) = 0 THEN
    RAISE EXCEPTION '1036: the ledger row no longer records the post-debit balance it is written before';
  END IF;
END
$verify$;

DO $pins$
DECLARE
  v_src text;
  v_len integer;
BEGIN
  SELECT prosrc, length(prosrc) INTO v_src, v_len
    FROM pg_proc WHERE oid = to_regprocedure('public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)');
  IF md5(v_src) IS DISTINCT FROM '2c1f6c015d2aa742e18ce829e86b4e13' OR v_len <> 7741 THEN
    RAISE EXCEPTION '1036: the installed settle body is not the body this file wrote (md5 %, length %; expected 2c1f6c015d2aa742e18ce829e86b4e13 / 7741)', md5(v_src), v_len;
  END IF;
END
$pins$;
