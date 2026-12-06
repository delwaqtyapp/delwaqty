-- 916: the insurance switch is the owner's alone, and the record says what changed.
--
-- WHY. Captain and merchant insurance are turned on and off by one button, and that
-- button moves money for every merchant and every captain at once. A regional
-- admin's authority is bounded by a region; this switch has no region, so there is
-- no level at which holding it makes sense. It belongs to the owner account, and it
-- already did - 853's set_platform_feature and 749's owner_set_insurance_enabled
-- both refuse a non-owner. What was missing is what the refusal says, what the
-- record keeps, and the code the permission model is asked about.
--
-- WHAT.
--   1. Both RPCs refuse a non-owner with PLATFORM_FEATURE_OWNER_ONLY (42501)
--      instead of the bare FORBIDDEN. A generic denial is indistinguishable from a
--      bug in the app; a named one tells the admin this is the owner's switch.
--   2. platform_feature_log gains prev_enabled, and the audit trigger fills it from
--      OLD.enabled. The row said "enabled = false" and left the reader to work out
--      what it had been. A disputed charge needs the transition, not the endpoint.
--      Rows written before this migration keep NULL, which is the truth: nobody
--      recorded the previous state then, and a backfilled guess would be worse than
--      an absence.
--   3. PLATFORM_FEATURE_TOGGLE joins the permission vocabulary. 603 made the
--      owner-only set "everything not on the delegable allowlist", so adding the
--      code to _valid_permission and not to _delegable_permission makes it valid,
--      owner-only, grantable to nobody, and absent from every level's defaults by
--      construction. That is what "a permission like any other" has to mean here: a
--      code the level mapping can be asked about, that no level answers yes to.
--
-- WHO CAN REACH IT, BEFORE AND AFTER. set_platform_feature and
-- owner_set_insurance_enabled: the owner alone, before and after. This migration
-- changes the refusal text, the audit record, and the permission vocabulary; it
-- does not widen a single caller, and no admin gains a grant: grant_admin_permission
-- refuses an owner-only code with its own error.
--
-- THE STATE IS READ, NOT INFERRED. get_platform_features already returns the switch
-- state to every signed-in user and, for the owner, the holdings and the last
-- change. Nothing here duplicates it; the owner's control room reads that RPC.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

-- ------------------------------------------------------------- preconditions --
DO $a916$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public.set_platform_feature(text,boolean,text,boolean)') IS NULL
     OR to_regprocedure('public.owner_set_insurance_enabled(boolean,text)') IS NULL
     OR to_regprocedure('public._valid_permission(text)') IS NULL
     OR to_regprocedure('public._delegable_permission(text)') IS NULL
     OR to_regprocedure('public._level_default_permissions(text)') IS NULL THEN
    RAISE EXCEPTION '916 aborted: a function this migration edits is missing';
  END IF;
  IF to_regclass('public.platform_feature_log') IS NULL THEN
    RAISE EXCEPTION '916 aborted: platform_feature_log is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'platform_feature_log'
                AND column_name = 'prev_enabled') THEN
    RAISE EXCEPTION '916 aborted: platform_feature_log already has prev_enabled';
  END IF;
  -- the bare FORBIDDEN must still be there, or this migration is editing something
  -- else's code
  v_def := pg_get_functiondef('public.set_platform_feature(text,boolean,text,boolean)'::regprocedure);
  IF position('RAISE EXCEPTION ''FORBIDDEN''' in v_def) = 0 THEN
    RAISE EXCEPTION '916 aborted: set_platform_feature no longer raises the bare FORBIDDEN';
  END IF;
  v_def := pg_get_functiondef('public.owner_set_insurance_enabled(boolean,text)'::regprocedure);
  IF position('RAISE EXCEPTION ''FORBIDDEN''' in v_def) = 0 THEN
    RAISE EXCEPTION '916 aborted: owner_set_insurance_enabled no longer raises the bare FORBIDDEN';
  END IF;
  IF public._valid_permission('PLATFORM_FEATURE_TOGGLE') THEN
    RAISE EXCEPTION '916 aborted: PLATFORM_FEATURE_TOGGLE is already a valid permission';
  END IF;
END
$a916$;

-- --------------------------------------------- 1. the previous state, recorded --
ALTER TABLE public.platform_feature_log ADD COLUMN prev_enabled boolean;
COMMENT ON COLUMN public.platform_feature_log.prev_enabled IS
  'The switch state before the flip. NULL on rows written before 916, which is the truth: it was not recorded then.';

CREATE OR REPLACE FUNCTION public._trg_platform_feature_audit()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_reason text; v_h jsonb;
BEGIN
  IF NEW.enabled IS NOT DISTINCT FROM OLD.enabled THEN RETURN NEW; END IF;
  v_reason := COALESCE(NULLIF(current_setting('delwaqty.feature_reason', true), ''), 'via owner_set_insurance_enabled');
  v_h := public._platform_feature_holdings(NEW.key);
  INSERT INTO public.platform_feature_log (feature_key, enabled, prev_enabled, actor_id, reason, holdings)
  VALUES (NEW.key, NEW.enabled, OLD.enabled, auth.uid(), v_reason, v_h);
  PERFORM public.write_audit('PLATFORM_FEATURE_TOGGLE', 'platform_features', NEW.key,
    jsonb_build_object('enabled', NEW.enabled, 'prev_enabled', OLD.enabled,
                       'reason', v_reason, 'holdings', v_h));
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_platform_feature_audit() FROM PUBLIC, anon, authenticated;
-- the pf_audit trigger from 853 already points at this function by name and is left
-- alone; the postcheck proves the chain still runs end to end.

-- ------------------------------------------------- 2. the refusal gets a name --
DO $b916$
DECLARE
  v_old constant text := $q$IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;$q$;
  v_new constant text := $q$IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'PLATFORM_FEATURE_OWNER_ONLY' USING ERRCODE = '42501';
  END IF;$q$;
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
    n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF n <> 1 THEN
      RAISE EXCEPTION '916 aborted: the owner-only guard appears % times in % (expected 1)', n, r.sig;
    END IF;
    EXECUTE replace(v_def, v_old, v_new);
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('PLATFORM_FEATURE_OWNER_ONLY' in v_def) = 0
       OR position('FORBIDDEN' in v_def) > 0 THEN
      RAISE EXCEPTION '916 postcheck: % did not take the named refusal', r.sig;
    END IF;
  END LOOP;
END
$b916$;

-- -------------------------------- 3. the code the permission model can be asked --
-- Inserted into the live definition rather than recreated, so a later migration's
-- edit to the same list is not quietly rolled back by this one.
DO $c916$
DECLARE
  v_anchor constant text := $q$    'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',$q$;
  v_repl constant text := $q$    'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',
    'PLATFORM_FEATURE_TOGGLE',$q$;
  v_def text;
  n int;
BEGIN
  v_def := pg_get_functiondef('public._valid_permission(text)'::regprocedure);
  n := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF n <> 1 THEN
    RAISE EXCEPTION '916 aborted: the permission-list anchor appears % times in _valid_permission (expected 1)', n;
  END IF;
  EXECUTE replace(v_def, v_anchor, v_repl);
  IF NOT public._valid_permission('PLATFORM_FEATURE_TOGGLE') THEN
    RAISE EXCEPTION '916 postcheck: PLATFORM_FEATURE_TOGGLE is still not a valid permission';
  END IF;
END
$c916$;

-- -------------------------- 4. the switch is ownership, not a grantable code --
-- 603's owner-only rule lives inside 610's "the actor is not the owner" branch, so
-- the owner can hand an owner-only code to an admin. That is right for a money code
-- he chooses to delegate; it is wrong here. A switch that can be granted stops being
-- a property of the owner account and becomes a row somebody holds, and a grant
-- outlives the reason it was made for. Refused for every actor, the owner included.
--
-- Where it sits matters. It goes after the three rules that decide whether this
-- caller may be asking at all - an active admin session, a permission that exists,
-- and not granting to yourself - and before every rule that depends on who is
-- asking (the owner-only set, the region, the supervisor relation, the appointment
-- right, holding the code). So a caller who is not entitled to ask is refused for
-- that reason and learns nothing about the permission, and every caller who is
-- entitled gets the same answer, which is that this one is ownership.
DO $e916$
DECLARE
  v_anchor constant text := $q$  v_owner := public._is_owner_uid(v_actor);$q$;
  v_repl constant text := $q$  IF p_permission = 'PLATFORM_FEATURE_TOGGLE' THEN
    RAISE EXCEPTION 'PLATFORM_FEATURE_TOGGLE_IS_OWNERSHIP' USING ERRCODE = '42501',
      HINT = 'the switch belongs to the owner account and cannot be granted to an admin';
  END IF;
  v_owner := public._is_owner_uid(v_actor);$q$;
  v_def text;
  n int;
BEGIN
  v_def := pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure);
  n := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF n <> 1 THEN
    RAISE EXCEPTION '916 aborted: the owner-branch anchor appears % times in grant_admin_permission (expected 1)', n;
  END IF;
  EXECUTE replace(v_def, v_anchor, v_repl);
  v_def := pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure);
  IF position('PLATFORM_FEATURE_TOGGLE_IS_OWNERSHIP' in v_def) = 0 THEN
    RAISE EXCEPTION '916 postcheck: grant_admin_permission still accepts PLATFORM_FEATURE_TOGGLE';
  END IF;
END
$e916$;

-- -------------------------------------------------------------- postchecks --
DO $d916$
DECLARE
  v_level text;
  v_def text;
BEGIN
  -- owner-only by construction: not on the delegable allowlist, so nobody can be
  -- granted it, and in no level's default set
  IF public._delegable_permission('PLATFORM_FEATURE_TOGGLE') THEN
    RAISE EXCEPTION '916 postcheck: PLATFORM_FEATURE_TOGGLE is delegable';
  END IF;
  IF NOT public._owner_only_permission('PLATFORM_FEATURE_TOGGLE') THEN
    RAISE EXCEPTION '916 postcheck: PLATFORM_FEATURE_TOGGLE is not owner-only';
  END IF;
  FOREACH v_level IN ARRAY ARRAY['country','governorate','center','village'] LOOP
    IF 'PLATFORM_FEATURE_TOGGLE' = ANY (public._level_default_permissions(v_level)) THEN
      RAISE EXCEPTION '916 postcheck: the % level defaults now carry PLATFORM_FEATURE_TOGGLE', v_level;
    END IF;
  END LOOP;
  -- the audit trigger still hangs off the table, and the function behind it writes
  -- the previous state
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.platform_features'::regclass
                    AND tgname = 'pf_audit' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '916 postcheck: the pf_audit trigger is missing';
  END IF;
  v_def := pg_get_functiondef('public._trg_platform_feature_audit()'::regprocedure);
  IF position('prev_enabled' in v_def) = 0 THEN
    RAISE EXCEPTION '916 postcheck: the audit trigger does not record the previous state';
  END IF;
END
$d916$;
