-- Rollback for 1418. No BEGIN/COMMIT: the applier wraps this.
--
-- WHAT THIS UNDOES. _trg_wallet_lock_merchant_write gained one lock statement and a three-line comment.
-- The reverse removes exactly that text and then PROVES the result against the pre-image 1418 pinned by
-- md5 and length, so a body that has moved since raises instead of being called restored.

DO $undo$
DECLARE
  v_def text;
  v_new text;
  v_lock constant text := E'  -- 1418: hold the row the state is read from, so a charge cannot land between the read and the\n  -- write. FOR SHARE conflicts with the charge''s FOR NO KEY UPDATE. Locks nothing if the account row\n  -- does not exist yet - see the header.\n  PERFORM 1 FROM public.merchant_commission_accounts WHERE merchant_id = v_m FOR SHARE;\n  ';
  v_md5 text;
  v_len integer;
BEGIN
  SELECT pg_get_functiondef('public._trg_wallet_lock_merchant_write()'::regprocedure) INTO v_def;
  IF position(v_lock in v_def) = 0 THEN
    RAISE EXCEPTION '1418 rollback: the trigger does not carry the lock block 1418 inserted, so this is not the body 1418 produced - read it before rolling anything back';
  END IF;
  v_new := replace(v_def, v_lock, '');
  EXECUTE v_new;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._trg_wallet_lock_merchant_write()'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'c85715d5872f9043841e9da022f01ae3' OR v_len IS DISTINCT FROM 2624 THEN
    RAISE EXCEPTION '1418 rollback: the restored trigger is md5 % length %, not the pinned pre-image c85715d5872f9043841e9da022f01ae3 / 2624. Refusing to call this a restore.', v_md5, v_len;
  END IF;
END
$undo$;

DO $notice$
BEGIN
  RAISE NOTICE '1418 rolled back: the wallet lock reads the state without holding the account row again, so a commission charge can land between the read and the write on all five tables it guards.';
END
$notice$;
