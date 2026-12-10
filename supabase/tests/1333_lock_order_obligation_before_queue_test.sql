-- 1333: the lock order, asserted on the bodies the database actually holds.
--
-- Proves, in order: admin_settle_for_shop takes the obligation row before the queue row and reads the
-- queue unlocked first (otherwise the obligation lock could not come first at all); its state check
-- is made on the locked row; admin_resolve_cash_dispute does the same; and
-- merchant_dispute_admin_settlement, which this file does not touch, still takes them in the same
-- direction - because the reorder is only safe while it does.
--
-- Run against the chain WITHOUT 1333 this file fails on the first assertion: that is the case that
-- makes it a proof rather than a description. Fixtures roll back.
--
-- WHAT THIS FILE IS NOT. It is a guard, not evidence of interleaving. It reads bodies and their order
-- inside one session, so it cannot show that two sessions racing on the same rows do not deadlock -
-- nothing in a single session can. The proof of the lock order under a real race is the harness at
-- supabase/harness/1333_lock_order_race.sh, with the two sessions it drives from supabase/tests/
-- (1333_race_*.sql), and that harness is the file to read if you are asking whether the order holds
-- when two admins act at once. This one is here because it is cheap, it runs where the other pgTAP
-- files run, and it catches a body that drifts back to queue-first without anyone having to start a
-- second connection.
BEGIN;

DO $$
DECLARE
  c_ob constant text := 'driver_obligations WHERE id = q.obligation_id FOR UPDATE';
  c_q constant text := 'cash_settlement_queue WHERE id = p_queue_id FOR UPDATE';
  c_unlocked constant text := 'cash_settlement_queue WHERE id = p_queue_id;';
  c_ob_d constant text := 'driver_obligations WHERE id = p_obligation_id FOR UPDATE';
  c_q_d constant text := 'cash_settlement_queue WHERE obligation_id = v_ob.id FOR UPDATE';
  v text;
BEGIN
  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1333 test: admin_settle_for_shop is missing';
  END IF;
  IF position(c_ob in v) = 0 OR position(c_q in v) = 0 THEN
    RAISE EXCEPTION '1333 test: admin_settle_for_shop does not carry both locks, so this test proves nothing';
  END IF;
  IF position(c_ob in v) > position(c_q in v) THEN
    RAISE EXCEPTION '1333 test: admin_settle_for_shop still takes the queue row before the obligation row (the pre-1333 body)';
  END IF;
  IF position(c_unlocked in v) = 0 OR position(c_unlocked in v) > position(c_ob in v) THEN
    RAISE EXCEPTION '1333 test: admin_settle_for_shop does not read the queue row unlocked before the obligation lock, so the order it claims cannot be what it does';
  END IF;
  IF position('IF q.state <> ''open'' THEN' in v) = 0
     OR position('IF q.state <> ''open'' THEN' in v) < position(c_q in v) THEN
    RAISE EXCEPTION '1333 test: admin_settle_for_shop checks the queue state before it holds the queue lock';
  END IF;
  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1333 test: admin_resolve_cash_dispute is missing';
  END IF;
  IF position(c_ob in v) = 0 OR position(c_q in v) = 0 THEN
    RAISE EXCEPTION '1333 test: admin_resolve_cash_dispute does not carry both locks, so this test proves nothing';
  END IF;
  IF position(c_ob in v) > position(c_q in v) THEN
    RAISE EXCEPTION '1333 test: admin_resolve_cash_dispute still takes the queue row before the obligation row (the pre-1333 body)';
  END IF;
  IF position(c_unlocked in v) = 0 OR position(c_unlocked in v) > position(c_ob in v) THEN
    RAISE EXCEPTION '1333 test: admin_resolve_cash_dispute does not read the queue row unlocked before the obligation lock';
  END IF;
  IF position('IF q.state <> ''disputed'' THEN' in v) = 0
     OR position('IF q.state <> ''disputed'' THEN' in v) < position(c_q in v) THEN
    RAISE EXCEPTION '1333 test: admin_resolve_cash_dispute checks the disputed state before it holds the queue lock';
  END IF;
  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.merchant_dispute_admin_settlement(uuid,text)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1333 test: merchant_dispute_admin_settlement is missing';
  END IF;
  IF position(c_ob_d in v) = 0 OR position(c_q_d in v) = 0 THEN
    RAISE EXCEPTION '1333 test: merchant_dispute_admin_settlement does not carry both locks, so the direction this file reordered the other two doors into cannot be checked against it';
  END IF;
  IF position(c_ob_d in v) > position(c_q_d in v) THEN
    RAISE EXCEPTION '1333 test: merchant_dispute_admin_settlement no longer takes the obligation row first; the reorder in this file is no longer safe against it';
  END IF;

  RAISE NOTICE '1333 test: all assertions passed';
END $$;

ROLLBACK;
