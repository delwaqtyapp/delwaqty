-- Rollback for 1290: restore the 449 body of public.get_my_merchant_profile().
--
-- Restoring it restores the defect 1290 removed: an owner whose suspended shop is the older one
-- opens the merchant app into the closed shop. That is stated here rather than done quietly, and the
-- postcheck proves the restored body is the 449 body by its md5 - a value computable from this file
-- (md5 of the text between the $function$ markers), not from a server.
--
-- No top-level BEGIN/COMMIT: migration_txn_lint requires it.

DO $a0$
DECLARE v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.get_my_merchant_profile()'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1290 rollback A0: public.get_my_merchant_profile() is missing';
  END IF;
  IF position('(status = ''active'') DESC' in v_src) = 0 THEN
    RAISE NOTICE '1290 rollback: the 449 body is already in place; nothing to restore';
    RETURN;
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public.get_my_merchant_profile()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_row public.merchants%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  SELECT * INTO v_row FROM public.merchants
   WHERE owner_user_id = auth.uid() OR id = auth.uid()
   ORDER BY created_at LIMIT 1;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  RETURN to_jsonb(v_row);
END;
$function$;

DO $pc$
DECLARE v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.get_my_merchant_profile()'::regprocedure;
  IF md5(v_src) <> 'fe66200c4aaf34bbb88dc6bd1a8ccbb1' THEN
    RAISE EXCEPTION '1290 rollback PC: the restored body md5 is %, not the 449 body''s fe66200c4aaf34bbb88dc6bd1a8ccbb1. The restore did not land, and the defect 1290 removed is still removed.', md5(v_src);
  END IF;
  RAISE NOTICE '1290 rollback: 449 body restored, prosrc md5 = %. The merchant app can open into a suspended shop again - that is what this rollback does.', md5(v_src);
END $pc$;
