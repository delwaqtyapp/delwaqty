-- Rollback of 877: restore _driver_insurance_release to the body 749 shipped
-- (reservation lock first, account second).
--
-- Read this before running it: the restored body is the deadlock. Rolling 877
-- back re-opens the 749 lock inversion between _driver_insurance_release and
-- _driver_insurance_consume, so it is only safe while nothing releases and
-- consumes the same captain's insurance concurrently. The rollback is written
-- out in full rather than assembled from the live body, because the live body
-- is the thing being replaced.
--
-- Postcheck at the end asserts the old order is back: the function this
-- rollback leaves behind must be the 749 function, not a half-applied one.

CREATE OR REPLACE FUNCTION public._driver_insurance_release(p_driver uuid, p_order uuid)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.driver_insurance_reservations%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public.driver_insurance_reservations WHERE order_id = p_order AND driver_id = p_driver FOR UPDATE;
  IF NOT FOUND OR r.status <> 'held' THEN RETURN false; END IF;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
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
    RAISE EXCEPTION '877 rollback postcheck: body does not name both tables (accounts at %, reservations at %)', i_acct, i_res;
  END IF;
  IF i_res > i_acct THEN
    RAISE EXCEPTION '877 rollback postcheck: the 749 lock order was not restored (reservations at %, accounts at %)', i_res, i_acct;
  END IF;
END
$do$;
