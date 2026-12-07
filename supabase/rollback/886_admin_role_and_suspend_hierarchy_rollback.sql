-- Rollback for 886: put the five 534 wrappers back to the owner-only guard,
-- take the not-above gate out of the two permission RPCs, and drop the four
-- helpers 886 added (the row lock, the every-region check, the not-above gate and
-- the suspension cap).
--
-- Each change runs inside the block that checks it: a raise in one statement does
-- not stop the next one when the file runs without ON_ERROR_STOP, so a guard that
-- only raises would still let the restore below it execute and break the thing it
-- complained about.
--
-- The two permission RPCs are restored by removing exactly what 886 inserted, in
-- place, so 610's own rules are untouched - they were never removed.
--
-- Order: undo 886 before 885. 886 calls _assert_may_appoint and _admin_level_uid,
-- which 885's rollback drops, so running 885 first would leave these seven
-- functions calling a gate that is not there.

DO $r886_wrappers$
DECLARE
  v_old constant text := $q$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;$q$;
  v_def text;
  n int;
  r record;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public.assign_admin_role(uuid,text,text)', $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_admin_row(p_admin_id);
  PERFORM public._assert_may_appoint(auth.uid(), p_admin_id,
    public._admin_level_uid(p_admin_id),
    (SELECT a.region_id FROM public.admin_region_assignments a
      WHERE a.admin_id = p_admin_id ORDER BY a.region_id LIMIT 1),
    'ADMIN_ROLE_ASSIGN');
  PERFORM public._assert_admin_regions_in_scope(auth.uid(), p_admin_id);
  IF NOT public._is_owner_uid(auth.uid())
     AND p_new_role NOT IN ('admin', 'owner')
     AND EXISTS (SELECT 1 FROM public.admin_management m WHERE m.admin_id = p_admin_id) THEN
    RAISE EXCEPTION 'DEMOTE_ADMIN_NEEDS_OWNER' USING ERRCODE = 'P0001';
  END IF;$q$),
      ('public.change_admin_supervisor(uuid,uuid,text)', $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_admin_row(p_admin_id);
  PERFORM public._assert_may_appoint(auth.uid(), p_admin_id,
    public._admin_level_uid(p_admin_id),
    (SELECT a.region_id FROM public.admin_region_assignments a
      WHERE a.admin_id = p_admin_id ORDER BY a.region_id LIMIT 1),
    'ADMIN_SUPERVISOR_ASSIGN');
  PERFORM public._assert_admin_regions_in_scope(auth.uid(), p_admin_id);
  PERFORM pg_advisory_xact_lock(hashtext('886_supervisor_graph'));
  PERFORM public._assert_no_supervisor_cycle(p_admin_id, p_new_supervisor_id);$q$),
      ('public.deactivate_admin(uuid,text)', $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_admin_row(p_admin_id);
  PERFORM public._assert_may_appoint(auth.uid(), p_admin_id,
    public._admin_level_uid(p_admin_id),
    (SELECT a.region_id FROM public.admin_region_assignments a
      WHERE a.admin_id = p_admin_id ORDER BY a.region_id LIMIT 1),
    'ADMIN_SUSPEND');
  PERFORM public._assert_admin_regions_in_scope(auth.uid(), p_admin_id);
  PERFORM public._assert_suspend_needs_owner(auth.uid(), p_admin_id);$q$),
      ('public.reactivate_admin(uuid,text)', $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_admin_row(p_admin_id);
  PERFORM public._assert_may_appoint(auth.uid(), p_admin_id,
    public._admin_level_uid(p_admin_id),
    (SELECT a.region_id FROM public.admin_region_assignments a
      WHERE a.admin_id = p_admin_id ORDER BY a.region_id LIMIT 1),
    'ADMIN_SUSPEND');
  PERFORM public._assert_admin_regions_in_scope(auth.uid(), p_admin_id);$q$)
    ) AS t(sig, inserted)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('_assert_may_appoint' in v_def) = 0 THEN
      RAISE EXCEPTION 'r886: % does not carry the gate, nothing to undo', r.sig;
    END IF;
    n := (length(v_def) - length(replace(v_def, r.inserted, ''))) / length(r.inserted);
    IF n <> 1 THEN
      RAISE EXCEPTION 'r886: the 886 gate appears % times in % (expected 1)', n, r.sig;
    END IF;
    EXECUTE replace(v_def, r.inserted, v_old);
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('_assert_may_appoint' in v_def) > 0
       OR position('_assert_admin_regions_in_scope' in v_def) > 0
       OR position('_assert_suspend_needs_owner' in v_def) > 0
       OR position('DEMOTE_ADMIN_NEEDS_OWNER' in v_def) > 0
       OR position('forbidden: owner only' in v_def) = 0 THEN
      RAISE EXCEPTION 'r886 postcheck: % did not go back to the owner-only guard', r.sig;
    END IF;
  END LOOP;
END
$r886_wrappers$;

-- assign_admin_role(text,text,text): back to 534's thin pass-through
DO $r886_email$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.assign_admin_role(text,text,text)'::regprocedure);
  IF position('_lock_admin_row' in v_def) = 0 THEN
    RAISE EXCEPTION 'r886: assign_admin_role(text,text,text) does not carry the lock, nothing to undo';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.assign_admin_role(p_email text, p_role text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_assign_admin_role(p_email => p_email, p_role => p_role, p_reason => p_reason);
END;
$function$;$ddl$;
  v_def := pg_get_functiondef('public.assign_admin_role(text,text,text)'::regprocedure);
  IF position('forbidden: owner only' in v_def) = 0
     OR position('_assert_may_appoint' in v_def) > 0
     OR position('DEMOTE_ADMIN_NEEDS_OWNER' in v_def) > 0 THEN
    RAISE EXCEPTION 'r886 postcheck: assign_admin_role(text,text,text) did not go back to the owner-only guard';
  END IF;
END
$r886_email$;

-- the two permission RPCs: remove exactly what 886 inserted, keep 610's rules
DO $r886_rpcs$
DECLARE
  v_def text;
  n int;
  r record;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public.grant_admin_permission(uuid,text,uuid)',
       $q$  PERFORM public._lock_admin_row(p_admin_id);
  PERFORM public._assert_may_delegate(v_actor, p_admin_id,
    public._admin_level_uid(p_admin_id), 'ADMIN_ROLE_ASSIGN');

$q$, ''),
      ('public.revoke_admin_permission(uuid,text,uuid)',
       $q$  PERFORM public._lock_admin_row(p_admin_id);
  PERFORM public._assert_may_delegate(v_actor, p_admin_id,
    public._admin_level_uid(p_admin_id), 'ADMIN_ROLE_ASSIGN');

$q$, '')
    ) AS t(sig, inserted, repl)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('_assert_may_delegate' in v_def) = 0 THEN
      RAISE EXCEPTION 'r886: % does not carry the not-above gate, nothing to undo', r.sig;
    END IF;
    n := (length(v_def) - length(replace(v_def, r.inserted, ''))) / length(r.inserted);
    IF n <> 1 THEN
      RAISE EXCEPTION 'r886: the inserted gate appears % times in % (expected 1)', n, r.sig;
    END IF;
    EXECUTE replace(v_def, r.inserted, r.repl);
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('_assert_may_delegate' in v_def) > 0
       OR position('_lock_admin_row' in v_def) > 0 THEN
      RAISE EXCEPTION 'r886 postcheck: % still carries the gate or the lock', r.sig;
    END IF;
    -- 610's rules are the reason these two functions work; they must survive
    IF position('Not authorized for this admin' in v_def) = 0 THEN
      RAISE EXCEPTION 'r886 postcheck: % lost 610''s supervisor refusal', r.sig;
    END IF;
  END LOOP;
END
$r886_rpcs$;

-- the helpers go last, after nothing calls them, and each drop is guarded by its
-- own no-callers check: a runner that continues after an error must not reach a
-- DROP that something still depends on
DO $r886_helpers$
DECLARE
  v_helper text;
  v_left text;
BEGIN
  FOREACH v_helper IN ARRAY ARRAY[
      'public._assert_no_supervisor_cycle(uuid,uuid)',
      'public._assert_suspend_needs_owner(uuid,uuid)',
      'public._assert_admin_regions_in_scope(uuid,uuid)',
      'public._assert_may_delegate(uuid,uuid,text,text)',
      'public._lock_admin_row(uuid)']
  LOOP
    IF to_regprocedure(v_helper) IS NULL THEN
      CONTINUE;  -- already gone: an earlier run finished this part
    END IF;
    SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text)
      INTO v_left
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public'
       AND p.prokind = 'f'
       AND p.oid <> v_helper::regprocedure
       AND pg_get_functiondef(p.oid) ~ (split_part(v_helper, '(', 1) || '[[:space:]]*\(');
    IF v_left IS NOT NULL THEN
      RAISE EXCEPTION 'r886 refused: these functions still call %, so nothing was dropped: %', v_helper, v_left;
    END IF;
    EXECUTE 'DROP FUNCTION IF EXISTS ' || v_helper;
    IF to_regprocedure(v_helper) IS NOT NULL THEN
      RAISE EXCEPTION 'r886 postcheck: % is still present', v_helper;
    END IF;
  END LOOP;
END
$r886_helpers$;
