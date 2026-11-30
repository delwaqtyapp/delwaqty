-- Rollback for 534: drops the owner-only wrappers, renames the _legacy_ bodies back, restores the 3 tables'
-- 'admin all' ALL policies and the INSERT/UPDATE/DELETE grants, removes the guard trigger. No BEGIN/COMMIT.

DO $do$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['admin_management','admin_permission_grants','admin_region_assignments'] LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS aa_owner_write_guard ON public.%I', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || ' admin read', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || ' owner insert', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || ' owner update', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || ' owner delete', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR ALL TO public USING (public._is_country_admin_uid(auth.uid())) WITH CHECK (public._is_country_admin_uid(auth.uid()))', t || ' admin all', t);
  END LOOP;
END
$do$;
DROP FUNCTION IF EXISTS public._trg_admin_tables_owner_write();
GRANT INSERT, UPDATE, DELETE ON public.admin_management, public.admin_permission_grants, public.admin_region_assignments TO authenticated;
GRANT INSERT, UPDATE, DELETE, REFERENCES, TRIGGER ON public.admin_roles TO authenticated;

DROP FUNCTION public.admin_apply_role_template(uuid, text, text);
ALTER FUNCTION public._legacy_admin_apply_role_template(uuid, text, text) RENAME TO admin_apply_role_template;
GRANT EXECUTE ON FUNCTION public.admin_apply_role_template(uuid, text, text) TO authenticated;
DROP FUNCTION public.admin_assign_region_by_id(text, uuid, text);
ALTER FUNCTION public._legacy_admin_assign_region_by_id(text, uuid, text) RENAME TO admin_assign_region_by_id;
GRANT EXECUTE ON FUNCTION public.admin_assign_region_by_id(text, uuid, text) TO authenticated;
DROP FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[]);
ALTER FUNCTION public._legacy_admin_promote_and_configure_member(uuid, text, uuid, text[]) RENAME TO admin_promote_and_configure_member;
GRANT EXECUTE ON FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[]) TO authenticated;
DROP FUNCTION public.admin_set_user_role(uuid, text);
ALTER FUNCTION public._legacy_admin_set_user_role(uuid, text) RENAME TO admin_set_user_role;
GRANT EXECUTE ON FUNCTION public.admin_set_user_role(uuid, text) TO authenticated;
DROP FUNCTION public.assign_admin_region(uuid, uuid, text);
ALTER FUNCTION public._legacy_assign_admin_region(uuid, uuid, text) RENAME TO assign_admin_region;
GRANT EXECUTE ON FUNCTION public.assign_admin_region(uuid, uuid, text) TO authenticated;
DROP FUNCTION public.assign_admin_region(text, text, text);
ALTER FUNCTION public._legacy_assign_admin_region(text, text, text) RENAME TO assign_admin_region;
GRANT EXECUTE ON FUNCTION public.assign_admin_region(text, text, text) TO authenticated;
DROP FUNCTION public.assign_admin_role(uuid, text, text);
ALTER FUNCTION public._legacy_assign_admin_role(uuid, text, text) RENAME TO assign_admin_role;
GRANT EXECUTE ON FUNCTION public.assign_admin_role(uuid, text, text) TO authenticated;
DROP FUNCTION public.assign_admin_role(text, text, text);
ALTER FUNCTION public._legacy_assign_admin_role(text, text, text) RENAME TO assign_admin_role;
GRANT EXECUTE ON FUNCTION public.assign_admin_role(text, text, text) TO authenticated;
DROP FUNCTION public.change_admin_supervisor(uuid, uuid, text);
ALTER FUNCTION public._legacy_change_admin_supervisor(uuid, uuid, text) RENAME TO change_admin_supervisor;
GRANT EXECUTE ON FUNCTION public.change_admin_supervisor(uuid, uuid, text) TO authenticated;
DROP FUNCTION public.create_admin_account(uuid, uuid, uuid, text);
ALTER FUNCTION public._legacy_create_admin_account(uuid, uuid, uuid, text) RENAME TO create_admin_account;
GRANT EXECUTE ON FUNCTION public.create_admin_account(uuid, uuid, uuid, text) TO authenticated;
DROP FUNCTION public.deactivate_admin(uuid, text);
ALTER FUNCTION public._legacy_deactivate_admin(uuid, text) RENAME TO deactivate_admin;
GRANT EXECUTE ON FUNCTION public.deactivate_admin(uuid, text) TO authenticated;
DROP FUNCTION public.grant_admin_permission(uuid, text);
ALTER FUNCTION public._legacy_grant_admin_permission(uuid, text) RENAME TO grant_admin_permission;
GRANT EXECUTE ON FUNCTION public.grant_admin_permission(uuid, text) TO authenticated;
DROP FUNCTION public.reactivate_admin(uuid, text);
ALTER FUNCTION public._legacy_reactivate_admin(uuid, text) RENAME TO reactivate_admin;
GRANT EXECUTE ON FUNCTION public.reactivate_admin(uuid, text) TO authenticated;
DROP FUNCTION public.revoke_admin_permission(uuid, text);
ALTER FUNCTION public._legacy_revoke_admin_permission(uuid, text) RENAME TO revoke_admin_permission;
GRANT EXECUTE ON FUNCTION public.revoke_admin_permission(uuid, text) TO authenticated;
