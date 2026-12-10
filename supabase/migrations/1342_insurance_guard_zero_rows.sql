-- 1342: a missing insurance_settings row must read as OFF, not as NULL.
--
-- 749 wrote the intent and shipped the opposite. Its own comment says
-- "false when the row is missing: a deleted settings row must not silently arm a
-- guard the product cannot satisfy", and the line under it reads
--   SELECT COALESCE(insurance_enabled, false) FROM public.insurance_settings WHERE id = 1;
-- 1227 copied the same shape for the merchant switch.
--
-- The COALESCE wraps the COLUMN, not the subquery. With the row missing the FROM
-- yields no rows, so the function returns NULL and the COALESCE never runs. Every
-- caller is written as
--   IF NOT public._insurance_enabled() THEN RETURN ... 'CAPTAIN_INSURANCE_OFF'
-- and NOT NULL is NULL, so the IF does not fire and the RPC goes on to settle as
-- though insurance were on. Nineteen functions in public read one of these two
-- predicates: admin_settle_from_insurance, admin_settle_customer_refund_from_
-- merchant_insurance, admin_settle_customer_refusal, merchant_accept_underinsured_
-- captain, driver_accept_batch, _trg_order_driver_insurance_reserve and thirteen
-- more.
--
-- Latent today because nothing deletes the row. That is a fact about the current
-- tree, not a control.
--
-- 1342 moves the COALESCE outside the subquery: one line per function, no other
-- change. While the row exists both functions return exactly what they return
-- today; the post-check pins below prove the bodies are the only thing that moved.
--
-- Pre-images on master 3c420ae7 (prosrc length / md5, leading newline included):
--   _insurance_enabled()            212  5a68c8e8864326c7e63d0dd39952b41b
--   _merchant_insurance_enabled()    99  0a67cd7ad71cebf2bda9e0c543d14138
-- Post-images after this file:
--   _insurance_enabled()            306  4882ea68c72418b0950cf073b4db63f2
--   _merchant_insurance_enabled()   193  62d9123730feb3719c68bccee8bd9666
--
-- No top-level BEGIN/COMMIT (tool/migration_txn_lint.sh).

-- Pre-image pins: refuse to patch a body this file was not cut against.
DO $pre1342$
DECLARE v_len int; v_md5 text;
BEGIN
  SELECT length(prosrc), md5(prosrc) INTO v_len, v_md5 FROM pg_proc WHERE oid='public._insurance_enabled()'::regprocedure;
  IF v_len <> 212 OR v_md5 <> '5a68c8e8864326c7e63d0dd39952b41b' THEN
    RAISE EXCEPTION '1342 pre-image changed: _insurance_enabled() is % / %', v_len, v_md5;
  END IF;
  SELECT length(prosrc), md5(prosrc) INTO v_len, v_md5 FROM pg_proc WHERE oid='public._merchant_insurance_enabled()'::regprocedure;
  IF v_len <> 99 OR v_md5 <> '0a67cd7ad71cebf2bda9e0c543d14138' THEN
    RAISE EXCEPTION '1342 pre-image changed: _merchant_insurance_enabled() is % / %', v_len, v_md5;
  END IF;
END $pre1342$;

CREATE OR REPLACE FUNCTION public._insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- false when the row is missing: a deleted settings row must not silently arm
  -- a guard the product cannot satisfy.
  -- 1342: the COALESCE belongs outside the subquery, or a missing row returns NULL.
  SELECT COALESCE((SELECT insurance_enabled FROM public.insurance_settings WHERE id = 1), false);
$function$;
REVOKE ALL ON FUNCTION public._insurance_enabled() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._merchant_insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1342: the COALESCE belongs outside the subquery, or a missing row returns NULL.
  SELECT COALESCE((SELECT merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1), false);
$function$;
REVOKE ALL ON FUNCTION public._merchant_insurance_enabled() FROM PUBLIC, anon, authenticated;

-- Post-check: the bodies are the pinned ones, they read the COALESCE outside the
-- subquery, and neither returns NULL for a missing row.
DO $post1342$
DECLARE v_len int; v_md5 text; v_def text;
BEGIN
  SELECT length(prosrc), md5(prosrc), prosrc INTO v_len, v_md5, v_def FROM pg_proc WHERE oid='public._insurance_enabled()'::regprocedure;
  IF v_len <> 306 OR v_md5 <> '4882ea68c72418b0950cf073b4db63f2' THEN
    RAISE EXCEPTION '1342 post-check: _insurance_enabled() is % / %, not the pinned body', v_len, v_md5;
  END IF;
  IF v_def NOT LIKE '%COALESCE((SELECT insurance_enabled%' THEN
    RAISE EXCEPTION '1342 post-check: _insurance_enabled() does not wrap the subquery';
  END IF;
  SELECT length(prosrc), md5(prosrc), prosrc INTO v_len, v_md5, v_def FROM pg_proc WHERE oid='public._merchant_insurance_enabled()'::regprocedure;
  IF v_len <> 193 OR v_md5 <> '62d9123730feb3719c68bccee8bd9666' THEN
    RAISE EXCEPTION '1342 post-check: _merchant_insurance_enabled() is % / %, not the pinned body', v_len, v_md5;
  END IF;
  IF v_def NOT LIKE '%COALESCE((SELECT merchant_insurance_enabled%' THEN
    RAISE EXCEPTION '1342 post-check: _merchant_insurance_enabled() does not wrap the subquery';
  END IF;
  -- The missing-row case, proved without deleting the live row: the same shape the
  -- body now uses, over a key that cannot exist.
  IF (SELECT COALESCE((SELECT insurance_enabled FROM public.insurance_settings WHERE id = -1), false)) IS NOT FALSE THEN
    RAISE EXCEPTION '1342 post-check: the subquery shape still yields NULL for a missing row';
  END IF;
  IF public._insurance_enabled() IS NULL OR public._merchant_insurance_enabled() IS NULL THEN
    RAISE EXCEPTION '1342 post-check: a predicate returns NULL for the existing row';
  END IF;
END $post1342$;
