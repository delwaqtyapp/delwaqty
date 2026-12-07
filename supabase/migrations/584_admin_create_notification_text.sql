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
  IF v_def IS NULL THEN
    RAISE EXCEPTION '584: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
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

-- 584 (b): the 484 Arabic trigger (_notifications_localize_ar) only knew the
-- old body with the supervisor UUID; after the patch above its regexp no
-- longer matches, so Arabic members would get the English body. Map the exact
-- new body to Arabic WITHOUT the UUID; the old regexp branch stays for old
-- rows. Same in-place anchor rules: anchor exactly once, marker guard,
-- re-runnable no-op (#1063).

DO $$
DECLARE
  v_def text;
  v_anchor constant text := $A$      m := regexp_match(v_b, '^You now have admin access\. Your supervisor is (.*)$');$A$;
  v_replacement constant text := $R$      IF v_b = 'You now have admin access.' THEN NEW.body := 'بقى عندك صلاحية مسؤول.'; END IF; /* 584 */
      m := regexp_match(v_b, '^You now have admin access\. Your supervisor is (.*)$');$R$;
BEGIN
  IF to_regprocedure('public._notifications_localize_ar()') IS NULL THEN
    RAISE EXCEPTION '584 aborted: _notifications_localize_ar missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public._notifications_localize_ar()'));
  IF position('/* 584 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '584: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '584 aborted: localization anchor not found exactly once in _notifications_localize_ar - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_replacement);
  -- postcheck: marker in, anchor line still present exactly once (kept for old rows)
  v_def := pg_get_functiondef(to_regprocedure('public._notifications_localize_ar()'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '584: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF position('/* 584 */' in v_def) = 0
     OR (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '584 postcheck failed on _notifications_localize_ar';
  END IF;
END $$;

