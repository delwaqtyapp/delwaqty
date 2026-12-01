-- Rollback for 572: strip the extra-role cleanup block.
DO $do$
DECLARE
  v_oid oid := 'public._admin_exec_role(uuid,uuid,text,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_a int := position(E'\n  -- 572: drop extra roles' in v_def);
  v_marker text := E'  END; -- 572\n';
  v_b int := position(v_marker in v_def);
BEGIN
  IF v_a = 0 OR v_b = 0 THEN
    RAISE NOTICE '572 rollback: patch not present';
    RETURN;
  END IF;
  EXECUTE substr(v_def, 1, v_a - 1) || substr(v_def, v_b + length(v_marker));
  IF position('-- 572' in pg_get_functiondef(v_oid)) > 0 THEN
    RAISE EXCEPTION '572 rollback: patch still present';
  END IF;
END $do$;
