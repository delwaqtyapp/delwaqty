-- 575: the 3-arg revoke_admin_permission validates p_permission like grant
-- does. An unknown code used to no-op silently (owner) or raise "Nothing to
-- revoke" (non-owner), which can mask a client sending a wrong code. It now
-- raises 'Invalid permission' up front. Not a security hole before - the
-- owner-only and region-scope checks still bound every delete - but a loud
-- failure is cheaper to debug than a silent miss.
--
-- Method: in-place anchor patch (pg_get_functiondef). A0: anchor exactly once
-- or the 575 marker present; execute posture re-checked.

DO $do$
DECLARE
  v_oid oid := to_regprocedure('public.revoke_admin_permission(uuid,text,uuid)');
  v_def text;
  v_anchor text := 'v_owner := public._is_owner_uid(v_actor);';
  v_add text := $g$
  IF NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Invalid permission' USING ERRCODE = '22023'; -- 575
  END IF;
$g$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '575 A0: revoke_admin_permission(uuid,text,uuid) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 575' in v_def) > 0 THEN
    RAISE NOTICE '575: already applied';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '575 A0: anchor not exactly once; md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  IF to_regprocedure('public._valid_permission(text)') IS NULL THEN
    RAISE EXCEPTION '575 A0: _valid_permission missing';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || v_add);
  IF position('-- 575' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '575: patch did not land';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '575: execute posture moved';
  END IF;
END $do$;
