-- Rollback for 1328: restore admin_waive_obligation to the body it had before this file.
--
-- Restored whole, not by reversing a string: the pre-image is 361's body, 621 characters, prosrc md5
-- 754beb541eca626eb7ac3be87281d6fa.
--
-- TWO BODIES ARE ACCEPTABLE HERE AND NO THIRD ONE IS. The pre-image is what 1328 replaced; the
-- post-image is what it installed, prosrc md5 258028b2b1ae52056237580afc28fb7a. A body that is neither belongs to a later
-- change that patched this function after 1328 ran, and restoring the pre-image over it would
-- silently un-apply that change and then report success, because the postcheck would find exactly
-- the pre-image it pinned.

DO $pre$
DECLARE v_src text; v_md5 text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.admin_waive_obligation(uuid,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1328 rollback: public.admin_waive_obligation(uuid,text) does not exist';
  END IF;
  v_md5 := md5(v_src);
  IF v_md5 = '754beb541eca626eb7ac3be87281d6fa' THEN
    RAISE NOTICE '1328 rollback: the installed body is the pre-image, so this file is not applied; nothing to roll back';
    RETURN;
  END IF;
  IF v_md5 <> '258028b2b1ae52056237580afc28fb7a' THEN
    RAISE EXCEPTION '1328 rollback: the installed body is neither the pre-image (754beb541eca626eb7ac3be87281d6fa) nor the post-image (258028b2b1ae52056237580afc28fb7a), so a later change owns this function and rolling 1328 back would silently un-apply it. Nothing has been changed by this attempt.';
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.admin_waive_obligation(p_obligation_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  UPDATE public.driver_obligations
     SET status = 'waived', updated_at = now()
   WHERE id = p_obligation_id AND status IN ('open','disputed');
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  PERFORM public.log_admin_action('OBLIGATION_WAIVED', 'driver_obligation',
    p_obligation_id::text, NULL, jsonb_build_object('reason', p_reason), p_reason, 'GLOBAL');
  RETURN jsonb_build_object('ok', true);
END;
$function$;

DO $pc$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.admin_waive_obligation(uuid,text)'::regprocedure);
  IF position('CARRIED_SHORTFALL_NOT_WAIVED' in v_def) > 0 THEN
    RAISE EXCEPTION '1328 rollback postcheck: the carried-shortfall refusal is still in the body';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_waive_obligation(uuid,text)'::regprocedure))
     <> '754beb541eca626eb7ac3be87281d6fa' THEN
    RAISE EXCEPTION '1328 rollback postcheck: the restored body is not the pre-image this file pinned';
  END IF;
END
$pc$;
