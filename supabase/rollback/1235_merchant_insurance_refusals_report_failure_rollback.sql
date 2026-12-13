-- Rollback for 1235: put the two merchant-side refusals back to the answer they gave before.
--
-- What it restores, and only that: the single line 1235 replaced, in the same two functions.
-- It does not re-emit either body, so any change another migration made to the rest of a body
-- after 1235 ran survives this rollback - the reason 1235 itself rewrites one line instead of
-- re-emitting bodies.
--
-- The reverse anchor is counted exactly once before the write and the body is re-read after it,
-- the same discipline the forward file uses: a rollback that replaced nothing and one that
-- replaced twice both look like success from a presence check.
--
-- A rollback leaves the registry row alone. After a clean run the operator removes it, as its
-- own statement, before the next deployment:
--     DELETE FROM supabase_migrations.schema_migrations WHERE version = '1235';
-- A rollback that leaves the ledger saying "applied" looks like success and behaves like a
-- silent reversal.
--
-- No top-level BEGIN/COMMIT: the runner wraps the batch.

DO $revert$
DECLARE
  v_fn text;
  v_def text;
  v_after text;
  v_n int;
  v_cnt int;
  v_code constant text := $q$RETURN jsonb_build_object('ok', false, 'insurance_disabled', true, 'code', 'MERCHANT_INSURANCE_OFF');$q$;
  v_ok constant text := $q$RETURN jsonb_build_object('ok', true, 'insurance_disabled', true);$q$;
  v_fns constant text[] := ARRAY[
    'admin_settle_customer_refund_from_merchant_insurance',
    'merchant_accept_order_shortfall'];
BEGIN
  FOREACH v_fn IN ARRAY v_fns LOOP
    SELECT count(*) INTO v_cnt
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;
    IF v_cnt <> 1 THEN
      RAISE EXCEPTION '1235 rollback: public.% matches % functions, expected exactly one. Nothing changed.', v_fn, v_cnt;
    END IF;

    SELECT pg_get_functiondef(p.oid) INTO v_def
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;

    IF position(v_ok IN v_def) > 0 THEN
      RAISE NOTICE '1235 rollback: % already answers ok = true when insurance is off, skipped', v_fn;
      CONTINUE;
    END IF;

    v_n := (length(v_def) - length(replace(v_def, v_code, ''))) / length(v_code);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1235 rollback: the coded refusal appears % times in public.%, expected exactly once. Nothing changed.', v_n, v_fn;
    END IF;

    EXECUTE replace(v_def, v_code, v_ok);

    SELECT pg_get_functiondef(p.oid) INTO v_after
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = v_fn;
    IF position(v_code IN v_after) > 0 OR position(v_ok IN v_after) = 0 THEN
      RAISE EXCEPTION '1235 rollback: public.% still answers with a code after the revert. Nothing changed.', v_fn;
    END IF;
  END LOOP;

  RAISE NOTICE '1235 rollback: both merchant refusals answer ok = true, insurance_disabled = true again';
END
$revert$;
