-- 1332: a reopen records only a closure that happened.
--
-- THE DEFECT. admin_resolve_cash_dispute rules on a disputed cash settlement. Its reopen branch
-- (1174:371, rewritten by 1289:661-670, guarded by 1325:207-216) stamps `reopened_at = now()` on the
-- row it reopens and derives prior_settled_at, prior_settled_via and prior_settled_amount from
-- settled_at, settled_via and settled_amount. On a row that was never settled those are all NULL, so
-- the row it writes carries a reopen record and no prior closure, and 1289's own constraint refuses
-- it (1289:315-318):
--   CHECK (reopened_at IS NULL OR prior_settled_at IS NOT NULL OR prior_settled_via IS NOT NULL)
-- The UPDATE raises, and the admin's ruling cannot complete at all.
--
-- WHO IT HITS, ON MASTER, WITHOUT THIS LANE'S OTHER FILES. _cash_settlement_queue_sweep
-- (1174:148-170) opens a queue row for every obligation that is status = 'open' and 72 hours
-- overdue; merchant_dispute_admin_settlement moves such a row to 'disputed'; and from there
-- admin_resolve_cash_dispute(q, false, ...) is the only door that resolves the case for the shop.
-- It throws. The case cannot be closed by anyone, and the row it failed on is left untouched.
--
-- WHY THE BRANCH MOVES AND NOT THE CONSTRAINT. 1289 is right that nothing was reopened on a row
-- that was never closed. Relaxing the check would let a real reopen be recorded with no attribution,
-- which is the thing 1289 exists to prevent. So the branch records a reopen only when there was a
-- closure, and on a never-settled row the closure fields are left alone while due_at and updated_at
-- still move, because the ruling does give the captain a new window.
--
-- WHAT THE FIX COSTS, PAID IN THIS FILE. After it, a never-settled row that went through a ruling
-- has reopened_at NULL and prior_settled_* NULL, which is indistinguishable from a row that never
-- went through one: the resolution is invisible on the row. So the audit row becomes the whole
-- record of the event, and the branch writes one that names the absence -
-- OBLIGATION_REOPENED_WITHOUT_CLOSURE with prior_closure false - and the test asserts the payload
-- says so, not merely that some row exists.
--
-- A FIX THAT PASSES BECAUSE THE BRANCH STOPPED RUNNING PROVES NOTHING. The test carries a control:
-- a row that WAS settled, then disputed, then reopened still records reopened_at, keeps the closure
-- it overturned in prior_settled_at, and writes no without-closure line.
--
-- THE PRE-IMAGE AND THE POST-IMAGE ARE BOTH PINNED. Pre-image: the body 1325 installs, 9701
-- characters, prosrc md5 966b1af899bc71adb835b9b80954ff87. Post-image: 10929, md5 871d8f450461e7795570180915de6f71. Both were
-- derived by hashing the composed text - 1174's prosrc, then 1289's anchors in order, then 1325's
-- CREATE OR REPLACE - and not read off a failure message.
--
-- ORDER. This file lands after 1325 and after 1328, and before the lock-order reorder, which
-- rewrites the same function and must therefore pin THIS file's post-image.
--
-- ONE DEFECT PER FILE. This file changes one thing: when the reopen record is written. It does not
-- touch the carry guard (1325), the queue settlement (1324), the merchant's confirmation (1322) or
-- the captain's code (1321).
--
-- UNEXECUTED. Nothing in this file has been run.

DO $pre$
DECLARE v_src text; v_md5 text; v_len integer;
BEGIN
  SELECT p.prosrc, length(p.prosrc) INTO v_src, v_len FROM pg_proc p
   WHERE p.oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1332: public.admin_resolve_cash_dispute(uuid,boolean,text) does not exist';
  END IF;
  v_md5 := md5(v_src);
  IF v_md5 <> '966b1af899bc71adb835b9b80954ff87' OR v_len <> 9701 THEN
    RAISE EXCEPTION '1332: admin_resolve_cash_dispute is not the body this file was written against (prosrc md5 %, length %, expected 966b1af899bc71adb835b9b80954ff87 and 9701). Nothing has been changed by this attempt.',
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
         reopened_at = CASE WHEN settled_at IS NOT NULL THEN now() ELSE reopened_at END,
         reopened_satisfied_amount = v_satisfied,
         settled_at = NULL, settled_via = NULL, settled_amount = NULL,
         due_at = now() + interval '2 hours', updated_at = now()
   WHERE id = v_ob.id;
  -- The row cannot say it was reopened when nothing was ever closed, so on that row the
  -- resolution is invisible: reopened_at stays NULL and prior_settled_* stay NULL, and the row
  -- that went through a ruling looks exactly like the row that never did. This audit line is
  -- therefore the whole record of the event, and it names the absence instead of leaving it to
  -- be inferred from a NULL. v_ob is the row as it was read FOR UPDATE, before this UPDATE, so
  -- settled_at and settled_via below are what the closure would have been, and they are NULL.
  IF v_ob.settled_at IS NULL AND v_ob.prior_settled_at IS NULL THEN
    PERFORM public.log_admin_action('OBLIGATION_REOPENED_WITHOUT_CLOSURE', 'driver_obligation',
      v_ob.id::text, NULL,
      jsonb_build_object('queue_id', q.id, 'prior_closure', false,
                         'settled_at', v_ob.settled_at, 'settled_via', v_ob.settled_via,
                         'resolution', 'shop_refunded'),
      'ruled for the shop on a case whose obligation had never been closed: there was no closure to record, so the row keeps no reopen record and this line is the record',
      'GLOBAL');
  END IF;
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
DECLARE v_def text; v_bare text; v_case integer; v_audit integer; v_write integer;
  v_case_ref constant text := 'reopened_at = CASE WHEN settled_at IS NOT NULL THEN now() ELSE reopened_at END';
BEGIN
  v_def := pg_get_functiondef('public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure);

  -- A count over the definition as text proves presence, not position, and a comment carrying the
  -- line would satisfy it after the code was deleted. Strip the full-line comments first.
  SELECT string_agg(l, E'\n') INTO v_bare
    FROM unnest(string_to_array(v_def, E'\n')) AS l
   WHERE btrim(l) NOT LIKE '--%';

  IF position(v_case_ref in v_bare) = 0 THEN
    RAISE EXCEPTION '1332 postcheck: the reopen records a reopen unconditionally again; the CASE is gone from the installed body';
  END IF;
  v_case := position(v_case_ref in v_bare);
  v_audit := position('OBLIGATION_REOPENED_WITHOUT_CLOSURE' in v_bare);
  IF v_audit = 0 THEN
    RAISE EXCEPTION '1332 postcheck: the without-closure audit line is gone from the installed body, so a never-settled row keeps no record of the ruling';
  END IF;
  IF v_audit < v_case THEN
    RAISE EXCEPTION '1332 postcheck: the audit line sits at % and the reopen record at %, so the record is written before the line that describes it', v_audit, v_case;
  END IF;
  -- The unconditional stamp must be gone, and it must not survive in a second copy of the UPDATE.
  IF position('reopened_at = now(),' in v_bare) > 0 THEN
    RAISE EXCEPTION '1332 postcheck: an unconditional reopened_at = now() survives in the installed body';
  END IF;
  IF position('prior_closure' in v_bare) = 0 THEN
    RAISE EXCEPTION '1332 postcheck: the audit payload does not name the absence (prior_closure)';
  END IF;

  -- The post-image, not just "the CASE is in there somewhere". If this file's own text changes, the
  -- literal changes with it; a later change patching this function makes the rollback see a body
  -- that is neither image and refuse.
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure))
     <> '871d8f450461e7795570180915de6f71' THEN
    RAISE EXCEPTION '1332 postcheck: the installed body is not the post-image this file wrote (prosrc md5 %, expected 871d8f450461e7795570180915de6f71)', md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure));
  END IF;
END
$pc$;
