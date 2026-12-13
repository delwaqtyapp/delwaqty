-- Rollback for 964: put the default back on p_expected_total, so a twelve-argument
-- caller can place an order again. Same surgery in reverse, same signature, so
-- owner and grants are untouched.
--
-- Idempotent: a second run sees the default already present and does nothing.

DO $rollback_964$
DECLARE
  v_oid oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)');
  v_def text;
  v_new text;
  v_defaulted text := 'p_expected_total numeric DEFAULT NULL::numeric)';
  v_required text := 'p_expected_total numeric)';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '964 rollback: the thirteen-argument create_order is missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF (length(v_def) - length(replace(v_def, v_required, ''))) / length(v_required) = 0 THEN
    RAISE NOTICE '964 rollback: the default is already present';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_required, ''))) / length(v_required) <> 1 THEN
    RAISE EXCEPTION '964 rollback: the required parameter appears more than once - refusing to guess';
  END IF;
  v_new := replace(v_def, v_required, v_defaulted);
  EXECUTE v_new;
  IF (SELECT pg_get_function_arguments(v_oid)) NOT LIKE '%p_expected_total numeric DEFAULT NULL%' THEN
    RAISE EXCEPTION '964 rollback postcheck: p_expected_total has no default again';
  END IF;
END
$rollback_964$;
