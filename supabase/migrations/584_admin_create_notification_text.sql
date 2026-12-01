-- 584: the admin-created member notification embedded the supervising admin's
-- raw UUID in the member-visible body ('Your supervisor is <uuid>.'). Drop the
-- clause; the supervisor id stays in the machine-readable data payload.
-- In-place anchor patch of the LIVE _admin_exec_create body: only the one
-- notification string is replaced, any other prod drift is preserved. A0 aborts
-- unless the anchor is present exactly once and the 584 marker is absent
-- (re-runnable: second run is a no-op).

DO $$
DECLARE
  v_def text;
  v_anchor constant text := $A$'You now have admin access. Your supervisor is ' || v_supervisor::text || '.'$A$;
  v_replacement constant text := $R$'You now have admin access.' /* 584 */$R$;
BEGIN
  IF to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '584 aborted: _admin_exec_create missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF position('/* 584 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '584 aborted: notification anchor not found exactly once in _admin_exec_create - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_replacement);
  -- postcheck: marker in, anchor out, signature unchanged
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF position('/* 584 */' in v_def) = 0 OR position(v_anchor in v_def) > 0 THEN
    RAISE EXCEPTION '584 postcheck failed';
  END IF;
END $$;
