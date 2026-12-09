-- Rollback for 1267: put both insurance switches back to the bodies 749 and 1227 left behind.
-- Each body is pinned at the md5 and length 1267 installs first, so this refuses a body it does
-- not recognise rather than restoring over something else. Restoring this reinstates the defect:
-- over a missing settings row both functions answer NULL, NOT NULL is NULL, and every guard that
-- reads them proceeds as though the switch were ON. That is what a rollback is for; it is not a
-- safe state to sit in.

DO $r1267_a$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._insurance_enabled()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '9049b8e08ae601902c9fc10a646895bb' OR v_len IS DISTINCT FROM 377 THEN
    RAISE EXCEPTION 'rollback 1267 pins the _insurance_enabled body at md5 9049b8e08ae601902c9fc10a646895bb length 377; the installed body is md5 % length %. Read the difference before rolling back.', v_md5, v_len;
  END IF;
END
$r1267_a$;

CREATE OR REPLACE FUNCTION public._insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- false when the row is missing: a deleted settings row must not silently arm
  -- a guard the product cannot satisfy.
  SELECT COALESCE(insurance_enabled, false) FROM public.insurance_settings WHERE id = 1;
$function$;
REVOKE ALL ON FUNCTION public._insurance_enabled() FROM PUBLIC, anon, authenticated;

DO $r1267_b$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._merchant_insurance_enabled()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '055d66e6d0a2824c19efcdae4de8ff76' OR v_len IS DISTINCT FROM 332 THEN
    RAISE EXCEPTION 'rollback 1267 pins the _merchant_insurance_enabled body at md5 055d66e6d0a2824c19efcdae4de8ff76 length 332; the installed body is md5 % length %. Read the difference before rolling back.', v_md5, v_len;
  END IF;
END
$r1267_b$;

CREATE OR REPLACE FUNCTION public._merchant_insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(merchant_insurance_enabled, false) FROM public.insurance_settings WHERE id = 1;
$function$;
REVOKE ALL ON FUNCTION public._merchant_insurance_enabled() FROM PUBLIC, anon, authenticated;

DO $r1267_pc$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public._insurance_enabled()'::regprocedure);
  IF position('COALESCE(insurance_enabled, false)' IN v_def) = 0 THEN
    RAISE EXCEPTION 'rollback 1267 postcheck: _insurance_enabled is not back to the 749 body';
  END IF;
  v_def := pg_get_functiondef('public._merchant_insurance_enabled()'::regprocedure);
  IF position('COALESCE(merchant_insurance_enabled, false)' IN v_def) = 0 THEN
    RAISE EXCEPTION 'rollback 1267 postcheck: _merchant_insurance_enabled is not back to the 1227 body';
  END IF;
  RAISE NOTICE 'rollback 1267: both switches are back to the bodies that answer NULL over a missing row';
END
$r1267_pc$;
