-- Rollback for 1426. No BEGIN/COMMIT: the applier wraps this.
--
-- WHAT THIS UNDOES. Two bodies gained one statement each - the FOR UPDATE on the customer's users row.
-- The reverse is a string deletion, not a re-emission: the original text is not reproduced here, it is
-- ASSEMBLED BACK by removing exactly the statement 1426 inserted, and then PROVED by md5 and length
-- against the pre-image 1426 pinned. If the arithmetic does not land on that md5, this rollback raises
-- rather than leaving a body that is neither the fixed one nor the original.
--
-- The removal is done on pg_get_functiondef, the same way the forward patch was, so attributes are
-- carried rather than rebuilt.

DO $undo1$
DECLARE
  v_def text;
  v_new text;
  v_lock constant text := E'  PERFORM 1 FROM public.users WHERE id = NEW.user_id FOR UPDATE;\n  ';
  v_md5 text;
  v_len integer;
BEGIN
  SELECT pg_get_functiondef('public._orders_refuse_while_indebted()'::regprocedure) INTO v_def;
  IF position(v_lock in v_def) = 0 THEN
    RAISE EXCEPTION '1426 rollback: the guard does not carry the lock statement 1426 inserted, so this is not the body 1426 produced - read it before rolling anything back';
  END IF;
  v_new := replace(v_def, v_lock, '');
  EXECUTE v_new;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._orders_refuse_while_indebted()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '1f478e168ed189af3d39fd0e71bb388f' OR v_len IS DISTINCT FROM 841 THEN
    RAISE EXCEPTION '1426 rollback: the restored guard is md5 % length %, not the pinned pre-image 1f478e168ed189af3d39fd0e71bb388f / 841. Something else changed the body between the fix and the rollback; refusing to call this a restore.', v_md5, v_len;
  END IF;
END
$undo1$;

DO $undo2$
DECLARE
  v_def text;
  v_new text;
  v_lock constant text := E'  PERFORM 1 FROM public.users WHERE id = v_order.user_id FOR UPDATE;\n  ';
  v_md5 text;
  v_len integer;
BEGIN
  SELECT pg_get_functiondef('public._refusal_reason_effects(uuid)'::regprocedure) INTO v_def;
  IF position(v_lock in v_def) = 0 THEN
    RAISE EXCEPTION '1426 rollback: the writer does not carry the lock statement 1426 inserted - read it before rolling anything back';
  END IF;
  v_new := replace(v_def, v_lock, '');
  EXECUTE v_new;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._refusal_reason_effects(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '0247caa529d5c735a3220ad0b2ee6c72' OR v_len IS DISTINCT FROM 9098 THEN
    RAISE EXCEPTION '1426 rollback: the restored writer is md5 % length %, not the pinned pre-image 0247caa529d5c735a3220ad0b2ee6c72 / 9098. Refusing to call this a restore.', v_md5, v_len;
  END IF;
END
$undo2$;

DO $notice$
BEGIN
  RAISE NOTICE '1426 rolled back: both bodies are back to the deployed text this file pinned, and the delivery-debt window is open again - an order inserted while a debt is being created will not see it.';
END
$notice$;

-- Record that this rollback ran, so the registry can say 1426 is gone.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1426', 'the delivery-debt block takes the users row: both bodies restored to the deployed text 1426 pinned, the FOR UPDATE on the customer users row removed')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
