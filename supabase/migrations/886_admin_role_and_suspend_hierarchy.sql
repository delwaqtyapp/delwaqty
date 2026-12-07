-- 886: the same hierarchy gate on the seven admin-management actions that
-- change a person, not a region.
--
-- WHY. 885 gated the five appointing wrappers, so an admin can now put someone
-- beneath himself. The actions that change an existing admin - role, supervisor,
-- suspend, reactivate, grant a permission, revoke a permission - are still
-- owner-only or, for the two permission RPCs, gated by 610's own scope rules with
-- no level comparison at all. Levels exist so a supervisor manages the people
-- below him; if these stay owner-only the ladder is decoration and every admin
-- action queues behind the owner.
--
-- WHAT. The same gate 885 built, called by seven functions:
--   assign_admin_role(uuid,text,text)      ADMIN_ROLE_ASSIGN
--   assign_admin_role(text,text,text)      ADMIN_ROLE_ASSIGN
--   change_admin_supervisor(uuid,uuid,text) ADMIN_SUPERVISOR_ASSIGN
--   deactivate_admin(uuid,text)            ADMIN_SUSPEND
--   reactivate_admin(uuid,text)            ADMIN_SUSPEND
--   grant_admin_permission(uuid,text,uuid)  610's rules, audit ADMIN_ROLE_ASSIGN
--   revoke_admin_permission(uuid,text,uuid) 610's rules, audit ADMIN_ROLE_ASSIGN
--
-- THE RULE, ONE LINE PER RPC. Two rules, not seven, and the difference is what the
-- action moves:
--   grant_admin_permission, revoke_admin_permission
--     NOT ABOVE. Authority moves sideways and down; it does not change the shape of
--     the ladder. A supervisor may hand a permission to a same-level subordinate and
--     only a superior target is refused. A center admin who had to ask someone above
--     them for every grant is the bottleneck the hierarchy exists to remove.
--   assign_admin_role (both forms), change_admin_supervisor, deactivate_admin,
--   reactivate_admin
--     STRICTLY BELOW. These change who is above whom, so a peer and a superior are
--     both refused. This is where the ladder earns its keep.
--   deactivate_admin also carries the suspension cap below: one admin per 24 hours
--   without the owner, and above the village rung not even one.
--   assign_admin_role, both forms, also refuses a DEMOTION from a non-owner. Taking
--   an existing admin out of the admin role deletes the management row and clears the
--   grants (553), and reactivate_admin cannot put the row back: only the owner can
--   recreate it. The suspension cap does not see it either, because it counts
--   ADMIN_DEACTIVATED. Without this rule a non-owner holding ADMIN_ROLE_ASSIGN has an
--   uncapped and irreversible way to remove admin access, which is wider than the
--   containment this file states and is not the delegation the owner asked for.
--   All seven: the owner passes everywhere and a null actor is refused before
--   anything is read. The actor must also hold what the action requires: for the
--   five that is the action's own code, and for grant/revoke it is 610's rule - the
--   actor must already hold the very permission it is handing out. Requiring
--   ADMIN_ROLE_ASSIGN on top of that would have refused the delegation path 610
--   built, where a supervisor holds the code's permission and no appointing code at
--   all, and 603, 744 and user_roles_554 all exercise exactly that path.
--
-- Two shapes, because the functions are not the same shape:
--   * the five 534 wrappers carry one owner-only guard and nothing else. The
--     guard is replaced in place, exactly once per function or the migration
--     aborts, with the gate plus the row lock below. assign_admin_role(text,...)
--     is recreated whole instead: its target is an email, a uuid or a phone and
--     has to be resolved before the gate can be asked about it, and a
--     single-statement guard swap has nowhere to put that.
--   * grant_admin_permission and revoke_admin_permission already have their own
--     guards from 610 - active admin, supervisor of the target, region in scope,
--     and for a grant the actor must already hold that permission by explicit
--     grant. 886 does not remove any of them, and it does not repeat them: it
--     inserts the not-above gate (_assert_may_delegate) beside them, after they
--     have run, so every refusal 610 produces keeps its own error and only the
--     level rule is added on top. 610 already decides the action - a region is
--     required, the actor must supervise the target, and the actor must hold the
--     very permission it grants - and asking that a second time in different words
--     is how the two answers drift apart.
--
-- WHO CAN REACH IT, BEFORE AND AFTER.
--   assign_admin_role (both forms), change_admin_supervisor, deactivate_admin,
--   reactivate_admin: before, the owner alone. After, the owner or an admin whose
--   own level is strictly above the target's and whose region scope covers the
--   target's. This is a widening, and it is the widening the owner asked for:
--   the two absolute rules hold - the owner can act everywhere, and nobody can
--   act on a peer or a superior.
--   grant_admin_permission, revoke_admin_permission: before, 610's rules. After,
--   the same rules plus the not-above comparison, so a same-level subordinate stays
--   reachable and a superior target does not. These only narrow: no caller gains a
--   right it did not have.
--   Nobody anonymous gains anything: every wrapper refuses a null actor with
--   APPOINT_NO_PERMISSION before it reads anything.
--
-- LOCK ORDER. _assert_may_appoint (885) takes no row locks: it reads the actor's
-- level and scope, then writes its audit row. So without a lock the target's
-- level and region can change between the check and the write, and a target can
-- be demoted, re-regioned or deactivated by someone else in the window. Every one
-- of the seven therefore locks the target's admin_management row FOR UPDATE
-- before asking the gate, through public._lock_admin_row, and that row is always
-- taken before admin_permission_grants: grant and revoke touch the grants table
-- only after the same lock. One order everywhere, so two admins deactivating each
-- other do not deadlock - one waits and then loses cleanly with a refusal.
--
-- THE SUSPENSION CAP, AND WHAT IT IS FOR. deactivate_admin is the one action whose
-- damage is counted in accounts, so it carries a second fence on top of the ladder: a
-- non-owner may suspend a village-rung admin once in any 24 hours, and a suspension
-- above the village rung needs the owner. A center admin suspending the village admin
-- under him is the ordinary case and stays single-actor; a sweep of ten meets the
-- owner at the second one, so one compromised admin account costs at most one account.
-- The threat fenced is a stolen or misused admin account, not a dishonest admin: the
-- ADMIN_* codes are owner-only permissions that only the owner can grant, so an admin
-- cannot arm another admin, and a dishonest one is a personnel problem no migration
-- fixes. The village rung is exempt because it is the bottom of the ladder and the
-- work a center or governorate admin does daily; the 24-hour count is what stops that
-- exemption from becoming the sweep. The count reads the ADMIN_DEACTIVATED rows the
-- action already writes, in the same transaction, so there is no counter to drift
-- away from the audit, and a refused attempt rolls back with its own row and spends
-- nothing.
--
-- EVERY REGION, NOT THE FIRST. The five person actions act on the person, so the
-- region check cannot be the gate's single region: a target assigned to a center
-- inside the actor's scope and to a village outside it would pass a first-region
-- proxy. The gate is still asked about one region, and
-- public._assert_admin_regions_in_scope then requires every region the target holds
-- to be inside the actor's scope. A target with no region rows is a global admin -
-- _region_in_scope answers true for one - and the level rule refuses the person
-- actions on him anyway.
--
-- The audit row comes from 885's gate, so it keeps that event name
-- (ADMIN_APPOINTED). Each action's own body still writes its own audit row; 886
-- adds one gate row, it does not replace them.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

-- ------------------------------------------------------------- preconditions --
DO $a0$
DECLARE
  v_old constant text := $q$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;$q$;
  v_def text;
  n int;
  r record;
BEGIN
  IF to_regprocedure('public._assert_may_appoint(uuid,uuid,text,uuid,text)') IS NULL
     OR to_regprocedure('public._admin_level_uid(uuid)') IS NULL
     OR to_regprocedure('public._region_level(uuid)') IS NULL THEN
    RAISE EXCEPTION '886 aborted: 885 is not applied, so there is no gate to call';
  END IF;
  FOR r IN
    SELECT * FROM (VALUES
      ('public.assign_admin_role(uuid,text,text)'),
      ('public.change_admin_supervisor(uuid,uuid,text)'),
      ('public.deactivate_admin(uuid,text)'),
      ('public.reactivate_admin(uuid,text)')
    ) AS t(sig)
  LOOP
    IF to_regprocedure(r.sig) IS NULL THEN
      RAISE EXCEPTION '886 aborted: % is missing', r.sig;
    END IF;
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('_assert_may_appoint' in v_def) > 0 THEN
      RAISE EXCEPTION '886 aborted: % already carries the gate', r.sig;
    END IF;
    n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF n <> 1 THEN
      RAISE EXCEPTION '886 aborted: the owner-only guard appears % times in % (expected 1)', n, r.sig;
    END IF;
  END LOOP;
  IF to_regprocedure('public.assign_admin_role(text,text,text)') IS NULL THEN
    RAISE EXCEPTION '886 aborted: assign_admin_role(text,text,text) is missing';
  END IF;
  v_def := pg_get_functiondef('public.assign_admin_role(text,text,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) > 0 THEN
    RAISE EXCEPTION '886 aborted: assign_admin_role(text,text,text) already carries the gate';
  END IF;
  IF position('public._legacy_assign_admin_role(p_email => p_email' in v_def) = 0 THEN
    RAISE EXCEPTION '886 aborted: assign_admin_role(text,text,text) no longer passes through to its legacy body';
  END IF;
  FOREACH v_def IN ARRAY ARRAY[
      pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure),
      pg_get_functiondef('public.revoke_admin_permission(uuid,text,uuid)'::regprocedure)]
  LOOP
    IF position('_assert_may_appoint' in v_def) > 0
       OR position('_assert_may_delegate' in v_def) > 0 THEN
      RAISE EXCEPTION '886 aborted: a permission RPC already carries a gate';
    END IF;
  END LOOP;
END
$a0$;

-- ------------------------------------------------------------- the row lock --
-- One helper so the order is written once and cannot drift between the seven.
-- SECURITY DEFINER because the wrappers call it as the definer; EXECUTE is
-- service_role only, so no signed-in client can call it directly.
CREATE OR REPLACE FUNCTION public._lock_admin_row(p_admin_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
BEGIN
  IF p_admin_id IS NULL THEN
    RETURN;
  END IF;
  PERFORM 1 FROM public.admin_management WHERE admin_id = p_admin_id FOR UPDATE;
END;
$f$;
REVOKE ALL ON FUNCTION public._lock_admin_row(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._lock_admin_row(uuid) TO service_role;

-- --------------------------------------- every region the target holds --
-- One region is not a scope proxy for an action that changes the person. A target
-- holding one region inside the actor's scope and another outside it is refused;
-- the gate cannot see that on its own, because it is asked about a single region.
CREATE OR REPLACE FUNCTION public._assert_admin_regions_in_scope(p_actor uuid, p_target uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_outside uuid[];
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  IF public._is_owner_uid(p_actor) THEN
    RETURN;
  END IF;
  SELECT array_agg(a.region_id ORDER BY a.region_id) INTO v_outside
    FROM public.admin_region_assignments a
   WHERE a.admin_id = p_target
     AND NOT public._region_in_scope(p_actor, a.region_id);
  IF v_outside IS NOT NULL THEN
    RAISE EXCEPTION 'APPOINT_OUTSIDE_REGION' USING ERRCODE = 'P0001';
  END IF;
END;
$f$;
REVOKE ALL ON FUNCTION public._assert_admin_regions_in_scope(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._assert_admin_regions_in_scope(uuid, uuid) TO service_role;

-- ------------------------------------------------ not-above, for the two --
-- 885's gate with one comparison changed: a target whose level is strictly above
-- the actor's is refused, a same-level target is not. Only grant_admin_permission
-- and revoke_admin_permission use it, and only for that comparison: 610 has already
-- refused a caller that does not supervise the target, a region outside scope, and a
-- grant of a permission the actor does not hold, each with its own error. Repeating
-- those here would give two answers to one question.
CREATE OR REPLACE FUNCTION public._assert_may_delegate(
  p_actor uuid, p_target uuid, p_target_level text, p_action text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_actor_level text;
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  IF public._is_owner_uid(p_actor) THEN
    PERFORM public.write_audit('ADMIN_APPOINTED', 'users', coalesce(p_target::text, ''),
      jsonb_build_object('actor', p_actor::text, 'target', p_target::text,
                         'level', p_target_level, 'action', p_action, 'by', 'owner'));
    RETURN;
  END IF;
  v_actor_level := public._admin_level_uid(p_actor);
  IF public._admin_level_rank(p_target_level) > public._admin_level_rank(v_actor_level) THEN
    RAISE EXCEPTION 'APPOINT_NOT_BELOW' USING ERRCODE = 'P0001';
  END IF;
  PERFORM public.write_audit('ADMIN_APPOINTED', 'users', coalesce(p_target::text, ''),
    jsonb_build_object('actor', p_actor::text, 'target', p_target::text,
                       'level', p_target_level, 'action', p_action, 'by', 'admin',
                       'actor_level', v_actor_level, 'rule', 'not_above'));
END;
$f$;
REVOKE ALL ON FUNCTION public._assert_may_delegate(uuid, uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._assert_may_delegate(uuid, uuid, text, text) TO service_role;

-- ------------------------------------------------- one admin, then the owner --
-- See THE SUSPENSION CAP in the header. Village rung: one per actor per 24 hours.
-- Anything above the village rung: the owner, always. Counted from activity_logs,
-- which is where the action's own ADMIN_DEACTIVATED row already lands, in the same
-- transaction as the suspension it records.
-- ------------------------------------------- the supervisor graph stays acyclic --
-- The legacy cycle check reads the graph as it is, so two concurrent moves on
-- different rows can each pass it and commit a graph with a cycle. The move
-- RPC takes this graph lock first, which makes the walk below see the previous
-- move's committed edge, and the walk refuses an edge that would close a loop.
CREATE OR REPLACE FUNCTION public._assert_no_supervisor_cycle(p_target uuid, p_new_supervisor uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_cursor uuid := p_new_supervisor;
  v_steps int := 0;
BEGIN
  IF p_target IS NULL OR v_cursor IS NULL THEN
    RETURN;
  END IF;
  WHILE v_cursor IS NOT NULL LOOP
    IF v_cursor = p_target THEN
      RAISE EXCEPTION 'SUPERVISOR_CYCLE' USING ERRCODE = 'P0001';
    END IF;
    IF v_steps >= 64 THEN
      -- a chain this long is already a cycle somewhere above; refusing is the
      -- safe answer, and it keeps the walk bounded
      RAISE EXCEPTION 'SUPERVISOR_CYCLE' USING ERRCODE = 'P0001';
    END IF;
    SELECT m.supervisor_id INTO v_cursor
      FROM public.admin_management m WHERE m.admin_id = v_cursor;
    v_steps := v_steps + 1;
  END LOOP;
END;
$f$;
REVOKE ALL ON FUNCTION public._assert_no_supervisor_cycle(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._assert_no_supervisor_cycle(uuid, uuid) TO service_role;

CREATE OR REPLACE FUNCTION public._assert_suspend_needs_owner(p_actor uuid, p_target uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_level text;
  v_recent int;
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  IF public._is_owner_uid(p_actor) THEN
    RETURN;
  END IF;
  -- The cap is a cap only if it is atomic. The count below cannot see a
  -- concurrent suspension: that request's audit row commits with its own
  -- statement, so under READ COMMITTED two requests can both count zero and
  -- both suspend an eligible subordinate. The advisory lock is
  -- transaction-scoped and keyed to the actor, so the second request waits
  -- here, then counts the first one's committed row and refuses. Taken after
  -- the owner bypass, because the owner is not capped.
  PERFORM pg_advisory_xact_lock(hashtext('886_suspend_cap'), hashtext(p_actor::text));
  v_level := public._admin_level_uid(p_target);
  IF public._admin_level_rank(v_level) > public._admin_level_rank('village') THEN
    RAISE EXCEPTION 'SUSPEND_ADMIN_NEEDS_OWNER' USING ERRCODE = 'P0001';
  END IF;
  SELECT count(*) INTO v_recent
    FROM public.activity_logs l
   WHERE l.action = 'ADMIN_DEACTIVATED'
     AND l.user_id = p_actor::text
     AND l.timestamp > now() - interval '24 hours';
  IF v_recent >= 1 THEN
    RAISE EXCEPTION 'SUSPEND_SECOND_ADMIN_NEEDS_OWNER' USING ERRCODE = 'P0001';
  END IF;
END;
$f$;
REVOKE ALL ON FUNCTION public._assert_suspend_needs_owner(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._assert_suspend_needs_owner(uuid, uuid) TO service_role;

-- ------------------------------------------------- the five 534 wrappers --
DO $b0$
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
      ('public.assign_admin_role(uuid,text,text)', 'ADMIN_ROLE_ASSIGN', $q$  IF auth.uid() IS NULL THEN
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
      ('public.change_admin_supervisor(uuid,uuid,text)', 'ADMIN_SUPERVISOR_ASSIGN', $q$  IF auth.uid() IS NULL THEN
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
      ('public.deactivate_admin(uuid,text)', 'ADMIN_SUSPEND', $q$  IF auth.uid() IS NULL THEN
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
      ('public.reactivate_admin(uuid,text)', 'ADMIN_SUSPEND', $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_admin_row(p_admin_id);
  PERFORM public._assert_may_appoint(auth.uid(), p_admin_id,
    public._admin_level_uid(p_admin_id),
    (SELECT a.region_id FROM public.admin_region_assignments a
      WHERE a.admin_id = p_admin_id ORDER BY a.region_id LIMIT 1),
    'ADMIN_SUSPEND');
  PERFORM public._assert_admin_regions_in_scope(auth.uid(), p_admin_id);$q$)
    ) AS t(sig, code, repl)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF n <> 1 THEN
      RAISE EXCEPTION '886 aborted: the owner-only guard appears % times in % (expected 1)', n, r.sig;
    END IF;
    EXECUTE replace(v_def, v_old, r.repl);
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('_assert_may_appoint' in v_def) = 0
       OR position('_lock_admin_row' in v_def) = 0 THEN
      RAISE EXCEPTION '886 postcheck: % did not take the gate and the lock', r.sig;
    END IF;
    -- the legacy call must survive the rewrite: the gate changes who reaches it,
    -- never what it does
    IF position('_legacy_' in v_def) = 0 THEN
      RAISE EXCEPTION '886 postcheck: % lost its legacy call', r.sig;
    END IF;
  END LOOP;
  -- the supervisor move must carry the graph lock and the walk, or two
  -- concurrent moves can still commit a cycle
  v_def := pg_get_functiondef('public.change_admin_supervisor(uuid,uuid,text)'::regprocedure);
  IF position('_assert_no_supervisor_cycle' in v_def) = 0
     OR position('886_supervisor_graph' in v_def) = 0 THEN
    RAISE EXCEPTION '886 postcheck: change_admin_supervisor did not take the graph guard';
  END IF;
  v_def := pg_get_functiondef('public.deactivate_admin(uuid,text)'::regprocedure);
  IF position('_assert_suspend_needs_owner' in v_def) = 0 THEN
    RAISE EXCEPTION '886 postcheck: deactivate_admin lost the suspension cap';
  END IF;
  -- The uuid form only. The email form is not created until below this block,
  -- so checking it here read the pre-886 body and the migration aborted on its
  -- own postcheck. A postcheck that runs before the thing it checks is the same
  -- defect as a test that passes for a reason that does not exist; it failed
  -- loudly here only by luck. Its half runs after the function exists.
  IF position('DEMOTE_ADMIN_NEEDS_OWNER' in pg_get_functiondef('public.assign_admin_role(uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '886 postcheck: a delegated caller can still demote an existing admin (uuid form)';
  END IF;
END
$b0$;

-- ------------------------------- assign_admin_role(text,text,text), recreated --
-- The target is an email, a member uuid or a phone (the #35 lookup contract 385
-- wrote), so it is resolved once, locked, then judged. The legacy call and its
-- argument names are exactly 534's, and the precheck above refuses to run if that
-- call is not still there.
CREATE OR REPLACE FUNCTION public.assign_admin_role(p_email text, p_role text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_target uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  SELECT u.id INTO v_target
    FROM public.users u
   WHERE lower(u.email) = lower(btrim(p_email))
      OR u.id::text = btrim(p_email)
      OR u.phone = btrim(p_email)
   LIMIT 1;
  PERFORM public._lock_admin_row(v_target);
  PERFORM public._assert_may_appoint(auth.uid(), v_target,
    public._admin_level_uid(v_target),
    (SELECT a.region_id FROM public.admin_region_assignments a
      WHERE a.admin_id = v_target ORDER BY a.region_id LIMIT 1),
    'ADMIN_ROLE_ASSIGN');
  PERFORM public._assert_admin_regions_in_scope(auth.uid(), v_target);
  -- 886: the same demotion rule as the uuid form, expressed on this form's role
  -- vocabulary. A member role takes the target out of the admin role; an admin-scope
  -- name ('center_admin' and the rest) maps to users.role = 'admin' in 385's body and
  -- moves nothing, so it is not a demotion and stays available to a delegated caller.
  IF NOT public._is_owner_uid(auth.uid())
     AND p_role IN ('customer', 'driver', 'merchant', 'provider', 'delivery')
     AND EXISTS (SELECT 1 FROM public.admin_management m WHERE m.admin_id = v_target) THEN
    RAISE EXCEPTION 'DEMOTE_ADMIN_NEEDS_OWNER' USING ERRCODE = 'P0001';
  END IF;
  -- The identifier is resolved once, above, and the write is bound to that id.
  -- Passing p_email through would let the legacy executor resolve it a second time:
  -- an email or phone changed between the two lookups would send an admin action to
  -- an account the gate never judged. The executor accepts a uuid in the same
  -- parameter (385's lookup contract), so the approved row is the written row.
  PERFORM public._legacy_assign_admin_role(p_email => v_target::text, p_role => p_role, p_reason => p_reason);
END;
$function$;
REVOKE ALL ON FUNCTION public.assign_admin_role(text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_admin_role(text,text,text) TO authenticated, service_role;

-- The email form's half of the demotion postcheck, after the function it reads.
DO $b1$
BEGIN
  IF position('DEMOTE_ADMIN_NEEDS_OWNER' in pg_get_functiondef('public.assign_admin_role(text,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '886 postcheck: a delegated caller can still demote an existing admin (email form)';
  END IF;
END
$b1$;

-- ------------------------------------- grant_admin_permission and revoke --
-- Beside 610's guards, never instead of them: the insert goes in after the
-- function's own checks have run, so every refusal 610 produces keeps its own
-- error, and the level rule is added on top. The lock is taken first, in the same
-- order as the five wrappers.
DO $c0$
DECLARE
  v_def text;
  n int;
  r record;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public.grant_admin_permission(uuid,text,uuid)',
       $q$  INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by, region_id)$q$,
       $q$  PERFORM public._lock_admin_row(p_admin_id);
  -- 610's active-target check runs before this lock. A suspension holds the same
  -- row, so the check can be true and the state gone by the time the lock is
  -- granted: the grant would then land on an account whose grants the suspension
  -- just cleared, and become effective again on reactivation. The lock is not the
  -- fix; the re-read after it is.
  --
  -- Only the grant re-reads. The revoke below deliberately does not: a revoke
  -- removes authority and cannot grant anything, so refusing it because the target
  -- was suspended a moment ago would leave the row behind to become effective again
  -- on reactivation - the exact hazard this check exists to prevent. The asymmetry
  -- is the point: the dangerous direction re-reads, the safe direction proceeds.
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_management m
    JOIN public.users u ON u.id = m.admin_id
    WHERE m.admin_id = p_admin_id AND m.is_active AND u.role = 'admin'
  ) THEN
    RAISE EXCEPTION 'TARGET_NOT_ACTIVE' USING ERRCODE = '42501',
      HINT = 'the target was suspended while this request waited for its row';
  END IF;
  PERFORM public._assert_may_delegate(v_actor, p_admin_id,
    public._admin_level_uid(p_admin_id), 'ADMIN_ROLE_ASSIGN');

  INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by, region_id)$q$),
      ('public.revoke_admin_permission(uuid,text,uuid)',
       $q$  -- 610 L9: capture the (permission, region) pairs actually deleted$q$,
       $q$  PERFORM public._lock_admin_row(p_admin_id);
  -- no active-target re-read here, on purpose: see the note above the grant's
  -- re-read. A revoke must be able to clean up after a suspension, not be refused
  -- by it.
  PERFORM public._assert_may_delegate(v_actor, p_admin_id,
    public._admin_level_uid(p_admin_id), 'ADMIN_ROLE_ASSIGN');

  -- 610 L9: capture the (permission, region) pairs actually deleted$q$)
    ) AS t(sig, anchor, repl)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    n := (length(v_def) - length(replace(v_def, r.anchor, ''))) / length(r.anchor);
    IF n <> 1 THEN
      RAISE EXCEPTION '886 aborted: the anchor appears % times in % (expected 1)', n, r.sig;
    END IF;
    EXECUTE replace(v_def, r.anchor, r.repl);
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('_assert_may_delegate' in v_def) = 0
       OR position('_lock_admin_row' in v_def) = 0 THEN
      RAISE EXCEPTION '886 postcheck: % did not take the not-above gate and the lock', r.sig;
    END IF;
    IF position('_assert_may_appoint' in v_def) > 0 THEN
      RAISE EXCEPTION '886 postcheck: % took the strictly-below gate instead of not above', r.sig;
    END IF;
    -- 610's own refusals must all still be there: this migration narrows those
    -- two functions, it does not replace their rules.
    IF position('Not authorized for this admin' in v_def) = 0 THEN
      RAISE EXCEPTION '886 postcheck: % lost 610''s supervisor refusal', r.sig;
    END IF;
  END LOOP;
  IF position('You do not hold this permission'
              in pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '886 postcheck: grant_admin_permission lost 610''s explicit-grant rule';
  END IF;
  IF position('Nothing to revoke in your scope'
              in pg_get_functiondef('public.revoke_admin_permission(uuid,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '886 postcheck: revoke_admin_permission lost 610''s scope refusal';
  END IF;
END
$c0$;

-- -------------------------------------------------------------- postchecks --
DO $d0$
DECLARE
  v_def text;
  r record;
BEGIN
  -- the four person actions and the two role forms: strictly below, and every
  -- region the target holds
  FOR r IN
    SELECT * FROM (VALUES
      ('public.assign_admin_role(uuid,text,text)'),
      ('public.assign_admin_role(text,text,text)'),
      ('public.change_admin_supervisor(uuid,uuid,text)'),
      ('public.deactivate_admin(uuid,text)'),
      ('public.reactivate_admin(uuid,text)')
    ) AS t(sig)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('_assert_may_appoint' in v_def) = 0 THEN
      RAISE EXCEPTION '886 postcheck: % does not call the strictly-below gate', r.sig;
    END IF;
    IF position('_assert_admin_regions_in_scope' in v_def) = 0 THEN
      RAISE EXCEPTION '886 postcheck: % does not check every region of the target', r.sig;
    END IF;
    IF position('_assert_may_delegate' in v_def) > 0 THEN
      RAISE EXCEPTION '886 postcheck: % took the not-above gate instead of strictly below', r.sig;
    END IF;
  END LOOP;
  IF position('_assert_suspend_needs_owner'
              in pg_get_functiondef('public.deactivate_admin(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '886 postcheck: deactivate_admin lost the suspension cap';
  END IF;
  IF position('_assert_suspend_needs_owner'
              in pg_get_functiondef('public.reactivate_admin(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '886 postcheck: reactivate_admin took the suspension cap';
  END IF;
  -- the two permission RPCs: not above, and none of the strictly-below rule
  FOR r IN
    SELECT * FROM (VALUES
      ('public.grant_admin_permission(uuid,text,uuid)'),
      ('public.revoke_admin_permission(uuid,text,uuid)')
    ) AS t(sig)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('_assert_may_delegate' in v_def) = 0 THEN
      RAISE EXCEPTION '886 postcheck: % does not call the not-above gate', r.sig;
    END IF;
    IF position('_assert_may_appoint' in v_def) > 0 THEN
      RAISE EXCEPTION '886 postcheck: % still carries the strictly-below rule', r.sig;
    END IF;
  END LOOP;
  -- creation stays owner-only, exactly as 885 left it
  FOR r IN
    SELECT * FROM (VALUES
      ('public.create_admin_account(uuid,uuid,uuid,text)'),
      ('public.admin_promote_and_configure_member(uuid,text,uuid,text[])')
    ) AS t(sig)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('forbidden: owner only' in v_def) = 0
       OR position('_assert_may_appoint' in v_def) > 0 THEN
      RAISE EXCEPTION '886 postcheck: % no longer carries the owner-only guard', r.sig;
    END IF;
  END LOOP;
END
$d0$;
