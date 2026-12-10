-- Rollback for 1342: put both predicates back to the shape 749 and 1227 shipped,
-- where the COALESCE wraps the column and a missing settings row returns NULL.
--
-- This rollback restores a known defect. It exists so 1342 is reversible, not
-- because the pre-1342 shape is correct. If it is ever run, the guard that should
-- refuse a closed feature will be skipped again whenever the row is missing.
--
-- Both bodies are restored exactly as they were, and the post-check pins them:
--   _insurance_enabled()            212  5a68c8e8864326c7e63d0dd39952b41b
--   _merchant_insurance_enabled()    99  0a67cd7ad71cebf2bda9e0c543d14138
-- The 1342 bodies it replaces are pinned first, so a rollback run against a body
-- this file was not cut against refuses instead of writing over it.
--
-- No top-level BEGIN/COMMIT (tool/migration_txn_lint.sh).

DO $pre1342rb$
DECLARE v_len int; v_md5 text;
BEGIN
  SELECT length(prosrc), md5(prosrc) INTO v_len, v_md5 FROM pg_proc WHERE oid='public._insurance_enabled()'::regprocedure;
  IF v_len <> 306 OR v_md5 <> '4882ea68c72418b0950cf073b4db63f2' THEN
    RAISE EXCEPTION '1342 rollback pre-image changed: _insurance_enabled() is % / %', v_len, v_md5;
  END IF;
  SELECT length(prosrc), md5(prosrc) INTO v_len, v_md5 FROM pg_proc WHERE oid='public._merchant_insurance_enabled()'::regprocedure;
  IF v_len <> 193 OR v_md5 <> '62d9123730feb3719c68bccee8bd9666' THEN
    RAISE EXCEPTION '1342 rollback pre-image changed: _merchant_insurance_enabled() is % / %', v_len, v_md5;
  END IF;
END $pre1342rb$;

CREATE OR REPLACE FUNCTION public._insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- false when the row is missing: a deleted settings row must not silently arm
  -- a guard the product cannot satisfy.
  SELECT COALESCE(insurance_enabled, false) FROM public.insurance_settings WHERE id = 1;
$function$;
REVOKE ALL ON FUNCTION public._insurance_enabled() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._merchant_insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(merchant_insurance_enabled, false) FROM public.insurance_settings WHERE id = 1;
$function$;
REVOKE ALL ON FUNCTION public._merchant_insurance_enabled() FROM PUBLIC, anon, authenticated;

DO $post1342rb$
DECLARE v_len int; v_md5 text;
BEGIN
  SELECT length(prosrc), md5(prosrc) INTO v_len, v_md5 FROM pg_proc WHERE oid='public._insurance_enabled()'::regprocedure;
  IF v_len <> 212 OR v_md5 <> '5a68c8e8864326c7e63d0dd39952b41b' THEN
    RAISE EXCEPTION '1342 rollback post-check: _insurance_enabled() is % / %, not the pre-1342 body', v_len, v_md5;
  END IF;
  SELECT length(prosrc), md5(prosrc) INTO v_len, v_md5 FROM pg_proc WHERE oid='public._merchant_insurance_enabled()'::regprocedure;
  IF v_len <> 99 OR v_md5 <> '0a67cd7ad71cebf2bda9e0c543d14138' THEN
    RAISE EXCEPTION '1342 rollback post-check: _merchant_insurance_enabled() is % / %', v_len, v_md5;
  END IF;
END $post1342rb$;
