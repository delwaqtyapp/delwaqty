-- 917: a revoke names the grant it was confirmed against.
--
-- 744's revoke_appointment_right deletes by (admin_id, permission, region_id).
-- The unique index means that scope holds at most one row, so the delete always
-- finds *a* grant - but not necessarily the one the owner was looking at. Revoke
-- a right, grant it again in the same scope, then use the confirmation that was
-- raised against the first one: the old confirmation deletes the replacement.
-- The owner approved removing one grant and removed a different one, and nothing
-- in the response says so.
--
-- This is the same shape as 876's denial lift, which is why that RPC already
-- identifies its row by denied_at: a confirmation has to name the row it was
-- about, or it is a request to delete whatever happens to match.
--
-- So the confirmation carries granted_at - the row's version, since the unique
-- index makes (admin, permission, region, granted_at) identify exactly one row -
-- and the delete is conditioned on it. A row in that scope with a different
-- granted_at is a different grant, and it is refused with a name of its own
-- (APPOINTMENT_GRANT_CHANGED) rather than a silent no-op: the owner has to know
-- their confirmation was about something that is no longer there.
--
-- The 3-argument form is DROPPED, not kept beside the new one. A version check
-- that can be skipped by calling the older signature is not a check, and the
-- only callers are the admin panel and the 744 test.
--
-- Rollback: supabase/rollback/917_appointment_right_revoke_version_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a917$
BEGIN
  IF to_regclass('public.admin_appointment_grants') IS NULL THEN
    RAISE EXCEPTION '917 aborted: admin_appointment_grants is missing';
  END IF;
  IF to_regprocedure('public.revoke_appointment_right(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '917 aborted: the 3-argument revoke_appointment_right is missing';
  END IF;
  IF to_regprocedure('public._is_owner_uid(uuid)') IS NULL THEN
    RAISE EXCEPTION '917 aborted: _is_owner_uid is missing';
  END IF;
  IF to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '917 aborted: write_audit is missing';
  END IF;
  IF to_regprocedure('public.revoke_appointment_right(uuid,text,uuid,timestamptz)') IS NOT NULL THEN
    RAISE NOTICE '917 already applied';
    RETURN;
  END IF;
END
$a917$;

-- The version has to tell two grants apart even when they happen in the same
-- transaction: 744 defaults granted_at to now(), which is the transaction start
-- time, so a revoke and a re-grant inside one transaction would share it. The
-- panel never does that (each RPC call is its own transaction), but a version
-- that only works because of how callers happen to be batched is not a version.
ALTER TABLE public.admin_appointment_grants
  ALTER COLUMN granted_at SET DEFAULT clock_timestamp();

CREATE OR REPLACE FUNCTION public.revoke_appointment_right(
  p_admin_id uuid,
  p_permission text,
  p_region_id uuid,
  p_expected_granted_at timestamptz
)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rows integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  -- A revoke with no version is the pre-917 behaviour, and the whole point of
  -- this migration is that it cannot be requested by accident.
  IF p_expected_granted_at IS NULL THEN
    RAISE EXCEPTION 'APPOINTMENT_GRANT_VERSION_REQUIRED' USING ERRCODE = 'P0001',
      HINT = 'pass the granted_at of the row the confirmation was shown for';
  END IF;
  DELETE FROM public.admin_appointment_grants
   WHERE admin_id = p_admin_id
     AND permission = p_permission
     AND region_id IS NOT DISTINCT FROM p_region_id
     AND granted_at = p_expected_granted_at;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    -- A row still sitting in this scope is not the one that was confirmed: it
    -- was revoked and granted again. That is a different decision from "there
    -- is nothing here", and it is the one the owner has to be told about.
    IF EXISTS (
      SELECT 1 FROM public.admin_appointment_grants
       WHERE admin_id = p_admin_id
         AND permission = p_permission
         AND region_id IS NOT DISTINCT FROM p_region_id
    ) THEN
      RAISE EXCEPTION 'APPOINTMENT_GRANT_CHANGED' USING ERRCODE = 'P0001',
        HINT = 'the grant in this scope was replaced since the confirmation was shown; reload before revoking';
    END IF;
    RAISE EXCEPTION 'No such appointment right';
  END IF;
  PERFORM public.write_audit(
    'ADMIN_APPOINTMENT_RIGHT_REVOKED', 'admin_appointment_grants', p_admin_id::text,
    jsonb_build_object('actor', auth.uid()::text, 'permission', p_permission,
                       'region_id', p_region_id, 'granted_at', p_expected_granted_at));
END;
$function$;
REVOKE ALL ON FUNCTION public.revoke_appointment_right(uuid, text, uuid, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_appointment_right(uuid, text, uuid, timestamptz) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.revoke_appointment_right(uuid, text, uuid);

DO $p917$
BEGIN
  IF to_regprocedure('public.revoke_appointment_right(uuid,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '917 postcheck: the 3-argument revoke survived the drop';
  END IF;
  IF to_regprocedure('public.revoke_appointment_right(uuid,text,uuid,timestamptz)') IS NULL THEN
    RAISE EXCEPTION '917 postcheck: the versioned revoke is missing';
  END IF;
  IF position('APPOINTMENT_GRANT_CHANGED' in pg_get_functiondef('public.revoke_appointment_right(uuid,text,uuid,timestamptz)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '917 postcheck: the changed-grant refusal is not in the body';
  END IF;
END
$p917$;
