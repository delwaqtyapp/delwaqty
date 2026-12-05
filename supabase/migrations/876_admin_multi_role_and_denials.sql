-- 876: an admin can hold several admin roles at once, and any single permission
-- can be denied to one admin without touching anyone else.
--
-- WHY. users.role_key points at ONE admin_roles row, and since 847 those rows
-- are display-only: nothing reads them for authority. 554's user_roles holds
-- APP roles only (merchant, driver, delivery, provider) and never touches
-- admin_permission_grants. So "several roles at once" had no storage, and
-- "grant and revoke a single permission" only worked in the granting direction:
-- a code the level default gives could not be taken away from one admin.
--
-- WHAT.
--   * admin_role_assignments(admin_id, role_key, ...) - several rows per admin.
--   * admin_permission_grants.role_key - provenance. A grant written by a role
--     carries the role's key; a grant written by hand carries NULL. Removal
--     deletes exactly the rows the role wrote and never a hand grant.
--   * admin_permission_denials(admin_id, permission, reason, denied_by) - one
--     row per code, owner-written only, and never written by role assignment or
--     removal.
--   * Effective authority composes rather than replaces: the level default from
--     875, union the grants each assigned role writes, union hand grants, minus
--     denials. get_admin_permissions reports grants, denied and effective as
--     three lists, so a denial is visible on the panel and not only in the
--     evaluation.
--   * A later hand grant removes the denial in the same transaction, through an
--     AFTER INSERT trigger that fires only when role_key IS NULL. His most
--     recent explicit act wins: a denial that outlived a later grant would mean
--     he grants a permission, sees it not work, grants it again, and has no way
--     to understand why. The audit row names the denial's reason and who wrote
--     it, so a reversal reads as a reversal.
--   * Evaluation order in has_permission: owner, then denial, then grant, then
--     level default. Denial-before-grant is redundant while the invariant holds
--     and it is the correct fail-closed default for the day a later migration
--     breaks the invariant without knowing about it.
--   * The owner's account cannot be denied anything: the denial RPC refuses an
--     owner target, and has_permission returns true for the owner first.
--
-- WHY THE SPECIFIC ACT WINS. A denial is the owner naming one code for one
-- person. A role assignment is a bundle he is handing over. The specific act
-- outranks the general one, and if he wants that code back for that person he
-- can say so - one click in a panel that shows him the denial. The opposite
-- rule would mean a denial silently evaporates the next time he assigns any
-- role that happens to include that code: a quiet reversal nobody notices
-- until that admin can moderate members again.
--
-- WHO CAN REACH IT, BEFORE AND AFTER. Four new owner-only RPCs; every existing
-- caller keeps its reach. An admin gains a code only when the owner assigns a
-- role that carries it or grants it by hand, and loses a code only when the
-- owner denies it, removes the role that wrote it, or the level default
-- changes. No new path grants authority to a caller who did not have it.
--
-- Rollback: supabase/rollback/876_admin_multi_role_and_denials_rollback.sql
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF to_regclass('public.admin_permission_grants') IS NULL
     OR to_regclass('public.admin_roles') IS NULL
     OR to_regprocedure('public.has_permission(text,uuid,uuid)') IS NULL
     OR to_regprocedure('public.get_admin_permissions(uuid)') IS NULL
     OR to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '876 aborted: required objects missing';
  END IF;
END $a0$;

-- --------------------------------------------------------------- storage --

ALTER TABLE public.admin_permission_grants
  ADD COLUMN IF NOT EXISTS role_key text;

COMMENT ON COLUMN public.admin_permission_grants.role_key IS
  '876: provenance. Set when an admin role wrote this grant; NULL when a person granted it by hand. Role removal deletes only its own rows.';

CREATE TABLE IF NOT EXISTS public.admin_role_assignments (
  admin_id    uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  role_key    text NOT NULL REFERENCES public.admin_roles(role_key) ON DELETE CASCADE,
  assigned_by uuid REFERENCES public.users(id) ON DELETE SET NULL,
  assigned_at timestamptz NOT NULL DEFAULT now(),
  reason      text,
  PRIMARY KEY (admin_id, role_key)
);
ALTER TABLE public.admin_role_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_role_assignments FORCE ROW LEVEL SECURITY;
REVOKE INSERT, UPDATE, DELETE ON public.admin_role_assignments FROM PUBLIC, anon, authenticated;
DROP POLICY IF EXISTS admin_role_assignments_select ON public.admin_role_assignments;
CREATE POLICY admin_role_assignments_select ON public.admin_role_assignments
  FOR SELECT TO authenticated USING (true);

CREATE TABLE IF NOT EXISTS public.admin_permission_denials (
  admin_id    uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  permission  text NOT NULL,
  reason      text,
  denied_by   uuid REFERENCES public.users(id) ON DELETE SET NULL,
  denied_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (admin_id, permission)
);
ALTER TABLE public.admin_permission_denials ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_permission_denials FORCE ROW LEVEL SECURITY;
REVOKE INSERT, UPDATE, DELETE ON public.admin_permission_denials FROM PUBLIC, anon, authenticated;
DROP POLICY IF EXISTS admin_permission_denials_select ON public.admin_permission_denials;
CREATE POLICY admin_permission_denials_select ON public.admin_permission_denials
  FOR SELECT TO authenticated USING (true);

-- ------------------------------------- a hand grant lifts the denial it meets --

CREATE OR REPLACE FUNCTION public._admin_grant_lifts_denial()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  d public.admin_permission_denials%ROWTYPE;
BEGIN
  -- Only a hand grant (role_key NULL) lifts a denial. A grant written by a role
  -- must never do it: assigning a role is not the owner saying "I want this
  -- code back for this admin".
  IF NEW.role_key IS NOT NULL THEN
    RETURN NEW;
  END IF;
  DELETE FROM public.admin_permission_denials
   WHERE admin_id = NEW.admin_id AND permission = NEW.permission
  RETURNING * INTO d;
  IF FOUND THEN
    PERFORM public.write_audit(
      'PERMISSION_DENIAL_LIFTED', 'admin_permission_denials', NEW.admin_id::text,
      jsonb_build_object('permission', NEW.permission, 'actor', auth.uid()::text,
                         'denial_reason', d.reason, 'denied_by', d.denied_by::text,
                         'denied_at', d.denied_at, 'lifted_by', NEW.granted_by::text));
  END IF;
  RETURN NEW;
END $f$;

DROP TRIGGER IF EXISTS admin_permission_grants_lift_denial ON public.admin_permission_grants;
CREATE TRIGGER admin_permission_grants_lift_denial
  AFTER INSERT ON public.admin_permission_grants
  FOR EACH ROW EXECUTE FUNCTION public._admin_grant_lifts_denial();

-- ------------------------------------ the level, one source, two readers --

-- 875 decided the sets per level inside _default_admin_permissions_for(uuid).
-- A role needs the same sets keyed by level, not by a person, so this is that
-- function with the person removed. 875's per-admin function becomes a thin
-- wrapper over it (below), so there is exactly one place a level's codes live.
CREATE OR REPLACE FUNCTION public._level_default_permissions(p_level text)
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT CASE p_level
    WHEN 'country' THEN ARRAY[
      'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
      'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
      'MEMBER_WARN', 'MEMBER_RESTRICT',
      'EMERGENCY_VIEW', 'OFFER_CREATE', 'OFFER_REVIEW',
      'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW', 'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
    ]::text[]
    WHEN 'governorate' THEN ARRAY[
      'MEMBER_VIEW', 'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
      'MEMBER_WARN', 'MEMBER_RESTRICT',
      'EMERGENCY_VIEW', 'OFFER_REVIEW',
      'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW', 'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
    ]::text[]
    WHEN 'center' THEN ARRAY[
      'MEMBER_VIEW', 'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE',
      'MEMBER_MODERATE', 'MEMBER_WARN', 'MEMBER_RESTRICT',
      'OFFER_REVIEW', 'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW'
    ]::text[]
    WHEN 'village' THEN ARRAY['ORDER_VIEW']::text[]
    ELSE ARRAY[]::text[]
  END;
$f$;
REVOKE ALL ON FUNCTION public._level_default_permissions(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._level_default_permissions(text) TO service_role;

-- 875's per-admin function, now a wrapper: same behaviour, one source.
CREATE OR REPLACE FUNCTION public._default_admin_permissions_for(p_uid uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  -- 876: the codes for a level live in _level_default_permissions; this asks it
  -- about the admin's own level. An owner holds no "default": his authority
  -- comes from _is_owner_uid, which has_permission checks before this. /* 876 */
  SELECT public._level_default_permissions(public._admin_level_uid(p_uid));
$f$;
REVOKE ALL ON FUNCTION public._default_admin_permissions_for(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._default_admin_permissions_for(uuid) TO service_role;

-- A level role carries no copied code list: it names a level, and the codes are
-- read from _level_default_permissions at the moment they are needed. Change a
-- level once and every holder of its role follows.
CREATE OR REPLACE FUNCTION public._admin_role_level(p_role_key text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT CASE p_role_key
    WHEN 'governorate_admin' THEN 'governorate'
    WHEN 'center_admin' THEN 'center'
    WHEN 'village_admin' THEN 'village'
    WHEN 'general_admin' THEN 'country'
    ELSE NULL
  END;
$f$;
REVOKE ALL ON FUNCTION public._admin_role_level(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_role_level(text) TO service_role;

CREATE OR REPLACE FUNCTION public._admin_role_permissions_for(p_uid uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT COALESCE(array_agg(DISTINCT code ORDER BY code), ARRAY[]::text[])
    FROM public.admin_role_assignments a,
         unnest(public._level_default_permissions(public._admin_role_level(a.role_key))) code
   WHERE a.admin_id = p_uid;
$f$;
REVOKE ALL ON FUNCTION public._admin_role_permissions_for(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_role_permissions_for(uuid) TO service_role;

-- The four level roles. default_permissions stays empty on purpose: the codes
-- are not stored here, they are read from _level_default_permissions, so a
-- level change reaches every holder instead of drifting.
INSERT INTO public.admin_roles (role_key, display_name, description, is_system, default_permissions)
VALUES
  ('governorate_admin', 'Governorate Admin', 'Runs one governorate. Codes resolved from the level ladder.', true, '[]'::jsonb),
  ('center_admin',      'Center Admin',      'Runs one center. Codes resolved from the level ladder.', true, '[]'::jsonb),
  ('village_admin',     'Village Admin',     'Orders in one village. Codes resolved from the level ladder.', true, '[]'::jsonb),
  ('general_admin',     'General Admin',     'Country-level support. Codes resolved from the level ladder.', true, '[]'::jsonb)
ON CONFLICT (role_key) DO NOTHING;

-- ------------------------------------------------------- the four RPCs --

CREATE OR REPLACE FUNCTION public.owner_assign_admin_role(p_admin_id uuid, p_role_key text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_level text;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  IF p_role_key IS NULL OR NOT EXISTS (SELECT 1 FROM public.admin_roles r WHERE r.role_key = p_role_key) THEN
    RAISE EXCEPTION 'INVALID_ROLE' USING ERRCODE = '22023';
  END IF;
  IF NOT public._is_active_admin_uid(p_admin_id) THEN
    RAISE EXCEPTION 'NOT_AN_ACTIVE_ADMIN' USING ERRCODE = '22023';
  END IF;
  v_level := public._admin_role_level(p_role_key);
  IF v_level IS NULL THEN
    -- 876 ships the four level roles. The functional roles of the seeded
    -- catalog carry codes from an older vocabulary and stay display-only until
    -- they are recoded; assigning one would look built and do nothing.
    RAISE EXCEPTION 'ROLE_NOT_AVAILABLE_YET' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.admin_role_assignments (admin_id, role_key, assigned_by, reason)
  VALUES (p_admin_id, p_role_key, auth.uid(), p_reason)
  ON CONFLICT (admin_id, role_key) DO NOTHING;

  PERFORM public.write_audit(
    'ADMIN_ROLE_ASSIGNED', 'admin_role_assignments', p_admin_id::text,
    jsonb_build_object('role_key', p_role_key, 'level', v_level,
                       'actor', auth.uid()::text, 'reason', p_reason,
                       'codes', to_jsonb(public._level_default_permissions(v_level))));

  RETURN jsonb_build_object('ok', true, 'role_key', p_role_key, 'level', v_level,
                            'codes', to_jsonb(public._level_default_permissions(v_level)));
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_assign_admin_role(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_assign_admin_role(uuid, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.owner_revoke_admin_role(p_admin_id uuid, p_role_key text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_had boolean;
  v_removed text[];
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;

  DELETE FROM public.admin_role_assignments
   WHERE admin_id = p_admin_id AND role_key = p_role_key;
  v_had := FOUND;

  -- Level roles write no grants, so there is normally nothing here. A future
  -- functional role does write grants, tagged with its key, and this is where
  -- they go - never a hand grant, which carries role_key NULL.
  WITH del AS (
    DELETE FROM public.admin_permission_grants
     WHERE admin_id = p_admin_id AND role_key = p_role_key
     RETURNING permission
  )
  SELECT COALESCE(array_agg(DISTINCT permission ORDER BY permission), ARRAY[]::text[]) INTO v_removed FROM del;

  IF v_had OR array_length(v_removed, 1) IS NOT NULL THEN
    PERFORM public.write_audit(
      'ADMIN_ROLE_REVOKED', 'admin_role_assignments', p_admin_id::text,
      jsonb_build_object('role_key', p_role_key, 'actor', auth.uid()::text,
                         'codes_removed', to_jsonb(v_removed), 'reason', p_reason));
  END IF;

  RETURN jsonb_build_object('ok', true, 'role_key', p_role_key,
                            'codes_removed', to_jsonb(v_removed));
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_revoke_admin_role(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_revoke_admin_role(uuid, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.owner_deny_admin_permission(p_admin_id uuid, p_permission text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  IF public._is_owner_uid(p_admin_id) THEN
    RAISE EXCEPTION 'OWNER_CANNOT_BE_DENIED' USING ERRCODE = '22023';
  END IF;
  IF NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'INVALID_PERMISSION' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.admin_permission_denials (admin_id, permission, reason, denied_by)
  VALUES (p_admin_id, p_permission, p_reason, auth.uid())
  ON CONFLICT (admin_id, permission)
  DO UPDATE SET reason = EXCLUDED.reason, denied_by = EXCLUDED.denied_by, denied_at = now();

  PERFORM public.write_audit(
    'PERMISSION_DENIED', 'admin_permission_denials', p_admin_id::text,
    jsonb_build_object('permission', p_permission, 'actor', auth.uid()::text, 'reason', p_reason));
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_deny_admin_permission(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_deny_admin_permission(uuid, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.owner_lift_admin_permission_denial(p_admin_id uuid, p_permission text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  d public.admin_permission_denials%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.admin_permission_denials
   WHERE admin_id = p_admin_id AND permission = p_permission
  RETURNING * INTO d;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  PERFORM public.write_audit(
    'PERMISSION_DENIAL_LIFTED', 'admin_permission_denials', p_admin_id::text,
    jsonb_build_object('permission', p_permission, 'actor', auth.uid()::text,
                       'denial_reason', d.reason, 'denied_by', d.denied_by::text,
                       'reason', p_reason));
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_lift_admin_permission_denial(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_lift_admin_permission_denial(uuid, text, text) TO authenticated, service_role;

DO $m876_has_permission_roles$
DECLARE
  v_def text;
  v_anchor constant text := $A$  v_default_in_scope := p_permission = ANY (public._default_admin_permissions_for(v_actor));$A$;
  v_insert constant text := $I$  -- 876: his level's set, plus the set of every level role he holds. /* 876r */
  v_default_in_scope := p_permission = ANY (public._default_admin_permissions_for(v_actor))
                        OR p_permission = ANY (public._admin_role_permissions_for(v_actor));$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF position('/* 876r */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '876 aborted: has_permission level arm not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF position('/* 876r */' in v_def) = 0 THEN
    RAISE EXCEPTION '876 postcheck failed for has_permission role arm';
  END IF;
END $m876_has_permission_roles$;

DO $m876_get_admin_permissions_roles$
DECLARE
  v_def text;
  v_anchor constant text := $A$  v_default_set text[] := public._default_admin_permissions_for(p_admin_id);$A$;
  v_insert constant text := $I$  -- 876: his level's set plus every level role he holds. /* 876r */
  v_default_set text[] := public._default_admin_permissions_for(p_admin_id)
                          || public._admin_role_permissions_for(p_admin_id);$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF position('/* 876r */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '876 aborted: get_admin_permissions default set not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF position('/* 876r */' in v_def) = 0 THEN
    RAISE EXCEPTION '876 postcheck failed for get_admin_permissions role arm';
  END IF;
END $m876_get_admin_permissions_roles$;

-- --------------------------------- has_permission: denial before grant --

DO $m876_has_permission$
DECLARE
  v_def text;
  v_anchor constant text := $A$  -- Explicit grant check$A$;
  v_insert constant text := $I$  -- 876: an explicit denial takes the code away, whatever would have given it.
  -- It is checked before the grant so that a broken invariant fails closed. /* 876 */
  IF EXISTS (SELECT 1 FROM public.admin_permission_denials d
              WHERE d.admin_id = v_actor AND d.permission = p_permission) THEN
    RETURN false;
  END IF;

  -- Explicit grant check$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF position('/* 876 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '876 aborted: has_permission grant anchor not found exactly once - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF position('/* 876 */' in v_def) = 0 THEN
    RAISE EXCEPTION '876 postcheck failed for has_permission';
  END IF;
END $m876_has_permission$;

-- ------------------------------- get_admin_permissions: grants, denied, effective --

DO $m876_get_admin_permissions$
DECLARE
  v_def text;
  a1 constant text := $A$  SELECT array_agg(DISTINCT x) INTO v_effective FROM unnest(v_effective) x;$A$;
  i1 constant text := $I$  SELECT array_agg(DISTINCT x) INTO v_effective FROM unnest(v_effective) x;

  -- 876: an explicit denial takes a code away from this admin, whatever gave it. /* 876 */
  v_effective := ARRAY(
    SELECT e FROM unnest(COALESCE(v_effective, ARRAY[]::text[])) e
     WHERE e <> ALL (SELECT d.permission FROM public.admin_permission_denials d
                      WHERE d.admin_id = p_admin_id));$I$;
  a2 constant text := $A$    'effective', to_jsonb(v_effective)$A$;
  i2 constant text := $I$    'effective', to_jsonb(v_effective),
    'denied', to_jsonb(ARRAY(
      SELECT d.permission FROM public.admin_permission_denials d
       WHERE d.admin_id = p_admin_id ORDER BY d.permission))$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF position('/* 876 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, a1, ''))) / length(a1) <> 1
     OR (length(v_def) - length(replace(v_def, a2, ''))) / length(a2) <> 1 THEN
    RAISE EXCEPTION '876 aborted: get_admin_permissions anchors not found exactly once - reconcile drift before patching';
  END IF;
  v_def := replace(v_def, a1, i1);
  v_def := replace(v_def, a2, i2);
  EXECUTE v_def;
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF position('/* 876 */' in v_def) = 0 THEN
    RAISE EXCEPTION '876 postcheck failed for get_admin_permissions';
  END IF;
END $m876_get_admin_permissions$;
