-- Rollback of 554. Restores the owner-only 534 wrappers for
-- grant_admin_permission(uuid,text) / revoke_admin_permission(uuid,text) and
-- removes the multi-role objects. Refuses while any extra role exists, so no
-- user silently loses a role: revoke them with owner_revoke_user_role first.
-- Grants written through the 3-argument functions keep their region_id; the
-- old 2-argument functions ignore it.
DO $r$
BEGIN
  IF to_regclass('public.user_roles') IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.user_roles) THEN
    RAISE EXCEPTION '554 rollback aborted: user_roles still has rows - revoke them first';
  END IF;
END
$r$;

-- Restore the baseline PK (admin_id, permission) only when no admin holds the same
-- permission in more than one scope; otherwise abort so no grant is lost silently.
DO $pk$
BEGIN
  IF EXISTS (SELECT 1 FROM public.admin_permission_grants
              GROUP BY admin_id, permission HAVING count(*) > 1) THEN
    RAISE EXCEPTION '554 rollback aborted: an admin holds one permission in several scopes - revoke the extra scoped rows first';
  END IF;
END
$pk$;
ALTER TABLE public.admin_permission_grants
  ADD CONSTRAINT admin_permission_grants_pkey PRIMARY KEY (admin_id, permission);

-- Restore the 361 body of the legacy promote function (its ON CONFLICT names the PK).
CREATE OR REPLACE FUNCTION public._legacy_admin_promote_and_configure_member(p_member_id uuid, p_role text, p_region_id uuid DEFAULT NULL::uuid, p_permissions text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_perm text;
BEGIN
  IF NOT public._is_country_admin_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  PERFORM public.assign_admin_role(p_member_id::text, p_role, 'Configured from Member Operations Center');

  IF p_region_id IS NOT NULL AND p_role NOT IN ('customer', 'driver', 'merchant', 'provider', 'delivery') THEN
    PERFORM public.admin_assign_region_by_id(p_member_id::text, p_region_id, 'descendants');
  END IF;

  IF p_permissions IS NOT NULL AND p_role NOT IN ('customer', 'driver', 'merchant', 'provider', 'delivery') THEN
    DELETE FROM public.admin_permission_grants
     WHERE admin_id = p_member_id
       AND NOT (permission = ANY(p_permissions));

    FOREACH v_perm IN ARRAY p_permissions LOOP
      IF public._valid_permission(v_perm) THEN
        INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by)
        VALUES (p_member_id, v_perm, auth.uid())
        ON CONFLICT (admin_id, permission) DO NOTHING;
      END IF;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'member_id', p_member_id,
    'role', p_role,
    'region_id', p_region_id
  );
END;
$function$;
REVOKE ALL ON FUNCTION public._legacy_admin_promote_and_configure_member(uuid, text, uuid, text[]) FROM PUBLIC, anon, authenticated;

-- Restore the baseline body of the legacy grant function.
CREATE OR REPLACE FUNCTION public._legacy_grant_admin_permission(p_admin_id uuid, p_permission text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public._is_active_admin_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Unknown permission';
  END IF;
  IF p_admin_id = auth.uid() THEN
    RAISE EXCEPTION 'Cannot grant a permission to yourself';
  END IF;
  -- grantor must possess the permission (or be owner); target must be an admin
  -- under the grantor's branch
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF NOT public.has_permission(p_permission) THEN
      RAISE EXCEPTION 'You do not hold this permission';
    END IF;
    IF NOT public.is_supervisor_of(auth.uid(), p_admin_id) THEN
      RAISE EXCEPTION 'Not authorized for this admin';
    END IF;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_management m
    JOIN public.users u ON u.id = m.admin_id
    WHERE m.admin_id = p_admin_id AND m.is_active AND u.role = 'admin'
  ) THEN
    RAISE EXCEPTION 'Not an active admin';
  END IF;

  INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by)
  VALUES (p_admin_id, p_permission, auth.uid())
  ON CONFLICT (admin_id, permission) DO NOTHING;

  PERFORM public.write_audit(
    'ADMIN_PERMISSION_GRANTED', 'admin_permission_grants', p_admin_id::text,
    jsonb_build_object('permission', p_permission));
END;
$function$;
REVOKE ALL ON FUNCTION public._legacy_grant_admin_permission(uuid, text) FROM PUBLIC, anon, authenticated;

DROP FUNCTION IF EXISTS public.grant_admin_permission(uuid, text, uuid);
DROP FUNCTION IF EXISTS public.revoke_admin_permission(uuid, text, uuid);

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

DROP FUNCTION IF EXISTS public.set_active_app_role(text);
DROP FUNCTION IF EXISTS public.my_roles();
DROP FUNCTION IF EXISTS public.owner_revoke_user_role(uuid, text, text);
DROP FUNCTION IF EXISTS public.owner_grant_user_role(uuid, text, text);
DROP FUNCTION IF EXISTS public._region_within(uuid, uuid);
DROP FUNCTION IF EXISTS public._owner_only_permission(text);
DROP TABLE IF EXISTS public.user_active_role;
DROP TABLE IF EXISTS public.user_roles;
UPDATE public.platform_settings SET feature_flags = feature_flags - 'multi_role_enabled';
