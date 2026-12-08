-- 1172_merchant_refund_refusal_reports_failure.sql
-- The sixth refusal: a merchant-funded refund that could not run must not answer ok = true.
--
-- WHY THIS IS A SEPARATE FILE. 1171 turned five insurance-off refusals from ok = true into
-- ok = false with a code. The sixth, in admin_settle_customer_refund_from_merchant_insurance, was
-- left out on purpose: 1170 re-emits that same body to move the guard from _insurance_enabled()
-- to _merchant_insurance_enabled(), and its drift guard refuses when the installed body already
-- reads the merchant switch ("921 has already been applied, or 749 changed; re-read both before
-- re-running"). 1171 first and 1170 refuses at that guard; 1170 first and 1171's anchor no longer
-- exists. So the merchant twin belongs here, after 1170, and it must not be folded back into 1171.
--
-- WHAT IT CHANGES. One line:
--   before: RETURN jsonb_build_object('ok', true, 'insurance_disabled', true);
--   after:  RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_INSURANCE_OFF');
--
-- HOW IT PROVES WHAT IT REPLACES. The whole body is pinned, not a snippet: this file asserts
-- md5(prosrc) and its length against the body 1170 installs, and refuses if either differs. A
-- snippet check plus a whole-body rewrite proves the snippet was there and nothing about the rest
-- of the body it overwrites; the fingerprint is what proves the body is the one this file was
-- written against. After the write it asserts the new fingerprint, so a replacement that changed
-- anything else fails here rather than in production.
--
-- The definition is edited in place through pg_get_functiondef, so the signature, the SECURITY
-- DEFINER attribute, the search_path and the grants stay exactly as they are.
--
-- ORDER. 1170 must be applied first. This file refuses by name if the installed body is not the
-- body 1170 installs.

DO $pin$
DECLARE
  v_oid oid := to_regprocedure('public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)');
  v_src text;
  v_def text;
  v_new_def text;
  v_after text;
  v_old_line constant text := $q$RETURN jsonb_build_object('ok', true, 'insurance_disabled', true);$q$;
  v_new_line constant text := $q$RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_INSURANCE_OFF');$q$;
  v_pin_md5 constant text := '77a3b3647163c57cd97e430655ecb7b3';
  v_pin_len constant int := 4842;
  v_out_md5 constant text := '682d330612f7c0de9b90c6111e3b3d8b';
  v_out_len constant int := 4849;
  v_n int;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1172: public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text) is missing. Nothing changed.';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;

  IF position(v_new_line IN v_src) > 0 THEN
    RAISE NOTICE '1172: the merchant refund already refuses with a code, skipped';
    RETURN;
  END IF;

  IF md5(v_src) <> v_pin_md5 OR length(v_src) <> v_pin_len THEN
    RAISE EXCEPTION '1172: the installed body of admin_settle_customer_refund_from_merchant_insurance is not the body this file was written against (installed md5 %, length %; pinned md5 %, length %). 1170 installs the pinned body, so either 1170 has not been applied or the body has moved since - re-read it and rewrite this file against what is actually installed. Nothing changed.',
      md5(v_src), length(v_src), v_pin_md5, v_pin_len;
  END IF;

  v_def := pg_get_functiondef(v_oid);
  v_n := (length(v_def) - length(replace(v_def, v_old_line, ''))) / length(v_old_line);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1172: the success refusal appears % times in the definition, expected exactly once. The pin passed, so this is a defect in this file rather than in the database. Nothing changed.', v_n;
  END IF;

  v_new_def := replace(v_def, v_old_line, v_new_line);
  EXECUTE v_new_def;

  SELECT p.prosrc INTO v_after FROM pg_proc p WHERE p.oid = v_oid;
  IF md5(v_after) <> v_out_md5 OR length(v_after) <> v_out_len THEN
    RAISE EXCEPTION '1172: the installed body after the rewrite is not the one this file produces (got md5 %, length %; expected md5 %, length %).',
      md5(v_after), length(v_after), v_out_md5, v_out_len;
  END IF;
  RAISE NOTICE '1172: a merchant refund that cannot run now answers ok = false with MERCHANT_INSURANCE_OFF';
END
$pin$;
