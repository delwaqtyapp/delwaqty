-- Rollback for 875: put the live bodies back to the flat default set and drop
-- the level helpers. The flat list is what 651 shipped, so after this a village
-- admin holds all 22 codes again.

DO $r875_has_permission$
DECLARE
  v_def text;
  v_insert constant text := $I$  -- 875: the default set follows the caller's level, not one flat list. /* 875 */
  v_default_in_scope := p_permission = ANY (public._default_admin_permissions_for(v_actor));$I$;
  v_anchor constant text := $A$  v_default_in_scope := p_permission = ANY (public._default_admin_permissions());$A$;
BEGIN
  IF to_regprocedure('public.has_permission(text,uuid,uuid)') IS NULL THEN
    RETURN;
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '875 rollback: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF position('/* 875 */' in v_def) = 0 THEN
    RETURN; -- nothing to undo
  END IF;
  EXECUTE replace(v_def, v_insert, v_anchor);
  -- A restore that did not match leaves the 875 body in place while this file
  -- drops the helper it calls, so the live function would be broken by a
  -- rollback that printed success. Re-read and refuse instead.
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '875 rollback: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF position('/* 875 */' in v_def) > 0
     OR position('_default_admin_permissions_for' in v_def) > 0 THEN
    RAISE EXCEPTION '875 rollback refused: has_permission still calls the level helper after the restore, so nothing was dropped';
  END IF;
END $r875_has_permission$;

DO $r875_get_admin_permissions$
DECLARE
  v_def text;
  v_insert constant text := $I$  -- 875: the default set of the admin being inspected, by his level. /* 875 */
  v_default_set text[] := public._default_admin_permissions_for(p_admin_id);$I$;
  v_anchor constant text := $A$  v_default_set text[] := public._default_admin_permissions();$A$;
BEGIN
  IF to_regprocedure('public.get_admin_permissions(uuid)') IS NULL THEN
    RETURN;
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '875 rollback: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF position('/* 875 */' in v_def) = 0 THEN
    RETURN;
  END IF;
  EXECUTE replace(v_def, v_insert, v_anchor);
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF v_def IS NULL THEN
    RAISE EXCEPTION '875 rollback: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF position('/* 875 */' in v_def) > 0
     OR position('_default_admin_permissions_for' in v_def) > 0 THEN
    RAISE EXCEPTION '875 rollback refused: get_admin_permissions still calls the level helper after the restore, so nothing was dropped';
  END IF;
END $r875_get_admin_permissions$;

-- get_permission_matrix: the 651 body verbatim (a whole-body restore, so the
-- rollback does not depend on matching the inserted text).
CREATE OR REPLACE FUNCTION public.get_permission_matrix()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_all text[];
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  SELECT array_agg(c ORDER BY c) INTO v_all
    FROM unnest(ARRAY[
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
    ]) c
   WHERE public._valid_permission(c);
  RETURN jsonb_build_object(
    'all', to_jsonb(v_all),
    'defaults', to_jsonb(public._default_admin_permissions()),
    'owner_only', to_jsonb(ARRAY(
      SELECT c FROM unnest(v_all) c WHERE NOT public._delegable_permission(c) ORDER BY c))
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.get_permission_matrix() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_permission_matrix() TO authenticated, service_role;

-- Before the helpers go, prove nothing in the schema still calls them. The two
-- restore blocks above check the functions this migration patched; this checks
-- everything else, so a later migration that built on the helper is not broken
-- by a rollback it never knew about.
-- The drops live inside the same block as the check, on purpose: a raise in one
-- statement does not stop the next one when the file runs without ON_ERROR_STOP,
-- so a check that only raises would still let a DROP FUNCTION line execute and
-- break the live body it was complaining about.
DO $r875_reference_gate$
DECLARE
  v_left text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text)
    INTO v_left
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.prokind = 'f'
     AND p.proname NOT IN ('_default_admin_permissions_for', '_admin_level_uid')
     AND pg_get_functiondef(p.oid) ~ '(_default_admin_permissions_for|_admin_level_uid)[[:space:]]*\(';
  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION '875 rollback refused: these functions still call the level helpers, so nothing was dropped: %', v_left;
  END IF;
  EXECUTE 'DROP FUNCTION IF EXISTS public._default_admin_permissions_for(uuid)';
  EXECUTE 'DROP FUNCTION IF EXISTS public._admin_level_uid(uuid)';
END $r875_reference_gate$;
