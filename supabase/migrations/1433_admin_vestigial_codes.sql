-- Migration 1433: retire the ADMIN_* permission family.
--
-- FINDING (admin panel measurement, 2026-12-26): the ADMIN_ prefix is a
-- retired family. Its six members today - ADMIN_CREATE, ADMIN_ASSIGN,
-- ADMIN_ROLE_ASSIGN, ADMIN_REGION_ASSIGN, ADMIN_SUPERVISOR_ASSIGN,
-- ADMIN_SUSPEND - are validated by _valid_permission, handed to every active
-- admin by _default_admin_permissions, rendered in the permission picker, and
-- consulted by no live guard anywhere. The one place
-- that ever read one - admin_apply_role_template's has_permission(
-- 'ADMIN_ROLE_ASSIGN') - is now _legacy_admin_apply_role_template, revoked
-- from authenticated by 534. Admin authority on the server is the owner plus
-- the supervisor tree plus region containment (534's fourteen owner-only
-- wrappers), not these codes.
--
-- A grantable permission that gates nothing is worse than no permission: it
-- tells an admin they were given authority they do not have. So the codes stay
-- in _valid_permission (recognised, so an old client cannot smuggle a typo
-- through as a new code) but they are no longer handed out by default and
-- grant_admin_permission refuses them.
--
-- Three parts land together, because any two of them is worse than none:
--   1. get_admin_permissions reports is_owner / is_country_admin so the web
--      shell can gate its nav on the rule the server actually applies.
--   2. the five codes leave the default set (this migration).
--   3. grant_admin_permission refuses them by PREFIX (this migration). The
--      check is LIKE 'ADMIN\_%', not a list of six, so a future code under
--      this prefix is refused without anyone choosing it - which is the
--      intent: the prefix names a kind of authority the server does not read,
--      so nothing under it may be granted.
-- Without part 1 the web nav's "holds any ADMIN_*" rule would go from always
-- true to always false and hide Admin Management and Region Scope from every
-- admin, including the owner.
--
-- DEPLOY ORDER: the admin web build ships before or together with this
-- migration, never after. The old web build gates two of its sections on the
-- ADMIN_* codes this migration stops handing out, so while an old build is
-- live against a migrated database a country admin loses Admin Management and
-- every admin loses Region Scope, until the new build lands. The reverse
-- window is harmless: a new build against an old server reads is_owner and
-- is_country_admin as absent, treats the lookup as unresolved, and shows every
-- section - which is exactly today's behaviour. Only one direction of that
-- window bites, which is why the order is not optional.
--
-- Rollback: supabase/rollback/1433_admin_vestigial_codes_rollback.sql
-- Security reviewer GO is required before this is applied to prod.


CREATE OR REPLACE FUNCTION public._default_admin_permissions()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT ARRAY[
    -- 1433: the ADMIN_* family is gone from the default set. Nothing on the
    -- server consults these codes (534 made every delegation RPC owner-only),
    -- so handing them to every admin only told them they had authority they
    -- did not have. Admin authority is the supervisor tree plus the owner.
    'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
    'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'EMERGENCY_VIEW', 'OFFER_CREATE', 'OFFER_REVIEW',
    'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW',
    'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
  ]::text[];
$function$;
CREATE OR REPLACE FUNCTION public.get_admin_permissions(p_admin_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_grants text[];
  v_default text[];
  v_effective text[];
  v_all text[] := ARRAY[
    -- 1433: the ADMIN_* family is retired, so it is not in the owner's set
    -- either. Nobody may hold what nobody enforces.
    'MEMBER_VIEW','MEMBER_VIEW_LOCATION','MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS','MEMBER_VIEW_TIMELINE','MEMBER_VIEW_DOCUMENTS',
    'MEMBER_MODERATE','MEMBER_WARN','MEMBER_RESTRICT','MEMBER_SUSPEND',
    'MEMBER_BAN','MEMBER_DELETE',
    'EMERGENCY_VIEW','EMERGENCY_AUDIO',
    'OFFER_CREATE','OFFER_REVIEW','OFFER_APPROVE','OFFER_PUBLISH',
    'PLATFORM_REVENUE',
    'FINANCIAL_VIEW','FINANCIAL_SETTLEMENT_APPROVE','FINANCIAL_TOPUP_APPROVE',
    'FINANCIAL_WALLET_MANAGE','FINANCIAL_COLLECT',
    'ORDER_VIEW','ORDER_MANAGE','ORDER_DISPATCH','ORDER_CANCEL',
    'MERCHANT_VIEW','MERCHANT_APPROVE','MERCHANT_SUSPEND','MERCHANT_EDIT',
    'DRIVER_VIEW','DRIVER_APPROVE','DRIVER_VERIFY','DRIVER_SUSPEND',
    'ESCALATION_VIEW','ESCALATION_RESOLVE',
    'SETTINGS_VIEW','SETTINGS_EDIT',
    'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT'
  ];
  v_default_set text[] := public._default_admin_permissions();
BEGIN
  IF v_actor IS NULL THEN
    RETURN jsonb_build_object('authorized', false, 'grants', '[]'::jsonb, 'effective', '[]'::jsonb);
  END IF;
  IF NOT (public._is_owner_uid(v_actor)
          OR v_actor = p_admin_id
          OR public.is_supervisor_of(v_actor, p_admin_id)) THEN
    RETURN jsonb_build_object('authorized', false, 'grants', '[]'::jsonb, 'effective', '[]'::jsonb);
  END IF;

  SELECT COALESCE(array_agg(permission ORDER BY permission), ARRAY[]::text[])
    INTO v_grants
    FROM public.admin_permission_grants
   WHERE admin_id = p_admin_id;

  IF public._is_owner_uid(p_admin_id) THEN
    v_effective := v_all;
  ELSIF public._is_active_admin_uid(p_admin_id) THEN
    v_effective := v_default_set || v_grants;
  ELSE
    v_effective := v_grants;
  END IF;

  SELECT array_agg(DISTINCT x) INTO v_effective FROM unnest(v_effective) x;

  RETURN jsonb_build_object(
    'authorized', true,
    'grants', to_jsonb(v_grants),
    'effective', to_jsonb(v_effective),
    -- 1433: the caller's own authority, so the UI can gate a screen on the
    -- rule the server actually applies instead of on a permission code that
    -- no guard reads. About the CALLER, never about p_admin_id.
    'is_owner', public._is_owner_uid(v_actor),
    'is_country_admin', public._is_country_admin_uid(v_actor)
  );
END;
$function$;
CREATE OR REPLACE FUNCTION public.grant_admin_permission(p_admin_id uuid, p_permission text, p_region_id uuid DEFAULT NULL::uuid)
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
  -- 1433: recognised, never granted. These codes gate nothing on the server -
  -- admin authority follows the supervisor tree and the owner - so a stored
  -- grant would only tell its holder they have authority they do not have.
  -- Refused for the owner too: nobody may hold what nobody enforces.
  IF p_permission LIKE 'ADMIN\_%' THEN
    RAISE EXCEPTION 'Permission % is not delegable: admin authority follows the supervisor tree and the owner', p_permission
      USING ERRCODE = '42501';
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