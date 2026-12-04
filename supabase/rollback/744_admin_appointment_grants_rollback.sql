-- Rollback for 744: removes everything migration 744 added, in reverse order.
--   * the three anchor-patch blocks (R3/R4 from _admin_exec_create, R1 and
--     R5/R6 from grant_admin_permission) — each block is removed only if its
--     marker is present, and only if the inserted text occurs exactly once;
--     a postcheck then confirms the marker is gone (649 pattern);
--   * the owner-only RPCs grant_appointment_right / revoke_appointment_right;
--   * the _finance_admin_code helper;
--   * the admin_appointment_grants table (+ its unique index and RLS policy,
--     which drop with the table; the backfill rows live in that table, so
--     they go with it).
-- Re-runnable: every removal is a no-op when its object/marker is absent.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

-- R3/R4: remove the inserted block from _admin_exec_create.
DO $$
DECLARE
  v_def text;
  v_insert constant text := $I$  -- 744 R3/R4: appointment is strictly one level below the appointer,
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
$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF position('/* 744 R3/R4 */' in v_def) = 0 THEN
    RETURN; -- not applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '744 rollback aborted: R3/R4 block not found exactly once in _admin_exec_create';
  END IF;
  EXECUTE replace(v_def, v_insert, '');
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF position('/* 744 R3/R4 */' in v_def) > 0 THEN
    RAISE EXCEPTION '744 rollback postcheck failed for _admin_exec_create (R3/R4)';
  END IF;
END $$;

-- R1: remove the inserted block from grant_admin_permission.
DO $$
DECLARE
  v_def text;
  v_insert constant text := $I$    -- 744 R1: granting needs an appointment right, not just holding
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
$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 744 R1 */' in v_def) = 0 THEN
    RETURN; -- not applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '744 rollback aborted: R1 block not found exactly once in grant_admin_permission';
  END IF;
  EXECUTE replace(v_def, v_insert, '');
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 744 R1 */' in v_def) > 0 THEN
    RAISE EXCEPTION '744 rollback postcheck failed for grant_admin_permission (R1)';
  END IF;
END $$;

-- R5/R6: remove the inserted block from grant_admin_permission.
DO $$
DECLARE
  v_def text;
  v_insert constant text := $I$  -- 744 R5/R6: the appointee must end with strictly fewer permissions
  -- than the grantor, and a finance admin holds only finance codes. /* 744 R5/R6 */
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
$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 744 R5/R6 */' in v_def) = 0 THEN
    RETURN; -- not applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_insert, ''))) / length(v_insert) <> 1 THEN
    RAISE EXCEPTION '744 rollback aborted: R5/R6 block not found exactly once in grant_admin_permission';
  END IF;
  EXECUTE replace(v_def, v_insert, '');
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 744 R5/R6 */' in v_def) > 0 THEN
    RAISE EXCEPTION '744 rollback postcheck failed for grant_admin_permission (R5/R6)';
  END IF;
END $$;

-- Drop the 744 objects. The patches are already out, so nothing references
-- the table or the helper any more.
DROP FUNCTION IF EXISTS public.grant_appointment_right(uuid, text, uuid);
DROP FUNCTION IF EXISTS public.revoke_appointment_right(uuid, text, uuid);
DROP FUNCTION IF EXISTS public._finance_admin_code(text);
DROP TABLE IF EXISTS public.admin_appointment_grants;

-- Postcheck: no 744 object remains.
DO $$
BEGIN
  IF to_regprocedure('public.grant_appointment_right(uuid,text,uuid)') IS NOT NULL
     OR to_regprocedure('public.revoke_appointment_right(uuid,text,uuid)') IS NOT NULL
     OR to_regprocedure('public._finance_admin_code(text)') IS NOT NULL THEN
    RAISE EXCEPTION '744 rollback postcheck failed: a 744 function remains';
  END IF;
  IF to_regclass('public.admin_appointment_grants') IS NOT NULL THEN
    RAISE EXCEPTION '744 rollback postcheck failed: admin_appointment_grants remains';
  END IF;
END $$;

-- Restate the ACLs exactly as the migration's final block did (649/658 pattern).
REVOKE ALL ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public.grant_admin_permission(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.grant_admin_permission(uuid, text, uuid) TO authenticated, service_role;
