-- 885: an admin appoints beneath himself, never above or sideways.
--
-- WHY. 534 made every appointing wrapper owner-only, and nothing since has
-- loosened it: create_admin_account, admin_promote_and_configure_member,
-- admin_assign_region_by_id, assign_admin_region (both forms),
-- admin_set_user_role and admin_apply_role_template each refuse everyone but the
-- owner before they reach the legacy body. The owner's rule for the admin
-- hierarchy is top-down: an admin appoints beneath himself, never above himself
-- and never sideways. Today that rule is not implemented anywhere, and the
-- ADMIN_ASSIGN code that 651 lists gates nothing at all.
--
-- WHAT. One gate, called by all seven wrappers in place of the owner-only check:
--   * nobody signed in, or an admin without ADMIN_ASSIGN covering the target
--     region: 'APPOINT_NO_PERMISSION' (42501);
--   * a target whose level is not strictly below the actor's: 'APPOINT_NOT_BELOW'
--     (P0001) - this covers sideways and upward in one refusal, because both are
--     "not below";
--   * a target region that is not one of the actor's own regions or a descendant
--     of one: 'APPOINT_OUTSIDE_REGION' (P0001);
--   * the owner passes all of it untouched.
-- Every appointment that passes writes one audit row with the actor, the target,
-- the target level and the region, before the legacy body runs.
--
-- WHO CAN REACH IT, BEFORE AND AFTER. Before: only the owner could call any of
-- these seven. After: the owner, plus an admin holding ADMIN_ASSIGN whose own
-- level is strictly above the target's and whose region covers the target's.
-- Nobody else gains anything, no new caller appears, and the level a target gets
-- is the level of the region he is being put in - the same level the ladder in
-- 875 reads. A village admin cannot appoint anyone; a center admin can appoint
-- only into a village inside his own region; a governorate admin only into a
-- center or village inside his governorate.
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
     OR to_regprocedure('public._admin_level_uid(uuid)') IS NULL THEN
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

-- is p_region one of the actor's own regions, or below one of them?
CREATE OR REPLACE FUNCTION public._region_in_admin_scope(p_actor uuid, p_region uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $f$
  WITH RECURSIVE under(root) AS (
    SELECT a.region_id
      FROM public.admin_region_assignments a
     WHERE a.admin_id = p_actor AND a.region_id IS NOT NULL
    UNION
    SELECT r.id
      FROM public.regions r
      JOIN under u ON r.parent_region_id = u.root
  )
  SELECT p_region IS NOT NULL AND EXISTS (SELECT 1 FROM under WHERE root = p_region);
$f$;
REVOKE ALL ON FUNCTION public._region_in_admin_scope(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._region_in_admin_scope(uuid, uuid) TO service_role;

-- ----------------------------------------------------------------- the gate --

CREATE OR REPLACE FUNCTION public._assert_may_appoint(
  p_actor uuid, p_target uuid, p_target_level text, p_region uuid)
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
  IF NOT public.has_permission('ADMIN_ASSIGN', p_region) THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  v_actor_level := public._admin_level_uid(p_actor);
  IF public._admin_level_rank(p_target_level) >= public._admin_level_rank(v_actor_level)
     OR public._admin_level_rank(p_target_level) = 0 THEN
    RAISE EXCEPTION 'APPOINT_NOT_BELOW' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public._region_in_admin_scope(p_actor, p_region) THEN
    RAISE EXCEPTION 'APPOINT_OUTSIDE_REGION' USING ERRCODE = 'P0001';
  END IF;
  PERFORM public.write_audit('ADMIN_APPOINTED', 'users', coalesce(p_target::text, ''),
    jsonb_build_object('actor', p_actor::text, 'target', p_target::text,
                       'level', p_target_level, 'region', p_region::text,
                       'by', 'admin', 'actor_level', v_actor_level));
END
$f$;
REVOKE ALL ON FUNCTION public._assert_may_appoint(uuid, uuid, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._assert_may_appoint(uuid, uuid, text, uuid) TO service_role;

-- ------------------------------------------------------- the seven wrappers --
-- Each keeps its body and its legacy call; only the guard changes, and it is
-- replaced exactly once per function or the migration aborts.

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
      ('public.create_admin_account(uuid,uuid,uuid,text)',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), p_user_id,
    public._region_level(p_region_id), p_region_id);$q$),
      ('public.admin_promote_and_configure_member(uuid,text,uuid,text[])',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), p_member_id,
    public._region_level(p_region_id), p_region_id);$q$),
      ('public.admin_assign_region_by_id(text,uuid,text)',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), NULL,
    public._region_level(p_region_id), p_region_id);$q$),
      ('public.assign_admin_region(uuid,uuid,text)',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), p_admin_id,
    public._region_level(p_region_id), p_region_id);$q$),
      ('public.assign_admin_region(text,text,text)',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), NULL,
    public._region_level((SELECT r.id FROM public.regions r
                           WHERE r.code = p_region OR r.name_ar = p_region LIMIT 1)),
    (SELECT r.id FROM public.regions r
      WHERE r.code = p_region OR r.name_ar = p_region LIMIT 1));$q$),
      ('public.admin_set_user_role(uuid,text)',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), p_user_id,
    public._admin_level_uid(p_user_id),
    (SELECT a.region_id FROM public.admin_region_assignments a
      WHERE a.admin_id = p_user_id ORDER BY a.region_id LIMIT 1));$q$),
      ('public.admin_apply_role_template(uuid,text,text)',
       $q$  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), p_admin_id,
    public._admin_level_uid(p_admin_id),
    (SELECT a.region_id FROM public.admin_region_assignments a
      WHERE a.admin_id = p_admin_id ORDER BY a.region_id LIMIT 1));$q$)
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
END
$b0$;
