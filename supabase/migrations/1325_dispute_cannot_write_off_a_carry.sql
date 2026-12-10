-- 1325: a carried shortfall cannot be written off from the dispute screen.
--
-- THE DOOR. admin_resolve_cash_dispute (1174:371) rules on a disputed cash settlement. When the
-- admin upholds the settlement it closes the obligation; when it rules for the shop it reopens it
-- and reverses the commission. 1289 patched the uphold branch so that it stamps an attribution -
-- settled_at, settled_via 'admin_cash_dispute_upheld', settled_amount, actual_amount, shortfall -
-- and patched the reopen branch so it keeps the previous closure's attribution instead of erasing
-- it.
--
-- ATTRIBUTION IS NOT CORRECTNESS. The uphold branch still has no idea what the row is: the
-- composed body is 7582 characters, prosrc md5 825487c7244e104d9b3cc6fc4670e015, and it does not
-- mention carried_at once. So a carried shortfall that reaches a disputed queue row can be written
-- off here, and the row will say it was closed by an admin dispute ruling. A row that says how it
-- was closed is still wrong if the closure should not have happened. The trail made the branch look
-- fixed the way a green check list makes a file that refuses to apply look tested.
--
-- WHAT THIS FILE CHANGES. One refusal in the uphold branch, before anything about the money is
-- written: the obligation keeps its state and the queue row stays disputed for a human. The reopen
-- direction is deliberately untouched, because reopening only ever restores a debt and cannot lose
-- money.
--
-- THE REFUSAL LEAVES A TRACE. It writes one audit row before it returns, through the same
-- log_admin_action the waive path uses, because the money being safe is not the whole requirement:
-- a run of admins trying to write off carries is a thing the owner should be able to see, and a
-- refusal that leaves no trace makes that run invisible. Nothing about the carry or the case moves.
--
-- THE PRE-IMAGE AND THE POST-IMAGE ARE BOTH PINNED. This file refuses to run against a body that is
-- not the pre-image, and its postcheck proves the body it installed is the post-image - not merely
-- that some refusal is present. The rollback pins the same pair and refuses when the installed body
-- is neither, because a body that is neither belongs to a later change, and restoring the pre-image
-- over it would silently un-apply that change and then report success.
--
-- THE REFUSAL NAMES THE ROUTE. A door that only says no gets worked around, so the payload says
-- which routes can close a carry - the merchant's own confirmation of the obligation, or the
-- captain's remittance QR - and says to rule for the shop or raise it to the owner when neither
-- fits. A refusal that leaves a human with a dead end is not a fix.
--
-- THE PRE-IMAGE, AND THE RULE. The installed body is not 1174's text: 1289 patches it four times
-- through pg_get_functiondef. The pin is the composed body, 7582 characters, prosrc md5
-- 825487c7244e104d9b3cc6fc4670e015. That pin was re-derived from the chain rather than remembered:
-- 1174's prosrc, then 1289's four anchors applied in order, each exactly once as 1289 itself
-- asserts, hashed. Before pinning any function in this chain, find the last
-- writer: 1174 creates this one and 1289 rewrites it, exactly as 533 creates _mwallet_post and 749
-- rewrites it, and 000 creates driver_confirm_settlement and 570 and 1289 rewrite it. Three of the
-- four functions this lane has pinned today were patched after creation, so the last writer is the
-- normal case, not the exception.
--
-- ONE DEFECT PER FILE. The admin queue's own settlement of a carry is 1324, the merchant's
-- confirmation is 1322, the captain's code is 1321.
--
-- UNEXECUTED. Nothing in this file has been run.

DO $pre$
DECLARE v_src text; v_md5 text; v_len integer;
BEGIN
  SELECT p.prosrc, length(p.prosrc) INTO v_src, v_len FROM pg_proc p
   WHERE p.oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1325: public.admin_resolve_cash_dispute(uuid,boolean,text) does not exist';
  END IF;
  v_md5 := md5(v_src);
  IF v_md5 <> '825487c7244e104d9b3cc6fc4670e015' THEN
    RAISE EXCEPTION '1325: admin_resolve_cash_dispute is not the body this file was written against (prosrc md5 %, length %, expected 825487c7244e104d9b3cc6fc4670e015 and 7582). Nothing has been changed by this attempt.',
      v_md5, v_len;
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.admin_resolve_cash_dispute(p_queue_id uuid, p_uphold_settlement boolean, p_notes text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  q public.cash_settlement_queue%ROWTYPE;
  v_ob public.driver_obligations%ROWTYPE;
  v_carry public.driver_obligations%ROWTYPE;
  v_satisfied numeric := 0;
  v_comm numeric := 0;
  v_posted numeric;
  v_reversal text := 'not_needed';
  v_notes text := left(btrim(COALESCE(p_notes, '')), 300);
  v_captain_uid uuid;
  v_region uuid;
BEGIN
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = p_queue_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- Authority: the resolve permission, scoped to the shop's region, plus the write scope.
  v_region := public._merchant_region(q.merchant_id);
  IF NOT (public.has_permission('ESCALATION_RESOLVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'permission', 'ESCALATION_RESOLVE');
  END IF;
  -- Separation of duty: one person does not make the decision and then judge the objection to it.
  -- The owner account is the only exception.
  IF q.settled_by IS NOT DISTINCT FROM auth.uid() AND NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SEPARATION_OF_DUTY', 'settled_by', q.settled_by);
  END IF;
  IF q.state <> 'disputed' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'state', q.state);
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = q.obligation_id FOR UPDATE;

  IF p_uphold_settlement THEN
    -- 1325: ATTRIBUTION IS NOT CORRECTNESS. 1289 gave this branch a trail - settled_at,
    -- settled_via 'admin_cash_dispute_upheld', settled_amount, actual_amount, shortfall - so the row
    -- now says how it was closed. That is not the same as the closure being right. A row that
    -- carries a carried_at holds cash that never arrived, and upholding a settlement on it writes
    -- that debt off from a dispute screen, which is not a cash route and cannot know whether the
    -- cash was handed over.
    --
    -- Refused rather than allowed, and the refusal says what to do instead, because a door that
    -- only says no gets worked around. The reopen direction below is untouched: reopening only ever
    -- restores a debt, so it cannot lose money and does not need this guard.
    IF v_ob.carried_at IS NOT NULL THEN
      -- Logged before the return, and only the log: no obligation update, no queue stamp, no
      -- notification. The trace is the point - an admin who tries this is visible to the owner, and
      -- the row he tried it on is untouched.
      PERFORM public.log_admin_action(
        'OBLIGATION_CARRY_NOT_WRITTEN_OFF_BY_DISPUTE', 'driver_obligation',
        v_ob.id::text, NULL,
        jsonb_build_object('queue_id', q.id, 'amount', v_ob.amount, 'carried_at', v_ob.carried_at,
                           'region_id', v_region),
        COALESCE(NULLIF(v_notes, ''), 'upholding a settlement on a carried shortfall was refused'),
        'GLOBAL');
      RETURN jsonb_build_object(
        'ok', false,
        'code', 'CARRIED_SHORTFALL_NOT_UPHELD_BY_DISPUTE',
        'settled', false,
        'next_step', 'This obligation carries a shortfall, so it is cash that never arrived and it can only be closed on a route that takes cash: the merchant''s own confirmation of the obligation, or the captain''s remittance QR. Upholding a settlement from this screen would write the debt off without either of them. Rule for the shop instead if the cash was not handed over, or raise the case to the owner if neither route fits it.',
        'queue_state', 'left disputed');
    END IF;
    UPDATE public.driver_obligations
     SET status = 'settled', updated_at = now(),
         settled_at = COALESCE(settled_at, now()),
         settled_via = COALESCE(settled_via, 'admin_cash_dispute_upheld'),
         settled_amount = COALESCE(settled_amount, amount),
         actual_amount = COALESCE(actual_amount, settled_amount, amount),
         shortfall = COALESCE(shortfall, 0)
   WHERE id = v_ob.id;
    UPDATE public.cash_settlement_queue
       SET state = 'resolved', resolution = 'settlement_upheld', resolved_at = now(),
           resolved_by = auth.uid(), notes = v_notes
     WHERE id = q.id;
    RETURN jsonb_build_object('ok', true, 'resolution', 'settlement_upheld');
  END IF;

  -- Ruling for the shop: give the commission back, once, and say honestly whether it went back.
  SELECT COALESCE(-amount, 0) INTO v_comm
    FROM public.merchant_commission_ledger
   WHERE order_id = v_ob.order_id AND kind = 'commission';
  v_comm := COALESCE(v_comm, 0);
  IF v_comm > 0 AND v_ob.order_id IS NOT NULL AND v_ob.merchant_id IS NOT NULL THEN
    v_posted := public._mwallet_post(v_ob.merchant_id, 'commission_reversal', v_comm,
                                     v_ob.order_id, 'admin ruled for the shop on a disputed settlement',
                                     auth.uid());
    IF v_posted IS NULL THEN
      -- The (order, kind) key already held a reversal: it was returned before, so do not claim a
      -- second return and do not tell the shop its money came back twice.
      v_reversal := 'already_reversed';
    ELSE
      v_reversal := 'reversed';
    END IF;
  END IF;

  -- The debt comes back with one more window, and the handover stamp that the ruling found false
  -- is cleared so the gate can see the truth again.
  -- 1289: reopening is legitimate; erasing the record of the previous closure is not. The row
  -- keeps what the overturned settlement was, and says when it was overturned.
  -- The carry this settlement created is the same debt the reopened row now owes again, so it
  -- cannot simply be left open: that charges the captain twice. Three states, and the third is
  -- named rather than folded into the others:
  --   open     unpaid  -> waived, with the reason recorded
  --   settled  paid    -> kept as a payment against the reopened debt, and the row says how much
  --   other    neither -> refused, because the money question needs a person
  IF v_ob.shortfall_carry_id IS NOT NULL THEN
    SELECT * INTO v_carry FROM public.driver_obligations
     WHERE id = v_ob.shortfall_carry_id FOR UPDATE;
    IF FOUND THEN
      IF v_carry.status = 'open' THEN
        UPDATE public.driver_obligations SET status = 'waived', updated_at = now()
         WHERE id = v_carry.id AND status = 'open';
        PERFORM public.log_admin_action('OBLIGATION_CARRY_WAIVED_ON_REOPEN', 'driver_obligation',
          v_carry.id::text, NULL,
          jsonb_build_object('reopened_obligation', v_ob.id, 'settlement_overturned', true),
          'the settlement that created this carry was overturned, so the debt is back on the parent row',
          'GLOBAL');
      ELSIF v_carry.status = 'settled' THEN
        v_satisfied := COALESCE(v_carry.settled_amount, v_carry.amount, 0);
        UPDATE public.driver_obligations
           SET carried_from_obligation_id = v_ob.id, updated_at = now()
         WHERE id = v_carry.id AND carried_from_obligation_id IS NULL;
        PERFORM public.log_admin_action('OBLIGATION_REOPEN_KEEPS_PAID_CARRY', 'driver_obligation',
          v_carry.id::text, NULL,
          jsonb_build_object('reopened_obligation', v_ob.id, 'already_paid', v_satisfied,
                             'carry_settled_via', v_carry.settled_via),
          'the carry was paid before the settlement was overturned; the payment stays against the reopened debt',
          'GLOBAL');
      ELSE
        RAISE EXCEPTION 'REOPEN_CARRY_STATE_UNRESOLVED: carry % is in state %, which is neither an unpaid carry to waive nor a paid carry to keep, so nothing has been reopened', v_carry.id, v_carry.status
          USING HINT = 'settle, waive or dispute the carry to a final state, or reopen the parent by hand with a record';
      END IF;
    END IF;
  END IF;
  UPDATE public.driver_obligations
     SET status = 'open',
         prior_settled_at = COALESCE(prior_settled_at, settled_at),
         prior_settled_via = COALESCE(prior_settled_via, settled_via),
         prior_settled_amount = COALESCE(prior_settled_amount, settled_amount),
         reopened_at = now(),
         reopened_satisfied_amount = v_satisfied,
         settled_at = NULL, settled_via = NULL, settled_amount = NULL,
         due_at = now() + interval '2 hours', updated_at = now()
   WHERE id = v_ob.id;
  IF v_ob.order_id IS NOT NULL THEN
    UPDATE public.direct_handoffs
       SET driver_confirmed_at = NULL,
           state = CASE WHEN merchant_confirmed_at IS NOT NULL THEN 'merchant_confirmed' ELSE 'pending' END
     WHERE order_id = v_ob.order_id;
  END IF;

  UPDATE public.cash_settlement_queue
     SET state = 'resolved', resolution = 'shop_refunded', resolved_at = now(),
         resolved_by = auth.uid(), notes = v_notes
   WHERE id = q.id;

  SELECT d.user_id INTO v_captain_uid FROM public.drivers d WHERE d.id = v_ob.driver_id;
  IF v_captain_uid IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_captain_uid, 'كاش الطلب رجع على حسابك',
      'بعد مراجعة الطلب ' || left(COALESCE(v_ob.order_id::text, ''), 8) ||
        '، الكاش رجع مستحق عليك: ' || trim(to_char(v_ob.amount - v_satisfied, 'FM999990.##')) ||
        ' جنيه، وميعاد التوريد ' || to_char((now() + interval '2 hours') AT TIME ZONE 'Africa/Cairo', 'DD/MM HH24:MI') ||
        '. ورّدها أو كلّم الدعم لو الكاش كان اتسلّم فعلًا.',
      'settlement_reopened',
      jsonb_build_object('obligation_id', v_ob.id), 'high', true);
  END IF;

  RETURN jsonb_build_object('ok', true, 'resolution', 'shop_refunded', 'reversal', v_reversal,
                            'commission', v_comm);
END;
$function$;

DO $pc$
DECLARE v_def text; v_n integer; v_bare text; v_guard integer; v_write integer;
  v_ref constant text := $q$    IF v_ob.carried_at IS NOT NULL THEN$q$;
BEGIN
  v_def := pg_get_functiondef('public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure);

  -- A count over the definition as text proves presence, not position, and a comment carrying the
  -- guard line would satisfy it after the real guard was deleted. Strip the full-line comments
  -- first, then count, then place the guard relative to the first write.
  SELECT string_agg(l, E'\n') INTO v_bare
    FROM unnest(string_to_array(v_def, E'\n')) AS l
   WHERE btrim(l) NOT LIKE '--%';

  v_n := (length(v_bare) - length(replace(v_bare, v_ref, ''))) / length(v_ref);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1325 postcheck: the carried-shortfall guard appears % times in the definition with its comments stripped, expected 1', v_n;
  END IF;

  -- One assertion the postcheck checker can resolve against the pre-image, so this block is not
  -- wholly unreadable to it: the guard is not in the body this file replaced, so finding it here can
  -- only be this file's doing. The checks below it are the stricter ones, on the comment-stripped
  -- text, and a tool that cannot strip comments reports them as out of reach rather than clean.
  IF position(v_ref in v_def) = 0 THEN
    RAISE EXCEPTION '1325 postcheck: the carried-shortfall guard is not in the installed body at all';
  END IF;

  v_guard := position(v_ref in v_bare);
  v_write := position('UPDATE public.' in v_bare);
  IF v_write = 0 THEN
    RAISE EXCEPTION '1325 postcheck: the body has no UPDATE at all, so the guard cannot be before one';
  END IF;
  IF v_guard = 0 OR v_guard > v_write THEN
    RAISE EXCEPTION '1325 postcheck: the guard sits at % and the first write at %, so the guard does not run before anything is written', v_guard, v_write;
  END IF;

  IF position('CARRIED_SHORTFALL_NOT_UPHELD_BY_DISPUTE' in v_bare) = 0 THEN
    RAISE EXCEPTION '1325 postcheck: the refusal does not name itself';
  END IF;
  IF position('OBLIGATION_CARRY_NOT_WRITTEN_OFF_BY_DISPUTE' in v_bare) = 0 THEN
    RAISE EXCEPTION '1325 postcheck: the refusal leaves no audit trace';
  END IF;
  IF position('admin_cash_dispute_upheld' in v_bare) = 0 THEN
    RAISE EXCEPTION '1325 postcheck: 1289 attribution stamp is gone from the body this file wrote';
  END IF;
  IF position('REOPEN_CARRY_STATE_UNRESOLVED' in v_bare) = 0 THEN
    RAISE EXCEPTION '1325 postcheck: 1289 reopen branch is gone from the body this file wrote';
  END IF;

  -- The post-image, not just "a refusal is in there somewhere". If this file's own text changes,
  -- this literal changes with it; if something else patched the body after this file ran, the
  -- rollback sees a body that is neither pre-image nor post-image and refuses.
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure))
     <> '966b1af899bc71adb835b9b80954ff87' THEN
    RAISE EXCEPTION '1325 postcheck: the installed body is not the post-image this file wrote (prosrc md5 %, expected 966b1af899bc71adb835b9b80954ff87)', md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure));
  END IF;
END
$pc$;
