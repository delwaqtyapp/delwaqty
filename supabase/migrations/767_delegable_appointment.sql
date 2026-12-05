-- 767: a delegate who holds the appointment-side permissions can appoint.
--
-- The dead end this closes: 534 made every legacy admin mutator OWNER ONLY as
-- an interim rule, while 744 built the machinery for a non-owner appointer
-- (R3/R4 in _admin_exec_create, R1/R5/R6 in grant_admin_permission). A
-- delegate holding ADMIN_ASSIGN and an appointment right still could not
-- appoint anybody, because the only path the app calls
-- (admin_promote_and_configure_member) answered 'forbidden: owner only'.
--
-- What this migration does: admin_promote_and_configure_member keeps its
-- signature and keeps the owner's behaviour byte for byte (the legacy body),
-- and gains a delegate branch that runs on the 744 guards instead of the
-- legacy body.
--
-- Why the delegate branch does not call the legacy body: that body guards on
-- _is_country_admin_uid(auth.uid()), so a regional delegate never reaches it,
-- and its inner calls are the owner-only wrappers again
-- (assign_admin_role, admin_assign_region_by_id). Opening the legacy chain
-- would have re-opened the unguarded writes 534 closed - in particular
-- _legacy_admin_assign_region_by_id, which inserts admin_region_assignments
-- and rewrites users.region_id with nothing but an is_admin() check.
--
-- Decision, not an omission: every other 534 wrapper stays owner-only.
-- admin_set_user_role, change_admin_supervisor, create_admin_account,
-- deactivate_admin, reactivate_admin, admin_apply_role_template,
-- admin_assign_region_by_id, assign_admin_region, assign_admin_role,
-- grant_admin_permission(uuid,text), revoke_admin_permission are account
-- lifecycle and direct-grant writes, not appointment; each needs its own
-- scope design and its own item. The delegate path here appoints and
-- configures through the guarded executors only.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).

-- ------------------------------------------------------------------ preflight --
DO $g767$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])') IS NULL THEN
    RAISE EXCEPTION '767 aborted: the 534 legacy promote body is missing';
  END IF;
  IF to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '767 aborted: _admin_exec_create(uuid,uuid,uuid,uuid,text) is missing';
  END IF;
  IF to_regprocedure('public.grant_admin_permission(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '767 aborted: grant_admin_permission(uuid,text,uuid) is missing';
  END IF;
  IF to_regclass('public.admin_appointment_grants') IS NULL THEN
    RAISE EXCEPTION '767 aborted: admin_appointment_grants is missing (744 R1)';
  END IF;
  -- The delegate branch is only safe while the 744 containment is really in
  -- the executor it calls. Fail closed if that patch is not there.
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF position('/* 744 R3/R4 */' in v_def) = 0 THEN
    RAISE EXCEPTION '767 aborted: _admin_exec_create does not carry the 744 R3/R4 containment';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 744 R1 */' in v_def) = 0 OR position('/* 744 R5/R6 */' in v_def) = 0 THEN
    RAISE EXCEPTION '767 aborted: grant_admin_permission does not carry the 744 R1/R5/R6 guards';
  END IF;
END
$g767$;

-- ------------------------------------------------- the unified promote RPC --
CREATE OR REPLACE FUNCTION public.admin_promote_and_configure_member(
  p_member_id uuid,
  p_role text,
  p_region_id uuid DEFAULT NULL::uuid,
  p_permissions text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_perm text;
  v_removed text[];
  v_already_admin boolean;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  -- The owner keeps the pre-767 behaviour exactly: the 534 body is the only
  -- path that can demote, reconfigure outside the tree, or work unscoped.
  IF public._is_owner_uid(v_actor) THEN
    RETURN public._legacy_admin_promote_and_configure_member(
      p_member_id => p_member_id,
      p_role => p_role,
      p_region_id => p_region_id,
      p_permissions => p_permissions);
  END IF;

  -- ------------------------------------------------------- delegate branch --
  -- A caller who is neither the owner nor an active admin gets exactly the
  -- denial every other admin mutator gives them ('forbidden: owner only'),
  -- which is the contract admin_lockdown_534_regression.sql pins for all of
  -- them. Saying anything more specific here would tell an inactive or
  -- restricted account how close it came, and 534 rightly refuses it.
  IF NOT public._is_active_admin_uid(v_actor) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  IF p_member_id = v_actor THEN
    RAISE EXCEPTION 'forbidden: you cannot appoint yourself' USING ERRCODE = '42501';
  END IF;
  -- An appointment always lands in a region. A root-level (unscoped)
  -- appointment stays owner-only (744 R3 / ADR-143).
  IF p_region_id IS NULL THEN
    RAISE EXCEPTION 'forbidden: an appointment needs a region' USING ERRCODE = '42501';
  END IF;
  -- Only a plain admin appointment is delegable. Demoting, or handing out a
  -- labelled regional role the app would not enforce, stays with the owner.
  IF p_role IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'forbidden: only the admin role is delegable, got %', COALESCE(p_role, '<null>')
      USING ERRCODE = '42501';
  END IF;
  -- ADMIN_ASSIGN must be held by an explicit, owner-sourced grant that covers
  -- the region. has_permission() is not the right gate here: ADMIN_ASSIGN is
  -- in _default_admin_permissions(), so it answers true for every active
  -- admin with a region and would let any admin appoint. This is the same
  -- "an explicit grant, the default matrix does not count" rule 744 R1 uses.
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_permission_grants g
     WHERE g.admin_id = v_actor
       AND g.permission = 'ADMIN_ASSIGN'
       AND (g.region_id IS NULL OR public._region_within(g.region_id, p_region_id))
  ) THEN
    RAISE EXCEPTION 'forbidden: ADMIN_ASSIGN must be granted explicitly for this region'
      USING ERRCODE = '42501';
  END IF;
  -- Same one-level-below rule 744 R3 enforces inside _admin_exec_create,
  -- applied here as well so the reconfigure branch below cannot be used to
  -- move a subordinate into a grandchild region.
  IF NOT EXISTS (
    SELECT 1
      FROM public.admin_region_assignments a
      JOIN public.regions r ON r.id = p_region_id
     WHERE a.admin_id = v_actor
       AND r.parent_region_id = a.region_id
  ) THEN
    RAISE EXCEPTION 'forbidden: the region must be a direct child of one of your regions'
      USING ERRCODE = '42501';
  END IF;

  SELECT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = p_member_id)
    INTO v_already_admin;

  IF NOT v_already_admin THEN
    -- 744 R3/R4 live inside: direct-child region, appointer is the supervisor.
    PERFORM public._admin_exec_create(v_actor, p_member_id, v_actor, p_region_id, 'descendants');
  ELSE
    -- An admin already below the actor: place them in the region. The
    -- supervisor-of check and the region-in-scope check are in the executor.
    PERFORM public._admin_exec_region(v_actor, p_member_id, p_region_id, 'descendants');
  END IF;

  IF p_permissions IS NOT NULL THEN
    -- Replace-set scoped to this region only, the 603 H6 rule: a delegate
    -- must never wipe grants in another region by configuring this one.
    WITH removed AS (
      DELETE FROM public.admin_permission_grants
       WHERE admin_id = p_member_id
         AND region_id IS NOT DISTINCT FROM p_region_id
         AND NOT (permission = ANY (p_permissions))
      RETURNING permission
    )
    SELECT array_agg(DISTINCT permission ORDER BY permission) INTO v_removed FROM removed;

    FOREACH v_perm IN ARRAY p_permissions LOOP
      IF NOT public._valid_permission(v_perm) THEN
        RAISE EXCEPTION 'unknown permission: %', v_perm USING ERRCODE = '22023';
      END IF;
      -- 744 R1 (appointment right), R5 (strictly fewer) and R6 (finance
      -- shape) are enforced inside this call.
      PERFORM public.grant_admin_permission(p_member_id, v_perm, p_region_id);
    END LOOP;

    IF v_removed IS NOT NULL THEN
      PERFORM public.write_audit(
        'ADMIN_PERMISSIONS_CLEARED_BY_APPOINTER', 'admin_permission_grants',
        p_member_id::text,
        jsonb_build_object('actor', v_actor::text, 'region_id', p_region_id,
                           'permissions', to_jsonb(v_removed)));
    END IF;
  END IF;

  PERFORM public.write_audit(
    'ADMIN_APPOINTED_BY_DELEGATE', 'admin_management', p_member_id::text,
    jsonb_build_object('actor', v_actor::text, 'role', p_role,
                       'region_id', p_region_id,
                       'permissions', to_jsonb(COALESCE(p_permissions, ARRAY[]::text[]))));

  RETURN jsonb_build_object(
    'ok', true,
    'member_id', p_member_id,
    'role', p_role,
    'region_id', p_region_id,
    'appointed_by', v_actor);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[]) TO authenticated, service_role;
