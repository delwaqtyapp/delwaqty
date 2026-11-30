-- 534: admin delegation lock-down (step 1 of the hierarchical delegation plan). No new features.
-- Closes four live holes found by rolled-back probes on prod 532:
--  1. admin_management, admin_permission_grants, admin_region_assignments had an "admin all" ALL
--     policy (any country-level admin) plus INSERT/UPDATE/DELETE grants: a non-owner admin could
--     write grants, tree rows and regions directly.
--  2. admin_apply_role_template, 3. admin_promote_and_configure_member and 4. admin_assign_region_by_id
--     had no target, rank, scope or self check.
-- Interim rule until 535/536 add levels, subset grants and approvals: every legacy admin mutator is
-- OWNER ONLY. Each legacy body is untouched: it is renamed to _legacy_<name> (no client grant) and a thin
-- SECURITY DEFINER wrapper with the same signature checks the owner from auth.uid() and calls it.
-- The owner keeps today's admin screens working (same RPC names and arguments).
-- Behaviour change: non-owner admins cannot appoint, grant, region-assign, or change roles until 536.
-- Numbering: 533 is intentionally skipped. It is reserved for the held direct-payment rework (handoff model),
-- so the registry has no 533 row; 534 does not depend on it.
-- Server callers: no edge function, script or server job calls these 14 names or the _legacy_ bodies (grep of
-- supabase/functions, scripts, tools, web found none). The _legacy_ bodies keep service_role/postgres EXECUTE
-- only because every renamed function started with it; nothing uses that grant.
-- Not re-runnable: the RENAME is not idempotent. The guard below fails a second run before it changes anything,
-- and the registry row stops the applier from running it twice. The applier wraps the batch in a transaction
-- (no BEGIN/COMMIT here), so a failure rolls everything back.
-- Rollback: supabase/rollback/534_admin_delegation_lockdown_rollback.sql.

DO $guard$
BEGIN
  IF to_regprocedure('public._legacy_grant_admin_permission(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '534 already applied';
  END IF;
END
$guard$;

-- A) Tables: reads stay as today; writes only for the owner through RLS, and no write grant for anon.
DO $do$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['admin_management','admin_permission_grants','admin_region_assignments'] LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || ' admin all', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || ' admin read', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || ' owner insert', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || ' owner update', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || ' owner delete', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO public USING (public._is_country_admin_uid(auth.uid()))', t || ' admin read', t);
    -- Write policies are per command (never FOR ALL): a FOR ALL policy is also evaluated for SELECT, which would
    -- make an anon read fail on EXECUTE of _is_owner_uid instead of returning no rows.
    EXECUTE format('CREATE POLICY %I ON public.%I FOR INSERT TO public WITH CHECK (public._is_owner_uid(auth.uid()))', t || ' owner insert', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR UPDATE TO public USING (public._is_owner_uid(auth.uid())) WITH CHECK (public._is_owner_uid(auth.uid()))', t || ' owner update', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR DELETE TO public USING (public._is_owner_uid(auth.uid()))', t || ' owner delete', t);
    EXECUTE format('REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.%I FROM PUBLIC, anon', t);
    EXECUTE format('REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.%I FROM authenticated', t);
  END LOOP;
END
$do$;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.admin_roles FROM PUBLIC, anon, authenticated;

-- B) Guard against a direct write from the API roles by any non-owner, even if a policy is added later.
CREATE OR REPLACE FUNCTION public._trg_admin_tables_owner_write()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user IN ('authenticated', 'anon') AND NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_admin_tables_owner_write() FROM PUBLIC, anon, authenticated;
DO $do$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['admin_management','admin_permission_grants','admin_region_assignments'] LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS aa_owner_write_guard ON public.%I', t);
    EXECUTE format('CREATE TRIGGER aa_owner_write_guard BEFORE INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public._trg_admin_tables_owner_write()', t);
  END LOOP;
END
$do$;

-- public.admin_apply_role_template(uuid, text, text)
ALTER FUNCTION public.admin_apply_role_template(uuid, text, text) RENAME TO _legacy_admin_apply_role_template;
REVOKE ALL ON FUNCTION public._legacy_admin_apply_role_template(uuid, text, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.admin_apply_role_template(p_admin_id uuid, p_role_key text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_admin_apply_role_template(p_admin_id => p_admin_id, p_role_key => p_role_key, p_reason => p_reason);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_apply_role_template(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_apply_role_template(uuid, text, text) TO authenticated, service_role;

-- public.admin_assign_region_by_id(text, uuid, text)
ALTER FUNCTION public.admin_assign_region_by_id(text, uuid, text) RENAME TO _legacy_admin_assign_region_by_id;
REVOKE ALL ON FUNCTION public._legacy_admin_assign_region_by_id(text, uuid, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.admin_assign_region_by_id(p_email text, p_region_id uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_admin_assign_region_by_id(p_email => p_email, p_region_id => p_region_id, p_scope => p_scope);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_assign_region_by_id(text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_assign_region_by_id(text, uuid, text) TO authenticated, service_role;

-- public.admin_promote_and_configure_member(uuid, text, uuid, text[])
ALTER FUNCTION public.admin_promote_and_configure_member(uuid, text, uuid, text[]) RENAME TO _legacy_admin_promote_and_configure_member;
REVOKE ALL ON FUNCTION public._legacy_admin_promote_and_configure_member(uuid, text, uuid, text[]) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.admin_promote_and_configure_member(p_member_id uuid, p_role text, p_region_id uuid DEFAULT NULL::uuid, p_permissions text[] DEFAULT NULL::text[])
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

-- public.admin_set_user_role(uuid, text)
ALTER FUNCTION public.admin_set_user_role(uuid, text) RENAME TO _legacy_admin_set_user_role;
REVOKE ALL ON FUNCTION public._legacy_admin_set_user_role(uuid, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.admin_set_user_role(p_user_id uuid, p_role text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_admin_set_user_role(p_user_id => p_user_id, p_role => p_role);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_set_user_role(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_user_role(uuid, text) TO authenticated, service_role;

-- public.assign_admin_region(uuid, uuid, text)
ALTER FUNCTION public.assign_admin_region(uuid, uuid, text) RENAME TO _legacy_assign_admin_region;
REVOKE ALL ON FUNCTION public._legacy_assign_admin_region(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.assign_admin_region(p_admin_id uuid, p_region_id uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_assign_admin_region(p_admin_id => p_admin_id, p_region_id => p_region_id, p_scope => p_scope);
END;
$function$;
REVOKE ALL ON FUNCTION public.assign_admin_region(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_admin_region(uuid, uuid, text) TO authenticated, service_role;

-- public.assign_admin_region(text, text, text)
ALTER FUNCTION public.assign_admin_region(text, text, text) RENAME TO _legacy_assign_admin_region;
REVOKE ALL ON FUNCTION public._legacy_assign_admin_region(text, text, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.assign_admin_region(p_email text, p_region text, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_assign_admin_region(p_email => p_email, p_region => p_region, p_scope => p_scope);
END;
$function$;
REVOKE ALL ON FUNCTION public.assign_admin_region(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_admin_region(text, text, text) TO authenticated, service_role;

-- public.assign_admin_role(uuid, text, text)
ALTER FUNCTION public.assign_admin_role(uuid, text, text) RENAME TO _legacy_assign_admin_role;
REVOKE ALL ON FUNCTION public._legacy_assign_admin_role(uuid, text, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.assign_admin_role(p_admin_id uuid, p_new_role text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_assign_admin_role(p_admin_id => p_admin_id, p_new_role => p_new_role, p_reason => p_reason);
END;
$function$;
REVOKE ALL ON FUNCTION public.assign_admin_role(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_admin_role(uuid, text, text) TO authenticated, service_role;

-- public.assign_admin_role(text, text, text)
ALTER FUNCTION public.assign_admin_role(text, text, text) RENAME TO _legacy_assign_admin_role;
REVOKE ALL ON FUNCTION public._legacy_assign_admin_role(text, text, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.assign_admin_role(p_email text, p_role text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_assign_admin_role(p_email => p_email, p_role => p_role, p_reason => p_reason);
END;
$function$;
REVOKE ALL ON FUNCTION public.assign_admin_role(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_admin_role(text, text, text) TO authenticated, service_role;

-- public.change_admin_supervisor(uuid, uuid, text)
ALTER FUNCTION public.change_admin_supervisor(uuid, uuid, text) RENAME TO _legacy_change_admin_supervisor;
REVOKE ALL ON FUNCTION public._legacy_change_admin_supervisor(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.change_admin_supervisor(p_admin_id uuid, p_new_supervisor_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_change_admin_supervisor(p_admin_id => p_admin_id, p_new_supervisor_id => p_new_supervisor_id, p_reason => p_reason);
END;
$function$;
REVOKE ALL ON FUNCTION public.change_admin_supervisor(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.change_admin_supervisor(uuid, uuid, text) TO authenticated, service_role;

-- public.create_admin_account(uuid, uuid, uuid, text)
ALTER FUNCTION public.create_admin_account(uuid, uuid, uuid, text) RENAME TO _legacy_create_admin_account;
REVOKE ALL ON FUNCTION public._legacy_create_admin_account(uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.create_admin_account(p_user_id uuid, p_supervisor_id uuid DEFAULT NULL::uuid, p_region_id uuid DEFAULT NULL::uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_create_admin_account(p_user_id => p_user_id, p_supervisor_id => p_supervisor_id, p_region_id => p_region_id, p_scope => p_scope);
END;
$function$;
REVOKE ALL ON FUNCTION public.create_admin_account(uuid, uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_admin_account(uuid, uuid, uuid, text) TO authenticated, service_role;

-- public.deactivate_admin(uuid, text)
ALTER FUNCTION public.deactivate_admin(uuid, text) RENAME TO _legacy_deactivate_admin;
REVOKE ALL ON FUNCTION public._legacy_deactivate_admin(uuid, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.deactivate_admin(p_admin_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_deactivate_admin(p_admin_id => p_admin_id, p_reason => p_reason);
END;
$function$;
REVOKE ALL ON FUNCTION public.deactivate_admin(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.deactivate_admin(uuid, text) TO authenticated, service_role;

-- public.grant_admin_permission(uuid, text)
ALTER FUNCTION public.grant_admin_permission(uuid, text) RENAME TO _legacy_grant_admin_permission;
REVOKE ALL ON FUNCTION public._legacy_grant_admin_permission(uuid, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.grant_admin_permission(p_admin_id uuid, p_permission text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_grant_admin_permission(p_admin_id => p_admin_id, p_permission => p_permission);
END;
$function$;
REVOKE ALL ON FUNCTION public.grant_admin_permission(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.grant_admin_permission(uuid, text) TO authenticated, service_role;

-- public.reactivate_admin(uuid, text)
ALTER FUNCTION public.reactivate_admin(uuid, text) RENAME TO _legacy_reactivate_admin;
REVOKE ALL ON FUNCTION public._legacy_reactivate_admin(uuid, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.reactivate_admin(p_admin_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_reactivate_admin(p_admin_id => p_admin_id, p_reason => p_reason);
END;
$function$;
REVOKE ALL ON FUNCTION public.reactivate_admin(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reactivate_admin(uuid, text) TO authenticated, service_role;

-- public.revoke_admin_permission(uuid, text)
ALTER FUNCTION public.revoke_admin_permission(uuid, text) RENAME TO _legacy_revoke_admin_permission;
REVOKE ALL ON FUNCTION public._legacy_revoke_admin_permission(uuid, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.revoke_admin_permission(p_admin_id uuid, p_permission text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_revoke_admin_permission(p_admin_id => p_admin_id, p_permission => p_permission);
END;
$function$;
REVOKE ALL ON FUNCTION public.revoke_admin_permission(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_admin_permission(uuid, text) TO authenticated, service_role;
