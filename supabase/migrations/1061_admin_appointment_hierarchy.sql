-- 1061 is 885, renumbered. Production's registry high-water is 1023 and 885 has no
-- row there, so 885 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 885's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 4 of 18 in the renumber block; see the plan.
-- 885: an admin appoints beneath himself, never above or sideways.
--
-- WHY. 534 made every appointing wrapper owner-only, and nothing since has
-- loosened it: create_admin_account, admin_promote_and_configure_member,
-- admin_assign_region_by_id, assign_admin_region (both forms),
-- admin_set_user_role and admin_apply_role_template each refuse everyone but the
-- owner before they reach the legacy body. 885 re-gates the five appointing
-- wrappers; the two creation wrappers keep that guard (see CREATION below). The owner's rule for the admin
-- hierarchy is top-down: an admin appoints beneath himself, never above himself
-- and never sideways. Today that rule is not implemented anywhere, and the
-- ADMIN_ASSIGN code that 651 lists gates nothing at all. 885 does not reach for
-- it: the gate asks the code the action's own exec demands, so one action needs
-- one grant.
--
-- WHAT. One gate, called by five wrappers in place of the owner-only check:
-- admin_assign_region_by_id, assign_admin_region (both forms),
-- admin_set_user_role and admin_apply_role_template.
--   * nobody signed in, or an admin without the action's own code -
--     ADMIN_REGION_ASSIGN or ADMIN_ROLE_ASSIGN, the same code 658 already demands
--     inside the exec body - : 'APPOINT_NO_PERMISSION' (42501). One code per
--     action: a second, coarser "may appoint" code would let the panel grant a
--     permission that still refuses the action for a reason nobody can see;
--   * a target whose level is not strictly below the actor's: 'APPOINT_NOT_BELOW'
--     (P0001) - this covers sideways and upward in one refusal, because both are
--     "not below";
--   * a target region outside the actor's own regions: 'APPOINT_OUTSIDE_REGION'
--     (P0001). The scope test is public._region_in_scope, the same rule the rest
--     of the platform uses, so 885 does not introduce a second reading of scope;
--   * the owner passes all of it untouched.
--
-- CREATION STAYS OWNER-ONLY. The first draft of this migration gated
-- create_admin_account and admin_promote_and_configure_member on ADMIN_CREATE,
-- so an admin granted that code could mint admins. That is privilege
-- escalation with an audit row: creation stays owner-only, full stop, and the
-- two creation wrappers keep 534's guard untouched (875's test 17 refused to
-- move, and it was right). Consequence: ADMIN_CREATE now gates nothing, the
-- same shape as the ADMIN_ASSIGN finding; both are listed in
-- lib/core/auth/admin_permission_catalog.dart (kAdminPermissionGatesNothing)
-- and hidden from the grant screen.
-- Every appointment that passes writes one audit row with the actor, the target,
-- the target level and the region, before the legacy body runs.
--
-- WHO CAN REACH IT, BEFORE AND AFTER. Before: only the owner could call any of
-- these seven. After: the two creation wrappers are unchanged - still the owner
-- alone. For the other five: the owner, plus an admin who holds the action's own code,
-- whose own
-- level is strictly above the target's, whose region scope covers the target's,
-- AND whom the legacy body already accepts as the target's supervisor
-- (_admin_exec_region and its siblings keep their own tree rule: actor is owner
-- or is_supervisor_of(actor, target)). This migration does not touch that rule,
-- so the net reach is the intersection of both, never wider than the legacy body
-- allowed. The level a target gets is the level of the region he is being put in
-- - the same ladder 875 reads. A village admin cannot appoint anyone; a center
-- admin only into a village inside his own region; a governorate admin only into
-- a center or village inside his governorate.

-- The gate writes its audit row before the legacy body runs, and that is safe:
-- a raise inside the legacy body (the target is not the actor's subordinate, say)
-- rolls the whole statement back, the gate's insert with it, so an
-- ADMIN_APPOINTED row exists only where the appointment actually landed.
--
-- The legacy bodies are untouched. This migration only changes who may reach
-- them.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF to_regprocedure('public.create_admin_account(uuid,uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.admin_promote_and_configure_member(uuid,text,uuid,text[])') IS NULL
     OR to_regprocedure('public.admin_assign_region_by_id(text,uuid,text)') IS NULL
     OR to_regprocedure('public.assign_admin_region(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.assign_admin_region(text,text,text)') IS NULL
     OR to_regprocedure('public.admin_set_user_role(uuid,text)') IS NULL
     OR to_regprocedure('public.admin_apply_role_template(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '885 aborted: a 534 appointing wrapper is missing';
  END IF;
  IF to_regprocedure('public.has_permission(text,uuid,uuid)') IS NULL
     OR to_regprocedure('public._admin_level_uid(uuid)') IS NULL
     OR to_regprocedure('public._region_in_scope(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '885 aborted: the permission gate or the level reader is missing';
  END IF;
  IF position('APPOINT_NOT_BELOW'
              in pg_get_functiondef('public.admin_set_user_role(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '885 aborted: the hierarchy gate is already in the wrappers';
  END IF;
END
$a0$;

-- ---------------------------------------------------------------- the ranks --

CREATE OR REPLACE FUNCTION public._admin_level_rank(p_level text)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT CASE p_level
    WHEN 'owner' THEN 5
    WHEN 'country' THEN 4
    WHEN 'governorate' THEN 3
    WHEN 'center' THEN 2
    WHEN 'village' THEN 1
    ELSE 0
  END;
$f$;
REVOKE ALL ON FUNCTION public._admin_level_rank(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_level_rank(text) TO service_role;

-- the level a region carries, in the same words 875 uses for an admin's level
CREATE OR REPLACE FUNCTION public._region_level(p_region uuid)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT COALESCE((
    SELECT CASE
      WHEN r.type = 'country' THEN 'country'
      WHEN r.type = 'governorate' THEN 'governorate'
      WHEN r.type IN ('markaz','city','new_city','district','area') THEN 'center'
      WHEN r.type = 'village' THEN 'village'
      ELSE 'none'
    END
      FROM public.regions r
     WHERE r.id = p_region), 'none');
$f$;
REVOKE ALL ON FUNCTION public._region_level(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._region_level(uuid) TO service_role;



-- ----------------------------------------------------------------- the gate --

CREATE OR REPLACE FUNCTION public._assert_may_appoint(
  p_actor uuid, p_target uuid, p_target_level text, p_region uuid, p_permission text)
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
                         'level', p_target_level, 'region', p_region::text,
                         'by', 'owner'));
    RETURN;
  END IF;
  -- The action's own code, asked without a region on purpose: has_permission()
  -- applies _region_in_scope itself, so passing the region here would turn every
  -- out-of-region attempt into APPOINT_NO_PERMISSION and APPOINT_OUTSIDE_REGION
  -- could never fire.
  IF NOT public.has_permission(p_permission, NULL) THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  v_actor_level := public._admin_level_uid(p_actor);
  IF public._admin_level_rank(p_target_level) >= public._admin_level_rank(v_actor_level)
     OR public._admin_level_rank(p_target_level) = 0 THEN
    RAISE EXCEPTION 'APPOINT_NOT_BELOW' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public._region_in_scope(p_actor, p_region) THEN
    RAISE EXCEPTION 'APPOINT_OUTSIDE_REGION' USING ERRCODE = 'P0001';
  END IF;
  PERFORM public.write_audit('ADMIN_APPOINTED', 'users', coalesce(p_target::text, ''),
    jsonb_build_object('actor', p_actor::text, 'target', p_target::text,
                       'level', p_target_level, 'region', p_region::text,
                       'by', 'admin', 'actor_level', v_actor_level));
END
$f$;
REVOKE ALL ON FUNCTION public._assert_may_appoint(uuid, uuid, text, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._assert_may_appoint(uuid, uuid, text, uuid, text) TO service_role;

-- ------------------------------------------------- the five appointing wrappers --
-- Each keeps its body and its legacy call; only the guard changes, and it is
-- replaced exactly once per function or the migration aborts. The two creation
-- wrappers are checked below to still carry 534's owner-only guard.

DO $b0$
DECLARE
  v_old text := $q$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;$q$;
  v_def text;
  n int;
  r record;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public.admin_assign_region_by_id(text,uuid,text)',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), NULL,
    public._region_level(p_region_id), p_region_id, 'ADMIN_REGION_ASSIGN');$q$),
      ('public.assign_admin_region(uuid,uuid,text)',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), p_admin_id,
    public._region_level(p_region_id), p_region_id, 'ADMIN_REGION_ASSIGN');$q$),
      ('public.assign_admin_region(text,text,text)',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), NULL,
    public._region_level((SELECT r.id FROM public.regions r
                           WHERE r.code = p_region OR r.name_ar = p_region LIMIT 1)),
    (SELECT r.id FROM public.regions r
      WHERE r.code = p_region OR r.name_ar = p_region LIMIT 1),
    'ADMIN_REGION_ASSIGN');$q$),
      ('public.admin_set_user_role(uuid,text)',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), p_user_id,
    public._admin_level_uid(p_user_id),
    (SELECT a.region_id FROM public.admin_region_assignments a
      WHERE a.admin_id = p_user_id ORDER BY a.region_id LIMIT 1),
    'ADMIN_ROLE_ASSIGN');$q$),
      ('public.admin_apply_role_template(uuid,text,text)',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), p_admin_id,
    public._admin_level_uid(p_admin_id),
    (SELECT a.region_id FROM public.admin_region_assignments a
      WHERE a.admin_id = p_admin_id ORDER BY a.region_id LIMIT 1),
    'ADMIN_ROLE_ASSIGN');$q$)
    ) AS t(sig, repl)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF n <> 1 THEN
      RAISE EXCEPTION '885 aborted: the owner-only guard appears % times in % (expected 1)', n, r.sig;
    END IF;
    EXECUTE replace(v_def, v_old, r.repl);
    IF position('_assert_may_appoint' in pg_get_functiondef(r.sig::regprocedure)) = 0 THEN
      RAISE EXCEPTION '885 postcheck: % did not take the gate', r.sig;
    END IF;
  END LOOP;
  -- creation stays owner-only: both creation wrappers must still carry 534's
  -- guard and no gate, or something else touched them and this migration stops.
  FOR r IN
    SELECT * FROM (VALUES
      ('public.create_admin_account(uuid,uuid,uuid,text)'),
      ('public.admin_promote_and_configure_member(uuid,text,uuid,text[])')
    ) AS t(sig)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('forbidden: owner only' in v_def) = 0
       OR position('_assert_may_appoint' in v_def) > 0 THEN
      RAISE EXCEPTION '885 postcheck: % no longer carries the owner-only guard', r.sig;
    END IF;
  END LOOP;
END
$b0$;
