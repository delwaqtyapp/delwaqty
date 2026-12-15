-- 1405: the obligation row is locked before the queue row, in both admin doors.
--
-- The re-derivation of #1732/#1800 (1333) on today's ground. 1333's splices were derived on a
-- chain carrying 1320, 1321, 1325, 1328 and 1332, none of which landed; its pins do not hold on
-- the bodies that are live. What is live, measured on production 2026-12-15 (resume-1925):
-- admin_settle_for_shop takes the queue row and then the obligation (1174, with 1324's carry
-- refusal spliced in; prosrc 4d651af4 / 5858); admin_resolve_cash_dispute takes them in the same
-- order and then the carry on its reopen path (1174 with 1289's splices; prosrc 825487c7 / 7582);
-- merchant_dispute_admin_settlement takes the obligation and then the queue (1174 verbatim;
-- prosrc deb421c3 / 2318). The master file chain reproduces all three production bodies
-- byte-for-byte (settle by 1324's own postcheck pin, resolve by simulating 1174 + 1289's splices,
-- dispute verbatim), so the pins below are chain pins and production pins at once.
--
-- Two directions on the same pair of rows is one settlement and one merchant dispute on one
-- obligation at the same moment, and PostgreSQL breaks it by aborting one of them. The admin sees
-- a failure with no cause he can act on, and retrying later is a coin toss rather than a fix. A
-- lock census over every public function that locks either table with FOR UPDATE (production,
-- resume-1925) finds only these three locking both; every other locker touches obligations alone,
-- so obligation-before-queue is the one order consistent with the whole surface.
--
-- THE DIRECTION, AND WHY IT IS THIS ONE (1333's ruling, kept). queue-first was argued on cost: it
-- changes one body instead of two and leaves the two money doors alone. That argument is real and
-- it loses, because admin_resolve_cash_dispute takes a third row on its reopen path - the carry,
-- via v_ob.shortfall_carry_id - and it stays after the queue row. So queue-first orders the rows
-- queue, obligation, carry: the carry is a child of the obligation and comes after its parent, but
-- the queue is also a child of the obligation and comes BEFORE its parent. Obligation-first orders
-- them obligation, queue, carry, and both children come after their parent. That is a topological
-- order of the foreign keys, and the property that matters beyond these three functions is that it
-- extends: whoever adds the next row lock can read the dependency and put it in the right place
-- without a decision, where an arbitrary order that happens to be consistent needs a lookup table
-- and a memory. The carry row is still locked after the queue row; no path takes a carry and then
-- a queue today, so there is no cycle, and if one is ever added it reintroduces this defect with
-- the roles reversed - written here rather than left to be rediscovered.
--
-- WHAT THIS FILE CHANGES. Both admin doors read the queue row WITHOUT a lock first, only to learn
-- which obligation the case is about; the authority checks run on that unlocked read (merchant_id
-- is written by no door after the sweep inserts the case), the obligation is locked, then the
-- queue row is locked, and every check that reads a column another transaction can change is made
-- on the locked rows, in the order the checks always ran: a case that is closed and an obligation
-- that is closed still answer INVALID_STATE, exactly as today, because the state check still runs
-- before the obligation check. One guard is new: if the case changed its obligation while the
-- call waited for the locks, the call raises and settles nothing rather than settling a row the
-- case no longer names. No writer changes a case's obligation today, so the guard is a tripwire
-- for the day one does. The obligation's foreign key (ON DELETE CASCADE) means the obligation
-- cannot be missing while its case exists; the NOT_OPEN check still answers for a missing row the
-- way it always did, so nothing about that path changes either.
--
-- Pre-images, measured on production and re-derived from the chain (resume-1925):
--   admin_settle_for_shop(uuid,text)               5858 / 4d651af4a389676c523a884455d74d10
--   admin_resolve_cash_dispute(uuid,boolean,text)  7582 / 825487c7244e104d9b3cc6fc4670e015
--   merchant_dispute_admin_settlement(uuid,text)   2318 / deb421c3bc753ff7ae7e8cb9aeaf4279
--     - unchanged by this file, pinned because the reorder is only safe while that door keeps
--       taking the obligation first.
--
-- The order is proved by the two-session race in
-- supabase/tests/1405_lock_order_obligation_before_queue_test.sql, not by the position checks in
-- this file: a clause's offset in the source is not the order locks are taken, and the postchecks
-- below only witness that both locks survived the splice and that the installed bodies are the
-- post-images this file wrote. The race stages a settler blocked inside admin_settle_for_shop
-- while the obligation row is held, and the queue row's freedom under FOR UPDATE NOWAIT from the
-- holder's own transaction is the observation that tells the two orders apart.
--
-- DEPENDENCIES: 1174 (the three doors), 1289 (the resolve body's carry splices), 1324 (the
-- settle body's carry refusal). Declared in DEPENDENCIES.txt. Number issued by the acting DB
-- keeper 2026-12-15 (issue #1933, comment 7743910311).
--
-- Rollback: supabase/rollback/1405_lock_order_obligation_before_queue_rollback.sql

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
  IF v_md5 <> '4d651af4a389676c523a884455d74d10' OR v_len <> 5858 THEN
    RAISE EXCEPTION '1405 A: admin_settle_for_shop is not the body 1174 + 1324 leave; expected 4d651af4 / 5858, found % / %. Reconcile the drift before patching', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.admin_settle_for_shop(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, a_settle, ''))) / length(a_settle);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1405 A: the settle anchor appears % time(s) in the body, expected exactly 1. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, a_settle, n_settle);
  SELECT prosrc INTO v_def FROM pg_proc WHERE oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure;
  IF position(c_ob in v_def) = 0 OR position(c_q in v_def) = 0 THEN
    RAISE EXCEPTION '1405 A postcheck: admin_settle_for_shop does not carry both locks after the patch';
  END IF;
  IF position(c_ob in v_def) > position(c_q in v_def) THEN
    RAISE EXCEPTION '1405 A postcheck: admin_settle_for_shop still writes the queue lock before the obligation lock';
  END IF;
  IF md5(v_def) <> '2b9d811a5e77d4b2c146abc999ae0f40' OR length(v_def) <> 7274 THEN
    RAISE EXCEPTION '1405 A postcheck: the installed body is not the post-image this file wrote (prosrc md5 %, length %, expected 2b9d811a / 7274)', md5(v_def), length(v_def);
  END IF;

  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF v_md5 <> '825487c7244e104d9b3cc6fc4670e015' OR v_len <> 7582 THEN
    RAISE EXCEPTION '1405 B: admin_resolve_cash_dispute is not the body 1174 + 1289 leave; expected 825487c7 / 7582, found % / %. Reconcile the drift before patching', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, a_resolve, ''))) / length(a_resolve);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1405 B: the resolve anchor appears % time(s) in the body, expected exactly 1. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, a_resolve, n_resolve);
  SELECT prosrc INTO v_def FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF position(c_ob in v_def) = 0 OR position(c_q in v_def) = 0 THEN
    RAISE EXCEPTION '1405 B postcheck: admin_resolve_cash_dispute does not carry both locks after the patch';
  END IF;
  IF position(c_ob in v_def) > position(c_q in v_def) THEN
    RAISE EXCEPTION '1405 B postcheck: admin_resolve_cash_dispute still writes the queue lock before the obligation lock';
  END IF;
  IF md5(v_def) <> 'e1e8536f4e2c31275ef401d146f6a3b3' OR length(v_def) <> 8581 THEN
    RAISE EXCEPTION '1405 B postcheck: the installed body is not the post-image this file wrote (prosrc md5 %, length %, expected e1e8536f / 8581)', md5(v_def), length(v_def);
  END IF;

  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.merchant_dispute_admin_settlement(uuid,text)'::regprocedure;
  IF v_md5 <> 'deb421c3bc753ff7ae7e8cb9aeaf4279' OR v_len <> 2318 THEN
    RAISE EXCEPTION '1405 C: merchant_dispute_admin_settlement is not the body this file was written against (% / %); the reorder is only safe while that door keeps taking the obligation before the queue', v_md5, v_len;
  END IF;
  SELECT prosrc INTO v_def FROM pg_proc WHERE oid = 'public.merchant_dispute_admin_settlement(uuid,text)'::regprocedure;
  IF position(c_ob_d in v_def) = 0 OR position(c_q_d in v_def) = 0
     OR position(c_ob_d in v_def) > position(c_q_d in v_def) THEN
    RAISE EXCEPTION '1405 C: merchant_dispute_admin_settlement does not write the obligation lock before the queue lock';
  END IF;
END;
$lockorder$;
