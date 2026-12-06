-- Rollback for 916: put the two switches back to the bare FORBIDDEN, take
-- PLATFORM_FEATURE_TOGGLE out of the permission vocabulary, stop recording the
-- previous state, and drop the column.
--
-- Order matters twice. The trigger function must stop naming prev_enabled before the
-- column can be dropped, and the column must be dropped last. Each step runs inside
-- the block that checks it, because a runner without ON_ERROR_STOP continues after a
-- raise and would otherwise drop a column something still writes to.
--
-- Nothing here touches the switch state: rolling back 916 does not turn insurance on
-- or off, and the log rows written while it was applied keep their previous state
-- in platform_feature_log_prev_archive, which this rollback fills before it drops
-- the column: a disputed charge needs the transition, not only the endpoint
-- until the column goes.

-- 1. the refusal goes back to the bare FORBIDDEN
DO $r916_names$
DECLARE
  v_new constant text := $q$IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'PLATFORM_FEATURE_OWNER_ONLY' USING ERRCODE = '42501';
  END IF;$q$;
  v_old constant text := $q$IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;$q$;
  v_def text;
  n int;
  r record;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public.set_platform_feature(text,boolean,text,boolean)'),
      ('public.owner_set_insurance_enabled(boolean,text)')
    ) AS t(sig)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('PLATFORM_FEATURE_OWNER_ONLY' in v_def) = 0 THEN
      CONTINUE;  -- already restored by an earlier run
    END IF;
    n := (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new);
    IF n <> 1 THEN
      RAISE EXCEPTION 'r916: the named refusal appears % times in % (expected 1)', n, r.sig;
    END IF;
    EXECUTE replace(v_def, v_new, v_old);
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('PLATFORM_FEATURE_OWNER_ONLY' in v_def) > 0
       OR position('RAISE EXCEPTION ''FORBIDDEN''' in v_def) = 0 THEN
      RAISE EXCEPTION 'r916 postcheck: % did not go back to the bare FORBIDDEN', r.sig;
    END IF;
  END LOOP;
END
$r916_names$;

-- 2. the code leaves the vocabulary
DO $r916_code$
DECLARE
  v_repl constant text := $q$    'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',$q$;
  v_anchor constant text := $q$    'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',
    'PLATFORM_FEATURE_TOGGLE',$q$;
  v_def text;
  n int;
BEGIN
  v_def := pg_get_functiondef('public._valid_permission(text)'::regprocedure);
  IF position('PLATFORM_FEATURE_TOGGLE' in v_def) = 0 THEN
    RAISE EXCEPTION 'r916: _valid_permission does not carry PLATFORM_FEATURE_TOGGLE, nothing to undo';
  END IF;
  n := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF n <> 1 THEN
    RAISE EXCEPTION 'r916: the inserted code appears % times in _valid_permission (expected 1)', n;
  END IF;
  EXECUTE replace(v_def, v_anchor, v_repl);
  IF public._valid_permission('PLATFORM_FEATURE_TOGGLE') THEN
    RAISE EXCEPTION 'r916 postcheck: PLATFORM_FEATURE_TOGGLE is still a valid permission';
  END IF;
END
$r916_code$;

-- 3. the audit trigger stops recording the previous state
DO $r916_trigger$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._trg_platform_feature_audit()'::regprocedure);
  IF position('prev_enabled' in v_def) = 0 THEN
    RAISE EXCEPTION 'r916: the audit trigger does not record the previous state, nothing to undo';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public._trg_platform_feature_audit()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_reason text; v_h jsonb;
BEGIN
  IF NEW.enabled IS NOT DISTINCT FROM OLD.enabled THEN RETURN NEW; END IF;
  v_reason := COALESCE(NULLIF(current_setting('delwaqty.feature_reason', true), ''), 'via owner_set_insurance_enabled');
  v_h := public._platform_feature_holdings(NEW.key);
  INSERT INTO public.platform_feature_log (feature_key, enabled, actor_id, reason, holdings)
  VALUES (NEW.key, NEW.enabled, auth.uid(), v_reason, v_h);
  PERFORM public.write_audit('PLATFORM_FEATURE_TOGGLE', 'platform_features', NEW.key,
    jsonb_build_object('enabled', NEW.enabled, 'reason', v_reason, 'holdings', v_h));
  RETURN NEW;
END;
$function$;$ddl$;
  v_def := pg_get_functiondef('public._trg_platform_feature_audit()'::regprocedure);
  IF position('prev_enabled' in v_def) > 0 THEN
    RAISE EXCEPTION 'r916 postcheck: the audit trigger still records the previous state';
  END IF;
END
$r916_trigger$;

-- 3b. the ownership guard comes back out of grant_admin_permission, so the
-- function is exactly 610's again
DO $r916_grant$
DECLARE
  v_guard constant text := $q$  IF p_permission = 'PLATFORM_FEATURE_TOGGLE' THEN
    RAISE EXCEPTION 'PLATFORM_FEATURE_TOGGLE_IS_OWNERSHIP' USING ERRCODE = '42501',
      HINT = 'the switch belongs to the owner account and cannot be granted to an admin';
  END IF;$q$;
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure);
  IF position(v_guard in v_def) = 0 THEN
    RAISE NOTICE 'r916: grant_admin_permission carries no ownership guard, nothing to undo';
  ELSE
    EXECUTE replace(v_def, v_guard, '');
  END IF;
  v_def := pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure);
  IF position('PLATFORM_FEATURE_TOGGLE_IS_OWNERSHIP' in v_def) > 0 THEN
    RAISE EXCEPTION 'r916 postcheck: grant_admin_permission still refuses PLATFORM_FEATURE_TOGGLE';
  END IF;
END
$r916_grant$;

-- 4. the column goes last, and only when nothing writes to it any more
DO $r916_column$
DECLARE
  v_left text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text)
    INTO v_left
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.prokind = 'f'
     AND pg_get_functiondef(p.oid) ~ 'prev_enabled';
  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION 'r916 refused: these functions still name prev_enabled, so the column was not dropped: %', v_left;
  END IF;
  -- The previous state is the whole point of this column: a disputed charge needs
  -- the transition, not just the endpoint. The append-only triggers guard rows, not
  -- schema, so dropping the column would destroy it. Every row that carries one is
  -- copied into a protected table first, and the drop refuses if the copy is short.
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'platform_feature_log'
                AND column_name = 'prev_enabled') THEN
    CREATE TABLE IF NOT EXISTS public.platform_feature_log_prev_archive (
      log_id      bigint PRIMARY KEY,
      feature_key text NOT NULL,
      enabled     boolean NOT NULL,
      prev_enabled boolean NOT NULL,
      actor_id    uuid,
      reason      text,
      logged_at   timestamptz NOT NULL,
      archived_at timestamptz NOT NULL DEFAULT now()
    );
    ALTER TABLE public.platform_feature_log_prev_archive ENABLE ROW LEVEL SECURITY;
    ALTER TABLE public.platform_feature_log_prev_archive FORCE ROW LEVEL SECURITY;
    REVOKE INSERT, UPDATE, DELETE ON public.platform_feature_log_prev_archive FROM PUBLIC, anon, authenticated;
    DROP POLICY IF EXISTS platform_feature_log_prev_archive_select ON public.platform_feature_log_prev_archive;
    CREATE POLICY platform_feature_log_prev_archive_select ON public.platform_feature_log_prev_archive
      FOR SELECT TO authenticated USING (public._is_owner_uid(auth.uid()));
    INSERT INTO public.platform_feature_log_prev_archive
      (log_id, feature_key, enabled, prev_enabled, actor_id, reason, logged_at)
    SELECT l.id, l.feature_key, l.enabled, l.prev_enabled, l.actor_id, l.reason, l.created_at
      FROM public.platform_feature_log l
     WHERE l.prev_enabled IS NOT NULL
    ON CONFLICT (log_id) DO NOTHING;
    IF (SELECT count(*) FROM public.platform_feature_log l
         WHERE l.prev_enabled IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM public.platform_feature_log_prev_archive a
                            WHERE a.log_id = l.id)) > 0 THEN
      RAISE EXCEPTION 'r916 refused: a transition was not archived, so the column was not dropped';
    END IF;
    ALTER TABLE public.platform_feature_log DROP COLUMN prev_enabled;
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'platform_feature_log'
                AND column_name = 'prev_enabled') THEN
    RAISE EXCEPTION 'r916 postcheck: platform_feature_log still has prev_enabled';
  END IF;
END
$r916_column$;
