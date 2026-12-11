-- 1333: both admin doors still carry both locks, asserted on the bodies the database actually holds.
--
-- THIS FILE ASSERTS PRESENCE AND NOT ORDER, AND THE DISTINCTION IS THE POINT. It used to compare
-- position() of each lock clause inside prosrc and call the smaller offset "takes it first". A source
-- string's offsets are not the order locks are taken: a clause can sit earlier in the text and run
-- later, behind a branch, a loop or a conditional the offsets know nothing about. So the ordering
-- claim was withdrawn from here rather than reworded, and it is not restated anywhere in this file.
--
-- The order is proved by the harness, and only there: supabase/harness/1333_lock_order_race.sh drives
-- two real sessions against one database, the loser blocks inside admin_settle_for_shop, and the
-- winner's FOR UPDATE NOWAIT on the queue row from its own open transaction is the observation that
-- tells the two orders apart. Read that file if you are asking whether the order holds under a race.
--
-- What is left here is the cheap check that survives one session: each of the three functions still
-- carries both lock clauses at all, so a body that lost one of them - or a reorder that dropped the
-- queue lock instead of moving it - is caught where the other pgTAP files run. Fixtures roll back.
BEGIN;

DO $$
DECLARE
  c_ob constant text := 'driver_obligations WHERE id = q.obligation_id FOR UPDATE';
  c_q constant text := 'cash_settlement_queue WHERE id = p_queue_id FOR UPDATE';
  c_ob_d constant text := 'driver_obligations WHERE id = p_obligation_id FOR UPDATE';
  c_q_d constant text := 'cash_settlement_queue WHERE obligation_id = v_ob.id FOR UPDATE';
  v text;
BEGIN
  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1333 test: admin_settle_for_shop is missing';
  END IF;
  IF position(c_ob in v) = 0 OR position(c_q in v) = 0 THEN
    RAISE EXCEPTION '1333 test: admin_settle_for_shop does not carry both locks, so the harness would measure a body with one of them missing';
  END IF;

  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1333 test: admin_resolve_cash_dispute is missing';
  END IF;
  IF position(c_ob in v) = 0 OR position(c_q in v) = 0 THEN
    RAISE EXCEPTION '1333 test: admin_resolve_cash_dispute does not carry both locks, so the harness would measure a body with one of them missing';
  END IF;

  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.merchant_dispute_admin_settlement(uuid,text)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1333 test: merchant_dispute_admin_settlement is missing';
  END IF;
  IF position(c_ob_d in v) = 0 OR position(c_q_d in v) = 0 THEN
    RAISE EXCEPTION '1333 test: merchant_dispute_admin_settlement does not carry both locks, so the order this file reorders the other two doors into cannot be checked against it at all';
  END IF;

  RAISE NOTICE '1333 test: both doors and the third door carry both locks; order is the harness''s claim, not this file''s';
END $$;

ROLLBACK;
