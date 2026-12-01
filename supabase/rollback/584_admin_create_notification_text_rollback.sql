-- Rollback for 584: restore the original notification body (with the supervisor
-- UUID clause) in _admin_exec_create. No-op when 584 is not applied.
DO $$
DECLARE
  v_def text;
  v_replacement constant text := $R$'You now have admin access.' /* 584 */$R$;
  v_anchor constant text := $A$'You now have admin access. Your supervisor is ' || v_supervisor::text || '.'$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF position('/* 584 */' in v_def) = 0 THEN
    RETURN;
  END IF;
  EXECUTE replace(v_def, v_replacement, v_anchor);
END $$;
