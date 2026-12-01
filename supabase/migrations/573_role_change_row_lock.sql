-- 573: _admin_exec_role and _admin_exec_deactivate take the target's users
-- row lock before reading the role (SELECT ... FOR UPDATE). Two role changes
-- on the same target could interleave (bare SELECT INTO, then UPDATE) and one
-- silently overwrite the other; the row lock serializes them, including the
-- role-change extra-role cleanup (572) and the 553 grant cleanup, against a
-- concurrent deactivate.
--
-- Method: in-place anchor patch of both live bodies (pg_get_functiondef).
-- A0: anchor exactly once per function or the 573 marker present.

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
    IF position('/* 573 */' in v_def) > 0 THEN
      RAISE NOTICE '573: already applied to %', v_oid::regprocedure;
      CONTINUE;
    END IF;
    IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
      RAISE EXCEPTION '573 A0: anchor not exactly once in %; md5(prosrc)=%',
        v_oid::regprocedure, md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
    END IF;
    EXECUTE replace(v_def, v_anchor, v_new);
    IF position('/* 573 */' in pg_get_functiondef(v_oid)) = 0 THEN
      RAISE EXCEPTION '573: patch did not land in %', v_oid::regprocedure;
    END IF;
    IF has_function_privilege('anon', v_oid, 'EXECUTE')
       OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
      RAISE EXCEPTION '573: execute posture moved on %', v_oid::regprocedure;
    END IF;
  END LOOP;
END $do$;
