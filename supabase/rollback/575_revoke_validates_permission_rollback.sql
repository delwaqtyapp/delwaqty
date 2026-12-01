-- Rollback for 575: strip the validation block.
DO $do$
DECLARE
  v_oid oid := 'public.revoke_admin_permission(uuid,text,uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_add text := $g$
  IF NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Invalid permission' USING ERRCODE = '22023'; -- 575
  END IF;
$g$;
BEGIN
  IF position(v_add in v_def) = 0 THEN
    RAISE NOTICE '575 rollback: patch not present';
    RETURN;
  END IF;
  EXECUTE replace(v_def, v_add, '');
  IF position('-- 575' in pg_get_functiondef(v_oid)) > 0 THEN
    RAISE EXCEPTION '575 rollback: patch still present';
  END IF;
END $do$;
