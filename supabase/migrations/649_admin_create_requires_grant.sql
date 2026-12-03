-- 649: creating an admin requires the owner or an EXPLICIT ADMIN_CREATE grant.
--
-- _admin_exec_create (called only by the create-admin edge function, as
-- service_role) accepted any active admin and checked only branch/region
-- containment. has_permission's default matrix hands ADMIN_CREATE to every
-- supervised admin and cannot be withheld, so the owner could not stop a
-- regional admin from creating admins. Now a non-owner actor must hold an
-- explicit ADMIN_CREATE grant row (region NULL, or containing the target
-- region). The owner path and every other invariant are unchanged.
-- ADMIN_CREATE stays owner-only to grant (not delegable, see 603).
-- Order: apply after 648. Pre-image guarded by body content; SECURITY: pin
-- the prod md5 of _admin_exec_create(uuid,uuid,uuid,uuid,text) before apply.
-- Rollback: supabase/rollback/649_admin_create_requires_grant_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
DECLARE d text;
BEGIN
  d := pg_get_functiondef('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'::regprocedure);
  IF position('Only the owner creates admins at root level' in d) = 0
     OR position('649' in d) > 0 THEN
    RAISE EXCEPTION '649 aborted: _admin_exec_create pre-image differs from baseline';
  END IF;
  IF to_regprocedure('public._region_within(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '649 aborted: _region_within missing (554 not applied?)';
  END IF;
END
$a0$;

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
  -- matrix no longer counts), unscoped or covering the target region.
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
    'You now have admin access. Your supervisor is ' || v_supervisor::text || '.',
    'admin_management',
    jsonb_build_object('admin_id', p_user_id::text, 'supervisor_id', v_supervisor::text),
    '/admin/branches',
    'admin-create-' || p_user_id::text || '-' || gen_random_uuid()::text
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
END;
$function$;

REVOKE ALL ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) TO service_role;
