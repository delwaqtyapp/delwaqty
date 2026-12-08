-- Rollback for 1172_merchant_refund_refusal_reports_failure.sql
-- Restores the refusal in admin_settle_customer_refund_from_merchant_insurance to
-- jsonb_build_object('ok', true, 'insurance_disabled', true), the body 1170 installs.
--
-- The body this file replaces is pinned by fingerprint, so it refuses to "restore" a
-- function that is not the one the migration wrote. Nothing is compensated here: this is
-- the same one-line edit in reverse, and no money figure is touched.

DO $rb$
DECLARE
  v_oid oid := to_regprocedure('public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)');
  v_src text;
  v_def text;
  v_after text;
  v_new_line constant text := $q$RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_INSURANCE_OFF');$q$;
  v_old_line constant text := $q$RETURN jsonb_build_object('ok', true, 'insurance_disabled', true);$q$;
  v_pin_md5 constant text := '682d330612f7c0de9b90c6111e3b3d8b';
  v_pin_len constant int := 4849;
  v_out_md5 constant text := '77a3b3647163c57cd97e430655ecb7b3';
  v_out_len constant int := 4842;
  v_n int;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1172 rollback: public.admin_settle_customer_refund_from_merchant_insurance is missing. Nothing changed.';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;

  IF position(v_old_line IN v_src) > 0 AND position(v_new_line IN v_src) = 0 THEN
    RAISE NOTICE '1172 rollback: the function already answers ok = true, nothing to do';
    RETURN;
  END IF;

  IF md5(v_src) <> v_pin_md5 OR length(v_src) <> v_pin_len THEN
    RAISE EXCEPTION '1172 rollback: the installed body is not the one the migration wrote (installed md5 %, length %; pinned md5 %, length %). Something else has written this function; read it before restoring anything. Nothing changed.',
      md5(v_src), length(v_src), v_pin_md5, v_pin_len;
  END IF;

  v_def := pg_get_functiondef(v_oid);
  v_n := (length(v_def) - length(replace(v_def, v_new_line, ''))) / length(v_new_line);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1172 rollback: the refusal line appears % times in the definition, expected exactly once. Nothing changed.', v_n;
  END IF;

  EXECUTE replace(v_def, v_new_line, v_old_line);

  SELECT p.prosrc INTO v_after FROM pg_proc p WHERE p.oid = v_oid;
  IF md5(v_after) <> v_out_md5 OR length(v_after) <> v_out_len THEN
    RAISE EXCEPTION '1172 rollback: the restored body is not 1170''s (got md5 %, length %; expected md5 %, length %).',
      md5(v_after), length(v_after), v_out_md5, v_out_len;
  END IF;
  RAISE NOTICE '1172 rollback: the merchant refund answers ok = true again, as 1170 leaves it';
END
$rb$;
