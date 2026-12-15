-- 1405 rollback: put the queue row's lock back in front of the obligation's, in both doors.
--
-- It restores the exact bodies 1405 replaced, pinned by md5 and length on both sides: the bodies
-- it expects to find (1405's post-images) and the bodies it must leave (the pre-images 1174 +
-- 1324 and 1174 + 1289 leave). A rollback that restores "something that looks right" is how a
-- body silently reverts a later fix, so both ends are pinned and the restore is measured rather
-- than described. A body that is neither the post-image nor the pre-image belongs to a later
-- change, and restoring over it would silently un-apply that change and then report success, so
-- this file refuses it by name. The file is one DO block and carries no transaction control of
-- its own: the rollback runner wraps it, and a file that opens or ends a transaction is a file
-- whose statement and whose record can disagree.
--
-- Restoring these bodies restores the deadlock 1405 removed: admin_settle_for_shop and
-- admin_resolve_cash_dispute go back to taking the queue row before the obligation while
-- merchant_dispute_admin_settlement takes the obligation first. Roll back only with that named.

DO $lockorder_rb$
DECLARE
  v_def text;
  v_md5 text;
  v_len int;
  v_n int;
  c_ob constant text := 'driver_obligations WHERE id = q.obligation_id FOR UPDATE';
  c_q constant text := 'cash_settlement_queue WHERE id = p_queue_id FOR UPDATE';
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
  n_settle constant text := $n1$  -- 1405: the queue row is read here WITHOUT a lock, only to learn which obligation this case is
  -- about. The obligation row is locked first, because merchant_dispute_admin_settlement takes the
  -- obligation and then the queue, and two doors taking the same two rows in opposite orders is a
  -- deadlock PostgreSQL breaks by aborting one of them - a settlement that fails for a reason the
  -- admin cannot see and cannot avoid by retrying later.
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
  -- 1405: the obligation lock, before the queue lock. No state is judged yet: the checks below run
  -- in the order they always ran, on the locked rows.
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = q.obligation_id FOR UPDATE;
  -- 1405: and only now the queue row. The unlocked read above proves nothing about the case by the
  -- time we get here: another settlement could have closed it while this call waited for the
  -- obligation, so the state is read again under the queue row's own lock.
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = p_queue_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF q.state <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'state', q.state);
  END IF;
  IF v_ob.id IS NOT NULL AND q.obligation_id IS DISTINCT FROM v_ob.id THEN
    RAISE EXCEPTION '1405: queue case % changed its obligation while this call waited for the locks (locked obligation %, case now names %); nothing has been settled', q.id, v_ob.id, q.obligation_id
      USING HINT = 'retry the call: it will read the case as it now stands';
  END IF;
  IF v_ob.id IS NULL OR v_ob.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OPEN', 'status', v_ob.status);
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
  n_resolve constant text := $n2$  -- 1405: unlocked read first, for the obligation id and the authority checks. The locks follow in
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
  -- 1405: the queue row, and every check that reads a column another transaction can change is made
  -- again on the locked row rather than on the unlocked read above.
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = p_queue_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_ob.id IS NOT NULL AND q.obligation_id IS DISTINCT FROM v_ob.id THEN
    RAISE EXCEPTION '1405: queue case % changed its obligation while this call waited for the locks (locked obligation %, case now names %); nothing has been resolved', q.id, v_ob.id, q.obligation_id
      USING HINT = 'retry the call: it will read the case as it now stands';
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
  IF v_md5 = '4d651af4a389676c523a884455d74d10' AND v_len = 5858 THEN
    RAISE EXCEPTION '1405 rollback A: admin_settle_for_shop is already the pre-image (4d651af4 / 5858), so 1405 is not installed on this body and there is nothing to restore';
  END IF;
  IF v_md5 <> '2b9d811a5e77d4b2c146abc999ae0f40' OR v_len <> 7274 THEN
    RAISE EXCEPTION '1405 rollback A: admin_settle_for_shop is neither 1405''s post-image (2b9d811a / 7274) nor its pre-image (4d651af4 / 5858); found % / %. The body belongs to a later change and restoring over it would silently un-apply that change', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.admin_settle_for_shop(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, n_settle, ''))) / length(n_settle);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1405 rollback A: the installed settle splice appears % time(s) in the body, expected exactly 1. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, n_settle, a_settle);
  SELECT prosrc INTO v_def FROM pg_proc WHERE oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure;
  IF md5(v_def) <> '4d651af4a389676c523a884455d74d10' OR length(v_def) <> 5858 THEN
    RAISE EXCEPTION '1405 rollback A postcheck: the restored body is not the pre-image (prosrc md5 %, length %, expected 4d651af4 / 5858)', md5(v_def), length(v_def);
  END IF;
  IF position(c_q in v_def) = 0 OR position(c_ob in v_def) = 0 OR position(c_q in v_def) > position(c_ob in v_def) THEN
    RAISE EXCEPTION '1405 rollback A postcheck: the restored body does not write the queue lock before the obligation lock';
  END IF;

  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF v_md5 = '825487c7244e104d9b3cc6fc4670e015' AND v_len = 7582 THEN
    RAISE EXCEPTION '1405 rollback B: admin_resolve_cash_dispute is already the pre-image (825487c7 / 7582), so 1405 is not installed on this body and there is nothing to restore';
  END IF;
  IF v_md5 <> 'e1e8536f4e2c31275ef401d146f6a3b3' OR v_len <> 8581 THEN
    RAISE EXCEPTION '1405 rollback B: admin_resolve_cash_dispute is neither 1405''s post-image (e1e8536f / 8581) nor its pre-image (825487c7 / 7582); found % / %. The body belongs to a later change and restoring over it would silently un-apply that change', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, n_resolve, ''))) / length(n_resolve);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1405 rollback B: the installed resolve splice appears % time(s) in the body, expected exactly 1. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, n_resolve, a_resolve);
  SELECT prosrc INTO v_def FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF md5(v_def) <> '825487c7244e104d9b3cc6fc4670e015' OR length(v_def) <> 7582 THEN
    RAISE EXCEPTION '1405 rollback B postcheck: the restored body is not the pre-image (prosrc md5 %, length %, expected 825487c7 / 7582)', md5(v_def), length(v_def);
  END IF;
  IF position(c_q in v_def) = 0 OR position(c_ob in v_def) = 0 OR position(c_q in v_def) > position(c_ob in v_def) THEN
    RAISE EXCEPTION '1405 rollback B postcheck: the restored body does not write the queue lock before the obligation lock';
  END IF;
END;
$lockorder_rb$;
