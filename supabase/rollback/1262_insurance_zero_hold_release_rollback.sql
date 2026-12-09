-- 1262_insurance_zero_hold_release_rollback.sql
--
-- Puts _driver_insurance_release back to 907's body, byte for byte, and drops the
-- repair helper. The data repair is NOT reversed: flipping a zero-amount hold
-- back to 'held' would restore the 23514 that aborts the settlement of that
-- order, and 'released' with nothing ever reserved is the true state of those
-- rows. Re-applying the migration after this rollback flips nothing, because
-- there is nothing left in status 'held' with amount = 0 unless something wrote
-- one in between.

-- The body this rollback replaces, pinned: the one 1262 installed.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_insurance_release(uuid,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'e8c39fdf53bdba1bd4b6f226f1cdd1ad' OR v_len IS DISTINCT FROM 3020 THEN
    RAISE EXCEPTION '1262 rollback pins the installed _driver_insurance_release body at md5 e8c39fdf53bdba1bd4b6f226f1cdd1ad length 3020; the installed body is md5 % length %. Read the difference and re-pin before rolling back.', v_md5, v_len;
  END IF;
END $pin$;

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

DROP FUNCTION IF EXISTS public._driver_insurance_release_zero_holds();
