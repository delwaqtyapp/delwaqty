-- 766: one permission vocabulary, and finance codes labelled for what they are.
--
-- Two separate defects, both from the vocabulary drifting away from the code
-- that reads it:
--
-- 1. Codes that can never be granted. _valid_permission (477) is the single
--    source of truth. The role templates seeded in 000_baseline (admin_roles,
--    lines 25453-25465) list ORDER_ASSIGN, DISPATCH_MANAGE, DISPATCH_MANUAL,
--    DELIVERY_ASSIGN, DELIVERY_VIEW and TOPUP_APPROVE, and one live function
--    passes DISPATCH_MANUAL (assign_order_manual). None of those names is in
--    _valid_permission, so the template permissions were silently dropped by
--    admin_promote_and_configure_member and assign_order_manual refused every
--    admin, including the owner's own delegates.
--
--    Fix, per the owner's decision (2026-12-05):
--      ORDER_ASSIGN, DISPATCH_MANAGE, DISPATCH_MANUAL -> ORDER_DISPATCH
--      DELIVERY_ASSIGN                               -> ORDER_DISPATCH
--      DELIVERY_VIEW                                 -> ORDER_VIEW
--      TOPUP_APPROVE                                 -> FINANCIAL_TOPUP_APPROVE
--      SETTLE is a real capability with no existing code, so it becomes a
--      first-class code in the vocabulary. It stays owner-only: it is
--      deliberately NOT added to the 603 delegable allowlist (owner's
--      decision, 2026-12-05), so no delegate can hold it or pass it on.
--
--    SERVICE_MANAGE is deliberately NOT added. Its only live caller is
--    update_service_booking_status, whose admin branch already passes on
--    MEMBER_MODERATE, so the code buys nothing there. The owner ruled it
--    deleted and 803 removes that gate; making it valid again would
--    re-legitimise a code on its way out and the two migrations would undo
--    each other.
--    Old names stay readable as aliases: _canonical_permission() maps them,
--    _valid_permission() accepts them, and a trigger canonicalises every write
--    to the two grant tables, so a stored legacy grant keeps working instead
--    of silently dying. Stored legacy rows are rewritten by the backfill below.
--
-- 2. The permission matrix still labelled the five finance codes owner-only.
--    744 G4 already lets a delegate hold them (behind an owner-granted
--    appointment right, R1), so the label was wrong and the app disabled the
--    chips on that basis. get_permission_matrix now returns them under a new
--    'appointment_only' key and keeps 'owner_only' for the codes that really
--    are owner-only. The key list is unchanged otherwise, so an older client
--    that ignores 'appointment_only' still sees the codes in 'all'.
--
-- Not changed here: who may approve a topup. approve_topup_request and
-- approve_wallet_funding_request stay owner-only until the owner's decision on
-- that lands; 766 only makes the vocabulary and the labels honest.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).
-- Rollback: supabase/rollback/766_permission_vocabulary_and_matrix_rollback.sql

-- --------------------------------------------------- A. the alias resolver --
CREATE OR REPLACE FUNCTION public._canonical_permission(p_permission text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE p_permission
    WHEN 'ORDER_ASSIGN'    THEN 'ORDER_DISPATCH'
    WHEN 'DISPATCH_MANAGE' THEN 'ORDER_DISPATCH'
    WHEN 'DISPATCH_MANUAL' THEN 'ORDER_DISPATCH'
    WHEN 'DELIVERY_ASSIGN' THEN 'ORDER_DISPATCH'
    WHEN 'DELIVERY_VIEW'   THEN 'ORDER_VIEW'
    WHEN 'TOPUP_APPROVE'   THEN 'FINANCIAL_TOPUP_APPROVE'
    ELSE p_permission
  END;
$function$;
REVOKE ALL ON FUNCTION public._canonical_permission(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._canonical_permission(text) TO service_role;

-- ------------------------------------------------------- B. the vocabulary --
DO $g766$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._valid_permission(text)'::regprocedure);
  IF position('''SETTLE''' in v_def) > 0 THEN
    RAISE NOTICE '766: the vocabulary already carries SETTLE, skipping the redefine';
  END IF;
  IF position('''ADMIN_CREATE''' in v_def) = 0 THEN
    RAISE EXCEPTION '766 aborted: _valid_permission is not the 477 body - reconcile drift before applying';
  END IF;
END
$g766$;

CREATE OR REPLACE FUNCTION public._valid_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public._canonical_permission(p_permission) IN (
    'ADMIN_CREATE', 'ADMIN_ASSIGN', 'ADMIN_ROLE_ASSIGN', 'ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',
    'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_VIEW_DOCUMENTS',
    'MEMBER_MODERATE', 'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'MEMBER_BAN', 'MEMBER_DELETE',
    'EMERGENCY_VIEW', 'EMERGENCY_AUDIO',
    'OFFER_CREATE', 'OFFER_REVIEW', 'OFFER_APPROVE', 'OFFER_PUBLISH',
    'PLATFORM_REVENUE',
    'FINANCIAL_VIEW', 'FINANCIAL_SETTLEMENT_APPROVE', 'FINANCIAL_TOPUP_APPROVE',
    'FINANCIAL_WALLET_MANAGE', 'FINANCIAL_COLLECT',
    'ORDER_VIEW', 'ORDER_MANAGE', 'ORDER_DISPATCH', 'ORDER_CANCEL',
    'MERCHANT_VIEW', 'MERCHANT_APPROVE', 'MERCHANT_SUSPEND', 'MERCHANT_EDIT',
    'DRIVER_VIEW', 'DRIVER_APPROVE', 'DRIVER_VERIFY', 'DRIVER_SUSPEND',
    'ESCALATION_VIEW', 'ESCALATION_RESOLVE',
    'SETTINGS_VIEW', 'SETTINGS_EDIT',
    'AUDIT_LOG_VIEW', 'ANALYTICS_VIEW',
    'VERIFICATION_GRANT',
    -- 766: a first-class code for a capability the templates already named.
    'SETTLE'
  );
$function$;
REVOKE ALL ON FUNCTION public._valid_permission(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._valid_permission(text) TO authenticated, service_role;

-- ---------------------------- B2. one list, so the owner cannot fall behind --
-- 651 kept a second copy of the code list to build the owner's effective set.
-- When this migration added SETTLE to _valid_permission the matrix picked it up
-- (it filters that list) but the owner's set did not: the owner silently
-- stopped holding a code it is meant to hold universally, and 648 B caught it
-- as "owner effective set must be all 49 codes" while the matrix already said
-- 50. The list lives here once; both readers use it.
CREATE OR REPLACE FUNCTION public._permission_vocabulary()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT ARRAY[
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
    'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT',
    'SETTLE'
  ];
$function$;
REVOKE ALL ON FUNCTION public._permission_vocabulary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._permission_vocabulary() TO authenticated, service_role;

-- ------------------------------------- C. every grant write is canonicalised --
-- A trigger rather than a patch to each RPC: the grant tables are written by
-- grant_admin_permission, admin_promote_and_configure_member and the region
-- assignment paths, and a trigger cannot be forgotten by a future one.
CREATE OR REPLACE FUNCTION public._canonicalize_permission()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.permission IS NOT NULL THEN
    NEW.permission := public._canonical_permission(NEW.permission);
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._canonicalize_permission() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS zz766_canonical_permission ON public.admin_permission_grants;
CREATE TRIGGER zz766_canonical_permission BEFORE INSERT OR UPDATE ON public.admin_permission_grants
  FOR EACH ROW EXECUTE FUNCTION public._canonicalize_permission();

DROP TRIGGER IF EXISTS zz766_canonical_permission ON public.admin_appointment_grants;
CREATE TRIGGER zz766_canonical_permission BEFORE INSERT OR UPDATE ON public.admin_appointment_grants
  FOR EACH ROW EXECUTE FUNCTION public._canonicalize_permission();

-- ---------------------------------------------------------- D. the backfill --
-- Drop a legacy row when the canonical row it would become already exists, so
-- the rewrite cannot trip the uniqueness rules (603 uni_admin_perm,
-- 744 uni_admin_appt_grant). The canonical row is the one that carries weight.
DO $b766$
DECLARE
  v_n int := 0;
  v_m int := 0;
  v_r int := 0;
BEGIN
  WITH legacy AS (
    SELECT g.admin_id, g.permission, g.region_id,
           public._canonical_permission(g.permission) AS canon
      FROM public.admin_permission_grants g
     WHERE public._canonical_permission(g.permission) <> g.permission
  ), dup AS (
    SELECT l.admin_id, l.permission, l.region_id
      FROM legacy l
     WHERE EXISTS (SELECT 1 FROM public.admin_permission_grants c
                    WHERE c.admin_id = l.admin_id
                      AND c.permission = l.canon
                      AND c.region_id IS NOT DISTINCT FROM l.region_id)
  )
  DELETE FROM public.admin_permission_grants g
   USING dup d
   WHERE g.admin_id = d.admin_id AND g.permission = d.permission
     AND g.region_id IS NOT DISTINCT FROM d.region_id;
  GET DIAGNOSTICS v_n = ROW_COUNT;

  UPDATE public.admin_permission_grants g
     SET permission = public._canonical_permission(g.permission)
   WHERE public._canonical_permission(g.permission) <> g.permission;
  GET DIAGNOSTICS v_m = ROW_COUNT;

  IF to_regclass('public.admin_appointment_grants') IS NOT NULL THEN
    WITH legacy AS (
      SELECT g.admin_id, g.permission, g.region_id,
             public._canonical_permission(g.permission) AS canon
        FROM public.admin_appointment_grants g
       WHERE public._canonical_permission(g.permission) <> g.permission
    ), dup AS (
      SELECT l.admin_id, l.permission, l.region_id
        FROM legacy l
       WHERE EXISTS (SELECT 1 FROM public.admin_appointment_grants c
                      WHERE c.admin_id = l.admin_id
                        AND c.permission = l.canon
                        AND c.region_id IS NOT DISTINCT FROM l.region_id)
    )
    DELETE FROM public.admin_appointment_grants g
     USING dup d
     WHERE g.admin_id = d.admin_id AND g.permission = d.permission
       AND g.region_id IS NOT DISTINCT FROM d.region_id;

    UPDATE public.admin_appointment_grants g
       SET permission = public._canonical_permission(g.permission)
     WHERE public._canonical_permission(g.permission) <> g.permission;
  END IF;

  -- Role templates carry a jsonb array of codes in admin_roles.default_permissions
  -- (there is no admin_roles.permissions column; the role template column is
  -- default_permissions, seeded in 000_baseline).
  WITH tpl AS (
    SELECT r.role_key,
           (SELECT jsonb_agg(DISTINCT public._canonical_permission(e) ORDER BY public._canonical_permission(e))
              FROM jsonb_array_elements_text(r.default_permissions) e) AS perms
      FROM public.admin_roles r
     WHERE r.default_permissions IS NOT NULL
       AND EXISTS (SELECT 1 FROM jsonb_array_elements_text(r.default_permissions) e
                    WHERE public._canonical_permission(e) <> e)
  )
  UPDATE public.admin_roles r
     SET default_permissions = tpl.perms
    FROM tpl
   WHERE r.role_key = tpl.role_key;
  GET DIAGNOSTICS v_r = ROW_COUNT;

  RAISE NOTICE '766: grants deduped %, grants canonicalised %, role templates rewritten %', v_n, v_m, v_r;
END
$b766$;

-- ------------------------------------- E. the live caller that used a dead code --
-- assign_order_manual passed 'DISPATCH_MANUAL', which _valid_permission has
-- never accepted, so the permission check refused every admin and the audit
-- row recorded a code that does not exist.
DO $p766$
DECLARE
  v_oid oid := to_regprocedure('public.assign_order_manual(uuid,uuid,uuid,text)');
  v_def text;
  v_new text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '766 aborted: assign_order_manual(uuid,uuid,uuid,text) is missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('''DISPATCH_MANUAL''' in v_def) = 0 THEN
    RAISE NOTICE '766: assign_order_manual no longer carries DISPATCH_MANUAL, skipping';
    RETURN;
  END IF;
  v_new := replace(v_def, '''DISPATCH_MANUAL''', '''ORDER_DISPATCH''');
  IF position('''DISPATCH_MANUAL''' in v_new) > 0 THEN
    RAISE EXCEPTION '766 aborted: the DISPATCH_MANUAL rewrite left a reference behind';
  END IF;
  EXECUTE v_new;
  IF position('''DISPATCH_MANUAL''' in pg_get_functiondef(v_oid)) > 0 THEN
    RAISE EXCEPTION '766 postcheck: assign_order_manual still carries DISPATCH_MANUAL';
  END IF;
END
$p766$;

-- --------------------------------------------- F. the matrix tells the truth --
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
    FROM unnest(public._permission_vocabulary()) c
   WHERE public._valid_permission(c);
  RETURN jsonb_build_object(
    'all', to_jsonb(v_all),
    'defaults', to_jsonb(public._default_admin_permissions()),
    -- Owner-only means the owner is the only one who may grant it AND hold it.
    -- The five finance codes are grantable by a delegate once the owner has
    -- given them an appointment right (744 G4 + R1), so they are not
    -- owner-only any more; they get their own key so a client can label them
    -- "appointment" instead of "owner only".
    'owner_only', to_jsonb(ARRAY(
      SELECT c FROM unnest(v_all) c
       WHERE NOT public._delegable_permission(c)
         AND NOT public._finance_admin_code(c) ORDER BY c)),
    'appointment_only', to_jsonb(ARRAY(
      SELECT c FROM unnest(v_all) c WHERE public._finance_admin_code(c) ORDER BY c))
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.get_permission_matrix() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_permission_matrix() TO authenticated, service_role;

-- --------------------- G. the owner holds the whole vocabulary, by construction --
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
  v_all text[] := public._permission_vocabulary();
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
    'effective', to_jsonb(v_effective)
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.get_admin_permissions(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_admin_permissions(uuid) TO authenticated, service_role;

DO $f766$
BEGIN
  IF to_regprocedure('public._finance_admin_code(text)') IS NULL THEN
    RAISE EXCEPTION '766 aborted: _finance_admin_code is missing (744 must be applied first)';
  END IF;
  IF NOT public._valid_permission('SETTLE') THEN
    RAISE EXCEPTION '766 postcheck: SETTLE is not a valid code';
  END IF;
  IF public._valid_permission('SERVICE_MANAGE') THEN
    RAISE EXCEPTION '766 postcheck: SERVICE_MANAGE is valid again; 803 deletes its only gate';
  END IF;
  IF NOT public._valid_permission('DISPATCH_MANUAL') THEN
    RAISE EXCEPTION '766 postcheck: the DISPATCH_MANUAL alias no longer validates';
  END IF;
  IF array_length(public._permission_vocabulary(), 1) <> 50 THEN
    RAISE EXCEPTION '766 postcheck: the vocabulary holds % codes, expected 50',
      array_length(public._permission_vocabulary(), 1);
  END IF;
  IF EXISTS (SELECT c FROM unnest(public._permission_vocabulary()) c
              WHERE NOT public._valid_permission(c)) THEN
    RAISE EXCEPTION '766 postcheck: the vocabulary lists a code _valid_permission rejects';
  END IF;
  IF public._canonical_permission('DISPATCH_MANUAL') <> 'ORDER_DISPATCH'
     OR public._canonical_permission('TOPUP_APPROVE') <> 'FINANCIAL_TOPUP_APPROVE'
     OR public._canonical_permission('DELIVERY_VIEW') <> 'ORDER_VIEW' THEN
    RAISE EXCEPTION '766 postcheck: an alias does not resolve to its canonical code';
  END IF;
END
$f766$;
