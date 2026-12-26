-- Rollback of 1428: remove message_ar from the carried-shortfall
-- refusal, restoring the post-1397 body byte for byte. The refusal
-- itself (1286/1388) is untouched - only its Arabic sentence goes,
-- which is the blank-dialog state #1532 names, so this is an
-- emergency path, not a state to sit in.
-- No top-level BEGIN/COMMIT: the runner wraps the batch.
DO $rb$
DECLARE
  v_src text;
  v_def text;
  v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1428 rollback: captain_confirm_delivery_code(uuid,text) is missing';
  END IF;
  IF length(v_src) = 7898 AND md5(v_src) = '84d31e1742d5bb4819df901e5d6e7c68' THEN
    RAISE NOTICE '1428 rollback: captain_confirm_delivery_code is already at its pre-1428 body';
  ELSIF length(v_src) = 8106 AND md5(v_src) = 'f2d19aa4008ffed9d9498edfba3b6d77' THEN
    v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
    v_new := replace(v_def,
      $n1$    RETURN jsonb_build_object('ok', false,
                              'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
                              'settled', false,
                              'message_ar', 'فيه عجز مرحّل على الطلب ده من تسوية سابقة، وكود التسليم ما يقدرش يقفله. اقفل العجز الأول بمسح QR تحويل التاجر أو بتأكيد التاجر نفسه، وبعدها أكّد التسليم بالكود.');$n1$,
      $o1$    RETURN jsonb_build_object('ok', false,
                              'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
                              'settled', false);$o1$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
    IF length(v_src) <> 7898 OR md5(v_src) <> '84d31e1742d5bb4819df901e5d6e7c68' THEN
      RAISE EXCEPTION '1428 rollback: captain_confirm_delivery_code did not return to its pre-image (found % / %)', length(v_src), md5(v_src);
    END IF;
  ELSE
    RAISE EXCEPTION '1428 rollback: captain_confirm_delivery_code is neither the 1428 post-image nor the pre-image; found % / %. Read the body before rolling back', length(v_src), md5(v_src);
  END IF;
END
$rb$;

DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1428', 'rollback of 1428: see the file header for what this undoes')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
