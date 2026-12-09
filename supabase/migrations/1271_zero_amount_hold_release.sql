-- 1271: the insurance release survives a zero-amount hold.
--
-- THE DEFECT. _driver_insurance_release ends by journaling the movement:
--   INSERT INTO public.driver_insurance_ledger (... amount ...) VALUES (..., -r.amount, ...)
-- driver_insurance_ledger.amount carries CHECK (amount <> 0) at 749:1253, so a hold with amount = 0
-- makes that insert raise 23514. 749's capped reserve created exactly those rows - a batch whose
-- tail exceeded the captain's available cover left a 'held' row worth 0 - and 907 stopped creating
-- new ones without repairing the ones already there.
--
-- The release runs inside the settlement transaction of the QR scan, confirm_handoff, the delivery
-- code, merchant_stop_remittance and admin_settle_from_insurance, and inside the orders trigger on
-- every reassign. An order carrying such a row can therefore never settle and can never be
-- reassigned, and the failure is a 23514 that names a constraint and nothing else, arriving days
-- after the row was written.
--
-- NO DATA TO REPAIR TODAY, AND THAT IS WHY THIS IS A GUARD. Production has never written a row to
-- any insurance table: the ledger, the accounts, the reservations, the top-ups, the shortfall
-- events, the withdrawals and both merchant sides are all empty, and pg_stat_user_tables agrees -
-- consistent with insurance_settings.insurance_enabled being false since 6 December. Staging
-- cannot answer at all: its registry stops at 877 and these tables arrive later, so they do not
-- exist there. The repair below therefore repairs zero rows in every environment that can be seen
-- from here. It stays because a database that ran 749 before 907 could hold rows nobody can see
-- from here, and a repair that is a no-op today is cheap insurance against one that is not.
--
-- WHAT THIS DOES.
--   1. Repairs the rows: a 'held' reservation worth 0 becomes 'released'. No ledger row is written
--      for it, because a zero movement is not a movement and the constraint is right to say so.
--      reserved does not move either: a zero hold contributed nothing to it.
--   2. The guard, which is the load-bearing half: _driver_insurance_release skips the journal row
--      when r.amount = 0 and still releases the hold, so the settlement completes instead of
--      aborting. Every non-zero hold behaves exactly as 907 left it.
-- The repair fixes what exists. The guard is what makes turning the insurance switch on safe,
-- because the switch going on is the first time any of this runs against real money.
--
-- Rollback: supabase/rollback/1271_zero_amount_hold_release_rollback.sql
-- DEPENDENCIES.txt: 1271 requires 749 907 (it replaces the body 907 leaves behind).

-- 1. Repair. Zero rows expected; the NOTICE records what it actually found, so the deploy log says
-- which environment it ran in rather than assuming.
DO $m1271_repair$
DECLARE v_n integer;
BEGIN
  UPDATE public.driver_insurance_reservations
     SET status = 'released', released_at = COALESCE(released_at, now())
   WHERE status = 'held' AND amount = 0;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF EXISTS (SELECT 1 FROM public.driver_insurance_reservations WHERE status = 'held' AND amount = 0) THEN
    RAISE EXCEPTION '1271: zero-amount holds are still held after the repair';
  END IF;
  RAISE NOTICE '1271: released % zero-amount held reservation(s); zero is the expected count in every environment we can see', v_n;
END
$m1271_repair$;

-- 2. The guard. The 907 body is pinned before it is replaced, so the applier refuses a body it does
-- not recognise rather than replacing something else.
DO $m1271_a$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_insurance_release(uuid,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'd5323c5a812fd35626f03068592d5c6f' OR v_len IS DISTINCT FROM 2155 THEN
    RAISE EXCEPTION '1271 pins the _driver_insurance_release body at md5 d5323c5a812fd35626f03068592d5c6f length 2155; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END
$m1271_a$;

CREATE OR REPLACE FUNCTION public._driver_insurance_release(p_driver uuid, p_order uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.driver_insurance_reservations%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE;
        v_holder uuid;
BEGIN
  -- 907(b): the reservation row names the captain whose cover is frozen, and a
  -- reassign moves that row (749:1437-1445). The caller's name does not move:
  -- 894's handoff hook passes direct_handoffs.driver_id and a settlement path
  -- passes ob.driver_id, and no reassign updates either. Looking the hold up by
  -- (order, captain) therefore found nothing after a reassign, returned false,
  -- and left the current captain's cover held for ever. The order is the
  -- identity of the hold; the captain is an attribute of it.
  SELECT driver_id INTO v_holder
    FROM public.driver_insurance_reservations WHERE order_id = p_order;
  IF v_holder IS NULL THEN RETURN false; END IF;
  IF p_driver IS NOT NULL AND p_driver <> v_holder THEN
    RAISE WARNING '907: release called for captain % on order %, whose hold belongs to captain % - releasing the holder', p_driver, p_order, v_holder;
  END IF;
  -- Lock order (877): the account first, then the reservation. The lookup above
  -- is unlocked, so the locked read below repeats the holder: if the row moved
  -- between the two, this call finds nothing and returns false rather than
  -- decrementing an account that does not hold it.
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = v_holder FOR UPDATE;
  SELECT * INTO r FROM public.driver_insurance_reservations
   WHERE order_id = p_order AND driver_id = v_holder FOR UPDATE;
  IF NOT FOUND OR r.status <> 'held' THEN RETURN false; END IF;
  UPDATE public.driver_insurance_reservations SET status = 'released', released_at = now()
   WHERE order_id = p_order;
  UPDATE public.driver_insurance_accounts SET reserved = GREATEST(reserved - r.amount, 0), updated_at = now()
   WHERE driver_id = v_holder;
  -- 1271: a hold of zero releases nothing, so there is no movement to journal. 749's capped
  -- reserve wrote these rows for the under-insured tail of a batch; 907 stopped creating them but
  -- did not repair the ones already there, and the insert below then raised 23514 against
  -- driver_insurance_ledger's CHECK (amount <> 0) - inside the settlement transaction, days after
  -- the row was written. The hold is released above; only the journal row is skipped, because a
  -- zero movement is not a movement and the constraint is telling the truth.
  IF r.amount = 0 THEN RETURN true; END IF;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (v_holder, 'release', p_order, -r.amount, a.balance, GREATEST(a.reserved - r.amount, 0), 'remittance QR scan / cancellation / return');
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_release(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- Postchecks: the repair left nothing to release, and the guard is in the installed body.
DO $m1271_pc$
DECLARE v_n integer; v_md5 text;
BEGIN
  SELECT count(*) INTO v_n FROM public.driver_insurance_reservations WHERE status = 'held' AND amount = 0;
  IF v_n <> 0 THEN
    RAISE EXCEPTION '1271 postcheck: % zero-amount hold(s) are still held', v_n;
  END IF;

  -- The installed body, by md5: this is the assertion that detects a later file replacing it, and
  -- the reason the test pins the same value.
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public._driver_insurance_release(uuid,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'bd24be65212e3ed8b8cd7d22fe251479' THEN
    RAISE EXCEPTION '1271 postcheck: the installed _driver_insurance_release body is md5 %, not the body this file installs', v_md5;
  END IF;
  RAISE NOTICE '1271: a zero-amount hold releases without a journal row, and every other hold journals as before';
END
$m1271_pc$;
