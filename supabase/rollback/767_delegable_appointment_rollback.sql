-- Rollback for 767: admin_promote_and_configure_member goes back to the 534
-- owner-only wrapper, byte for byte. Nothing else was created.
--
-- Not reversible: any appointment a delegate made through the 767 branch.
-- The rows it wrote (admin_management, admin_region_assignments,
-- admin_permission_grants, the two audit events) stay. The account stays an
-- admin under the same supervisor; only the delegate can no longer appoint.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $r767$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])') IS NULL THEN
    RAISE EXCEPTION '767 rollback aborted: the 534 legacy promote body is missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])'));
  IF position('_is_country_admin_uid' in v_def) = 0 THEN
    RAISE EXCEPTION '767 rollback aborted: the legacy promote body is not the 554/603 body - reconcile drift before rolling back';
  END IF;
END
$r767$;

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
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  RETURN public._legacy_admin_promote_and_configure_member(p_member_id => p_member_id, p_role => p_role, p_region_id => p_region_id, p_permissions => p_permissions);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[]) TO authenticated, service_role;
