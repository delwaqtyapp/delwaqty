-- Rollback for 1321: restore driver_confirm_settlement to the body it had before this file.
--
-- The restored text is the composed body pinned by the migration: 000_baseline.sql's function with
-- 570's lockout block and 1289's settled_amount stamp, 1621 characters, prosrc md5
-- 31f892fd148935a873f21d41a2e9c7e6. It is restored whole rather than by reversing a string, because
-- a reverse-replace would have to guess at whitespace and would silently do nothing if it guessed
-- wrong.
--
-- TWO BODIES ARE ACCEPTABLE HERE AND NO THIRD ONE IS. The pre-image is what 1321 replaced; the
-- post-image is what it installed, prosrc md5 10237b211a681081ccfb1bfa994932b2. A body that is neither belongs to a later
-- change that patched this function after 1321 ran, and restoring the pre-image over it would
-- silently un-apply that change and then report success, because the postcheck would find exactly
-- the pre-image it pinned.

DO $pre$
DECLARE v_def text; v_n integer;
  v_ref constant text := $q$  IF v_ob.carried_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE', 'settled', false);
  END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public.driver_confirm_settlement(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_ref, ''))) / length(v_ref);
  -- Nothing to undo unless this file's refusal is installed. The early return is keyed on the
  -- absence of the change, which is the only state where a rollback has no work.
  IF v_n = 0 THEN
    RAISE NOTICE '1321 rollback: driver_confirm_settlement carries no carried-shortfall refusal; nothing to roll back';
    RETURN;
  END IF;
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1321 rollback: the refusal appears % times, so this is not the body 1321 wrote; nothing has been changed', v_n;
  END IF;
  -- The pair. A body that carries the refusal and is not the post-image belongs to a later change
  -- that kept the refusal and patched something else; restoring the pre-image over it would
  -- silently un-apply that change.
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.driver_confirm_settlement(uuid,text)'::regprocedure))
     <> '10237b211a681081ccfb1bfa994932b2' THEN
    RAISE EXCEPTION '1321 rollback: the installed body carries the refusal but is not the post-image (prosrc md5 %), so a later change owns this function and rolling 1321 back would silently un-apply it. Nothing has been changed by this attempt.', md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.driver_confirm_settlement(uuid,text)'::regprocedure));
  END IF;
END
$pre$;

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
