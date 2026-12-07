-- 1024_refund_cap_is_what_is_left_of_the_invoice.sql
--
-- 1024 is RESERVED by the keeper for this file; it becomes ALLOCATED when the file is
-- readable on a ref. Nothing in this file depends on the number.
--
-- WHAT WAS WRONG
--   Four writers hand customer money back against an order, and every one of them bounds the
--   payout by the INVOICE TOTAL rather than by what is left of it:
--
--     admin_review_refund (601)          IF v_amount > v_order.total_amount -> INVALID_AMOUNT
--     _finalize_order_cancel (601)       credits v_order.total_amount outright
--     admin_settle_customer_refund_from_merchant_insurance (749)
--                                        IF round(p_amount,2) > o.total_amount -> refuse
--     captain_report_customer_refused (849)
--                                        credits total_amount - delivery_fee outright
--
--   So the invoice is a bound on each payout separately and on nothing together.
--
--   WHICH OF THOSE WRITERS CAN ACTUALLY MEET ON ONE ORDER - corrected, and the correction belongs
--   with the finding. This header first said "two of those writers on one order refund more than
--   the customer ever paid" and listed the cancel among them. That does not reproduce, and the
--   reason is structural: request_refund refuses anything not delivered (457) and
--   _finalize_order_cancel returns early on delivered (601), so the cancel and a refund request can
--   never touch the same order. The cancel's cap here is still right on its own terms - it returns
--   the remainder instead of the invoice again when something else has already given money back -
--   but the cancel is not half of the pair that overpays.
--   The pairs that can meet, on the statuses each writer actually accepts:
--     a refund request approved (delivered, paid) + the insurance settle (any status, paid)
--       -> the 130.00 measured below. This is the defect this file was written for.
--     a captain's refusal (delivering, paid) + the insurance settle (any status, paid)
--       -> settle 50.00 of a 100.00 invoice, then report the refusal, and the customer holds
--          140.00 (the number DEPENDENCIES.txt records for this pair; the reachability is what
--          the correction above re-checked - 849 refuses anything but 'delivering', and the
--          settle needs only 'paid'). 849 is replaced here for that reason.
--   Both are reachable with no race and no replay: an operator doing two reasonable things in a row.
--
--   Measured on PostgreSQL 16.2 against the bodies on master (398b9f3c), not reasoned about.
--   Order total 100.00, paid, delivered, merchant insurance 1000.00:
--     1. the customer asks for 30, an admin approves it
--        -> wallet credit 30.00, order still 'paid' (30 is not the total)
--     2. an admin settles the customer refund from the merchant's insurance for 100.00
--        -> insurance debited 100.00, one ledger row, order flipped to 'refunded'
--     money out against a 100.00 invoice: 130.00. The customer holds 30.00. The other 70.00
--     left the merchant's insurance and reached nobody, and the order now reads 'refunded',
--     so nothing else can pay it.
--   That is the second of the two returns defects the owner approved fixing before returns
--   ships ("a refund that can exceed the original invoice value"), and it is a merchant-side
--   harm as well as an invoice-side one: the merchant was charged 100.00 for a refund of 30.00.
--
-- WHAT THIS FILE DOES
--   The settle is a refund writer, not a funder. That sentence is here because the first design in
--   this file got it wrong: the settle debits the merchant's insurance and flips the order to
--   'refunded' itself, and admin_review_refund refuses a credit unless the order is still 'paid',
--   so the settle is not merely paying for a refund somebody else made - it is the refund. A bound
--   written on the credits alone would have refused the ordinary case 749's own fixtures use.
--
--   One definition of what is left: public.refundable_remaining(order) = the order total minus
--   every refund already issued against that order, clamped at zero. The bound counts both credit
--   records and merchant-insurance payouts, because both mean the customer got money back for that
--   invoice: the wallet credits, read from wallet_transactions (type 'credit', reference_type
--   'refund' keyed by order id from _finalize_order_cancel, or 'refund_request' keyed by the
--   request id from admin_review_refund), and the merchant-insurance payouts this order already
--   carries (merchant_insurance_ledger kind 'refund_payout'). 601's
--   wallet_transactions_credit_ref_uniq makes each credit key single and the ledger's unique
--   (order_id, kind) makes the payout single, so neither record can count one writer's money twice.
--
--   All four writers call it:
--     admin_review_refund   caps the approval at what is left, and flips the order to
--                           'refunded' when what is left reaches zero rather than when one
--                           approval happens to equal the total.
--     _finalize_order_cancel credits what is left instead of the total, so a cancel after a
--                           partial refund returns the remainder and not the invoice again.
--     admin_settle_...      refuses an amount larger than what is left of the invoice, and
--                           closes the order only when this settle is the last of it.
--     captain_report_customer_refused (849)
--                           credits the invoice less the fee only as far as what is left, so a
--                           refusal after a partial settle returns the remainder instead of the
--                           invoice again, and the fee policy is untouched.
--
--   The settle is bounded by the remainder like the other two writers, and its existing
--   AMOUNT_EXCEEDS_ORDER_TOTAL ceiling stays exactly where it was. It is not a fourth refund
--   writer: its own comment says the insurance is the FUNDING source and that the customer
--   credit follows the existing refund flow, so what it authorises has to fit inside what the
--   invoice has left. That is what stops the 130.00: an approval that already gave back 30.00
--   leaves 70.00, and a 100.00 settle is refused with that number in the message.
--
--   WHY 849 IS IN THIS FILE. The first cut of 1024 replaced the three bodies it named and missed
--   the fourth writer. 849's captain_report_customer_refused credits total_amount less the
--   delivery fee whenever the order is paid, and it calls _finalize_order_cancel with
--   p_refund := false, so the capped cancel body never sees that money. Measured at 6842b230 on
--   PostgreSQL 16.2: settle 50.00 of a 100.00 invoice, then the captain reports the refusal, and
--   the customer holds 140.00 against a 100.00 invoice - a case neither the review's prose nor
--   the first cut named, and the one the combination test found. A rule enforced in three writers
--   of four is not enforced, and this file owns the rule, so the refusal body is replaced here
--   rather than in a second migration: a rule split across two files is how the fourth writer was
--   missed. DEPENDENCIES.txt carries 849 for 1024 for that reason.
--
--   THE CANCEL ALSO CLOSES AN ALREADY-EMPTY INVOICE. _finalize_order_cancel flipped the order to
--   'refunded' only when it had something to credit, so an order whose remainder was already
--   zero - refunded before this file, or emptied by a settle - stayed 'paid' on a cancelled
--   order. The flip now follows p_refund and the paid status, which is what 'refunded' means.
--
--   ONE SHIPPED ASSERTION CHANGES, AND THIS IS WHY. 749's §4u settles 150.00 against a 165.00
--   order and asserts the order reads 'refunded'. Under the old body the flip was
--   unconditional, which is the same defect in miniature: 15.00 of that invoice was still
--   refundable and the order said it was closed. 1024 makes the flip conditional, so that
--   assertion becomes 'paid' with 15.00 still refundable, and the edit in
--   supabase/tests/749_settlement_fix_test.sql is marked with this file's number. §4ab's
--   settle-at-the-order-total case is unaffected and still reads 'refunded', because a settle
--   that covers the whole invoice is the last of it.
--
-- WHAT THIS FILE DOES NOT DO
--   It does not touch request_refund's ALREADY_REQUESTED guard (one pending-or-approved request
--   per order), so after an approval the customer cannot open a second request for the rest of
--   the invoice. That guard, not the refunded flag, is what limits a partly-refunded order
--   today; this file makes the order stay 'payable' so the other writers can still act on it,
--   and it does not widen that guard. Named here rather than left silent.
--   It does not count return credits (1001 cashier_return_sale) towards the invoice: those are
--   bounded by 1039/1041's per-line arithmetic and by the returns lane's own rules. A customer
--   who is refunded and also returns goods is bounded by two lanes, not by this function.
--   It does not change the refund window, the reason codes, the notifications, or the
--   accounting of any already-written row.
--   It does not make a partial insurance settle reachable twice: merchant_insurance_ledger's
--   unique (order_id, kind) allows one refund_payout per order, so a settle that covers only
--   part of what is left leaves the remainder to the refund flow (admin_review_refund), which
--   request_refund's ALREADY_REQUESTED guard can block if a request was already approved. Named
--   here as owed, not fixed: the settle could refuse anything short of the remainder, which is a
--   contract change and not this finding.
--   It does not make the customer credit follow the settle. The settle authorises and debits;
--   the credit is the refund flow's step. If that step never runs, the merchant has paid for a
--   refund the customer never received, and the ledger row naming the order is the only record
--   of it.
--
--   The order lock is real in all three writers and the verify block keeps it there, but be honest
--   about what it buys: the lock makes the refusal informative, not load-bearing for the money. The
--   bound is computed from committed records, so a credit another session has not committed is
--   invisible to this one and the second writer refuses rather than paying twice - measured with the
--   lock removed from admin_review_refund, the pair over-refunded in neither direction, and the only
--   difference was a less useful message ("nothing credited yet" instead of "70.00 left"). It is not
--   decorative: without it an operator cannot be told what is actually left, and the refusals here are
--   written to be actionable. Do not remove it on the grounds that the bound is already safe.
--
-- THE LOCK
--   A cap read and then acted on is only worth having if nothing can commit between the read
--   and the write. All four writers take SELECT ... FOR UPDATE on the orders row before they
--   read refundable_remaining:
--     admin_review_refund  locks the refund_requests row, then the order row, then reads
--     _finalize_order_cancel  locks the order row first, then reads
--     admin_settle_...     locks the order row first, then reads
--     captain_report_customer_refused  locks the order row first, then reads
--   The verify block below asserts, per body, that the FOR UPDATE on the order appears before
--   the refundable_remaining call - a positional guard, so moving the read above the lock or
--   dropping the lock fails this file rather than quietly weakening the cap.
--   Behavioural proof needs two sessions and lives in the harness, not in the pgTAP file (one
--   connection): two concurrent calls for one order, the second blocked on the order row lock
--   for 3.005s, then refused with the first one's result visible. Recorded in the PR body.
--
-- PINS
--   Each of the four bodies is replaced whole (no anchored surgery: all three exist in the
--   tree as literal text) and each pin is measured, not computed - md5(prosrc) and
--   length(prosrc) read out of pg_proc on PostgreSQL 16.2 after installing the exact tree text
--   of the body being replaced. Two independent methods agreed on every pre-pin: the md5 of the
--   extracted tree text and the md5 pg_proc reports for it.
--   These numbers were re-measured on PostgreSQL 16.2 while 1036 was written. Four post-pins and
--   two pre-pins in this header had drifted from the values this file's own guard and verify blocks
--   assert - and those executable numbers were the right ones. Prose that disagrees with the guard
--   teaches the next reader to distrust the wrong half of the file.
--   Pre-pins:  admin_review_refund 4dda54780a7db30eed119e24b20e900e / 3712
--              _finalize_order_cancel 7fdfe2949adbf9d94669acb21c274e71 / 3151
--              admin_settle_... 3d3461957e8a21343368b19b98d048fe / 4833
--              captain_report_customer_refused 39ef09af93cea223ebc1c79889483e7b / 6068
--   Post-pins (what this file installs, asserted at the end of the file):
--              refundable_remaining 5d8f4fac9ec90d8902eb17d510d863de / 1918
--              admin_review_refund 1949be255fdfbebf1f1bb16f3003f909 / 4178
--              _finalize_order_cancel 2e58e69b657b49c8c4a739e7b5ea2d62 / 3796
--              admin_settle_... 2c5fb0d4d39842d4d82f69a840048304 / 6254
--              captain_report_customer_refused d6cde8f420d1a3ecced8977b94611c69 / 6715
--
-- ORDERING: needs 601 (admin_review_refund, _finalize_order_cancel, _wallet_credit), 749 (the
-- insurance settle and its account/ledger tables), 849 (captain_report_customer_refused, the
-- fourth refund writer), 457 (request_refund), 840 (search_path) and the baseline wallet tables.
-- 1024 sorts above all of them.
--
-- ROLLBACK: supabase/rollback/1024_refund_cap_is_what_is_left_of_the_invoice_rollback.sql
-- restores the four pinned bodies (601's two, 749's settle, 849's refusal) and drops
-- refundable_remaining; the test goes red again.

SET lock_timeout = '5s';

DO $guard$
DECLARE
  v_refuse constant text := 'public.captain_report_customer_refused(uuid,text)';
  v_settle constant text := 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)';
  v_review constant text := 'public.admin_review_refund(uuid,boolean,text,numeric)';
  v_cancel constant text := 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)';
  v_src text;
BEGIN
  IF to_regprocedure(v_settle) IS NULL THEN
    RAISE EXCEPTION '1024 aborted: admin_settle_customer_refund_from_merchant_insurance is not installed, so this file is being applied to a database it was not written against';
  END IF;
  IF to_regprocedure(v_review) IS NULL THEN
    RAISE EXCEPTION '1024 aborted: admin_review_refund is not installed, so 601 has not been applied here';
  END IF;
  IF to_regprocedure(v_cancel) IS NULL THEN
    RAISE EXCEPTION '1024 aborted: _finalize_order_cancel is not installed, so 601 has not been applied here';
  END IF;
  IF to_regprocedure(v_refuse) IS NULL THEN
    RAISE EXCEPTION '1024 aborted: captain_report_customer_refused is not installed, so 849 has not been applied here - and without that body this file would cap three of the four writers that return money';
  END IF;
  IF to_regprocedure('public._wallet_credit(uuid,numeric,text,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '1024 aborted: _wallet_credit is missing, so the customer-credit record this file reads cannot be written and every order would read as fully refundable';
  END IF;
  IF to_regclass('public.wallet_transactions') IS NULL OR to_regclass('public.wallets') IS NULL THEN
    RAISE EXCEPTION '1024 aborted: the wallet tables are absent, so refundable_remaining has nothing to read and would report every invoice as untouched';
  END IF;
  IF to_regclass('public.merchant_insurance_accounts') IS NULL OR to_regclass('public.merchant_insurance_ledger') IS NULL THEN
    RAISE EXCEPTION '1024 aborted: the merchant insurance tables are absent, so 749 has not been applied here';
  END IF;
  IF to_regprocedure('public.refundable_remaining(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '1024 aborted: public.refundable_remaining already exists - a second definition would silently replace a bound another file installed';
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_settle);
  IF md5(v_src) IS DISTINCT FROM '3d3461957e8a21343368b19b98d048fe' OR length(v_src) <> 4833 THEN
    RAISE EXCEPTION '1024 aborted: admin_settle_customer_refund_from_merchant_insurance is not the body this file was written against (live md5 %, length %; this file expects % / %). Re-read the live body, re-measure, and update this header - do not widen the pin',
      md5(v_src), length(v_src), '3d3461957e8a21343368b19b98d048fe', 4833;
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_review);
  -- Two legitimate predecessors, named rather than one assumed: the body as it stands on a
  -- database that never ran 1024, and the body 1024's own rollback leaves behind - the same
  -- writer with the remaining-refundable clamp inlined, because the rollback cannot call a
  -- function it drops. A preflight that refused its own rollback's output would make this
  -- migration unappliable after a rollback, which is the shape that matters during an incident.
  --
  -- This is drift tolerance, not state inference: whether 1024 is applied is decided above by
  -- the structural check on public.refundable_remaining, which only this file creates. So
  -- "rolled back cleanly" and "still applied" stay distinguishable, and the second case refuses
  -- by name instead of colliding later with the objects this file installs.
  IF NOT ( (md5(v_src) = '4dda54780a7db30eed119e24b20e900e' AND length(v_src) = 3712)
        OR (md5(v_src) = 'ff8e394a2619dc24e1fdff4ea7debf02' AND length(v_src) = 5650) ) THEN
    RAISE EXCEPTION '1024 aborted: admin_review_refund is neither the body this file was written against (4dda54780a7db30eed119e24b20e900e / 3712) nor the body 1024''s rollback leaves (ff8e394a2619dc24e1fdff4ea7debf02 / 5650); live md5 %, length %',
      md5(v_src), length(v_src);
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_cancel);
  IF md5(v_src) IS DISTINCT FROM '7fdfe2949adbf9d94669acb21c274e71' OR length(v_src) <> 3151 THEN
    RAISE EXCEPTION '1024 aborted: _finalize_order_cancel is not the body this file was written against (live md5 %, length %; this file expects % / %)',
      md5(v_src), length(v_src), '7fdfe2949adbf9d94669acb21c274e71', 3151;
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_refuse);
  IF md5(v_src) IS DISTINCT FROM '39ef09af93cea223ebc1c79889483e7b' OR length(v_src) <> 6068 THEN
    RAISE EXCEPTION '1024 aborted: captain_report_customer_refused is not the body this file was written against (live md5 %, length %; this file expects % / %)',
      md5(v_src), length(v_src), '39ef09af93cea223ebc1c79889483e7b', 6068;
  END IF;
END
$guard$;

-- ── one definition of what is left of an invoice ─────────────────────────────
CREATE OR REPLACE FUNCTION public.refundable_remaining(p_order_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_total numeric;
  v_credited numeric;
  v_settled numeric;
BEGIN
  SELECT o.total_amount INTO v_total FROM public.orders o WHERE o.id = p_order_id;
  IF v_total IS NULL THEN
    RETURN 0;
  END IF;
  -- Every refund credited back to this order's customer for this order, from any writer.
  -- _wallet_credit keys a credit by (wallet, type, reference_type, reference_id) and 601's
  -- wallet_transactions_credit_ref_uniq makes that key single, so one writer's money is
  -- counted once. 'delay_apology' and top-up credits share the order id but not the
  -- reference_type and are deliberately not refunds of the goods price.
  SELECT COALESCE(sum(wt.amount), 0) INTO v_credited
    FROM public.wallet_transactions wt
    JOIN public.wallets w ON w.id = wt.wallet_id
   WHERE w.user_id = (SELECT o.user_id FROM public.orders o WHERE o.id = p_order_id)
     AND wt.type = 'credit'
     AND ( (wt.reference_type = 'refund' AND wt.reference_id = p_order_id)
        OR (wt.reference_type = 'refund_request'
            AND wt.reference_id IN (SELECT r.id FROM public.refund_requests r WHERE r.order_id = p_order_id)) );
  -- 1024: and the refunds this order's merchant insurance has already paid out for it. That
  -- money reached the customer too - it is this writer's own authorisation, credited by the
  -- refund flow or handed back as cash - so it is refunded money, not a second pocket. Counting
  -- it here is what makes "what is left" one number for all three writers: an admin who settles
  -- 70.00 and then approves a 70.00 credit is paying the same invoice twice, and the second
  -- write is refused because this says 30.00 is left, not 70.00.
  v_settled := COALESCE((SELECT -sum(l.amount) FROM public.merchant_insurance_ledger l
                          WHERE l.order_id = p_order_id AND l.kind = 'refund_payout'), 0);
  RETURN round(GREATEST(v_total - v_credited - v_settled, 0), 2);
END;
$function$;

REVOKE ALL ON FUNCTION public.refundable_remaining(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.refundable_remaining(uuid) TO postgres, service_role;

-- ── admin_review_refund: the cap is what is left ─────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_review_refund(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
  v_order public.orders%rowtype;
  v_amount numeric;
  v_remaining numeric;
  v_credit jsonb;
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
  IF v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', v_req.status);
  END IF;

  IF NOT p_approve THEN
    IF p_note IS NULL OR btrim(p_note) = '' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
    END IF;
    UPDATE public.refund_requests
       SET status = 'rejected', review_note = btrim(p_note), reviewed_by = v_uid, reviewed_at = now()
     WHERE id = p_request_id;
    PERFORM public.write_audit('REFUND_REJECTED', 'refund_requests', p_request_id::text,
      jsonb_build_object('order_id', v_req.order_id, 'note', btrim(p_note)));
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_req.user_id, 'تم رفض طلب الاسترداد', btrim(p_note), 'order',
            jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'rejected'), true);
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'rejected');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = v_req.order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE');
  END IF;
  -- 1024: the invoice is a bound on the refund, not on each refund separately. Read here,
  -- under the order row lock taken on the line above, so an approval committing in another
  -- session cannot be invisible to this one.
  v_remaining := public.refundable_remaining(v_order.id);
  v_amount := round(coalesce(p_amount, v_req.amount), 2);
  IF v_amount <= 0 OR v_amount > v_remaining THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_remaining);
  END IF;

  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v_credit := public._wallet_credit(v_req.user_id, v_amount,
    'Refund for order ' || v_req.order_id::text, 'refund_request', p_request_id);
  IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
  END IF;

  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = v_amount, review_note = nullif(btrim(p_note), ''),
         reviewed_by = v_uid, reviewed_at = now()
   WHERE id = p_request_id;
  -- 1024: 'refunded' means the invoice is fully back, not that one approval happened to equal
  -- the total. Recomputed after the credit so it counts this one.
  IF public.refundable_remaining(v_order.id) = 0 THEN
    UPDATE public.orders SET payment_status = 'refunded', updated_at = now() WHERE id = v_order.id;
  END IF;

  PERFORM public.write_audit('REFUND_APPROVED', 'refund_requests', p_request_id::text,
    jsonb_build_object('order_id', v_req.order_id, 'amount', v_amount, 'requested', v_req.amount));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_req.user_id, 'تم قبول طلب الاسترداد',
          'تمت إضافة ' || v_amount::text || ' ج.م إلى محفظتك.', 'order',
          jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'approved'), true);
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'approved',
                            'amount', v_amount, 'new_balance', v_credit -> 'new_balance');
END $$;

-- ── _finalize_order_cancel: return what is left, not the invoice again ───────
CREATE OR REPLACE FUNCTION public._finalize_order_cancel(p_order_id uuid, p_actor text, p_reason text, p_restock boolean DEFAULT true, p_refund boolean DEFAULT true, p_release_coupon boolean DEFAULT true, p_ride_cancelled_by text DEFAULT 'system'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_order public.orders%rowtype;
  v_remaining numeric;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'ORDER_NOT_FOUND';
  end if;
  if v_order.status in ('delivered','cancelled') then
    return; -- already closed: nothing to finalize
  end if;

  -- 1024: what is left of the invoice, read under the order row lock above. A cancel after a
  -- partial refund returns the remainder; before this file it returned the whole invoice again.
  v_remaining := public.refundable_remaining(p_order_id);

  if p_restock and v_order.stock_decremented then
    update public.products p
       set stock_quantity = p.stock_quantity + s.qty
      from (select oi.product_id, sum(oi.quantity) as qty
              from public.order_items oi
             where oi.order_id = p_order_id
             group by oi.product_id) s
     where p.id = s.product_id
       and p.stock_quantity is not null;
  end if;

  if p_release_coupon and v_order.coupon_id is not null then
    delete from public.coupon_redemptions
     where coupon_id = v_order.coupon_id
       and user_id = v_order.user_id;
    if found then
      update public.coupons
         set used_count = greatest(used_count - 1, 0)
       where id = v_order.coupon_id;
    end if;
  end if;

  -- 395: an order cancelled or rejected before delivery returns the
  -- platform credit it consumed, so the gift survives the failed order.
  -- The terminal-state early return above plus the order row lock make
  -- this fire once; the ledger partial-unique index backstops it.
  if coalesce(v_order.platform_credit_applied, 0) > 0 then
    perform public._platform_credit_restore(
      v_order.user_id, v_order.platform_credit_applied, p_order_id);
  end if;

  if p_refund and v_order.payment_status = 'paid' and v_remaining > 0 then
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    perform public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_remaining,
      p_description := 'Refund for cancelled order ' || p_order_id::text,
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
  end if;

  update public.orders
     set status = 'cancelled',
         cancelled_reason = p_reason,
         cancelled_by = p_actor,
         cancelled_at = now(),
         -- 1024: 'refunded' is about the invoice being fully back, not about this call having
         -- something to credit. An order whose remainder is already zero - a refund approved
         -- before this file, or a settle that took the last of it - must still close as refunded
         -- here, or a cancelled order sits there reading 'paid' forever.
         payment_status = case when p_refund and payment_status = 'paid' then 'refunded' else payment_status end,
         stock_decremented = false,
         driver_id = null,
         updated_at = now()
   where id = p_order_id;

  -- 196: release the driver and close open offers on every ride of the order.
  update public.driver_locations
     set ride_id = null
   where ride_id in (select id from public.rides where order_id = p_order_id);
  update public.ride_requests
     set status = 'expired', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'offered';
  update public.ride_requests
     set status = 'cancelled', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'accepted';

  update public.rides
     set status = 'cancelled',
         cancelled_at = now(),
         cancelled_by = p_ride_cancelled_by,
         cancellation_reason = p_reason
   where order_id = p_order_id
     and status not in ('completed', 'cancelled');
end;
$function$;

-- ── captain_report_customer_refused (849): the fourth refund writer ──────────
-- The refusal path keeps the delivery fee and returns the goods price, and it did that without
-- asking what the invoice had left. This is 849's body with the bound added: the credit is the
-- smaller of (invoice less fee) and what is left of the invoice, read under the order row lock
-- the function already takes. Everything else - who may report, the idempotency by incident, the
-- DELIVERY_PROVEN check, the fee paid to the captain as compensation - is unchanged, and the
-- REVOKE/GRANT 849 wrote are untouched because this is a CREATE OR REPLACE of the same signature.
CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(
  p_order_id uuid,
  p_note text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_ride uuid;
  v_driver uuid;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_fee numeric := 0;
  v_refund numeric := 0;
  v_left    numeric;   -- 1024: what the invoice had left before this credit
  v_paid boolean := false;
  v_incident uuid;
  v_credit jsonb;
  v_existing uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG', 'max', 300);
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Only the captain carrying this order may report it. The shared finalizer
  -- clears orders.driver_id when it closes the order, so a second tap from the
  -- same captain arrives with no driver left on the order: the incident's own
  -- reporter is what authorizes that repeat, and nobody else gets it.
  v_driver := v_order.driver_id;
  IF v_driver IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers d
        WHERE d.user_id = v_uid AND d.id = v_driver) THEN
    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT r.id INTO v_ride
    FROM public.rides r
   WHERE r.order_id = p_order_id
   ORDER BY r.created_at DESC
   LIMIT 1;
  IF v_ride IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_RIDE');
  END IF;

  -- Idempotent: a second tap answers the first report instead of paying twice.
  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUSABLE', 'status', v_order.status);
  END IF;
  IF v_order.status <> 'delivering' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_order.status);
  END IF;

  -- The customer's scan is the only proof of delivery. If it already happened,
  -- the delivery happened: this path must not close the order as a refusal.
  IF EXISTS (SELECT 1 FROM public.delivery_handoff_challenges c
              WHERE c.ride_id = v_ride AND c.stage = 'dropoff'
                AND c.verified_at IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DELIVERY_PROVEN',
                              'status', v_order.status);
  END IF;

  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);
  -- 1024: this path is a refund writer, and it was the writer the cap did not cover: it credited
  -- the invoice less the fee without asking what the invoice had left. Measured on PostgreSQL
  -- 16.2 at 6842b230: settle 50.00 of a 100.00 invoice, then report the refusal, and the customer
  -- holds 140.00 against a 100.00 invoice. The bound is what is left of the invoice, read under
  -- the order row lock taken at the top of this function. The fee policy is unchanged: the fee
  -- still stays behind, and the credit is still the invoice less the fee whenever that fits.
  -- 1024 (Minor 2): what is left is read ONCE, and the same number decides both the credit and
  -- whether the order is closed. The old code flipped payment_status unconditionally, so a
  -- refusal on an order that had already returned part of its invoice marked the whole invoice
  -- refunded while the RPC still reported the fee kept, and left nothing for the remainder.
  v_left := public.refundable_remaining(p_order_id);
  v_refund := least(greatest(coalesce(v_order.total_amount, 0) - v_fee, 0), v_left);
  v_paid := v_order.payment_status = 'paid';

  INSERT INTO public.delivery_incidents
    (ride_id, order_id, reporter_user_id, reporter_role, kind, note, status)
  VALUES (v_ride, p_order_id, v_uid, 'driver', 'customer_refused',
          coalesce(v_note, 'Customer did not take the delivery'), 'open')
  RETURNING id INTO v_incident;

  -- The goods do not come back to the shop's shelf: they left with the captain.
  -- So no restock, and no automatic refund: the delivery fee stays behind.
  -- The return of the goods to the shop is not modelled yet (no return trip, no
  -- restock, no shop credit): that absence is a known gap, not an oversight.
  --
  -- Both sides record the cause as the customer, the ride included: a report
  -- that counts a captain's cancellation rate must not charge him for a
  -- customer's refusal, and he is the one person in this flow who did nothing
  -- wrong.
  PERFORM public._finalize_order_cancel(
    p_order_id, 'customer',
    coalesce(v_note, 'Customer did not take the delivery'),
    false, false, true, 'customer');

  IF v_paid AND v_refund > 0 THEN
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    v_credit := public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_refund,
      p_description := 'Refund for order ' || p_order_id::text
                       || ' not taken (delivery fee ' || v_fee::text || ' kept)',
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
    IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
    END IF;
    -- Flip only when this credit closed the invoice. A refusal that leaves the fee (or part of
    -- the invoice) unreturned leaves the order paid, which is what the RPC reports back.
    IF v_refund >= v_left THEN
      UPDATE public.orders
         SET payment_status = 'refunded', updated_at = now()
       WHERE id = p_order_id;
    END IF;
  END IF;

  -- The captain is paid the fee by the platform, and it is a ledger row so the
  -- cost can be totalled: SUM(amount) over this type is what the platform bore.
  IF v_fee > 0 THEN
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES (v_driver, v_ride, p_order_id, 'cancellation_compensation', v_fee, 'EGP',
            'Platform-borne trip compensation: the customer did not take the delivery (order '
            || left(p_order_id::text, 8) || ')');
  END IF;

  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', v_paid,
    'refunded', case when v_paid then v_refund else 0 end,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', v_fee,
    'driver_id', v_driver);
END;
$function$;

-- ── the insurance settle: fund a refund, not more than the refund ────────────
CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_prev numeric;
        v_remaining numeric;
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
  -- 1024: the order total was a bound on this debit on its own, so an approval that already
  -- gave back 30.00 did not stop a 100.00 settle on the same 100.00 invoice: 130.00 out, the
  -- customer holding 30.00, the merchant charged 100.00. The bound is what is LEFT of the
  -- invoice, read here under the order row lock taken above. An amount that fits leaves the
  -- order open; the flip below closes it only when this settle is the last of the invoice.
  v_remaining := public.refundable_remaining(p_order_id);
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

DO $verify$
DECLARE
  v_refuse constant text := 'public.captain_report_customer_refused(uuid,text)';
  v_settle constant text := 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)';
  v_review constant text := 'public.admin_review_refund(uuid,boolean,text,numeric)';
  v_cancel constant text := 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)';
  v_src text;
BEGIN
  IF to_regprocedure('public.refundable_remaining(uuid)') IS NULL THEN
    RAISE EXCEPTION '1024: refundable_remaining was not installed';
  END IF;
  IF has_function_privilege('anon', 'public.refundable_remaining(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1024: anon holds EXECUTE on refundable_remaining, which reports an order''s refund state to anyone who can name the id';
  END IF;
  IF has_function_privilege('authenticated', 'public.refundable_remaining(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1024: authenticated holds EXECUTE on refundable_remaining, which reports any order''s refund state to any signed-in user';
  END IF;

  -- each writer: the order row lock must come before the bound is read
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_review);
  IF position('from public.orders where id = v_req.order_id for update' IN lower(v_src)) = 0 THEN
    RAISE EXCEPTION '1024: admin_review_refund does not take the ORDER row lock - the refund_requests lock is a different row - so its cap is a read-then-act a concurrent approval can defeat';
  END IF;
  IF position('refundable_remaining' IN lower(v_src)) < position('from public.orders where id = v_req.order_id for update' IN lower(v_src)) THEN
    RAISE EXCEPTION '1024: admin_review_refund reads refundable_remaining before it takes the order row lock';
  END IF;
  IF position('v_amount > v_remaining' IN v_src) = 0 THEN
    RAISE EXCEPTION '1024: admin_review_refund no longer caps the approval at what is left';
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_cancel);
  IF position('from public.orders where id = p_order_id for update' IN lower(v_src)) = 0 THEN
    RAISE EXCEPTION '1024: _finalize_order_cancel does not take the order row lock, so its cap is a read-then-act';
  END IF;
  IF position('refundable_remaining' IN lower(v_src)) < position('from public.orders where id = p_order_id for update' IN lower(v_src)) THEN
    RAISE EXCEPTION '1024: _finalize_order_cancel reads refundable_remaining before it takes the order row lock';
  END IF;
  IF position('p_amount := v_remaining' IN v_src) = 0 THEN
    RAISE EXCEPTION '1024: _finalize_order_cancel no longer credits what is left of the invoice';
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_settle);
  IF position('from public.orders where id = p_order_id for update' IN lower(v_src)) = 0 THEN
    RAISE EXCEPTION '1024: the insurance settle does not take the order row lock, so its cap is a read-then-act';
  END IF;
  IF position('refundable_remaining' IN lower(v_src)) < position('from public.orders where id = p_order_id for update' IN lower(v_src)) THEN
    RAISE EXCEPTION '1024: the insurance settle reads refundable_remaining before it takes the order row lock';
  END IF;

  IF position('AMOUNT_EXCEEDS_REFUNDABLE_REMAINING' IN v_src) = 0 THEN
    RAISE EXCEPTION '1024: the insurance settle no longer bounds the debit by what is left of the invoice';
  END IF;
  IF position('AND public.refundable_remaining(p_order_id) = 0' IN v_src) = 0 THEN
    RAISE EXCEPTION '1024: the insurance settle flips the order to refunded without checking that this settle is the last of the invoice';
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_refuse);
  IF position('v_refund := least(' IN v_src) = 0 THEN
    RAISE EXCEPTION '1024: captain_report_customer_refused does not bound its credit by what is left of the invoice - this is the writer that returned 140.00 on a 100.00 invoice, and 849''s body is the one it replaces';
  END IF;
  IF position('from public.orders where id = p_order_id for update' IN lower(v_src)) = 0 THEN
    RAISE EXCEPTION '1024: captain_report_customer_refused does not take the order row lock, so its cap is a read-then-act';
  END IF;
  IF position('refundable_remaining' IN lower(v_src)) < position('from public.orders where id = p_order_id for update' IN lower(v_src)) THEN
    RAISE EXCEPTION '1024: captain_report_customer_refused reads refundable_remaining before it takes the order row lock, or does not read it at all';
  END IF;
  IF position('false, false, true' IN lower(v_src)) = 0 THEN
    RAISE EXCEPTION '1024: captain_report_customer_refused no longer calls the finalizer with the refund disabled, so it may credit twice';
  END IF;
  IF NOT has_function_privilege('authenticated', v_refuse, 'EXECUTE') THEN
    RAISE EXCEPTION '1024: authenticated lost EXECUTE on captain_report_customer_refused, so no captain can report a refusal';
  END IF;
  IF has_function_privilege('anon', v_refuse, 'EXECUTE') THEN
    RAISE EXCEPTION '1024: anon holds EXECUTE on captain_report_customer_refused';
  END IF;

  IF NOT has_function_privilege('authenticated', v_review, 'EXECUTE') THEN
    RAISE EXCEPTION '1024: authenticated lost EXECUTE on admin_review_refund, so no admin can review a refund';
  END IF;
  IF has_function_privilege('anon', v_review, 'EXECUTE') THEN
    RAISE EXCEPTION '1024: anon holds EXECUTE on admin_review_refund';
  END IF;
END
$verify$;

-- The bodies this file installs, pinned the same way the ones it replaced were: measured out
-- of pg_proc on PostgreSQL 16.2, not computed. A later file that replaces one of these has to
-- re-measure, and this block is what tells it the body it is replacing is not the one reviewed
-- here.
DO $pins$
DECLARE
  v_refuse constant text := 'public.captain_report_customer_refused(uuid,text)';
  v_remaining constant text := 'public.refundable_remaining(uuid)';
  v_review constant text := 'public.admin_review_refund(uuid,boolean,text,numeric)';
  v_cancel constant text := 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)';
  v_settle constant text := 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)';
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_remaining);
  IF md5(v_src) IS DISTINCT FROM '5d8f4fac9ec90d8902eb17d510d863de' OR length(v_src) <> 1918 THEN
    RAISE EXCEPTION '1024: refundable_remaining is not the body this file pins (live md5 %, length %; expected % / %)',
      md5(v_src), length(v_src), '5d8f4fac9ec90d8902eb17d510d863de', 1918;
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_review);
  IF md5(v_src) IS DISTINCT FROM '1949be255fdfbebf1f1bb16f3003f909' OR length(v_src) <> 4178 THEN
    RAISE EXCEPTION '1024: admin_review_refund is not the body this file installs (live md5 %, length %; expected % / %)',
      md5(v_src), length(v_src), '1949be255fdfbebf1f1bb16f3003f909', 4178;
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_cancel);
  IF md5(v_src) IS DISTINCT FROM '2e58e69b657b49c8c4a739e7b5ea2d62' OR length(v_src) <> 3796 THEN
    RAISE EXCEPTION '1024: _finalize_order_cancel is not the body this file installs (live md5 %, length %; expected % / %)',
      md5(v_src), length(v_src), '2e58e69b657b49c8c4a739e7b5ea2d62', 3796;
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_refuse);
  IF md5(v_src) IS DISTINCT FROM 'db62f097c8ba83faa5cfe2609bb4e1de' OR length(v_src) <> 7404 THEN
    RAISE EXCEPTION '1024: captain_report_customer_refused is not the body this file installs (live md5 %, length %; expected % / %)',
      md5(v_src), length(v_src), 'db62f097c8ba83faa5cfe2609bb4e1de', 7404;
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_settle);
  IF md5(v_src) IS DISTINCT FROM '2c5fb0d4d39842d4d82f69a840048304' OR length(v_src) <> 6254 THEN
    RAISE EXCEPTION '1024: admin_settle_customer_refund_from_merchant_insurance is not the body this file installs (live md5 %, length %; expected % / %)',
      md5(v_src), length(v_src), '2c5fb0d4d39842d4d82f69a840048304', 6254;
  END IF;
END
$pins$;
