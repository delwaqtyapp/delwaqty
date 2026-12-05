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

-- Part 2: restore the 4-argument promote pair (hard-coded 'descendants') and drop the 5-argument pair.
DO $r846b$
DECLARE
  v_def text;
  v_new text;
BEGIN
  IF to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[],text)') IS NULL THEN
    RETURN;
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[],text)'));
  v_new := replace(v_def, 'p_permissions text[] DEFAULT NULL::text[], p_scope text DEFAULT NULL::text)', 'p_permissions text[] DEFAULT NULL::text[])');
  v_new := replace(v_new, 'admin_assign_region_by_id(p_member_id::text, p_region_id, p_scope)', 'admin_assign_region_by_id(p_member_id::text, p_region_id, ''descendants'')');
  v_new := regexp_replace(v_new, E'  -- 846 /\\* 846 \\*/\n  IF p_scope IS NULL[^\n]*\n[^\n]*\n[^\n]*\n  END IF;\n', '');
  EXECUTE v_new;
  v_def := pg_get_functiondef(to_regprocedure('public.admin_promote_and_configure_member(uuid,text,uuid,text[],text)'));
  v_new := replace(v_def, 'p_permissions text[] DEFAULT NULL::text[], p_scope text DEFAULT NULL::text)', 'p_permissions text[] DEFAULT NULL::text[])');
  v_new := replace(v_new, 'p_permissions => p_permissions, p_scope => p_scope)', 'p_permissions => p_permissions)');
  EXECUTE v_new;
  DROP FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[], text);
  DROP FUNCTION public._legacy_admin_promote_and_configure_member(uuid, text, uuid, text[], text);
  REVOKE ALL ON FUNCTION public._legacy_admin_promote_and_configure_member(uuid, text, uuid, text[]) FROM PUBLIC, anon, authenticated;
  REVOKE ALL ON FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[]) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[]) TO authenticated, service_role;
END
$r846b$;
