-- Rollback for 573: drop FOR UPDATE from both reads.
DO $do$
DECLARE
  v_oids oid[] := ARRAY[
    'public._admin_exec_role(uuid,uuid,text,text)'::regprocedure,
    'public._admin_exec_deactivate(uuid,uuid,text)'::regprocedure];
  v_oid oid;
  v_def text;
  v_anchor text := 'SELECT role INTO v_target_role FROM public.users WHERE id = p_admin_id';
  v_new text := 'SELECT role INTO v_target_role FROM public.users WHERE id = p_admin_id FOR UPDATE /* 573 */';
BEGIN
  FOREACH v_oid IN ARRAY v_oids LOOP
    v_def := pg_get_functiondef(v_oid);
    IF position(v_new in v_def) > 0 THEN
      EXECUTE replace(v_def, v_new, v_anchor);
    END IF;
    IF position('/* 573 */' in pg_get_functiondef(v_oid)) > 0 THEN
      RAISE EXCEPTION '573 rollback: patch still present in %', v_oid::regprocedure;
    END IF;
  END LOOP;
END $do$;
