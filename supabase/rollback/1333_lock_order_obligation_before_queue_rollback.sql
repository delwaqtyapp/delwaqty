-- 1333 rollback: put the queue row's lock back in front of the obligation's, in both doors.
--
-- It restores the exact bodies this migration replaced, pinned by md5 and length on both sides: the
-- body it expects to find (1333's output) and the body it must leave (the pre-image, which is the
-- body the chain carried at 1324 + 1325 + 1332). A rollback that restores "something that looks
-- right" is how a body silently reverts a later fix, so both ends are pinned and the restore is
-- measured rather than described. The file is one DO block and carries no transaction control
-- of its own: the rollback runner wraps it, and a file that opens or ends a transaction is a
-- file whose statement and whose record can disagree.

DO $lockorder_rb$
DECLARE
  v_def text;
  v_md5 text;
  v_len int;
  v_n int;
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
  IF v_md5 <> 'f92f82c282bb34f9358d0cccf113470d' OR v_len <> 6782 THEN
    RAISE EXCEPTION '1333 rollback A: admin_settle_for_shop is not the body 1333 leaves (f92f82c2 / 6782); found % / %. Refusing to restore over a body this rollback was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.admin_settle_for_shop(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, n_settle, ''))) / length(n_settle);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1333 rollback A: the post-image anchor appears % time(s) in the body, expected exactly 1. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, n_settle, a_settle);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure;
  IF v_md5 <> '4d651af4a389676c523a884455d74d10' OR v_len <> 5858 THEN
    RAISE EXCEPTION '1333 rollback A: the restored admin_settle_for_shop is % / %, not the pre-image 4d651af4 / 5858', v_md5, v_len;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF v_md5 <> '337b1697229127d2a36d67d644dee5ca' OR v_len <> 11566 THEN
    RAISE EXCEPTION '1333 rollback B: admin_resolve_cash_dispute is not the body 1333 leaves (337b1697 / 11566); found % / %. Refusing to restore over a body this rollback was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, n_resolve, ''))) / length(n_resolve);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1333 rollback B: the post-image anchor appears % time(s) in the body, expected exactly 1. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, n_resolve, a_resolve);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF v_md5 <> '871d8f450461e7795570180915de6f71' OR v_len <> 10929 THEN
    RAISE EXCEPTION '1333 rollback B: the restored admin_resolve_cash_dispute is % / %, not the pre-image 871d8f45 / 10929', v_md5, v_len;
  END IF;
END;
$lockorder_rb$;

