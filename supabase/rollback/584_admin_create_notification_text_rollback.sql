-- Rollback for 584: restore the original notification body (with the supervisor
-- UUID clause) in _admin_exec_create. No-op when 584 is not applied.
DO $$
DECLARE
  v_def text;
  v_replacement constant text := $R$'You now have admin access.' /* 584 */$R$;
  v_anchor constant text := $A$'You now have admin access. Your supervisor is ' || v_supervisor::text || '.'$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '584 rollback: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF position('/* 584 */' in v_def) = 0 THEN
    RETURN;
  END IF;
  EXECUTE replace(v_def, v_replacement, v_anchor);
END $$;

-- Rollback 584 (b): drop the new-body Arabic mapping from
-- _notifications_localize_ar (the old regexp branch is untouched). No-op when
-- the marker is absent.
DO $$
DECLARE
  v_def text;
  v_replacement constant text := $R$      IF v_b = 'You now have admin access.' THEN NEW.body := 'بقى عندك صلاحية مسؤول.'; END IF; /* 584 */
      m := regexp_match(v_b, '^You now have admin access\. Your supervisor is (.*)$');$R$;
  v_anchor constant text := $A$      m := regexp_match(v_b, '^You now have admin access\. Your supervisor is (.*)$');$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._notifications_localize_ar()'));
  IF v_def IS NULL OR position('/* 584 */' in v_def) = 0 THEN
    RETURN;
  END IF;
  EXECUTE replace(v_def, v_replacement, v_anchor);
END $$;

