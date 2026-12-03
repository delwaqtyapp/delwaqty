-- 648: admin permission fixes (admin web audit, 2026-12-03).
--
-- F1 -- has_permission ignored admin_permission_grants.region_id: since 603
--   H6 a regional admin's grants are region-scoped rows, yet a grant for
--   region A satisfied has_permission(p, region B) for any B inside the
--   admin's own scope. Now, when a region is given, a grant row counts only
--   if its region_id IS NULL or contains that region. A NULL p_region_id
--   keeps the old behaviour (any row counts) so no existing caller breaks.
--   Owner path is untouched (returns true before this point).
-- F4 -- get_admin_permissions listed only 24 of the 49 codes for the owner,
--   so the owner's profile and the client permission set showed FINANCIAL_*,
--   ORDER_*, MERCHANT_*, DRIVER_*, SETTINGS_*, AUDIT_LOG_VIEW, ANALYTICS_VIEW,
--   PLATFORM_REVENUE and VERIFICATION_GRANT as missing. The owner set is now
--   the full _valid_permission vocabulary. Display only: has_permission
--   already returns true for the owner for every code.
--
-- Pre-image: has_permission(text,uuid,uuid) md5 7b6784bf7fe6fb175bcc41618b5928ba
--   (the pin 554 used; 603 did not touch it). get_admin_permissions is
--   guarded by body content (baseline, never redefined); SECURITY: please pin
--   its md5 from prod before apply.
-- Rollback: supabase/rollback/648_admin_permission_region_and_owner_set_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF md5(pg_get_functiondef('public.has_permission(text,uuid,uuid)'::regprocedure))
     <> '7b6784bf7fe6fb175bcc41618b5928ba' THEN
    RAISE EXCEPTION '648 aborted: has_permission pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF position('''OFFER_PUBLISH''' || E'\n  ];' in pg_get_functiondef('public.get_admin_permissions(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '648 aborted: get_admin_permissions pre-image differs from baseline';
  END IF;
  IF to_regprocedure('public._region_within(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '648 aborted: _region_within missing (554 not applied?)';
  END IF;
END
$a0$;

CREATE OR REPLACE FUNCTION public.has_permission(p_permission text, p_region_id uuid DEFAULT NULL::uuid, p_target_admin_id uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_granted boolean;
  v_default_in_scope boolean;
BEGIN
  IF v_actor IS NULL OR p_permission IS NULL OR btrim(p_permission) = '' THEN
    RETURN false;
  END IF;

  -- Owner has absolute, universal authority across every permission
  IF public._is_owner_uid(v_actor) THEN
    RETURN true;
  END IF;

  -- Validate permission vocabulary for non-owner admins
  IF NOT public._valid_permission(p_permission) THEN
    RETURN false;
  END IF;

  IF NOT public._is_active_admin_uid(v_actor) THEN
    RETURN false;
  END IF;

  -- Geographic scope gate
  IF p_region_id IS NOT NULL AND NOT public._region_in_scope(v_actor, p_region_id) THEN
    RETURN false;
  END IF;

  -- Unassigned admins have no regional footprint: with a NULL region there is
  -- nothing to scope-check against, so deny (the owner returned above).
  IF p_region_id IS NULL AND NOT EXISTS (
    SELECT 1 FROM public.admin_region_assignments a WHERE a.admin_id = v_actor
  ) THEN
    RETURN false;
  END IF;

  -- Target-admin gate (ADMIN_* actions are always supervisor-scoped)
  IF p_target_admin_id IS NOT NULL
     AND NOT public.is_supervisor_of(v_actor, p_target_admin_id) THEN
    RETURN false;
  END IF;

  -- Explicit grant check
  -- 648: a region-scoped grant only counts for the region it covers. With a
  -- region given, the row must be unscoped or contain that region. With no
  -- region given the behaviour is unchanged (any row counts).
  SELECT EXISTS (
    SELECT 1 FROM public.admin_permission_grants g
    WHERE g.admin_id = v_actor AND g.permission = p_permission
      AND (p_region_id IS NULL
           OR g.region_id IS NULL
           OR public._region_within(g.region_id, p_region_id))
  ) INTO v_granted;
  IF v_granted THEN
    RETURN true;
  END IF;

  -- Default in-scope matrix for subordinate admins
  SELECT p_permission IN (
    'ADMIN_CREATE','ADMIN_ASSIGN','ADMIN_ROLE_ASSIGN','ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN','ADMIN_SUSPEND',
    'MEMBER_VIEW','MEMBER_VIEW_LOCATION','MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS','MEMBER_VIEW_TIMELINE',
    'MEMBER_MODERATE','MEMBER_WARN','MEMBER_RESTRICT','MEMBER_SUSPEND',
    'EMERGENCY_VIEW','OFFER_CREATE','OFFER_REVIEW',
    'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW', 'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
  ) INTO v_default_in_scope;
  RETURN v_default_in_scope;
END;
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
    'ADMIN_CREATE','ADMIN_ASSIGN','ADMIN_ROLE_ASSIGN','ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN','ADMIN_SUSPEND',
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
  v_default_set text[] := ARRAY[
    'ADMIN_CREATE','ADMIN_ASSIGN','ADMIN_ROLE_ASSIGN','ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN','ADMIN_SUSPEND',
    'MEMBER_VIEW','MEMBER_VIEW_LOCATION','MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS','MEMBER_VIEW_TIMELINE',
    'MEMBER_MODERATE','MEMBER_WARN','MEMBER_RESTRICT','MEMBER_SUSPEND',
    'EMERGENCY_VIEW','OFFER_CREATE','OFFER_REVIEW'
  ];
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
    'effective', to_jsonb(v_effective)
  );
END;
$function$
;

REVOKE ALL ON FUNCTION public.has_permission(text, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_permission(text, uuid, uuid) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.get_admin_permissions(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_admin_permissions(uuid) TO authenticated, service_role;
