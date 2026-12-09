-- 1262_insurance_zero_hold_release.sql
--
-- A hold of zero cannot be released, and the order under it can never settle.
--
-- WHAT WAS WRONG. 749's capped reserve computed v_cap := LEAST(amount,
-- GREATEST(balance - reserved, 0)) at 749:1467 and then inserted the
-- reservation row at 1469 whatever v_cap was. So a captain with no available
-- cover - the tail of an under-insured batch, driver_accept_batch walking every
-- cash order - left a row in driver_insurance_reservations with amount = 0.00
-- and status 'held'. 907(d) stopped creating new ones (its capped body returns
-- before the insert) and left the rows already there, and no migration in the
-- tree repairs them.
--
-- WHY IT COSTS MONEY. _driver_insurance_release writes the released hold into
-- driver_insurance_ledger as amount = -r.amount (907:304-305), and that column
-- carries CHECK (amount <> 0) at 749:1248. For a zero hold, -0.00 fails the
-- check and the release raises 23514, which aborts the whole transaction it runs
-- inside. The release runs inside the settlement of every path that settles such
-- an order - the remittance QR scan, confirm_handoff, the delivery code,
-- merchant_stop_remittance and admin_settle_from_insurance - and inside the
-- orders trigger on every reassign. So the obligation stays open, the commission
-- is never charged, the guarantee never pays, the QR token is not even spent, and
-- a reassign of the order fails too, which takes dispatch with it. The captain
-- sees a 500 whose only text is a constraint name.
--
-- WHAT THIS DOES, IN TWO PARTS.
--   (a) Repairs the rows. Every reservation still 'held' with amount = 0 is
--       flipped to 'released'. Nothing moved for a zero hold - the capped
--       reserve only added v_cap to accounts.reserved when v_cap > 0
--       (749:1476) - so no balance changes and the repair writes no ledger row.
--       A released row is the truth about it: nothing was ever reserved. The
--       repair is a function so the test can run it against a fixture and show
--       it flips zero rows and only zero rows, and so a keeper can run it again
--       if a row appears; the migration calls it once.
--   (b) Guards the release. The reservation is still flipped to 'released' and
--       the release still returns true, but the ledger row is written only when
--       r.amount <> 0. A hold left at zero by any path now settles instead of
--       aborting.
--
-- NAME. The repair function is _driver_insurance_repair_zero_holds, not a name that
-- begins with _driver_insurance_release. supabase/harness/877_lock_order_harness.sh picks
-- the release body to test with `index($0, "CREATE OR REPLACE FUNCTION
-- public._driver_insurance_release") == 1`, a prefix match on the first such line in the
-- newest migration that defines the release. A helper named
-- _driver_insurance_release_* would be extracted instead of the release, and the harness
-- would fail on the helper's lock order rather than the release's - which is exactly what
-- happened on this branch's first head. The name keeps the prefix out of the harness's way.
--
-- WHAT THIS DOES NOT DO. It does not touch accounts.reserved, because a zero
-- hold never contributed to it. The rollback does not re-hold the repaired rows:
-- that would put the abort back, and 'released' with nothing reserved is the
-- true state.
--
-- NUMBER. Master's high-water was 1258 when this was written, and 1259, 1260 and
-- 1261 are claimed by open PRs #1376, #1383 and #1384, so this took 1262.
--
-- One body changes: _driver_insurance_release as 907 left it. It is pinned
-- before it is replaced, so a body that moved after 907 stops this migration
-- instead of being silently reverted.

-- The body this file replaces, pinned. A mismatch here means the function moved
-- after 907: read the difference and re-pin, do not re-emit.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_insurance_release(uuid,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'd5323c5a812fd35626f03068592d5c6f' OR v_len IS DISTINCT FROM 2155 THEN
    RAISE EXCEPTION '1262 pins the _driver_insurance_release body at md5 d5323c5a812fd35626f03068592d5c6f length 2155 (907:272-309); the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END $pin$;

-- (a) The repair, as a function so it can be exercised and re-run. It returns the
-- number of rows it flipped, so a run over a database that has none returns 0 and
-- says so.
CREATE OR REPLACE FUNCTION public._driver_insurance_repair_zero_holds()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_n integer;
BEGIN
  WITH flipped AS (
    UPDATE public.driver_insurance_reservations
       SET status = 'released', released_at = COALESCE(released_at, now())
     WHERE status = 'held' AND amount = 0
     RETURNING 1
  )
  SELECT count(*)::integer INTO v_n FROM flipped;
  RETURN v_n;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_repair_zero_holds() FROM PUBLIC, anon, authenticated;

DO $repair$
DECLARE v_n integer;
BEGIN
  v_n := public._driver_insurance_repair_zero_holds();
  RAISE NOTICE '1262: released % zero-amount hold(s) that no settlement could release', v_n;
END $repair$;

-- (b) The release, with the journal row behind a zero test. Everything above the
-- tail is 907's body, unchanged.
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
  -- 1262: a hold of zero is not a hold. 749's capped reserve inserted the row
  -- before it tested the amount (749:1467-1469), so a captain with nothing
  -- available left amount = 0 rows in status 'held'. 907(d) stopped creating
  -- them and left the ones already there. Writing -0.00 into
  -- driver_insurance_ledger fails CHECK (amount <> 0) at 749:1248, and that
  -- 23514 aborts the settlement transaction this release runs inside: the QR
  -- scan, confirm_handoff, the delivery code, merchant_stop_remittance,
  -- admin_settle_from_insurance, and the orders trigger on every reassign.
  -- Nothing moved for a zero hold, so there is nothing to journal: the row is
  -- flipped to released above, the account keeps its reserved, and the release
  -- returns true instead of aborting the settlement that called it.
  IF r.amount <> 0 THEN
    INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
    VALUES (v_holder, 'release', p_order, -r.amount, a.balance, GREATEST(a.reserved - r.amount, 0), 'remittance QR scan / cancellation / return');
  END IF;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_release(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- Postcheck: the guard is in the installed body, and no zero-amount hold is left
-- held. Either arm can fail: the first on a body that lost the guard, the second
-- on a repair that did not run.
DO $postcheck$
DECLARE v_src text; v_left integer;
BEGIN
  v_src := pg_get_functiondef('public._driver_insurance_release(uuid,uuid)'::regprocedure);
  IF position('IF r.amount <> 0 THEN' in v_src) = 0 THEN
    RAISE EXCEPTION '1262 postcheck: the installed _driver_insurance_release has no zero-amount guard';
  END IF;
  SELECT count(*)::integer INTO v_left
    FROM public.driver_insurance_reservations WHERE status = 'held' AND amount = 0;
  IF v_left <> 0 THEN
    RAISE EXCEPTION '1262 postcheck: % zero-amount hold(s) are still held after the repair', v_left;
  END IF;
END $postcheck$;
