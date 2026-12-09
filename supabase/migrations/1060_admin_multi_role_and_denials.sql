-- 1060 is 876, renumbered. Production's registry high-water is 1023 and 876 has no
-- row there, so 876 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 876's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 3 of 18 in the renumber block; see the plan.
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
--   * A DENIAL IS NOT CLEARED BY A GRANT. owner_lift_admin_permission_denial is
--     the only act that takes it back, and a grant call on a denied code is
--     refused outright - for the owner as much as for anyone else - with the
--     insert rolled back, so no grant row is written that the denial would
--     nullify. The earlier rule let a landed grant delete the denial in the same
--     transaction, which made the denial advisory: a region-scoped grant cleared
--     a global denial, and repeating an earlier grant cleared a denial made after
--     it, so whichever wrote last won. A grant says "this code is his"; a denial
--     says "not this one". The narrower statement stands until the owner says
--     otherwise in as many words, and the lift audit row names the denial's
--     reason and who wrote it, so a reversal reads as a reversal.
--   * A LIFT CLEARS THE DENIAL IT NAMES, NOT WHICHEVER ONE MATCHES. There is one
--     row per (admin, code) and a re-deny overwrites it in place, so "delete the
--     row that matches now" is a statement about the present, not about what the
--     owner was shown: a replayed request authorized against an older denial
--     would take back a denial made after it. The lift therefore takes the
--     denied_at the owner was shown, refuses with DENIAL_REPLACED when the row in
--     the table is newer, and refuses with DENIAL_NOT_IDENTIFIED when it is given
--     no timestamp at all. A retry of a lift that already ran finds no row and is
--     a no-op. denied_at is written with clock_timestamp(), not now(), so a
--     re-deny in the same transaction still gets a later timestamp than the one
--     it replaced - now() is the transaction's start and would make the two
--     indistinguishable.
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
-- can say so, through owner_lift_admin_permission_denial, which is now the only
-- path that clears it. The opposite
-- rule would mean a denial silently evaporates the next time he assigns any
-- role that happens to include that code: a quiet reversal nobody notices
-- until that admin can moderate members again.
--
-- LOCK ORDER, for every path that takes both. A path that locks a `users` row
-- and then writes or locks the admin tables takes the `users` row FIRST, always.
-- The four paths that do it:
--   * 573 role_change_row_lock - locks the target users row before the role change
--   * _admin_exec_role        - users row, then admin_role_assignments and grants
--   * _admin_exec_deactivate  - users row, then the same two tables
--   * owner_assign_admin_role - users row, then admin_role_assignments
-- No path in the tree takes an assignment or a grant lock before a users lock, and
-- the next function that needs both follows this instead of choosing. The lock in
-- owner_assign_admin_role is the one that makes the order matter: without it an
-- assignment could commit between the active check and the insert, after a
-- concurrent deactivation's cleanup had already run, and survive it. A deadlock
-- (40P01) in this area is two paths disagreeing about this order, never a reason
-- to remove the lock.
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
-- Both tables are read only by the owner, the subject, or a supervisor of the
-- subject. The predicate is a SECURITY DEFINER function rather than an inline
-- USING expression because a policy is evaluated as the querying role, and 880
-- narrows EXECUTE on is_supervisor_of to service_role - it had no policy callers
-- when 880 was written. Calling it here from a policy would make every read by a
-- signed-in non-owner fail with a permission error instead of returning no rows.
-- This wrapper answers the same question with one boolean and no rows, and is
-- granted to authenticated for exactly that.
CREATE OR REPLACE FUNCTION public._admin_record_readable(p_admin_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT public._is_owner_uid(auth.uid())
      OR p_admin_id = auth.uid()
      OR public.is_supervisor_of(auth.uid(), p_admin_id);
$f$;
REVOKE ALL ON FUNCTION public._admin_record_readable(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._admin_record_readable(uuid) TO authenticated, service_role;

DROP POLICY IF EXISTS admin_role_assignments_select ON public.admin_role_assignments;
CREATE POLICY admin_role_assignments_select ON public.admin_role_assignments
  FOR SELECT TO authenticated
  USING (public._admin_record_readable(admin_id));

CREATE TABLE IF NOT EXISTS public.admin_permission_denials (
  admin_id    uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  permission  text NOT NULL,
  reason      text,
  denied_by   uuid REFERENCES public.users(id) ON DELETE SET NULL,
  denied_at   timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (admin_id, permission)
);
ALTER TABLE public.admin_permission_denials ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_permission_denials FORCE ROW LEVEL SECURITY;
REVOKE INSERT, UPDATE, DELETE ON public.admin_permission_denials FROM PUBLIC, anon, authenticated;
DROP POLICY IF EXISTS admin_permission_denials_select ON public.admin_permission_denials;
CREATE POLICY admin_permission_denials_select ON public.admin_permission_denials
  FOR SELECT TO authenticated
  USING (public._admin_record_readable(admin_id));

-- ------------------------------ a hand grant lifts the denial it meets --
--
-- Review round (876 R1, R6). This used to be an AFTER INSERT trigger on
-- admin_permission_grants. A trigger sees only the row, so it could not tell
-- the owner granting one code to one admin from any other hand grant: a
-- supervisor's region-scoped grant, or the owner applying a role template. It
-- also never fired when the grant already existed, so a re-grant after a denial
-- returned success and left the code denied (876 R1). The lift therefore lives
-- in grant_admin_permission, where the actor and the intent are both known.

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
  -- Serialize with _admin_exec_role and _admin_exec_deactivate, which lock this
  -- row before their cleanup. Without the lock an assignment can commit between
  -- the active check and the insert, after the cleanup has already run, and
  -- survive a deactivation it should not have outlived (PR 739 review).
  PERFORM 1 FROM public.users WHERE id = p_admin_id FOR UPDATE;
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
  DO UPDATE SET reason = EXCLUDED.reason, denied_by = EXCLUDED.denied_by, denied_at = clock_timestamp();

  PERFORM public.write_audit(
    'PERMISSION_DENIED', 'admin_permission_denials', p_admin_id::text,
    jsonb_build_object('permission', p_permission, 'actor', auth.uid()::text, 'reason', p_reason));
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_deny_admin_permission(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_deny_admin_permission(uuid, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.owner_lift_admin_permission_denial(p_admin_id uuid, p_permission text, p_reason text DEFAULT NULL::text, p_denied_at timestamptz DEFAULT NULL::timestamptz)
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
  -- 876 R7: the lift clears the denial it was authorized against. Without the
  -- timestamp it would delete whichever denial is in the table now, and a
  -- replayed request would take back a denial made after it.
  IF p_denied_at IS NULL THEN
    RAISE EXCEPTION 'DENIAL_NOT_IDENTIFIED' USING ERRCODE = '22023',
      HINT = 'pass the denied_at of the denial the owner was shown';
  END IF;
  DELETE FROM public.admin_permission_denials
   WHERE admin_id = p_admin_id AND permission = p_permission
     AND denied_at <= p_denied_at
  RETURNING * INTO d;
  IF NOT FOUND THEN
    -- One row per (admin, code): a row newer than the one this request names
    -- replaced it, and clearing it would be a decision nobody made.
    IF EXISTS (SELECT 1 FROM public.admin_permission_denials
                WHERE admin_id = p_admin_id AND permission = p_permission) THEN
      RAISE EXCEPTION 'DENIAL_REPLACED' USING ERRCODE = '40001',
        HINT = 'a newer denial for this permission replaced the one this request was authorized against; review it and lift again';
    END IF;
    RETURN;  -- already lifted: a retry is a no-op, not a second decision
  END IF;
  PERFORM public.write_audit(
    'PERMISSION_DENIAL_LIFTED', 'admin_permission_denials', p_admin_id::text,
    jsonb_build_object('permission', p_permission, 'actor', auth.uid()::text,
                       'denial_reason', d.reason, 'denied_by', d.denied_by::text,
                       'denied_at', d.denied_at,
                       'reason', p_reason));
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_lift_admin_permission_denial(uuid, text, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_lift_admin_permission_denial(uuid, text, text, timestamptz) TO authenticated, service_role;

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
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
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
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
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

-- --------------------- one reading of "denied" ----------------------------
-- The owner's denial has to be consulted by every predicate that can authorize,
-- not only by has_permission. A denial that lives in one function while another
-- predicate authorizes beside it is advisory: start_live_share authorizes on
-- public._has_explicit_grant alone, so an admin denied MEMBER_VIEW_LOCATION
-- still minted a live-share token (PR 739 review). The four grant-path
-- predicates now ask this one function, so the question is answered once.
CREATE OR REPLACE FUNCTION public._admin_denied(p_admin_id uuid, p_permission text)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT p_admin_id IS NOT NULL
     AND p_permission IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.admin_permission_denials d
                  WHERE d.admin_id = p_admin_id AND d.permission = p_permission);
$f$;

-- Internal predicate, same rule as _has_explicit_grant: no client grant. Every
-- caller is a SECURITY DEFINER body running as the owner.
REVOKE ALL ON FUNCTION public._admin_denied(uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_denied(uuid,text) TO service_role;

-- --------------------------------- has_permission: denial before grant --

DO $m876_has_permission$
DECLARE
  v_def text;
  v_anchor constant text := $A$  -- Explicit grant check$A$;
  v_insert constant text := $I$  -- 876: an explicit denial takes the code away, whatever would have given it.
  -- Checked before the grant so a broken invariant fails closed, and asked of
  -- public._admin_denied so this predicate and the three other grant-path
  -- predicates read the denial the same way. /* 876 */
  IF public._admin_denied(v_actor, p_permission) THEN
    RETURN false;
  END IF;

  -- Explicit grant check$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF position('/* 876 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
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
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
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

-- ================= review round: 876 R1, R4, R6, M1 =================
--
-- Four fixes from the PR review, all in paths 876 already owns. Each is a
-- guarded anchor patch of a live body, in the same shape as 610's: the anchor
-- must occur exactly once, the patch is applied by replace, and the result is
-- re-read and refused if the marker did not land.

-- -------- grant_admin_permission: who may lift a denial, and who may not --------
DO $m876_grant$
DECLARE
  v_oid oid := to_regprocedure('public.grant_admin_permission(uuid,text,uuid)');
  v_def text;
  a_decl constant text := $d1$  v_owner boolean;
  v_rows integer;
$d1$;
  i_decl constant text := $d2$  v_owner boolean;
  v_rows integer;
  -- 876 R1: the lifted denial, for the audit payload. /* 876 R1 */
  v_denial_reason text;
  v_denial_by uuid;
  v_denial_at timestamptz;
$d2$;
  a_check constant text := $c1$    ) THEN
      RAISE EXCEPTION 'You do not hold this permission' USING ERRCODE = '42501';
    END IF;
$c1$;
  i_check constant text := $c2$    ) THEN
      RAISE EXCEPTION 'You do not hold this permission' USING ERRCODE = '42501';
    END IF;

    -- 876 M1: the check above proves a grant row exists, not that the code is
    -- his to hand on. A denial of the actor's own code is as good as not
    -- holding it, or a denied supervisor keeps conferring it. /* 876 M1 */
    IF EXISTS (SELECT 1 FROM public.admin_permission_denials d
                WHERE d.admin_id = v_actor AND d.permission = p_permission) THEN
      RAISE EXCEPTION 'You do not hold this permission' USING ERRCODE = '42501';
    END IF;

    -- 876 R6: the target's denial is the owner saying no. Nobody clears it by
    -- granting, the owner included - the owner lifts it explicitly. Refuse here
    -- instead of writing a grant that has_permission would ignore. /* 876 R6 */
    IF EXISTS (SELECT 1 FROM public.admin_permission_denials d
                WHERE d.admin_id = p_admin_id AND d.permission = p_permission) THEN
      RAISE EXCEPTION 'The owner has denied this permission for this admin; lift the denial first'
        USING ERRCODE = '42501';
    END IF;
$c2$;
  a_ins constant text := $n1$  GET DIAGNOSTICS v_rows = ROW_COUNT;
$n1$;
  i_ins constant text := $n2$  GET DIAGNOSTICS v_rows = ROW_COUNT;

  -- 876: a grant never clears a denial. The owner's denial outlives any grant -
  -- scoped, unscoped, first or repeated - and is lifted only by
  -- owner_lift_admin_permission_denial, which is the one act that means "I take
  -- that back". The old rule here let a landed grant delete the denial, so a
  -- region-scoped grant cleared a global denial and a retry of an earlier grant
  -- cleared a newer one: the last writer won, which is exactly what an owner's
  -- denial must not be subject to. The insert above is rolled back by this raise,
  -- so no grant is written that the denial would nullify. /* 876 R1 */
  IF EXISTS (SELECT 1 FROM public.admin_permission_denials d
              WHERE d.admin_id = p_admin_id AND d.permission = p_permission) THEN
    RAISE EXCEPTION 'The owner has denied this permission for this admin; lift the denial first'
      USING ERRCODE = '42501';
  END IF;
$n2$;
  a_re constant text := $g1$      RETURN;  -- the exact grant already exists: idempotent, no audit
$g1$;
  i_re constant text := $g2$      -- 876: a retry is not a decision. The exact grant already exists, so this
      -- call inserts nothing and changes nothing - and in particular it does not
      -- lift a denial made after that grant. Lifting is the owner's explicit act,
      -- not a side effect of repeating an earlier one. /* 876 R1 */
      RETURN;  -- the exact grant already exists: idempotent, no audit
$g2$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '876 R1: grant_admin_permission(uuid,text,uuid) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('/* 876 M1 */' in v_def) > 0 THEN
    RAISE NOTICE '876 R1/R6/M1: already applied';
    RETURN;
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, a_decl, ''))) / length(a_decl) <> 1 THEN
    RAISE EXCEPTION '876 R1: DECLARE anchor not exactly once';
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, a_check, ''))) / length(a_check) <> 1 THEN
    RAISE EXCEPTION '876 M1: actor-holds anchor not exactly once';
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, a_ins, ''))) / length(a_ins) <> 1 THEN
    RAISE EXCEPTION '876 R1: insert anchor not exactly once';
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, a_re, ''))) / length(a_re) <> 1 THEN
    RAISE EXCEPTION '876 R1: idempotent-return anchor not exactly once';
  END IF;
  v_def := replace(v_def, a_decl, i_decl);
  v_def := replace(v_def, a_check, i_check);
  v_def := replace(v_def, a_ins, i_ins);
  v_def := replace(v_def, a_re, i_re);
  EXECUTE v_def;
  v_def := pg_get_functiondef(v_oid);
  IF position('/* 876 M1 */' in v_def) = 0
     OR position('/* 876 R1 */' in v_def) = 0
     OR position('/* 876 R6 */' in v_def) = 0 THEN
    RAISE EXCEPTION '876 R1/R6/M1: patch did not land';
  END IF;
END
$m876_grant$;

-- -------- _admin_exec_role: demotion takes the role assignments too --------
DO $m876_exec_role$
DECLARE
  v_oid oid := to_regprocedure('public._admin_exec_role(uuid,uuid,text,text)');
  v_def text;
  a_decl constant text := $r1$  v_removed_grants jsonb; -- 610 M9
$r1$;
  i_decl constant text := $r2$  v_removed_grants jsonb; -- 610 M9
  v_removed_roles text[]; -- 876 R4
$r2$;
  a_clean constant text := $r3$    WITH removed AS (
      DELETE FROM public.admin_permission_grants
       WHERE admin_id = p_admin_id
       RETURNING permission, region_id
    )
    SELECT array_agg(DISTINCT permission ORDER BY permission),
           array_agg(DISTINCT region_id ORDER BY region_id),
           (SELECT jsonb_agg(jsonb_build_object('permission', d.permission, 'region_id', d.region_id)
                             ORDER BY d.permission, d.region_id NULLS LAST)
              FROM (SELECT DISTINCT permission, region_id FROM removed) d)
      INTO v_removed_permissions, v_removed_regions, v_removed_grants
      FROM removed;
$r3$;
  i_clean constant text := $r4$    WITH removed AS (
      DELETE FROM public.admin_permission_grants
       WHERE admin_id = p_admin_id
       RETURNING permission, region_id
    )
    SELECT array_agg(DISTINCT permission ORDER BY permission),
           array_agg(DISTINCT region_id ORDER BY region_id),
           (SELECT jsonb_agg(jsonb_build_object('permission', d.permission, 'region_id', d.region_id)
                             ORDER BY d.permission, d.region_id NULLS LAST)
              FROM (SELECT DISTINCT permission, region_id FROM removed) d)
      INTO v_removed_permissions, v_removed_regions, v_removed_grants
      FROM removed;

    -- 876 R4: the role assignments go with the grants. A role that survives a
    -- demotion hands its level's codes back on the next promotion, and one that
    -- survives deactivation hands them back on reactivation - the same
    -- resurrection 553 cleared the grants to stop. /* 876 R4 */
    WITH removed_roles AS (
      DELETE FROM public.admin_role_assignments
       WHERE admin_id = p_admin_id
       RETURNING role_key
    )
    SELECT array_agg(role_key ORDER BY role_key) INTO v_removed_roles FROM removed_roles;

    IF array_length(v_removed_roles, 1) IS NOT NULL THEN
      PERFORM public.write_audit(
        'ADMIN_ROLE_ASSIGNMENTS_CLEARED', 'admin_role_assignments', p_admin_id::text,
        jsonb_build_object('actor', p_actor::text,
                           'roles', to_jsonb(v_removed_roles),
                           'reason', p_reason));
    END IF;
$r4$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '876 R4: _admin_exec_role(uuid,uuid,text,text) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('876 R4' in v_def) > 0 THEN
    RAISE NOTICE '876 R4 (role change): already applied';
    RETURN;
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, a_decl, ''))) / length(a_decl) <> 1 THEN
    RAISE EXCEPTION '876 R4: role-change DECLARE anchor not exactly once';
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, a_clean, ''))) / length(a_clean) <> 1 THEN
    RAISE EXCEPTION '876 R4: role-change cleanup anchor not exactly once';
  END IF;
  v_def := replace(v_def, a_decl, i_decl);
  v_def := replace(v_def, a_clean, i_clean);
  EXECUTE v_def;
  IF position('876 R4' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '876 R4: role-change patch did not land';
  END IF;
END
$m876_exec_role$;

-- -------- _admin_exec_deactivate: so does deactivation --------
DO $m876_exec_deactivate$
DECLARE
  v_oid oid := to_regprocedure('public._admin_exec_deactivate(uuid,uuid,text)');
  v_def text;
  a_decl constant text := $t1$  v_removed_grants jsonb; -- 610 M9
$t1$;
  i_decl constant text := $t2$  v_removed_grants jsonb; -- 610 M9
  v_removed_roles text[]; -- 876 R4
$t2$;
  a_clean constant text := $t3$  WITH removed AS (
    DELETE FROM public.admin_permission_grants
     WHERE admin_id = p_admin_id
     RETURNING permission, region_id
  )
  SELECT array_agg(DISTINCT permission ORDER BY permission),
         array_agg(DISTINCT region_id ORDER BY region_id),
         (SELECT jsonb_agg(jsonb_build_object('permission', d.permission, 'region_id', d.region_id)
                           ORDER BY d.permission, d.region_id NULLS LAST)
            FROM (SELECT DISTINCT permission, region_id FROM removed) d)
    INTO v_removed_permissions, v_removed_regions, v_removed_grants
    FROM removed;
$t3$;
  i_clean constant text := $t4$  WITH removed AS (
    DELETE FROM public.admin_permission_grants
     WHERE admin_id = p_admin_id
     RETURNING permission, region_id
  )
  SELECT array_agg(DISTINCT permission ORDER BY permission),
         array_agg(DISTINCT region_id ORDER BY region_id),
         (SELECT jsonb_agg(jsonb_build_object('permission', d.permission, 'region_id', d.region_id)
                           ORDER BY d.permission, d.region_id NULLS LAST)
            FROM (SELECT DISTINCT permission, region_id FROM removed) d)
    INTO v_removed_permissions, v_removed_regions, v_removed_grants
    FROM removed;

  -- 876 R4: the role assignments go with the grants. A role that survives a
  -- demotion hands its level's codes back on the next promotion, and one that
  -- survives deactivation hands them back on reactivation - the same
  -- resurrection 553 cleared the grants to stop. /* 876 R4 */
  WITH removed_roles AS (
    DELETE FROM public.admin_role_assignments
     WHERE admin_id = p_admin_id
     RETURNING role_key
  )
  SELECT array_agg(role_key ORDER BY role_key) INTO v_removed_roles FROM removed_roles;

  IF array_length(v_removed_roles, 1) IS NOT NULL THEN
    PERFORM public.write_audit(
      'ADMIN_ROLE_ASSIGNMENTS_CLEARED', 'admin_role_assignments', p_admin_id::text,
      jsonb_build_object('actor', p_actor::text,
                         'roles', to_jsonb(v_removed_roles),
                         'reason', p_reason));
  END IF;
$t4$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '876 R4: _admin_exec_deactivate(uuid,uuid,text) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('876 R4' in v_def) > 0 THEN
    RAISE NOTICE '876 R4 (deactivate): already applied';
    RETURN;
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, a_decl, ''))) / length(a_decl) <> 1 THEN
    RAISE EXCEPTION '876 R4: deactivate DECLARE anchor not exactly once';
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, a_clean, ''))) / length(a_clean) <> 1 THEN
    RAISE EXCEPTION '876 R4: deactivate cleanup anchor not exactly once';
  END IF;
  v_def := replace(v_def, a_decl, i_decl);
  v_def := replace(v_def, a_clean, i_clean);
  EXECUTE v_def;
  IF position('876 R4' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '876 R4: deactivate patch did not land';
  END IF;
END
$m876_exec_deactivate$;

-- ============ the denial lives in every predicate that can authorize =========
--
-- PR 739 review, Major: a denial that only has_permission honours is advisory.
-- These four predicates are the whole set that can authorize off stored grants
-- without asking has_permission - checked from the live bodies, not from
-- comments. Each patch is anchored, idempotent and postchecked in the same shape
-- as the review-round patches above.

DO $m876_has_explicit_grant$
DECLARE
  v_def text;
  v_anchor constant text := $A$  RETURN EXISTS (
    SELECT 1 FROM public.admin_permission_grants g$A$;
  v_insert constant text := $I$  -- 876: an owner denial takes the code away here too. /* 876 */
  IF public._admin_denied(p_actor, p_permission) THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.admin_permission_grants g$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._has_explicit_grant(uuid,text,uuid)'));
  IF position('/* 876 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '876 aborted: _has_explicit_grant anchor not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public._has_explicit_grant(uuid,text,uuid)'));
  -- A postcheck that fails open certifies nothing. With v_def NULL both position() calls return
  -- NULL, NULL = 0 is NULL, the OR is NULL, and this block completes having checked nothing.
  -- The EXECUTE above aborts first today, so this is a latent shape, not a live fail-open - but
  -- the next edit that moves the EXECUTE, or that splits the block, makes it live.
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: _has_explicit_grant(uuid,text,uuid) is not on this database, so the postcheck below would certify a patch that was never applied. 803 creates it; apply 803 first.';
  END IF;
  IF position('/* 876 */' in v_def) = 0 OR position('_admin_denied' in v_def) = 0 THEN
    RAISE EXCEPTION '876 postcheck failed for _has_explicit_grant';
  END IF;
END $m876_has_explicit_grant$;

DO $m876_exec_requires_grant$
DECLARE
  v_def text;
  v_anchor constant text := $A$  -- the explicit grant is the only source; the default matrix does not count$A$;
  v_insert constant text := $I$  -- 876: an owner denial is refused before the grant is read. /* 876 */
  IF public._admin_denied(p_actor, p_permission) THEN
    RAISE EXCEPTION 'Not authorized: % has been denied to you', p_permission
      USING ERRCODE = '42501';
  END IF;

  -- the explicit grant is the only source; the default matrix does not count$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._exec_requires_grant(uuid,text,uuid)'));
  IF position('/* 876 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '876 aborted: _exec_requires_grant anchor not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public._exec_requires_grant(uuid,text,uuid)'));
  IF position('/* 876 */' in v_def) = 0 OR position('_admin_denied' in v_def) = 0 THEN
    RAISE EXCEPTION '876 postcheck failed for _exec_requires_grant';
  END IF;
END $m876_exec_requires_grant$;

DO $m876_can_grant_verified_badge$
DECLARE
  v_def text;
  v_anchor constant text := $A$    OR (public._is_active_admin_uid(p_uid)$A$;
  v_insert constant text := $I$    OR (NOT public._admin_denied(p_uid, 'VERIFICATION_GRANT') /* 876 */
        AND public._is_active_admin_uid(p_uid)$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._can_grant_verified_badge(uuid)'));
  IF position('/* 876 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '876 aborted: _can_grant_verified_badge anchor not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public._can_grant_verified_badge(uuid)'));
  IF position('/* 876 */' in v_def) = 0 OR position('_admin_denied' in v_def) = 0 THEN
    RAISE EXCEPTION '876 postcheck failed for _can_grant_verified_badge';
  END IF;
END $m876_can_grant_verified_badge$;

DO $m876_can_review_applications$
DECLARE
  v_def text;
  v_anchor constant text := $A$     AND (public._is_owner_uid(auth.uid())$A$;
  v_insert constant text := $I$     AND NOT public._admin_denied(auth.uid(), 'MEMBER_MODERATE') /* 876 */
     AND (public._is_owner_uid(auth.uid())$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public._can_review_applications(uuid)'));
  IF position('/* 876 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '876 aborted: _can_review_applications anchor not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public._can_review_applications(uuid)'));
  IF position('/* 876 */' in v_def) = 0 OR position('_admin_denied' in v_def) = 0 THEN
    RAISE EXCEPTION '876 postcheck failed for _can_review_applications';
  END IF;
END $m876_can_review_applications$;

DO $m876_admin_has_row_permission$
DECLARE
  v_def text;
  v_anchor constant text := $A$  RETURN EXISTS (
    SELECT 1 FROM public.admin_permission_grants g
     WHERE g.admin_id = v_actor
       AND g.permission = p_permission
       AND g.region_id IS NULL$A$;
  v_insert constant text := $I$  -- 876: an owner denial refuses the unresolved row too. This branch reads
  -- the grant table directly, so it is the one authorizer has_permission cannot
  -- cover (PR 739 review). /* 876 */
  IF public._admin_denied(v_actor, p_permission) THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.admin_permission_grants g
     WHERE g.admin_id = v_actor
       AND g.permission = p_permission
       AND g.region_id IS NULL$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.admin_has_row_permission(text,uuid,uuid)'));
  IF position('/* 876 */' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '876: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '876 aborted: admin_has_row_permission anchor not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.admin_has_row_permission(text,uuid,uuid)'));
  IF position('/* 876 */' in v_def) = 0 OR position('_admin_denied' in v_def) = 0 THEN
    RAISE EXCEPTION '876 postcheck failed for admin_has_row_permission';
  END IF;
END $m876_admin_has_row_permission$;
