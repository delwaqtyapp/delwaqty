-- Rollback for 1173_merchant_receipts_waived_is_not_held.sql
-- Puts the held block's predicate back to AND ob.status <> 'settled', the body 1057 installs.
--
-- The body this file replaces is pinned by fingerprint, so it refuses to "restore" a
-- function that is not the one the migration wrote. Nothing is compensated here: this is
-- the same predicate edit in reverse, and no money figure is touched.

DO $rb$
DECLARE
  v_oid oid := to_regprocedure('public.merchant_receipts(uuid,date,date)');
  v_src text;
  v_def text;
  v_after text;
  v_new_line constant text := $q$AND ob.status NOT IN ('settled', 'waived')$q$;
  v_old_line constant text := $q$AND ob.status <> 'settled'$q$;
  v_pin_md5 constant text := '3c5600ecc12a38a7c9b6e5146070cf51';
  v_pin_len constant int := 10251;
  v_out_md5 constant text := 'a935de9f2e475f4c73ce98316459c96c';
  v_out_len constant int := 10235;
  v_n int;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1173 rollback: public.merchant_receipts(uuid,date,date) is missing. Nothing changed.';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;

  IF position(v_new_line IN v_src) = 0 THEN
    RAISE NOTICE '1173 rollback: the held block already reads the 1057 predicate, nothing to do';
    RETURN;
  END IF;

  IF md5(v_src) <> v_pin_md5 OR length(v_src) <> v_pin_len THEN
    RAISE EXCEPTION '1173 rollback: the installed body is not the one the migration wrote (installed md5 %, length %; pinned md5 %, length %). Something else has written this function; read it before restoring anything. Nothing changed.',
      md5(v_src), length(v_src), v_pin_md5, v_pin_len;
  END IF;

  v_def := pg_get_functiondef(v_oid);
  v_n := (length(v_def) - length(replace(v_def, v_new_line, ''))) / length(v_new_line);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1173 rollback: the held predicate appears % times in the definition, expected exactly once. Nothing changed.', v_n;
  END IF;

  EXECUTE replace(v_def, v_new_line, v_old_line);

  SELECT p.prosrc INTO v_after FROM pg_proc p WHERE p.oid = v_oid;
  IF md5(v_after) <> v_out_md5 OR length(v_after) <> v_out_len THEN
    RAISE EXCEPTION '1173 rollback: the restored body is not 1057''s (got md5 %, length %; expected md5 %, length %).',
      md5(v_after), length(v_after), v_out_md5, v_out_len;
  END IF;
  RAISE NOTICE '1173 rollback: the held block counts a waived obligation again, as 1057 leaves it';
END
$rb$;
