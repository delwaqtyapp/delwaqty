-- Rollback for 846: restore the p_scope DEFAULT 'descendants' parameter default and remove the
-- SCOPE_REQUIRED check. Re-opens the escalation path 846 closes; use only to unblock a deploy.
DO $r846$
DECLARE
  v_sig text;
  v_def text;
  v_new text;
  v_sigs constant text[] := ARRAY[
    'public._admin_exec_create(uuid,uuid,uuid,uuid,text)',
    'public._admin_exec_region(uuid,uuid,uuid,text)',
    'public.admin_assign_region_by_id(text,uuid,text)',
    'public._legacy_admin_assign_region_by_id(text,uuid,text)',
    'public.assign_admin_region(uuid,uuid,text)',
    'public._legacy_assign_admin_region(uuid,uuid,text)',
    'public.assign_admin_region(text,text,text)',
    'public._legacy_assign_admin_region(text,text,text)',
    'public.create_admin_account(uuid,uuid,uuid,text)',
    'public._legacy_create_admin_account(uuid,uuid,uuid,text)'];
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    v_def := pg_get_functiondef(to_regprocedure(v_sig));
    v_new := replace(v_def, 'p_scope text DEFAULT NULL::text', 'p_scope text DEFAULT ''descendants''::text');
    v_new := regexp_replace(v_new, E'  -- 846 /\\* 846 \\*/\n  IF [^\n]*THEN\n    RAISE EXCEPTION [^\n]*\n  END IF;\n', '');
    EXECUTE v_new;
  END LOOP;
END
$r846$;

-- Part 2: restore the 4-argument legacy body (hard-coded 'descendants') and the original 4-argument
-- wrapper, then drop the 5-argument pair.
DO $r846b$
DECLARE
  v_def text;
  v_new text;
BEGIN
  IF to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[],text)') IS NULL THEN
    RETURN;
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[],text)'));
  v_new := replace(v_def, 'p_region_id uuid, p_permissions text[], p_scope text)', 'p_region_id uuid DEFAULT NULL::uuid, p_permissions text[] DEFAULT NULL::text[])');
  v_new := replace(v_new, 'admin_assign_region_by_id(p_member_id::text, p_region_id, p_scope)', 'admin_assign_region_by_id(p_member_id::text, p_region_id, ''descendants'')');
  v_new := regexp_replace(v_new, E'  -- 846 /\\* 846 \\*/\n  IF p_scope IS NULL[^\n]*\n[^\n]*\n[^\n]*\n  END IF;\n', '');
  EXECUTE v_new;
  REVOKE ALL ON FUNCTION public._legacy_admin_promote_and_configure_member(uuid, text, uuid, text[]) FROM PUBLIC, anon, authenticated;
  EXECUTE $w$
CREATE OR REPLACE FUNCTION public.admin_promote_and_configure_member(p_member_id uuid, p_role text, p_region_id uuid DEFAULT NULL::uuid, p_permissions text[] DEFAULT NULL::text[])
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
$function$
$w$;
  DROP FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[], text);
  DROP FUNCTION public._legacy_admin_promote_and_configure_member(uuid, text, uuid, text[], text);
END
$r846b$;
