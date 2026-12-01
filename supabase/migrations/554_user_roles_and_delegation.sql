-- 554: several roles per user (additive, explicit owner action only) and
-- single-permission grant/revoke with real delegation.
--
-- DESIGN
--   * users.role stays THE primary role. Every RLS policy and function in the
--     repo reads it; none of them change. user_roles holds ADDITIONAL roles
--     only, so a second role never alters what RLS sees for the primary role.
--     The second role's server-side authority comes from its own profile rows
--     (merchants/drivers/...), created by the existing approval flow.
--   * Nothing grants a second role automatically: decide_work_request,
--     triggers and backfills do not touch user_roles. The only writer is
--     owner_grant_user_role (owner only), and it refuses while
--     platform_settings.feature_flags.multi_role_enabled is not true. The
--     flag ships FALSE; flipping it is the owner's step in the same release
--     as the client role list and app switch (no second role may exist
--     before those ship).
--   * The app switch is client-only: set_active_app_role records which of the
--     caller's own roles the client should open. users.role is not touched.
--   * Demotion of an admin (553) keeps clearing admin grants; it never
--     touches user_roles (additive-only: extra roles are removed only by
--     owner_revoke_user_role).
--
-- DELEGATION (replaces the owner-only 534 wrappers, which blocked all of it)
--   grant_admin_permission(p_admin_id, p_permission, p_region_id DEFAULT NULL)
--     owner: any valid permission, any region (NULL = unscoped, as before).
--     active admin (non-owner): ALL of
--       - holds p_permission by an EXPLICIT grant row (the default in-scope
--         matrix does not count) whose region is NULL or contains p_region;
--       - p_region_id is given, is in the actor's region scope and in the
--         target's own scope;
--       - actor supervises the target; target is an active admin;
--       - p_permission is not owner-only (see _owner_only_permission);
--       - never to themselves.
--   revoke_admin_permission(p_admin_id, p_permission, p_region_id DEFAULT NULL)
--     owner: any. Delegate: supervises the target, permission not owner-only,
--     and only rows whose region is set and inside the actor's scope
--     (unscoped rows stay owner-only). VERIFICATION_GRANT stays owner-only
--     through the 477 triggers as well.
--   Owner-only set (when unsure: owner-only): FINANCIAL_*, PLATFORM_REVENUE,
--   VERIFICATION_GRANT, MEMBER_BAN, MEMBER_DELETE, ADMIN_*, SETTINGS_EDIT,
--   OFFER_APPROVE, OFFER_PUBLISH, ORDER_CANCEL, EMERGENCY_AUDIO, MEMBER_MODERATE,
--   MEMBER_VIEW_DOCUMENTS, MEMBER_VIEW_LOCATION, MEMBER_VIEW_CHAT_HISTORY,
--   AUDIT_LOG_VIEW.
--
-- Pre-image md5 (pg_get_functiondef) on prod, read-only, 2026-12-01 (security):
--   d479670dc4a7846106f0a34aac53f825  grant_admin_permission(uuid,text)
--   8f394698d76b3e642f5ae8e7295244d0  revoke_admin_permission(uuid,text)
--   97b74567099b9982f38925e06fc965d1  _legacy_grant_admin_permission(uuid,text)
--   6b788444433fdb572786c9aff59feb12  _legacy_revoke_admin_permission(uuid,text)
--   7b6784bf7fe6fb175bcc41618b5928ba  has_permission(text,uuid,uuid)
--   ace5b97a5cf2a70a91823921b93480b0  _valid_permission(text)
--   160e24cdb4d3f257bfb8ffd74d4680aa  _region_in_scope(uuid,uuid)
--   b95440bb4c711468c613de6d58d2fe21  is_supervisor_of(uuid,uuid)
-- The DO guard refuses to run against any other pre-image, and refuses if
-- user_roles / user_active_role already exist.

DO $a0$
BEGIN
  IF md5(pg_get_functiondef('public.grant_admin_permission(uuid,text)'::regprocedure))
     <> 'd479670dc4a7846106f0a34aac53f825' THEN
    RAISE EXCEPTION '554 aborted: grant_admin_permission pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF md5(pg_get_functiondef('public.revoke_admin_permission(uuid,text)'::regprocedure))
     <> '8f394698d76b3e642f5ae8e7295244d0' THEN
    RAISE EXCEPTION '554 aborted: revoke_admin_permission pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF md5(pg_get_functiondef('public._legacy_grant_admin_permission(uuid,text)'::regprocedure))
     <> '97b74567099b9982f38925e06fc965d1' THEN
    RAISE EXCEPTION '554 aborted: _legacy_grant_admin_permission pre-image md5 mismatch';
  END IF;
  IF md5(pg_get_functiondef('public._legacy_revoke_admin_permission(uuid,text)'::regprocedure))
     <> '6b788444433fdb572786c9aff59feb12' THEN
    RAISE EXCEPTION '554 aborted: _legacy_revoke_admin_permission pre-image md5 mismatch';
  END IF;
  IF md5(pg_get_functiondef('public.has_permission(text,uuid,uuid)'::regprocedure))
     <> '7b6784bf7fe6fb175bcc41618b5928ba' THEN
    RAISE EXCEPTION '554 aborted: has_permission pre-image md5 mismatch';
  END IF;
  IF md5(pg_get_functiondef('public._valid_permission(text)'::regprocedure))
     <> 'ace5b97a5cf2a70a91823921b93480b0' THEN
    RAISE EXCEPTION '554 aborted: _valid_permission pre-image md5 mismatch';
  END IF;
  IF md5(pg_get_functiondef('public._region_in_scope(uuid,uuid)'::regprocedure))
     <> '160e24cdb4d3f257bfb8ffd74d4680aa' THEN
    RAISE EXCEPTION '554 aborted: _region_in_scope pre-image md5 mismatch';
  END IF;
  IF md5(pg_get_functiondef('public.is_supervisor_of(uuid,uuid)'::regprocedure))
     <> 'b95440bb4c711468c613de6d58d2fe21' THEN
    RAISE EXCEPTION '554 aborted: is_supervisor_of pre-image md5 mismatch';
  END IF;
  -- the promote function this migration redefines (pin from security, matches migration 361)
  IF md5(pg_get_functiondef('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])'::regprocedure))
     <> '69c63b2b190eceb1a7492ccb9cab657c' THEN
    RAISE EXCEPTION '554 aborted: _legacy_admin_promote_and_configure_member pre-image md5 mismatch';
  END IF;
  -- the PK to drop must be exactly (admin_id, permission) and uni_admin_perm must exist
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint c
     WHERE c.conrelid = 'public.admin_permission_grants'::regclass
       AND c.conname = 'admin_permission_grants_pkey' AND c.contype = 'p'
       AND pg_get_constraintdef(c.oid) = 'PRIMARY KEY (admin_id, permission)'
  ) THEN
    RAISE EXCEPTION '554 aborted: admin_permission_grants_pkey is not PRIMARY KEY (admin_id, permission)';
  END IF;
  IF to_regclass('public.uni_admin_perm') IS NULL THEN
    RAISE EXCEPTION '554 aborted: uni_admin_perm index is missing';
  END IF;
  IF to_regclass('public.user_roles') IS NOT NULL
     OR to_regclass('public.user_active_role') IS NOT NULL THEN
    RAISE EXCEPTION '554 aborted: user_roles / user_active_role already exist';
  END IF;
  IF to_regprocedure('public.grant_admin_permission(uuid,text,uuid)') IS NOT NULL
     OR to_regprocedure('public.revoke_admin_permission(uuid,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '554 aborted: 3-argument grant/revoke already exist';
  END IF;
END
$a0$;

-- ---------------------------------------------------------------- tables --

CREATE TABLE public.user_roles (
  user_id    uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  role       text NOT NULL CHECK (role IN ('merchant','driver','delivery','provider')),
  granted_by uuid REFERENCES public.users(id) ON DELETE SET NULL,
  granted_at timestamptz NOT NULL DEFAULT now(),
  reason     text,
  PRIMARY KEY (user_id, role)
);
COMMENT ON TABLE public.user_roles IS
  '554: ADDITIONAL app roles of a user. users.role stays the primary role read by RLS. Written only by owner_grant_user_role / owner_revoke_user_role.';
ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.user_roles FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.user_roles TO authenticated;
GRANT ALL ON public.user_roles TO service_role;
CREATE POLICY user_roles_select_own_or_owner ON public.user_roles
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public._is_owner_uid(auth.uid()));

CREATE TABLE public.user_active_role (
  user_id    uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  role       text NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.user_active_role IS
  '554: which of the caller''s own roles the client opens (app switch). Client state only; never read by RLS.';
ALTER TABLE public.user_active_role ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.user_active_role FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.user_active_role TO authenticated;
GRANT ALL ON public.user_active_role TO service_role;
CREATE POLICY user_active_role_select_own ON public.user_active_role
  FOR SELECT TO authenticated USING (user_id = auth.uid());

-- Flag ships false. feature_flags is owner-only for API callers; this runs as
-- the migration role (auth.uid() NULL) so the 442 guard stays out of the way.
UPDATE public.platform_settings
   SET feature_flags = feature_flags || jsonb_build_object('multi_role_enabled', false)
 WHERE NOT (feature_flags ? 'multi_role_enabled');

-- ---------------------------------------------------------------- helpers --

CREATE OR REPLACE FUNCTION public._owner_only_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p_permission LIKE 'FINANCIAL\_%'
      OR p_permission LIKE 'ADMIN\_%'
      OR p_permission IN (
           'PLATFORM_REVENUE', 'VERIFICATION_GRANT', 'MEMBER_BAN',
           'MEMBER_DELETE', 'SETTINGS_EDIT', 'OFFER_APPROVE',
           'OFFER_PUBLISH', 'ORDER_CANCEL', 'EMERGENCY_AUDIO',
           'MEMBER_MODERATE', 'MEMBER_VIEW_DOCUMENTS', 'MEMBER_VIEW_LOCATION',
           'MEMBER_VIEW_CHAT_HISTORY', 'AUDIT_LOG_VIEW'
         );
$function$;
REVOKE ALL ON FUNCTION public._owner_only_permission(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._owner_only_permission(text) TO service_role;

-- True when p_region is p_ancestor itself or one of its descendants.
CREATE OR REPLACE FUNCTION public._region_within(p_ancestor uuid, p_region uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p_ancestor IS NOT NULL AND p_region IS NOT NULL AND EXISTS (
    WITH RECURSIVE covered AS (
      SELECT id FROM public.regions WHERE id = p_ancestor
      UNION ALL
      SELECT r.id FROM public.regions r JOIN covered c ON r.parent_region_id = c.id
    )
    SELECT 1 FROM covered WHERE id = p_region
  );
$function$;
REVOKE ALL ON FUNCTION public._region_within(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._region_within(uuid, uuid) TO service_role;

-- ------------------------------------------------------------ role RPCs --

CREATE OR REPLACE FUNCTION public.owner_grant_user_role(p_user uuid, p_role text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_primary text;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  IF COALESCE((SELECT (feature_flags ->> 'multi_role_enabled')::boolean
                 FROM public.platform_settings LIMIT 1), false) IS NOT TRUE THEN
    RAISE EXCEPTION 'multi-role is not enabled yet' USING ERRCODE = 'P0001';
  END IF;
  IF p_role IS NULL OR p_role NOT IN ('merchant','driver','delivery','provider') THEN
    RAISE EXCEPTION 'Invalid role';
  END IF;
  SELECT role INTO v_primary FROM public.users WHERE id = p_user;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User not found';
  END IF;
  -- allowlist, not a denylist: only these primary roles may take extra roles
  IF v_primary IS NULL OR v_primary NOT IN ('customer','merchant','driver','provider','delivery') THEN
    RAISE EXCEPTION 'This account type cannot hold extra app roles';
  END IF;
  IF v_primary = p_role THEN
    RAISE EXCEPTION 'Already the primary role';
  END IF;

  INSERT INTO public.user_roles (user_id, role, granted_by, reason)
  VALUES (p_user, p_role, auth.uid(), p_reason)
  ON CONFLICT (user_id, role) DO NOTHING;

  IF FOUND THEN
    PERFORM public.write_audit(
      'USER_ROLE_GRANTED', 'user_roles', p_user::text,
      jsonb_build_object('actor', auth.uid()::text, 'role', p_role,
                         'primary_role', v_primary, 'reason', p_reason));
    INSERT INTO public.notifications (user_id, title, body, type, data, idempotency_key)
    VALUES (
      p_user,
      'New role added',
      'You can now switch to your ' || p_role || ' account from your profile.',
      'role_granted',
      jsonb_build_object('role', p_role),
      'user-role-granted-' || p_user::text || '-' || p_role || '-' || gen_random_uuid()::text
    )
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_grant_user_role(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_grant_user_role(uuid, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.owner_revoke_user_role(p_user uuid, p_role text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.user_roles WHERE user_id = p_user AND role = p_role;
  IF FOUND THEN
    -- the removed role can no longer be the active one
    DELETE FROM public.user_active_role WHERE user_id = p_user AND role = p_role;
    PERFORM public.write_audit(
      'USER_ROLE_REVOKED', 'user_roles', p_user::text,
      jsonb_build_object('actor', auth.uid()::text, 'role', p_role, 'reason', p_reason));
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_revoke_user_role(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_revoke_user_role(uuid, text, text) TO authenticated, service_role;

-- The client role list: {primary, extra: [...], active}.
CREATE OR REPLACE FUNCTION public.my_roles()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE WHEN auth.uid() IS NULL THEN NULL ELSE jsonb_build_object(
    'primary', (SELECT u.role FROM public.users u WHERE u.id = auth.uid()),
    'extra', COALESCE((SELECT jsonb_agg(DISTINCT r.role ORDER BY r.role)
                         FROM public.user_roles r
                        WHERE r.user_id = auth.uid()
                          AND r.role IS DISTINCT FROM
                              (SELECT u.role FROM public.users u WHERE u.id = auth.uid())),
                      '[]'::jsonb),
    'active', (SELECT a.role FROM public.user_active_role a WHERE a.user_id = auth.uid())
  ) END;
$function$;
REVOKE ALL ON FUNCTION public.my_roles() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_roles() TO authenticated, service_role;

-- The app switch. Client state only: users.role is never touched.
CREATE OR REPLACE FUNCTION public.set_active_app_role(p_role text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_primary text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT role INTO v_primary FROM public.users WHERE id = auth.uid();
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User not found';
  END IF;
  IF p_role IS DISTINCT FROM v_primary
     AND NOT EXISTS (SELECT 1 FROM public.user_roles
                      WHERE user_id = auth.uid() AND role = p_role) THEN
    RAISE EXCEPTION 'You do not hold this role' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.user_active_role (user_id, role, updated_at)
  VALUES (auth.uid(), p_role, now())
  ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role, updated_at = now();
END;
$function$;
REVOKE ALL ON FUNCTION public.set_active_app_role(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_active_app_role(text) TO authenticated, service_role;

-- ------------------------------------------- one row per (admin, permission, scope) --
-- The baseline PK (admin_id, permission) ignores region, so the same permission
-- could never be granted in two regions, nor an unscoped owner row beside a
-- region row. uni_admin_perm (admin_id, permission, COALESCE(region_id, nil))
-- takes over as the uniqueness rule. Anything that named the old PK as an
-- ON CONFLICT target breaks; the only live one is the legacy promote function.
ALTER TABLE public.admin_permission_grants DROP CONSTRAINT admin_permission_grants_pkey;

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
        -- 554: the (admin_id, permission) PK is gone, so there is no conflict
        -- target to name; skip when the admin already has any row for it.
        INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by)
        SELECT p_member_id, v_perm, auth.uid()
         WHERE NOT EXISTS (SELECT 1 FROM public.admin_permission_grants g
                            WHERE g.admin_id = p_member_id AND g.permission = v_perm)
        ON CONFLICT DO NOTHING;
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

-- The dead legacy grant function names the PK too; same one-line change so it
-- is not a trap if anyone re-enables it. Still revoked from authenticated.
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
  ON CONFLICT DO NOTHING;  -- 554: no (admin_id, permission) PK to name any more

  PERFORM public.write_audit(
    'ADMIN_PERMISSION_GRANTED', 'admin_permission_grants', p_admin_id::text,
    jsonb_build_object('permission', p_permission));
END;
$function$;
REVOKE ALL ON FUNCTION public._legacy_grant_admin_permission(uuid, text) FROM PUBLIC, anon, authenticated;

-- --------------------------------------------- single-permission delegation --

DROP FUNCTION public.grant_admin_permission(uuid, text);
CREATE FUNCTION public.grant_admin_permission(p_admin_id uuid, p_permission text, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_owner boolean;
  v_rows integer;
BEGIN
  IF v_actor IS NULL OR NOT public._is_active_admin_uid(v_actor) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Unknown permission';
  END IF;
  IF p_admin_id = v_actor THEN
    RAISE EXCEPTION 'Cannot grant a permission to yourself';
  END IF;
  v_owner := public._is_owner_uid(v_actor);

  IF NOT v_owner THEN
    IF public._owner_only_permission(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;
    IF p_region_id IS NULL THEN
      RAISE EXCEPTION 'A region is required' USING ERRCODE = '42501';
    END IF;
    IF NOT public.is_supervisor_of(v_actor, p_admin_id) THEN
      RAISE EXCEPTION 'Not authorized for this admin' USING ERRCODE = '42501';
    END IF;
    IF NOT public._region_in_scope(v_actor, p_region_id)
       OR NOT public._region_in_scope(p_admin_id, p_region_id) THEN
      RAISE EXCEPTION 'Region is outside scope' USING ERRCODE = '42501';
    END IF;
    -- the actor must hold this very permission by an explicit grant that
    -- covers the region (the default in-scope matrix does not count)
    IF NOT EXISTS (
      SELECT 1 FROM public.admin_permission_grants g
       WHERE g.admin_id = v_actor AND g.permission = p_permission
         AND (g.region_id IS NULL OR public._region_within(g.region_id, p_region_id))
    ) THEN
      RAISE EXCEPTION 'You do not hold this permission' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.admin_management m
    JOIN public.users u ON u.id = m.admin_id
    WHERE m.admin_id = p_admin_id AND m.is_active AND u.role = 'admin'
  ) THEN
    RAISE EXCEPTION 'Not an active admin';
  END IF;

  INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by, region_id)
  VALUES (p_admin_id, p_permission, v_actor, p_region_id)
  ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    -- Nothing was written. The baseline PK (admin_id, permission) ignores
    -- region, so a row for another region (or an unscoped one) blocks this
    -- insert. Never report success for a grant that did not land.
    IF EXISTS (
      SELECT 1 FROM public.admin_permission_grants g
       WHERE g.admin_id = p_admin_id AND g.permission = p_permission
         AND g.region_id IS NOT DISTINCT FROM p_region_id
    ) THEN
      RETURN;  -- the exact grant already exists: idempotent, no audit
    END IF;
    RAISE EXCEPTION 'A grant of this permission already exists for this admin in a different scope; revoke it first'
      USING ERRCODE = '23505';
  END IF;

  PERFORM public.write_audit(
    'ADMIN_PERMISSION_GRANTED', 'admin_permission_grants', p_admin_id::text,
    jsonb_build_object('actor', v_actor::text, 'permission', p_permission,
                       'region_id', p_region_id, 'delegated', NOT v_owner));
END;
$function$;
REVOKE ALL ON FUNCTION public.grant_admin_permission(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.grant_admin_permission(uuid, text, uuid) TO authenticated, service_role;

DROP FUNCTION public.revoke_admin_permission(uuid, text);
CREATE FUNCTION public.revoke_admin_permission(p_admin_id uuid, p_permission text, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_owner boolean;
  v_deleted int;
BEGIN
  IF v_actor IS NULL OR NOT public._is_active_admin_uid(v_actor) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_admin_id = v_actor THEN
    RAISE EXCEPTION 'Cannot revoke a permission from yourself';
  END IF;
  v_owner := public._is_owner_uid(v_actor);

  IF NOT v_owner THEN
    IF public._owner_only_permission(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;
    IF NOT public.is_supervisor_of(v_actor, p_admin_id) THEN
      RAISE EXCEPTION 'Not authorized for this admin' USING ERRCODE = '42501';
    END IF;
  END IF;

  DELETE FROM public.admin_permission_grants g
   WHERE g.admin_id = p_admin_id
     AND g.permission = p_permission
     AND (p_region_id IS NULL OR g.region_id = p_region_id)
     AND (v_owner
          OR (g.region_id IS NOT NULL AND public._region_in_scope(v_actor, g.region_id)));
  GET DIAGNOSTICS v_deleted = ROW_COUNT;

  IF v_deleted > 0 THEN
    PERFORM public.write_audit(
      'ADMIN_PERMISSION_REVOKED', 'admin_permission_grants', p_admin_id::text,
      jsonb_build_object('actor', v_actor::text, 'permission', p_permission,
                         'region_id', p_region_id, 'rows', v_deleted,
                         'delegated', NOT v_owner));
  ELSIF NOT v_owner THEN
    RAISE EXCEPTION 'Nothing to revoke in your scope' USING ERRCODE = '42501';
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public.revoke_admin_permission(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_admin_permission(uuid, text, uuid) TO authenticated, service_role;
