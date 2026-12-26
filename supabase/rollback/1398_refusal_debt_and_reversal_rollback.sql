-- Rollback for 1398: the refusal reason, the customer debt, the order block,
-- the merchant charge, the reversal and the grace-clock change all come out.
--
-- This is the rollback of the re-cut of PR #1814's 1344 (numbers 1398-1401
-- issued 2026-12-15, #1933 comment 7735870210); every pre-image it restores
-- was re-derived at master de235703, dual-sourced against production.
--
-- FOUR THINGS THIS FILE DELIBERATELY DOES, because the first version of its
-- ancestor did not and reviews found all of them.
--
-- 1. IT CANCELS THE REFUSAL CHARGE IN THE MONEY, NOT ONLY IN THE RULE.
--    Leaving the charge in the balance would leave it negative for fees that
--    no longer mean anything, and the restored lock state, which knows
--    nothing about them, would lock a shop over a charge nobody can dispute
--    any more. The wallet ledger is append-only (533), so the rows are not
--    deleted. Each affected merchant gets one 'adjust' row that cancels the
--    net of the refusal rows, posted through the restored pre-1398
--    _mwallet_post, which recomputes the grace clock from the new balance
--    by 1354's rule. ORDER: the cancelling rows post AFTER this file has
--    restored the pre-1398 bodies, so the post lands on the restored clock,
--    not 1398's. IDEMPOTENT: the amount still to cancel is the net of the
--    refusal rows plus the cancelling rows an earlier run registered in
--    public._1398_cancellation_rows; a second run finds zero and posts
--    nothing. RE-APPLY: the 1398 migration reverses these cancelling rows
--    itself (its re-apply block, reason '1398 reapply:'), so a rollback
--    followed by a re-apply leaves the ledger arithmetic as it was before
--    the rollback. CONSEQUENCE THAT OUTLIVES THE ROLLBACK: after it runs,
--    the kind check on public.merchant_commission_ledger still accepts the
--    refusal kinds that have rows, which nothing can create any more. Rows
--    cannot be deleted, so the check cannot be narrowed below what is
--    stored.
--
-- 2. IT DOES NOT REFUSE TO RUN BECAUSE A CUSTOMER OWES MONEY.
--    customer_delivery_debts rows are real facts: a customer who owes the
--    platform the delivery fee. Dropping the table would destroy them, and
--    raising an error would make a rollback impossible on a live system.
--    The debt table and its two receipt triggers stay: confirmed receipts
--    still close existing open debts, and settled debts still refuse
--    duplicate payment. New debt creation, checkout enforcement, and the
--    debt collector come out.
--
-- 3. IT DROPS ONLY WHAT 1398 ADDED, AND PROVES IT LEFT THE OTHER ROUTES
--    ALONE. 1398 never wrote the two-argument or boolean refusal bodies; it
--    spliced their repeat-tap flags and added a four-argument wrapper. This
--    rollback pins both bodies at the post-images 1398 wrote, inverts those
--    splices back to the bodies 1386 leaves (pinned both ends), drops the
--    wrapper and its helpers at their pinned post-images, and restores
--    _mwallet_post and _merchant_lock_state to the composed bodies the
--    chain left at de235703 (533+749+1320+1354 and 533+1354). What it
--    deliberately KEEPS: _order_refund_credited's remainder branch and
--    public._1398_refusal_refund_remainders. Refund credits are
--    append-only; removing their reader would reopen refunded money to a
--    second refund. Rolling that branch back is 1401's rollback's inverse
--    territory, and even that stops at 1398's branch. The incident
--    columns 1398 added stay too - the reason, the dispute marks, the
--    hold flag and refusal_rejected_at - because they are the record on
--    rows that outlive this file, and this rollback drops no column of
--    delivery_incidents. Keeping the marker is load-bearing: a rejected
--    refusal stays status='rejected' under this rollback (the reject
--    door is dropped, and the status check is left widened while such
--    rows exist), but a rejection ordinary resolution already washed to
--    'resolved' is named only by its marker. Dropping the column would
--    lose that judgment, and a later re-apply would read the washed row
--    as never judged - payable and stampable again. Kept, the marker
--    makes terminality survive rollback and re-apply alike.
--
--    KNOWN GAP THIS ROLLBACK RETURNS TO, stated rather than hidden: after
--    it runs, a door refusal records its fee collection with no reason
--    code, so nothing decides who pays and nothing creates the customer's
--    debt or the merchant's charge. That is exactly the state 1338+1386
--    leave, which is the state this file was applied to, and it is why the
--    debt table and its receipt triggers stay. A held fee released before
--    the rollback stays paid; an unreleased held flag stays on its
--    incident with no door left to release it - the notice at the end
--    counts them so the return to that gap is a number, not a surprise.
--
-- 4. IT REFUSES TO RUN WHILE THE LATER FILES OF ITS OWN SERIES ARE LIVE.
--    1399's pay_my_delivery_debt COLLECTS the debt 1398's block makes mean
--    something; rolling 1398 back with 1399 live would leave a customer
--    able to pay a fee that no longer blocks anything. 1400's hold trigger
--    writes the flag whose release door this file drops. 1401's helper
--    counts through the remainder table this file keeps, at a post-image
--    this file does not own. The series rolls back in reverse: 1401, 1400,
--    1399, then this file.
--
-- No BEGIN/COMMIT: the applier wraps a rollback in its own transaction.

DO $rb1398_guard$
BEGIN
  IF to_regprocedure('public.pay_my_delivery_debt(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '1398 rollback: pay_my_delivery_debt (1399) still exists. Roll 1399 back first, then 1398; a live collector on a removed block debits customers for a fee nobody is tracking.';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgname = 'trg_hold_refusal_fee_unrecorded'
                AND tgrelid = 'public.delivery_incidents'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1398 rollback: the unrecorded-refusal hold trigger (1400) still exists. Roll 1400 back first, then 1398; the trigger writes a flag whose release door this file drops.';
  END IF;
  IF (SELECT md5(rtrim(p.prosrc, E'\n')) FROM pg_proc p
       WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure)
       IS NOT DISTINCT FROM '81d39449f0fd6656fa1ed3dd7ea1c0cf' THEN
    RAISE EXCEPTION '1398 rollback: _order_refund_credited is at 1401''s post-image. Roll 1401 back first, then 1398.';
  END IF;
END
$rb1398_guard$;

DROP TRIGGER IF EXISTS trg_orders_refuse_while_indebted ON public.orders;
DROP TRIGGER IF EXISTS trg_capture_customer_refusal_debt ON public.orders;
-- Do not unplug the receipt triggers from the debt rows this rollback keeps.
-- The receipt table is the durable evidence; recording or updating a
-- confirmed receipt during rollback still reconciles that debt, or rejects
-- a second payment.
DO $receipt1398$
BEGIN
  IF to_regclass('public.customer_delivery_debts') IS NOT NULL AND (
    to_regprocedure('public._void_debt_on_direct_confirm()') IS NULL OR
    (SELECT count(*) FROM pg_trigger
      WHERE tgrelid = 'public.order_direct_payments'::regclass
        AND tgfoid = to_regprocedure('public._void_debt_on_direct_confirm()')
        AND tgname IN ('trg_void_debt_on_direct_confirm', 'trg_void_debt_on_direct_confirm_insert')
        AND tgenabled IN ('O', 'A') AND NOT tgisinternal) <> 2
  ) THEN
    RAISE EXCEPTION '1398 rollback: confirmed-receipt reconciliation or duplicate-payment protection is missing; refusing to leave retained debt rows unprotected';
  END IF;
END
$receipt1398$;
DROP FUNCTION IF EXISTS public._refusal_fee_at_door(uuid, uuid);
DROP FUNCTION IF EXISTS public.admin_release_held_refusal_fee(uuid);
DROP FUNCTION IF EXISTS public.get_my_order_block();
DROP FUNCTION IF EXISTS public.admin_settle_customer_debt(uuid, text, text, uuid);
DROP FUNCTION IF EXISTS public.admin_write_off_customer_debt(uuid, text);
DROP FUNCTION IF EXISTS public.admin_reject_customer_refusal(uuid, text);
DROP FUNCTION IF EXISTS public.merchant_refusal_charges(integer);
DROP FUNCTION IF EXISTS public.merchant_dispute_refusal_fee(uuid, text);
DROP FUNCTION IF EXISTS public.admin_list_disputed_refusal_fees(integer);
DROP FUNCTION IF EXISTS public.admin_list_reason_less_refusals(integer);
DROP FUNCTION IF EXISTS public._orders_refuse_while_indebted();
DROP FUNCTION IF EXISTS public._capture_customer_refusal_debt();

-- The captain bodies: pin what 1398 wrote, invert its flag splices, and
-- drop the wrapper and helpers at their pinned post-images, so a route
-- another migration has since replaced is not dropped under the wrong name.
DO $rb1398_capdrop$
DECLARE
  v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '1bf4b797d88581a5e734a7aaac22ede1' OR v_len IS DISTINCT FROM 8255 THEN
    RAISE EXCEPTION '1398 rollback: the four-argument report is % / %, not the body 1398 wrote (8255/1bf4b797d88581a5e734a7aaac22ede1); refusing to drop it', v_len, v_md5;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public._merchant_fault_refund(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'd9728b0822971448c23a1019ec9e8137' OR v_len IS DISTINCT FROM 4581 THEN
    RAISE EXCEPTION '1398 rollback: the merchant-fault door is % / %, not the body 1398 wrote (4581/d9728b0822971448c23a1019ec9e8137); refusing to drop it', v_len, v_md5;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public._refusal_reason_effects(uuid)'::regprocedure;
  -- TWO BODIES ARE LEGITIMATE HERE, and both are pinned: the body 1398 wrote, and the body 1426
  -- leaves in its place. 1426 adds one statement - a FOR UPDATE on the customer's users row, before the
  -- debt insert - so the function it hands to a later rollback is 1426's, not 1398's, and a guard that
  -- accepted only 1398's would make this rollback unrunnable the moment 1426 lands. Accepting both and
  -- dropping the function is still the right reverse: this rollback removes the function entirely, and
  -- which of the two bodies is standing at the time does not change what has to go.
  IF NOT ((v_md5 = '0247caa529d5c735a3220ad0b2ee6c72' AND v_len = 9098)
       OR (v_md5 = 'a6512876e38035ae2ae0d4c6138b51e8' AND v_len = 9169)) THEN
    RAISE EXCEPTION '1398 rollback: the shared reason effects are % / %, neither the body 1398 wrote (9098/0247caa529d5c735a3220ad0b2ee6c72) nor the body 1426 leaves in its place (9169/a6512876e38035ae2ae0d4c6138b51e8); refusing to drop them', v_len, v_md5;
  END IF;
  DROP FUNCTION public.captain_report_customer_refused(uuid, text, text, boolean);
  DROP FUNCTION public._merchant_fault_refund(uuid);
  DROP FUNCTION public._refusal_reason_effects(uuid);
END
$rb1398_capdrop$;
DROP FUNCTION IF EXISTS public.owner_set_refusal_arrival_gate(boolean,text);
-- No live rollback RPC reads this setting. Retain the private owner decision
-- so reapply cannot silently turn a gate that was enabled back off.

DO $rb1398_cap2$
DECLARE
  v_src text; v_def text; v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1398 rollback: public.captain_report_customer_refused(uuid,text) is missing; the body this rollback restores around is gone';
  END IF;
  IF length(v_src) = 9372 AND md5(v_src) = '6bb2e67ee1b0c146ae5e3008d3c33d71' THEN
    RAISE NOTICE '1398 rollback: public.captain_report_customer_refused(uuid,text) is already at its pre-1398 body';
    RETURN;
  END IF;
  IF length(v_src) IS DISTINCT FROM 10428 OR md5(v_src) IS DISTINCT FROM 'f67d8ab62a0c1a86d520b931ba199d6e' THEN
    RAISE EXCEPTION '1398 rollback: public.captain_report_customer_refused(uuid,text) is % / %, neither the body 1398 wrote (10428/f67d8ab62a0c1a86d520b931ba199d6e) nor the body it replaced (9372/6bb2e67ee1b0c146ae5e3008d3c33d71); refusing to roll back around a body this file did not write', length(v_src), md5(v_src);
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $n1$                              'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                              'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n1$, ''))) <> length($n1$                              'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                              'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n1$) THEN
    RAISE EXCEPTION '1398 rollback: span 1 of public.captain_report_customer_refused(uuid,text) does not appear exactly once - body drifted';
  END IF;
  v_def := replace(v_def, $n1$                              'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                              'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n1$, $o1$                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o1$);
  IF (length(v_def) - length(replace(v_def, $n2$                                'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                                'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n2$, ''))) <> length($n2$                                'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                                'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n2$) THEN
    RAISE EXCEPTION '1398 rollback: span 2 of public.captain_report_customer_refused(uuid,text) does not appear exactly once - body drifted';
  END IF;
  v_def := replace(v_def, $n2$                                'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                                'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n2$, $o2$                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o2$);
  EXECUTE v_def;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF length(v_src) IS DISTINCT FROM 9372 OR md5(v_src) IS DISTINCT FROM '6bb2e67ee1b0c146ae5e3008d3c33d71' THEN
    RAISE EXCEPTION '1398 rollback: public.captain_report_customer_refused(uuid,text) was not restored to its pre-1398 body (found % / %)', length(v_src), md5(v_src);
  END IF;
END
$rb1398_cap2$;

DO $rb1398_cap3$
DECLARE
  v_src text; v_def text; v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1398 rollback: public.captain_report_customer_refused(uuid,text,boolean) is missing; the body this rollback restores around is gone';
  END IF;
  IF length(v_src) = 13733 AND md5(v_src) = 'aac24dd971a60d7588dc4170be6daacf' THEN
    RAISE NOTICE '1398 rollback: public.captain_report_customer_refused(uuid,text,boolean) is already at its pre-1398 body';
    RETURN;
  END IF;
  IF length(v_src) IS DISTINCT FROM 14789 OR md5(v_src) IS DISTINCT FROM '7d4bb7f5fa2750aa0ff1f8be63cae6d7' THEN
    RAISE EXCEPTION '1398 rollback: public.captain_report_customer_refused(uuid,text,boolean) is % / %, neither the body 1398 wrote (14789/7d4bb7f5fa2750aa0ff1f8be63cae6d7) nor the body it replaced (13733/aac24dd971a60d7588dc4170be6daacf); refusing to roll back around a body this file did not write', length(v_src), md5(v_src);
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $n1$                              'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                              'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n1$, ''))) <> length($n1$                              'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                              'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n1$) THEN
    RAISE EXCEPTION '1398 rollback: span 1 of public.captain_report_customer_refused(uuid,text,boolean) does not appear exactly once - body drifted';
  END IF;
  v_def := replace(v_def, $n1$                              'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                              'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                               OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                           WHERE e.order_id = p_order_id
                                             AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n1$, $o1$                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o1$);
  IF (length(v_def) - length(replace(v_def, $n2$                                'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                                'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n2$, ''))) <> length($n2$                                'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                                'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n2$) THEN
    RAISE EXCEPTION '1398 rollback: span 2 of public.captain_report_customer_refused(uuid,text,boolean) does not appear exactly once - body drifted';
  END IF;
  v_def := replace(v_def, $n2$                                'captain_fee_paid', (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),
                                'captain_fee_held', NOT (coalesce(v_existing_collection IN ('collected', 'not_collected'), false)
                                 OR EXISTS (SELECT 1 FROM public.driver_earnings e
                                             WHERE e.order_id = p_order_id
                                               AND e.type IN ('cancellation_compensation', 'refusal_fee'))),$n2$, $o2$                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),$o2$);
  EXECUTE v_def;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF length(v_src) IS DISTINCT FROM 13733 OR md5(v_src) IS DISTINCT FROM 'aac24dd971a60d7588dc4170be6daacf' THEN
    RAISE EXCEPTION '1398 rollback: public.captain_report_customer_refused(uuid,text,boolean) was not restored to its pre-1398 body (found % / %)', length(v_src), md5(v_src);
  END IF;
END
$rb1398_cap3$;

-- _mwallet_post back to the composed pre-1398 body (533 + 749 + 1320 + 1354).
DO $rb1398_mw$
DECLARE
  v_src text; v_def text; v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1398 rollback: public._mwallet_post(uuid,text,numeric,uuid,text,uuid) is missing; the body this rollback restores around is gone';
  END IF;
  IF length(v_src) = 2617 AND md5(v_src) = '1efecabc2a9c4bda00f9a03e1f46a742' THEN
    RAISE NOTICE '1398 rollback: public._mwallet_post(uuid,text,numeric,uuid,text,uuid) is already at its pre-1398 body';
    RETURN;
  END IF;
  IF length(v_src) IS DISTINCT FROM 3580 OR md5(v_src) IS DISTINCT FROM 'c88cd040e989ced7d81183dcc744e01a' THEN
    RAISE EXCEPTION '1398 rollback: public._mwallet_post(uuid,text,numeric,uuid,text,uuid) is % / %, neither the body 1398 wrote (3580/c88cd040e989ced7d81183dcc744e01a) nor the body it replaced (2617/1efecabc2a9c4bda00f9a03e1f46a742); refusing to roll back around a body this file did not write', length(v_src), md5(v_src);
  END IF;
  v_def := pg_get_functiondef('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $n1$    grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL AND (v_cbal < 0 OR (v_cbal = 0 AND COALESCE(v_refusal, 0) = 0)) THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,$n1$, ''))) <> length($n1$    grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL AND (v_cbal < 0 OR (v_cbal = 0 AND COALESCE(v_refusal, 0) = 0)) THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,$n1$) THEN
    RAISE EXCEPTION '1398 rollback: span 1 of public._mwallet_post(uuid,text,numeric,uuid,text,uuid) does not appear exactly once - body drifted';
  END IF;
  v_def := replace(v_def, $n1$    grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL AND (v_cbal < 0 OR (v_cbal = 0 AND COALESCE(v_refusal, 0) = 0)) THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,$n1$, $o1$    grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,$o1$);
  IF (length(v_def) - length(replace(v_def, $n2$  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  -- 1398: what the clock is allowed to see. A refusal fee is a penalty for a
  -- wasted trip, not commission the platform is owed, so the clock reads the
  -- commission-only balance: the raw balance plus the unreversed refusal fees.
  -- 1354's zero semantics are kept on that balance - the clock starts at zero
  -- and clears only above the buffer - with one exception: a balance of zero
  -- that is zero only because a refusal fee is outstanding starts no clock,
  -- because the fee alone must never close a shop.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  v_cbal := v_new + COALESCE(v_refusal, 0);
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL AND (v_cbal < 0 OR (v_cbal = 0 AND COALESCE(v_refusal, 0) = 0)) THEN now()
                            WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$n2$, ''))) <> length($n2$  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  -- 1398: what the clock is allowed to see. A refusal fee is a penalty for a
  -- wasted trip, not commission the platform is owed, so the clock reads the
  -- commission-only balance: the raw balance plus the unreversed refusal fees.
  -- 1354's zero semantics are kept on that balance - the clock starts at zero
  -- and clears only above the buffer - with one exception: a balance of zero
  -- that is zero only because a refusal fee is outstanding starts no clock,
  -- because the fee alone must never close a shop.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  v_cbal := v_new + COALESCE(v_refusal, 0);
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL AND (v_cbal < 0 OR (v_cbal = 0 AND COALESCE(v_refusal, 0) = 0)) THEN now()
                            WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$n2$) THEN
    RAISE EXCEPTION '1398 rollback: span 2 of public._mwallet_post(uuid,text,numeric,uuid,text,uuid) does not appear exactly once - body drifted';
  END IF;
  v_def := replace(v_def, $n2$  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  -- 1398: what the clock is allowed to see. A refusal fee is a penalty for a
  -- wasted trip, not commission the platform is owed, so the clock reads the
  -- commission-only balance: the raw balance plus the unreversed refusal fees.
  -- 1354's zero semantics are kept on that balance - the clock starts at zero
  -- and clears only above the buffer - with one exception: a balance of zero
  -- that is zero only because a refusal fee is outstanding starts no clock,
  -- because the fee alone must never close a shop.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  v_cbal := v_new + COALESCE(v_refusal, 0);
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL AND (v_cbal < 0 OR (v_cbal = 0 AND COALESCE(v_refusal, 0) = 0)) THEN now()
                            WHEN v_cbal > 0 AND v_cbal >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$n2$, $o2$  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,$o2$);
  IF (length(v_def) - length(replace(v_def, $n3$DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;
  v_refusal numeric; v_cbal numeric;$n3$, ''))) <> length($n3$DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;
  v_refusal numeric; v_cbal numeric;$n3$) THEN
    RAISE EXCEPTION '1398 rollback: span 3 of public._mwallet_post(uuid,text,numeric,uuid,text,uuid) does not appear exactly once - body drifted';
  END IF;
  v_def := replace(v_def, $n3$DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;
  v_refusal numeric; v_cbal numeric;$n3$, $o3$DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;$o3$);
  EXECUTE v_def;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure;
  IF length(v_src) IS DISTINCT FROM 2617 OR md5(v_src) IS DISTINCT FROM '1efecabc2a9c4bda00f9a03e1f46a742' THEN
    RAISE EXCEPTION '1398 rollback: public._mwallet_post(uuid,text,numeric,uuid,text,uuid) was not restored to its pre-1398 body (found % / %)', length(v_src), md5(v_src);
  END IF;
END
$rb1398_mw$;
REVOKE ALL ON FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid) FROM PUBLIC, anon, authenticated;

-- _merchant_lock_state back to the body 1354 leaves.
DO $rb1398_lock$
DECLARE
  v_src text; v_def text; v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._merchant_lock_state(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1398 rollback: public._merchant_lock_state(uuid) is missing; the body this rollback restores around is gone';
  END IF;
  IF length(v_src) = 1397 AND md5(v_src) = '373651da47253357489c074eeb3a9b53' THEN
    RAISE NOTICE '1398 rollback: public._merchant_lock_state(uuid) is already at its pre-1398 body';
    RETURN;
  END IF;
  IF length(v_src) IS DISTINCT FROM 2238 OR md5(v_src) IS DISTINCT FROM '4a528018769eb89205156912a24dd42e' THEN
    RAISE EXCEPTION '1398 rollback: public._merchant_lock_state(uuid) is % / %, neither the body 1398 wrote (2238/4a528018769eb89205156912a24dd42e) nor the body it replaced (1397/373651da47253357489c074eeb3a9b53); refusing to roll back around a body this file did not write', length(v_src), md5(v_src);
  END IF;
  v_def := pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, $n1$  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace,
    'episode_start', a.grace_started_at,
    'refusal_fee_debt', COALESCE(v_refusal_debt, 0));$n1$, ''))) <> length($n1$  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace,
    'episode_start', a.grace_started_at,
    'refusal_fee_debt', COALESCE(v_refusal_debt, 0));$n1$) THEN
    RAISE EXCEPTION '1398 rollback: span 1 of public._merchant_lock_state(uuid) does not appear exactly once - body drifted';
  END IF;
  v_def := replace(v_def, $n1$  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace,
    'episode_start', a.grace_started_at,
    'refusal_fee_debt', COALESCE(v_refusal_debt, 0));$n1$, $o1$  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace, 'episode_start', a.grace_started_at);$o1$);
  IF (length(v_def) - length(replace(v_def, $n2$  ELSIF a.balance > 0 THEN
    v_state := 'grace';
  ELSIF a.balance + COALESCE(v_refusal_debt, 0) >= 0 AND COALESCE(v_refusal_debt, 0) > 0 THEN
    v_state := 'grace'; -- zero commission debt never locks; a refusal fee alone is not commission debt$n2$, ''))) <> length($n2$  ELSIF a.balance > 0 THEN
    v_state := 'grace';
  ELSIF a.balance + COALESCE(v_refusal_debt, 0) >= 0 AND COALESCE(v_refusal_debt, 0) > 0 THEN
    v_state := 'grace'; -- zero commission debt never locks; a refusal fee alone is not commission debt$n2$) THEN
    RAISE EXCEPTION '1398 rollback: span 2 of public._merchant_lock_state(uuid) does not appear exactly once - body drifted';
  END IF;
  v_def := replace(v_def, $n2$  ELSIF a.balance > 0 THEN
    v_state := 'grace';
  ELSIF a.balance + COALESCE(v_refusal_debt, 0) >= 0 AND COALESCE(v_refusal_debt, 0) > 0 THEN
    v_state := 'grace'; -- zero commission debt never locks; a refusal fee alone is not commission debt$n2$, $o2$  ELSIF a.balance > 0 THEN
    v_state := 'grace'; -- zero debt never locks, whatever the buffer says$o2$);
  IF (length(v_def) - length(replace(v_def, $n3$  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
  v_refusal_debt numeric;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  -- 1398: refusal fees are a penalty for a wasted trip, not commission owed to the
  -- platform, so they are subtracted from the debt that can lock a shop. Read
  -- before the early return, so a shop with no clock still reports the fee it owes.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal_debt
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  IF a.merchant_id IS NULL OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0,
                              'refusal_fee_debt', COALESCE(v_refusal_debt, 0));
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(GREATEST(-a.balance, 0) - COALESCE(v_refusal_debt, 0), 0);$n3$, ''))) <> length($n3$  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
  v_refusal_debt numeric;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  -- 1398: refusal fees are a penalty for a wasted trip, not commission owed to the
  -- platform, so they are subtracted from the debt that can lock a shop. Read
  -- before the early return, so a shop with no clock still reports the fee it owes.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal_debt
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  IF a.merchant_id IS NULL OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0,
                              'refusal_fee_debt', COALESCE(v_refusal_debt, 0));
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(GREATEST(-a.balance, 0) - COALESCE(v_refusal_debt, 0), 0);$n3$) THEN
    RAISE EXCEPTION '1398 rollback: span 3 of public._merchant_lock_state(uuid) does not appear exactly once - body drifted';
  END IF;
  v_def := replace(v_def, $n3$  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
  v_refusal_debt numeric;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  -- 1398: refusal fees are a penalty for a wasted trip, not commission owed to the
  -- platform, so they are subtracted from the debt that can lock a shop. Read
  -- before the early return, so a shop with no clock still reports the fee it owes.
  SELECT GREATEST(COALESCE(-SUM(l.amount), 0), 0) INTO v_refusal_debt
    FROM public.merchant_commission_ledger l
   WHERE l.merchant_id = p_merchant
     AND l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  IF a.merchant_id IS NULL OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0,
                              'refusal_fee_debt', COALESCE(v_refusal_debt, 0));
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(GREATEST(-a.balance, 0) - COALESCE(v_refusal_debt, 0), 0);$n3$, $o3$  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  IF NOT FOUND OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0);
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(-a.balance, 0);$o3$);
  EXECUTE v_def;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._merchant_lock_state(uuid)'::regprocedure;
  IF length(v_src) IS DISTINCT FROM 1397 OR md5(v_src) IS DISTINCT FROM '373651da47253357489c074eeb3a9b53' THEN
    RAISE EXCEPTION '1398 rollback: public._merchant_lock_state(uuid) was not restored to its pre-1398 body (found % / %)', length(v_src), md5(v_src);
  END IF;
END
$rb1398_lock$;
REVOKE ALL ON FUNCTION public._merchant_lock_state(uuid) FROM PUBLIC, anon, authenticated;

-- Refund credits are append-only. Keep their immutable reference mapping and
-- the cumulative cap's reader so that rollback cannot reopen refunded money:
-- _order_refund_credited stays at 1398's post-image and
-- public._1398_refusal_refund_remainders stays with its rows.

-- ─── the money: refusal charges out, balances rebuilt from what remains ────
DO $rb1398_money$
DECLARE
  v_merchant uuid;
  v_refusal numeric;
  v_rows bigint := 0;
  v_new_id bigint;
  v_kinds text;
  v_debts bigint := 0;
  v_held bigint := 0;
BEGIN
  -- merchant_commission_ledger is append-only (533), so the refusal rows
  -- cannot be removed and are not. Each affected merchant gets one 'adjust'
  -- row that cancels their net, through the restored pre-1398 _mwallet_post,
  -- which recomputes the clock and its grace snapshot from the new balance
  -- by 1354's rule. This file never writes grace_started_at itself. History
  -- stays whole. The account rows are locked FIRST, in merchant order, and
  -- the net is summed after that: _mwallet_post takes the same row lock, so
  -- no refusal post can land between the sum and the cancelling row.
  PERFORM 1 FROM public.merchant_commission_accounts a
   WHERE a.merchant_id IN (SELECT l.merchant_id FROM public.merchant_commission_ledger l
                            WHERE l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal'))
   ORDER BY a.merchant_id
     FOR UPDATE;
  -- A reason string is a description, not provenance: a manual adjustment
  -- may start with any words, including these. So the rows this file (and
  -- the re-apply block in 1398) write are REGISTERED by ledger id in a
  -- small table that is kept, and only registered rows are netted. A manual
  -- adjustment is never touched, whatever its reason says.
  CREATE TABLE IF NOT EXISTS public._1398_cancellation_rows (
    ledger_id bigint PRIMARY KEY,
    merchant_id uuid NOT NULL,
    written_by text NOT NULL CHECK (written_by IN ('rollback', 'reapply')),
    written_at timestamptz NOT NULL DEFAULT now());
  ALTER TABLE public._1398_cancellation_rows ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON public._1398_cancellation_rows FROM PUBLIC, anon, authenticated;
  FOR v_merchant, v_refusal IN
    SELECT l.merchant_id, SUM(l.amount)
      FROM public.merchant_commission_ledger l
     WHERE l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal')
        OR l.id IN (SELECT c.ledger_id FROM public._1398_cancellation_rows c)
     GROUP BY l.merchant_id
    HAVING SUM(l.amount) <> 0
       AND bool_or(l.kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal'))
  LOOP
    PERFORM public._mwallet_post(v_merchant, 'adjust', -v_refusal, NULL,
      '1398 rollback: refusal fees no longer enforced, net charge cancelled', NULL);
    SELECT l.id INTO v_new_id FROM public.merchant_commission_ledger l
     WHERE l.merchant_id = v_merchant ORDER BY l.id DESC LIMIT 1;
    IF NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
                    WHERE l.id = v_new_id AND l.kind = 'adjust'
                      AND l.reason = '1398 rollback: refusal fees no longer enforced, net charge cancelled') THEN
      RAISE EXCEPTION '1398 rollback: the cancelling row for % could not be identified', v_merchant;
    END IF;
    INSERT INTO public._1398_cancellation_rows (ledger_id, merchant_id, written_by)
    VALUES (v_new_id, v_merchant, 'rollback');
    v_rows := v_rows + 1;
  END LOOP;

  -- The refusal kinds stay in public.merchant_commission_ledger, so its kind
  -- check cannot return to 533's six values while rows carry them. It is
  -- narrowed to 533's six plus ONLY the refusal kinds that have rows.
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger
              WHERE kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal')) THEN
    SELECT string_agg(quote_literal(k), ', ' ORDER BY k) INTO v_kinds
      FROM (SELECT DISTINCT kind AS k FROM public.merchant_commission_ledger
             WHERE kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal')) q;
    ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT IF EXISTS merchant_commission_ledger_kind_check;
    EXECUTE 'ALTER TABLE public.merchant_commission_ledger ADD CONSTRAINT merchant_commission_ledger_kind_check '
         || 'CHECK (kind = ANY (ARRAY[''topup'', ''commission'', ''delivery_commission'', '
         || '''commission_reversal'', ''delivery_commission_reversal'', ''adjust'', ' || v_kinds || ']))';
    RAISE NOTICE '1398 rollback: refusal rows stay in the append-only merchant_commission_ledger, so its kind check still accepts: %; % merchant(s) got a cancelling adjust row', v_kinds, v_rows;
  ELSE
    ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT IF EXISTS merchant_commission_ledger_kind_check;
    ALTER TABLE public.merchant_commission_ledger
      ADD CONSTRAINT merchant_commission_ledger_kind_check
      CHECK (kind = ANY (ARRAY['topup'::text, 'commission'::text, 'delivery_commission'::text,
                               'commission_reversal'::text, 'delivery_commission_reversal'::text,
                               'adjust'::text]));
  END IF;

  -- The platform-borne cost rows are a record of what the guarantee cost, so
  -- they are never dropped with rows in them.
  IF to_regclass('public.platform_borne_refusal_costs') IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM public.platform_borne_refusal_costs) THEN
      RAISE NOTICE '1398 rollback: platform_borne_refusal_costs holds rows and is left in place';
    ELSE
      DROP TABLE public.platform_borne_refusal_costs;
    END IF;
  END IF;

  -- The debt table stays with its rows. Nothing enforces it any more.
  SELECT count(*) INTO v_debts FROM public.customer_delivery_debts WHERE status = 'open';
  SELECT count(*) INTO v_held FROM public.delivery_incidents
   WHERE kind = 'customer_refused' AND refusal_fee_held;

  IF EXISTS (SELECT 1 FROM public.delivery_incidents WHERE status = 'rejected') THEN
    RAISE NOTICE '1398 rollback: rejected refusals exist, delivery_incidents_status_check left widened and the refusal_rejected_at marker kept, so a rejected refusal stays terminal if 1398 is re-applied';
  ELSE
    ALTER TABLE public.delivery_incidents DROP CONSTRAINT IF EXISTS delivery_incidents_status_check;
    ALTER TABLE public.delivery_incidents ADD CONSTRAINT delivery_incidents_status_check
      CHECK (status = ANY (ARRAY['open'::text, 'resolved'::text]));
  END IF;

  IF EXISTS (SELECT 1 FROM public.financial_permissions
              WHERE permission IN ('reverse_captain_compensation',
                                   'settle_customer_debt',
                                   'write_off_customer_debt')) THEN
    RAISE NOTICE '1398 rollback: the new permissions are granted to someone, financial_permissions_permission_check left widened';
  ELSE
    ALTER TABLE public.financial_permissions DROP CONSTRAINT IF EXISTS financial_permissions_permission_check;
    ALTER TABLE public.financial_permissions ADD CONSTRAINT financial_permissions_permission_check
      CHECK (permission = ANY (ARRAY['approve_wallet_funding','reject_wallet_funding','view_funding_requests',
        'manage_receiving_accounts','view_financial_transactions','adjust_wallet_balance','review_refund']));
  END IF;

  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL
     OR to_regprocedure('public.captain_report_customer_refused(uuid,text,boolean)') IS NULL THEN
    RAISE EXCEPTION '1398 rollback: a captain refusal route this file never owned is gone';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,text,boolean)') IS NOT NULL THEN
    RAISE EXCEPTION '1398 rollback: the four-argument report is still there';
  END IF;
  IF to_regprocedure('public.admin_reject_customer_refusal(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.get_my_order_block()') IS NOT NULL
     OR to_regprocedure('public.merchant_refusal_charges(integer)') IS NOT NULL THEN
    RAISE EXCEPTION '1398 rollback: a debt, charge or reversal function still exists';
  END IF;
  IF to_regclass('public.driver_earnings_order_uidx') IS NULL
     OR to_regclass('public.driver_earnings_ride_uidx') IS NULL THEN
    RAISE EXCEPTION '1398 rollback: a driver_earnings unique index disappeared';
  END IF;
  IF position('refusal_delivery_fee' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._merchant_lock_state(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1398 rollback: the lock still mentions refusal fees';
  END IF;
  IF position('refusal_delivery_fee' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1398 rollback: the grace clock still excludes refusal fees';
  END IF;
  IF (SELECT md5(rtrim(p.prosrc, E'\n')) FROM pg_proc p
       WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure)
       IS DISTINCT FROM 'af5c97a01966df15d9793182d3bc2a4a' THEN
    RAISE EXCEPTION '1398 rollback: _order_refund_credited moved; this rollback keeps 1398''s remainder branch so refunded money cannot reopen';
  END IF;
  RAISE NOTICE '1398 rollback: % merchant balance(s) rebuilt after removing refusal charges; % open customer debt(s) left in place and no longer enforced; % held refusal fee(s) left flagged with no release door', v_rows, v_debts, v_held;
END
$rb1398_money$;

-- And it says so on the way out too, not only on the way in: if 1399 came
-- back while this ran, the collector is live again on a table nothing
-- enforces.
DO $rb1398_post$
BEGIN
  IF to_regprocedure('public.pay_my_delivery_debt(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '1398 rollback: pay_my_delivery_debt (1399) is present again; it must be rolled back before 1398';
  END IF;
END
$rb1398_post$;

-- Record that this rollback ran, so the registry can say 1398 is gone.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1398', 'the refusal reason, the customer debt, the order block, the merchant charge, the reversal and the grace-clock change all come out')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
