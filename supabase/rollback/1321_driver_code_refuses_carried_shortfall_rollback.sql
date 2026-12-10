-- Rollback for 1321: restore driver_confirm_settlement to the body it had before this file.
--
-- The restored text is the composed body pinned by the migration: 000_baseline.sql's function with
-- 570's lockout block and 1289's settled_amount stamp, 1621 characters, prosrc md5
-- 31f892fd148935a873f21d41a2e9c7e6. It is restored whole rather than by reversing a string, because
-- a reverse-replace would have to guess at whitespace and would silently do nothing if it guessed
-- wrong.
--
-- TWO BODIES ARE ACCEPTABLE HERE AND NO THIRD ONE IS. The pre-image is what 1321 replaced, prosrc
-- md5 31f892fd148935a873f21d41a2e9c7e6; the post-image is what it installed, prosrc md5
-- 10237b211a681081ccfb1bfa994932b2. A body that is neither belongs to a later change that patched
-- this function after 1321 ran, and restoring the pre-image over it would silently un-apply that
-- change and then report success, because the postcheck would find exactly the pre-image it pinned.
--
-- THE RESTORE IS INSIDE THE GATE, NOT AFTER IT. The first version of this file counted a snippet,
-- returned from the gate when the count was zero, and then ran an unconditional CREATE OR REPLACE
-- below it: a RETURN ends a DO block, not the file. So a body that did not contain the snippet was
-- announced as "nothing to roll back" and then overwritten anyway, with the two-body comparison
-- skipped because it sat below the RETURN. The comparison is now the only thing that decides, and
-- the restore is an EXECUTE inside the same block, so no statement after a gate can run when the
-- gate says no.

DO $rb$
DECLARE
  v_md5 text;
  v_pre constant text := $def$
CREATE OR REPLACE FUNCTION public.driver_confirm_settlement(p_obligation_id uuid, p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ob public.driver_obligations%ROWTYPE;
BEGIN
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.drivers d WHERE d.id = v_ob.driver_id AND d.user_id = auth.uid()
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_ob.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_ob.settlement_locked_until IS NOT NULL AND v_ob.settlement_locked_until > now() THEN -- 570
    RETURN jsonb_build_object('ok', false, 'code', 'LOCKED', 'locked_until', v_ob.settlement_locked_until);
  END IF;
  IF v_ob.settlement_code IS NULL OR v_ob.settlement_code IS DISTINCT FROM btrim(COALESCE(p_code, '')) THEN
    UPDATE public.driver_obligations
       SET settlement_attempts = settlement_attempts + 1,
           settlement_locked_until = CASE WHEN settlement_attempts + 1 >= 5
                                          THEN now() + interval '10 minutes' ELSE NULL END,
           updated_at = now()
     WHERE id = p_obligation_id;
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CODE');
  END IF;
  UPDATE public.driver_obligations
     SET status = 'settled', settled_at = now(), settled_via = 'admin_code',
         settled_amount = v_ob.amount, actual_amount = v_ob.amount, shortfall = 0,
         settlement_code = NULL, updated_at = now()
   WHERE id = p_obligation_id;
  RETURN jsonb_build_object('ok', true);
END;
$function$;
$def$;
BEGIN
  SELECT md5(p.prosrc) INTO v_md5 FROM pg_proc p
   WHERE p.oid = 'public.driver_confirm_settlement(uuid,text)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1321 rollback: public.driver_confirm_settlement(uuid,text) does not exist, so there is nothing to restore';
  END IF;
  -- The pre-image already installed: 1321 was never applied, or this rollback has already run.
  -- Nothing is written, and nothing below this RETURN can run, because there is nothing below it.
  IF v_md5 = '31f892fd148935a873f21d41a2e9c7e6' THEN
    RAISE NOTICE '1321 rollback: the installed body is the pre-image already; nothing to roll back';
    RETURN;
  END IF;
  -- Any other body owns this function now, whether it carries the refusal or not. Comparing the
  -- whole body is the only test that can tell "1321 installed this" from "something else did".
  IF v_md5 <> '10237b211a681081ccfb1bfa994932b2' THEN
    RAISE EXCEPTION '1321 rollback: the installed body is neither the pre-image nor the post-image (prosrc md5 %), so a later change owns this function and rolling 1321 back would silently un-apply it. Nothing has been changed by this attempt.', v_md5;
  END IF;
  EXECUTE v_pre;
END
$rb$;

DO $pc$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.driver_confirm_settlement(uuid,text)'::regprocedure);
  IF position('CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE' in v_def) > 0 THEN
    RAISE EXCEPTION '1321 rollback postcheck: the carried-shortfall refusal is still in the body';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.driver_confirm_settlement(uuid,text)'::regprocedure))
     <> '31f892fd148935a873f21d41a2e9c7e6' THEN
    RAISE EXCEPTION '1321 rollback postcheck: the restored body is not the pre-image this file pinned';
  END IF;
END
$pc$;
