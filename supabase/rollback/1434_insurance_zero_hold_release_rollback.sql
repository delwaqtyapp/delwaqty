-- 1434_insurance_zero_hold_release_rollback.sql
--
-- Puts _driver_insurance_release back to 907's body, byte for byte, and drops the
-- repair helper. The data repair is NOT reversed: flipping a zero-amount hold
-- back to 'held' would restore the 23514 that aborts the settlement of that
-- order, and 'released' with nothing ever reserved is the true state of those
-- rows. Re-applying the migration after this rollback flips nothing, because
-- there is nothing left in status 'held' with amount = 0 unless something wrote
-- one in between.

-- WHICH BODY TO PUT BACK, and why this is read rather than assumed. 1434 installs its own body
-- (20306c3e/3020) on BOTH paths it can find, so the installed body cannot say which one it replaced. It
-- records the pre-image in a comment on the function instead, and this rollback restores THAT one.
--   * Production: the pre-image was 907's d5323c5a/2155, and restoring it is the undo.
--   * A chain that applied 1262 first: the pre-image was 1262's e8c39fdf/3020. Restoring 907's body there
--     would revert 1262 - removing the zero-amount guard from a database that had it, which is undoing
--     more than this migration did and reintroducing the defect this file exists to remove. This rollback
--     REFUSES on that path and says what to do instead.
-- No comment means the pre-image is unknown (an older body, or a hand edit), and it refuses rather than
-- guessing.
DO $preimage$
DECLARE v_pre text; v_md5 text; v_len integer;
BEGIN
  v_pre := COALESCE(obj_description('public._driver_insurance_release(uuid,uuid)'::regprocedure, 'pg_proc'), '');
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_insurance_release(uuid,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '20306c3edb457c1380cda32dab092899' OR v_len IS DISTINCT FROM 3020 THEN
    RAISE EXCEPTION '1434 rollback pins the installed body at what 1434 installs, md5 20306c3edb457c1380cda32dab092899 length 3020; the installed body is md5 % length %. Read the difference and re-pin before rolling back.', v_md5, v_len;
  END IF;
  IF v_pre = '1434 pre-image: md5 d5323c5a812fd35626f03068592d5c6f length 2155' THEN
    RAISE NOTICE '1434 rollback: production path - restoring 907''s body, which is what this database ran before 1434';
  ELSIF v_pre = '1434 pre-image: md5 e8c39fdf53bdba1bd4b6f226f1cdd1ad length 3020' THEN
    RAISE EXCEPTION '1434 rollback REFUSED: this database''s pre-1434 body was 1262''s (md5 e8c39fdf, length 3020), and this rollback only knows how to restore 907''s. Restoring it would revert 1262 and take the zero-amount guard back out. To undo 1434 here, re-apply 1262 after it, or rebuild the chain; do not run this file.';
  ELSE
    RAISE EXCEPTION '1434 rollback REFUSED: the pre-image comment on _driver_insurance_release is missing or unrecognised (%), so this rollback cannot tell which body to restore. Nothing was changed.', COALESCE(NULLIF(v_pre, ''), '(no comment)');
  END IF;
END $preimage$;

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

DROP FUNCTION IF EXISTS public._driver_insurance_repair_zero_holds();

-- The record. A rollback that ran is a fact the registry cannot carry: the
-- registry row stays after a rollback, so this table is the only place that says
-- the fix is gone. Written only when the post-state is the one this rollback
-- installs - 907's body back at its pin, the repair helper dropped. If something
-- above raised and continued, the record stays absent, which is the true
-- statement.
DO $record$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._driver_insurance_release(uuid,uuid)'::regprocedure;
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL
     AND v_md5 = 'd5323c5a812fd35626f03068592d5c6f' AND v_len = 2155
     AND to_regprocedure('public._driver_insurance_repair_zero_holds()') IS NULL
  THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1434', 'rolled back 1434: _driver_insurance_release is back at 907''s body (md5 d5323c5a812fd35626f03068592d5c6f, length 2155) with no zero-amount guard, and _driver_insurance_repair_zero_holds() is dropped. The data repair is not reversed: a zero hold flipped back to held would restore the 23514 that aborts the settlement of that order, and released with nothing ever reserved is the true state of those rows')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;

-- The record is spent once the body is back.
COMMENT ON FUNCTION public._driver_insurance_release(uuid, uuid) IS NULL;
