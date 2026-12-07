-- 649: creating an admin requires the owner or an EXPLICIT ADMIN_CREATE grant.
--
-- _admin_exec_create (called only by the create-admin edge function, as
-- service_role) accepted any active admin and checked only branch/region
-- containment. has_permission's default matrix hands ADMIN_CREATE to every
-- supervised admin and cannot be withheld, so the owner could not stop a
-- regional admin from creating admins. Now a non-owner actor must hold an
-- explicit ADMIN_CREATE grant row (region NULL, or containing the target
-- region). Owner path and every other invariant unchanged. ADMIN_CREATE
-- stays owner-only to grant (not delegable, see 603).
-- In-place anchor patch of the LIVE body (as 584 does): one block is
-- inserted before the target-role lookup; any other prod drift (584's
-- notification text, etc.) is preserved. A0 aborts unless the anchor is
-- present exactly once and the 649 marker is absent (re-runnable no-op).
-- Apply after 648 (needs _region_within from 554).
-- Rollback: supabase/rollback/649_admin_create_requires_grant_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $$
DECLARE
  v_def text;
  v_anchor constant text := $A$  SELECT role INTO v_role FROM public.users WHERE id = p_user_id;
$A$;
  v_insert constant text := $I$  -- 649: a non-owner needs an EXPLICIT ADMIN_CREATE grant (the default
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
$I$;
BEGIN
  IF to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '649 aborted: _admin_exec_create missing';
  END IF;
  IF to_regprocedure('public._region_within(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '649 aborted: _region_within missing (554 not applied?)';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF position('/* 649 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '649: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '649 aborted: anchor not found exactly once in _admin_exec_create - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert || v_anchor);
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF position('/* 649 */' in v_def) = 0 THEN
    RAISE EXCEPTION '649 postcheck failed';
  END IF;
END $$;

REVOKE ALL ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) TO service_role;
