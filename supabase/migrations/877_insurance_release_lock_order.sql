-- 877 — _driver_insurance_release takes the account lock before the
-- reservation, matching every other path that touches these two rows.
--
-- 749 (749_settlement_fix.sql, _driver_insurance_release) locked the
-- reservation row first and the account row second. Its siblings in the same
-- file do the opposite: _driver_insurance_consume locks the account at
-- 749:1527 and the reservation at 749:1530, and _driver_insurance_reserve /
-- _driver_insurance_reserve_capped lock the account at 749:1417 and 749:1466
-- before they insert the reservation. (Those numbers were re-derived by
-- reading those lines at master 82b8c567; the function name is the durable handle.) Two lock orders over the same two rows
-- is a deadlock, not a slowdown: a release (remittance QR scan, cancellation,
-- return) that meets a consume for the same captain and order closes the
-- cycle, and the deadlock detector aborts one of them. One captain holding
-- several orders at once is ordinary traffic, so the meeting is ordinary too.
--
-- This migration re-emits the function with the two locks swapped and nothing
-- else changed: same idempotent early return, same ledger row, same grants.
--
-- THE RULE, for whoever adds a third path: a function that touches a
-- driver_insurance_reservations row takes the driver_insurance_accounts row
-- for that driver first. Account, then reservation, always. In 894's global
-- settlement order that puts the insurance pair between direct_handoffs and
-- merchant_commission_accounts, account first.
--
-- Proof: supabase/harness/877_lock_order_harness.sh applies the shipped body
-- of the 749 revision and of this one to two real sessions, and shows the
-- deadlock (40P01) on the old order and a block-then-complete on this one. A
-- third connection probes the reservation row FOR UPDATE NOWAIT while the
-- release is blocked, so which lock the release took first is observed, not
-- inferred from a stopwatch.

CREATE OR REPLACE FUNCTION public._driver_insurance_release(p_driver uuid, p_order uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.driver_insurance_reservations%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE;
BEGIN
  -- Lock order (877): the account first, then the reservation. FOUND below
  -- still refers to the reservation lookup, which is the one that decides.
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
  SELECT * INTO r FROM public.driver_insurance_reservations WHERE order_id = p_order AND driver_id = p_driver FOR UPDATE;
  IF NOT FOUND OR r.status <> 'held' THEN RETURN false; END IF;
  UPDATE public.driver_insurance_reservations SET status = 'released', released_at = now()
   WHERE order_id = p_order;
  UPDATE public.driver_insurance_accounts SET reserved = GREATEST(reserved - r.amount, 0), updated_at = now()
   WHERE driver_id = p_driver;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (p_driver, 'release', p_order, -r.amount, a.balance, GREATEST(a.reserved - r.amount, 0), 'remittance QR scan / cancellation / return')
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_release(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- Postcheck: the deployed body really does take the account before the
-- reservation. Read the body after BEGIN so the DECLARE line (which names the
-- reservation type first) cannot satisfy the check.
DO $do$
DECLARE
  v_src  text;
  v_body text;
  i_acct int;
  i_res  int;
BEGIN
  v_src  := pg_get_functiondef('public._driver_insurance_release(uuid,uuid)'::regprocedure);
  v_body := substr(v_src, position('BEGIN' in v_src));
  i_acct := position('public.driver_insurance_accounts' in v_body);
  i_res  := position('public.driver_insurance_reservations' in v_body);
  IF i_acct = 0 OR i_res = 0 THEN
    RAISE EXCEPTION '877 postcheck: body does not name both tables (accounts at %, reservations at %)', i_acct, i_res;
  END IF;
  IF i_acct > i_res THEN
    RAISE EXCEPTION '877 postcheck: _driver_insurance_release still takes the reservation before the account (accounts at %, reservations at %)', i_acct, i_res;
  END IF;
END
$do$;
