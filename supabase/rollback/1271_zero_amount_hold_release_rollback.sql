-- Rollback for 1271: put _driver_insurance_release back to the body 907 left behind, and leave the
-- repaired reservations as they are. The repair is not reversible and does not need to be: a
-- released zero-amount hold held nothing, so restoring it to 'held' would only recreate the rows
-- that make an order unsettleable.
--
-- The body is pinned at the md5 and length 1271 installs first, so this refuses a body it does not
-- recognise rather than restoring over something else. Restoring this reinstates the 23514: any
-- order that still carries a zero-amount held row cannot settle or be reassigned.

DO $r1271_a$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_insurance_release(uuid,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'bd24be65212e3ed8b8cd7d22fe251479' OR v_len IS DISTINCT FROM 2756 THEN
    RAISE EXCEPTION 'rollback 1271 pins the _driver_insurance_release body at md5 bd24be65212e3ed8b8cd7d22fe251479 length 2756; the installed body is md5 % length %. Read the difference before rolling back.', v_md5, v_len;
  END IF;
END
$r1271_a$;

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
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (v_holder, 'release', p_order, -r.amount, a.balance, GREATEST(a.reserved - r.amount, 0), 'remittance QR scan / cancellation / return');
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_insurance_release(uuid, uuid) FROM PUBLIC, anon, authenticated;

DO $r1271_pc$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public._driver_insurance_release(uuid,uuid)'::regprocedure);
  IF position('IF r.amount = 0 THEN RETURN true; END IF;' IN v_def) > 0 THEN
    RAISE EXCEPTION 'rollback 1271 postcheck: the zero-amount guard is still in the body';
  END IF;
  RAISE NOTICE 'rollback 1271: _driver_insurance_release is back to the 907 body';
END
$r1271_pc$;
