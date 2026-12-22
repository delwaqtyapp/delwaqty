-- production_functions_2026_12_06.sql
--
-- WHAT THIS IS: the live body of every function in production's public schema
-- whose text appears in no migration file in this repository. It is a record of
-- what production runs today, not a migration and not an intent. Applying it
-- would overwrite the database with itself; do not apply it. Its use is to make
-- production readable from the tree, and to be diffed against when a later run
-- asks whether production moved.
--
-- WHEN READ: 2026-12-06, project bttnlkmwhorjamzemwda (delwaqty production),
-- role backup_ro / management API, read-only. Nothing was written to production.
-- NOT BYTE-EXACT SINCE 2026-12-20: two wamids were removed from this file on that date for
-- privacy, so it is no longer a byte-for-byte copy of production's registry text. The
-- function bodies below are otherwise as read; a diff against production should expect
-- those two removals and nothing else.
--
-- HOW IT WAS PRODUCED: for every public function not owned by an extension
-- (pg_depend.deptype <> 'e'), md5(prosrc) was compared with the md5 of every
-- dollar-quoted body in supabase/migrations/*.sql (417 files, 1,616 distinct
-- bodies). 881 of 981 matched. These 100 did not. Each entry carries the md5 of
-- its prosrc so a later run can tell whether production has moved since.
--
-- LIMITS: a function whose body differs only in whitespace counts as unmatched;
-- a function written with an inline single-quoted body would be missed by the
-- parser and appear here even if a file has it. Signatures are identity arguments.
--
-- CROSS-REFERENCE: of these 100, 99 have a migration file that defines a function
-- with the same name and a different body; 1 have no file naming them at all.
-- The file list per function is in the comment above each entry.

-- ===== _admin_exec_create(p_actor uuid, p_user_id uuid, p_supervisor_id uuid, p_region_id uuid, p_scope text) | prosrc md5 559ded5bcbb505a8ec6fd26fe3721eb2 =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public._admin_exec_create(p_actor uuid, p_user_id uuid, p_supervisor_id uuid DEFAULT NULL::uuid, p_region_id uuid DEFAULT NULL::uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_supervisor uuid;
  v_role text;
BEGIN
  IF NOT (public._is_owner_uid(p_actor) OR public._is_active_admin_uid(p_actor)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 649: a non-owner needs an EXPLICIT ADMIN_CREATE grant (the default
  -- matrix does not count), unscoped or covering the target region. /* 649 */
  IF NOT public._is_owner_uid(p_actor)
     AND NOT EXISTS (
       SELECT 1 FROM public.admin_permission_grants g
        WHERE g.admin_id = p_actor
          AND g.permission = 'ADMIN_CREATE'
          AND (g.region_id IS NULL
               OR (p_region_id IS NOT NULL
                   AND public._region_within(g.region_id, p_region_id)))
     ) THEN
    RAISE EXCEPTION 'Not authorized: ADMIN_CREATE has not been granted to you'
      USING ERRCODE = '42501';
  END IF;
  -- 658: the approver must hold the code (see _exec_requires_grant). /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_CREATE', p_region_id);
  -- 744 R3/R4: appointment is strictly one level below the appointer,
  -- and the appointer is the supervisor. /* 744 R3/R4 */
  IF NOT public._is_owner_uid(p_actor) THEN
    IF p_supervisor_id IS NOT NULL AND p_supervisor_id IS DISTINCT FROM p_actor THEN
      RAISE EXCEPTION 'Not authorized: the supervisor must be the appointer'
        USING ERRCODE = '42501';
    END IF;
    IF p_region_id IS NOT NULL AND NOT EXISTS (
      SELECT 1
        FROM public.admin_region_assignments a
        JOIN public.regions r ON r.id = p_region_id
       WHERE a.admin_id = p_actor
         AND r.parent_region_id = a.region_id
    ) THEN
      RAISE EXCEPTION 'Not authorized: the target region must be a direct child of one of your regions'
        USING ERRCODE = '42501';
    END IF;
  END IF;
  SELECT role INTO v_role FROM public.users WHERE id = p_user_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User not found';
  END IF;
  IF v_role = 'owner' THEN
    RAISE EXCEPTION 'Cannot manage the owner';
  END IF;
  IF EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = p_user_id) THEN
    RAISE EXCEPTION 'User is already an admin';
  END IF;
  -- (c) only owner creates admin at root level
  IF p_supervisor_id IS NULL AND NOT public._is_owner_uid(p_actor) THEN
    RAISE EXCEPTION 'Only the owner creates admins at root level';
  END IF;
  v_supervisor := COALESCE(p_supervisor_id, p_actor);
  IF v_supervisor = p_user_id THEN
    RAISE EXCEPTION 'Cannot supervise yourself';
  END IF;
  IF NOT (public._is_owner_uid(v_supervisor) OR public._is_active_admin_uid(v_supervisor)) THEN
    RAISE EXCEPTION 'Invalid supervisor';
  END IF;
  -- placement must stay inside the actor's branch
  IF NOT public._is_owner_uid(p_actor)
     AND v_supervisor <> p_actor
     AND NOT public.is_supervisor_of(p_actor, v_supervisor) THEN
    RAISE EXCEPTION 'Supervisor outside your branch';
  END IF;
  -- (b) region containment
  IF p_region_id IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_region_id) THEN
      RAISE EXCEPTION 'Region not found';
    END IF;
    IF NOT public._is_owner_uid(p_actor)
       AND NOT public._region_in_scope(p_actor, p_region_id) THEN
      RAISE EXCEPTION 'Region outside your scope';
    END IF;
  END IF;

  INSERT INTO public.admin_management (admin_id, supervisor_id, is_active, created_by)
  VALUES (p_user_id, v_supervisor, true, p_actor);

  UPDATE public.users SET role = 'admin' WHERE id = p_user_id;

  IF p_region_id IS NOT NULL THEN
    INSERT INTO public.admin_region_assignments (admin_id, region_id, scope, created_by)
    VALUES (p_user_id, p_region_id, p_scope, p_actor)
    ON CONFLICT (admin_id, region_id)
    DO UPDATE SET scope = EXCLUDED.scope, created_by = EXCLUDED.created_by;
  END IF;

  PERFORM public.write_audit(
    'ADMIN_CREATED', 'admin_management', p_user_id::text,
    jsonb_build_object('actor', p_actor::text, 'supervisor', v_supervisor::text,
                       'region_id', p_region_id, 'scope', p_scope));

  INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    p_user_id,
    'Admin account created',
    'You now have admin access.' /* 584 */,
    'admin_management',
    jsonb_build_object('admin_id', p_user_id::text, 'supervisor_id', v_supervisor::text),
    '/admin/branches',
    'admin-create-' || p_user_id::text || '-' || gen_random_uuid()::text
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
END;
$function$


-- ===== _admin_exec_deactivate(p_actor uuid, p_admin_id uuid, p_reason text) | prosrc md5 5c827f153f72ff05e5c1fd94969015a4 =====
-- repo files defining this name: 000_baseline.sql, 553_demote_clears_permission_grants.sql
CREATE OR REPLACE FUNCTION public._admin_exec_deactivate(p_actor uuid, p_admin_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_target_role text;
  -- 553: codes removed by the deactivation cleanup, for the audit payload.
  v_removed_permissions text[];
  v_removed_regions uuid[]; -- 610 M9
  v_removed_grants jsonb; -- 610 M9
  v_deactivated_at timestamptz; -- 610 L6
BEGIN
  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_SUSPEND', NULL);
  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot deactivate yourself';
  END IF;
  IF NOT (public._is_owner_uid(p_actor) OR public.is_supervisor_of(p_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = p_admin_id AND is_active) THEN
    RAISE EXCEPTION 'Not an active admin';
  END IF;
  SELECT role INTO v_target_role FROM public.users WHERE id = p_admin_id FOR UPDATE /* 573 */;
  IF v_target_role = 'owner' THEN
    RAISE EXCEPTION 'Cannot deactivate the owner';
  END IF;

  -- 610 M3: see _admin_exec_role -- the 477 trigger would refuse the
  -- cleanup below with a bare 42501.
  IF NOT public._is_owner_uid(p_actor) AND EXISTS (
    SELECT 1 FROM public.admin_permission_grants
     WHERE admin_id = p_admin_id AND permission = 'VERIFICATION_GRANT'
  ) THEN
    RAISE EXCEPTION 'forbidden: owner only - deactivating an admin who holds VERIFICATION_GRANT requires the owner'
      USING ERRCODE = '42501';
  END IF;

  UPDATE public.admin_management
    SET is_active = false, updated_at = now(),
        role_before_deactivation = v_target_role -- 603 M2
    WHERE admin_id = p_admin_id
    RETURNING updated_at INTO v_deactivated_at; -- 610 L6

  -- defense-in-depth: demote so literal `role = 'admin'` checks also fail
  UPDATE public.users SET role = 'customer' WHERE id = p_admin_id;

  -- 603 M1: 572's extra-role cleanup, applied to deactivation too. The role
  -- is now 'customer'; drop the duplicate customer extra and clear a stale
  -- active-role pointer, exactly as 572 does on role change. Valid extras
  -- (e.g. a merchant extra) are kept.
  DECLARE
    v_removed_extra text[];
  BEGIN
    WITH removed AS (
      DELETE FROM public.user_roles
       WHERE user_id = p_admin_id
         AND role = 'customer'
       RETURNING role
    )
    SELECT array_agg(DISTINCT role ORDER BY role) INTO v_removed_extra FROM removed;
    DELETE FROM public.user_active_role a
     WHERE a.user_id = p_admin_id
       AND a.role IS DISTINCT FROM 'customer'
       AND NOT EXISTS (SELECT 1 FROM public.user_roles r
                        WHERE r.user_id = p_admin_id AND r.role = a.role);
    IF v_removed_extra IS NOT NULL THEN
      PERFORM public.write_audit(
        'USER_ROLES_CLEARED_ON_DEACTIVATE', 'user_roles', p_admin_id::text,
        jsonb_build_object('actor', p_actor::text, 'roles', to_jsonb(v_removed_extra), 'reason', p_reason));
    END IF;
  END; -- 603 M1

  -- 553: deactivation is the same door as demotion (reactivation restores
  -- role='admin', and grant_admin_permission inserts ON CONFLICT DO NOTHING,
  -- so leftover grants would silently come back). Clear them and audit the
  -- removed codes.
  WITH removed AS (
    DELETE FROM public.admin_permission_grants
     WHERE admin_id = p_admin_id
     RETURNING permission, region_id
  )
  SELECT array_agg(DISTINCT permission ORDER BY permission),
         array_agg(DISTINCT region_id ORDER BY region_id),
         (SELECT jsonb_agg(jsonb_build_object('permission', d.permission, 'region_id', d.region_id)
                           ORDER BY d.permission, d.region_id NULLS LAST)
            FROM (SELECT DISTINCT permission, region_id FROM removed) d)
    INTO v_removed_permissions, v_removed_regions, v_removed_grants
    FROM removed;

  IF v_removed_permissions IS NOT NULL THEN
    PERFORM public.write_audit(
      'ADMIN_PERMISSIONS_CLEARED_ON_DEACTIVATE', 'admin_permission_grants',
      p_admin_id::text,
      jsonb_build_object(
        'actor', p_actor::text,
        'permissions', to_jsonb(v_removed_permissions),
        'regions', to_jsonb(v_removed_regions), -- 610 M9
        'grants', v_removed_grants, -- 610 M9
        'reason', p_reason));
  END IF;

  PERFORM public.write_audit(
    'ADMIN_DEACTIVATED', 'admin_management', p_admin_id::text,
    jsonb_build_object('actor', p_actor::text, 'reason', p_reason));

  INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    p_admin_id,
    'Admin access removed',
    COALESCE(p_reason, 'Your admin access has been removed.'),
    'admin_management',
    jsonb_build_object('admin_id', p_admin_id::text),
    '/admin/branches',
    'admin-deactivate-' || p_admin_id::text || '-' || to_char(v_deactivated_at, 'YYYYMMDDHH24MISSUS') -- 610 L6
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
END;
$function$


-- ===== _admin_exec_reactivate(p_actor uuid, p_admin_id uuid, p_reason text) | prosrc md5 f90dcf28eef10450418fb6871706cc79 =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public._admin_exec_reactivate(p_actor uuid, p_admin_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_row public.admin_management%ROWTYPE;
  v_role text;
  v_region_id uuid;
BEGIN
  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_SUSPEND', NULL);
  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot reactivate yourself';
  END IF;
  SELECT * INTO v_row FROM public.admin_management WHERE admin_id = p_admin_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Not an admin';
  END IF;
  -- authorization: owner, the direct supervisor, or a supervisor of the supervisor
  IF NOT (public._is_owner_uid(p_actor)
          OR v_row.supervisor_id = p_actor
          OR public.is_supervisor_of(p_actor, v_row.supervisor_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin';
  END IF;
  SELECT role INTO v_role FROM public.users WHERE id = p_admin_id;
  IF v_role = 'owner' THEN
    RAISE EXCEPTION 'Cannot reactivate the owner';
  END IF;
  -- region containment
  FOR v_region_id IN
    SELECT region_id FROM public.admin_region_assignments WHERE admin_id = p_admin_id
  LOOP
    IF NOT public._is_owner_uid(p_actor)
       AND NOT public._region_in_scope(p_actor, v_region_id) THEN
      RAISE EXCEPTION 'Region outside your scope';
    END IF;
  END LOOP;
  -- idempotent
  IF v_row.is_active THEN
    RETURN;
  END IF;

  UPDATE public.admin_management
    SET is_active = true, updated_at = now(),
        role_before_deactivation = NULL -- 603 M2: consumed on restore
    WHERE admin_id = p_admin_id;

  -- 603 M2: restore the role stored at deactivation instead of assuming
  -- 'admin' (legacy rows have NULL and fall back to 'admin').
  UPDATE public.users
     SET role = COALESCE(v_row.role_before_deactivation, 'admin')
   WHERE id = p_admin_id
     AND role <> COALESCE(v_row.role_before_deactivation, 'admin');

  PERFORM public.write_audit(
    'ADMIN_REACTIVATED', 'admin_management', p_admin_id::text,
    jsonb_build_object('actor', p_actor::text, 'reason', p_reason,
                       'restored_role', COALESCE(v_row.role_before_deactivation, 'admin')));
END;
$function$


-- ===== _admin_exec_region(p_actor uuid, p_admin_id uuid, p_region_id uuid, p_scope text) | prosrc md5 ab4e2e4eea3f76719ac76997d4995cc4 =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public._admin_exec_region(p_actor uuid, p_admin_id uuid, p_region_id uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 658: the approver must hold the code, covering the target region. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_REGION_ASSIGN', p_region_id);
  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot change your own scope';
  END IF;
  IF NOT (public._is_owner_uid(p_actor) OR public.is_supervisor_of(p_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin';
  END IF;
  IF p_scope NOT IN ('self','descendants') THEN
    RAISE EXCEPTION 'Invalid scope';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_region_id) THEN
    RAISE EXCEPTION 'Region not found';
  END IF;
  -- (b) region containment: the assigning actor must hold the region in scope
  IF NOT public._is_owner_uid(p_actor)
     AND NOT public._region_in_scope(p_actor, p_region_id) THEN
    RAISE EXCEPTION 'Region outside your scope';
  END IF;

  INSERT INTO public.admin_region_assignments (admin_id, region_id, scope, created_by)
  VALUES (p_admin_id, p_region_id, p_scope, p_actor)
  ON CONFLICT (admin_id, region_id)
  DO UPDATE SET scope = EXCLUDED.scope, created_by = EXCLUDED.created_by;

  PERFORM public.write_audit(
    'ADMIN_REGION_CHANGED', 'admin_region_assignments', p_admin_id::text,
    jsonb_build_object('actor', p_actor::text, 'region_id', p_region_id,
                       'scope', p_scope));
END;
$function$


-- ===== _admin_exec_role(p_actor uuid, p_admin_id uuid, p_new_role text, p_reason text) | prosrc md5 bf64894b0bb21c83a834e409b115d65e =====
-- repo files defining this name: 000_baseline.sql, 553_demote_clears_permission_grants.sql
CREATE OR REPLACE FUNCTION public._admin_exec_role(p_actor uuid, p_admin_id uuid, p_new_role text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_in_tree boolean;
  v_target_role text;
  -- 553: codes removed by the role-change cleanup, for the audit payload.
  v_removed_permissions text[];
  v_removed_regions uuid[]; -- 610 M9
  v_removed_grants jsonb; -- 610 M9
BEGIN
  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_ROLE_ASSIGN', NULL);
  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot change your own role';
  END IF;
  IF NOT (public._is_owner_uid(p_actor) OR public.is_supervisor_of(p_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin';
  END IF;
  IF p_new_role NOT IN ('customer','merchant','driver','admin','owner','provider','delivery') THEN
    RAISE EXCEPTION 'Invalid role';
  END IF;
  IF p_new_role = 'owner' AND NOT public._is_owner_uid(p_actor) THEN
    RAISE EXCEPTION 'Only the owner can grant the owner role';
  END IF;

  SELECT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = p_admin_id)
    INTO v_in_tree;
  IF p_new_role = 'admin' AND NOT v_in_tree THEN
    RAISE EXCEPTION 'Use create_admin_account to create admins';
  END IF;
  -- role='admin' must stay aligned with an ACTIVE tree row (a deactivated admin
  -- cannot be silently re-armed without a proper reactivation flow)
  IF p_new_role = 'admin'
     AND NOT EXISTS (
       SELECT 1 FROM public.admin_management
       WHERE admin_id = p_admin_id AND is_active
     ) THEN
    RAISE EXCEPTION 'Admin is deactivated';
  END IF;
  SELECT role INTO v_target_role FROM public.users WHERE id = p_admin_id FOR UPDATE /* 573 */;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User not found';
  END IF;
  IF v_target_role = 'owner' THEN
    RAISE EXCEPTION 'Cannot change the owner role';
  END IF;

  -- 610 M3: the 477 trigger would refuse the cleanup below with a bare
  -- 42501; say up front that only the owner may move this admin.
  IF NOT public._is_owner_uid(p_actor) AND EXISTS (
    SELECT 1 FROM public.admin_permission_grants
     WHERE admin_id = p_admin_id AND permission = 'VERIFICATION_GRANT'
  ) THEN
    RAISE EXCEPTION 'forbidden: owner only - demoting an admin who holds VERIFICATION_GRANT requires the owner'
      USING ERRCODE = '42501';
  END IF;

  UPDATE public.users SET role = p_new_role WHERE id = p_admin_id;

  -- 572: drop extra roles that are stale under the new primary role.
  DECLARE
    v_removed_extra text[];
  BEGIN
    WITH removed AS (
      DELETE FROM public.user_roles
       WHERE user_id = p_admin_id
         AND (p_new_role IN ('admin', 'owner') OR role = p_new_role)
       RETURNING role
    )
    SELECT array_agg(DISTINCT role ORDER BY role) INTO v_removed_extra FROM removed;
    DELETE FROM public.user_active_role a
     WHERE a.user_id = p_admin_id
       AND a.role IS DISTINCT FROM p_new_role
       AND NOT EXISTS (SELECT 1 FROM public.user_roles r
                        WHERE r.user_id = p_admin_id AND r.role = a.role);
    IF v_removed_extra IS NOT NULL THEN
      PERFORM public.write_audit(
        'USER_ROLES_CLEARED_ON_ROLE_CHANGE', 'user_roles', p_admin_id::text,
        jsonb_build_object('actor', p_actor::text, 'new_role', p_new_role,
                           'roles', to_jsonb(v_removed_extra), 'reason', p_reason));
    END IF;
  END; -- 572

  -- role and tree stay in sync: promoting to owner or demoting to a non-admin
  -- role removes the tree row (owner is implicit root; demoted admins lose all
  -- admin authority).
  IF p_new_role <> 'admin' THEN
    DELETE FROM public.admin_management WHERE admin_id = p_admin_id;

    -- 553: leaving the admin role must not keep permission grants. They are
    -- inert while the account is not an admin, but grant_admin_permission
    -- inserts ON CONFLICT DO NOTHING, so leftover rows would silently
    -- resurrect on re-promotion without any explicit grant. Clear them here
    -- and audit the removed codes (same DELETE + write_audit pattern as
    -- revoke_admin_permission). Fires on promotion to 'owner' too: an owner
    -- needs no grants, and clearing them keeps a later return to admin
    -- starting from an explicit, empty set.
    WITH removed AS (
      DELETE FROM public.admin_permission_grants
       WHERE admin_id = p_admin_id
       RETURNING permission, region_id
    )
    SELECT array_agg(DISTINCT permission ORDER BY permission),
           array_agg(DISTINCT region_id ORDER BY region_id),
           (SELECT jsonb_agg(jsonb_build_object('permission', d.permission, 'region_id', d.region_id)
                             ORDER BY d.permission, d.region_id NULLS LAST)
              FROM (SELECT DISTINCT permission, region_id FROM removed) d)
      INTO v_removed_permissions, v_removed_regions, v_removed_grants
      FROM removed;

    IF v_removed_permissions IS NOT NULL THEN
      PERFORM public.write_audit(
        'ADMIN_PERMISSIONS_CLEARED_ON_ROLE_CHANGE', 'admin_permission_grants',
        p_admin_id::text,
        jsonb_build_object(
          'actor', p_actor::text,
          'new_role', p_new_role,
          'permissions', to_jsonb(v_removed_permissions),
          'regions', to_jsonb(v_removed_regions), -- 610 M9
          'grants', v_removed_grants, -- 610 M9
          'reason', p_reason));
    END IF;
  END IF;

  PERFORM public.write_audit(
    'ADMIN_ROLE_CHANGED', 'admin_management', p_admin_id::text,
    jsonb_build_object('actor', p_actor::text, 'new_role', p_new_role,
                       'reason', p_reason));
END;
$function$


-- ===== _admin_exec_supervisor(p_actor uuid, p_admin_id uuid, p_new_supervisor_id uuid, p_reason text) | prosrc md5 87761c967ee45ee3b87dfcb26b073aec =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public._admin_exec_supervisor(p_actor uuid, p_admin_id uuid, p_new_supervisor_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_region_id uuid;
BEGIN
  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_SUPERVISOR_ASSIGN', NULL);
  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot change your own supervisor';
  END IF;
  IF NOT (public._is_owner_uid(p_actor) OR public.is_supervisor_of(p_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = p_admin_id AND is_active) THEN
    RAISE EXCEPTION 'Not an active admin';
  END IF;
  IF p_new_supervisor_id = p_admin_id THEN
    RAISE EXCEPTION 'Cannot be your own supervisor';
  END IF;
  IF NOT (public._is_owner_uid(p_new_supervisor_id) OR public._is_active_admin_uid(p_new_supervisor_id)) THEN
    RAISE EXCEPTION 'Invalid supervisor';
  END IF;
  -- new supervisor must be inside the actor's branch (unless actor is owner)
  IF NOT public._is_owner_uid(p_actor)
     AND p_new_supervisor_id <> p_actor
     AND NOT public.is_supervisor_of(p_actor, p_new_supervisor_id) THEN
    RAISE EXCEPTION 'New supervisor outside your branch';
  END IF;
  -- (a) no cycles: the new supervisor may not already be a subordinate of the
  -- moved admin (would make the subtree loop back onto itself)
  IF public.is_supervisor_of(p_admin_id, p_new_supervisor_id) THEN
    RAISE EXCEPTION 'Cannot create a supervision cycle';
  END IF;
  -- (b) the new supervisor's reachable scope must cover the admin's regions
  FOR v_region_id IN
    SELECT region_id FROM public.admin_region_assignments WHERE admin_id = p_admin_id
  LOOP
    IF NOT public._is_owner_uid(p_new_supervisor_id)
       AND NOT public._region_in_scope(p_new_supervisor_id, v_region_id) THEN
      RAISE EXCEPTION 'New supervisor scope does not cover target regions';
    END IF;
  END LOOP;

  UPDATE public.admin_management
    SET supervisor_id = p_new_supervisor_id, updated_at = now()
    WHERE admin_id = p_admin_id;

  PERFORM public.write_audit(
    'ADMIN_SUPERVISOR_CHANGED', 'admin_management', p_admin_id::text,
    jsonb_build_object('actor', p_actor::text, 'new_supervisor_id',
                       p_new_supervisor_id::text, 'reason', p_reason));
END;
$function$


-- ===== _approval_apply(p_request approval_requests, p_reason text) | prosrc md5 f1a62b4da2feb1d006e3f059dc212572 =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public._approval_apply(p_request approval_requests, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_payload jsonb;
  v_campaign public.campaigns%ROWTYPE;
BEGIN
  v_payload := COALESCE(p_request.payload, '{}'::jsonb);

  CASE p_request.request_type
    WHEN 'campaign_approve' THEN
      SELECT * INTO v_campaign FROM public.campaigns c WHERE c.id = p_request.entity_id;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Campaign not found';
      END IF;
      IF v_campaign.status <> 'pending_review' THEN
        RAISE EXCEPTION 'Campaign is not pending review';
      END IF;
      IF NOT public.campaign_targets_authorized(v_campaign.id) THEN
        RAISE EXCEPTION 'Not authorized for this campaign region scope';
      END IF;
      UPDATE public.campaigns SET status = 'approved' WHERE id = v_campaign.id;
      INSERT INTO public.campaign_reviews
        (campaign_id, reviewer_id, action, previous_state, new_state, reason)
      VALUES (v_campaign.id, auth.uid(), 'approve', 'pending_review', 'approved', p_reason);

    WHEN 'admin_create' THEN
      PERFORM public._admin_exec_create(
        auth.uid(),
        (v_payload->>'user_id')::uuid,
        NULLIF(v_payload->>'supervisor_id', '')::uuid,
        NULLIF(v_payload->>'region_id', '')::uuid,
        COALESCE(v_payload->>'scope', 'descendants'));

    WHEN 'admin_role_change' THEN
      PERFORM public._admin_exec_role(
        auth.uid(),
        (v_payload->>'admin_id')::uuid,
        v_payload->>'new_role',
        COALESCE(p_reason, v_payload->>'reason'));

    WHEN 'admin_region_change' THEN
      PERFORM public._admin_exec_region(
        auth.uid(),
        (v_payload->>'admin_id')::uuid,
        (v_payload->>'region_id')::uuid,
        COALESCE(v_payload->>'scope', 'descendants'));

    WHEN 'admin_supervisor_change' THEN
      PERFORM public._admin_exec_supervisor(
        auth.uid(),
        (v_payload->>'admin_id')::uuid,
        (v_payload->>'new_supervisor_id')::uuid,
        COALESCE(p_reason, v_payload->>'reason'));

    WHEN 'admin_deactivate' THEN
      PERFORM public._admin_exec_deactivate(
        auth.uid(),
        (v_payload->>'admin_id')::uuid,
        COALESCE(p_reason, v_payload->>'reason'));

    WHEN 'member_ban' THEN
      PERFORM public._member_exec_sanction(
        auth.uid(),
        (v_payload->>'member_id')::uuid,
        v_payload->>'sanction_type',
        COALESCE(p_reason, v_payload->>'reason'),
        COALESCE((v_payload->>'duration_days')::int, 0),
        COALESCE((v_payload->>'amount')::numeric, 0),
        v_payload->>'evidence_url',
        true);

    WHEN 'member_delete' THEN
      PERFORM public._member_exec_delete(
        auth.uid(),
        (v_payload->>'member_id')::uuid,
        COALESCE(p_reason, v_payload->>'reason'));

    WHEN 'reward_config_change' THEN
      PERFORM public._reward_config_exec(
        auth.uid(),
        NULLIF(v_payload->>'region_id', '')::uuid,
        v_payload->>'reward_type',
        v_payload->'config',
        COALESCE(p_reason, v_payload->>'reason'));

    WHEN 'offer_approve' THEN /* 676 */
      PERFORM public._offer_exec_approve(
        auth.uid(),
        (v_payload->>'offer_id')::uuid,
        COALESCE(p_reason, v_payload->>'reason'));

    WHEN 'offer_publish' THEN /* 676 */
      PERFORM public._offer_exec_publish(
        auth.uid(),
        (v_payload->>'offer_id')::uuid,
        COALESCE(p_reason, v_payload->>'reason'));

    ELSE
      RAISE EXCEPTION 'Unsupported request type';
  END CASE;
END;
$function$


-- ===== _approved_app_channels(p_uid uuid) | prosrc md5 4e594e4ed69333a4b214b1f8f9161a7a =====
-- repo files defining this name: 389_approved_app_invitations.sql
CREATE OR REPLACE FUNCTION public._approved_app_channels(p_uid uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select public._approved_app_channels_at(p_uid,null,null);
$function$


-- ===== _approved_app_channels_at(p_uid uuid, p_table text, p_old jsonb) | prosrc md5 b2c1d74e85a5e3dd764884fe3992d2f0 =====
-- repo files defining this name: 389_approved_app_invitations.sql
CREATE OR REPLACE FUNCTION public._approved_app_channels_at(p_uid uuid, p_table text, p_old jsonb)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with
  users as (
    select t.* from public.users t where t.id=p_uid and not (p_table is not distinct from 'users' and to_jsonb(t)->>'id' = p_old->>'id')
    union all select (jsonb_populate_record(null::public.users,p_old)).* where p_table='users' and p_old is not null
  ),
  drivers as (
    select t.* from public.drivers t where t.user_id=p_uid and not (p_table is not distinct from 'drivers' and to_jsonb(t)->>'id' = p_old->>'id')
    union all select (jsonb_populate_record(null::public.drivers,p_old)).* where p_table='drivers' and p_old is not null
  ),
  merchants as (
    select t.* from public.merchants t where t.owner_user_id=p_uid and not (p_table is not distinct from 'merchants' and to_jsonb(t)->>'id' = p_old->>'id')
    union all select (jsonb_populate_record(null::public.merchants,p_old)).* where p_table='merchants' and p_old is not null
  ),
  provider_business_profiles as (
    select t.* from public.provider_business_profiles t where t.user_id=p_uid and not (p_table is not distinct from 'provider_business_profiles' and to_jsonb(t)->>'id' = p_old->>'id')
    union all select (jsonb_populate_record(null::public.provider_business_profiles,p_old)).* where p_table='provider_business_profiles' and p_old is not null
  ),
  service_providers as (
    select t.* from public.service_providers t where t.user_id=p_uid and not (p_table is not distinct from 'service_providers' and to_jsonb(t)->>'id' = p_old->>'id')
    union all select (jsonb_populate_record(null::public.service_providers,p_old)).* where p_table='service_providers' and p_old is not null
  ),
  admin_management as (
    select t.* from public.admin_management t where t.admin_id=p_uid and not (p_table is not distinct from 'admin_management' and to_jsonb(t)->>'admin_id' = p_old->>'admin_id')
    union all select (jsonb_populate_record(null::public.admin_management,p_old)).* where p_table='admin_management' and p_old is not null
  )
  select coalesce(array_agg(channel order by channel), '{}'::text[]) from (
    select 'driver'::text as channel from users u
    where u.id=p_uid and u.account_status='active' and u.status='active'
      and u.anonymized_at is null and u.verification_status='approved'
      and (u.role in ('driver','delivery') or u.user_type in ('driver','delivery'))
      and exists(select 1 from drivers d where d.user_id=u.id
        and d.is_active and d.is_verified and d.verification_status='verified')
    union
    select 'provider' from users u
    where u.id=p_uid and u.account_status='active' and u.status='active'
      and u.anonymized_at is null and u.verification_status='approved'
      and (u.role in ('provider','merchant') or u.user_type in ('provider','merchant'))
      and (exists(select 1 from provider_business_profiles p
                   where p.user_id=u.id and p.status='approved'
                     and (exists(select 1 from merchants m where m.id=p.merchant_id and m.owner_user_id=u.id and m.status='active')
                       or exists(select 1 from service_providers s where s.id=p.service_provider_id and s.user_id=u.id and s.is_verified)))
        or (not exists(select 1 from provider_business_profiles p where p.user_id=u.id)
            and (exists(select 1 from merchants m where m.owner_user_id=u.id and m.status='active')
              or exists(select 1 from service_providers s where s.user_id=u.id and s.is_verified))))
    union
    select 'admin' from users u
    where u.id=p_uid and u.account_status='active' and u.status='active'
      and u.anonymized_at is null and u.verification_status='approved'
      and (u.role='owner' or (u.role='admin' and exists(
        select 1 from admin_management a where a.admin_id=u.id and a.is_active)))
  ) eligible;
$function$


-- ===== _cashier_has_pro(p_merchant_id uuid) | prosrc md5 3055fd838023b874ae85081bf8f4f68d =====
-- repo files defining this name: 378_cashier_pro_enforcement.sql, 419_cashier_license_gate.sql, 612_cashier_platform_owner_exemption.sql
CREATE OR REPLACE FUNCTION public._cashier_has_pro(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- LOW (reviewer follow-up): keep authenticated EXECUTE (RLS dependency)
  -- but answer only for the merchant's owner/scoped admin; other signed-in
  -- callers get false instead of a license-eligibility oracle. service_role
  -- and definer RPC callers carry no uid and pass through.
  SELECT (auth.uid() IS NULL OR public._merchant_owner_or_scoped_admin(p_merchant_id))
     AND (
    -- 612: a shop whose owner is a platform-owner user gets pro without a
    -- license row (owner request via WhatsApp 2026-12-02, to be reconfirmed
    -- by owner). Owner-role users only.
    EXISTS (
      SELECT 1 FROM public.merchants m
      WHERE m.id = p_merchant_id AND public._is_owner_uid(m.owner_user_id)
    )
    OR EXISTS (
    SELECT 1 FROM public.cashier_licenses l
    WHERE l.merchant_id = p_merchant_id
      AND l.pro
      AND ((
      l.status IN ('issued','active')
      AND (l.expires_at IS NULL
           OR l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now())
    ) OR (
      -- flipped to expired by a validate call but still inside grace: the
      -- client's grace_until contract keeps it working until grace ends
      l.status = 'expired'
      AND l.expires_at IS NOT NULL
      AND l.expires_at <= now()
      AND l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()
    )  )
  ));
$function$


-- ===== _direct_commission_post(p_order_id uuid) | prosrc md5 465896f11578b878dc5a740322bf6cb3 =====
-- repo files defining this name: 533_merchant_commission_wallet.sql, 604_platform_top_vulns.sql, 616_commission_silent_rates.sql
CREATE OR REPLACE FUNCTION public._direct_commission_post(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE; d public.order_direct_payments%ROWTYPE;
  v_m numeric; v_d numeric; v_base numeric;
  v_m_rate numeric; v_d_rate numeric;
  v_merchant_owner uuid; v_driver_uid uuid;
BEGIN
  -- 616_COMMISSIONS_N1_N4 (body from 604_PLATFORM_TOP_VULNS)
  -- Lock order everywhere: orders row first, then the account row (inside _mwallet_post).
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.status <> 'delivered' OR o.merchant_id IS NULL THEN RETURN; END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id;
  -- 604: debit only on the settled state. 'confirmed' is the only state in
  -- which the merchant was actually paid; awaiting_quote, awaiting_payment,
  -- paid_marked and disputed have not settled, so they post nothing.
  IF NOT FOUND OR d.state IS DISTINCT FROM 'confirmed' THEN RETURN; END IF;

  -- 604: rate from the commission single source (590), not the global
  -- merchant_wallet_settings percentages. A missing rate fails loud (595
  -- pattern) instead of silently recording 0%.
  SELECT owner_user_id INTO v_merchant_owner FROM public.merchants WHERE id = o.merchant_id;
  -- 749: the merchant rate is the RESOLVED three-level rate (§4f), never
  -- the 590 single source (get_commission_rate seeds the platform row only).
  v_m_rate := public._resolve_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));
  IF v_m_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING merchant/direct_payment/% USING ERRCODE = ''P0001''', v_merchant_owner;
  END IF;
  v_m := round(COALESCE(o.subtotal, 0) * v_m_rate / 100, 2);
  PERFORM public._mwallet_post(o.merchant_id, 'commission', -v_m, p_order_id, 'order delivered', NULL);
  -- 616 N4: rows are written as 'settled' (fulfilled_at = now()), never
  -- 'computed': the commission was debited from the merchant wallet just
  -- above, and the merchant already paid the driver directly, so
  -- finalize_driver_earnings (which pays out every 'computed', unlinked row
  -- by member_id) must not see these rows or the driver is paid twice.
  -- 616 N4: direct orders must also appear in platform_commissions /
  -- my_order_commission, like settlement-written orders. _record_order_settlement
  -- returns early for direct orders, so this is the only place the row lands.
  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, fulfilled_at)
  VALUES (v_merchant_owner, 'order', p_order_id, COALESCE(o.subtotal, 0), v_m_rate,
          v_m, COALESCE(o.subtotal, 0) - v_m, 'EGP', 'settled', now())
  ON CONFLICT (reference_type, reference_id) DO NOTHING;
  -- 749: the 5% delivery-quote leg is REMOVED (Q-5 DECIDED 00:15 EET).
  -- The merchant pays the resolved merchant rate (default 3% at the
  -- platform level) on the subtotal ONLY. The 616 N4 driver 'order_driver'
  -- accounting row goes with the leg (it mirrored the removed debit).
END;
$function$


-- ===== _dispatch_delivery_internal(p_ride_id uuid, p_radius_km numeric, p_limit integer) | prosrc md5 a61a06239ded47869072afe96853008b =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public._dispatch_delivery_internal(p_ride_id uuid, p_radius_km numeric DEFAULT 10, p_limit integer DEFAULT 5)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ride RECORD;
  v_driver RECORD;
  v_offered_count INTEGER := 0;
  v_found_any BOOLEAN := false;
  v_is_cash BOOLEAN := false;
  v_ceiling numeric;
  v_goods_value numeric;
BEGIN
  SELECT * INTO v_ride FROM public.rides WHERE id = p_ride_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'ride_not_found');
  END IF;
  IF v_ride.status != 'searching' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_searching');
  END IF;

  v_is_cash := lower(COALESCE(v_ride.payment_method, '')) = 'cash'
    OR EXISTS (
      SELECT 1 FROM public.orders o
       WHERE o.id = v_ride.order_id AND lower(COALESCE(o.payment_method,'')) = 'cash'
    );
  IF v_is_cash THEN
    SELECT settlement_driver_cash_ceiling INTO v_ceiling
      FROM public._settlement_settings();
    v_ceiling := COALESCE(v_ceiling, 1000);
  END IF;
  -- 749: goods value for the capacity check (§4m/§4q): the batch's TOTAL goods
  -- value when the linked order belongs to a batch, else the linked order's
  -- subtotal (delivery fee excluded). NULL for pure rides (no goods).
  -- (LESSON-028: the gate must sum the batch, not the single linked order.)
  IF v_is_cash THEN
    SELECT CASE WHEN v_ride.order_id IS NULL THEN NULL ELSE COALESCE(SUM(o.subtotal), 0) END
      INTO v_goods_value FROM public.orders o
     WHERE o.id = v_ride.order_id
        OR o.batch_id = (SELECT batch_id FROM public.orders WHERE id = v_ride.order_id AND batch_id IS NOT NULL);
  END IF;

  UPDATE public.ride_requests SET status='expired',responded_at=now()
    WHERE ride_id=p_ride_id AND status='offered' AND expires_at <= now();

  FOR v_driver IN
    SELECT d.id, d.user_id,
      haversine_km(v_ride.pickup_latitude, v_ride.pickup_longitude,
                   d.current_latitude, d.current_longitude) AS dist_km
    FROM drivers d
    WHERE d.status = 'online'
      AND d.location_updated_at > now() - interval '2 minutes'
      AND d.is_verified = true
      AND d.is_active = true
      -- Only active engagements exclude: an offer that EXPIRED unanswered may
      -- be re-offered (automatic retry); a rejected, accepted or cancelled
      -- one may not.
      AND NOT EXISTS (SELECT 1 FROM public.ride_requests previous WHERE previous.ride_id=p_ride_id AND previous.driver_id=d.id AND previous.status IN ('offered','accepted','rejected','cancelled'))
      -- 706: a captain may carry more than one order from the SAME merchant:
      -- an active ride only excludes the driver when it belongs to another
      -- merchant (or to no merchant at all, e.g. a courier ride).
      AND NOT EXISTS (SELECT 1 FROM public.rides busy WHERE busy.driver_id=d.id AND busy.status IN ('matched','arrived','inTrip') AND (v_ride.merchant_id IS NULL OR busy.merchant_id IS DISTINCT FROM v_ride.merchant_id))
      -- 706: same-merchant rides are capped at three active at once.
      AND (v_ride.merchant_id IS NULL OR (SELECT count(*) FROM public.rides same WHERE same.driver_id=d.id AND same.status IN ('matched','arrived','inTrip') AND same.merchant_id = v_ride.merchant_id) < 3)
      AND d.active_vehicle_id IS NOT NULL
      AND d.active_vehicle_id IN (
        SELECT v.id FROM vehicles v
        WHERE v.driver_id = d.id
          AND v.is_active = true
          AND (v.category = v_ride.ride_type OR v_ride.service_type != 'ride')
      )
      AND (d.accepts_deliveries = true OR v_ride.service_type = 'ride')
      AND d.current_latitude IS NOT NULL
      AND d.current_longitude IS NOT NULL
      AND haversine_km(v_ride.pickup_latitude, v_ride.pickup_longitude,
                       d.current_latitude, d.current_longitude) <= p_radius_km
      -- Settlement gate (cash only): no overdue open obligation and the
      -- weighted open total (open=1x, disputed=0.5x) stays within the ceiling.
      -- 749: the gate is KEPT and re-aimed (§4d): due_at is now the fixed
      -- 2h merchant deadline (§4a), and a third condition is added — the
      -- insurance capacity check (§4m): available insurance >= the order's
      -- goods value. Under-insured captains are skipped, not blocked. When
      -- the owner toggle is OFF, the capacity check is skipped (the dispatch
      -- falls back to the old gate). A withdrawal-suspended captain (§4p)
      -- is not offered cash orders. A locked captain (§4e) is not offered
      -- cash orders either — the lock is checked here directly, not via the
      -- sweep (LESSON-019).
      AND (
        NOT v_is_cash
        OR (
          NOT EXISTS (
            SELECT 1 FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status = 'open' AND ob.due_at < now()
          )
          AND COALESCE((
            SELECT sum(CASE WHEN ob.status = 'open' THEN ob.amount ELSE ob.amount / 2 END)
              FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status IN ('open','disputed')
          ), 0) <= v_ceiling
          AND NOT public._driver_insurance_withdrawal_suspended(d.id)
          AND (public._driver_lock_state(d.id)->>'state') IS DISTINCT FROM 'locked'
          AND (
            NOT public._insurance_enabled()
            OR v_goods_value IS NULL
            OR (SELECT o_available FROM public._driver_insurance_available(d.id)) >= v_goods_value
          )
        )
      )
    ORDER BY dist_km ASC
    LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 5), 30))
  LOOP
    -- The (ride_id, driver_id) uniqueness means a re-offer revives the
    -- expired row with a fresh window instead of inserting a twin.
    INSERT INTO ride_requests (ride_id, driver_id, status, distance_km, offered_at, expires_at)
    VALUES (
      p_ride_id, v_driver.id, 'offered', v_driver.dist_km,
      NOW(), NOW() + interval '20 seconds'
    )
    ON CONFLICT (ride_id, driver_id) DO UPDATE
      SET status = 'offered', distance_km = EXCLUDED.distance_km,
          offered_at = NOW(), expires_at = NOW() + interval '20 seconds',
          responded_at = NULL;
    v_offered_count := v_offered_count + 1;
    v_found_any := true;
  END LOOP;

  IF NOT v_found_any AND EXISTS (
    SELECT 1 FROM public.ride_requests WHERE ride_id=p_ride_id
      AND status='offered' AND expires_at > now()
  ) THEN
    RETURN jsonb_build_object('success', true, 'offered_to', 0, 'reason', 'offers_pending');
  END IF;
  IF NOT v_found_any THEN
    RETURN jsonb_build_object('success', false, 'reason', 'no_drivers_available');
  END IF;

  RETURN jsonb_build_object('success', true, 'offered_to', v_offered_count);
END;
$function$


-- ===== _legacy_admin_promote_and_configure_member(p_member_id uuid, p_role text, p_region_id uuid, p_permissions text[]) | prosrc md5 3c10f9f641073c0c625694def97b60cc =====
-- repo files defining this name: 554_user_roles_and_delegation.sql
CREATE OR REPLACE FUNCTION public._legacy_admin_promote_and_configure_member(p_member_id uuid, p_role text, p_region_id uuid DEFAULT NULL::uuid, p_permissions text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_perm text;
BEGIN
  IF NOT public._is_country_admin_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  PERFORM public.assign_admin_role(p_member_id::text, p_role, 'Configured from Member Operations Center');

  IF p_region_id IS NOT NULL AND p_role NOT IN ('customer', 'driver', 'merchant', 'provider', 'delivery') THEN
    PERFORM public.admin_assign_region_by_id(p_member_id::text, p_region_id, 'descendants');
  END IF;

  IF p_permissions IS NOT NULL AND p_role NOT IN ('customer', 'driver', 'merchant', 'provider', 'delivery') THEN
    -- 603 H6: scope the replace to the region being configured. The old
    -- unscoped DELETE wiped grants in every other region too.
    DELETE FROM public.admin_permission_grants
     WHERE admin_id = p_member_id
       AND region_id IS NOT DISTINCT FROM p_region_id
       AND NOT (permission = ANY(p_permissions));

    FOREACH v_perm IN ARRAY p_permissions LOOP
      IF public._valid_permission(v_perm) THEN
        -- 554: the (admin_id, permission) PK is gone, so there is no conflict
        -- target to name; skip when the admin already has any row for it.
        -- 603 H6: insert the grant in the region being configured, not
        -- unscoped. (ON CONFLICT DO NOTHING now arbitrates on the 603
        -- asserted unique index, uni_admin_perm.)
        INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by, region_id)
        SELECT p_member_id, v_perm, auth.uid(), p_region_id
         WHERE NOT EXISTS (SELECT 1 FROM public.admin_permission_grants g
                            WHERE g.admin_id = p_member_id AND g.permission = v_perm
                              AND g.region_id IS NOT DISTINCT FROM p_region_id)
        ON CONFLICT DO NOTHING;
      END IF;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'member_id', p_member_id,
    'role', p_role,
    'region_id', p_region_id
  );
END;
$function$


-- ===== _legacy_phone_signup_guard(event jsonb) | prosrc md5 db8eb4893d6e733da7a29bf6dfda3013 =====
-- repo files defining this name: NONE
CREATE OR REPLACE FUNCTION public._legacy_phone_signup_guard(event jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_provider text := nullif(event #>> '{user,app_metadata,provider}', '');
  v_meta_phone text := nullif(event #>> '{user,user_metadata,phone}', '');
  v_user_phone text := nullif(event #>> '{user,phone}', '');
  v_email text := lower(coalesce(event #>> '{user,email}', ''));
  v_challenge_text text := nullif(event #>> '{user,user_metadata,phone_verification_challenge}', '');
  v_challenge uuid;
  v_phone text;
  v_norm text;
  v_row_id uuid;
begin
  -- OAuth signups: explicit allow-list only (the providers enabled in
  -- auth config). Anything else - including anonymous - is refused.
  if v_provider is not null and v_provider <> 'email' then
    if v_provider in ('google') then
      return '{}'::jsonb;
    end if;
    return jsonb_build_object(
      'error', jsonb_build_object(
        'message', 'SIGNUP_PROVIDER_NOT_ALLOWED: this sign-in method is not available.',
        'http_code', 400
      )
    );
  end if;

  -- Conflicting phone fields: refuse rather than guess.
  if v_meta_phone is not null
     and v_user_phone is not null
     and public._normalize_egypt_phone(v_meta_phone) <> public._normalize_egypt_phone(v_user_phone) then
    return jsonb_build_object(
      'error', jsonb_build_object(
        'message', 'PHONE_MISMATCH: conflicting phone numbers in the signup request.',
        'http_code', 400
      )
    );
  end if;

  v_phone := coalesce(v_meta_phone, v_user_phone);

  -- Email path with no phone: would bypass the phone-or-Google rule.
  if v_phone is null then
    return jsonb_build_object(
      'error', jsonb_build_object(
        'message', 'EMAIL_SIGNUP_NOT_ALLOWED: sign up with Google or with a WhatsApp-verified phone number.',
        'http_code', 400
      )
    );
  end if;

  v_norm := public._normalize_egypt_phone(v_phone);

  -- Server-side shape enforcement: Egyptian mobile only, canonical form.
  if v_norm !~ '^\+201[0-9]{9}$' then
    return jsonb_build_object(
      'error', jsonb_build_object(
        'message', 'PHONE_INVALID: enter a valid Egyptian mobile number.',
        'http_code', 400
      )
    );
  end if;

  -- The auth email must be exactly the canonical technical email for the
  -- phone being proven, so the email can never point at a different
  -- identity than the verified phone.
  if v_email <> 'phone_' || substring(v_norm from 2) || '@delwaqty.app' then
    return jsonb_build_object(
      'error', jsonb_build_object(
        'message', 'PHONE_EMAIL_MISMATCH: the account identifier does not match the verified phone.',
        'http_code', 400
      )
    );
  end if;

  -- One account per normalized phone.
  if exists (
    select 1 from public.users
     where public._normalize_egypt_phone(phone) = v_norm
  ) then
    return jsonb_build_object(
      'error', jsonb_build_object(
        'message', 'PHONE_ALREADY_REGISTERED: this phone number already has an account. Log in instead.',
        'http_code', 400
      )
    );
  end if;

  if v_challenge_text is not null then
    begin
      v_challenge := v_challenge_text::uuid;
    exception when others then
      v_challenge := null;
    end;
  end if;

  if v_challenge is not null then
    -- Atomic one-time consume: only an unconsumed, fresh, webhook-verified
    -- register row for THIS phone and THIS challenge authorizes the
    -- signup, and it can never authorize a second one.
    update public.whatsapp_otp_verifications
       set consumed_at = now()
     where challenge = v_challenge
       and phone = v_norm
       and purpose = 'register'
       and verified = true
       and verified_via = 'webhook'
       and consumed_at is null
       and created_at > now() - interval '1 hour'
    returning id into v_row_id;

    if v_row_id is not null then
      return '{}'::jsonb;
    end if;

    -- Rejection reason as a stable token the client switches on
    -- (AuthException.message). Only a row for THIS phone + purpose can
    -- produce CONSUMED/EXPIRED, so this reveals nothing about others.
    if exists (
      select 1 from public.whatsapp_otp_verifications
       where challenge = v_challenge and phone = v_norm and purpose = 'register'
         and consumed_at is not null
    ) then
      return jsonb_build_object(
        'error', jsonb_build_object(
          'message', 'CHALLENGE_CONSUMED: this verification was already used. Request a new code.',
          'http_code', 400
        )
      );
    end if;

    if exists (
      select 1 from public.whatsapp_otp_verifications
       where challenge = v_challenge and phone = v_norm and purpose = 'register'
         and created_at <= now() - interval '1 hour'
    ) then
      return jsonb_build_object(
        'error', jsonb_build_object(
          'message', 'CHALLENGE_EXPIRED: this verification is older than one hour. Request a new code.',
          'http_code', 400
        )
      );
    end if;
  end if;

  return jsonb_build_object(
    'error', jsonb_build_object(
      'message', 'PHONE_NOT_VERIFIED: verify this phone number via WhatsApp before creating the account.',
      'http_code', 400
    )
  );
end;
$function$


-- ===== _member_exec_delete(p_actor uuid, p_member_id uuid, p_reason text) | prosrc md5 71e48f14d6ebd1c7444e4167ff4fa48b =====
-- repo files defining this name: 000_baseline.sql, 803_exec_grant_and_write_gates.sql
CREATE OR REPLACE FUNCTION public._member_exec_delete(p_actor uuid, p_member_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_status text;
BEGIN
  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'MEMBER_DELETE', NULL);
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;
  SELECT account_status INTO v_status FROM public.users WHERE id = p_member_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  IF public._is_active_admin_uid(p_member_id) THEN
    RAISE EXCEPTION 'Admins are managed through the admin lifecycle';
  END IF;
  IF v_status = 'deactivated' THEN
    RAISE EXCEPTION 'Member account is already deactivated';
  END IF;

  -- 1. Soft-delete and anonymize user record
  UPDATE public.users SET
    account_status = 'deactivated',
    anonymized_at = now(),
    email = 'deleted-' || p_member_id::text || '@anonymized.invalid',
    full_name = NULL,
    phone = NULL,
    username = NULL,
    avatar_url = NULL,
    id_card_url = NULL,
    profile_photo_url = NULL,
    trade_license_url = NULL,
    driving_license_url = NULL
  WHERE id = p_member_id;

  -- 2. Cascade driver deactivation (if driver profile exists)
  IF EXISTS (SELECT 1 FROM public.drivers WHERE user_id = p_member_id) THEN
    UPDATE public.drivers SET
      is_online = false,
      is_active = false,
      status = 'suspended',
      updated_at = now()
    WHERE user_id = p_member_id;
  END IF;

  -- 3. Cascade merchant deactivation (if merchant profile exists)
  IF EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = p_member_id) THEN
    UPDATE public.merchants SET
      is_open = false,
      status = 'suspended',
      updated_at = now()
    WHERE owner_user_id = p_member_id;
  END IF;

  -- 4. Deactivate all notification tokens for this user
  IF to_regclass('public.notification_tokens') IS NOT NULL THEN
    UPDATE public.notification_tokens SET
      is_active = false,
      updated_at = now()
    WHERE user_id = p_member_id;
  END IF;

  -- 5. Record timeline event & audit log
  INSERT INTO public.member_events (user_id, event_type, title, payload)
  VALUES (p_member_id, 'account_deactivated', 'Account deleted',
          jsonb_build_object('reason', p_reason));

  PERFORM public.write_audit(
    'MEMBER_DELETED', 'users', p_member_id::text,
    jsonb_build_object('actor', p_actor::text, 'reason', p_reason));
END;
$function$


-- ===== _member_exec_revoke_sanction(p_actor uuid, p_sanction_id uuid, p_reason text) | prosrc md5 39dc430976de156c191ae5bbd6c8e282 =====
-- repo files defining this name: 000_baseline.sql, 803_exec_grant_and_write_gates.sql
CREATE OR REPLACE FUNCTION public._member_exec_revoke_sanction(p_actor uuid, p_sanction_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_member_id uuid;
BEGIN
  SELECT target_user_id INTO v_member_id FROM public.sanctions WHERE id = p_sanction_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sanction not found';
  END IF;
  -- 661: lifting a sanction needs the code imposing it needs. /* 661 */
  PERFORM public._exec_requires_grant(
    p_actor,
    CASE (SELECT s.sanction_type FROM public.sanctions s WHERE s.id = p_sanction_id)
      WHEN 'warning' THEN 'MEMBER_WARN'
      WHEN 'fine' THEN 'MEMBER_RESTRICT'
      WHEN 'suspension' THEN 'MEMBER_SUSPEND'
      ELSE 'MEMBER_BAN'
    END,
    public._member_region_id(v_member_id));
  IF NOT EXISTS (
    SELECT 1 FROM public.sanctions WHERE id = p_sanction_id AND action_status = 'active'
  ) THEN
    RAISE EXCEPTION 'Sanction is not active';
  END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;

  UPDATE public.sanctions
    SET action_status = 'revoked', is_active = false, updated_at = now()
    WHERE id = p_sanction_id;

  PERFORM public._enforce_member_status(v_member_id);

  INSERT INTO public.member_events (user_id, event_type, title, payload)
  VALUES (v_member_id, 'moderation_action', 'Sanction lifted',
          jsonb_build_object('sanction_id', p_sanction_id::text, 'reason', p_reason));

  PERFORM public.write_audit(
    'SANCTION_REVOKED', 'sanctions', p_sanction_id::text,
    jsonb_build_object('actor', p_actor::text, 'member_id', v_member_id::text,
                       'reason', p_reason));

  INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    v_member_id, 'Moderation', 'Your account status has been restored.', 'moderation',
    jsonb_build_object('sanction_id', p_sanction_id::text),
    '/profile',
    'sanction-revoke-' || p_sanction_id::text || '-' || gen_random_uuid()::text
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
END;
$function$


-- ===== _member_exec_sanction(p_actor uuid, p_member_id uuid, p_sanction_type text, p_reason text, p_duration_days integer, p_amount numeric, p_evidence_url text, p_via_approval boolean) | prosrc md5 7c188273bd820c01f0a29a90c6c341d2 =====
-- repo files defining this name: 000_baseline.sql, 803_exec_grant_and_write_gates.sql
CREATE OR REPLACE FUNCTION public._member_exec_sanction(p_actor uuid, p_member_id uuid, p_sanction_type text, p_reason text, p_duration_days integer DEFAULT 0, p_amount numeric DEFAULT 0, p_evidence_url text DEFAULT NULL::text, p_via_approval boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_role text;
  v_status text;
  v_sanction_id uuid;
  v_event_type text;
  v_title text;
  v_body text;
BEGIN
  IF NOT public._valid_member_sanction_type(p_sanction_type) THEN
    RAISE EXCEPTION 'Invalid sanction type';
  END IF;
  -- 658: the approver must hold the code for this sanction type. /* 658 */
  PERFORM public._exec_requires_grant(
    p_actor,
    CASE p_sanction_type
      WHEN 'warning' THEN 'MEMBER_WARN'
      WHEN 'fine' THEN 'MEMBER_RESTRICT'
      WHEN 'suspension' THEN 'MEMBER_SUSPEND'
      ELSE 'MEMBER_BAN'
    END,
    public._member_region_id(p_member_id));
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;
  SELECT role, account_status INTO v_role, v_status
  FROM public.users WHERE id = p_member_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  IF public._is_active_admin_uid(p_member_id) THEN
    RAISE EXCEPTION 'Admins are managed through the admin lifecycle';
  END IF;
  IF v_status = 'deactivated' THEN
    RAISE EXCEPTION 'Member account is deactivated';
  END IF;
  IF p_sanction_type = 'permanent_ban'
     AND EXISTS (
       SELECT 1 FROM public.sanctions
       WHERE target_user_id = p_member_id
         AND sanction_type = 'permanent_ban'
         AND is_active
         AND action_status = 'active'
     ) THEN
    RAISE EXCEPTION 'Member already has an active permanent ban';
  END IF;

  INSERT INTO public.sanctions
    (target_user_id, target_role, sanction_type, reason, amount, duration_days,
     end_date, evidence_url, approving_admin_id, issued_by)
  VALUES (
    p_member_id, v_role, p_sanction_type, p_reason, p_amount, p_duration_days,
    CASE WHEN p_duration_days > 0
         THEN now() + (p_duration_days || ' days')::interval
         ELSE NULL END,
    p_evidence_url,
    CASE WHEN p_via_approval THEN p_actor ELSE NULL END,
    p_actor
  )
  RETURNING id INTO v_sanction_id;

  PERFORM public._enforce_member_status(p_member_id);

  v_event_type := CASE p_sanction_type
    WHEN 'suspension' THEN 'suspension'
    WHEN 'temporary_ban' THEN 'ban'
    WHEN 'permanent_ban' THEN 'ban'
    ELSE 'moderation_action'
  END;
  v_title := CASE p_sanction_type
    WHEN 'permanent_ban' THEN 'Account permanently banned'
    WHEN 'temporary_ban' THEN 'Account temporarily banned'
    WHEN 'suspension' THEN 'Account suspended'
    WHEN 'fine' THEN 'Account fined'
    ELSE 'Account restricted'
  END;
  v_body := CASE p_sanction_type
    WHEN 'permanent_ban' THEN 'Your account has been permanently banned.'
    WHEN 'temporary_ban' THEN 'Your account has been temporarily banned.'
    WHEN 'suspension' THEN 'Your account has been suspended.'
    WHEN 'fine' THEN 'A fine has been applied to your account.'
    ELSE 'Your account has been restricted.'
  END;

  INSERT INTO public.member_events (user_id, event_type, title, payload)
  VALUES (p_member_id, v_event_type, v_title,
          jsonb_build_object('sanction_id', v_sanction_id::text,
                             'sanction_type', p_sanction_type,
                             'reason', p_reason));

  PERFORM public.write_audit(
    'SANCTION_ISSUED', 'sanctions', v_sanction_id::text,
    jsonb_build_object('actor', p_actor::text, 'member_id', p_member_id::text,
                       'sanction_type', p_sanction_type, 'reason', p_reason,
                       'via_approval', p_via_approval));

  -- Member-facing notification carries NO admin identity (title is neutral).
  INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    p_member_id, 'Moderation', v_body, 'moderation',
    jsonb_build_object('sanction_id', v_sanction_id::text,
                       'sanction_type', p_sanction_type),
    '/profile',
    'sanction-' || v_sanction_id::text
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

  RETURN v_sanction_id;
END;
$function$


-- ===== _mwallet_limits(p_merchant uuid, OUT o_grace_hours integer, OUT o_debt_cap numeric) | prosrc md5 619d6482f2aca96f32d49c9f3291a583 =====
-- repo files defining this name: 533_merchant_commission_wallet.sql
CREATE OR REPLACE FUNCTION public._mwallet_limits(p_merchant uuid, OUT o_grace_hours integer, OUT o_debt_cap numeric)
 RETURNS record
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_region uuid;
BEGIN
  SELECT u.region_id INTO v_region FROM public.merchants m JOIN public.users u ON u.id = m.owner_user_id WHERE m.id = p_merchant;
  SELECT l.grace_hours, l.debt_cap INTO o_grace_hours, o_debt_cap
    FROM public.merchant_wallet_limits l WHERE l.region_id = v_region;
  IF o_grace_hours IS NULL THEN
    SELECT l.grace_hours, l.debt_cap INTO o_grace_hours, o_debt_cap
      FROM public.merchant_wallet_limits l WHERE l.region_id IS NULL;
  END IF;
  o_debt_cap := COALESCE(o_debt_cap, 500);
  -- 749: the grace is the RESOLVED three-level grace (§4f2). The
  -- limits-table grace_hours is the pre-749 seed source only (kept as
  -- documentation, ASSUMPTION A3) and is no longer read.
  o_grace_hours := public._resolve_grace_hours('merchant', p_merchant, v_region);
  -- 749 (§4f2, LESSON-033): a running episode keeps the grace it started
  -- with. The snapshot wins over the resolver while an episode runs.
  o_grace_hours := COALESCE((SELECT a.grace_hours_at_start FROM public.merchant_commission_accounts a WHERE a.merchant_id = p_merchant AND a.grace_started_at IS NOT NULL AND a.grace_hours_at_start IS NOT NULL), o_grace_hours);
END;
$function$


-- ===== _mwallet_post(p_merchant uuid, p_kind text, p_amount numeric, p_order uuid, p_reason text, p_actor uuid) | prosrc md5 10b0362e3b21f2fbb7da423532599b4f =====
-- repo files defining this name: 533_merchant_commission_wallet.sql
CREATE OR REPLACE FUNCTION public._mwallet_post(p_merchant uuid, p_kind text, p_amount numeric, p_order uuid, p_reason text, p_actor uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  INSERT INTO public.merchant_commission_accounts (merchant_id) VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant FOR UPDATE;
  v_new := a.balance + p_amount;
  INSERT INTO public.merchant_commission_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (p_merchant, p_kind, p_order, p_amount, v_new, p_reason, p_actor)
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN NULL; END IF;
  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,
    -- 749: snapshot the grace at episode start (§4f2, LESSON-033 — the
    -- resolver value NOW); clear it when the episode clears; keep it
    -- while it runs.
    grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN public._resolve_grace_hours('merchant', p_merchant, public._merchant_region(p_merchant))
                                WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END,
    locked_at = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,
    updated_at = now()
  WHERE merchant_id = p_merchant;
  RETURN v_new;
END;
$function$


-- ===== _notifications_localize_ar() | prosrc md5 7ef24abc235deae8544b370c79a5623e =====
-- repo files defining this name: 484_notifications_arabic_text.sql
CREATE OR REPLACE FUNCTION public._notifications_localize_ar()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_lang text;
  v_t text := NEW.title;
  v_b text := NEW.body;
  m text[];
BEGIN
  IF v_t IS NULL OR v_t !~ '^[A-Za-z]' THEN
    RETURN NEW;
  END IF;
  SELECT language INTO v_lang FROM public.users WHERE id = NEW.user_id;
  IF coalesce(v_lang, 'ar') = 'en' THEN
    RETURN NEW;
  END IF;

  CASE v_t
    WHEN 'Moderation' THEN
      NEW.title := 'إجراء على الحساب';
      NEW.body := CASE v_b
        WHEN 'Your account has been suspended.' THEN 'تم إيقاف حسابك.'
        WHEN 'Your account status has been restored.' THEN 'تمت إعادة تفعيل حسابك.'
        WHEN 'Your account has been restricted.' THEN 'تم تقييد حسابك.'
        ELSE v_b END;
    WHEN 'New customer message' THEN
      NEW.title := 'رسالة عميل جديدة';
      NEW.body := CASE v_b WHEN 'A customer replied in support chat' THEN 'عميل رد في محادثة الدعم' ELSE v_b END;
    WHEN 'New support message' THEN
      NEW.title := 'رسالة جديدة من الدعم';
      NEW.body := CASE v_b WHEN 'You have a new reply in support chat' THEN 'عندك رد جديد في محادثة الدعم' ELSE v_b END;
    WHEN 'New support chat assigned' THEN
      NEW.title := 'محادثة دعم جديدة';
      NEW.body := 'تم تعيين محادثة دعم جديدة ليك.';
    WHEN 'Service Line Approved' THEN
      NEW.title := 'تمت الموافقة على خط الخدمة';
      m := regexp_match(v_b, '^Your additional service line \((.*)\) is now active!$');
      IF m IS NOT NULL THEN NEW.body := 'خط الخدمة الإضافي (' || m[1] || ') بقى شغال!'; END IF;
    WHEN 'New top-up request' THEN
      NEW.title := 'طلب شحن رصيد جديد';
      m := regexp_match(v_b, '^A top-up request for (.*) EGP is pending your approval\.$');
      IF m IS NOT NULL THEN NEW.body := 'طلب شحن بمبلغ ' || m[1] || ' جنيه في انتظار موافقتك.'; END IF;
    WHEN 'New complaint' THEN
      NEW.title := 'شكوى جديدة';
      NEW.body := CASE v_b WHEN 'A new complaint requires review' THEN 'فيه شكوى جديدة محتاجة مراجعة' ELSE v_b END;
    WHEN 'Chat Closed' THEN
      NEW.title := 'تم إغلاق المحادثة';
      NEW.body := CASE v_b WHEN 'Your support chat has been closed. If you need further help, open a new chat.'
        THEN 'تم إغلاق محادثة الدعم. لو محتاج مساعدة افتح محادثة جديدة.' ELSE v_b END;
    WHEN 'Admin Note Added' THEN
      NEW.title := 'تمت إضافة ملاحظة';
      NEW.body := CASE v_b WHEN 'An administrator has added a note to your complaint.'
        THEN 'أضاف المسؤول ملاحظة على شكواك.' ELSE v_b END;
    WHEN 'Top-up rejected' THEN
      NEW.title := 'تم رفض طلب الشحن';
      NEW.body := CASE v_b WHEN 'Your top-up request was not approved.' THEN 'لم تتم الموافقة على طلب شحن رصيدك.' ELSE v_b END;
    WHEN 'Top-up approved', 'Account funded' THEN
      NEW.title := CASE v_t WHEN 'Top-up approved' THEN 'تمت الموافقة على الشحن' ELSE 'تم شحن حسابك' END;
      m := regexp_match(v_b, '^Your wallet was credited with (.*)$');
      IF m IS NOT NULL THEN NEW.body := 'تم إضافة ' || m[1] || ' إلى محفظتك'; END IF;
    WHEN 'Complaint assigned to you' THEN
      NEW.title := 'تم تعيين شكوى ليك';
      NEW.body := CASE v_b WHEN 'A complaint has been assigned to you for review.' THEN 'تم تعيين شكوى ليك للمراجعة.' ELSE v_b END;
    WHEN 'Support chat escalated' THEN
      NEW.title := 'تم تصعيد محادثة الدعم';
      NEW.body := CASE v_b WHEN 'Your chat has been escalated to the next support level.' THEN 'تم تصعيد محادثتك للمستوى التالي من الدعم.' ELSE v_b END;
    WHEN 'Escalated complaint assigned' THEN
      NEW.title := 'شكوى مصعّدة';
      NEW.body := CASE v_b WHEN 'An escalated complaint requires your review.' THEN 'فيه شكوى مصعّدة محتاجة مراجعتك.' ELSE v_b END;
    WHEN 'Complaint update' THEN
      NEW.title := 'تحديث على الشكوى';
      m := regexp_match(v_b, '^Your complaint status changed to (.*)$');
      IF m IS NOT NULL THEN NEW.body := 'تغيّرت حالة شكواك إلى ' || m[1]; END IF;
    WHEN 'Verification re-submitted' THEN
      NEW.title := 'تم إعادة إرسال التوثيق';
      NEW.body := CASE v_b WHEN 'Your documents are under review again.' THEN 'مستنداتك تحت المراجعة مرة تانية.' ELSE v_b END;
    WHEN 'Admin account created' THEN
      NEW.title := 'تم إنشاء حساب مسؤول';
      IF v_b = 'You now have admin access.' THEN NEW.body := 'بقى عندك صلاحية مسؤول.'; END IF; /* 584 */
      m := regexp_match(v_b, '^You now have admin access\. Your supervisor is (.*)$');
      IF m IS NOT NULL THEN NEW.body := 'بقى عندك صلاحية مسؤول. المشرف عليك: ' || m[1]; END IF;
    ELSE
      NULL;
  END CASE;
  RETURN NEW;
END;
$function$


-- ===== _notify_approved_app_invitation() | prosrc md5 50f14293170afb9d145f6443b9a960ec =====
-- repo files defining this name: 389_approved_app_invitations.sql
CREATE OR REPLACE FUNCTION public._notify_approved_app_invitation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_uid uuid; v_channel text; v_new text; v_before text[] := '{}'::text[];
begin
  if tg_table_name='users' then v_uid:=new.id;
  elsif tg_table_name='merchants' then v_uid:=new.owner_user_id;
  elsif tg_table_name='admin_management' then v_uid:=new.admin_id;
  else v_uid:=new.user_id; end if;
  if v_uid is null then return new; end if;
  if tg_op='UPDATE' then
    v_before:=public._approved_app_channels_at(v_uid,tg_table_name,to_jsonb(old));
  else
    -- Exclude the inserted row when reconstructing eligibility before INSERT.
    v_before:=public._approved_app_channels_at(v_uid,tg_table_name,
      case when tg_table_name='admin_management' then jsonb_build_object('admin_id',to_jsonb(new)->'admin_id')
           else jsonb_build_object('id',to_jsonb(new)->'id') end);
  end if;
  foreach v_channel in array public._approved_app_channels(v_uid) loop
    if v_channel=any(v_before) then continue; end if;
    insert into public.app_invitation_deliveries(user_id,channel)
      values(v_uid,v_channel) on conflict do nothing returning channel into v_new;
    if v_new is not null then
      insert into public.notifications(user_id,title,body,type,data,deep_link,
        idempotency_key,audience,send_push)
      values(v_uid,'تطبيقك جاهز للتحميل','تم تفعيل صلاحيتك. حمّل التطبيق المناسب من دعوات التطبيقات.',
        'account',jsonb_build_object('target_app','customer','channel',v_channel),
        '/profile/app-invitations','app-invitation-'||v_uid||'-'||v_channel,'customer',true)
      on conflict (idempotency_key) where idempotency_key is not null do nothing;
    end if;
    v_new:=null;
  end loop;
  return new;
end; $function$


-- ===== _order_chat_rated(p_order_id uuid, p_kind text) | prosrc md5 30965eb63579f9cd5405335a484ade93 =====
-- repo files defining this name: 521_order_chats.sql
CREATE OR REPLACE FUNCTION public._order_chat_rated(p_order_id uuid, p_kind text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RETURN
  -- Rated = the existing order review / delivery rating, or this chat's own rating (order_chat_rate).
  (CASE WHEN p_kind IN ('delivery', 'merchant_driver') THEN
           EXISTS (SELECT 1 FROM public.rides r JOIN public.orders o ON o.id = r.order_id
                    WHERE r.order_id = p_order_id AND r.rider_id = o.user_id AND r.rating IS NOT NULL)
         ELSE
           EXISTS (SELECT 1 FROM public.reviews rv JOIN public.orders o ON o.id = rv.order_id
                    WHERE rv.order_id = p_order_id AND rv.user_id = o.user_id AND rv.rating IS NOT NULL)
         END)
         OR EXISTS (SELECT 1 FROM public.chat_ratings cr
                      JOIN public.chat_rooms cm ON cm.id = cr.room_id AND cm.room_type = 'order'
                      JOIN public.orders o ON o.id = cm.order_id
                     WHERE cm.order_id = p_order_id
                       AND COALESCE(cm.order_chat_kind, 'merchant') = p_kind
                       AND cr.rater_id = o.user_id);
END;
$function$


-- ===== _order_chat_sync_driver() | prosrc md5 d911c14a753aee1531b6c8451d1816ad =====
-- repo files defining this name: 521_order_chats.sql
CREATE OR REPLACE FUNCTION public._order_chat_sync_driver()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old uuid;
  v_new uuid;
BEGIN
  IF NEW.order_id IS NULL OR OLD.driver_id IS NOT DISTINCT FROM NEW.driver_id THEN RETURN NEW; END IF;
  SELECT d.user_id INTO v_old FROM public.drivers d WHERE d.id = OLD.driver_id;
  SELECT d.user_id INTO v_new FROM public.drivers d WHERE d.id = NEW.driver_id;
  UPDATE public.chat_rooms c
     SET participant_ids = (
           SELECT COALESCE(array_agg(DISTINCT x), '{}'::uuid[])
             FROM unnest(array_remove(c.participant_ids, v_old)
                         || CASE WHEN v_new IS NULL THEN '{}'::uuid[] ELSE ARRAY[v_new] END) AS x
            WHERE x IS NOT NULL),
         updated_at = now()
   WHERE c.room_type = 'order' AND c.order_id = NEW.order_id AND c.order_chat_kind IN ('delivery', 'merchant_driver');
  RETURN NEW;
END;
$function$


-- ===== _platform_credit_grant(p_user uuid, p_amount numeric, p_order uuid) | prosrc md5 e5c1e1783f9e90915d81d6328bb4d058 =====
-- repo files defining this name: 395_delay_apology_platform_credit.sql
CREATE OR REPLACE FUNCTION public._platform_credit_grant(p_user uuid, p_amount numeric, p_order uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_balance numeric;
begin
  if p_user is null or p_amount is null or p_amount <= 0 then
    return;
  end if;
  insert into public.platform_credit_accounts (user_id, balance)
  values (p_user, 0)
  on conflict (user_id) do nothing;
  perform 1 from public.platform_credit_accounts where user_id = p_user for update;
  -- One grant per order: a redispatch replay must not gift twice.
  if p_order is not null and exists (
    select 1 from public.platform_credit_ledger
     where order_id = p_order and kind = 'grant') then
    return;
  end if;
  update public.platform_credit_accounts
     set balance = balance + p_amount, updated_at = now()
   where user_id = p_user
  returning balance into v_balance;
  insert into public.platform_credit_ledger
    (user_id, order_id, kind, amount, balance_after, note)
  values
    (p_user, p_order, 'grant', p_amount, v_balance, 'delay apology gift');
  perform public.write_audit('PLATFORM_CREDIT_GRANTED', 'users', p_user::text,
    jsonb_build_object('amount', p_amount, 'order_id', p_order, 'balance_after', v_balance));
end;
$function$


-- ===== _platform_credit_restore(p_user uuid, p_amount numeric, p_order uuid) | prosrc md5 e20e0e257ca1adff6b1d08793c5d94ad =====
-- repo files defining this name: 395_delay_apology_platform_credit.sql
CREATE OR REPLACE FUNCTION public._platform_credit_restore(p_user uuid, p_amount numeric, p_order uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_spent numeric;
  v_restore numeric;
  v_balance numeric;
begin
  if p_user is null or p_amount is null or p_amount <= 0 then
    return;
  end if;
  insert into public.platform_credit_accounts (user_id, balance)
  values (p_user, 0)
  on conflict (user_id) do nothing;
  perform 1 from public.platform_credit_accounts where user_id = p_user for update;
  -- Exactly one restore per order, and never more than was spent on it.
  if exists (select 1 from public.platform_credit_ledger
              where order_id = p_order and kind = 'restore') then
    return;
  end if;
  select amount into v_spent from public.platform_credit_ledger
   where order_id = p_order and kind = 'spend';
  if not found then
    return;
  end if;
  v_restore := least(p_amount, v_spent);
  if v_restore <= 0 then
    return;
  end if;
  update public.platform_credit_accounts
     set balance = balance + v_restore, updated_at = now()
   where user_id = p_user
  returning balance into v_balance;
  insert into public.platform_credit_ledger
    (user_id, order_id, kind, amount, balance_after, note)
  values
    (p_user, p_order, 'restore', v_restore, v_balance, 'order cancelled/refunded');
  perform public.write_audit('PLATFORM_CREDIT_RESTORED', 'orders', p_order::text,
    jsonb_build_object('amount', v_restore, 'user_id', p_user, 'balance_after', v_balance));
end;
$function$


-- ===== _platform_credit_spend(p_user uuid, p_order uuid, p_amount_due numeric) | prosrc md5 42ac789a51a935ccaa0e54999a0bd944 =====
-- repo files defining this name: 395_delay_apology_platform_credit.sql
CREATE OR REPLACE FUNCTION public._platform_credit_spend(p_user uuid, p_order uuid, p_amount_due numeric)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_balance numeric;
  v_spend numeric;
begin
  if p_user is null or p_amount_due is null or p_amount_due <= 0 then
    return 0;
  end if;
  perform 1 from public.platform_credit_accounts where user_id = p_user for update;
  if not found then
    return 0;
  end if;
  -- Idempotent per order: a create_order replay never double-spends.
  if exists (select 1 from public.platform_credit_ledger
              where order_id = p_order and kind = 'spend') then
    return 0;
  end if;
  select balance into v_balance from public.platform_credit_accounts
   where user_id = p_user;
  v_spend := least(v_balance, p_amount_due);
  if v_spend <= 0 then
    return 0;
  end if;
  update public.platform_credit_accounts
     set balance = balance - v_spend, updated_at = now()
   where user_id = p_user;
  insert into public.platform_credit_ledger
    (user_id, order_id, kind, amount, balance_after, note)
  values
    (p_user, p_order, 'spend', v_spend, v_balance - v_spend, 'applied at checkout');
  perform public.write_audit('PLATFORM_CREDIT_SPENT', 'orders', p_order::text,
    jsonb_build_object('amount', v_spend, 'user_id', p_user,
                       'balance_after', v_balance - v_spend));
  return v_spend;
end;
$function$


-- ===== _record_delivery_earnings(p_ride_id uuid) | prosrc md5 c0b9a228c0d7ef0136f039e809a038ee =====
-- repo files defining this name: 000_baseline.sql, 342_settlement_notification_dedupe.sql, 395_delay_apology_platform_credit.sql, 533_merchant_commission_wallet.sql, 595_settlement_fail_loud.sql
CREATE OR REPLACE FUNCTION public._record_delivery_earnings(p_ride_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r public.rides%ROWTYPE;
  v_order public.orders%ROWTYPE;
  v_driver_uid uuid;
  v_merchant_uid uuid;
  v_merchant_type text;
  v_merchant_model text;
  v_rate numeric;
  v_gross numeric;
  v_commission numeric;
  v_driver_commission numeric;
  v_currency text;
  v_due_hours integer;
  v_goods numeric;
  v_goods_pre numeric;
  v_credit numeric := 0;
  v_is_cash boolean;
  v_rows integer;
BEGIN
  SELECT * INTO r FROM public.rides WHERE id = p_ride_id;
  IF NOT FOUND OR r.driver_id IS NULL THEN
    RETURN;
  END IF;
  -- 533: direct-transfer orders: no driver credit, no platform commission on the fare.
  IF r.order_id IS NOT NULL AND public._is_direct_order(r.order_id) THEN
    RETURN;
  END IF;
  -- Idempotent: one earning/commission pair per ride.
  IF EXISTS (SELECT 1 FROM public.driver_earnings WHERE ride_id = p_ride_id) THEN
    RETURN;
  END IF;

  -- Idempotent across paths: when the order-scoped accrual (172 trigger on
  -- orders.status -> delivered) already ran for the linked order, skip.
  -- complete_delivery updates orders.status BEFORE calling this function,
  -- so without this check both paths accrue (regression found in E2E).
  IF r.order_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = r.order_id) THEN
    RETURN;
  END IF;

  SELECT user_id INTO v_driver_uid FROM public.drivers WHERE id = r.driver_id;
  v_currency := COALESCE(NULLIF(r.currency, ''), 'EGP');
  v_is_cash := lower(COALESCE(r.payment_method, '')) = 'cash';
  -- 708: cash settles only after the captain collects the cash (owner
  -- decision 2026-12-04 00:33 EET; V1-005). Before the collection stamp
  -- this returns without writing anything; the cash_collected_at trigger
  -- replays it once the stamp lands. Non-cash is unchanged.
  IF v_is_cash AND r.cash_collected_at IS NULL THEN RETURN; END IF;
  -- 708: a linked cash commerce order must also have its own collection
  -- stamp; otherwise this ride path would post the order's commission and
  -- goods obligation before the captain collected the order's cash. The
  -- order's own trigger replays the order leg once its stamp lands.
  IF r.order_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.orders oo
     WHERE oo.id = r.order_id
       AND lower(COALESCE(oo.payment_method, '')) = 'cash'
       AND oo.cash_collected_at IS NULL
  ) THEN RETURN; END IF;

  -- Driver: earns the delivery fare minus the driver-rate commission.
  v_gross := COALESCE(r.fare, 0);
  -- 749: the delivery-time row uses the SAME resolver the QR debit uses,
  -- so a governorate or per-captain rate reaches the accounting row too.
  -- r.driver_id, not v_driver_uid: _resolve_commission_rate's individual lookup
  -- keys commission_rates.entity_id on drivers.id, and _driver_region joins
  -- drivers d ON d.id = p_driver. v_driver_uid is the captain's users.id, so
  -- passing it made the individual lookup miss, skipped the governorate lookup
  -- (the region came back NULL) and quietly returned the platform rate — the
  -- silent fall-through this patch exists to remove, moved one id type away.
  v_rate := public._resolve_commission_rate('driver', r.driver_id, public._driver_region(r.driver_id));
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver/% USING ERRCODE = ''P0001''', r.driver_id;
  END IF;
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver' USING ERRCODE = 'P0001';
  END IF;
  v_commission := public.calculate_commission(v_gross, v_rate);
  -- 188: driver-delay waiver - the platform takes NO commission from the
  -- replacement driver on an order that was redispatched for a delay.
  if r.order_id is not null and exists (
    select 1 from public.driver_delay_events de where de.order_id = r.order_id
  ) then
    v_commission := 0;
    v_rate := 0;
  end if;
  v_driver_commission := v_commission;

  INSERT INTO public.driver_earnings (driver_id, ride_id, type, amount, currency, description)
  VALUES (r.driver_id, p_ride_id, 'trip', v_gross - v_commission, v_currency,
          'Delivery fare ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
  ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING;
  -- 609 (review item 4, race loser): the ON CONFLICT above makes the
  -- loser a no-op for the ledger, but without an early return it would
  -- still run the notification/subsidy/audit code below, including a
  -- settlement-notification INSERT ... WHERE NOT EXISTS with no unique
  -- constraint, i.e. a duplicate push to the driver. A loser returns.
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RETURN;
  END IF;

  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES (v_driver_uid, 'ride', p_ride_id, v_gross, v_rate, v_commission,
          v_gross - v_commission, v_currency, 'computed')
  ON CONFLICT (reference_type, reference_id) DO NOTHING;

  -- Merchant: commission on the goods subtotal for merchant orders.
  IF r.order_id IS NOT NULL THEN
    SELECT * INTO v_order FROM public.orders WHERE id = r.order_id;
    IF FOUND AND v_order.merchant_id IS NOT NULL THEN
        -- 395: platform gift credit consumed at checkout (0 for most orders).
        v_credit := COALESCE(v_order.platform_credit_applied, 0);
      SELECT owner_user_id, type, settlement_model
        INTO v_merchant_uid, v_merchant_type, v_merchant_model
        FROM public.merchants WHERE id = v_order.merchant_id;
      IF v_merchant_uid IS NOT NULL THEN
        v_gross := COALESCE(v_order.subtotal, 0);
        v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);
        IF v_rate IS NULL THEN
          RAISE EXCEPTION 'COMMISSION_RATE_MISSING merchant' USING ERRCODE = 'P0001';
        END IF;
        v_commission := public.calculate_commission(v_gross, v_rate);
        INSERT INTO public.platform_commissions
          (member_id, reference_type, reference_id, gross_amount, commission_rate,
           commission_amount, net_amount, currency, status)
        VALUES (v_merchant_uid, 'order', v_order.id, v_gross, v_rate, v_commission,
                v_gross - v_commission, v_currency, 'computed')
        ON CONFLICT (reference_type, reference_id) DO NOTHING;

        IF v_is_cash THEN
          -- 749: fixed 2h remittance window (owner 2026-12-03 00:48:51, wamid …[removed 2026-12-20]…; his 2h of 2026-12-03 00:48:51, recorded as Q-1 at 22:21, §4a).
          v_due_hours := 2;

          -- Goods money: order value minus the delivery fee (driver keeps the
          -- fare side). Owed to the platform (model A) or the merchant (B).
          -- 395 (owner decision 2026-11-23): the gift is netted INTO
          -- the remittance at settlement time. The driver owes
          -- pre-credit goods minus the gift (never below zero), so
          -- the escalation, overdue and dispatch cash-ceiling checks
          -- all read the net amount straight from the obligation.
          -- The platform_subsidies row records the split: remittance
          -- reduction, a payable to the driver when the gift eats
          -- into his fare, and (direct model) a payable to the
          -- merchant, who must still receive full goods.
          -- 749: goods obligation is the goods subtotal ONLY (§4b/§4n) —
          -- never the 15 EGP delivery fee, never tips. The 395 gift is
          -- still netted below (v_goods = v_goods_pre - v_credit).
          v_goods_pre := GREATEST(COALESCE(v_order.subtotal, 0), 0);
          v_goods := GREATEST(v_goods_pre - v_credit, 0);
          IF v_goods > 0 THEN
            INSERT INTO public.driver_obligations
              (driver_id, ride_id, order_id, merchant_id, kind, amount, currency,
               owed_to, due_at)
            VALUES
              (r.driver_id, p_ride_id, v_order.id, v_order.merchant_id, 'goods',
               v_goods, v_currency,
               'merchant',
               COALESCE(v_order.cash_collected_at, now()) + interval '2 hours')
            ON CONFLICT (ride_id, kind) WHERE ride_id IS NOT NULL DO NOTHING;

            INSERT INTO public.notifications
              (user_id, title, body, type, data, send_push)
            SELECT v_driver_uid,
                   'تسوية كاش مستحقة',
                   CASE WHEN v_credit > 0 THEN
                       'التوريد ' || v_goods::text || ' ' || v_currency ||
                         ' مستحق خلال ' || v_due_hours::text || ' ساعة. المنصة بتغطي ' ||
                         trim(to_char(v_credit, 'FM999990.##')) ||
                         ' من قيمة البضاعة (هدية العميل مننا).'
                   ELSE
                       'قبضت ' || v_goods::text || ' ' || v_currency ||
                         ' من الطلب. التوريد مستحق خلال ' || v_due_hours::text || ' ساعة.'
                   END,
                   'settlement',
                   jsonb_build_object('ride_id', p_ride_id, 'amount', v_goods),
                   true
            WHERE NOT EXISTS (
              SELECT 1 FROM public.notifications n
               WHERE n.user_id = v_driver_uid AND n.type = 'settlement'
                 AND (n.data->>'ride_id' = p_ride_id::text
                      OR n.data->>'order_id' = v_order.id::text)
            );
          ELSIF v_credit > 0 THEN
            -- The gift covered every pound of goods: no remittance is due.
            INSERT INTO public.notifications
              (user_id, title, body, type, data, send_push)
            SELECT v_driver_uid,
                   'مفيش توريد على الطلب ده',
                   'المنصة بتغطي ' || trim(to_char(v_credit, 'FM999990.##')) || ' ' || v_currency ||
                     ' (هدية العميل مننا). مفيش توريد بضاعة مستحق عليك للطلب ده.',
                   'settlement',
                   jsonb_build_object('order_id', v_order.id, 'amount', 0),
                   true
            WHERE NOT EXISTS (
              SELECT 1 FROM public.notifications n
               WHERE n.user_id = v_driver_uid AND n.type = 'settlement'
                 AND (n.data->>'ride_id' = p_ride_id::text OR n.data->>'order_id' = v_order.id::text)
            );
          END IF;

          -- Model A: platform owes the merchant goods minus its commission.
          -- 749: the model-A merchant_ledger credit for the goods leg STOPS
          -- for cash goods (§4b) — the merchant receives the cash directly
          -- from the captain. The ledger stays for online/non-cash orders.
          IF v_merchant_model IS DISTINCT FROM 'direct' AND NOT v_is_cash THEN
            INSERT INTO public.merchant_ledger
              (merchant_id, order_id, entry_type, amount, currency, description)
            VALUES
              (v_order.merchant_id, v_order.id, 'credit',
               v_gross - v_commission, v_currency,
               'Order goods ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
            ON CONFLICT (order_id, entry_type)
              WHERE order_id IS NOT NULL AND entry_type = 'credit'
              DO NOTHING;
          END IF;

          -- 395: netted platform subsidy ledger. The gift reduces the
          -- driver's goods remittance (recorded net above); this row is the
          -- accounting trail of who the platform still owes: the driver when
          -- the gift ate into his fare (driver_payable) and, in the direct
          -- model, the merchant who must receive full goods
          -- (merchant_payable). Inserted exactly once per order, in the same
          -- transaction as the obligation; admin reads it via service_role.
          IF v_credit > 0
             AND NOT EXISTS (SELECT 1 FROM public.platform_subsidies ps
                              WHERE ps.order_id = v_order.id
                                AND ps.kind = 'delay_apology_credit') THEN
            INSERT INTO public.platform_subsidies
              (order_id, kind, amount, settlement_model, reimburses,
               remittance_reduction, driver_payable, merchant_payable, status)
            VALUES
              (v_order.id, 'delay_apology_credit', v_credit,
               CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END,
               'driver',
               LEAST(v_credit, v_goods_pre),
               GREATEST(v_credit - v_goods_pre, 0),
               CASE WHEN v_merchant_model = 'direct'
                    THEN LEAST(v_credit, v_goods_pre) ELSE 0 END,
               'netted');
            PERFORM public.write_audit('PLATFORM_SUBSIDY_NETTED', 'orders', v_order.id::text,
              jsonb_build_object('amount', v_credit,
                'remittance_reduction', LEAST(v_credit, v_goods_pre),
                'driver_payable', GREATEST(v_credit - v_goods_pre, 0),
                'settlement_model', CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END));
          END IF;

        END IF;

          -- 395: non-cash credited orders carry no remittance, so the gift
          -- costs the platform nothing extra here (it already holds the
          -- money); record the subsidy for complete accounting only.
          IF NOT v_is_cash AND v_credit > 0
             AND NOT EXISTS (SELECT 1 FROM public.platform_subsidies ps
                              WHERE ps.order_id = v_order.id
                                AND ps.kind = 'delay_apology_credit') THEN
            INSERT INTO public.platform_subsidies
              (order_id, kind, amount, settlement_model, reimburses,
               remittance_reduction, driver_payable, merchant_payable, status)
            VALUES
              (v_order.id, 'delay_apology_credit', v_credit,
               CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END,
               'driver', 0, 0, 0, 'netted_noncash');
            PERFORM public.write_audit('PLATFORM_SUBSIDY_NETTED', 'orders', v_order.id::text,
              jsonb_build_object('amount', v_credit, 'status', 'netted_noncash'));
          END IF;
      END IF;
    END IF;
  END IF;

  -- 749: the 'commission' obligation row is NO LONGER created (§4e, Q-5).
  -- The captain no longer owes the platform a fare commission as a debt;
  -- his commission is the 7% wallet deduction at the QR scan
  -- (captain_confirm_remittance_qr → _dwallet_post). The platform_commissions
  -- recorded rows above keep being written for accounting.
END;
$function$


-- ===== _record_order_settlement(p_order_id uuid) | prosrc md5 1c780260ccfa0172b4175dced7cf6b3f =====
-- repo files defining this name: 000_baseline.sql, 342_settlement_notification_dedupe.sql, 395_delay_apology_platform_credit.sql, 533_merchant_commission_wallet.sql, 595_settlement_fail_loud.sql
CREATE OR REPLACE FUNCTION public._record_order_settlement(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE;
  v_driver_uid uuid;
  v_merchant_uid uuid;
  v_merchant_type text;
  v_merchant_model text;
  v_rate numeric;
  v_gross numeric;
  v_commission numeric;
  v_driver_commission numeric;
  v_currency text := 'EGP';
  v_due_hours integer;
  v_goods numeric;
  v_goods_pre numeric;
  v_credit numeric := 0;
  v_is_cash boolean;
  v_rows integer;
BEGIN
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND OR o.status <> 'delivered' OR o.driver_id IS NULL THEN
    RETURN;
  END IF;
  -- 533: direct-transfer orders: the merchant pays the driver at handoff; the platform credits nothing.
  IF public._is_direct_order(p_order_id) THEN
    RETURN;
  END IF;
  -- Idempotent: one accrual per order, regardless of path.
  IF EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = p_order_id) THEN
    RETURN;
  END IF;
  -- A linked ride already accrued for this order (147/161 ride path).
  IF EXISTS (
    SELECT 1 FROM public.driver_earnings de
    JOIN public.rides r ON r.id = de.ride_id
    WHERE r.order_id = p_order_id
  ) THEN
    RETURN;
  END IF;

  SELECT user_id INTO v_driver_uid FROM public.drivers WHERE id = o.driver_id;
  v_is_cash := lower(COALESCE(o.payment_method, '')) = 'cash';
  -- 708: cash settles only after the captain collects the cash (owner
  -- decision 2026-12-04 00:33 EET; V1-005). Before the collection stamp
  -- this returns without writing anything; the cash_collected_at trigger
  -- replays it once the stamp lands. Non-cash is unchanged.
  IF v_is_cash AND o.cash_collected_at IS NULL THEN RETURN; END IF;
  -- 395: platform gift credit consumed at checkout (0 for most orders).
  v_credit := COALESCE(o.platform_credit_applied, 0);

  -- Driver: earns the delivery fee minus the driver-rate commission.
  v_gross := COALESCE(o.delivery_fee, 0);
  v_rate := public.get_commission_rate('driver', NULL, v_driver_uid);
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver' USING ERRCODE = 'P0001';
  END IF;
  v_commission := public.calculate_commission(v_gross, v_rate);
  -- 188: driver-delay waiver - the platform takes NO commission from the
  -- replacement driver on an order that was redispatched for a delay.
  if p_order_id is not null and exists (
    select 1 from public.driver_delay_events de where de.order_id = p_order_id
  ) then
    v_commission := 0;
    v_rate := 0;
  end if;
  v_driver_commission := v_commission;

  -- 749: GROSS only where the remittance scan will actually carry the debit,
  -- NET everywhere else. The scan needs a merchant token, and a token needs open
  -- 'goods' obligations (749:1919, 749:1968), so it exists only for a cash order
  -- whose goods obligation is above zero. A card or wallet order has no scan; a
  -- cash order fully covered by platform credit has no obligation row. Writing
  -- either gross would delete the commission instead of moving it.
  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - v_credit, 0) > 0 THEN
    INSERT INTO public.driver_earnings (driver_id, order_id, type, amount, currency, description)
    VALUES (o.driver_id, p_order_id, 'trip', v_gross, v_currency,
            'Order delivery fee ' || v_gross::text || ' (commission charged once in the prepaid wallet at the QR scan)')
    ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;
  ELSE
    INSERT INTO public.driver_earnings (driver_id, order_id, type, amount, currency, description)
    VALUES (o.driver_id, p_order_id, 'trip', v_gross - v_commission, v_currency,
            'Order delivery fee ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
    ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;
  END IF;
  -- 609 (review item 4, race loser): the ON CONFLICT above makes the
  -- loser a no-op for the ledger, but without an early return it would
  -- still run the notification/subsidy/audit code below, including a
  -- settlement-notification INSERT ... WHERE NOT EXISTS with no unique
  -- constraint, i.e. a duplicate push to the driver. A loser returns.
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RETURN;
  END IF;

  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES (v_driver_uid, 'order_driver', p_order_id, v_gross, v_rate, v_commission,
          v_gross - v_commission, v_currency, 'computed')
  ON CONFLICT (reference_type, reference_id) DO NOTHING;

  -- Merchant: commission on the goods subtotal.
  IF o.merchant_id IS NOT NULL THEN
    SELECT owner_user_id, type, settlement_model
      INTO v_merchant_uid, v_merchant_type, v_merchant_model
      FROM public.merchants WHERE id = o.merchant_id;
    IF v_merchant_uid IS NOT NULL THEN
      v_gross := COALESCE(o.subtotal, 0);
      v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);
      IF v_rate IS NULL THEN
        RAISE EXCEPTION 'COMMISSION_RATE_MISSING merchant' USING ERRCODE = 'P0001';
      END IF;
      v_commission := public.calculate_commission(v_gross, v_rate);
      INSERT INTO public.platform_commissions
        (member_id, reference_type, reference_id, gross_amount, commission_rate,
         commission_amount, net_amount, currency, status)
      VALUES (v_merchant_uid, 'order', p_order_id, v_gross, v_rate, v_commission,
              v_gross - v_commission, v_currency, 'computed')
      ON CONFLICT (reference_type, reference_id) DO NOTHING;

      IF v_is_cash THEN
        -- 749: fixed 2h remittance window (owner 2026-12-03 00:48:51, wamid …[removed 2026-12-20]…; his 2h of 2026-12-03 00:48:51, recorded as Q-1 at 22:21, §4a).
        -- The platform setting settlement_remittance_due_hours is no longer
        -- used for the goods leg; it stays as a fallback only for
        -- obligations created before 749.
        v_due_hours := 2;

        -- Goods money owed by the driver (order value minus the delivery fee).
        -- 395 (owner decision 2026-11-23): the gift is netted INTO
        -- the remittance at settlement time. The driver owes
        -- pre-credit goods minus the gift (never below zero), so
        -- the escalation, overdue and dispatch cash-ceiling checks
        -- all read the net amount straight from the obligation.
        -- The platform_subsidies row records the split: remittance
        -- reduction, a payable to the driver when the gift eats
        -- into his fare, and (direct model) a payable to the
        -- merchant, who must still receive full goods.
        -- 749: goods obligation is the goods subtotal ONLY (§4b/§4n) —
        -- never the 15 EGP delivery fee, never tips. The 395 gift is
        -- still netted below (v_goods = v_goods_pre - v_credit).
        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0);
        v_goods := GREATEST(v_goods_pre - v_credit, 0);
        IF v_goods > 0 THEN
          INSERT INTO public.driver_obligations
            (driver_id, ride_id, order_id, merchant_id, kind, amount, currency,
             owed_to, due_at)
          VALUES
            (o.driver_id, NULL, p_order_id, o.merchant_id, 'goods',
             v_goods, v_currency,
             'merchant',
             COALESCE(o.cash_collected_at, now()) + interval '2 hours')
          ON CONFLICT (order_id, kind) WHERE ride_id IS NULL AND order_id IS NOT NULL DO NOTHING;

          INSERT INTO public.notifications
            (user_id, title, body, type, data, send_push)
          SELECT v_driver_uid,
                 'تسوية كاش مستحقة',
                 CASE WHEN v_credit > 0 THEN
                     'التوريد ' || v_goods::text || ' ' || v_currency ||
                       ' مستحق خلال ' || v_due_hours::text || ' ساعة. المنصة بتغطي ' ||
                       trim(to_char(v_credit, 'FM999990.##')) ||
                       ' من قيمة البضاعة (هدية العميل مننا).'
                 ELSE
                     'قبضت ' || v_goods::text || ' ' || v_currency ||
                       ' من الطلب. التوريد مستحق خلال ' || v_due_hours::text || ' ساعة.'
                 END,
                 'settlement',
                 jsonb_build_object('order_id', p_order_id, 'amount', v_goods),
                 true
          WHERE NOT EXISTS (
            SELECT 1 FROM public.notifications n
             WHERE n.user_id = v_driver_uid AND n.type = 'settlement'
               AND (n.data->>'order_id' = p_order_id::text
                    OR n.data->>'ride_id' IN (
                      SELECT r2.id::text FROM public.rides r2
                       WHERE r2.order_id = p_order_id))
          );
        ELSIF v_credit > 0 THEN
          -- The gift covered every pound of goods: no remittance is due.
          INSERT INTO public.notifications
            (user_id, title, body, type, data, send_push)
          SELECT v_driver_uid,
                 'مفيش توريد على الطلب ده',
                 'المنصة بتغطي ' || trim(to_char(v_credit, 'FM999990.##')) || ' ' || v_currency ||
                   ' (هدية العميل مننا). مفيش توريد بضاعة مستحق عليك للطلب ده.',
                 'settlement',
                 jsonb_build_object('order_id', p_order_id, 'amount', 0),
                 true
          WHERE NOT EXISTS (
            SELECT 1 FROM public.notifications n
             WHERE n.user_id = v_driver_uid AND n.type = 'settlement'
               AND (n.data->>'order_id' = p_order_id::text)
          );
        END IF;

        -- Platform model: platform owes the merchant goods minus commission.
        -- 749: the model-A merchant_ledger credit for the goods leg STOPS
        -- for cash goods (§4b) — the merchant receives the cash directly
        -- from the captain, so the platform does not owe him the goods
        -- money. The ledger stays for online/non-cash orders, unchanged.
        IF v_merchant_model IS DISTINCT FROM 'direct' AND NOT v_is_cash THEN
          INSERT INTO public.merchant_ledger
            (merchant_id, order_id, entry_type, amount, currency, description)
          VALUES
            (o.merchant_id, p_order_id, 'credit',
             v_gross - v_commission, v_currency,
             'Order goods ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
          ON CONFLICT (order_id, entry_type)
            WHERE order_id IS NOT NULL AND entry_type = 'credit'
            DO NOTHING;
        END IF;

        -- 395: netted platform subsidy ledger. The gift reduces the
        -- driver's goods remittance (recorded net above); this row is the
        -- accounting trail of who the platform still owes: the driver when
        -- the gift ate into his fare (driver_payable) and, in the direct
        -- model, the merchant who must receive full goods
        -- (merchant_payable). Inserted exactly once per order, in the same
        -- transaction as the obligation; admin reads it via service_role.
        IF v_credit > 0
           AND NOT EXISTS (SELECT 1 FROM public.platform_subsidies ps
                            WHERE ps.order_id = p_order_id
                              AND ps.kind = 'delay_apology_credit') THEN
          INSERT INTO public.platform_subsidies
            (order_id, kind, amount, settlement_model, reimburses,
             remittance_reduction, driver_payable, merchant_payable, status)
          VALUES
            (p_order_id, 'delay_apology_credit', v_credit,
             CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END,
             'driver',
             LEAST(v_credit, v_goods_pre),
             GREATEST(v_credit - v_goods_pre, 0),
             CASE WHEN v_merchant_model = 'direct'
                  THEN LEAST(v_credit, v_goods_pre) ELSE 0 END,
             'netted');
          PERFORM public.write_audit('PLATFORM_SUBSIDY_NETTED', 'orders', p_order_id::text,
            jsonb_build_object('amount', v_credit,
              'remittance_reduction', LEAST(v_credit, v_goods_pre),
              'driver_payable', GREATEST(v_credit - v_goods_pre, 0),
              'settlement_model', CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END));
        END IF;

      END IF;

        -- 395: non-cash credited orders carry no remittance, so the gift
        -- costs the platform nothing extra here (it already holds the
        -- money); record the subsidy for complete accounting only.
        IF NOT v_is_cash AND v_credit > 0
           AND NOT EXISTS (SELECT 1 FROM public.platform_subsidies ps
                            WHERE ps.order_id = p_order_id
                              AND ps.kind = 'delay_apology_credit') THEN
          INSERT INTO public.platform_subsidies
            (order_id, kind, amount, settlement_model, reimburses,
             remittance_reduction, driver_payable, merchant_payable, status)
          VALUES
            (p_order_id, 'delay_apology_credit', v_credit,
             CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END,
             'driver', 0, 0, 0, 'netted_noncash');
          PERFORM public.write_audit('PLATFORM_SUBSIDY_NETTED', 'orders', p_order_id::text,
            jsonb_build_object('amount', v_credit, 'status', 'netted_noncash'));
        END IF;
    END IF;
  END IF;

  -- 749: the 'commission' obligation row is NO LONGER created (§4e, Q-5).
  -- The captain no longer owes the platform a fare commission as a debt;
  -- his commission is the 7% wallet deduction at the QR scan
  -- (captain_confirm_remittance_qr → _dwallet_post). The platform_commissions
  -- recorded rows above keep being written for accounting.
END;
$function$


-- ===== _resolve_owned_merchant(p_merchant_id uuid) | prosrc md5 9fefe97cc7bb92166c76aa54159b4ae5 =====
-- repo files defining this name: 446_product_presets.sql
CREATE OR REPLACE FUNCTION public._resolve_owned_merchant(p_merchant_id uuid)
 RETURNS merchants
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_m public.merchants%ROWTYPE;
  v_n int;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  -- Ownership is verified server-side; a caller-supplied id is a CLAIM
  -- until is_merchant_owner proves it (condition 6).
  IF p_merchant_id IS NOT NULL THEN
    SELECT * INTO v_m FROM public.merchants WHERE id = p_merchant_id;
    IF NOT FOUND OR NOT public._merchant_owner_or_scoped_admin(v_m.id) THEN
      RAISE EXCEPTION 'merchant not found';
    END IF;
    RETURN v_m;
  END IF;
  SELECT count(*) INTO v_n FROM public.merchants WHERE owner_user_id = v_caller;
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'merchant required';
  END IF;
  SELECT * INTO v_m FROM public.merchants WHERE owner_user_id = v_caller;
  RETURN v_m;
END;
$function$


-- ===== _reward_config_exec(p_actor uuid, p_region_id uuid, p_reward_type text, p_config jsonb, p_reason text) | prosrc md5 2858717277ef7a79840cf43a41934a8b =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public._reward_config_exec(p_actor uuid, p_region_id uuid, p_reward_type text, p_config jsonb, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_enabled boolean;
  v_benefit jsonb;
  v_path text[];
BEGIN
  -- 658: the approver must hold SETTINGS_EDIT, covering the region. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'SETTINGS_EDIT', p_region_id);
  IF p_reward_type NOT IN ('birthday','anniversary') THEN
    RAISE EXCEPTION 'Invalid reward type';
  END IF;
  v_benefit := COALESCE(p_config -> 'benefit', '{"kind":"none"}'::jsonb);
  IF NOT public._reward_benefit_valid(v_benefit) THEN
    RAISE EXCEPTION 'Invalid reward benefit';
  END IF;
  v_enabled := COALESCE((p_config ->> 'enabled')::boolean, false);

  IF p_region_id IS NULL THEN
    IF NOT public._is_owner_uid(p_actor) THEN
      RAISE EXCEPTION 'Only owner can change global reward config';
    END IF;
    v_path := ARRAY[p_reward_type];
  ELSE
    IF NOT public._region_in_scope(p_actor, p_region_id) THEN
      RAISE EXCEPTION 'Not authorized for this region';
    END IF;
    v_path := ARRAY['regions', p_region_id::text, p_reward_type];
  END IF;

  UPDATE public.platform_settings
  SET rewards = jsonb_set(
        COALESCE(rewards, '{}'::jsonb),
        v_path,
        COALESCE(p_config, '{}'::jsonb),
        true),
      updated_at = now()
  WHERE id = 'default';

  PERFORM public.write_audit(
    'REWARD_CONFIG_CHANGED', 'platform_settings', 'default',
    jsonb_build_object('reward_type', p_reward_type,
                       'region_id', p_region_id,
                       'enabled', v_enabled,
                       'reason', p_reason));
END;
$function$


-- ===== _wallet_credit(p_user_id uuid, p_amount numeric, p_description text, p_reference_type text, p_reference_id uuid) | prosrc md5 b7f6fe045006c83cda6dcc86f555712f =====
-- repo files defining this name: 000_baseline.sql, 410_wallet_balance_ledger_guard.sql, 601_admin_money_fixes.sql
CREATE OR REPLACE FUNCTION public._wallet_credit(p_user_id uuid, p_amount numeric, p_description text DEFAULT 'Credit'::text, p_reference_type text DEFAULT 'credit'::text, p_reference_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_wallet_id uuid;
  v_balance numeric;
  v_after numeric;
  v_tx_id uuid;
  v_existing_id uuid;
  v_existing_amount numeric;
begin
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  -- 601 (H4): _wallet_credit is internal-only. It runs only inside a trusted
  -- caller (cancel / refund review) that sets the
  -- delwaqty.wallet_credit_internal flag for its own transaction. A direct
  -- RPC call cannot set that flag (PostgREST runs one statement per
  -- transaction), so a future grant regression can no longer mint money.
  -- NOTE: current_user cannot be used as the gate: this function is
  -- SECURITY DEFINER, so current_user is always the function owner.
  IF current_setting('delwaqty.wallet_credit_internal', true) IS DISTINCT FROM 'on' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_INTERNAL_ONLY');
  END IF;
  if p_user_id is null then return jsonb_build_object('ok', false, 'code', 'INVALID_USER'); end if;
  if p_amount is null or p_amount <= 0 then return jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); end if;
  v_wallet_id := public._ensure_wallet(p_user_id);
  select balance into v_balance from public.wallets where id = v_wallet_id for update;
  v_balance := coalesce(v_balance, 0);
  -- 601 (H4/M4): the same (wallet, reference) must never credit twice. The
  -- reference_type is part of the key: a cancel refund ('refund') and a
  -- delay apology ('delay_apology') for the same order are different money
  -- and must both be able to credit. Checked under the wallet row lock,
  -- like 558/559 do; the partial unique index below is the DB backstop.
  IF p_reference_id IS NOT NULL THEN
    SELECT id, amount INTO v_existing_id, v_existing_amount
      FROM public.wallet_transactions
     WHERE wallet_id = v_wallet_id AND type = 'credit'
       AND reference_type IS NOT DISTINCT FROM p_reference_type
       AND reference_id = p_reference_id
     LIMIT 1;
    IF v_existing_id IS NOT NULL THEN
      IF v_existing_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object('ok', true, 'code', 'OK', 'duplicate', true,
        'wallet_id', v_wallet_id, 'new_balance', v_balance, 'transaction_id', v_existing_id);
    END IF;
  END IF;
  v_after := v_balance + p_amount;
  update public.wallets set balance = v_after, updated_at = now() where id = v_wallet_id;
  insert into public.wallet_transactions (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after) -- 610 M4
  values (v_wallet_id, p_user_id, 'credit', p_amount, p_reference_type, p_reference_id, p_description, v_after)
  returning id into v_tx_id;
  return jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id, 'new_balance', v_after, 'transaction_id', v_tx_id);
end;
$function$


-- ===== accept_ride_request(p_ride_id uuid, p_driver_id uuid) | prosrc md5 f4511102d6c5fb78b6551e7989b001e9 =====
-- repo files defining this name: 000_baseline.sql, 217_dispatch_lifecycle_fixes.sql
CREATE OR REPLACE FUNCTION public.accept_ride_request(p_ride_id uuid, p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner UUID;
  v_status TEXT;
  v_req_status TEXT;
  v_expires timestamptz;
  v_otp TEXT;
  v_ride_merchant uuid;
  drv drivers%ROWTYPE;
  veh vehicles%ROWTYPE;
BEGIN
  SELECT * INTO drv FROM public.drivers WHERE id=p_driver_id FOR UPDATE;
  IF auth.uid() IS NULL OR drv.user_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  IF drv.location_updated_at IS NULL OR drv.location_updated_at <= now()-interval '2 minutes' THEN
    RETURN jsonb_build_object('success',false,'reason','stale_location');
  END IF;
  IF drv.is_verified IS DISTINCT FROM true OR drv.is_active IS DISTINCT FROM true
     OR drv.status IS DISTINCT FROM 'online' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_ineligible');
  END IF;
  -- Serialize by ride before offer rows, so competing acceptances do not
  -- deadlock while expiring one another's offers.
  SELECT status INTO v_status FROM public.rides WHERE id=p_ride_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'ride_unavailable');
  END IF;
  -- 706: same-merchant multi-order (see _dispatch_delivery_internal): the
  -- captain's merchant for this ride decides; a courier ride (NULL merchant)
  -- still blocks on any other active ride.
  SELECT merchant_id INTO v_ride_merchant FROM public.rides WHERE id = p_ride_id;
  IF EXISTS (SELECT 1 FROM rides WHERE driver_id = p_driver_id
             AND status IN ('matched','arrived','inTrip')
             AND (v_ride_merchant IS NULL OR merchant_id IS DISTINCT FROM v_ride_merchant)) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_busy');
  END IF;
  IF v_ride_merchant IS NOT NULL AND (SELECT count(*) FROM rides WHERE driver_id = p_driver_id
             AND status IN ('matched','arrived','inTrip') AND merchant_id = v_ride_merchant) >= 3 THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_busy');
  END IF;

  SELECT status, expires_at INTO v_req_status, v_expires FROM ride_requests
    WHERE ride_id = p_ride_id AND driver_id = p_driver_id FOR UPDATE;
  IF v_req_status IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'no_offer');
  END IF;
  IF v_req_status = 'offered' AND (v_expires IS NULL OR v_expires <= now()) THEN
    UPDATE public.ride_requests SET status='expired', responded_at=now()
      WHERE ride_id=p_ride_id AND driver_id=p_driver_id;
    RETURN jsonb_build_object('success', false, 'reason', 'offer_expired');
  END IF;
  IF v_req_status <> 'offered' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'offer_' || v_req_status);
  END IF;

  IF v_status IS DISTINCT FROM 'searching' THEN
    UPDATE ride_requests SET status = 'expired', responded_at = NOW()
      WHERE ride_id = p_ride_id AND driver_id = p_driver_id;
    RETURN jsonb_build_object('success', false, 'reason', 'ride_unavailable');
  END IF;

  SELECT * INTO drv FROM drivers WHERE id = p_driver_id;
  SELECT * INTO veh FROM vehicles
    WHERE id=drv.active_vehicle_id AND driver_id=p_driver_id AND is_active=true;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'no_active_vehicle');
  END IF;
  v_otp := lpad((floor(random() * 10000))::INT::TEXT, 4, '0');

  UPDATE rides SET
    driver_id = p_driver_id,
    driver_name = drv.full_name,
    driver_phone = drv.phone,
    vehicle_type = COALESCE(veh.category, drv.vehicle_type),
    vehicle_plate = COALESCE(veh.plate_number, drv.vehicle_plate),
    vehicle_color = COALESCE(veh.color, drv.vehicle_color),
    driver_latitude = drv.current_latitude,
    driver_longitude = drv.current_longitude,
    status = 'matched',
    matched_at = NOW(),
    accepted_at = NOW(),
    pickup_otp = v_otp
  WHERE id = p_ride_id;

  UPDATE ride_requests SET status = 'accepted', responded_at = NOW()
    WHERE ride_id = p_ride_id AND driver_id = p_driver_id;
  UPDATE ride_requests SET status = 'expired', responded_at = NOW()
    WHERE ride_id = p_ride_id AND driver_id <> p_driver_id AND status = 'offered';

  INSERT INTO trip_events (ride_id, event_type, actor) VALUES (p_ride_id, 'accepted', 'driver');
  -- NOTE: OTP intentionally NOT included in the driver-facing return payload.
  RETURN jsonb_build_object('success', true);
END;
$function$


-- ===== admin_create_settlement_code(p_obligation_id uuid) | prosrc md5 b88567918acb36dc04b5abb2ddf9f225 =====
-- repo files defining this name: 000_baseline.sql, 361_lab_f06_f07_f08_regional_isolation.sql
CREATE OR REPLACE FUNCTION public.admin_create_settlement_code(p_obligation_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ob public.driver_obligations%ROWTYPE;
  v_code text;
BEGIN
  IF auth.uid() IS NULL OR NOT (
    public.is_admin() OR EXISTS (
      SELECT 1 FROM public.admin_region_assignments WHERE admin_id = auth.uid())
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_ob.status <> 'open' OR v_ob.owed_to <> 'platform' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF NOT public._admin_write_scope(public._ops_scope_region((
    SELECT public._member_region_id(d.user_id)
      FROM public.drivers d WHERE d.id = v_ob.driver_id))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  v_code := lpad(floor(random() * 10000)::int::text, 4, '0');
  UPDATE public.driver_obligations
     SET settlement_code = v_code, settlement_attempts = 0, settlement_locked_until = NULL, updated_at = now() /* 570 */
   WHERE id = p_obligation_id;
  RETURN jsonb_build_object('ok', true, 'code', v_code);
END;
$function$


-- ===== admin_direct_topup(p_account_type text, p_account_id uuid, p_amount numeric, p_note text) | prosrc md5 a29ad82617f322fff42100257a8f5ffd =====
-- repo files defining this name: 000_baseline.sql, 410_wallet_balance_ledger_guard.sql
CREATE OR REPLACE FUNCTION public.admin_direct_topup(p_account_type text, p_account_id uuid, p_amount numeric, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller    uuid := auth.uid();
  v_wallet_id uuid;
  v_before    numeric;
  v_after     numeric;
  v_target    record;
  v_txn_id    uuid;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  IF v_caller IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- 687: the owner passes; a delegate must hold FINANCIAL_WALLET_MANAGE
  -- for the target's region (the prior owner-only gate removed a
  -- TOPUP_APPROVE gate that let any region admin credit any wallet
  -- without a request + approval). The code gate runs first, so a
  -- non-holder still gets FORBIDDEN_OWNER_ONLY; a holder may never
  -- top up their own wallet (SELF_ADJUST).
  IF NOT public._is_owner_uid(v_caller) THEN
    IF NOT public.has_permission('FINANCIAL_WALLET_MANAGE',
          public._ops_scope_region(public._member_region_id(p_account_id))) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
    END IF;
    IF p_account_id = v_caller THEN
      RETURN jsonb_build_object('ok', false, 'code', 'SELF_ADJUST');
    END IF;
  END IF;

  SELECT id INTO v_target FROM public.users WHERE id = p_account_id;
  IF v_target.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ACCOUNT_NOT_FOUND');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;

  v_wallet_id := public._ensure_wallet(p_account_id);
  SELECT balance INTO v_before FROM public.wallets WHERE id = v_wallet_id FOR UPDATE;
  v_after := COALESCE(v_before, 0) + p_amount;
  UPDATE public.wallets SET balance = v_after, updated_at = now()
   WHERE id = v_wallet_id;
  INSERT INTO public.wallet_transactions
    (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  VALUES
    (v_wallet_id, 'credit', p_amount, 'admin_topup', v_caller,
     'Admin direct top-up correction (' || coalesce(p_account_type, 'account') || ')', v_after)
  RETURNING id INTO v_txn_id;

  PERFORM public.write_audit('ADMIN_DIRECT_TOPUP', 'wallets', v_wallet_id::text,
    jsonb_build_object('actor', v_caller, 'actor_role',
      CASE WHEN public._is_owner_uid(v_caller) THEN 'owner' ELSE 'admin' END,
      'account_id', p_account_id, 'account_type', p_account_type,
      'amount', p_amount, 'balance_before', v_before, 'balance_after', v_after,
      'transaction_id', v_txn_id, 'note', p_note));

  INSERT INTO public.notifications (user_id, title, body, type, data)
  VALUES (p_account_id, 'Account funded',
    'Your wallet was credited with ' || p_amount::text, 'admin_topup',
    jsonb_build_object('account_id', p_account_id, 'account_type', p_account_type,
      'amount', p_amount, 'transaction_id', v_txn_id));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id,
    'transaction_id', v_txn_id, 'balance_before', v_before, 'balance_after', v_after,
    'amount', p_amount);
END;
$function$


-- ===== admin_lookup_wallet_holder(p_account_id uuid) | prosrc md5 4f841dc9eb6b5dfef28ccb3d887c8ac5 =====
-- repo files defining this name: 610_admin_sweep_leftovers.sql
CREATE OR REPLACE FUNCTION public.admin_lookup_wallet_holder(p_account_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user public.users%ROWTYPE;
  v_balance numeric;
BEGIN
  -- 687: the owner passes; a delegate must hold FINANCIAL_WALLET_MANAGE
  -- for the target's region. The lookup is audited (see below).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_WALLET_MANAGE',
           public._ops_scope_region(public._member_region_id(p_account_id)))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  IF p_account_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_ACCOUNT');
  END IF;
  SELECT * INTO v_user FROM public.users WHERE id = p_account_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ACCOUNT_NOT_FOUND');
  END IF;
  SELECT balance INTO v_balance FROM public.wallets WHERE user_id = p_account_id;
  -- 610 F28 audit: an admin lookup exposes an arbitrary holder's identity
  -- + balance, so a successful lookup must leave a trail. Failures return
  -- a code, not a row, and are not audited.
  PERFORM public.write_audit(
    'ADMIN_WALLET_HOLDER_LOOKUP', 'users', p_account_id::text,
    jsonb_build_object('actor', auth.uid()::text));
  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK',
    'account_id', v_user.id,
    'full_name', v_user.full_name,
    'email', v_user.email,
    'phone', v_user.phone,
    'role', v_user.role,
    'balance', COALESCE(v_balance, 0));
END;
$function$


-- ===== admin_open_platform_payables(p_order_id uuid) | prosrc md5 f68fc4765405923ad07bdfdac57632be =====
-- repo files defining this name: 395_delay_apology_platform_credit.sql
CREATE OR REPLACE FUNCTION public.admin_open_platform_payables(p_order_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(subsidy_id uuid, order_id uuid, kind text, settlement_model text, status text, amount numeric, remittance_reduction numeric, driver_payable numeric, merchant_payable numeric, driver_payable_settled_at timestamp with time zone, merchant_payable_settled_at timestamp with time zone, created_at timestamp with time zone, settled_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  -- #97: platform payables are global finance scope - the same NULL-region
  -- rule _admin_write_scope uses for global writes. Owner or country-level
  -- admin only; regional, unassigned and inactive admins are denied.
  if not public._admin_write_scope(null) then
    raise exception 'Not authorized';
  end if;
  return query
    select ps.id, ps.order_id, ps.kind, ps.settlement_model, ps.status,
           ps.amount, ps.remittance_reduction,
           ps.driver_payable, ps.merchant_payable,
           ps.driver_payable_settled_at, ps.merchant_payable_settled_at,
           ps.created_at, ps.settled_at
      from public.platform_subsidies ps
     where (p_order_id is null or ps.order_id = p_order_id)
       and ps.status <> 'void'
       -- Outstanding = a positive payable whose kind is not settled yet.
       and ( (ps.driver_payable > 0 and ps.driver_payable_settled_at is null)
          or (ps.merchant_payable > 0 and ps.merchant_payable_settled_at is null) )
     order by ps.created_at desc;
end;
$function$


-- ===== admin_review_withdrawal(p_request_id uuid, p_approve boolean, p_reason text) | prosrc md5 e675e70647a8983c240ec74416ea9c14 =====
-- repo files defining this name: 601_admin_money_fixes.sql, 887_admin_review_withdrawal_region.sql
CREATE OR REPLACE FUNCTION public.admin_review_withdrawal(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.withdrawal_requests%ROWTYPE;
  v_driver_id uuid;
  v_driver public.drivers%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 601 (H1): approving or rejecting a withdrawal moves driver money, so it
  -- needs the financial-settlement approve permission (has_permission lets
  -- the owner through; any other admin needs an explicit grant), exactly
  -- like admin_review_payout (557).
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_approve IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION');
  END IF;
  -- A rejection without a reason leaves the driver (and the audit row)
  -- with no explanation for why their held money was returned.
  IF NOT p_approve AND (p_reason IS NULL OR btrim(p_reason) = '') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Lock order (423): drivers row FIRST, request row second, so a review
  -- and a concurrent new request serialize instead of deadlocking.
  SELECT r.driver_id INTO v_driver_id
    FROM public.withdrawal_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_driver FROM public.drivers WHERE id = v_driver_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;

  SELECT * INTO v_req FROM public.withdrawal_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.driver_id IS DISTINCT FROM v_driver_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_RETARGETED');
  END IF;
  -- 601 (H1): the driver must never review their own withdrawal, even when
  -- they also hold the settlement-approve permission.
  IF v_driver.user_id = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
  END IF;

  IF p_approve THEN
    UPDATE public.withdrawal_requests
       SET status = 'approved', processed_at = now(),
           reviewed_by = auth.uid(), rejection_reason = NULL
     WHERE id = p_request_id;
    PERFORM public.log_admin_action(
      'WITHDRAWAL_APPROVED', 'withdrawal_request', p_request_id::text, NULL,
      jsonb_build_object('amount', v_req.amount, 'driver_id', v_req.driver_id),
      p_reason, 'GLOBAL');
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_driver.user_id, 'Withdrawal approved',
      'Your withdrawal request was approved.', 'withdrawal',
      jsonb_build_object('withdrawal_request_id', p_request_id, 'amount', v_req.amount, 'status', 'approved'), true);
  ELSE
    -- 601 (H1): the request-time hold is reversed here. request_withdrawal
    -- (423) deducted the amount up front (negative driver_earnings row +
    -- drivers.earnings_balance); until this migration a rejection left the
    -- money deducted with no coded path to return it. The compensating
    -- row restores the ledger, and the cached balance is recomputed from
    -- the ledger (the same SUM definition 423 uses for its balance check).
    INSERT INTO public.driver_earnings (driver_id, type, amount, description)
    VALUES (v_req.driver_id, 'withdrawal', v_req.amount,
            'Withdrawal request rejected: hold released (' || p_request_id::text || ')');
    UPDATE public.drivers
       SET earnings_balance = public._driver_withdrawable_balance(v_req.driver_id)
     WHERE id = v_req.driver_id;
    UPDATE public.withdrawal_requests
       SET status = 'rejected', processed_at = now(),
           reviewed_by = auth.uid(), rejection_reason = btrim(p_reason)
     WHERE id = p_request_id;
    PERFORM public.log_admin_action(
      'WITHDRAWAL_REJECTED', 'withdrawal_request', p_request_id::text, NULL,
      jsonb_build_object('amount', v_req.amount, 'driver_id', v_req.driver_id),
      p_reason, 'GLOBAL');
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_driver.user_id, 'Withdrawal rejected',
      btrim(p_reason), 'withdrawal',
      jsonb_build_object('withdrawal_request_id', p_request_id, 'amount', v_req.amount, 'status', 'rejected'), true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$


-- ===== admin_update_delivery_status(p_delivery_id uuid, p_status text, p_reason text) | prosrc md5 e876d612b18a72002a70cce9be743926 =====
-- repo files defining this name: 602_admin_update_delivery_status.sql
CREATE OR REPLACE FUNCTION public.admin_update_delivery_status(p_delivery_id uuid, p_status text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ride public.rides%ROWTYPE;
  v_old_status text;
  v_legal boolean := false;
  v_region uuid;
  v_reason text := NULLIF(btrim(p_reason), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  IF p_status NOT IN ('searching', 'matched', 'arrived', 'inTrip', 'completed', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;

  IF p_status = 'cancelled' THEN
    IF NOT public.admin_has_permission('ORDER_CANCEL') THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSIF NOT public.admin_has_permission('ORDER_MANAGE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT * INTO v_ride FROM public.rides WHERE id = p_delivery_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  IF v_ride.service_type = 'ride' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DELIVERY');
  END IF;

  v_old_status := v_ride.status;

  IF v_old_status IN ('completed', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TERMINAL_STATE');
  END IF;

  v_legal := CASE v_old_status
    WHEN 'searching' THEN p_status IN ('matched', 'cancelled')
    WHEN 'matched'   THEN p_status IN ('arrived', 'cancelled')
    WHEN 'arrived'   THEN p_status IN ('inTrip', 'cancelled')
    WHEN 'inTrip'    THEN p_status IN ('completed')
    ELSE false
  END;
  IF NOT v_legal AND v_old_status = 'inTrip' AND p_status = 'cancelled' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'IN_CUSTODY');
  END IF;
  IF NOT v_legal THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_TRANSITION');
  END IF;

  -- 665: the ride's own region - the merchant's region when there is one,
  -- else the pickup point's region, the resolver rides_select_scoped_admin
  -- already uses for reads. /* 665 */
  v_region := public._ride_region(v_ride.id);
  IF NOT public._admin_write_scope(v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 665: and the grant must cover that same region; a row that cannot be
  -- placed needs an unscoped grant (655's rule), never the region-less gate.
  IF NOT public.admin_has_row_permission(
        CASE WHEN p_status = 'cancelled' THEN 'ORDER_CANCEL' ELSE 'ORDER_MANAGE' END,
        v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF; /* 652 */ /* 665 */

  -- Order-linked rides are managed through the order (refund / restock /
  -- coupon release live there); checked after scope so the code does not
  -- reveal rides outside the caller's region.
  IF p_status IN ('completed', 'cancelled') AND v_ride.order_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LINKED_TO_ORDER');
  END IF;

  IF p_status IN ('completed', 'cancelled') AND v_reason IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MISSING_REASON');
  END IF;

  IF p_status IN ('matched', 'completed') AND v_ride.driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_REQUIRED');
  END IF;

  IF p_status = 'completed'
     AND NULLIF(btrim(COALESCE(v_ride.delivery_proof_url, '')), '') IS NULL
     AND v_ride.cash_collected_at IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROOF_REQUIRED');
  END IF;

  IF p_status = 'cancelled' AND v_ride.payment_status = 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PAYMENT_SETTLED');
  END IF;

  UPDATE public.rides
     SET status = p_status,
         started_at = CASE WHEN p_status = 'inTrip' THEN COALESCE(started_at, now()) ELSE started_at END,
         picked_up_at = CASE WHEN p_status = 'inTrip' THEN COALESCE(picked_up_at, now()) ELSE picked_up_at END,
         completed_at = CASE WHEN p_status = 'completed' THEN COALESCE(completed_at, now()) ELSE completed_at END,
         delivered_at = CASE WHEN p_status = 'completed' THEN COALESCE(delivered_at, now()) ELSE delivered_at END,
         cancelled_at = CASE WHEN p_status = 'cancelled' THEN COALESCE(cancelled_at, now()) ELSE cancelled_at END,
         cancelled_by = CASE WHEN p_status = 'cancelled' THEN 'admin' ELSE cancelled_by END
   WHERE id = p_delivery_id;

  -- Row-match check: the row was locked above, so 0 rows means it vanished
  -- under us; report it instead of claiming success.
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  IF p_status = 'completed' THEN
    PERFORM public._record_delivery_earnings(p_delivery_id);
    UPDATE public.driver_locations SET ride_id = NULL WHERE ride_id = p_delivery_id;
  ELSIF p_status = 'cancelled' THEN
    UPDATE public.ride_requests SET status = 'cancelled', responded_at = now()
     WHERE ride_id = p_delivery_id AND status = 'accepted';
    UPDATE public.ride_requests SET status = 'expired', responded_at = now()
     WHERE ride_id = p_delivery_id AND status = 'offered';
    UPDATE public.driver_locations SET ride_id = NULL WHERE ride_id = p_delivery_id;
  END IF;

  PERFORM public.log_admin_action(
    'DELIVERY_STATUS_UPDATE', 'rides', p_delivery_id::text,
    jsonb_build_object('status', v_old_status),
    jsonb_build_object('status', p_status)
      || CASE WHEN public._749_no_scan_penalty_admin_due(
                    (SELECT rr.order_id FROM public.rides rr WHERE rr.id = p_delivery_id))
              THEN jsonb_build_object('no_scan_penalty', 'admin_closed', 'penalty_applied', false)
              ELSE '{}'::jsonb END,
    v_reason, NULL);

  -- 749: an admin close is not a captain skipping a scan: nothing is
  -- charged here, and the response says so (see _749_no_scan_penalty_admin_due).
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', p_status)
    || CASE WHEN public._749_no_scan_penalty_admin_due(
                  (SELECT rr.order_id FROM public.rides rr WHERE rr.id = p_delivery_id))
            THEN jsonb_build_object('penalty_applied', false, 'penalty_reason', 'admin_closed')
            ELSE '{}'::jsonb END;
END;
$function$


-- ===== admin_update_merchant_delivery_policy(p_merchant_id uuid, p_delivery_fee numeric, p_min_order numeric, p_delivery_time_min integer, p_reason text) | prosrc md5 777a252e82c485d44ea4afca904d878c =====
-- repo files defining this name: 592_admin_update_merchant_delivery_policy.sql
CREATE OR REPLACE FUNCTION public.admin_update_merchant_delivery_policy(p_merchant_id uuid, p_delivery_fee numeric DEFAULT NULL::numeric, p_min_order numeric DEFAULT NULL::numeric, p_delivery_time_min integer DEFAULT NULL::integer, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old public.merchants%ROWTYPE;
  v_new public.merchants%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_delivery_fee IS NULL AND p_min_order IS NULL AND p_delivery_time_min IS NULL THEN
    RAISE EXCEPTION 'Nothing to change';
  END IF;
  IF p_delivery_fee IS NOT NULL AND (p_delivery_fee < 0 OR p_delivery_fee > 500) THEN
    RAISE EXCEPTION 'Delivery fee must be between 0 and 500';
  END IF;
  IF p_min_order IS NOT NULL AND (p_min_order < 0 OR p_min_order > 10000) THEN
    RAISE EXCEPTION 'Minimum order must be between 0 and 10000';
  END IF;
  IF p_delivery_time_min IS NOT NULL AND (p_delivery_time_min < 5 OR p_delivery_time_min > 240) THEN
    RAISE EXCEPTION 'Delivery time must be between 5 and 240 minutes';
  END IF;

  SELECT * INTO v_old FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;
  -- owner and country admins pass; a region admin needs the store's region in scope (unresolvable = refused)
  IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN /* 652 */
    RAISE EXCEPTION 'Outside authorized region';
  END IF;

  UPDATE public.merchants
     SET delivery_fee      = COALESCE(p_delivery_fee, delivery_fee),
         min_order         = COALESCE(p_min_order, min_order),
         delivery_time_min = COALESCE(p_delivery_time_min, delivery_time_min),
         updated_at        = now()
   WHERE id = p_merchant_id
   RETURNING * INTO v_new;

  PERFORM public.log_admin_action(
    'MERCHANT_DELIVERY_POLICY_UPDATE', 'merchants', p_merchant_id::text,
    jsonb_build_object('delivery_fee', v_old.delivery_fee, 'min_order', v_old.min_order, 'delivery_time_min', v_old.delivery_time_min),
    jsonb_build_object('delivery_fee', v_new.delivery_fee, 'min_order', v_new.min_order, 'delivery_time_min', v_new.delivery_time_min),
    NULLIF(btrim(p_reason), ''), NULL);

  RETURN jsonb_build_object('delivery_fee', v_new.delivery_fee, 'min_order', v_new.min_order, 'delivery_time_min', v_new.delivery_time_min);
END;
$function$


-- ===== approve_settlement_request(p_settlement_id uuid) | prosrc md5 ceb008a14971b59a9bb60049e570d97e =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public.approve_settlement_request(p_settlement_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  s public.platform_settlements;
BEGIN
  -- 687: the owner passes; a delegate must hold FINANCIAL_SETTLEMENT_APPROVE
  -- (in any region — the settlement's region is checked after the row loads).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO s FROM public.platform_settlements
   WHERE id = p_settlement_id FOR UPDATE;
  IF s IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- 687: a delegate approves only settlements in regions their grant covers.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE',
           public._ops_scope_region(s.region_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF s.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', s.status);
  END IF;
  IF s.admin_id = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_APPROVAL');
  END IF;
  UPDATE public.platform_settlements
     SET status = 'approved', reviewed_at = now(), reviewed_by = auth.uid()
   WHERE id = s.id;
  UPDATE public.regional_collections
     SET status = 'settled', settlement_id = s.id
   WHERE admin_id = s.admin_id AND status = 'collected'
     AND (s.region_id IS NULL OR region_id = s.region_id);
  PERFORM public.write_audit('SETTLEMENT_APPROVED', 'platform_settlements', s.id::text,
    jsonb_build_object('admin', s.admin_id, 'amount', s.amount, 'region', s.region_id));
  RETURN jsonb_build_object('ok', true, 'code', 'OK');
END;
$function$


-- ===== approve_topup_request(p_request_id uuid) | prosrc md5 ea66a212948662a482ced19060695802 =====
-- repo files defining this name: 000_baseline.sql, 410_wallet_balance_ledger_guard.sql
CREATE OR REPLACE FUNCTION public.approve_topup_request(p_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r          public.topup_requests;
  v_wallet_id uuid;
  v_balance  numeric;
  v_after    numeric;
  v_coll_id  uuid;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  -- 687: the owner passes; a delegate must hold FINANCIAL_TOPUP_APPROVE
  -- (in any region — the request's region is checked after the row loads).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_TOPUP_APPROVE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;

  SELECT * INTO r FROM public.topup_requests
   WHERE id = p_request_id FOR UPDATE;
  IF r IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- 687: a delegate approves only requests in regions their grant covers.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('FINANCIAL_TOPUP_APPROVE',
           public._ops_scope_region(r.region_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;
  -- Owner cannot approve their own request (an Owner account filing for itself).
  IF r.account_id = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_APPROVAL');
  END IF;

  -- Hard idempotency: the ledger row is the single source of truth. If a credit
  -- already exists for this request, never credit again (double-approval blocked).
  IF EXISTS (SELECT 1 FROM public.regional_collections WHERE topup_request_id = r.id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_CREDITED');
  END IF;

  -- Atomic credit: lock the wallet row, compute, write, ledger.
  v_wallet_id := public._ensure_wallet(r.account_id);
  SELECT balance INTO v_balance FROM public.wallets WHERE id = v_wallet_id FOR UPDATE;
  v_after := COALESCE(v_balance, 0) + r.amount;
  UPDATE public.wallets SET balance = v_after, updated_at = now()
   WHERE id = v_wallet_id;
  INSERT INTO public.wallet_transactions
    (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  VALUES
    (v_wallet_id, 'credit', r.amount, 'topup', r.id,
     'Wallet top-up approved (request ' || r.id::text || ')', v_after);

  -- Immutable collection/credit ledger (UNIQUE topup_request_id = idempotency).
  INSERT INTO public.regional_collections
    (admin_id, region_id, account_id, topup_request_id, amount, currency, reference)
  VALUES
    (auth.uid(), r.region_id, r.account_id, r.id, r.amount, r.currency, r.transfer_reference)
  RETURNING id INTO v_coll_id;

  UPDATE public.topup_requests
     SET status = 'approved', reviewed_at = now(), reviewed_by = auth.uid()
   WHERE id = r.id;

  -- Full audit with balance before/after (write_audit is safe for all actors).
  PERFORM public.write_audit('TOPUP_APPROVED', 'topup_requests', r.id::text,
    jsonb_build_object('account', r.account_id, 'amount', r.amount,
      'method', r.payment_method, 'reference', r.transfer_reference,
      'reviewed_by', auth.uid(), 'collection', v_coll_id,
      'balance_before', v_balance, 'balance_after', v_after));

  INSERT INTO public.notifications (user_id, title, body, type, data)
  VALUES
    (r.account_id, 'Top-up approved', 'Your wallet was credited with ' ||
       r.amount::text || ' ' || coalesce(r.currency, 'EGP'), 'topup_approved',
     jsonb_build_object('topup_request_id', r.id, 'amount', r.amount,
       'wallet_transaction_balance', v_after, 'deep_link', '/wallet'));

  RETURN jsonb_build_object('ok', true, 'code', 'OK',
    'wallet_balance', v_after, 'collection_id', v_coll_id);
END;
$function$


-- ===== audit_normalized_phone_duplicates() | prosrc md5 85bddc0b0007fdbd93577019e274e132 =====
-- repo files defining this name: 388_signup_phone_guard_and_review_fixes.sql
CREATE OR REPLACE FUNCTION public.audit_normalized_phone_duplicates()
 RETURNS TABLE(phone_normalized text, user_count bigint, user_ids uuid[])
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select v_norm, count(*), array_agg(id order by created_at)
    from (
      select id, created_at, public._normalize_egypt_phone(phone) as v_norm
        from public.users
       where phone is not null and btrim(phone) <> ''
    ) s
   group by v_norm
  having count(*) > 1
   order by count(*) desc;
$function$


-- ===== cancel_order(p_order_id uuid, p_reason text) | prosrc md5 b4e561ad9eb7b66bd6f9fabbaa81b6e0 =====
-- repo files defining this name: 000_baseline.sql, 361_lab_f06_f07_f08_regional_isolation.sql, 393_cancel_suspension_duration_config.sql, 403_integrate_checkout_credit_hours.sql, 503_admin_order_hardening.sql
CREATE OR REPLACE FUNCTION public.cancel_order(p_order_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_order public.orders%rowtype;
  v_uid uuid := auth.uid();
  v_suspend_after boolean := false;
  v_refunded boolean := false;
  v_actor uuid;
  v_suspension_days integer;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if v_order.id is null then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  end if;

  if v_order.user_id is distinct from v_uid and not (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  end if;

  if v_order.status in ('delivered', 'cancelled') then
    return jsonb_build_object('ok', false, 'code', 'NOT_CANCELLABLE', 'status', v_order.status);
  end if;

  -- Customer self-cancel policy (owner-confirmed 2026-11-21, mig 185):
  -- no solo-cancel once the order is out for delivery, and a MONTHLY
  -- allowance of 2 customer cancels (Cairo calendar month; further cancels
  -- go through merchant/support).
  if v_uid = v_order.user_id and not (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */) then
    if v_order.status = 'delivering' then
      return jsonb_build_object('ok', false, 'code', 'OUT_FOR_DELIVERY', 'status', v_order.status);
    end if;
    -- 188: the 3rd monthly cancel EXECUTES and triggers a suspension
    -- (length configurable by the owner since 393); it is not blocked.
    if (select count(*) from public.orders
         where user_id = v_uid and cancelled_by = 'customer'
           and cancelled_at >= date_trunc('month', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo') >= 2 then
      v_suspend_after := true;
    end if;
  end if;

  -- 194: shared finalizer owns stock/coupon/refund/order+ride cancellation.
  v_refunded := v_order.payment_status = 'paid';
  perform public._finalize_order_cancel(
    p_order_id,
    case when v_uid = v_order.user_id then 'customer' else 'admin' end,
    coalesce(p_reason, v_order.cancelled_reason, 'Order cancelled'),
    true, true, true,
    case when v_uid is distinct from v_order.user_id then 'system' else 'rider' end);

  -- Driver and merchant cancel notices come from the notify_order_events trigger (status -> cancelled), not from here:
  -- sending them here as well produced two pushes per cancel.

  -- 188/393: suspension after the 3rd monthly cancel. The duration comes
  -- from platform_settings.cancel_suspension_days (owner-only, default 5);
  -- the moderation engine owns account_status. The message routes the
  -- customer to in-app support to understand the repeated cancellations.
  if v_suspend_after then
    v_actor := coalesce(
      (select id from public.users where role = 'owner' order by created_at limit 1),
      v_order.user_id);
    v_suspension_days := coalesce(
      (select ps.cancel_suspension_days
         from public.platform_settings ps
        where ps.id = 'default'),
      5);
    perform public._member_exec_sanction(
      v_actor, v_order.user_id, 'suspension',
      'تجاوز سماحية الإلغاء الشهرية (إلغاء ثالث خلال شهر واحد)', v_suspension_days);
    insert into public.notifications (user_id, title, body, type, data, deep_link, send_push)
    values (v_order.user_id,
            'تم إيقاف حسابك ' || v_suspension_days || ' يوم',
            'تم تنفيذ إلغاء الطلب، لكن ده ثالث إلغاء ليك هذا الشهر (السماحية: 2). اتوقف حسابك ' || v_suspension_days || ' يوم. تواصل مع الدعم من التطبيق عشان تفهم سبب تكرار الإلغاء وإزاي تتجنب الإيقاف مرة تانية.',
            'account',
            jsonb_build_object('event', 'cancel_suspension', 'order_id', v_order.id,
                               'duration_days', v_suspension_days),
            '/support',
            true);
    return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled',
                              'refunded', v_refunded, 'suspended', true,
                              'suspension_days', v_suspension_days);
  end if;

  return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled', 'refunded', v_refunded);
end;
$function$


-- ===== cashier_apply_moh_prices(p_merchant_id uuid) | prosrc md5 4c3a7e9334662f2d5c63860d1e75d148 =====
-- repo files defining this name: 343_cashier_pro.sql, 361_lab_f06_f07_f08_regional_isolation.sql, 378_cashier_pro_enforcement.sql
CREATE OR REPLACE FUNCTION public.cashier_apply_moh_prices(p_merchant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_count integer;
BEGIN
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF NOT public._cashier_has_pro(p_merchant_id) THEN
    RAISE EXCEPTION 'PRO_REQUIRED';
  END IF;
  INSERT INTO public.pos_price_history (merchant_id, product_id, old_price, new_price, source, changed_by)
  SELECT p.merchant_id, p.id, p.price, d.official_price_egp, 'moh_update', v_uid
    FROM public.products p
    JOIN public.drug_catalog d ON d.barcode IS NOT NULL AND d.barcode = p.barcode
   WHERE p.merchant_id = p_merchant_id
     AND d.official_price_egp IS NOT NULL
     AND p.price IS DISTINCT FROM d.official_price_egp;
  UPDATE public.products p
     SET price = d.official_price_egp, updated_at = now()
    FROM public.drug_catalog d
   WHERE p.merchant_id = p_merchant_id
     AND d.barcode IS NOT NULL AND d.barcode = p.barcode
     AND d.official_price_egp IS NOT NULL
     AND p.price IS DISTINCT FROM d.official_price_egp;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN jsonb_build_object('ok', true, 'updated', v_count);
END;
$function$


-- ===== cashier_license_check(p_merchant_id uuid) | prosrc md5 f4ebee055cf02efeed5743f0df01a95b =====
-- repo files defining this name: 419_cashier_license_gate.sql, 612_cashier_platform_owner_exemption.sql
CREATE OR REPLACE FUNCTION public.cashier_license_check(p_merchant_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 419 v2 (review #128): entitlement is an explicit ELIGIBILITY predicate
  -- over the merchant's licenses, never a status rank. Eligible:
  --   issued/active within expiry+grace (NULL expires_at = lifetime), or
  --   expired-but-inside-grace (validate's grace_until contract).
  -- 'expired' with a future/NULL expires_at is inconsistent data: it fails
  -- closed because the expired branch requires expires_at <= now().
  -- A suspended row does NOT block a merchant holding another eligible
  -- license; a merchant with only suspended/past-grace rows is denied.
  -- Security reviewer (LOW): no status oracle for arbitrary signed-in
  -- users - owner or scoped admin only; service_role calls carry no uid
  -- and pass through.
  IF auth.uid() IS NOT NULL AND NOT public._merchant_owner_or_scoped_admin(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 612: a shop whose owner is a platform-owner user is exempt from cashier
  -- licensing entirely (owner request via WhatsApp 2026-12-02, to be
  -- reconfirmed by owner). Keyed on the shop's owner_user_id, not the
  -- caller; owner-role users only, no widening for admins or merchants.
  IF EXISTS (
    SELECT 1 FROM public.merchants m
    WHERE m.id = p_merchant_id AND public._is_owner_uid(m.owner_user_id)
  ) THEN
    RETURN NULL;
  END IF;
  RETURN (
    SELECT CASE
      WHEN EXISTS (
        SELECT 1 FROM public.cashier_licenses l
        WHERE l.merchant_id = p_merchant_id AND (
          (l.status IN ('issued','active')
           AND (l.expires_at IS NULL
                OR l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()))
          OR (l.status = 'expired'
              AND l.expires_at IS NOT NULL
              AND l.expires_at <= now()
              AND l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()))
      ) THEN NULL
      WHEN NOT EXISTS (SELECT 1 FROM public.cashier_licenses l WHERE l.merchant_id = p_merchant_id)
        THEN 'LICENSE_REQUIRED'
      WHEN EXISTS (SELECT 1 FROM public.cashier_licenses l WHERE l.merchant_id = p_merchant_id AND l.status = 'suspended')
        THEN 'LICENSE_SUSPENDED'
      ELSE 'LICENSE_EXPIRED'
    END
  );
END;
$function$


-- ===== cashier_license_validate(p_license_key text, p_device_id text) | prosrc md5 269bb7626342c4cf1247cf8ea59187fd =====
-- repo files defining this name: 340_cashier_core.sql, 361_lab_f06_f07_f08_regional_isolation.sql, 378_cashier_pro_enforcement.sql, 454_cashier_short_license_keys.sql
CREATE OR REPLACE FUNCTION public.cashier_license_validate(p_license_key text, p_device_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_norm text;
  v_l record;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  v_norm := public._cashier_normalize_key(p_license_key);
  SELECT * INTO v_l FROM public.cashier_licenses
   WHERE short_code = v_norm OR license_key = v_norm
   ORDER BY (short_code = v_norm) DESC LIMIT 1 FOR UPDATE;
  -- Throttle applies ONLY to the failure branches. Already throttled: answer
  -- TOO_MANY_ATTEMPTS and record nothing new. Otherwise record and answer the
  -- usual reason. A key the caller owns never reaches this code.
  IF NOT FOUND THEN
    IF public._cashier_key_throttled(v_uid) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'TOO_MANY_ATTEMPTS');
    END IF;
    PERFORM public._cashier_key_fail(v_uid);
    RETURN jsonb_build_object('ok', false, 'reason', 'UNKNOWN_KEY');
  END IF;
  IF NOT public._merchant_owner_or_scoped_admin(v_l.merchant_id) THEN
    IF public._cashier_key_throttled(v_uid) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'TOO_MANY_ATTEMPTS');
    END IF;
    PERFORM public._cashier_key_fail(v_uid);
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_AUTHORIZED');
  END IF;
  IF v_l.status = 'suspended' THEN RETURN jsonb_build_object('ok', false, 'reason', 'SUSPENDED'); END IF;
  IF v_l.device_id IS NULL AND p_device_id IS NOT NULL THEN
    UPDATE public.cashier_licenses
       SET status = 'active', activated_at = COALESCE(activated_at, now()),
           device_id = p_device_id, updated_at = now()
     WHERE id = v_l.id;
    INSERT INTO public.cashier_license_events (license_id, kind, detail)
    VALUES (v_l.id, 'activated', jsonb_build_object('device_id', p_device_id));
  ELSIF p_device_id IS NOT NULL AND v_l.device_id <> p_device_id THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'BOUND_TO_OTHER_DEVICE');
  END IF;
  IF v_l.expires_at IS NOT NULL AND v_l.expires_at < now() THEN
    UPDATE public.cashier_licenses SET status = 'expired', updated_at = now() WHERE id = v_l.id;
    RETURN jsonb_build_object('ok', false, 'reason', 'EXPIRED',
      'grace_until', v_l.expires_at + (v_l.grace_days || ' days')::interval);
  END IF;
  RETURN jsonb_build_object('ok', true, 'plan', v_l.plan, 'pro', v_l.pro, 'status', 'active',
    'expires_at', v_l.expires_at, 'merchant_id', v_l.merchant_id);
END;
$function$


-- ===== cashier_set_reorder_level(p_merchant_id uuid, p_product_id uuid, p_level integer) | prosrc md5 80b46780c63aa3bf87332adbe8fd839b =====
-- repo files defining this name: 343_cashier_pro.sql, 361_lab_f06_f07_f08_regional_isolation.sql
CREATE OR REPLACE FUNCTION public.cashier_set_reorder_level(p_merchant_id uuid, p_product_id uuid, p_level integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  UPDATE public.products SET reorder_level = p_level, updated_at = now()
   WHERE id = p_product_id AND merchant_id = p_merchant_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Product not found'; END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$


-- ===== cashier_shortage_list(p_merchant_id uuid, p_default_level integer) | prosrc md5 5f1548d4db39d7ba70c1097c1b0d7e9d =====
-- repo files defining this name: 343_cashier_pro.sql, 361_lab_f06_f07_f08_regional_isolation.sql, 378_cashier_pro_enforcement.sql
CREATE OR REPLACE FUNCTION public.cashier_shortage_list(p_merchant_id uuid, p_default_level integer DEFAULT 3)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF NOT public._cashier_has_pro(p_merchant_id) THEN
    RAISE EXCEPTION 'PRO_REQUIRED';
  END IF;
  RETURN jsonb_build_object(
    'ok', true,
    'items', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id', p.id, 'name', p.name, 'name_ar', p.name_ar, 'barcode', p.barcode,
               'stock', p.stock_quantity,
               'reorder_level', COALESCE(p.reorder_level, p_default_level))
               ORDER BY p.stock_quantity ASC, p.name), '[]'::jsonb)
             FROM public.products p
             WHERE p.merchant_id = p_merchant_id AND p.is_available
               AND p.stock_quantity <= COALESCE(p.reorder_level, p_default_level)));
END;
$function$


-- ===== cashier_sync_pull(p_merchant_id uuid, p_since timestamp with time zone) | prosrc md5 9eaddd7d9a51a42db2d6af522c54ee0c =====
-- repo files defining this name: 340_cashier_core.sql, 343_cashier_pro.sql, 361_lab_f06_f07_f08_regional_isolation.sql, 858_cashier_pull_available_only.sql, 865_incremental_pull.sql, 900_incremental_pull_cursor_cap.sql, 903_incremental_pull_one_snapshot.sql
CREATE OR REPLACE FUNCTION public.cashier_sync_pull(p_merchant_id uuid, p_since timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  RETURN jsonb_build_object(
    'ok', true,
    'server_time', now(),
    'products', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', p.id, 'name', p.name, 'name_ar', p.name_ar, 'price', p.price,
        'stock', p.stock_quantity, 'reorder_level', p.reorder_level, 'barcode', p.barcode, 'updated_at', p.updated_at)), '[]'::jsonb)
       FROM public.products p
      WHERE p.merchant_id = p_merchant_id
        AND (p_since IS NULL OR p.updated_at > p_since)),
    'customers', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'phone', c.phone,
        'balance', COALESCE((SELECT sum(CASE WHEN l.kind='charge' THEN l.amount ELSE -l.amount END)
                              FROM public.pos_debt_ledger l WHERE l.customer_id = c.id), 0))), '[]'::jsonb)
       FROM public.pos_customers c WHERE c.merchant_id = p_merchant_id AND c.is_active),
    'open_shift', (SELECT jsonb_build_object('id', s.id, 'opened_at', s.opened_at, 'opening_float', s.opening_float)
       FROM public.pos_shifts s WHERE s.merchant_id = p_merchant_id AND s.closed_at IS NULL
       ORDER BY s.opened_at DESC LIMIT 1)
  );
END;
$function$


-- ===== complete_delivery(p_ride_id uuid, p_driver_id uuid, p_proof_url text, p_final_distance numeric, p_recipient_otp text) | prosrc md5 545622443a008e53e4525c9bd0edbdce =====
-- repo files defining this name: 000_baseline.sql, 533_merchant_commission_wallet.sql, 614_driver_operational_gates.sql
CREATE OR REPLACE FUNCTION public.complete_delivery(p_ride_id uuid, p_driver_id uuid, p_proof_url text DEFAULT NULL::text, p_final_distance numeric DEFAULT NULL::numeric, p_recipient_otp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.rides%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM public.drivers WHERE id=p_driver_id AND user_id=auth.uid()) THEN
   RETURN jsonb_build_object('success',false,'reason','forbidden');
 END IF;
 -- 614: a suspended or deactivated captain cannot finish or earn.
 IF NOT public._driver_operational(p_driver_id) THEN
   RETURN jsonb_build_object('success',false,'reason','driver_not_operational');
 END IF;
 SELECT * INTO r FROM public.rides WHERE id=p_ride_id FOR UPDATE;
 IF NOT FOUND OR r.driver_id IS DISTINCT FROM p_driver_id THEN
   RETURN jsonb_build_object('success',false,'reason','not_your_delivery');
 END IF;
 IF r.service_type='ride' OR r.status IS DISTINCT FROM 'inTrip' THEN
   RETURN jsonb_build_object('success',false,'reason','invalid_transition');
 END IF;
 IF NOT public._verify_delivery_handoff(p_ride_id,'dropoff',p_recipient_otp) THEN
   RETURN jsonb_build_object('success',false,'reason','INVALID_OR_LOCKED_RECIPIENT_CODE');
 END IF;
 UPDATE public.rides SET status='completed',completed_at=now(),delivered_at=now(),
   delivery_proof_url=COALESCE(p_proof_url,delivery_proof_url) WHERE id=p_ride_id;
 UPDATE public.driver_locations SET ride_id=NULL WHERE driver_id=p_driver_id AND ride_id=p_ride_id;
 INSERT INTO public.trip_events(ride_id,event_type,actor) VALUES(p_ride_id,'delivered','driver');
 PERFORM public._record_delivery_earnings(p_ride_id);
  -- 749: the no-scan penalty follows the delivery, not the code entry: a
  -- captain who closes with a photo pays it too (see _749_no_scan_penalty).
  PERFORM public._749_no_scan_penalty_for_ride(p_ride_id);
 RETURN jsonb_build_object('success',true,'ride_id',p_ride_id,'fare',r.fare);
END; $function$


-- ===== complete_delivery_no_code(p_ride_id uuid, p_driver_id uuid, p_photo_path text, p_reason text, p_final_distance numeric) | prosrc md5 9c7258e346a330304ae72a3a7aa0166c =====
-- repo files defining this name: 531_delivery_proof_fallback.sql, 614_driver_operational_gates.sql
CREATE OR REPLACE FUNCTION public.complete_delivery_no_code(p_ride_id uuid, p_driver_id uuid, p_photo_path text, p_reason text, p_final_distance numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.rides%ROWTYPE; v_reason text := btrim(COALESCE(p_reason, ''));
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers WHERE id = p_driver_id AND user_id = auth.uid()) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  -- 614: a suspended or deactivated captain cannot finish or earn.
  IF NOT public._driver_operational(p_driver_id) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_operational');
  END IF;
  IF char_length(v_reason) < 3 OR char_length(v_reason) > 300 THEN
    RETURN jsonb_build_object('success', false, 'reason', 'REASON_REQUIRED');
  END IF;
  -- Photo must sit in this ride's folder, under this captain's uid segment.
  IF p_photo_path IS NULL
     OR p_photo_path !~ ('^' || p_ride_id::text || '/' || auth.uid()::text || '/[A-Za-z0-9._-]+$') THEN
    RETURN jsonb_build_object('success', false, 'reason', 'PHOTO_REQUIRED');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM storage.objects
                  WHERE bucket_id = 'delivery-proofs' AND name = p_photo_path) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'PHOTO_NOT_UPLOADED');
  END IF;
  SELECT * INTO r FROM public.rides WHERE id = p_ride_id FOR UPDATE;
  IF NOT FOUND OR r.driver_id IS DISTINCT FROM p_driver_id THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_your_delivery');
  END IF;
  IF r.service_type IS NULL OR r.service_type = 'ride' OR r.status IS DISTINCT FROM 'inTrip' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_transition');
  END IF;
  UPDATE public.rides
     SET status = 'completed', completed_at = now(), delivered_at = now(),
         delivery_proof_url = p_photo_path,
         proof_method = 'photo_no_code', no_code_reason = v_reason
   WHERE id = p_ride_id;
  UPDATE public.driver_locations SET ride_id = NULL
   WHERE driver_id = p_driver_id AND ride_id = p_ride_id;
  INSERT INTO public.trip_events(ride_id, event_type, actor)
  VALUES (p_ride_id, 'delivered_no_code', 'driver');
  PERFORM public._record_delivery_earnings(p_ride_id);
  -- 749: the no-scan penalty follows the delivery, not the code entry: a
  -- captain who closes with a photo pays it too (see _749_no_scan_penalty).
  PERFORM public._749_no_scan_penalty_for_ride(p_ride_id);
  RETURN jsonb_build_object('success', true, 'ride_id', p_ride_id, 'fare', r.fare, 'flagged', true);
END;
$function$


-- ===== consume_whatsapp_reset_challenge(p_phone text, p_challenge uuid) | prosrc md5 93de75661b218b3b2fdfe00694ac4c63 =====
-- repo files defining this name: 387_whatsapp_otp_challenge_and_reset.sql, 388_signup_phone_guard_and_review_fixes.sql
CREATE OR REPLACE FUNCTION public.consume_whatsapp_reset_challenge(p_phone text, p_challenge uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_norm text := public._normalize_egypt_phone(p_phone);
  v_row public.whatsapp_otp_verifications%rowtype;
  v_user_id uuid;
  v_matches int;
begin
  select * into v_row
    from public.whatsapp_otp_verifications
   where phone = v_norm
     and purpose = 'password_reset'
     and challenge = p_challenge
     and verified = true
     and verified_via = 'webhook'
     and consumed_at is null
     and created_at > now() - interval '1 hour'
   order by created_at desc
   limit 1
   for update;

  if v_row.id is null then
    return null;
  end if;

  -- Exactly one account may hold this normalized phone. Zero: nothing to
  -- reset. More than one: ambiguous, refuse (never pick by created_at).
  select count(*) into v_matches
    from public.users
   where public._normalize_egypt_phone(phone) = v_norm;
  if v_matches <> 1 then
    return null;
  end if;

  select id into v_user_id
    from public.users
   where public._normalize_egypt_phone(phone) = v_norm;

  update public.whatsapp_otp_verifications
     set consumed_at = now()
   where id = v_row.id;

  return v_user_id;
end;
$function$


-- ===== create_order(p_merchant_id uuid, p_items jsonb, p_delivery_address text, p_delivery_latitude numeric, p_delivery_longitude numeric, p_payment_method text, p_coupon_code text, p_special_instructions text, p_idempotency_key text, p_checkout_group_id uuid) | prosrc md5 03b69cb0e99febe29df456d6544e476c =====
-- repo files defining this name: 000_baseline.sql, 221_canonical_create_order.sql, 226_create_order_modifier_pricing.sql, 229_create_order_modifier_group_rules.sql, 230_order_lifecycle_guards.sql, 234_shared_pricing_helper.sql, 349_create_order_delivery_zone_check.sql, 350_create_order_zone_check_fixup.sql, 390_checkout_availability_and_order_transitions.sql, 395_delay_apology_platform_credit.sql, 398_working_hours_overnight.sql, 403_integrate_checkout_credit_hours.sql, 415_coupon_usage_race_and_wallet_checkout_guard.sql, 523_admin_write_permissions.sql, 526_busy_for_now_auto_accept.sql
CREATE OR REPLACE FUNCTION public.create_order(p_merchant_id uuid, p_items jsonb, p_delivery_address text DEFAULT NULL::text, p_delivery_latitude numeric DEFAULT NULL::numeric, p_delivery_longitude numeric DEFAULT NULL::numeric, p_payment_method text DEFAULT 'cash'::text, p_coupon_code text DEFAULT NULL::text, p_special_instructions text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_checkout_group_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_status text;
  v_uid uuid := auth.uid();
  v_merchant public.merchants%rowtype;
  v_item jsonb;
  v_product public.products%rowtype;
  v_qty int;
  v_subtotal numeric := 0;
  v_delivery_fee numeric := 0;
  v_discount numeric := 0;
  v_total numeric;
  v_order_id uuid;
  v_coupon jsonb;
  v_coupon_id uuid;
  v_lines jsonb := '[]'::jsonb;
  v_line jsonb;
  v_existing uuid;
  v_stock_touched boolean := false;
  v_unit_price numeric;
  v_modifier_id text;
  v_modifier record;
  v_modifiers jsonb;
  v_selected_groups uuid[];
  v_group record;
  v_max_radius_km numeric;
  v_distance_km numeric;
  v_credit numeric := 0;
  v_group_count int := 0;
  v_group_oldest timestamptz;
  v_group_has_shipping boolean;
  v_group_has_merchant boolean;
  v_group_foreign boolean;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;
  if (select u.account_status from public.users u where u.id = v_uid) in ('suspended', 'banned') then
    raise exception 'ACCOUNT_SUSPENDED';
  end if;

  -- Same set as orders_payment_method_check. NULL is rejected explicitly:
  -- NOT IN over a NULL argument is UNKNOWN, not true, so without the IS NULL
  -- disjunct an explicit NULL would slip past this guard (415 review).
  if p_payment_method is null
     or p_payment_method not in ('cash', 'card', 'wallet', 'instapay', 'vodafone_cash') then
    raise exception 'INVALID_PAYMENT_METHOD';
  end if;

  -- 415 (load-test finding): launch rails are cash on delivery, InstaPay and
  -- Vodafone Cash only (decision provenance in the migration header).
  -- Neither wallet debit nor card charging is built, so wallet and card
  -- orders stayed payment_status 'pending' forever and delivered free.
  -- Reject both outright instead of creating unpaid orders.
  if p_payment_method = 'card' then
    raise exception 'CARD_PAYMENT_NOT_AVAILABLE';
  end if;

  -- 566: a key is mandatory (retry safety)
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'INVALID_IDEMPOTENCY_KEY';
  end if;

  -- F4a: an order without delivery coordinates is undispatchable. No
  -- pickup-only order type exists in create_order, so every order must
  -- carry an address and coordinates.
  if p_delivery_latitude is null or p_delivery_longitude is null
     or p_delivery_address is null or btrim(p_delivery_address) = '' then
    raise exception 'MISSING_DELIVERY_LOCATION';
  end if;

  if p_idempotency_key is not null then
    -- 395 (#89): serialize same-key checkouts BEFORE any pricing, stock
    -- decrement or coupon redemption. A concurrent loser waits here until
    -- the winner commits, then sees the order and replays cleanly, so it
    -- never commits its own stock/coupon side effects.
    perform pg_advisory_xact_lock(hashtext(v_uid::text || ':' || p_idempotency_key));
    select id into v_existing from public.orders
    where user_id = v_uid and idempotency_key = p_idempotency_key;
    if v_existing is not null then
      PERFORM public._assert_idempotency_match(v_existing, p_merchant_id, p_items);
      return jsonb_build_object(
        'ok', true, 'order_id', v_existing, 'idempotent_replay', true
      );
    end if;
  end if;

  select * into v_merchant from public.merchants where id = p_merchant_id;
  if not found then
    raise exception 'MERCHANT_NOT_FOUND';
  end if;

  -- A cached cart is not permission to order from a closed/suspended store.
  if v_merchant.status is distinct from 'active' then
    raise exception 'MERCHANT_UNAVAILABLE';
  end if;
  if v_merchant.is_open is distinct from true
     or public.working_hours_open_at(p_merchant_id) is false then
    raise exception 'MERCHANT_CLOSED';
  end if;
  -- 526: a temporary "busy" pause. Browsing and carts stay; placing an order is
  -- refused until busy_until passes (no job needed, it heals by time).
  if v_merchant.busy_until is not null and v_merchant.busy_until > now() then
    raise exception 'MERCHANT_BUSY' using hint = to_char(v_merchant.busy_until at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  end if;

  -- Reviewer batch 21: reject delivery addresses outside the store's
  -- delivery reach. delivery_zones.radius_km circles are centered on the
  -- merchant's own coordinates (the table carries no separate center). With
  -- no active zones configured, merchant_profiles.max_delivery_radius_km is
  -- the fallback. A merchant with neither used to have no limit at all; 672 makes
  -- platform_settings.default_max_delivery_radius_km the last fallback, so every
  -- merchant with coordinates now has an enforced reach.
  if v_merchant.latitude is not null and v_merchant.longitude is not null
     and p_delivery_latitude is not null and p_delivery_longitude is not null then
    select max(z.radius_km) into v_max_radius_km
    from public.delivery_zones z
    where z.merchant_id = p_merchant_id and z.is_active;
    if v_max_radius_km is null then
      select mp.max_delivery_radius_km into v_max_radius_km
      from public.merchant_profiles mp
      where mp.merchant_id = p_merchant_id and mp.is_active;
    end if;
    -- 672: platform-wide fallback. A merchant that declares no reach of its own
    -- is bounded by platform_settings.default_max_delivery_radius_km instead of
    -- being unbounded, and the check below therefore always runs.
    if v_max_radius_km is null then
      select coalesce(s.default_max_delivery_radius_km, 15) into v_max_radius_km
      from public.platform_settings s where s.id = 'default';
    end if;
    v_max_radius_km := coalesce(v_max_radius_km, 15);
    if v_max_radius_km is not null then
      v_distance_km := 6371.0 * 2.0 * asin(sqrt(
        pow(sin(radians((p_delivery_latitude - v_merchant.latitude)::double precision / 2.0)), 2.0) +
        cos(radians(v_merchant.latitude::double precision)) *
        cos(radians(p_delivery_latitude::double precision)) *
        pow(sin(radians((p_delivery_longitude - v_merchant.longitude)::double precision / 2.0)), 2.0)
      ));
      if v_distance_km > v_max_radius_km then
        raise exception 'DELIVERY_OUT_OF_ZONE';
      end if;
    end if;
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'EMPTY_CART';
  end if;
  if jsonb_array_length(p_items) > 100 then
    raise exception 'TOO_MANY_ITEMS';
  end if;

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_line := public._price_order_line(p_merchant_id, v_item, true);
    v_stock_touched := v_stock_touched or (v_line->>'stock_decremented')::boolean;
    v_subtotal := v_subtotal + (v_line->>'total_price')::numeric;
    v_lines := v_lines || (v_line - 'stock_decremented' - 'name' - 'name_ar');
  end loop;

  v_delivery_fee := coalesce(v_merchant.delivery_fee, 0);

  if p_checkout_group_id is not null then
    if not public.feature_enabled('multi_store_cart') then
      raise exception 'FEATURE_DISABLED';
    end if;
    perform pg_advisory_xact_lock(hashtext('checkout_group:' || p_checkout_group_id::text));
    if v_merchant.fulfillment_type is distinct from 'delivery' then
      raise exception 'MIXED_FULFILLMENT';
    end if;
    select count(*),
           min(o.created_at),
           coalesce(bool_or(m2.fulfillment_type is distinct from 'delivery'), false),
           coalesce(bool_or(o.merchant_id = p_merchant_id), false),
           coalesce(bool_or(o.user_id is distinct from v_uid), false)
      into v_group_count, v_group_oldest, v_group_has_shipping,
           v_group_has_merchant, v_group_foreign
      from public.orders o
      join public.merchants m2 on m2.id = o.merchant_id
     where o.checkout_group_id = p_checkout_group_id;
    if v_group_foreign then
      raise exception 'CHECKOUT_GROUP_FORBIDDEN';
    end if;
    if v_group_oldest is not null
       and v_group_oldest < now() - interval '30 minutes' then
      raise exception 'CHECKOUT_GROUP_EXPIRED';
    end if;
    if v_group_has_shipping then
      raise exception 'MIXED_FULFILLMENT';
    end if;
    if v_group_has_merchant then
      raise exception 'MERCHANT_ALREADY_IN_GROUP';
    end if;
    if v_group_count > 0 then
      v_delivery_fee := v_delivery_fee + 5;
    end if;
  end if;

  if v_merchant.min_order is not null and v_subtotal < v_merchant.min_order then
    raise exception 'BELOW_MIN_ORDER %', v_merchant.min_order;
  end if;

  if p_coupon_code is not null and btrim(p_coupon_code) <> '' then
    v_coupon := public.redeem_coupon(p_coupon_code, v_uid);
    if not (v_coupon->>'success')::boolean then
      raise exception 'COUPON_%', upper(v_coupon->>'reason');
    end if;
    if (v_coupon->>'merchant_id') is not null
       and (v_coupon->>'merchant_id')::uuid <> p_merchant_id then
      raise exception 'COUPON_WRONG_MERCHANT';
    end if;
    if (v_coupon->>'minimum_order') is not null
       and v_subtotal < (v_coupon->>'minimum_order')::numeric then
      raise exception 'COUPON_MIN_ORDER_NOT_MET';
    end if;
    v_coupon_id := (v_coupon->>'coupon_id')::uuid;
    if v_coupon->>'discount_type' = 'percentage' then
      v_discount := round(v_subtotal * (v_coupon->'discount_value')::numeric / 100.0, 2);
    else
      v_discount := (v_coupon->>'discount_value')::numeric;
    end if;
    if (v_coupon->>'maximum_discount') is not null then
      v_discount := least(v_discount, (v_coupon->>'maximum_discount')::numeric);
    end if;
    v_discount := least(v_discount, v_subtotal);
  end if;

  v_total := v_subtotal + v_delivery_fee - v_discount;
  if v_total < 0 then
    v_total := 0;
  end if;

  -- 395: a same-key twin that loses the check-then-insert race blocks on
  -- idx_orders_idempotency_key until the winner commits, then raises
  -- unique_violation; convert it into the same clean replay the sequential
  -- path returns instead of an error.
  begin
    insert into public.orders (
      user_id, merchant_id, merchant_name, status, payment_status,
      payment_method, subtotal, delivery_fee, discount, tax, total_amount,
      coupon_id, delivery_address, delivery_latitude, delivery_longitude,
      special_instructions, items, idempotency_key, dispatch_status,
      stock_decremented, checkout_group_id
    ) values (
      v_uid, p_merchant_id, v_merchant.name, 'pending', 'pending',
      p_payment_method, v_subtotal, v_delivery_fee, v_discount, 0, v_total,
      v_coupon_id, p_delivery_address, p_delivery_latitude, p_delivery_longitude,
      left(p_special_instructions, 500), v_lines, p_idempotency_key, 'PENDING_DISPATCH',
      v_stock_touched, p_checkout_group_id
    )
    returning id into v_order_id;
  exception
    when unique_violation then
      if p_idempotency_key is null then
        raise;
      end if;
      select id into v_existing from public.orders
      where user_id = v_uid and idempotency_key = p_idempotency_key;
      if v_existing is null then
        raise;
      end if;
      PERFORM public._assert_idempotency_match(v_existing, p_merchant_id, p_items);
      return jsonb_build_object(
        'ok', true, 'order_id', v_existing, 'idempotent_replay', true
      );
  end;

  insert into public.order_items (order_id, product_id, product_name, quantity, unit_price, total_price, modifiers)
  select v_order_id,
         (l->>'product_id')::uuid,
         l->>'product_name',
         (l->>'quantity')::int,
         (l->>'unit_price')::numeric,
         (l->>'total_price')::numeric,
         coalesce(l->'modifiers', '[]'::jsonb)
  from jsonb_array_elements(v_lines) l;

  -- 395: the delay-apology gift is spendable here as platform credit. The
  -- server recomputes the amount due; the credit covers up to that amount,
  -- never more than the gift balance, never below zero. The credit ledger
  -- and audit rows are written inside _platform_credit_spend under the
  -- credit-account row lock, so concurrent checkouts cannot double-spend.
  v_credit := public._platform_credit_spend(v_uid, v_order_id, v_total);
  if v_credit > 0 then
    update public.orders
       set total_amount = total_amount - v_credit,
           platform_credit_applied = v_credit,
           updated_at = now()
     where id = v_order_id;
    v_total := v_total - v_credit;
  end if;

  -- 623: wallet orders are debited here, after the platform credit has been
  -- spent and the total updated, so the amount charged is what the customer
  -- actually owes. wallet_pay takes the wallet row lock and writes the ledger
  -- row under 410's guard; a short balance raises, which rolls back the whole
  -- order - no order row, no stock decrement, no coupon redemption, no credit
  -- spend - so a failed wallet checkout leaves nothing behind. A credit that
  -- covers the whole order leaves nothing to charge; the order is still paid.
  if p_payment_method = 'wallet' then
    if v_total > 0 then
      insert into public.wallets (user_id, balance, currency)
           values (v_uid, 0, 'EGP')
      on conflict (user_id) do nothing;
      if coalesce((select (public.wallet_pay(
            v_total, 'Order payment', 'order', v_order_id::text)) ->> 'ok')::boolean, false) is not true then
        raise exception 'INSUFFICIENT_WALLET_BALANCE';
      end if;
    end if;
    update public.orders
       set payment_status = 'paid',
           updated_at = now()
     where id = v_order_id;
  end if;

  -- 526: auto-accept, cash orders only. The server honours restaurant_settings.auto_accept_orders
  -- for cash: a transfer, wallet or card order needs the merchant to confirm receipt, so it
  -- stays pending. The order moves pending -> confirmed through the same status write a merchant
  -- uses by hand (notify and settlement triggers run as for a manual accept). The
  -- merchant is already known to be active and open here.
  v_status := 'pending';
  if p_payment_method = 'cash'
     and exists (select 1 from public.restaurant_settings rs
                  where rs.merchant_id = p_merchant_id and rs.auto_accept_orders is true) then
    update public.orders set status = 'confirmed', updated_at = now()
     where id = v_order_id and status = 'pending';
    v_status := 'confirmed';
  end if;

  return jsonb_build_object(
    'ok', true,
    'order_id', v_order_id,
    'subtotal', v_subtotal,
    'delivery_fee', v_delivery_fee,
    'discount', v_discount,
    'platform_credit_applied', v_credit,
    'total_amount', v_total,
    'status', v_status,
    'idempotent_replay', false
  );
end;
$function$


-- ===== customer_submit_order_payment(p_order_id uuid, p_kind text, p_amount numeric, p_method text, p_transfer_reference text, p_proof_path text, p_idempotency_key text, p_account_id uuid) | prosrc md5 80e8fa844f9ee70fef4b4321b9de3adb =====
-- repo files defining this name: 486_order_payments.sql, 487_payments_followups.sql
CREATE OR REPLACE FUNCTION public.customer_submit_order_payment(p_order_id uuid, p_kind text, p_amount numeric, p_method text, p_transfer_reference text DEFAULT NULL::text, p_proof_path text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_account_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_dep numeric;
  v_conf numeric;
  v_pend numeric;
  v_conf_dep numeric;
  v_pend_dep numeric;
  v_id uuid;
  v_acc public.merchant_payment_accounts%rowtype;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF p_kind NOT IN ('deposit','balance') THEN RAISE EXCEPTION 'BAD_KIND'; END IF;
  IF p_method NOT IN ('instapay','vodafone_cash','bank_transfer') THEN RAISE EXCEPTION 'METHOD_NOT_SUPPORTED'; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RAISE EXCEPTION 'BAD_AMOUNT'; END IF;
  p_amount := round(p_amount, 2);
  IF p_proof_path IS NOT NULL AND p_proof_path <> ''
     AND split_part(p_proof_path, '/', 1) IS DISTINCT FROM v_uid::text THEN
    RAISE EXCEPTION 'PROOF_PATH_FORBIDDEN';
  END IF;
  IF p_idempotency_key IS NOT NULL AND p_idempotency_key <> '' THEN
    SELECT id INTO v_id FROM public.order_payments WHERE created_by = v_uid AND idempotency_key = p_idempotency_key;
    IF FOUND THEN RETURN jsonb_build_object('ok', true, 'id', v_id, 'code', 'ALREADY_EXISTS'); END IF;
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.user_id IS DISTINCT FROM v_uid THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.status = 'cancelled' THEN RAISE EXCEPTION 'ORDER_CLOSED'; END IF;
  IF p_account_id IS NOT NULL THEN
    SELECT * INTO v_acc FROM public.merchant_payment_accounts
     WHERE id = p_account_id AND merchant_id = v_order.merchant_id AND is_active;
    IF NOT FOUND OR v_acc.method IS DISTINCT FROM p_method THEN RAISE EXCEPTION 'ACCOUNT_NOT_FOUND'; END IF;
  END IF;
  SELECT coalesce(sum(amount) FILTER (WHERE status = 'confirmed'), 0),
         coalesce(sum(amount) FILTER (WHERE status = 'pending'), 0),
         coalesce(sum(amount) FILTER (WHERE status = 'confirmed' AND kind = 'deposit'), 0),
         coalesce(sum(amount) FILTER (WHERE status = 'pending' AND kind = 'deposit'), 0)
    INTO v_conf, v_pend, v_conf_dep, v_pend_dep
    FROM public.order_payments WHERE order_id = p_order_id;
  IF p_kind = 'deposit' THEN
    SELECT amount INTO v_dep FROM public.order_deposit_terms WHERE order_id = p_order_id;
    IF v_dep IS NULL THEN RAISE EXCEPTION 'NO_DEPOSIT_SET'; END IF;
    IF p_amount > v_dep - v_conf_dep - v_pend_dep THEN RAISE EXCEPTION 'EXCEEDS_DEPOSIT'; END IF;
  END IF;
  IF p_amount > v_order.total_amount - v_conf - v_pend THEN RAISE EXCEPTION 'EXCEEDS_OUTSTANDING'; END IF;
  BEGIN -- 567: duplicate-key replay
  INSERT INTO public.order_payments(order_id, kind, amount, method, account_id, transfer_reference, proof_path, created_by, idempotency_key)
  VALUES (p_order_id, p_kind, p_amount, p_method, p_account_id, nullif(btrim(p_transfer_reference), ''), nullif(p_proof_path, ''), v_uid, nullif(p_idempotency_key, ''))
  RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    IF p_idempotency_key IS NOT NULL AND p_idempotency_key <> '' THEN
      SELECT id INTO v_id FROM public.order_payments
       WHERE created_by = v_uid AND idempotency_key = p_idempotency_key;
      IF FOUND THEN
        RETURN jsonb_build_object('ok', true, 'id', v_id, 'code', 'ALREADY_EXISTS');
      END IF;
    END IF;
    RAISE;
  END;
  PERFORM public._order_payment_notify((SELECT m.owner_user_id FROM public.merchants m WHERE m.id = v_order.merchant_id),
    'دفعة جديدة محتاجة تأكيد 💰',
    'العميل بلّغ عن تحويل ' || p_amount::text || ' جنيه. راجعه وأكد الاستلام.',
    p_order_id, 'payment_reported', 'order-pay-new-' || v_id::text, false);
  RETURN jsonb_build_object('ok', true, 'id', v_id, 'status', 'pending');
END;
$function$


-- ===== delivery_handoff_code(p_stage text, p_ride_id uuid, p_order_id uuid) | prosrc md5 39805329cd563367ce1186ebc0cbadce =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public.delivery_handoff_code(p_stage text, p_ride_id uuid DEFAULT NULL::uuid, p_order_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r rides%ROWTYPE; c delivery_handoff_challenges%ROWTYPE;
BEGIN
 SELECT * INTO r FROM rides WHERE (p_ride_id IS NOT NULL AND id=p_ride_id) OR (p_order_id IS NOT NULL AND order_id=p_order_id) ORDER BY created_at DESC LIMIT 1;
 IF NOT FOUND OR auth.uid() IS NULL OR p_stage NOT IN ('pickup','dropoff') THEN RETURN jsonb_build_object('ok',false,'reason','HANDOFF_UNAVAILABLE'); END IF;
 -- Merchant hands goods over at pickup; the customer/recipient controls dropoff.
 IF (p_stage='pickup' AND NOT ((r.merchant_id IS NOT NULL AND _merchant_owner_or_scoped_admin(r.merchant_id)) OR (r.merchant_id IS NULL AND r.rider_id=auth.uid())))
    OR (p_stage='dropoff' AND r.rider_id IS DISTINCT FROM auth.uid())
    OR EXISTS(SELECT 1 FROM drivers WHERE id=r.driver_id AND user_id=auth.uid()) THEN
   RETURN jsonb_build_object('ok',false,'reason','FORBIDDEN');
 END IF;
 IF r.status NOT IN ('matched','arrived','inTrip') THEN RETURN jsonb_build_object('ok',false,'reason','HANDOFF_UNAVAILABLE'); END IF;
 SELECT * INTO c FROM delivery_handoff_challenges WHERE ride_id=r.id AND stage=p_stage FOR UPDATE;
 IF NOT FOUND OR c.verified_at IS NOT NULL THEN RETURN jsonb_build_object('ok',false,'reason','HANDOFF_UNAVAILABLE'); END IF;
 IF c.expires_at<=now() THEN
  UPDATE delivery_handoff_challenges SET code=public._new_delivery_handoff_code(),expires_at=now()+interval '24 hours',attempts=0,locked_until=NULL WHERE ride_id=r.id AND stage=p_stage RETURNING * INTO c;
 END IF;
 RETURN jsonb_build_object('ok',true,'code',c.code,'stage',p_stage,'locked_until',c.locked_until);
END; $function$


-- ===== dispatch_delivery(p_ride_id uuid, p_radius_km numeric, p_limit integer) | prosrc md5 2be7498c904450736a752fd0aa108ff4 =====
-- repo files defining this name: 000_baseline.sql, 361_lab_f06_f07_f08_regional_isolation.sql
CREATE OR REPLACE FUNCTION public.dispatch_delivery(p_ride_id uuid, p_radius_km numeric DEFAULT 10, p_limit integer DEFAULT 5)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ride RECORD;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_ride FROM public.rides WHERE id = p_ride_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'ride_not_found');
  END IF;
  IF NOT (COALESCE(v_ride.rider_id = auth.uid(),false)
      OR (v_ride.merchant_id IS NOT NULL AND public._merchant_owner_or_scoped_admin(v_ride.merchant_id))
      OR (v_ride.merchant_id IS NULL AND public._is_country_admin_uid(auth.uid()))) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'FORBIDDEN');
  END IF;
  RETURN public._dispatch_delivery_internal(p_ride_id, p_radius_km, p_limit);
END;
$function$


-- ===== driver_confirm_settlement(p_obligation_id uuid, p_code text) | prosrc md5 34f60a282eed91b7c47a0429056ccf49 =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public.driver_confirm_settlement(p_obligation_id uuid, p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ob public.driver_obligations%ROWTYPE;
BEGIN
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.drivers d WHERE d.id = v_ob.driver_id AND d.user_id = auth.uid()
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_ob.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_ob.settlement_locked_until IS NOT NULL AND v_ob.settlement_locked_until > now() THEN -- 570
    RETURN jsonb_build_object('ok', false, 'code', 'LOCKED', 'locked_until', v_ob.settlement_locked_until);
  END IF;
  IF v_ob.settlement_code IS NULL OR v_ob.settlement_code IS DISTINCT FROM btrim(COALESCE(p_code, '')) THEN
    UPDATE public.driver_obligations
       SET settlement_attempts = settlement_attempts + 1,
           settlement_locked_until = CASE WHEN settlement_attempts + 1 >= 5
                                          THEN now() + interval '10 minutes' ELSE NULL END,
           updated_at = now()
     WHERE id = p_obligation_id;
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CODE');
  END IF;
  UPDATE public.driver_obligations
     SET status = 'settled', settled_at = now(), settled_via = 'admin_code',
         settlement_code = NULL, updated_at = now()
   WHERE id = p_obligation_id;
  RETURN jsonb_build_object('ok', true);
END;
$function$


-- ===== driver_dashboard_stats(p_driver_id uuid) | prosrc md5 ddb12ef98f88a6397a031e6b0c3c5c25 =====
-- repo files defining this name: 000_baseline.sql, 225_driver_stats_ledger_truth.sql, 231_driver_stats_cairo_timezone.sql
CREATE OR REPLACE FUNCTION public.driver_dashboard_stats(p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner UUID;
  v_today_rides INTEGER;
  v_today_earnings DECIMAL(10,2);
  v_week_earnings DECIMAL(10,2);
  v_balance DECIMAL(10,2);
  v_pending_withdrawals DECIMAL(10,2);
  v_total_trips INTEGER;
  v_rating DECIMAL(3,2);
  v_acceptance NUMERIC;
BEGIN
  -- 749: the same gate as get_driver_wallet_detail and get_driver_performance.
  -- The ownership decision is the read itself, and the platform owner passes
  -- like he does on those two readers: the owner account holds every
  -- permission, so the captain's own stats are not an exception.
  IF NOT (EXISTS (
        SELECT 1 FROM public.drivers d
         WHERE d.id = p_driver_id AND d.user_id = auth.uid()
      ) OR public._is_owner_uid(auth.uid())) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;

  SELECT COUNT(*) INTO v_today_rides FROM rides
    WHERE driver_id = p_driver_id AND status = 'completed'
      AND completed_at >= date_trunc('day', NOW() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo';

  SELECT COALESCE(SUM(amount), 0) INTO v_today_earnings FROM driver_earnings
    WHERE driver_id = p_driver_id AND type IN ('trip','bonus','tip')
      AND created_at >= date_trunc('day', NOW() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo';

  SELECT COALESCE(SUM(amount), 0) INTO v_week_earnings FROM driver_earnings
    WHERE driver_id = p_driver_id AND type IN ('trip','bonus','tip')
      AND created_at >= date_trunc('week', NOW() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo';

  -- Ledger truth: completed rides and the full driver_earnings sum
  -- (trip credits minus withdrawals), not the stale denormalized counters.
  SELECT COUNT(*) INTO v_total_trips FROM rides
    WHERE driver_id = p_driver_id AND status = 'completed';

  v_balance := public._driver_withdrawable_balance(p_driver_id);

  SELECT COALESCE(rating, 0) INTO v_rating FROM drivers WHERE id = p_driver_id;

  SELECT COALESCE(SUM(amount), 0) INTO v_pending_withdrawals FROM withdrawal_requests
    WHERE driver_id = p_driver_id AND status IN ('pending','approved');

  SELECT CASE WHEN COUNT(*) = 0 THEN 100
              ELSE ROUND(100.0 * COUNT(*) FILTER (WHERE status = 'accepted') / COUNT(*), 0)
         END INTO v_acceptance
    FROM ride_requests WHERE driver_id = p_driver_id
      AND status IN ('accepted','rejected','expired');

  RETURN jsonb_build_object(
    'success', true,
    'today_rides', v_today_rides,
    'today_earnings', v_today_earnings,
    'week_earnings', v_week_earnings,
    'balance', v_balance,
    'pending_withdrawals', v_pending_withdrawals,
    'total_trips', v_total_trips,
    'rating', v_rating,
    'acceptance_rate', v_acceptance
  );
END;
$function$


-- ===== get_driver_performance(p_driver_id uuid) | prosrc md5 6ec5823c54f5dd36c41550afb039bbc8 =====
-- repo files defining this name: 000_baseline.sql, 225_driver_stats_ledger_truth.sql, 231_driver_stats_cairo_timezone.sql
CREATE OR REPLACE FUNCTION public.get_driver_performance(p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_total_trips INTEGER;
  v_completed_trips INTEGER;
  v_cancelled_by_driver INTEGER;
  v_total_offers INTEGER;
  v_acceptance_count INTEGER;
  v_avg_rating DECIMAL;
  v_today_earnings DECIMAL;
  v_week_earnings DECIMAL;
  v_month_earnings DECIMAL;
  v_balance DECIMAL;
  v_bonus DECIMAL;
  v_incentive DECIMAL;
  v_pending_withdrawals DECIMAL;
BEGIN
  IF NOT (EXISTS (
        SELECT 1 FROM public.drivers d
         WHERE d.id = p_driver_id AND d.user_id = auth.uid()
      ) OR public._is_owner_uid(auth.uid())) THEN
    RETURN jsonb_build_object('error', 'FORBIDDEN');
  END IF;

  -- Ledger truth: completed rides, not the stale drivers.total_trips counter.
  SELECT COUNT(*) INTO v_total_trips
  FROM rides WHERE driver_id = p_driver_id AND status = 'completed';

  v_completed_trips := v_total_trips;

  SELECT COUNT(*) INTO v_cancelled_by_driver
  FROM rides WHERE driver_id = p_driver_id AND status = 'cancelled' AND cancelled_by = 'driver';

  SELECT COUNT(*) INTO v_total_offers
  FROM ride_requests WHERE driver_id = p_driver_id;

  SELECT COUNT(*) INTO v_acceptance_count
  FROM ride_requests WHERE driver_id = p_driver_id AND status = 'accepted';

  SELECT COALESCE(rating, 0) INTO v_avg_rating FROM drivers WHERE id = p_driver_id;

  SELECT COALESCE(SUM(amount), 0) INTO v_today_earnings
  FROM driver_earnings WHERE driver_id = p_driver_id
    AND created_at >= date_trunc('day', NOW() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo';

  SELECT COALESCE(SUM(amount), 0) INTO v_week_earnings
  FROM driver_earnings WHERE driver_id = p_driver_id
    AND created_at >= date_trunc('week', NOW() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo';

  SELECT COALESCE(SUM(amount), 0) INTO v_month_earnings
  FROM driver_earnings WHERE driver_id = p_driver_id
    AND created_at >= date_trunc('month', NOW() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo';

  -- Ledger truth, with the cash fare left out: it is already in the
  -- captain's hand (749, _driver_withdrawable_balance), not drivers.earnings_balance.
  v_balance := public._driver_withdrawable_balance(p_driver_id);

  SELECT COALESCE(SUM(amount), 0) INTO v_bonus
  FROM driver_earnings WHERE driver_id = p_driver_id AND type = 'bonus';

  SELECT COALESCE(SUM(amount), 0) INTO v_incentive
  FROM driver_earnings WHERE driver_id = p_driver_id AND type = 'incentive';

  SELECT COALESCE(SUM(amount), 0) INTO v_pending_withdrawals
  FROM withdrawal_requests WHERE driver_id = p_driver_id AND status = 'pending';

  RETURN jsonb_build_object(
    'total_trips', v_total_trips,
    'completed_trips', v_completed_trips,
    'cancelled_trips', v_cancelled_by_driver,
    'rating', v_avg_rating,
    'acceptance_rate', CASE WHEN v_total_offers > 0 THEN ROUND(v_acceptance_count::DECIMAL / v_total_offers * 100, 1) ELSE 100 END,
    'cancellation_rate', CASE WHEN (v_completed_trips + v_cancelled_by_driver) > 0 THEN ROUND(v_cancelled_by_driver::DECIMAL / (v_completed_trips + v_cancelled_by_driver) * 100, 1) ELSE 0 END,
    'today_rides', (SELECT COUNT(*) FROM rides WHERE driver_id = p_driver_id AND status = 'completed' AND completed_at >= date_trunc('day', NOW() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo'),
    'today_earnings', v_today_earnings,
    'week_earnings', v_week_earnings,
    'month_earnings', v_month_earnings,
    'balance', v_balance,
    'bonus_balance', v_bonus,
    'incentive_balance', v_incentive,
    'pending_withdrawals', v_pending_withdrawals,
    'currency', 'EGP'
  );
END;
$function$


-- ===== get_driver_wallet_detail(p_driver_id uuid) | prosrc md5 d577cd30b130002789ad1aa8f8fceecd =====
-- repo files defining this name: 000_baseline.sql, 225_driver_stats_ledger_truth.sql, 231_driver_stats_cairo_timezone.sql
CREATE OR REPLACE FUNCTION public.get_driver_wallet_detail(p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_balance DECIMAL;
  v_bonus DECIMAL;
  v_incentive DECIMAL;
  v_pending_withdrawals DECIMAL;
  v_total_withdrawn DECIMAL;
BEGIN
  IF NOT (EXISTS (
        SELECT 1 FROM public.drivers d
         WHERE d.id = p_driver_id AND d.user_id = auth.uid()
      ) OR public._is_owner_uid(auth.uid())) THEN
    RETURN jsonb_build_object('error', 'FORBIDDEN');
  END IF;

  -- Ledger truth, with the cash fare left out: it is already in the
  -- captain's hand (749, _driver_withdrawable_balance), not drivers.earnings_balance.
  v_balance := public._driver_withdrawable_balance(p_driver_id);

  SELECT COALESCE(SUM(amount), 0) INTO v_bonus
  FROM driver_earnings WHERE driver_id = p_driver_id AND type = 'bonus';

  SELECT COALESCE(SUM(amount), 0) INTO v_incentive
  FROM driver_earnings WHERE driver_id = p_driver_id AND type = 'incentive';

  SELECT COALESCE(SUM(amount), 0) INTO v_pending_withdrawals
  FROM withdrawal_requests WHERE driver_id = p_driver_id AND status = 'pending';

  SELECT COALESCE(SUM(amount), 0) INTO v_total_withdrawn
  FROM withdrawal_requests WHERE driver_id = p_driver_id AND status IN ('approved','paid');

  RETURN jsonb_build_object(
    'balance', COALESCE(v_balance, 0),
    'bonus_balance', v_bonus,
    'incentive_balance', v_incentive,
    'pending_withdrawals', v_pending_withdrawals,
    'total_withdrawn', v_total_withdrawn,
    'currency', 'EGP'
  );
END;
$function$


-- ===== get_member_ops_profile(p_member_id uuid) | prosrc md5 86e43153cdb31c5f752e479a7d549b2a =====
-- repo files defining this name: 000_baseline.sql, 361_lab_f06_f07_f08_regional_isolation.sql
CREATE OR REPLACE FUNCTION public.get_member_ops_profile(p_member_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

DECLARE
  v_uid          uuid := auth.uid();
  v_member_regid uuid;
  v_can_loc      boolean;
  v_can_chat     boolean;
  v_can_docs     boolean;
  v_can_mod      boolean;
  v_exists       boolean;
BEGIN
  IF v_uid IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT region_id INTO v_member_regid
    FROM public.user_region_preferences
   WHERE user_id = p_member_id
   ORDER BY updated_at DESC LIMIT 1;

  -- NULL member region: scope-check against the root region so only the
  -- owner / country-level admins pass the permission gates below.
  v_member_regid := public._ops_scope_region(v_member_regid);

  IF NOT public.has_permission('MEMBER_VIEW', v_member_regid) THEN
    RETURN NULL;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.users WHERE id = p_member_id
  ) INTO v_exists;
  IF NOT v_exists THEN
    RETURN NULL;
  END IF;

  v_can_loc  := public.has_permission('MEMBER_VIEW_LOCATION', v_member_regid);
  v_can_chat := public.has_permission('MEMBER_VIEW_CHAT_HISTORY', v_member_regid);
  v_can_docs := public.has_permission('MEMBER_VIEW_DOCUMENTS', v_member_regid);
  v_can_mod  := public.has_permission('MEMBER_MODERATE', v_member_regid);

  RETURN jsonb_build_object(
    'member', (
      SELECT jsonb_build_object(
        'id', u.id, 'full_name', u.full_name, 'email', u.email, 'phone', u.phone,
        'avatar_url', u.avatar_url, 'username', u.username,
        'role', u.role, 'user_type', u.user_type,
        'account_status', COALESCE(u.account_status, 'active'),
        'verification_status', COALESCE(u.verification_status, 'unverified'),
        'language', u.language, 'is_onboarded', u.is_onboarded,
        'date_of_birth', u.date_of_birth,
        'created_at', u.created_at, 'updated_at', u.updated_at)
        FROM public.users u WHERE u.id = p_member_id
    ),
    'region', (
      SELECT jsonb_build_object(
        'region_id', up.region_id,
        'label', public._region_label_path(up.region_id))
        FROM public.user_region_preferences up
       WHERE up.user_id = p_member_id ORDER BY up.updated_at DESC LIMIT 1
    ),
    'location', CASE WHEN v_can_loc THEN (
      SELECT jsonb_build_object(
        'latitude', l.latitude, 'longitude', l.longitude,
        'accuracy', l.accuracy, 'recorded_at', l.recorded_at,
        'is_moving', l.is_moving)
        FROM public.location_updates l
       WHERE l.user_id = p_member_id
       ORDER BY l.recorded_at DESC LIMIT 1)
      ELSE NULL END,
    'last_seen', (
      SELECT GREATEST(
        (SELECT MAX(recorded_at) FROM public.location_updates lu WHERE lu.user_id = p_member_id),
        (SELECT MAX(last_seen_at) FROM public.notification_tokens nt WHERE nt.user_id = p_member_id))
    ),
    'driver', (
      SELECT jsonb_build_object(
        'id', id, 'vehicle_type', vehicle_type, 'vehicle_plate', vehicle_plate,
        'is_online', is_online, 'is_verified', is_verified,
        'verification_status', verification_status,
        'status', status, 'rating', rating, 'total_deliveries', total_deliveries,
        'total_trips', total_trips, 'earnings_balance', earnings_balance,
        'background_check_status', background_check_status,
        'service_types', service_types)
        FROM public.drivers WHERE user_id = p_member_id
    ),
    'merchants', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id', id, 'name', name, 'type', type, 'status', status,
        'rating', rating, 'total_orders', total_orders,
        'delivery_fee', delivery_fee, 'min_order', min_order,
        'is_featured', is_featured))
        FROM public.merchants WHERE owner_user_id = p_member_id)
    , '[]'::jsonb),
    'providers', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id', id, 'name', name, 'category_type', category_type,
        'is_verified', is_verified, 'is_available', is_available,
        'rating', rating, 'rating_count', rating_count,
        'hourly_rate', hourly_rate, 'fixed_price_min', fixed_price_min,
        'fixed_price_max', fixed_price_max, 'city', city))
        FROM public.service_providers WHERE user_id = p_member_id)
    , '[]'::jsonb),
    'orders', COALESCE((
      SELECT jsonb_agg(j)
        FROM (
          SELECT jsonb_build_object(
            'id', id, 'merchant_id', merchant_id, 'driver_id', driver_id,
            'status', status, 'payment_status', payment_status,
            'total_amount', total_amount, 'created_at', created_at) AS j
          FROM public.orders WHERE user_id = p_member_id
          ORDER BY created_at DESC LIMIT 10) s)
    , '[]'::jsonb),
    'rides', COALESCE((
      SELECT jsonb_agg(j)
        FROM (
          SELECT jsonb_build_object(
            'id', id, 'service_type', service_type, 'status', status,
            'fare', fare, 'driver_rating', driver_rating, 'created_at', created_at) AS j
          FROM public.rides WHERE rider_id = p_member_id
          ORDER BY created_at DESC LIMIT 10) s)
    , '[]'::jsonb),
    'bookings', COALESCE((
      SELECT jsonb_agg(j)
        FROM (
          SELECT jsonb_build_object(
            'id', id, 'category_type', category_type, 'status', status,
            'provider_name', provider_name, 'final_price', final_price,
            'created_at', created_at) AS j
          FROM public.service_bookings WHERE user_id = p_member_id
          ORDER BY created_at DESC LIMIT 10) s)
    , '[]'::jsonb),
    'wallet', (
      SELECT jsonb_build_object(
        'balance', w.balance, 'currency', w.currency,
        'transactions', COALESCE((
          SELECT jsonb_agg(j)
            FROM (
              SELECT jsonb_build_object(
                'id', t.id, 'type', t.type, 'amount', t.amount,
                'reference_type', t.reference_type, 'balance_after', t.balance_after,
                'created_at', t.created_at) AS j
              FROM public.wallet_transactions t WHERE t.wallet_id = w.id
              ORDER BY t.created_at DESC LIMIT 10) s)
        , '[]'::jsonb))
        FROM public.wallets w WHERE w.user_id = p_member_id
    ),
    'financials', (
      SELECT jsonb_build_object(
        'gross_orders', COALESCE(SUM(o.total_amount), 0),
        'orders_count', COUNT(o.id),
        'commission_rate', public.get_commission_rate(u.user_type::text, NULL::text, p_member_id),
        'commission_estimated', ROUND(COALESCE(SUM(o.total_amount), 0)
                                  * COALESCE(public.get_commission_rate(u.user_type::text, NULL::text, p_member_id), 0) / 100.0, 2),
        'commissions', COALESCE((
          SELECT jsonb_agg(j)
            FROM (
              SELECT jsonb_build_object(
                'reference_type', c.reference_type, 'gross_amount', c.gross_amount,
                'commission_rate', c.commission_rate, 'commission_amount', c.commission_amount,
                'net_amount', c.net_amount, 'status', c.status, 'created_at', c.created_at) AS j
              FROM public.platform_commissions c WHERE c.member_id = p_member_id
              ORDER BY c.created_at DESC LIMIT 10) s)
        , '[]'::jsonb))
        FROM public.users u
        LEFT JOIN public.orders o ON o.user_id = u.id
       WHERE u.id = p_member_id
       GROUP BY u.user_type
    ),
    'active_sanctions', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id', id, 'sanction_type', sanction_type, 'reason', reason,
        'amount', amount, 'start_date', start_date, 'end_date', end_date,
        'is_active', is_active, 'issued_by', issued_by, 'created_at', created_at))
        FROM public.sanctions
       WHERE target_user_id = p_member_id AND is_active)
    , '[]'::jsonb),
    'complaints', (
      SELECT jsonb_build_object(
        'filed_count', (SELECT COUNT(*) FROM public.complaints WHERE complainant_id = p_member_id),
        'received_count', (SELECT COUNT(*) FROM public.complaints WHERE respondent_id = p_member_id),
        'related', COALESCE((
          SELECT jsonb_agg(j)
            FROM (
              SELECT jsonb_build_object(
                'id', id, 'complaint_type', complaint_type, 'category', category,
                'status', status, 'priority', priority, 'subject', subject, 'created_at', created_at) AS j
              FROM public.complaints
             WHERE complainant_id = p_member_id OR respondent_id = p_member_id
             ORDER BY created_at DESC LIMIT 10) s)
        , '[]'::jsonb))
    ),
    'support', (
      SELECT jsonb_build_object(
        'rooms_count', (SELECT COUNT(*) FROM public.chat_rooms
                         WHERE p_member_id = ANY(participant_ids)),
        'rooms', COALESCE((
          SELECT jsonb_agg(j)
            FROM (
              SELECT jsonb_build_object(
                'id', id, 'room_type', room_type, 'status', status,
                'priority', priority, 'last_message_at', last_message_at, 'created_at', created_at) AS j
              FROM public.chat_rooms
             WHERE p_member_id = ANY(participant_ids)
             ORDER BY last_message_at DESC NULLS LAST LIMIT 10) s)
        , '[]'::jsonb))
    ),
    'timeline', COALESCE((
      SELECT jsonb_agg(j)
        FROM (
          SELECT jsonb_build_object(
            'id', id, 'event_type', event_type, 'title', title,
            'payload', payload, 'created_at', created_at) AS j
          FROM public.member_events WHERE user_id = p_member_id
          ORDER BY created_at DESC LIMIT 20) s)
    , '[]'::jsonb),
    'permissions', jsonb_build_object(
      'can_view_location',   v_can_loc,
      'can_view_chat',       v_can_chat,
      'can_view_documents',  v_can_docs,
      'can_moderate',        v_can_mod
    )
  );
END;
$function$


-- ===== get_my_app_invitations() | prosrc md5 b79f6e3901277d40d949f106f2c19b46 =====
-- repo files defining this name: 389_approved_app_invitations.sql
CREATE OR REPLACE FUNCTION public.get_my_app_invitations()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object('channels',public._approved_app_channels(auth.uid()));
$function$


-- ===== get_my_financial_summary() | prosrc md5 1c64630beb10b57f7bf0299a1bc9aefd =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public.get_my_financial_summary()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

DECLARE
  v_uid uuid := auth.uid();
  v_balance numeric;
  v_grace jsonb;
  v_rate numeric;
  v_ut text;
  v_pending int;
  v_txns jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT balance INTO v_balance FROM public.wallets WHERE user_id = v_uid;
  v_balance := COALESCE(v_balance, 0);
  v_grace := public.get_my_grace();
  SELECT user_type INTO v_ut FROM public.users WHERE id = v_uid;
  v_rate := public.get_commission_rate(v_ut::text, NULL::text, v_uid);

  SELECT count(*) INTO v_pending FROM public.topup_requests
   WHERE account_id = v_uid AND status = 'pending';

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', id, 'type', type, 'amount', amount, 'description', description,
    'balance_after', balance_after, 'created_at', created_at)), '[]'::jsonb) INTO v_txns
  FROM (
    SELECT * FROM public.wallet_transactions wt
     WHERE wallet_id = (SELECT id FROM public.wallets WHERE user_id = v_uid)
    ORDER BY created_at DESC LIMIT 10
  ) sub;

  RETURN jsonb_build_object(
    'balance', v_balance,
    'grace_limit', (v_grace ->> 'grace_limit')::int,
    'grace_used', (v_grace ->> 'grace_used')::int,
    'grace_remaining', (v_grace ->> 'grace_remaining')::int,
    'commission_rate', v_rate,
    'pending_topups', v_pending,
    'recent_transactions', COALESCE(v_txns, '[]'::jsonb)
  );
END;
$function$


-- ===== get_order_invoice(p_order_id uuid) | prosrc md5 99baa7928179ad9ca968f02f6339c29b =====
-- repo files defining this name: 519_commerce_b3.sql
CREATE OR REPLACE FUNCTION public.get_order_invoice(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_is_merchant boolean;
  v_is_admin boolean;
  v_can_commission boolean;
  v_lines jsonb;
  v_sum numeric;
  v_lead integer;
  v_unknown boolean;
  v_comm jsonb := NULL;
  v_default smallint;
  v_region uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  v_region := public._merchant_region_id(o.merchant_id);
  v_is_merchant := public._is_merchant_owner_only(o.merchant_id);
  v_is_admin := public.admin_has_row_permission('ORDER_VIEW', v_region) /* 652 */ AND public._admin_write_scope(v_region);
  IF NOT (o.user_id = v_uid OR v_is_merchant OR v_is_admin) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  v_can_commission := v_is_merchant
                      OR (public.admin_has_row_permission('FINANCIAL_VIEW', v_region) AND public._admin_write_scope(v_region));

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'product_id', i.product_id, 'name', i.product_name, 'variant', i.variant_name,
           'quantity', i.quantity, 'unit_price', i.unit_price, 'line_total', i.total_price,
           'modifiers', i.modifiers) ORDER BY i.created_at, i.id), '[]'::jsonb),
         COALESCE(sum(i.total_price), 0)
    INTO v_lines, v_sum
    FROM public.order_items i WHERE i.order_id = p_order_id;

  SELECT m.default_lead_time_days INTO v_default FROM public.merchants m WHERE m.id = o.merchant_id;
  SELECT max(COALESCE(l.lead_time_days, v_default)), bool_or(COALESCE(l.lead_time_days, v_default) IS NULL)
    INTO v_lead, v_unknown
    FROM public.order_items i LEFT JOIN public.product_lead_times l ON l.product_id = i.product_id
   WHERE i.order_id = p_order_id;

  IF v_can_commission THEN
    SELECT jsonb_build_object('rate', c.commission_rate, 'amount', c.commission_amount,
                              'net_to_merchant', c.net_amount, 'status', c.status)
      INTO v_comm
      FROM public.platform_commissions c
     WHERE c.reference_type = 'order' AND c.reference_id = p_order_id AND c.status <> 'reversed'
     ORDER BY c.created_at DESC LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'order_id', o.id, 'status', o.status, 'payment_status', o.payment_status, 'currency', 'EGP', 'created_at', o.created_at,
    'lines', v_lines,
    'subtotal', o.subtotal, 'delivery_fee', o.delivery_fee, 'discount', o.discount, 'tax', o.tax,
    'platform_credit_applied', o.platform_credit_applied, 'total', o.total_amount,
    'lines_reconcile', (v_sum = COALESCE(o.subtotal, 0)), 'lines_sum', v_sum,
    'payment', public.order_payment_summary(p_order_id),
    'estimated_ready_days', CASE WHEN v_unknown IS TRUE THEN NULL ELSE v_lead END,
    'commission', v_comm);
END;
$function$


-- ===== grant_admin_permission(p_admin_id uuid, p_permission text, p_region_id uuid) | prosrc md5 7d8f66bd395ce02b317f7cc5a29d639b =====
-- repo files defining this name: 000_baseline.sql, 534_admin_delegation_lockdown.sql, 554_user_roles_and_delegation.sql, 610_admin_sweep_leftovers.sql
CREATE OR REPLACE FUNCTION public.grant_admin_permission(p_admin_id uuid, p_permission text, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_owner boolean;
  v_rows integer;
BEGIN
  IF v_actor IS NULL OR NOT public._is_active_admin_uid(v_actor) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Unknown permission';
  END IF;
  IF p_admin_id = v_actor THEN
    RAISE EXCEPTION 'Cannot grant a permission to yourself';
  END IF;
  v_owner := public._is_owner_uid(v_actor);

  IF NOT v_owner THEN
    -- 744 G4: the five finance-admin codes are carved out of the
    -- owner-only gate (D-63: the finance admin is granted via
    -- Settings/appointment, not by code). R1 below is the gate for
    -- them: only a delegate holding an owner-granted appointment
    -- right for the code may grant it. PLATFORM_REVENUE and every
    -- other owner-only code stay refused here. /* 744 G4 */
    IF public._owner_only_permission(p_permission)
       AND NOT public._finance_admin_code(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;
    IF p_region_id IS NULL THEN
      RAISE EXCEPTION 'A region is required' USING ERRCODE = '42501';
    END IF;
    IF NOT public.is_supervisor_of(v_actor, p_admin_id) THEN
      RAISE EXCEPTION 'Not authorized for this admin' USING ERRCODE = '42501';
    END IF;
    IF NOT public._region_in_scope(v_actor, p_region_id)
       OR NOT public._region_in_scope(p_admin_id, p_region_id) THEN
      RAISE EXCEPTION 'Region is outside scope' USING ERRCODE = '42501';
    END IF;
    -- 744 R1: granting needs an appointment right, not just holding
    -- the code. The right is per-permission, per-admin, owner-sourced. /* 744 R1 */
    IF NOT EXISTS (
      SELECT 1 FROM public.admin_appointment_grants ag
       WHERE ag.admin_id = v_actor AND ag.permission = p_permission
         AND (ag.region_id IS NULL
              OR public._region_within(ag.region_id, p_region_id))
    ) THEN
      RAISE EXCEPTION 'You do not hold the appointment right for this permission'
        USING ERRCODE = '42501';
    END IF;
    -- the actor must hold this very permission by an explicit grant that
    -- covers the region (the default in-scope matrix does not count)
    IF NOT EXISTS (
      SELECT 1 FROM public.admin_permission_grants g
       WHERE g.admin_id = v_actor AND g.permission = p_permission
         AND (g.region_id IS NULL OR public._region_within(g.region_id, p_region_id))
    ) THEN
      RAISE EXCEPTION 'You do not hold this permission' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.admin_management m
    JOIN public.users u ON u.id = m.admin_id
    WHERE m.admin_id = p_admin_id AND m.is_active AND u.role = 'admin'
  ) THEN
    RAISE EXCEPTION 'Not an active admin';
  END IF;

  -- 744 R5/R6: the appointee must end with strictly fewer permissions
  -- than the grantor, and a finance admin holds only finance codes. /* 744 R5/R6 */
  -- 744 R5-TOCTOU: serialise grants to the same target before the R5
  -- read, so two concurrent grants cannot each pass R5 and together
  -- leave the target with a set equal to the grantor's. Xact-scoped
  -- advisory lock keyed on the target admin (namespace 744); it is
  -- released at commit/rollback, and re-taking it in one transaction
  -- is a no-op for the same session.
  PERFORM pg_advisory_xact_lock(744, hashtext(p_admin_id::text));
  IF NOT v_owner THEN
    IF NOT EXISTS (
      SELECT 1
        FROM (SELECT DISTINCT permission FROM public.admin_permission_grants
               WHERE admin_id = v_actor) ga
       WHERE ga.permission <> p_permission
         AND NOT EXISTS (
           SELECT 1 FROM public.admin_permission_grants gt
            WHERE gt.admin_id = p_admin_id AND gt.permission = ga.permission
         )
    ) THEN
      RAISE EXCEPTION 'Not authorized: the grant would give the target a permission set equal to or larger than yours'
        USING ERRCODE = '42501';
    END IF;
    IF public._finance_admin_code(p_permission) THEN
      IF EXISTS (
        SELECT 1 FROM public.admin_permission_grants gt
         WHERE gt.admin_id = p_admin_id
           AND NOT public._finance_admin_code(gt.permission)
      ) THEN
        RAISE EXCEPTION 'Not authorized: a finance admin holds only finance permissions'
          USING ERRCODE = '42501';
      END IF;
    ELSE
      IF EXISTS (
        SELECT 1 FROM public.admin_permission_grants gt
         WHERE gt.admin_id = p_admin_id
           AND public._finance_admin_code(gt.permission)
      ) THEN
        RAISE EXCEPTION 'Not authorized: a finance admin holds only finance permissions'
          USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;
  INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by, region_id)
  VALUES (p_admin_id, p_permission, v_actor, p_region_id)
  ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    -- Nothing was written. The baseline PK (admin_id, permission) ignores
    -- region, so a row for another region (or an unscoped one) blocks this
    -- insert. Never report success for a grant that did not land.
    IF EXISTS (
      SELECT 1 FROM public.admin_permission_grants g
       WHERE g.admin_id = p_admin_id AND g.permission = p_permission
         AND g.region_id IS NOT DISTINCT FROM p_region_id
    ) THEN
      RETURN;  -- the exact grant already exists: idempotent, no audit
    END IF;
    RAISE EXCEPTION 'A grant of this permission already exists for this admin in a different scope; revoke it first'
      USING ERRCODE = '23505';
  END IF;

  PERFORM public.write_audit(
    'ADMIN_PERMISSION_GRANTED', 'admin_permission_grants', p_admin_id::text,
    jsonb_build_object('actor', v_actor::text, 'permission', p_permission,
                       'region_id', p_region_id, 'delegated', NOT v_owner));
END;
$function$


-- ===== mark_platform_payable_settled(p_order_id uuid, p_kind text, p_note text) | prosrc md5 beca7e5805e62121e3dd5f08699b7ad7 =====
-- repo files defining this name: 395_delay_apology_platform_credit.sql
CREATE OR REPLACE FUNCTION public.mark_platform_payable_settled(p_order_id uuid, p_kind text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_sub public.platform_subsidies%rowtype;
  v_amount numeric;
  v_all_settled boolean;
  v_orig_ref text;
begin
  -- #97: global finance scope, same as the read path above.
  if not public._admin_write_scope(null) then
    raise exception 'Not authorized';
  end if;
  if p_kind is null or p_kind not in ('driver_payable', 'merchant_payable') then
    raise exception 'invalid payable kind: %', coalesce(p_kind, 'NULL');
  end if;
  select * into v_sub from public.platform_subsidies
   where order_id = p_order_id and kind = 'delay_apology_credit'
     and status <> 'void'
   for update;
  if not found then
    raise exception 'no settleable platform subsidy recorded for order %', p_order_id;
  end if;
  v_amount := case p_kind
                when 'driver_payable' then v_sub.driver_payable
                else v_sub.merchant_payable end;
  if v_amount <= 0 then
    raise exception 'no % recorded for order %', p_kind, p_order_id;
  end if;
  -- Idempotent: an already-settled payable kind is a no-op, not an error,
  -- and writes no second audit row.
  if (p_kind = 'driver_payable' and v_sub.driver_payable_settled_at is not null)
     or (p_kind = 'merchant_payable' and v_sub.merchant_payable_settled_at is not null) then
    -- A replay reports the reference recorded by the ORIGINAL settle call,
    -- never whatever note this repeat call carried.
    select al.details->>'reference' into v_orig_ref
      from public.activity_logs al
     where al.action = 'PLATFORM_PAYABLE_SETTLED'
       and al.resource_id = p_order_id::text
       and al.details->>'payable_kind' = p_kind
     order by al."timestamp" desc
     limit 1;
    return jsonb_build_object('ok', true, 'order_id', p_order_id, 'kind', p_kind,
                              'amount', v_amount, 'already_settled', true,
                              'settlement_recorded', true, 'money_moved', false,
                              'reference', v_orig_ref);
  end if;
  if p_kind = 'driver_payable' then
    update public.platform_subsidies set driver_payable_settled_at = now()
     where id = v_sub.id;
  else
    update public.platform_subsidies set merchant_payable_settled_at = now()
     where id = v_sub.id;
  end if;
  -- The row itself settles once every positive payable on it is settled.
  select (driver_payable <= 0 or driver_payable_settled_at is not null)
     and (merchant_payable <= 0 or merchant_payable_settled_at is not null)
    into v_all_settled
    from public.platform_subsidies where id = v_sub.id;
  if v_all_settled then
    update public.platform_subsidies
       set status = 'settled', settled_at = now()
     where id = v_sub.id;
  end if;
  perform public.write_audit('PLATFORM_PAYABLE_SETTLED', 'orders', p_order_id::text,
    jsonb_build_object('payable_kind', p_kind, 'amount', v_amount,
                       'reference', p_note, 'money_moved', false, 'row_status',
                       case when v_all_settled then 'settled' else v_sub.status end));
  return jsonb_build_object('ok', true, 'order_id', p_order_id, 'kind', p_kind,
                            'amount', v_amount, 'already_settled', false,
                            'settlement_recorded', true, 'money_moved', false,
                            'reference', p_note,
                            'row_status', case when v_all_settled then 'settled' else v_sub.status end);
end;
$function$


-- ===== merchant_dispatch_order_driver(p_order_id uuid) | prosrc md5 729943690866a3550b3365f8b026fcbd =====
-- repo files defining this name: 000_baseline.sql, 335_dispatch_hardening.sql, 613_merchant_order_permission_gates.sql, 632_cashier_platform_actions.sql
CREATE OR REPLACE FUNCTION public.merchant_dispatch_order_driver(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_m uuid;
  v_owner boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  -- 632: the order is read here only to find its shop; the whole 613 dispatch
  -- logic now lives in the internal core below.
  SELECT o.merchant_id INTO v_m FROM public.orders o WHERE o.id = p_order_id;
  IF v_m IS NULL THEN
    RAISE EXCEPTION 'Order not found';
  END IF;

  -- 613: the admin path inside is_merchant_owner() (regional write scope)
  -- now also needs ORDER_DISPATCH. The real merchant owner path is
  -- unchanged.
  v_owner := EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = v_m AND m.owner_user_id = auth.uid());
  IF NOT v_owner
     AND NOT (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_m)))
              AND public.admin_has_row_permission('ORDER_DISPATCH', public._ops_scope_region(public._merchant_region_id(v_m))) /* 652 */) THEN
    RAISE EXCEPTION 'Not authorized to dispatch this order';
  END IF;

  RETURN public._cashier_order_dispatch_core(p_order_id);
END;
$function$


-- ===== merchant_ready_for_dispatch(p_ride_id uuid, p_merchant_id uuid) | prosrc md5 e73e7e9be8dddfe5e6d10f8b738b7501 =====
-- repo files defining this name: 000_baseline.sql, 361_lab_f06_f07_f08_regional_isolation.sql
CREATE OR REPLACE FUNCTION public.merchant_ready_for_dispatch(p_ride_id uuid, p_merchant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ride RECORD;
BEGIN
  IF NOT (EXISTS (
        SELECT 1 FROM public.merchants m
         WHERE m.id = p_merchant_id AND m.owner_user_id = auth.uid()
      ) OR public._merchant_owner_or_scoped_admin(p_merchant_id)) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'FORBIDDEN');
  END IF;

  SELECT * INTO v_ride FROM rides WHERE id = p_ride_id AND merchant_id = p_merchant_id;
  IF v_ride IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'order_not_found');
  END IF;
  IF v_ride.status != 'searching' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'already_dispatched');
  END IF;

  -- The merchant confirms the order is ready; dispatch engine takes over
  RETURN jsonb_build_object('success', true, 'ride_id', p_ride_id);
END;
$function$


-- ===== merchant_reject_order(p_order_id uuid, p_reason text) | prosrc md5 2a9b3132bbccba292d6dab3457a0724b =====
-- repo files defining this name: 000_baseline.sql, 613_merchant_order_permission_gates.sql
CREATE OR REPLACE FUNCTION public.merchant_reject_order(p_order_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_short text;
  v_owner boolean;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  end if;
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  end if;
  -- 613: the admin path inside _merchant_owner_or_scoped_admin() (regional write scope)
  -- now also needs ORDER_CANCEL, matching cancel_order (503). The real
  -- merchant owner path is unchanged.
  v_owner := EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = v_order.merchant_id AND m.owner_user_id = v_uid);
  if not v_owner
     and not (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))
              and public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  end if;
  if v_order.status <> 'pending' then
    return jsonb_build_object('ok', false, 'code', 'NOT_PENDING', 'status', v_order.status);
  end if;

  perform public._finalize_order_cancel(
    p_order_id, 'merchant',
    coalesce(nullif(btrim(p_reason), ''), 'رفض المتجر الطلب'),
    true, true, true, 'system');

  v_short := right(p_order_id::text, 6);
  insert into public.notifications (user_id, title, body, type, data, send_push)
  values (v_order.user_id,
          'المتجر اعتذر عن طلبك',
          'المتجر اعتذر عن تنفيذ الطلب رقم ' || v_short || '.' ||
            case when v_order.payment_status = 'paid'
                 then ' رجّعنا فلوسك كاملة في محفظتك.' else '' end ||
            case when v_order.coupon_id is not null
                 then ' والكوبون اللي استخدمته رجعلك تاني.' else '' end,
          'order',
          jsonb_build_object('order_id', p_order_id, 'status', 'cancelled',
                             'reason', 'merchant_rejected'),
          true);
  return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled');
end;
$function$


-- ===== merchant_statement(p_merchant_id uuid, p_from date, p_to date) | prosrc md5 f008b017e31690652ca1074be03ac171 =====
-- repo files defining this name: 519_commerce_b3.sql
CREATE OR REPLACE FUNCTION public.merchant_statement(p_merchant_id uuid, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_from timestamptz;
  v_to timestamptz;
  v_rows jsonb;
  v_tot jsonb;
  v_pay jsonb;
  v_led jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF p_from IS NULL OR p_to IS NULL OR p_to < p_from OR p_to - p_from > 366 THEN
    RAISE EXCEPTION 'INVALID_RANGE';
  END IF;
  IF NOT (public._is_merchant_owner_only(p_merchant_id)
          OR (public.admin_has_row_permission('FINANCIAL_VIEW', public._merchant_region_id(p_merchant_id)) /* 652 */
              AND public._admin_write_scope(public._merchant_region_id(p_merchant_id)))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  v_from := p_from::timestamp AT TIME ZONE 'Africa/Cairo';
  v_to := (p_to + 1)::timestamp AT TIME ZONE 'Africa/Cairo';

  WITH base AS (
    SELECT o.id, o.created_at, o.payment_method, o.payment_status,
           COALESCE(c.gross_amount, o.subtotal, 0) AS goods, COALESCE(o.delivery_fee, 0) AS delivery_fee,
           c.commission_amount, c.net_amount, c.status AS commission_status,
           (o.payment_status = 'refunded') AS refunded
      FROM public.orders o
      LEFT JOIN LATERAL (SELECT pc.* FROM public.platform_commissions pc
                          WHERE pc.reference_type = 'order' AND pc.reference_id = o.id AND pc.status <> 'reversed'
                          ORDER BY pc.created_at DESC LIMIT 1) c ON true
     WHERE o.merchant_id = p_merchant_id AND o.status = 'delivered'
       AND o.created_at >= v_from AND o.created_at < v_to
  )
  SELECT COALESCE((SELECT jsonb_agg(jsonb_build_object(
                     'order_id', b.id, 'date', b.created_at, 'payment_method', b.payment_method,
                     'goods', b.goods, 'delivery_fee', b.delivery_fee,
                     'commission', b.commission_amount, 'net', b.net_amount,
                     'commission_status', COALESCE(b.commission_status, 'pending'),
                     'refunded', b.refunded) ORDER BY b.created_at, b.id)
                     FROM (SELECT * FROM base ORDER BY created_at, id LIMIT 2000) b), '[]'::jsonb),
         jsonb_build_object('orders', (SELECT count(*) FROM base WHERE NOT refunded),
                            'goods', (SELECT COALESCE(sum(goods), 0) FROM base WHERE NOT refunded),
                            'delivery_fee', (SELECT COALESCE(sum(delivery_fee), 0) FROM base WHERE NOT refunded),
                            'commission', (SELECT COALESCE(sum(commission_amount), 0) FROM base WHERE NOT refunded),
                            'net', (SELECT COALESCE(sum(net_amount), 0) FROM base WHERE NOT refunded),
                            'orders_without_commission', (SELECT count(*) FROM base WHERE NOT refunded AND commission_amount IS NULL),
                            'refunded_orders', (SELECT count(*) FROM base WHERE refunded),
                            'truncated', (SELECT count(*) > 2000 FROM base))
    INTO v_rows, v_tot;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', r.id, 'amount', r.amount, 'status', r.status, 'created_at', r.created_at)
                            ORDER BY r.created_at), '[]'::jsonb)
    INTO v_pay FROM public.merchant_payout_requests r
   WHERE r.merchant_id = p_merchant_id AND r.created_at >= v_from AND r.created_at < v_to;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', l.id, 'order_id', l.order_id, 'entry_type', l.entry_type,
                            'amount', l.amount, 'description', l.description, 'created_at', l.created_at)
                            ORDER BY l.created_at), '[]'::jsonb)
    INTO v_led FROM public.merchant_ledger l
   WHERE l.merchant_id = p_merchant_id AND l.created_at >= v_from AND l.created_at < v_to;

  RETURN jsonb_build_object('merchant_id', p_merchant_id, 'from', p_from, 'to', p_to, 'currency', 'EGP',
                            'kind', 'sales_report', 'orders', v_rows, 'totals', v_tot,
                            'payout_requests', v_pay, 'ledger_entries', v_led);
END;
$function$


-- ===== my_platform_credit(p_amount_due numeric) | prosrc md5 33663f99533a245aaee1153b79b51236 =====
-- repo files defining this name: 395_delay_apology_platform_credit.sql
CREATE OR REPLACE FUNCTION public.my_platform_credit(p_amount_due numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_balance numeric;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED',
                              'available', 0, 'applies', 0);
  end if;
  select balance into v_balance from public.platform_credit_accounts
   where user_id = v_uid;
  v_balance := coalesce(v_balance, 0);
  return jsonb_build_object(
    'ok', true,
    'available', v_balance,
    'applies', case when p_amount_due is null then v_balance
                    else least(v_balance, greatest(p_amount_due, 0)) end,
    'currency', 'EGP');
end;
$function$


-- ===== order_chat_join_admin(p_order_id uuid) | prosrc md5 6e01c736f614b1dfac8bc26a2b70b421 =====
-- repo files defining this name: 519_commerce_b3.sql, 521_order_chats.sql
CREATE OR REPLACE FUNCTION public.order_chat_join_admin(p_order_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_room uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF NOT (public.admin_has_row_permission('ORDER_MANAGE', public._merchant_region_id(o.merchant_id)) /* 652 */
          AND public._admin_write_scope(public._merchant_region_id(o.merchant_id))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF NOT (EXISTS (SELECT 1 FROM public.complaints c
                   WHERE c.order_id = p_order_id AND c.status IN ('pending', 'investigating', 'escalated', 'open'))
          OR EXISTS (SELECT 1 FROM public.refund_requests f
                      WHERE f.order_id = p_order_id AND f.status = 'pending')) THEN
    RAISE EXCEPTION 'NO_OPEN_DISPUTE';
  END IF;
  SELECT id INTO v_room FROM public.chat_rooms
   WHERE room_type = 'order' AND order_id = p_order_id AND order_chat_kind = 'merchant';
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_CHAT_NOT_FOUND'; END IF;
  IF public._order_chat_close_reason(v_room) IS NOT NULL THEN RAISE EXCEPTION 'ORDER_CHAT_CLOSED'; END IF;
  -- The admin joins every still-open chat of the order (merchant and delivery).
  UPDATE public.chat_rooms
     SET participant_ids = array_append(participant_ids, v_uid), updated_at = now()
   WHERE room_type = 'order' AND order_id = p_order_id AND is_active
     AND NOT (COALESCE(v_uid = ANY (participant_ids), false));
  PERFORM public.write_audit('ORDER_CHAT_ADMIN_JOIN', 'order_chat', p_order_id::text,
                             jsonb_build_object('room_id', v_room));
  RETURN v_room;
END;
$function$


-- ===== order_has_linked_delivery(p_order_id uuid) | prosrc md5 d412fc6d0863053421e85ea595a7117f =====
-- repo files defining this name: 390_checkout_availability_and_order_transitions.sql
CREATE OR REPLACE FUNCTION public.order_has_linked_delivery(p_order_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select exists(select 1 from public.rides r join public.orders o on o.id=r.order_id
    where o.id=p_order_id and auth.uid() is not null
      and (public._merchant_owner_or_scoped_admin(o.merchant_id)
        or public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(o.merchant_id)))));
$function$


-- ===== order_payment_summary(p_order_id uuid) | prosrc md5 07bfe324e66873e9758aa052db4497a2 =====
-- repo files defining this name: 486_order_payments.sql
CREATE OR REPLACE FUNCTION public.order_payment_summary(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_dep numeric;
  v_conf numeric;
  v_pend numeric;
  v_conf_dep numeric;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF NOT (v_order.user_id = v_uid
          OR public._is_merchant_owner_only(v_order.merchant_id)
          OR (public.admin_has_row_permission('ORDER_VIEW', public._merchant_region_id(v_order.merchant_id)) /* 652 */ AND public._admin_write_scope(public._merchant_region_id(v_order.merchant_id)))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT amount INTO v_dep FROM public.order_deposit_terms WHERE order_id = p_order_id;
  SELECT coalesce(sum(amount) FILTER (WHERE status = 'confirmed'), 0),
         coalesce(sum(amount) FILTER (WHERE status = 'pending'), 0),
         coalesce(sum(amount) FILTER (WHERE status = 'confirmed' AND kind = 'deposit'), 0)
    INTO v_conf, v_pend, v_conf_dep
    FROM public.order_payments WHERE order_id = p_order_id;
  RETURN jsonb_build_object(
    'order_id', p_order_id,
    'total', v_order.total_amount,
    'deposit_required', v_dep,
    'deposit_paid', v_conf_dep,
    'paid', v_conf,
    'pending', v_pend,
    'outstanding', greatest(v_order.total_amount - v_conf, 0));
END;
$function$


-- ===== orders_guard_sensitive() | prosrc md5 490bbe1a6dd09ea2e1511325ea0a28f7 =====
-- repo files defining this name: 000_baseline.sql, 390_checkout_availability_and_order_transitions.sql, 503_admin_order_hardening.sql, 556_public_table_select_revokes.sql
CREATE OR REPLACE FUNCTION public.orders_guard_sensitive()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  v_merchant_owner boolean;
  v_real_owner boolean;
begin
  -- DEFINER RPCs and backend run as the table owner.
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  v_merchant_owner := public._merchant_owner_or_scoped_admin(old.merchant_id);
  -- _merchant_owner_or_scoped_admin() is also true for any admin in write scope of the merchant's
  -- region, so the admin rule below uses the actual owner row instead.
  v_real_owner := public._is_real_merchant_owner(old.merchant_id);

  -- 503: an admin acting as admin may bare-UPDATE only free-text notes. Status,
  -- payment, money, driver and address columns change through the order RPCs
  -- only. An admin who is also the merchant owner of this order keeps the
  -- merchant rules below.
  if public._is_active_admin_uid(auth.uid()) and not v_real_owner then
    if (to_jsonb(new) - 'notes' - 'special_instructions' - 'updated_at') is distinct from
       (to_jsonb(old) - 'notes' - 'special_instructions' - 'updated_at') then
      raise exception 'order fields are managed by the order RPCs';
    end if;
    return new;
  end if;

  -- Freeze everything except status + updated_at for ALL other direct client writes.
  if (to_jsonb(new) - 'status' - 'updated_at') is distinct from
     (to_jsonb(old) - 'status' - 'updated_at') then
    raise exception 'order fields are managed by the order RPCs';
  end if;

  if new.status is distinct from old.status then
    if not v_merchant_owner then
      raise exception 'order status is managed by the order RPCs';
    end if;
    if new.status='delivering' then
      if old.driver_id is null then raise exception 'DRIVER_REQUIRED'; end if;
      if public.order_has_linked_delivery(old.id) then
        raise exception 'USE_ASSIGNED_DELIVERY_FLOW';
      end if;
    end if;
    -- Forward-only kitchen pairs; delivered/cancelled are terminal here;
    -- completion via merchant_complete_order, cancellation via RPCs.
    if not (
      (old.status = 'pending'   and new.status = 'confirmed') or
      (old.status = 'confirmed' and new.status = 'preparing') or
      (old.status = 'preparing' and new.status = 'ready') or
      (old.status = 'ready'     and new.status = 'delivering')
    ) then
      raise exception 'unsupported order status transition: % -> %', old.status, new.status;
    end if;
  end if;

  return new;
end;
$function$


-- ===== owner_grant_user_role(p_user uuid, p_role text, p_reason text) | prosrc md5 1d803728b682865c98c2d9cc983c2e36 =====
-- repo files defining this name: 554_user_roles_and_delegation.sql
CREATE OR REPLACE FUNCTION public.owner_grant_user_role(p_user uuid, p_role text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_primary text;
  v_granted_at timestamptz; -- 610 L6
  v_inserted boolean; -- 610 L6
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  IF COALESCE((SELECT (feature_flags ->> 'multi_role_enabled')::boolean
                 FROM public.platform_settings WHERE id = 'default'), false) IS NOT TRUE THEN
    RAISE EXCEPTION 'multi-role is not enabled yet' USING ERRCODE = 'P0001';
  END IF;
  IF p_role IS NULL OR p_role NOT IN ('merchant','driver','delivery','provider') THEN
    RAISE EXCEPTION 'Invalid role';
  END IF;
  SELECT role INTO v_primary FROM public.users WHERE id = p_user;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User not found';
  END IF;
  -- allowlist, not a denylist: only these primary roles may take extra roles
  IF v_primary IS NULL OR v_primary NOT IN ('customer','merchant','driver','provider','delivery') THEN
    RAISE EXCEPTION 'This account type cannot hold extra app roles';
  END IF;
  IF v_primary = p_role THEN
    RAISE EXCEPTION 'Already the primary role';
  END IF;

  INSERT INTO public.user_roles (user_id, role, granted_by, reason)
  VALUES (p_user, p_role, auth.uid(), p_reason)
  ON CONFLICT (user_id, role) DO NOTHING;

  -- 610 L6: the notification key is derived from this grant row.
  -- Capture the insert outcome first: the SELECT below overwrites
  -- FOUND, so the audit + notify below gate on v_inserted, not FOUND.
  v_inserted := FOUND; -- 610 L6
  SELECT granted_at INTO v_granted_at FROM public.user_roles
   WHERE user_id = p_user AND role = p_role;

  IF v_inserted THEN
    PERFORM public.write_audit(
      'USER_ROLE_GRANTED', 'user_roles', p_user::text,
      jsonb_build_object('actor', auth.uid()::text, 'role', p_role,
                         'primary_role', v_primary, 'reason', p_reason));
    INSERT INTO public.notifications (user_id, title, body, type, data, idempotency_key)
    VALUES (
      p_user,
      'New role added',
      'You can now switch to your ' || p_role || ' account from your profile.',
      'role_granted',
      jsonb_build_object('role', p_role),
      'user-role-granted-' || p_user::text || '-' || p_role || '-' || to_char(v_granted_at, 'YYYYMMDDHH24MISSUS') -- 610 M4/L6
    )
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  END IF;
END;
$function$


-- ===== owner_list_commission_topups(p_status text, p_limit integer) | prosrc md5 f639f8f8b3cb4b76cf67d67ac1741a39 =====
-- repo files defining this name: 533_merchant_commission_wallet.sql, 544_topup_manual_review.sql
CREATE OR REPLACE FUNCTION public.owner_list_commission_topups(p_status text DEFAULT 'pending'::text, p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 687: the owner passes; a delegate must hold FINANCIAL_TOPUP_APPROVE
  -- (in any region). Rows are filtered per merchant region below, so a
  -- delegate sees only the shops in their scope.
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_TOPUP_APPROVE', NULL)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN jsonb_build_object('ok', true, 'topups', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', id, 'merchant_id', merchant_id,
     'merchant_name', (SELECT name FROM public.merchants m WHERE m.id = t.merchant_id), 'amount', amount, 'reference', reference,
     'prior_claims', CASE WHEN NULLIF(t.reference, '') IS NULL THEN '[]'::jsonb ELSE
       (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', p.id, 'status', p.status, 'amount', p.amount,
           'approved_amount', p.approved_amount, 'reviewed_at', p.reviewed_at) ORDER BY p.reviewed_at), '[]'::jsonb)
        FROM public.merchant_commission_topups p
        WHERE p.id <> t.id AND p.status <> 'pending' AND p.reference = t.reference) END,
     'proof_path', proof_path, 'status', status, 'created_at', created_at,
     'approved_amount', approved_amount, 'review_reason', review_reason, 'review_proof_path', review_proof_path) ORDER BY created_at DESC)
    FROM (SELECT * FROM public.merchant_commission_topups WHERE (p_status IS NULL OR status = p_status)
          AND public._region_in_scope(auth.uid(), public._ops_scope_region(public._merchant_region_id(merchant_id))) ORDER BY created_at DESC
          LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 200)) t), '[]'::jsonb));
END;
$function$


-- ===== pos_insurance_statement(p_merchant_id uuid, p_company_id uuid, p_from timestamp with time zone, p_to timestamp with time zone) | prosrc md5 6941496c860d64bf72ea66e25ebbd744 =====
-- repo files defining this name: 343_cashier_pro.sql, 361_lab_f06_f07_f08_regional_isolation.sql, 378_cashier_pro_enforcement.sql
CREATE OR REPLACE FUNCTION public.pos_insurance_statement(p_merchant_id uuid, p_company_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF NOT public._cashier_has_pro(p_merchant_id) THEN
    RAISE EXCEPTION 'PRO_REQUIRED';
  END IF;
  RETURN jsonb_build_object(
    'ok', true,
    'company_id', p_company_id,
    'from', p_from, 'to', p_to,
    'count', (SELECT count(*) FROM public.pos_insurance_sales s
               WHERE s.merchant_id = p_merchant_id AND s.company_id = p_company_id
                 AND s.created_at >= p_from AND s.created_at < p_to),
    'total', (SELECT COALESCE(sum(s.total), 0) FROM public.pos_insurance_sales s
               WHERE s.merchant_id = p_merchant_id AND s.company_id = p_company_id
                 AND s.created_at >= p_from AND s.created_at < p_to),
    'company_share', (SELECT COALESCE(sum(s.company_share), 0) FROM public.pos_insurance_sales s
               WHERE s.merchant_id = p_merchant_id AND s.company_id = p_company_id
                 AND s.created_at >= p_from AND s.created_at < p_to),
    'patient_share', (SELECT COALESCE(sum(s.patient_share), 0) FROM public.pos_insurance_sales s
               WHERE s.merchant_id = p_merchant_id AND s.company_id = p_company_id
                 AND s.created_at >= p_from AND s.created_at < p_to),
    'rows', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id', s.id, 'sale_id', s.sale_id, 'member_name', s.member_name,
               'member_card_no', s.member_card_no, 'total', s.total,
               'company_share', s.company_share, 'patient_share', s.patient_share,
               'created_at', s.created_at) ORDER BY s.created_at), '[]'::jsonb)
             FROM public.pos_insurance_sales s
             WHERE s.merchant_id = p_merchant_id AND s.company_id = p_company_id
               AND s.created_at >= p_from AND s.created_at < p_to));
END;
$function$


-- ===== redispatch_delayed_order(p_ride_id uuid, p_reason text) | prosrc md5 56c20fbb168c185e4f0f9763f09b6fa1 =====
-- repo files defining this name: 000_baseline.sql, 361_lab_f06_f07_f08_regional_isolation.sql
CREATE OR REPLACE FUNCTION public.redispatch_delayed_order(p_ride_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_ride public.rides%rowtype;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  end if;
  select * into v_ride from public.rides where id = p_ride_id;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'RIDE_NOT_FOUND');
  end if;
  if not ((v_ride.merchant_id is not null and public._merchant_owner_or_scoped_admin(v_ride.merchant_id))
          or (v_ride.merchant_id is null and public._is_country_admin_uid(auth.uid()))) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  end if;
  return public._driver_delay_redispatch(p_ride_id, p_reason, 'merchant');
end;
$function$


-- ===== reject_settlement_request(p_settlement_id uuid, p_reason text) | prosrc md5 ab9d6c57d53979fe319ae194d412da76 =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public.reject_settlement_request(p_settlement_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  s public.platform_settlements;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO s FROM public.platform_settlements
   WHERE id = p_settlement_id FOR UPDATE;
  IF s IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF s.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', s.status);
  END IF;
  UPDATE public.platform_settlements
     SET status = 'rejected', reviewed_at = now(), reviewed_by = auth.uid(),
         rejection_reason = p_reason
   WHERE id = s.id;
  PERFORM public.write_audit('SETTLEMENT_REJECTED', 'platform_settlements', s.id::text,
    jsonb_build_object('admin', s.admin_id, 'amount', s.amount, 'region', s.region_id,
                       'reason', p_reason)); -- 568
  RETURN jsonb_build_object('ok', true, 'code', 'OK');
END;
$function$


-- ===== reject_topup_request(p_request_id uuid, p_reason text) | prosrc md5 277694551a6a785b26f9a51daccfb21d =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public.reject_topup_request(p_request_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r public.topup_requests;
BEGIN
  -- 687: the owner passes; a delegate must hold FINANCIAL_TOPUP_APPROVE
  -- (in any region — the request's region is checked after the row loads).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_TOPUP_APPROVE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  SELECT * INTO r FROM public.topup_requests WHERE id = p_request_id FOR UPDATE;
  IF r IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- 687: a delegate rejects only requests in regions their grant covers.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('FINANCIAL_TOPUP_APPROVE',
           public._ops_scope_region(r.region_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;
  -- Idempotent: a reject cannot be flipped to a credit later (status no longer
  -- 'pending'), so re-attempting an approval returns ALREADY_PROCESSED.
  UPDATE public.topup_requests
     SET status = 'rejected', reviewed_at = now(), reviewed_by = auth.uid(),
         rejection_reason = p_reason
   WHERE id = r.id;
  PERFORM public.write_audit('TOPUP_REJECTED', 'topup_requests', r.id::text,
    jsonb_build_object('account', r.account_id, 'amount', r.amount,
      'reviewed_by', auth.uid(), 'reason', p_reason));
  INSERT INTO public.notifications (user_id, title, body, type, data)
  VALUES
    (r.account_id, 'Top-up rejected', 'Your top-up request was not approved.',
     'topup_rejected', jsonb_build_object('topup_request_id', r.id, 'reason', p_reason, 'deep_link', '/wallet'));
  RETURN jsonb_build_object('ok', true, 'code', 'OK');
END;
$function$


-- ===== request_withdrawal(p_driver_id uuid, p_amount double precision, p_method text, p_idempotency_key text) | prosrc md5 4dce072d34c633570632b9689d2c1e30 =====
-- repo files defining this name: 000_baseline.sql, 225_driver_stats_ledger_truth.sql, 231_driver_stats_cairo_timezone.sql, 423_request_withdrawal_idempotency.sql
CREATE OR REPLACE FUNCTION public.request_withdrawal(p_driver_id uuid, p_amount double precision, p_method text DEFAULT 'bank'::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner uuid;
  v_balance numeric;
  v_id uuid;
  v_amount numeric;
  v_req_amount numeric(10,2);
  v_status text;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'unauthenticated');
  END IF;
  -- 423: bound the optional idempotency key (nonempty after trim,
  -- length-capped) before it is stored or indexed.
  IF p_idempotency_key IS NOT NULL
     AND (btrim(p_idempotency_key) = '' OR length(p_idempotency_key) > 128) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_idempotency_key');
  END IF;

  -- 423 v2 (#132): normalize and validate the amount ONCE, before the
  -- idempotent replay below, so a keyed retry with a NULL or malformed
  -- amount fails validation instead of bypassing the replay check.
  -- The stored amount column is numeric(10,2); the canonical 2dp value is
  -- used for the replay comparison, the request row, the ledger entry and
  -- the balance counter, so a same-key retry always compares equal.
  IF p_amount IS NULL OR p_amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR p_amount <= 0 THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_amount');
  END IF;
  IF round(p_amount::numeric, 2) <> p_amount THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_amount');
  END IF;
  v_req_amount := round(p_amount::numeric, 2);

  -- Lock the drivers row FOR UPDATE first, held for the whole
  -- check + insert (unchanged from the pre-423 body).
  SELECT user_id INTO v_owner FROM public.drivers WHERE id = p_driver_id FOR UPDATE;
  IF v_owner IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_found');
  END IF;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;

  -- 423: idempotent retry. A client retry (double-tap, timeout, app
  -- restart) with the same key and the same amount returns the original
  -- request instead of creating a second one. The same key with a
  -- different amount is a conflict, not a silent replay.
  IF p_idempotency_key IS NOT NULL THEN
    SELECT r.id, r.amount, r.status INTO v_id, v_amount, v_status
      FROM public.withdrawal_requests r
     WHERE r.driver_id = p_driver_id AND r.idempotency_key = p_idempotency_key;
    IF FOUND THEN
      IF v_amount <> v_req_amount THEN
        RETURN jsonb_build_object('success', false, 'reason', 'idempotency_conflict',
                                  'withdrawal_id', v_id, 'amount', v_amount, 'status', v_status);
      END IF;
      RETURN jsonb_build_object('success', true, 'withdrawal_id', v_id, 'duplicate', true,
                                'amount', v_amount, 'status', v_status);
    END IF;
  END IF;

  -- 749: the cash fare the captain already collected is not withdrawable
  -- (_driver_withdrawable_balance). The withdrawal debits still count.
  v_balance := public._driver_withdrawable_balance(p_driver_id);
  IF v_req_amount > v_balance THEN
    RETURN jsonb_build_object('success', false, 'reason', 'insufficient_balance');
  END IF;

  -- 423: one pending request per driver (backstopped by the
  -- withdrawal_requests_one_pending_per_driver unique index).
  IF EXISTS (
    SELECT 1 FROM public.withdrawal_requests
     WHERE driver_id = p_driver_id AND status = 'pending'
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'pending_exists');
  END IF;

  INSERT INTO public.withdrawal_requests (driver_id, amount, status, method, idempotency_key)
  VALUES (p_driver_id, v_req_amount, 'pending', p_method, p_idempotency_key)
  RETURNING id INTO v_id;
  INSERT INTO public.driver_earnings (driver_id, type, amount, description)
  VALUES (p_driver_id, 'withdrawal', -v_req_amount, 'Withdrawal request');
  UPDATE public.drivers SET earnings_balance = v_balance - v_req_amount WHERE id = p_driver_id;
  RETURN jsonb_build_object('success', true, 'withdrawal_id', v_id);
END;
$function$


-- ===== reservations_guard_customer_updates() | prosrc md5 136f3530df00ec08559a84ea05bc19ed =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public.reservations_guard_customer_updates()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  IF current_user IN ('authenticated', 'anon') THEN
    IF public.is_admin() OR public._merchant_owner_or_scoped_admin(OLD.merchant_id) THEN
      RETURN NEW;
    END IF;
    IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status <> 'cancelled' THEN
      RAISE EXCEPTION 'Only the merchant or platform can change reservation status';
    END IF;
    IF NEW.merchant_id IS DISTINCT FROM OLD.merchant_id
       OR NEW.user_id IS DISTINCT FROM OLD.user_id THEN
      RAISE EXCEPTION 'Reservation ownership cannot change';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$


-- ===== resolve_my_merchant() | prosrc md5 9186fcf6a4404e6c19397738f8b5b5d4 =====
-- repo files defining this name: 000_baseline.sql, 391_provider_category_provisioning.sql, 406_explicit_merchant_ownership.sql, 835_resolve_merchant_shop_lock.sql
CREATE OR REPLACE FUNCTION public.resolve_my_merchant()
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_active_cat text;
  v_owned uuid;
  v_user record;
  v_seeded uuid;
  v_seeded_count integer;
  v_is_staff boolean;
  v_approved boolean;
begin
  if v_uid is null then
    return null;
  end if;

  select id, full_name, email, phone, role, user_type, verification_status,
         active_provider_category
    into v_user from public.users where id = v_uid;
  v_active_cat := v_user.active_provider_category;

  -- Provider app entry is a lookup only. Approval owns target provisioning.
  if v_user.role = 'provider' or v_user.user_type = 'provider' then
    if public._is_home_service_category(v_active_cat) then return null; end if;
    select m.id into v_owned
      from public.provider_business_profiles p
      join public.merchants m on m.id = p.merchant_id
     where p.user_id = v_uid and p.status = 'approved'
       and m.owner_user_id = v_uid
       and not public._is_home_service_category(p.category_type)
       and (nullif(btrim(v_active_cat), '') is null
            or lower(p.category_type) = lower(v_active_cat))
     order by p.created_at asc limit 1;
    return v_owned;
  end if;

  if v_active_cat is not null and btrim(v_active_cat) <> '' and not public._is_home_service_category(v_active_cat) then
    select id into v_owned
      from public.merchants
     where owner_user_id = v_uid and lower(type) = lower(v_active_cat)
     order by created_at asc
     limit 1;
    if v_owned is not null then
      return v_owned;
    end if;
  end if;

  select id into v_owned
    from public.merchants
   where owner_user_id = v_uid
   order by (owner_user_id = v_uid) desc, created_at asc
   limit 1;

  if v_owned is not null then
    return v_owned;
  end if;

  select id, full_name, email, phone, role, user_type, verification_status
    into v_user
    from public.users
   where id = v_uid;

  v_is_staff := v_user.role in ('owner', 'admin');
  v_approved := v_user.verification_status = 'approved';

  -- 617: staff never auto-create a store (was: active + open).
  if v_user.id is not null and (
    v_user.role in ('merchant', 'provider')
    or v_user.user_type in ('merchant', 'provider')
  ) then
    insert into public.merchants (
      owner_user_id, name, email, phone, type, status, is_open,
      delivery_fee, min_order, delivery_time_min, rating
    )
    values (
      v_uid,
      coalesce(nullif(btrim(v_user.full_name), ''), 'Delwaqty Store'),
      coalesce(v_user.email, ''),
      v_user.phone,
      case
        when v_active_cat is not null and not public._is_home_service_category(v_active_cat) then v_active_cat
        when v_user.user_type = 'provider' or v_user.role = 'provider' then 'service'
        else 'restaurant'
      end,
      case when v_is_staff or v_approved then 'active' else 'pending' end,
      case when v_is_staff or v_approved then true else false end,
      15,
      0,
      30,
      0
    )
    returning id into v_owned;

    return v_owned;
  end if;

  return null;
end;
$function$


-- ===== revoke_user_sessions(p_user_id uuid) | prosrc md5 3f857fdf988b9030ec9ffa2fc616e7a9 =====
-- repo files defining this name: 388_signup_phone_guard_and_review_fixes.sql
CREATE OR REPLACE FUNCTION public.revoke_user_sessions(p_user_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  delete from auth.refresh_tokens
   where session_id in (select id from auth.sessions where user_id = p_user_id);
  delete from auth.sessions where user_id = p_user_id;
end;
$function$


-- ===== set_active_app_role(p_role text) | prosrc md5 0055f41e4ecbebf9acb91cf1f0ab56bc =====
-- repo files defining this name: 554_user_roles_and_delegation.sql
CREATE OR REPLACE FUNCTION public.set_active_app_role(p_role text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_primary text;
  v_previous text; -- 610 M8
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT role INTO v_primary FROM public.users WHERE id = auth.uid();
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User not found';
  END IF;
  IF p_role IS DISTINCT FROM v_primary
     AND NOT EXISTS (SELECT 1 FROM public.user_roles
                      WHERE user_id = auth.uid() AND role = p_role) THEN
    RAISE EXCEPTION 'You do not hold this role' USING ERRCODE = '42501';
  END IF;
  SELECT role INTO v_previous FROM public.user_active_role
   WHERE user_id = auth.uid();
  INSERT INTO public.user_active_role (user_id, role, updated_at)
  VALUES (auth.uid(), p_role, now())
  ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role, updated_at = now();
  -- 610 M8: the app switch used to leave no audit trail at all.
  PERFORM public.write_audit(
    'USER_ACTIVE_ROLE_SET', 'user_active_role', auth.uid()::text,
    jsonb_build_object('actor', auth.uid()::text, 'role', p_role,
                       'previous_role', v_previous));
END;
$function$


-- ===== shop_end_of_day_report(p_merchant_id uuid, p_day date, p_branch_id uuid) | prosrc md5 a32fe6bb5d1c77ff5253571739d358a9 =====
-- repo files defining this name: 442_shop_staff_core.sql
CREATE OR REPLACE FUNCTION public.shop_end_of_day_report(p_merchant_id uuid, p_day date, p_branch_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_is_owner boolean;
  v_staff public.merchant_staff%ROWTYPE;
  v_scope uuid;
  v_sales jsonb;
  v_app_orders jsonb;
  v_shifts jsonb;
  v_from timestamptz;
  v_to timestamptz;
BEGIN
  -- The report is dark like every other surface: master + surface flag
  -- required no matter who asks (#250).
  IF NOT public.feature_enabled('staff_accounts')
     OR NOT public.feature_enabled('eod_report') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  v_is_owner := public._merchant_owner_or_scoped_admin(p_merchant_id);
  IF NOT v_is_owner THEN
    v_staff := public._authorize_staff('eod_report', ARRAY['branch_manager']);
    IF v_staff.merchant_id IS DISTINCT FROM p_merchant_id THEN
      RAISE EXCEPTION 'not your shop';
    END IF;
    -- A branch manager sees only their own branch; an all-branches
    -- manager (NULL) may pick one or read the combined report.
    IF v_staff.branch_id IS NOT NULL THEN
      IF p_branch_id IS NOT NULL AND p_branch_id <> v_staff.branch_id THEN
        RAISE EXCEPTION 'branch outside your scope';
      END IF;
      v_scope := v_staff.branch_id;
    ELSE
      v_scope := p_branch_id;
    END IF;
  ELSE
    v_scope := p_branch_id;
  END IF;

  v_from := p_day::timestamp AT TIME ZONE 'Africa/Cairo';
  v_to := (p_day + 1)::timestamp AT TIME ZONE 'Africa/Cairo';

  SELECT jsonb_build_object(
      'count', count(*), 'total', coalesce(sum(s.total_amount), 0),
      'by_method', coalesce((SELECT jsonb_object_agg(p.method, p.total) FROM (
        SELECT p2.method, sum(p2.amount) AS total
          FROM public.pos_sale_payments p2
          JOIN public.pos_sales s2 ON s2.id = p2.sale_id
         WHERE s2.merchant_id = p_merchant_id AND s2.status = 'completed'
           AND s2.created_at >= v_from AND s2.created_at < v_to
           AND (v_scope IS NULL OR s2.branch_id = v_scope)
         GROUP BY p2.method) p), '{}'::jsonb))
    INTO v_sales
    FROM public.pos_sales s
   WHERE s.merchant_id = p_merchant_id AND s.status = 'completed'
     AND s.created_at >= v_from AND s.created_at < v_to
     AND (v_scope IS NULL OR s.branch_id = v_scope);

  SELECT jsonb_build_object('count', count(*), 'total', coalesce(sum(o.total_amount), 0))
    INTO v_app_orders
    FROM public.orders o
   WHERE o.merchant_id = p_merchant_id AND o.status = 'delivered'
     AND o.source = 'app'
     AND o.created_at >= v_from AND o.created_at < v_to
     AND (v_scope IS NULL OR o.branch_id = v_scope);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', s.id, 'opened_at', s.opened_at, 'closed_at', s.closed_at,
      'expected', s.expected_cash, 'counted', s.closing_cash,
      'variance', s.closing_cash - s.expected_cash)), '[]'::jsonb)
    INTO v_shifts
    FROM public.pos_shifts s
   WHERE s.merchant_id = p_merchant_id
     AND s.opened_at >= v_from AND s.opened_at < v_to
     AND (v_scope IS NULL OR s.branch_id = v_scope);

  RETURN jsonb_build_object(
    'merchant_id', p_merchant_id, 'day', p_day, 'branch_id', v_scope,
    'walk_in_sales', v_sales, 'app_orders', v_app_orders, 'shifts', v_shifts);
END;
$function$


-- ===== staff_admin_audit_refusal(p_merchant_id uuid, p_reason text) | prosrc md5 1c45e36b81d94de0624c39b01861bf30 =====
-- repo files defining this name: 444_staff_admin_exec.sql
CREATE OR REPLACE FUNCTION public.staff_admin_audit_refusal(p_merchant_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_reason text := left(coalesce(p_reason, ''), 40);
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF v_reason NOT IN ('create_staff', 'set_active', 'reset_password', 'list_staff',
                      'rate_limited', 'invalid_role', 'gotrue_failure', 'provision') THEN
    v_reason := 'provision';
  END IF;
  -- The advisory lock serializes the check-then-insert per caller so
  -- concurrent refusals cannot overrun the 100/day cap (#263).
  PERFORM pg_advisory_xact_lock(hashtext('staffref:' || v_caller::text));
  IF public._merchant_owner_or_scoped_admin(p_merchant_id) THEN
    -- Owner branch capped too (#263): a compromised owner session must not
    -- flood the merchant audit trail either.
    IF (SELECT count(*) FROM public.merchant_staff_events e
         WHERE e.actor_id = v_caller AND e.kind = 'refused'
           AND e.created_at > now() - interval '1 day') < 100 THEN
      INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
      VALUES (NULL, p_merchant_id, 'refused', jsonb_build_object('action', v_reason), v_caller);
    END IF;
  ELSE
    IF (SELECT count(*) FROM public.staff_admin_refusals r
         WHERE r.caller_id = v_caller AND r.created_at > now() - interval '1 day') < 100 THEN
      INSERT INTO public.staff_admin_refusals (caller_id, merchant_id, action)
      VALUES (v_caller, p_merchant_id, v_reason);
    END IF;
  END IF;
END;
$function$


-- ===== staff_admin_mark_password_rotated(p_staff_id uuid, p_generation uuid) | prosrc md5 185e6ef96f6f9d99ed94f2013b1b41c9 =====
-- repo files defining this name: 444_staff_admin_exec.sql
CREATE OR REPLACE FUNCTION public.staff_admin_mark_password_rotated(p_staff_id uuid, p_generation uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_staff public.merchant_staff%ROWTYPE;
  v_digest text;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  IF NOT public._lookup_rate_allow('staffadm:markrot:' || v_caller, 120) THEN
    RAISE EXCEPTION 'rate limited';
  END IF;
  SELECT * INTO v_staff FROM public.merchant_staff WHERE id = p_staff_id FOR UPDATE;
  IF NOT FOUND OR NOT public._merchant_owner_or_scoped_admin(v_staff.merchant_id) THEN
    RAISE EXCEPTION 'staff not found';
  END IF;
  IF v_staff.sync_state <> 'pending' OR v_staff.sync_op <> 'reset'
     OR v_staff.sync_generation IS DISTINCT FROM p_generation THEN
    RAISE EXCEPTION 'no pending sync operation';
  END IF;
  IF NOT public._staff_sync_attested(v_staff.user_id, p_generation, 'reset') THEN
    RAISE EXCEPTION 'sync completion not verified';
  END IF;
  SELECT md5(u.encrypted_password) INTO v_digest
    FROM auth.users u WHERE u.id = v_staff.user_id;
  IF v_digest IS NULL THEN
    RAISE EXCEPTION 'staff not found';
  END IF;
  -- CAS: the row must still be in the exact armed state (#266 concurrency)
  UPDATE public.merchant_staff
     SET password_digest = v_digest, updated_at = now()
   WHERE id = p_staff_id
     AND sync_state = 'pending' AND sync_op = 'reset'
     AND sync_generation = p_generation;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'no pending sync operation';
  END IF;
END;
$function$


-- ===== staff_admin_provision_begin(p_merchant_id uuid, p_username text, p_full_name text, p_role text, p_branch_id uuid, p_phone text) | prosrc md5 7ddfc8dc410412a988370d7c2daf81fa =====
-- repo files defining this name: 444_staff_admin_exec.sql
CREATE OR REPLACE FUNCTION public.staff_admin_provision_begin(p_merchant_id uuid, p_username text, p_full_name text, p_role text, p_branch_id uuid, p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_merchant public.merchants%ROWTYPE;
  v_username text := lower(btrim(coalesce(p_username, '')));
  v_login text;
  v_id uuid;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  -- DB-boundary rate limit (#261): 60 begins/hour per owner.
  IF NOT public._lookup_rate_allow('staffadm:begin:' || v_caller, 60) THEN
    RAISE EXCEPTION 'rate limited';
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id;
  IF NOT FOUND OR NOT public._merchant_owner_or_scoped_admin(p_merchant_id) THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF NOT public.is_cashier_type(v_merchant.type) THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF p_role NOT IN ('branch_manager', 'cashier', 'kitchen') THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF p_role IN ('cashier', 'kitchen') AND p_branch_id IS NULL THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF p_branch_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.branches b
         WHERE b.id = p_branch_id AND b.merchant_id = p_merchant_id) THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  -- S5: canonical derived form <username>__<6 hex of merchant id>; the
  -- username part is lowercase, slug-shaped, and never a reserved claim.
  IF v_username !~ '^[a-z0-9_]{3,22}$'
     OR v_username ~ '^[0-9]+$'
     OR v_username IN ('admin', 'support', 'owner', 'root', 'system') THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF nullif(btrim(coalesce(p_full_name, '')), '') IS NULL THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF p_phone IS NOT NULL AND p_phone !~ '^\+[0-9]{8,15}$' THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  v_login := v_username || '__' || substr(replace(p_merchant_id::text, '-', ''), 1, 6);
  IF EXISTS (SELECT 1 FROM public.users u
              WHERE u.username IS NOT NULL AND lower(u.username) = v_login) THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;

  INSERT INTO public.staff_provisioning (merchant_id, owner_id, payload, login_username)
  VALUES (p_merchant_id, v_caller,
          jsonb_build_object('username', v_username, 'full_name', btrim(p_full_name),
                             'role', p_role, 'branch_id', p_branch_id,
                             'phone', nullif(btrim(coalesce(p_phone, '')), '')),
          v_login)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('provision_id', v_id, 'login_username', v_login);
END;
$function$


-- ===== staff_admin_provision_complete(p_provision_id uuid, p_auth_user_id uuid) | prosrc md5 95f9f5fda03bb2d239c0d6deca1bef8f =====
-- repo files defining this name: 444_staff_admin_exec.sql
CREATE OR REPLACE FUNCTION public.staff_admin_provision_complete(p_provision_id uuid, p_auth_user_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_prov public.staff_provisioning%ROWTYPE;
  v_auth record;
  v_staff_id uuid;
  v_digest text;
  v_m_status text;
  v_m_type text;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  -- Atomic one-use consume: exactly one caller wins, even concurrently.
  UPDATE public.staff_provisioning
     SET state = 'consumed', consumed_at = now()
   WHERE id = p_provision_id
     AND state = 'pending'
     AND expires_at > now()
     AND owner_id = v_caller
  RETURNING * INTO v_prov;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;

  -- Re-validate CURRENT state at consume time (#260): ownership, merchant
  -- status/type and branch validity may have changed since begin. The FOR
  -- SHARE lock serializes against a concurrent ownership flip: the flip
  -- waits for this consume, or this consume waits and then sees the flip.
  SELECT m.status, m.type INTO v_m_status, v_m_type
    FROM public.merchants m WHERE m.id = v_prov.merchant_id FOR SHARE OF m;
  IF NOT FOUND OR NOT public._merchant_owner_or_scoped_admin(v_prov.merchant_id)
     OR v_m_status <> 'active' OR NOT public.is_cashier_type(v_m_type) THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;
  IF nullif(v_prov.payload->>'branch_id', '') IS NOT NULL THEN
    PERFORM 1 FROM public.branches b
     WHERE b.id = (v_prov.payload->>'branch_id')::uuid
       AND b.merchant_id = v_prov.merchant_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'staff creation refused';
    END IF;
  END IF;

  -- The auth user must be the one the edge just created FOR THIS provision:
  -- raw_app_meta_data is writable only by the service key (S3).
  SELECT id, created_at, raw_app_meta_data INTO v_auth
    FROM auth.users WHERE id = p_auth_user_id;
  IF NOT FOUND
     OR v_auth.raw_app_meta_data->>'staff_provisioning' IS DISTINCT FROM p_provision_id::text
     OR v_auth.created_at < now() - interval '15 minutes' THEN
    -- No state write here: it would roll back with this RAISE. The consume
    -- UPDATE rolls back too, so the row stays 'pending' and the edge's
    -- follow-up staff_admin_provision_abort call records the abort.
    RAISE EXCEPTION 'staff creation refused';
  END IF;

  -- Claim the login identifier and the staff user_type in one shot; a
  -- concurrent claim loses on the users_username_unique_idx / CHECK.
  UPDATE public.users
     SET username = v_prov.login_username, user_type = 'merchant_staff', updated_at = now()
   WHERE id = p_auth_user_id AND username IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'staff creation refused';
  END IF;

  -- Creation is its own verified rotation: the provision binding
  -- (service-key app_metadata, verified above) proves the edge just created
  -- this user, so the baseline password digest is captured HERE, not by a
  -- caller-asserted snapshot (#266).
  SELECT md5(u.encrypted_password) INTO v_digest
    FROM auth.users u WHERE u.id = p_auth_user_id;

  INSERT INTO public.merchant_staff
    (merchant_id, user_id, username, full_name, phone, role, branch_id, created_by,
     password_digest)
  VALUES (
    v_prov.merchant_id, p_auth_user_id,
    v_prov.payload->>'username', v_prov.payload->>'full_name',
    nullif(v_prov.payload->>'phone', ''), v_prov.payload->>'role',
    nullif(v_prov.payload->>'branch_id', '')::uuid, v_caller,
    v_digest)
  RETURNING id INTO v_staff_id;

  INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
  VALUES (v_staff_id, v_prov.merchant_id, 'created',
          jsonb_build_object('role', v_prov.payload->>'role',
                             'username', v_prov.payload->>'username',
                             'branch_id', v_prov.payload->>'branch_id'),
          v_caller);
  RETURN v_staff_id;
END;
$function$


-- ===== staff_admin_record_password_reset(p_staff_id uuid) | prosrc md5 1a7af839d3e4a35dec22b813c676bfec =====
-- repo files defining this name: 444_staff_admin_exec.sql
CREATE OR REPLACE FUNCTION public.staff_admin_record_password_reset(p_staff_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_staff public.merchant_staff%ROWTYPE;
  v_gen uuid := gen_random_uuid();
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  IF NOT public._lookup_rate_allow('staffadm:reset:' || v_caller, 60) THEN
    RAISE EXCEPTION 'rate limited';
  END IF;
  SELECT * INTO v_staff FROM public.merchant_staff WHERE id = p_staff_id FOR UPDATE;
  IF NOT FOUND OR NOT public._merchant_owner_or_scoped_admin(v_staff.merchant_id) THEN
    RAISE EXCEPTION 'staff not found';
  END IF;
  -- Stale-pending sweep FIRST (#262): an armed reset leaves the row
  -- inactive + pending, so the timeout recovery must run BEFORE the
  -- eligibility check or an abandoned reset could never be re-armed.
  IF v_staff.sync_state = 'pending'
     AND v_staff.updated_at < now() - interval '10 minutes' THEN
    UPDATE public.merchant_staff SET sync_state = 'failed', updated_at = now()
     WHERE id = p_staff_id;
    v_staff.sync_state := 'failed';
  END IF;
  -- Recovery (#262): a row left inactive by a FAILED (or timed-out) reset
  -- can be re-armed directly; any other inactive row (disabled, blocked)
  -- cannot be reset.
  IF NOT v_staff.is_active
     AND NOT (v_staff.sync_state = 'failed' AND v_staff.sync_op = 'reset') THEN
    RAISE EXCEPTION 'staff not found';  -- no reset on a disabled/blocked row
  END IF;
  IF v_staff.sync_state = 'pending' THEN
    RAISE EXCEPTION 'operation already pending';
  END IF;
  -- #266: password_digest = NULL in the SAME statement - from this instant
  -- the old proof is invalid and staff_password_changed fails closed until
  -- the post-rotation, attestation-verified mark lands.
  UPDATE public.merchant_staff
     SET is_active = false, must_change_password = true, password_digest = NULL,
         sync_state = 'pending', sync_op = 'reset',
         sync_generation = v_gen, updated_at = now()
   WHERE id = p_staff_id;
  INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
  VALUES (p_staff_id, v_staff.merchant_id, 'password_reset',
          jsonb_build_object('generation', v_gen), v_caller);
  RETURN v_gen;
END;
$function$


-- ===== staff_admin_set_active(p_staff_id uuid, p_active boolean) | prosrc md5 074076f450cc4a141d8867045a5bda9c =====
-- repo files defining this name: 444_staff_admin_exec.sql
CREATE OR REPLACE FUNCTION public.staff_admin_set_active(p_staff_id uuid, p_active boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_staff public.merchant_staff%ROWTYPE;
  v_gen uuid := gen_random_uuid();
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  IF NOT public._lookup_rate_allow('staffadm:state:' || v_caller, 120) THEN
    RAISE EXCEPTION 'rate limited';
  END IF;
  SELECT * INTO v_staff FROM public.merchant_staff WHERE id = p_staff_id FOR UPDATE;
  IF NOT FOUND OR NOT public._merchant_owner_or_scoped_admin(v_staff.merchant_id) THEN
    RAISE EXCEPTION 'staff not found';  -- generic: no tenant enumeration
  END IF;
  -- One op slot (#262 / security note 4): a pending op must complete or
  -- fail before the next one arms; a 'failed' op may be re-armed (retry).
  -- Recovery: if the edge died mid-op, a pending op older than 10 minutes
  -- counts as failed and the row can be re-armed (security's timeout).
  IF v_staff.sync_state = 'pending' THEN
    IF v_staff.updated_at < now() - interval '10 minutes' THEN
      UPDATE public.merchant_staff SET sync_state = 'failed', updated_at = now()
       WHERE id = p_staff_id;
    ELSE
      RAISE EXCEPTION 'operation already pending';
    END IF;
  END IF;
  -- FAIL CLOSED (#261/#262): arming ANY op cuts access in the same
  -- transaction. The row stays inactive - and 442's is_active checks keep
  -- the account blocked in 'pending' AND 'failed' - until the edge
  -- completes the GoTrue side with a service attestation for THIS
  -- generation. A direct-RPC enable can never activate the account.
  IF p_active THEN
    UPDATE public.merchant_staff
       SET is_active = false, sync_state = 'pending', sync_op = 'enable',
           sync_generation = v_gen, updated_at = now()
     WHERE id = p_staff_id;
  ELSE
    UPDATE public.merchant_staff
       SET is_active = false, disabled_at = now(), disabled_by = v_caller,
           sync_state = 'pending', sync_op = 'disable',
           sync_generation = v_gen, updated_at = now()
     WHERE id = p_staff_id;
    INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
    VALUES (p_staff_id, v_staff.merchant_id, 'disabled',
            jsonb_build_object('generation', v_gen), v_caller);
  END IF;
  RETURN v_gen;
END;
$function$


-- ===== staff_admin_sync_complete(p_staff_id uuid, p_generation uuid) | prosrc md5 e66dc5b1e836a32ad4074a14df4f3ce7 =====
-- repo files defining this name: 444_staff_admin_exec.sql
CREATE OR REPLACE FUNCTION public.staff_admin_sync_complete(p_staff_id uuid, p_generation uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_staff public.merchant_staff%ROWTYPE;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  IF NOT public._lookup_rate_allow('staffadm:sync:' || v_caller, 120) THEN
    RAISE EXCEPTION 'rate limited';
  END IF;
  SELECT * INTO v_staff FROM public.merchant_staff WHERE id = p_staff_id FOR UPDATE;
  IF NOT FOUND OR NOT public._merchant_owner_or_scoped_admin(v_staff.merchant_id) THEN
    RAISE EXCEPTION 'staff not found';
  END IF;
  IF v_staff.sync_state <> 'pending'
     OR v_staff.sync_generation IS DISTINCT FROM p_generation THEN
    RAISE EXCEPTION 'no pending sync operation';
  END IF;
  IF NOT public._staff_sync_attested(v_staff.user_id, p_generation, v_staff.sync_op) THEN
    RAISE EXCEPTION 'sync completion not verified';
  END IF;
  IF v_staff.sync_op = 'enable' THEN
    UPDATE public.merchant_staff
       SET is_active = true, disabled_at = NULL, disabled_by = NULL,
           sync_state = 'ok', sync_op = NULL, sync_generation = NULL,
           updated_at = now()
     WHERE id = p_staff_id;
    INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
    VALUES (p_staff_id, v_staff.merchant_id, 'enabled',
            jsonb_build_object('generation', p_generation), v_caller);
  ELSIF v_staff.sync_op = 'reset' THEN
    -- the row was active when the reset armed; completion restores access
    UPDATE public.merchant_staff
       SET is_active = true, sync_state = 'ok', sync_op = NULL,
           sync_generation = NULL, updated_at = now()
     WHERE id = p_staff_id;
  ELSE  -- disable: stays inactive
    UPDATE public.merchant_staff
       SET sync_state = 'ok', sync_op = NULL, sync_generation = NULL,
           updated_at = now()
     WHERE id = p_staff_id;
  END IF;
END;
$function$


-- ===== staff_admin_sync_failed(p_staff_id uuid, p_generation uuid) | prosrc md5 8da01c82db99aff83e97e71c1c1c8755 =====
-- repo files defining this name: 444_staff_admin_exec.sql
CREATE OR REPLACE FUNCTION public.staff_admin_sync_failed(p_staff_id uuid, p_generation uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_staff public.merchant_staff%ROWTYPE;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RAISE EXCEPTION 'feature disabled';
  END IF;
  SELECT * INTO v_staff FROM public.merchant_staff WHERE id = p_staff_id FOR UPDATE;
  IF NOT FOUND OR NOT public._merchant_owner_or_scoped_admin(v_staff.merchant_id) THEN
    RAISE EXCEPTION 'staff not found';
  END IF;
  IF v_staff.sync_state <> 'pending'
     OR v_staff.sync_generation IS DISTINCT FROM p_generation THEN
    RAISE EXCEPTION 'no pending sync operation';
  END IF;
  UPDATE public.merchant_staff
     SET sync_state = 'failed', updated_at = now()
   WHERE id = p_staff_id;
  INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
  VALUES (p_staff_id, v_staff.merchant_id, 'refused',
          jsonb_build_object('action', 'sync', 'op', v_staff.sync_op,
                             'generation', p_generation), v_caller);
END;
$function$


-- ===== start_trip(p_ride_id uuid, p_driver_id uuid, p_otp text) | prosrc md5 b4591c50c70ca60d225cde5cde81f69a =====
-- repo files defining this name: 000_baseline.sql, 614_driver_operational_gates.sql
CREATE OR REPLACE FUNCTION public.start_trip(p_ride_id uuid, p_driver_id uuid, p_otp text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r rides%ROWTYPE;
  v_owner UUID;
BEGIN
  SELECT user_id INTO v_owner FROM drivers WHERE id = p_driver_id;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  -- 614: a suspended or deactivated captain cannot progress a trip.
  IF NOT public._driver_operational(p_driver_id) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_operational');
  END IF;
  SELECT * INTO r FROM rides WHERE id = p_ride_id FOR UPDATE;
  IF r.driver_id IS DISTINCT FROM p_driver_id THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_your_ride');
  END IF;
  IF r.status <> 'arrived' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_transition');
  END IF;
  -- 706: the captain cannot pick up while a price proposal is outstanding:
  -- once the merchant has proposed, pickup waits for the captain to accept.
  -- Orders with no proposal yet (pending) pick up exactly as before 706.
  IF r.order_id IS NOT NULL AND EXISTS (
       SELECT 1 FROM public.orders o
        WHERE o.id = r.order_id AND o.delivery_price_status = 'proposed') THEN
    RETURN jsonb_build_object('success', false, 'reason', 'PRICE_NOT_AGREED');
  END IF;
  -- 749: the trip-start QR token is the pickup proof for batched orders
  -- (A18): a live merchant_trip_tokens token for this ride's batch verifies
  -- the pickup exactly like the delivery-handoff challenge code — the token
  -- replaces the OTP. The token is checked FIRST so a valid scan never
  -- touches (or locks) the challenge row. Single-use is enforced by
  -- captain_confirm_trip_start (it marks the token used before calling
  -- start_trip; a second call returns 'already'), and the ride-status
  -- guard above stops a replayed token re-driving a transition. The 706
  -- price guard above is untouched.
  IF NOT public._749_trip_token_ok(p_ride_id, p_otp)
     AND NOT public._verify_delivery_handoff(p_ride_id,'pickup',p_otp) THEN
    RETURN jsonb_build_object('success',false,'reason','INVALID_OR_LOCKED_PICKUP_CODE');
  END IF;
  UPDATE rides SET status = 'inTrip', started_at = NOW(), picked_up_at = NOW()
    WHERE id = p_ride_id;
  INSERT INTO trip_events (ride_id, event_type, actor) VALUES (p_ride_id, 'picked_up', 'driver');
  RETURN jsonb_build_object('success', true, 'status', 'inTrip');
END;
$function$


-- ===== update_order_status(p_order_id uuid, p_status text) | prosrc md5 0c02fe89571a404e0f08c2a5e385e2dc =====
-- repo files defining this name: 000_baseline.sql, 361_lab_f06_f07_f08_regional_isolation.sql, 390_checkout_availability_and_order_transitions.sql, 503_admin_order_hardening.sql
CREATE OR REPLACE FUNCTION public.update_order_status(p_order_id uuid, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid      uuid := auth.uid();
  v_order    public.orders;
  v_manage   boolean;
  v_cancel   boolean;
  v_owner    boolean;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Authorize: merchant owner of the order, OR an admin in regional write scope.
  -- 503: forward steps need ORDER_MANAGE, cancelling needs ORDER_CANCEL.
  v_owner := EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = v_order.merchant_id AND m.owner_user_id = v_uid);
  v_manage := public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_row_permission('ORDER_MANAGE', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */;
  v_cancel := public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)));
  IF NOT (v_manage OR v_cancel OR v_owner) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF p_status NOT IN ('confirmed','preparing','ready','delivering','delivered','cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;

  IF v_order.status IN ('delivered','cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TERMINAL_STATE', 'status', v_order.status);
  END IF;
  IF p_status=v_order.status THEN
    RETURN jsonb_build_object('ok',true,'code','OK','status',p_status);
  END IF;
  -- Use the reviewed finalizers, not a bare status write that skips refunds,
  -- stock/coupon release or recipient handoff checks.
  IF p_status='cancelled' THEN
    IF v_cancel THEN RETURN public.cancel_order(p_order_id,'Cancelled by admin');
    ELSIF v_owner THEN RETURN public.merchant_reject_order(p_order_id,NULL);
    ELSE RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN'); END IF;
  END IF;
  IF NOT (v_manage OR v_owner) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_status='delivered' THEN
    RETURN jsonb_build_object('ok',false,'code','USE_COMPLETION_FLOW');
  END IF;
  IF NOT (
    (v_order.status='pending' AND p_status='confirmed') OR
    (v_order.status='confirmed' AND p_status='preparing') OR
    (v_order.status='preparing' AND p_status='ready') OR
    (v_order.status='ready' AND p_status='delivering')
  ) THEN
    RETURN jsonb_build_object('ok',false,'code','INVALID_TRANSITION');
  END IF;
  IF p_status='delivering' THEN
    IF v_order.driver_id IS NULL THEN
      RETURN jsonb_build_object('ok',false,'code','DRIVER_REQUIRED');
    END IF;
    IF EXISTS(SELECT 1 FROM public.rides r WHERE r.order_id=p_order_id) THEN
      RETURN jsonb_build_object('ok',false,'code','USE_ASSIGNED_DELIVERY_FLOW');
    END IF;
  END IF;

  UPDATE public.orders
     SET status = p_status, updated_at = now()
   WHERE id = p_order_id;

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', p_status);
END;
$function$


-- ===== update_updated_at_column() | prosrc md5 10ff09e0d1433006b865e7959e736c46 =====
-- repo files defining this name: 000_baseline.sql
CREATE OR REPLACE FUNCTION public.update_updated_at_column()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$function$


-- ===== wallet_adjust(p_account_id uuid, p_amount numeric, p_note text) | prosrc md5 3596fb8d38a5e95687653e82297fa67c =====
-- repo files defining this name: 000_baseline.sql, 410_wallet_balance_ledger_guard.sql
CREATE OR REPLACE FUNCTION public.wallet_adjust(p_account_id uuid, p_amount numeric, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_caller    uuid := auth.uid();
  v_wallet_id uuid;
  v_before    numeric;
  v_after     numeric;
  v_txn_id    uuid;
begin
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  if v_caller is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  end if;
  -- 687: the owner passes; a delegate must hold FINANCIAL_WALLET_MANAGE
  -- for the target's region. The code gate runs first, so a non-holder
  -- still gets FORBIDDEN_OWNER_ONLY; a holder may never adjust their
  -- own wallet (SELF_ADJUST).
  if not public._is_owner_uid(v_caller) then
    if not public.has_permission('FINANCIAL_WALLET_MANAGE',
          public._ops_scope_region(public._member_region_id(p_account_id))) then
      return jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
    end if;
    if p_account_id = v_caller then
      return jsonb_build_object('ok', false, 'code', 'SELF_ADJUST');
    end if;
  end if;
  if not exists (select 1 from public.users where id = p_account_id) then
    return jsonb_build_object('ok', false, 'code', 'ACCOUNT_NOT_FOUND');
  end if;
  if p_amount is null or p_amount = 0 then
    return jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  end if;

  v_wallet_id := public._ensure_wallet(p_account_id);
  select balance into v_before from public.wallets where id = v_wallet_id for update;
  v_after := coalesce(v_before, 0) + p_amount;
  if v_after < 0 then
    return jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE',
      'balance', v_before, 'requested', p_amount);
  end if;

  update public.wallets set balance = v_after, updated_at = now() where id = v_wallet_id;

  insert into public.wallet_transactions
    (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  values
    (v_wallet_id, case when p_amount > 0 then 'credit' else 'debit' end,
     abs(p_amount), 'admin_adjustment', v_caller,
     'Admin adjustment' || coalesce(' - ' || p_note, ''), v_after)
  returning id into v_txn_id;

  perform public.write_audit('WALLET_ADJUST', 'wallets', v_wallet_id::text,
    jsonb_build_object('actor', v_caller, 'account_id', p_account_id,
      'amount', p_amount, 'balance_before', v_before, 'balance_after', v_after,
      'transaction_id', v_txn_id, 'note', p_note));

  return jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id,
    'balance_before', v_before, 'balance_after', v_after, 'transaction_id', v_txn_id);
end;
$function$


-- ===== whatsapp_webhook_mark_verified(p_phone text, p_otp_code text, p_message_id text) | prosrc md5 4de0eade1b7cf5e0320eb2d28fea350c =====
-- repo files defining this name: 228_whatsapp_webhook_mark_verified.sql, 386_whatsapp_otp_cutover.sql
CREATE OR REPLACE FUNCTION public.whatsapp_webhook_mark_verified(p_phone text, p_otp_code text, p_message_id text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- Privacy (owner decision Nov 22): react ONLY to messages carrying a
  -- code with a pending OTP row. Any other message (e.g. Maqboul customer
  -- chats on the shared number) is ignored: no idempotency row, no log,
  -- no storage of any kind.
  UPDATE public.whatsapp_otp_verifications
     SET verified = true,
         verified_via = 'webhook'
   WHERE phone = p_phone
     AND otp_code = p_otp_code
     AND verified = false
     AND expires_at > now()
     AND (locked_until IS NULL OR locked_until < now());
  IF NOT FOUND THEN
    RETURN false; -- not a platform code: store nothing.
  END IF;

  -- Only now claim the delivery id so Meta retries don't re-notify.
  INSERT INTO public.whatsapp_webhook_messages (message_id, phone)
  VALUES (p_message_id, p_phone)
  ON CONFLICT (message_id) DO NOTHING;
  RETURN true;
END;
$function$

