-- 553: demotion and deactivation clear leftover admin permission grants.
--
-- Finding (security LOW follow-up on #309, confirmed
-- against master 964d9acd; code review #972 added the second door):
-- _admin_exec_role deleted the admin_management tree row on demotion and
-- _admin_exec_deactivate flipped is_active + role, but neither touched
-- admin_permission_grants. The grants are inert while the account is not an
-- active admin (has_permission requires one), but grant_admin_permission
-- inserts ON CONFLICT DO NOTHING, so a re-promoted or reactivated admin
-- silently regained every permission from the previous stint without any
-- explicit grant.
--
-- Fix: both paths delete the target's admin_permission_grants and write ONE
-- audit row listing the removed codes (DISTINCT, sorted; the
-- (admin_id, permission) primary key already prevents true duplicates, the
-- DISTINCT is belt-and-braces per review #975):
--   * _admin_exec_role, whenever p_new_role <> 'admin' (demotion AND
--     promotion to owner, #976: an owner needs no grants and a later return
--     to admin must start explicit and empty):
--     ADMIN_PERMISSIONS_CLEARED_ON_ROLE_CHANGE
--   * _admin_exec_deactivate (#972: reactivation is the other resurrection
--     door): ADMIN_PERMISSIONS_CLEARED_ON_DEACTIVATE
--
-- #971 (accepted behavior, documented): a non-owner demoting or deactivating
-- a target who holds VERIFICATION_GRANT gets 42501 and nothing changes - the
-- 477 delete trigger admin_permission_grants_owner_only_verification_del
-- refuses the grant cleanup, aborting the transaction. Fail-closed and
-- intended: demoting a VERIFICATION_GRANT holder requires the owner.
--
-- #973 (documented): admin_region_assignments rows survive demotion and
-- deactivation on purpose. A region without permissions grants nothing, so
-- they are inert; clearing them would break reactivation workflows for no
-- security gain.
--
-- Only the blocks marked 553 differ from the live pre-images; every other
-- byte is identical.
--
-- Pre-image md5 of pg_get_functiondef on prod BEFORE this migration
-- (read from prod 2026-12-01):
--   13fbd8e8d668115c4e548d4a223ef8bd  _admin_exec_role(uuid,uuid,text,text)
--   aa3b13e10c57a72f13e575d82a5abcd1  _admin_exec_deactivate(uuid,uuid,text)
-- The DO guard refuses to run against any other pre-image.

DO $a0$
BEGIN
  IF md5(pg_get_functiondef('public._admin_exec_role(uuid,uuid,text,text)'::regprocedure))
     <> '13fbd8e8d668115c4e548d4a223ef8bd' THEN
    RAISE EXCEPTION '553 aborted: _admin_exec_role pre-image md5 mismatch';
  END IF;
  IF md5(pg_get_functiondef('public._admin_exec_deactivate(uuid,uuid,text)'::regprocedure))
     <> 'aa3b13e10c57a72f13e575d82a5abcd1' THEN
    RAISE EXCEPTION '553 aborted: _admin_exec_deactivate pre-image md5 mismatch';
  END IF;
END
$a0$;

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
BEGIN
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
  SELECT role INTO v_target_role FROM public.users WHERE id = p_admin_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User not found';
  END IF;
  IF v_target_role = 'owner' THEN
    RAISE EXCEPTION 'Cannot change the owner role';
  END IF;

  UPDATE public.users SET role = p_new_role WHERE id = p_admin_id;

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
       RETURNING permission
    )
    SELECT array_agg(DISTINCT permission ORDER BY permission)
      INTO v_removed_permissions
      FROM removed;

    IF v_removed_permissions IS NOT NULL THEN
      PERFORM public.write_audit(
        'ADMIN_PERMISSIONS_CLEARED_ON_ROLE_CHANGE', 'admin_permission_grants',
        p_admin_id::text,
        jsonb_build_object(
          'actor', p_actor::text,
          'new_role', p_new_role,
          'permissions', to_jsonb(v_removed_permissions),
          'reason', p_reason));
    END IF;
  END IF;

  PERFORM public.write_audit(
    'ADMIN_ROLE_CHANGED', 'admin_management', p_admin_id::text,
    jsonb_build_object('actor', p_actor::text, 'new_role', p_new_role,
                       'reason', p_reason));
END;
$function$
;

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
BEGIN
  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot deactivate yourself';
  END IF;
  IF NOT (public._is_owner_uid(p_actor) OR public.is_supervisor_of(p_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = p_admin_id AND is_active) THEN
    RAISE EXCEPTION 'Not an active admin';
  END IF;
  SELECT role INTO v_target_role FROM public.users WHERE id = p_admin_id;
  IF v_target_role = 'owner' THEN
    RAISE EXCEPTION 'Cannot deactivate the owner';
  END IF;

  UPDATE public.admin_management
    SET is_active = false, updated_at = now()
    WHERE admin_id = p_admin_id;

  -- defense-in-depth: demote so literal `role = 'admin'` checks also fail
  UPDATE public.users SET role = 'customer' WHERE id = p_admin_id;

  -- 553: deactivation is the same door as demotion (reactivation restores
  -- role='admin', and grant_admin_permission inserts ON CONFLICT DO NOTHING,
  -- so leftover grants would silently come back). Clear them and audit the
  -- removed codes.
  WITH removed AS (
    DELETE FROM public.admin_permission_grants
     WHERE admin_id = p_admin_id
     RETURNING permission
  )
  SELECT array_agg(DISTINCT permission ORDER BY permission)
    INTO v_removed_permissions
    FROM removed;

  IF v_removed_permissions IS NOT NULL THEN
    PERFORM public.write_audit(
      'ADMIN_PERMISSIONS_CLEARED_ON_DEACTIVATE', 'admin_permission_grants',
      p_admin_id::text,
      jsonb_build_object(
        'actor', p_actor::text,
        'permissions', to_jsonb(v_removed_permissions),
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
    'admin-deactivate-' || p_admin_id::text || '-' || gen_random_uuid()::text
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
END;
$function$
;
