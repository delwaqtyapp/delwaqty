-- Rollback for 917: restore 744's unversioned revoke and drop the versioned one.
--
-- Same guarded pattern as the other rollbacks in this directory: each restoring
-- block carries its own precondition in the same statement as its change, so a
-- plain psql run cannot print a refusal and then restore anyway.
--
-- Order matters. The 3-argument function is recreated FIRST, so there is never a
-- moment in which the panel's RPC is missing; the 4-argument one is dropped
-- after. Any caller that still passes a version gets "function does not exist",
-- which is the honest answer once the version check is gone.
--
-- That is part of the operation, not a surprise to discover afterwards: rolling
-- this back while a client built against 917 is in the field leaves that client
-- unable to revoke until it is updated. Rolling back 917 means rolling the app
-- back with it, or accepting that revoke is broken for updated builds.

DO $r917$
DECLARE
  v_def text;
BEGIN
  IF to_regclass('public.admin_appointment_grants') IS NULL THEN
    RAISE NOTICE 'r917: admin_appointment_grants is gone, nothing to restore';
    RETURN;
  END IF;

  IF to_regprocedure('public.revoke_appointment_right(uuid,text,uuid)') IS NULL THEN
    EXECUTE $ddl$
CREATE OR REPLACE FUNCTION public.revoke_appointment_right(p_admin_id uuid, p_permission text, p_region_id uuid DEFAULT NULL::uuid)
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
  DELETE FROM public.admin_appointment_grants
   WHERE admin_id = p_admin_id
     AND permission = p_permission
     AND region_id IS NOT DISTINCT FROM p_region_id;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RAISE EXCEPTION 'No such appointment right';
  END IF;
  PERFORM public.write_audit(
    'ADMIN_APPOINTMENT_RIGHT_REVOKED', 'admin_appointment_grants', p_admin_id::text,
    jsonb_build_object('actor', auth.uid()::text, 'permission', p_permission,
                       'region_id', p_region_id));
END;
$function$;
$ddl$;
  END IF;

  v_def := pg_get_functiondef('public.revoke_appointment_right(uuid,text,uuid)'::regprocedure);
  IF position('APPOINTMENT_GRANT_CHANGED' in v_def) > 0
     OR position('p_expected_granted_at' in v_def) > 0 THEN
    RAISE EXCEPTION 'r917 postcheck: revoke_appointment_right(uuid,text,uuid) still carries the version check';
  END IF;
  IF position('DELETE FROM public.admin_appointment_grants' in v_def) = 0 THEN
    RAISE EXCEPTION 'r917 postcheck: revoke_appointment_right(uuid,text,uuid) is not the 744 body';
  END IF;

  REVOKE ALL ON FUNCTION public.revoke_appointment_right(uuid, text, uuid) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.revoke_appointment_right(uuid, text, uuid) TO authenticated, service_role;

  DROP FUNCTION IF EXISTS public.revoke_appointment_right(uuid, text, uuid, timestamptz);

  -- 744's default, restored with the function that relied on it
  ALTER TABLE public.admin_appointment_grants
    ALTER COLUMN granted_at SET DEFAULT now();

  IF to_regprocedure('public.revoke_appointment_right(uuid,text,uuid,timestamptz)') IS NOT NULL THEN
    RAISE EXCEPTION 'r917 postcheck: the versioned revoke survived the rollback';
  END IF;
END
$r917$;
