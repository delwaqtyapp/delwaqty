-- 744: appointment rights are per-permission, per-admin, owner-sourced (D-62/D-71).
--
-- Today, holding a delegable code implies being able to grant it, and
-- _admin_exec_create checks region containment, not level: a governorate
-- admin can create a village admin directly, grant a subordinate a set
-- equal to his own, and pass his appointment rights down the chain.
-- From here:
--   * a new table admin_appointment_grants records, per admin and per code,
--     whether he MAY grant it (region NULL = everywhere in his scope);
--     only the owner writes it, through grant_appointment_right /
--     revoke_appointment_right (owner-only RPCs);
--   * grant_admin_permission (R1) requires that appointment row in
--     addition to holding the code; (R5) refuses a grant that would leave
--     the target with a permission set equal to or larger than the
--     grantor's; (R6) a finance admin holds ONLY finance codes
--     (FINANCIAL_VIEW, FINANCIAL_SETTLEMENT_APPROVE, FINANCIAL_TOPUP_APPROVE,
--     FINANCIAL_WALLET_MANAGE, FINANCIAL_COLLECT — PLATFORM_REVENUE stays
--     owner-only, DT-07); (G4) the five finance codes are carved out of
--     the 603/610 owner-only gate, so R1 is the gate for them: a supervisor
--     the owner authorised via an appointment right CAN grant them (D-63);
--     PLATFORM_REVENUE and every other owner-only code stay refused
--     at the gate.
--   * _admin_exec_create (R3) requires the target region to be a DIRECT
--     CHILD of one of the appointer's assigned regions (no skipping a
--     level, no peer region, not the appointer's own region); (R4) the
--     supervisor must be the appointer himself.
--   * owner paths unchanged throughout; the default matrix never counts.
-- Backfill (H4, in this migration, explicit and auditable): every active
-- admin holding an EXPLICIT grant of a delegable code gets the matching
-- appointment-grant row, so nobody's existing workflow breaks on apply
-- day. No backfill for owner-only codes: the owner grants those rights
-- deliberately afterwards (e.g. a supervisor gets the finance-admin
-- grant right). granted_by on backfilled rows is the owner. If no owner
-- account exists, the backfill is SKIPPED with a NOTICE instead of
-- failing the migration; the owner grants rights deliberately afterwards.
-- Design: docs/DECISION_LOG.md ADR-165. Decisions: D-62, D-63, D-71, DT-07.
-- Anchor patches of the LIVE bodies (649/658/603 pattern): each block
-- aborts unless its anchor is present exactly once and the 744 marker is
-- absent (re-runnable no-op).
-- Table uniqueness uses a unique expression index, NOT a PRIMARY KEY on an
-- expression: Postgres rejects converting an expression index into a
-- constraint (ERROR 42809, as 603 already documents for uni_admin_perm).
-- Rollback: supabase/rollback/744_admin_appointment_grants_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).
-- Apply after 675 (no dependency on 676). H2 (745) applies after 676.

DO $a0$
BEGIN
  IF to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.grant_admin_permission(uuid,text,uuid)') IS NULL
     OR to_regprocedure('public._delegable_permission(text)') IS NULL
     OR to_regprocedure('public._owner_only_permission(text)') IS NULL
     OR to_regprocedure('public._region_within(uuid,uuid)') IS NULL
     OR to_regprocedure('public._is_owner_uid(uuid)') IS NULL
     OR to_regprocedure('public._is_active_admin_uid(uuid)') IS NULL
     OR to_regprocedure('public._valid_permission(text)') IS NULL THEN
    RAISE EXCEPTION '744 aborted: a function 744 patches or reads is missing';
  END IF;
  IF to_regclass('public.admin_permission_grants') IS NULL
     OR to_regclass('public.admin_region_assignments') IS NULL
     OR to_regclass('public.admin_management') IS NULL
     OR to_regclass('public.regions') IS NULL
     OR to_regclass('public.users') IS NULL THEN
    RAISE EXCEPTION '744 aborted: a table 744 reads is missing';
  END IF;
  -- No owner: only the H4 backfill needs one, and it skips itself with a
  -- NOTICE (below); the rest of the migration does not need an owner.
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE role = 'owner') THEN
    RAISE NOTICE '744: no owner account found — the H4 backfill will be skipped';
  END IF;
END
$a0$;

-- ------------------------------------------------------- H1: finance-code helper --

-- DT-07 (Decision Team, 2026-12-04): the finance-admin bundle is these five
-- codes; PLATFORM_REVENUE (the owner's revenue view) stays owner-only.
CREATE OR REPLACE FUNCTION public._finance_admin_code(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p_permission IN (
    'FINANCIAL_VIEW', 'FINANCIAL_SETTLEMENT_APPROVE', 'FINANCIAL_TOPUP_APPROVE',
    'FINANCIAL_WALLET_MANAGE', 'FINANCIAL_COLLECT'
  );
$function$;
REVOKE ALL ON FUNCTION public._finance_admin_code(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._finance_admin_code(text) TO service_role;

-- ------------------------------------------------------- H2: the rights table --

CREATE TABLE IF NOT EXISTS public.admin_appointment_grants (
  admin_id    uuid NOT NULL,
  permission  text NOT NULL,
  region_id   uuid,
  granted_by  uuid NOT NULL,
  granted_at  timestamptz DEFAULT now() NOT NULL
);
-- Uniqueness is a unique expression index (603/uni_admin_perm pattern): a
-- PRIMARY KEY cannot hold the COALESCE expression (ERROR 42809).
CREATE UNIQUE INDEX IF NOT EXISTS uni_admin_appt_grant
  ON public.admin_appointment_grants (admin_id, permission, COALESCE(region_id, '00000000-0000-0000-0000-000000000000'::uuid));
ALTER TABLE public.admin_appointment_grants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_appointment_grants FORCE ROW LEVEL SECURITY;
REVOKE INSERT, UPDATE, DELETE ON public.admin_appointment_grants FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.admin_appointment_grants FROM PUBLIC, anon;
-- Reads: the owner sees all rows; an admin sees only his own rights (the
-- appointment screen reads this table). No SELECT revoke: the policy governs.
DROP POLICY IF EXISTS admin_appointment_grants_select ON public.admin_appointment_grants;
CREATE POLICY admin_appointment_grants_select ON public.admin_appointment_grants
  FOR SELECT
  USING (public._is_owner_uid(auth.uid()) OR admin_id = auth.uid());

-- ------------------------------------------------------- H3: owner-only RPCs --

-- Only the owner writes this table. A delegate can never create an
-- appointment-grant row, so appointment rights never transfer (D-62).
CREATE OR REPLACE FUNCTION public.grant_appointment_right(p_admin_id uuid, p_permission text, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  IF NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Unknown permission';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_management m
    JOIN public.users u ON u.id = m.admin_id
    WHERE m.admin_id = p_admin_id AND m.is_active AND u.role = 'admin'
  ) THEN
    RAISE EXCEPTION 'Not an active admin';
  END IF;
  INSERT INTO public.admin_appointment_grants (admin_id, permission, region_id, granted_by)
  VALUES (p_admin_id, p_permission, p_region_id, auth.uid())
  ON CONFLICT DO NOTHING;
  PERFORM public.write_audit(
    'ADMIN_APPOINTMENT_RIGHT_GRANTED', 'admin_appointment_grants', p_admin_id::text,
    jsonb_build_object('actor', auth.uid()::text, 'permission', p_permission,
                       'region_id', p_region_id));
END;
$function$;
REVOKE ALL ON FUNCTION public.grant_appointment_right(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.grant_appointment_right(uuid, text, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.revoke_appointment_right(p_admin_id uuid, p_permission text, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rows integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.admin_appointment_grants
   WHERE admin_id = p_admin_id
     AND permission = p_permission
     AND region_id IS NOT DISTINCT FROM p_region_id;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RAISE EXCEPTION 'No such appointment right';
  END IF;
  PERFORM public.write_audit(
    'ADMIN_APPOINTMENT_RIGHT_REVOKED', 'admin_appointment_grants', p_admin_id::text,
    jsonb_build_object('actor', auth.uid()::text, 'permission', p_permission,
                       'region_id', p_region_id));
END;
$function$;
REVOKE ALL ON FUNCTION public.revoke_appointment_right(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_appointment_right(uuid, text, uuid) TO authenticated, service_role;

-- ------------------------------------------------------- H4: backfill --

-- Mirror today's behaviour for the 24 delegable codes: every active admin
-- holding an EXPLICIT grant of a delegable code gets the matching
-- appointment-grant row (region-scoped as the grant is). No backfill for
-- owner-only codes. Re-runnable (ON CONFLICT DO NOTHING).
DO $backfill$
DECLARE
  v_owner uuid;
BEGIN
  SELECT id INTO v_owner FROM public.users WHERE role = 'owner' ORDER BY created_at ASC LIMIT 1;
  IF v_owner IS NULL THEN
    RAISE NOTICE '744 backfill skipped: no owner account';
    RETURN;
  END IF;
  INSERT INTO public.admin_appointment_grants (admin_id, permission, region_id, granted_by)
  SELECT g.admin_id, g.permission, g.region_id, v_owner
    FROM public.admin_permission_grants g
    JOIN public.admin_management m ON m.admin_id = g.admin_id AND m.is_active
    JOIN public.users u ON u.id = g.admin_id AND u.role = 'admin'
   WHERE public._delegable_permission(g.permission)
  ON CONFLICT DO NOTHING;
END
$backfill$;

-- ------------------------------------------------------- H5: _admin_exec_create (R3/R4) --

-- One block before the role lookup (the 649/658 anchor): the strictly-below
-- rule and the appointer-is-supervisor rule. Owner exempt throughout.
DO $m744_create$
DECLARE
  v_def text;
  v_anchor constant text := $A$  SELECT role INTO v_role FROM public.users WHERE id = p_user_id;
$A$;
  v_insert constant text := $I$  -- 744 R3/R4: appointment is strictly one level below the appointer,
  -- and the appointer is the supervisor. /* 744 R3/R4 */
  IF NOT public._is_owner_uid(p_actor) THEN
    IF p_supervisor_id IS NOT NULL AND p_supervisor_id IS DISTINCT FROM p_actor THEN
      RAISE EXCEPTION 'Not authorized: the supervisor must be the appointer'
        USING ERRCODE = '42501';
    END IF;
    IF p_region_id IS NOT NULL AND NOT EXISTS (
      SELECT 1
        FROM public.admin_region_assignments a
        JOIN public.regions r ON r.id = p_region_id
       WHERE a.admin_id = p_actor
         AND r.parent_region_id = a.region_id
    ) THEN
      RAISE EXCEPTION 'Not authorized: the target region must be a direct child of one of your regions'
        USING ERRCODE = '42501';
    END IF;
  END IF;
$I$;
BEGIN
  IF to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '744 aborted: _admin_exec_create missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF position('/* 744 R3/R4 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '744: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '744 aborted: anchor not found exactly once in _admin_exec_create - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert || v_anchor);
  v_def := pg_get_functiondef(to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'));
  IF position('/* 744 R3/R4 */' in v_def) = 0 THEN
    RAISE EXCEPTION '744 postcheck failed for _admin_exec_create';
  END IF;
END $m744_create$;

-- ------------------------------------------------------- H6: grant_admin_permission (R1/R5/R6) --

-- R1: granting needs an appointment right, not just holding the code.
-- Inserted before the holds-this-permission check (which stays as the
-- second condition: you cannot grant a code you do not hold).
DO $m744_grant_r1$
DECLARE
  v_def text;
  v_anchor constant text := $A$    -- the actor must hold this very permission by an explicit grant that
    -- covers the region (the default in-scope matrix does not count)
$A$;
  v_insert constant text := $I$    -- 744 R1: granting needs an appointment right, not just holding
    -- the code. The right is per-permission, per-admin, owner-sourced. /* 744 R1 */
    IF NOT EXISTS (
      SELECT 1 FROM public.admin_appointment_grants ag
       WHERE ag.admin_id = v_actor AND ag.permission = p_permission
         AND (ag.region_id IS NULL
              OR public._region_within(ag.region_id, p_region_id))
    ) THEN
      RAISE EXCEPTION 'You do not hold the appointment right for this permission'
        USING ERRCODE = '42501';
    END IF;
$I$;
BEGIN
  IF to_regprocedure('public.grant_admin_permission(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '744 aborted: grant_admin_permission missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 744 R1 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '744: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '744 aborted: R1 anchor not found exactly once in grant_admin_permission - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert || v_anchor);
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 744 R1 */' in v_def) = 0 THEN
    RAISE EXCEPTION '744 postcheck failed for grant_admin_permission (R1)';
  END IF;
END $m744_grant_r1$;

-- R5/R6: strictly fewer permissions, and the finance-admin shape. Inserted
-- before the INSERT, so every authorization check above has already passed.
DO $m744_grant_r56$
DECLARE
  v_def text;
  v_anchor constant text := $A$  INSERT INTO public.admin_permission_grants (admin_id, permission, granted_by, region_id)
$A$;
  v_insert constant text := $I$  -- 744 R5/R6: the appointee must end with strictly fewer permissions
  -- than the grantor, and a finance admin holds only finance codes. /* 744 R5/R6 */
  -- 744 R5-TOCTOU: serialise grants to the same target before the R5
  -- read, so two concurrent grants cannot each pass R5 and together
  -- leave the target with a set equal to the grantor's. Xact-scoped
  -- advisory lock keyed on the target admin (namespace 744); it is
  -- released at commit/rollback, and re-taking it in one transaction
  -- is a no-op for the same session.
  PERFORM pg_advisory_xact_lock(744, hashtext(p_admin_id::text));
  IF NOT v_owner THEN
    IF NOT EXISTS (
      SELECT 1
        FROM (SELECT DISTINCT permission FROM public.admin_permission_grants
               WHERE admin_id = v_actor) ga
       WHERE ga.permission <> p_permission
         AND NOT EXISTS (
           SELECT 1 FROM public.admin_permission_grants gt
            WHERE gt.admin_id = p_admin_id AND gt.permission = ga.permission
         )
    ) THEN
      RAISE EXCEPTION 'Not authorized: the grant would give the target a permission set equal to or larger than yours'
        USING ERRCODE = '42501';
    END IF;
    IF public._finance_admin_code(p_permission) THEN
      IF EXISTS (
        SELECT 1 FROM public.admin_permission_grants gt
         WHERE gt.admin_id = p_admin_id
           AND NOT public._finance_admin_code(gt.permission)
      ) THEN
        RAISE EXCEPTION 'Not authorized: a finance admin holds only finance permissions'
          USING ERRCODE = '42501';
      END IF;
    ELSE
      IF EXISTS (
        SELECT 1 FROM public.admin_permission_grants gt
         WHERE gt.admin_id = p_admin_id
           AND public._finance_admin_code(gt.permission)
      ) THEN
        RAISE EXCEPTION 'Not authorized: a finance admin holds only finance permissions'
          USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;
$I$;
BEGIN
  IF to_regprocedure('public.grant_admin_permission(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '744 aborted: grant_admin_permission missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 744 R5/R6 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '744: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '744 aborted: R5/R6 anchor not found exactly once in grant_admin_permission - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert || v_anchor);
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 744 R5/R6 */' in v_def) = 0 THEN
    RAISE EXCEPTION '744 postcheck failed for grant_admin_permission (R5/R6)';
  END IF;
END $m744_grant_r56$;

-- ------------------------------------------------------- H7: grant_admin_permission (G4 carve-out) --

-- G4 (D-63): the five finance-admin codes are carved out of the 603/610
-- owner-only gate, so R1 is the gate for them. A supervisor the owner
-- authorised via an appointment right CAN grant a finance code (and must
-- still hold the code himself — the holds-check below is unchanged).
-- PLATFORM_REVENUE and every other owner-only code stay refused here.
-- The gate text is REPLACED (not inserted before), so the rollback
-- replaces it back with the original gate text.
DO $m744_grant_g4$
DECLARE
  v_def text;
  v_anchor constant text := $A$    IF public._owner_only_permission(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;
$A$;
  v_insert constant text := $I$    -- 744 G4: the five finance-admin codes are carved out of the
    -- owner-only gate (D-63: the finance admin is granted via
    -- Settings/appointment, not by code). R1 below is the gate for
    -- them: only a delegate holding an owner-granted appointment
    -- right for the code may grant it. PLATFORM_REVENUE and every
    -- other owner-only code stay refused here. /* 744 G4 */
    IF public._owner_only_permission(p_permission)
       AND NOT public._finance_admin_code(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;
$I$;
BEGIN
  IF to_regprocedure('public.grant_admin_permission(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '744 aborted: grant_admin_permission missing';
  END IF;
  IF to_regprocedure('public._finance_admin_code(text)') IS NULL THEN
    RAISE EXCEPTION '744 aborted: _finance_admin_code missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 744 G4 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '744: the body this block patches is absent - v_def is NULL, which means the object is missing, not drifted. The anchor arithmetic below cannot tell the difference, so it is checked first.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '744 aborted: G4 anchor not found exactly once in grant_admin_permission - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 744 G4 */' in v_def) = 0 THEN
    RAISE EXCEPTION '744 postcheck failed for grant_admin_permission (G4)';
  END IF;
END $m744_grant_g4$;

-- The CREATE OR REPLACE / anchor patches keep existing grants, but these are
-- internal helpers: state the ACL explicitly so a fresh apply and a re-apply
-- agree (649/658 pattern).
REVOKE ALL ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public.grant_admin_permission(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.grant_admin_permission(uuid, text, uuid) TO authenticated, service_role;
