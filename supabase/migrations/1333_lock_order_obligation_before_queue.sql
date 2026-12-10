-- 1333: the obligation row is locked before the queue row, in both admin doors.
--
-- The deadlock is on master today and none of tonight's files are in it. admin_settle_for_shop
-- takes the queue row and then the obligation (1174:222 then 238); admin_resolve_cash_dispute takes
-- them in the same order (1174:382 then 400); merchant_dispute_admin_settlement takes the
-- obligation and then the queue (1174:318 then 333). Two directions on the same pair of rows is one
-- settlement and one merchant dispute on one obligation at the same moment, and PostgreSQL breaks
-- it by aborting one of them. The admin sees a failure with no cause he can act on, and retrying
-- later is a coin toss rather than a fix.
--
-- So both doors that take the queue first are reordered to take the obligation first, which is the
-- order the third door already uses. The queue row is read WITHOUT a lock first, only to learn
-- which obligation the case is about; the authority checks run on that unlocked read, and the
-- checks that read a column another transaction can change are made again on the locked row.
--
-- THE DIRECTION, AND WHY IT IS THIS ONE. queue-first was argued on cost: it changes one body
-- instead of two and leaves the two money doors alone. That argument is real and it loses,
-- because admin_resolve_cash_dispute takes a third row on its reopen path - the carry, via
-- v_ob.shortfall_carry_id at prosrc line 108 - and it stays after the queue row. So queue-first
-- orders the rows queue, obligation, carry: the carry is a child of the obligation and comes
-- after its parent, but the queue is also a child of the obligation and comes BEFORE its parent.
-- Obligation-first orders them obligation, queue, carry, and both children come after their
-- parent. That is a topological order of the foreign keys, and the property that matters beyond
-- these three functions is that it extends: whoever adds the next row lock can read the
-- dependency and put it in the right place without a decision, where an arbitrary order that
-- happens to be consistent needs a lookup table and a memory. So the order is the dependency
-- order, chosen to be extensible rather than to minimise the diff. Recorded as a reversal: the
-- money-chain lane was told queue-first on cost grounds, and that ruling was withdrawn once the
-- third lock was found, because the reason is the part that has to survive rather than the
-- decision.
--
-- WHY THIS PATCH CAN ONLY APPLY ON ONE DATABASE, which is a property of the patch and not of
-- the change: both pre-images below are the bodies the branch files leave, so this file applies
-- only on a database where #1691 and #1686 have both landed. That matches the merge order
-- already chosen, so it is a constraint rather than a conflict - but it means either head moving
-- silently invalidates a pin, and #1691's head has already moved once today. Whoever rebases
-- either one re-derives these two numbers from the applied database; do not assume they survive.
--
-- Pre-images, measured on a chain built from empty at master 3c420ae7 + 1320 + 1321 + 1324 + 1325
-- + 1328 + 1332, not remembered:
--   admin_settle_for_shop(uuid,text)               5858 / 4d651af4a389676c523a884455d74d10
--   admin_resolve_cash_dispute(uuid,boolean,text) 10929 / 871d8f450461e7795570180915de6f71
--   merchant_dispute_admin_settlement(uuid,text)   2318 / deb421c3bc753ff7ae7e8cb9aeaf4279
--     - unchanged by this file, pinned because the reorder is only safe while that door keeps
--       taking the obligation first.
--
-- THE CARRY ROW IS NOT IN ANY FILE'S CENSUS. admin_resolve_cash_dispute's third lock is on the
-- carry row, and that row exists in the live body only because 1289 patches the function in place,
-- so a lock census read from the files is not a census and pg_get_functiondef on an applied
-- database is the only authoritative source for how many rows a body locks and in what order.
--
-- The carry row admin_resolve_cash_dispute locks on its reopen path (shortfall_carry_id) is a second
-- obligation row and is still locked after the queue row. No path takes a carry and then a queue
-- today, so there is no cycle; if one is ever added it reintroduces this defect with the roles
-- reversed, and that is written here rather than left to be rediscovered.

DO $lockorder$
DECLARE
  v_def text;
  v_md5 text;
  v_len int;
  v_n int;
  c_ob constant text := 'driver_obligations WHERE id = q.obligation_id FOR UPDATE';
  c_q constant text := 'cash_settlement_queue WHERE id = p_queue_id FOR UPDATE';
  c_ob_d constant text := 'driver_obligations WHERE id = p_obligation_id FOR UPDATE';
  c_q_d constant text := 'cash_settlement_queue WHERE obligation_id = v_ob.id FOR UPDATE';
  a_settle constant text := $a1$  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = p_queue_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- Authority (owner ruling 2026-12-05, 9:25 PM): an explicit financial permission, scoped to the
  -- shop's region, plus the write scope every other admin action uses. is_admin() alone is not
  -- authority to move a captain's debt, and a scoped admin settles only inside his region.
  v_region := public._merchant_region(q.merchant_id);
  IF NOT (public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN',
                              'permission', 'FINANCIAL_SETTLEMENT_APPROVE');
  END IF;
  IF q.state <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'state', q.state);
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = q.obligation_id FOR UPDATE;
  IF NOT FOUND OR v_ob.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OPEN', 'status', v_ob.status);
  END IF;$a1$;
  n_settle constant text := $n1$  -- 1333: the queue row is read here WITHOUT a lock, only to learn which obligation this settlement
  -- is about. The lock that has to come first is the obligation's, because
  -- merchant_dispute_admin_settlement takes the obligation and then the queue, and two doors taking
  -- the same two rows in opposite orders is a deadlock PostgreSQL breaks by aborting one of them - a
  -- settlement that fails for a reason the admin cannot see and cannot avoid by retrying later.
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = p_queue_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- Authority (owner ruling 2026-12-05, 9:25 PM): an explicit financial permission, scoped to the
  -- shop's region, plus the write scope every other admin action uses. is_admin() alone is not
  -- authority to move a captain's debt, and a scoped admin settles only inside his region.
  v_region := public._merchant_region(q.merchant_id);
  IF NOT (public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN',
                              'permission', 'FINANCIAL_SETTLEMENT_APPROVE');
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = q.obligation_id FOR UPDATE;
  IF NOT FOUND OR v_ob.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OPEN', 'status', v_ob.status);
  END IF;
  -- 1333: and only now the queue row, with the state read under its own lock. The unlocked read
  -- above proves nothing about the state by the time we get here: another settlement could have
  -- closed this case in between, and this door would then close it a second time.
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = p_queue_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF q.state <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'state', q.state);
  END IF;$n1$;
  a_resolve constant text := $a2$  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = p_queue_id FOR UPDATE;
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
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = q.obligation_id FOR UPDATE;$a2$;
  n_resolve constant text := $n2$  -- 1333: unlocked read first, for the obligation id and the authority checks. The locks follow in
  -- the order merchant_dispute_admin_settlement already uses - the obligation, then the queue - so
  -- that every door on this pair takes them in one direction and no pair of doors can deadlock.
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = p_queue_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- Authority: the resolve permission, scoped to the shop's region, plus the write scope.
  v_region := public._merchant_region(q.merchant_id);
  IF NOT (public.has_permission('ESCALATION_RESOLVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'permission', 'ESCALATION_RESOLVE');
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = q.obligation_id FOR UPDATE;
  -- 1333: the queue row, and every check that reads a column another transaction can change is made
  -- again on the locked row rather than on the unlocked read above.
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = p_queue_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- Separation of duty: one person does not make the decision and then judge the objection to it.
  -- The owner account is the only exception.
  IF q.settled_by IS NOT DISTINCT FROM auth.uid() AND NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SEPARATION_OF_DUTY', 'settled_by', q.settled_by);
  END IF;
  IF q.state <> 'disputed' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'state', q.state);
  END IF;$n2$;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure;
  IF v_md5 <> '4d651af4a389676c523a884455d74d10' OR v_len <> 5858 THEN
    RAISE EXCEPTION '1333 A: admin_settle_for_shop is not the body the chain leaves (1324 + 1325 + 1332); expected 4d651af4 / 5858, found % / %. Reconcile the drift before patching', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.admin_settle_for_shop(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, a_settle, ''))) / length(a_settle);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1333 A: the settle anchor appears % time(s) in the body, expected exactly 1. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, a_settle, n_settle);
  SELECT prosrc INTO v_def FROM pg_proc WHERE oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure;
  IF position(c_ob in v_def) = 0 OR position(c_q in v_def) = 0 THEN
    RAISE EXCEPTION '1333 A postcheck: admin_settle_for_shop does not carry both locks after the patch';
  END IF;
  IF position(c_ob in v_def) > position(c_q in v_def) THEN
    RAISE EXCEPTION '1333 A postcheck: admin_settle_for_shop still takes the queue row before the obligation row';
  END IF;
  IF md5(v_def) <> 'f92f82c282bb34f9358d0cccf113470d' OR length(v_def) <> 6782 THEN
    RAISE EXCEPTION '1333 A postcheck: the installed body is not the post-image this file wrote (prosrc md5 %, length %, expected f92f82c2 / 6782)', md5(v_def), length(v_def);
  END IF;

  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF v_md5 <> '871d8f450461e7795570180915de6f71' OR v_len <> 10929 THEN
    RAISE EXCEPTION '1333 B: admin_resolve_cash_dispute is not the body the chain leaves (1325 + 1332); expected 871d8f45 / 10929, found % / %. Reconcile the drift before patching', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, a_resolve, ''))) / length(a_resolve);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1333 B: the resolve anchor appears % time(s) in the body, expected exactly 1. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, a_resolve, n_resolve);
  SELECT prosrc INTO v_def FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF position(c_ob in v_def) = 0 OR position(c_q in v_def) = 0 THEN
    RAISE EXCEPTION '1333 B postcheck: admin_resolve_cash_dispute does not carry both locks after the patch';
  END IF;
  IF position(c_ob in v_def) > position(c_q in v_def) THEN
    RAISE EXCEPTION '1333 B postcheck: admin_resolve_cash_dispute still takes the queue row before the obligation row';
  END IF;
  IF md5(v_def) <> '337b1697229127d2a36d67d644dee5ca' OR length(v_def) <> 11566 THEN
    RAISE EXCEPTION '1333 B postcheck: the installed body is not the post-image this file wrote (prosrc md5 %, length %, expected 337b1697 / 11566)', md5(v_def), length(v_def);
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.merchant_dispute_admin_settlement(uuid,text)'::regprocedure;
  IF v_md5 <> 'deb421c3bc753ff7ae7e8cb9aeaf4279' THEN
    RAISE EXCEPTION '1333 C: merchant_dispute_admin_settlement is not the body this file was written against (% / %); the reorder is only safe while that door keeps taking the obligation before the queue', v_md5, v_len;
  END IF;
  SELECT prosrc INTO v_def FROM pg_proc WHERE oid = 'public.merchant_dispute_admin_settlement(uuid,text)'::regprocedure;
  IF position(c_ob_d in v_def) = 0 OR position(c_q_d in v_def) = 0
     OR position(c_ob_d in v_def) > position(c_q_d in v_def) THEN
    RAISE EXCEPTION '1333 C: merchant_dispute_admin_settlement does not take the obligation row before the queue row';
  END IF;
END;
$lockorder$;

