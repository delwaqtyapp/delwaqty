-- 1271: the two insurance switches answer false when the settings row is missing.
--
-- THE DEFECT. Both switches were written as
--   SELECT COALESCE(insurance_enabled, false) FROM public.insurance_settings WHERE id = 1;
-- COALESCE wraps the column value, not the subquery. A scalar select over zero rows returns no
-- value at all, so the function returns NULL rather than false. Every guard that reads it is
--   IF NOT public._insurance_enabled() THEN refuse
-- and NOT NULL is NULL, so the IF never fires: with the settings row missing, each guard proceeds
-- as though the switch were ON. 749's own comment above that function claims the opposite - "false
-- when the row is missing: a deleted settings row must not silently arm a guard the product cannot
-- satisfy" - so the safety net is written in the prose and missing from the code, which is worse
-- than no comment, because it stops the next reader looking.
--
-- LATENT, NOT LIVE. insurance_settings.id is smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1), the
-- row is seeded by 749, client privileges are revoked, RLS is on with no policies, and nothing in
-- the repo deletes or truncates it. What is wrong is the direction of the failure: a guard whose
-- failure mode is "allow".
--
-- WHAT THIS DOES. One line per function, the subquery inside the COALESCE, and nothing else:
--   public._insurance_enabled()          from 749   - the captain switch
--   public._merchant_insurance_enabled() from 1227  - the merchant switch
-- Both bodies are replaced whole, and each is pinned by md5 and length before it is touched, so
-- the applier refuses a body it does not recognise rather than replacing something else. The
-- comment 749 carries above _insurance_enabled is corrected in place, because a comment that
-- describes a safety net the code does not have is the reason this took a reading of the code to
-- find.
--
-- THE TEST. supabase/tests/1271_insurance_switch_missing_row_test.sql deletes the settings row
-- inside a transaction and requires both switches to answer false and both top-up guards to refuse
-- with INSURANCE_DISABLED, then puts the row back and requires the guards to open again. It builds
-- the pre-fix expression in pg_temp and asserts it returns NULL over the missing row, so the file
-- proves the defect it fixes instead of asserting a memory of it. Neither guard can pass for the
-- wrong reason: each refusal must carry INSURANCE_DISABLED, and a top-up that is accepted fails
-- the test.
--
-- Rollback: supabase/rollback/1271_insurance_switch_missing_row_rollback.sql
-- DEPENDENCIES.txt: 1271 requires 749 1227 (it replaces bodies those files leave behind).

DO $m1271_a$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._insurance_enabled()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '5a68c8e8864326c7e63d0dd39952b41b' OR v_len IS DISTINCT FROM 212 THEN
    RAISE EXCEPTION '1271 pins the _insurance_enabled body at md5 5a68c8e8864326c7e63d0dd39952b41b length 212; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END
$m1271_a$;

CREATE OR REPLACE FUNCTION public._insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- false when the row is missing: the COALESCE wraps the SUBQUERY, not the
  -- column. Wrapping the column left this returning NULL over zero rows, and every
  -- guard here reads it as IF NOT <this> THEN refuse, where NOT NULL is NULL and the
  -- refuse never fires.
  SELECT COALESCE((SELECT insurance_enabled FROM public.insurance_settings WHERE id = 1), false);
$function$;
REVOKE ALL ON FUNCTION public._insurance_enabled() FROM PUBLIC, anon, authenticated;

DO $m1271_b$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._merchant_insurance_enabled()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '0a67cd7ad71cebf2bda9e0c543d14138' OR v_len IS DISTINCT FROM 99 THEN
    RAISE EXCEPTION '1271 pins the _merchant_insurance_enabled body at md5 0a67cd7ad71cebf2bda9e0c543d14138 length 99; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END
$m1271_b$;

CREATE OR REPLACE FUNCTION public._merchant_insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- false when the row is missing: the subquery inside the COALESCE, for the
  -- same reason as _insurance_enabled - the column form returned NULL over zero rows
  -- and NOT NULL is NULL, so the guard did not fire.
  SELECT COALESCE((SELECT merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1), false);
$function$;
REVOKE ALL ON FUNCTION public._merchant_insurance_enabled() FROM PUBLIC, anon, authenticated;

-- Postchecks: read the catalogue back and prove the shape, not the intent.
DO $m1271_pc$
DECLARE v_def text; v_md5 text; v_len integer;
BEGIN
  -- The rollback pins these two bodies by md5 and length. If this block and the
  -- rollback disagree about what is installed, the apply goes green and the rollback
  -- is already broken - which is exactly what a number change did to this file once.
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._insurance_enabled()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '6afdfb5420aa8e3db80fe43f08178c08' OR v_len IS DISTINCT FROM 371 THEN
    RAISE EXCEPTION '1271 postcheck: the installed _insurance_enabled body is md5 % length %, and the rollback pins md5 6afdfb5420aa8e3db80fe43f08178c08 length 371', v_md5, v_len;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._merchant_insurance_enabled()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '8e514a78880e5b8b0f64d64215a86495' OR v_len IS DISTINCT FROM 326 THEN
    RAISE EXCEPTION '1271 postcheck: the installed _merchant_insurance_enabled body is md5 % length %, and the rollback pins md5 8e514a78880e5b8b0f64d64215a86495 length 326', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public._insurance_enabled()'::regprocedure);
  IF position('COALESCE((SELECT insurance_enabled FROM public.insurance_settings WHERE id = 1), false)' IN v_def) = 0 THEN
    RAISE EXCEPTION '1271 postcheck: _insurance_enabled does not carry the subquery form';
  END IF;
  IF position('COALESCE(insurance_enabled, false)' IN v_def) > 0 THEN
    RAISE EXCEPTION '1271 postcheck: _insurance_enabled still carries the column form';
  END IF;

  v_def := pg_get_functiondef('public._merchant_insurance_enabled()'::regprocedure);
  IF position('COALESCE((SELECT merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1), false)' IN v_def) = 0 THEN
    RAISE EXCEPTION '1271 postcheck: _merchant_insurance_enabled does not carry the subquery form';
  END IF;
  IF position('COALESCE(merchant_insurance_enabled, false)' IN v_def) > 0 THEN
    RAISE EXCEPTION '1271 postcheck: _merchant_insurance_enabled still carries the column form';
  END IF;
  RAISE NOTICE '1271: both insurance switches answer false when the settings row is missing';
END
$m1271_pc$;
