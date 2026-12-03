-- 658: the approval path executes with the approver's authority, so the
-- approver must hold the permission the action needs.
--
-- Live hole, proven: submit_approval_request gates on is_admin() only,
-- decide_approval_request on is_admin + not-self + supervisor relation, and
-- _approval_apply dispatches into the _*_exec family, none of which consults a
-- permission. A zero-grant subordinate filed admin_create, a supervisor
-- approved it, and the target became an active admin. The same gap left
-- ADMIN_SUSPEND, ADMIN_ROLE_ASSIGN, ADMIN_REGION_ASSIGN,
-- ADMIN_SUPERVISOR_ASSIGN, MEMBER_BAN and MEMBER_DELETE gating nothing on that
-- path.
--
-- Design: one guard, _exec_requires_grant(actor, permission, region), called
-- from inside each exec function. Both paths funnel through the execs - the
-- approval path via _approval_apply, and the direct admin RPCs
-- (create_admin_account, assign_admin_role, deactivate_admin,
-- reactivate_admin, assign_admin_region, change_admin_supervisor,
-- admin_set_user_role, issue_sanction) - so one layer closes both. The
-- approval workflow itself is unchanged: a subordinate may still file, and the
-- supervisor relation is still required to decide.
--
-- The rule is the one grant_admin_permission already applies to a grantor: an
-- explicit admin_permission_grants row, unscoped or covering the target
-- region. The default in-scope matrix does not count - 649's premise, that a
-- default must be withholdable. The owner passes everything
-- (get_admin_permissions returns v_all). _owner_only_permission stays a rule
-- about who may GRANT a code (603): an admin holding such a code by an
-- owner-issued grant may still exercise it, which is exactly what 649 relies
-- on for ADMIN_CREATE. If the owner later wants admin management to be
-- owner-only outright, the refusal is one extra IF in the guard, and 649's
-- case B changes with it.
--
-- Blast radius, checked against every caller: the execs are also reached from
-- operational paths - cancel_order and report_delivery_refusal pass the owner
-- account (or the member) as the actor, delete_user_data passes the member,
-- owner_delete_member passes the owner. A non-admin actor therefore skips the
-- guard and keeps its existing authorization, so no operational flow starts
-- refusing. An admin account that is not active is refused outright.
--
-- Behaviour changes worth naming:
--   * ADMIN_* exec actions (create, deactivate, reactivate, region, role,
--     supervisor) now need the code held by an explicit grant, so the owner or
--     an admin the owner granted it to. ADMIN_CREATE has not been a default
--     since 649, so the create path is unchanged for a zero-grant admin.
--   * MEMBER_WARN / MEMBER_SUSPEND / MEMBER_RESTRICT are in the default
--     matrix, so a supervisor could suspend by default. From here the code
--     must be granted explicitly; all three are delegable, so the owner can
--     hand them out.
--   * reward_config_change needs SETTINGS_EDIT: a regional admin could change
--     their region's reward config with no grant at all, now it needs an
--     explicit SETTINGS_EDIT grant.
--   * offer_approve and offer_publish are valid approval types that
--     _approval_apply rejects with 'Unsupported request type' before any exec
--     runs; 658 does not change that.
--
-- Preimages verified against security's live dump (2026-12-03): every anchor
-- occurs exactly once in the live body. Recorded md5(prosrc) values as the dump
-- reports them, for traceability. The migration enforces the anchor count, not
-- these literals: the reported values are not reproducible from the printed
-- bodies (md5 of the printed body text differs), so a literal pin would abort
-- on a body that is in fact correct.
--   _admin_exec_create        71fdb9e49cc7621b98d28e85c45cdf74  (pre-649; 649
--                             rewrites this body, so it can carry no pin)
--   _admin_exec_deactivate    7f71288c8240f4824781bab5bed696d1
--   _admin_exec_reactivate    db24e17877666e62f3590f5d9d4f59f7
--   _admin_exec_region        c243582f4c0aa5480389e75bea71e975
--   _admin_exec_role          aefa17376b8a6dfb0f1c5551886db369
--   _admin_exec_supervisor    76684430668f8b739abca17bd467a18c
--   _member_exec_sanction     92359288f8ae910b18b48c7529c37c1e
--   _member_exec_delete       92e2e7ded2b3ae974fd40fc7236ed82e
--   _reward_config_exec       063cd4f05ca898fb45b00fac0d50ad14
-- All nine are DEFINER with search_path=public,pg_temp and service_role-only
-- EXECUTE (authenticated=False); the ACL block at the end restates exactly that.
-- The create anchor sits outside 649's block, so 658 is order-tolerant there.
--
-- The direct admin RPCs are already owner-only: 534's wrappers - both overloads
-- of assign_admin_role and of assign_admin_region, plus deactivate_admin,
-- reactivate_admin, change_admin_supervisor, admin_set_user_role and
-- create_admin_account - each require _is_owner_uid(auth.uid()) before
-- delegating to the _legacy_ bodies, and the _legacy_ bodies carry no client
-- grant. No overload is an unguarded path; the guard below is the second layer
-- for those, and the first layer for the approval path.
--
-- Anchor patch of the LIVE bodies (as 584/649 do): one block is inserted per
-- function, everything else is preserved. Each block aborts unless its anchor
-- is present exactly once and the 658 marker is absent (re-runnable no-op).
-- Apply after 648, 649 and 651 (needs _region_within from 554,
-- _owner_only_permission from 603, _member_region_id, _valid_permission).
-- Rollback: supabase/rollback/658_approval_exec_requires_grant_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $pre$
BEGIN
  IF to_regprocedure('public._region_within(uuid,uuid)') IS NULL
     OR to_regprocedure('public._owner_only_permission(text)') IS NULL
     OR to_regprocedure('public._member_region_id(uuid)') IS NULL
     OR to_regprocedure('public._is_active_admin_uid(uuid)') IS NULL
     OR to_regprocedure('public._valid_permission(text)') IS NULL THEN
    RAISE EXCEPTION '658 aborted: helper functions missing (554/603 not applied?)';
  END IF;
  IF to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)') IS NULL
     OR to_regprocedure('public._admin_exec_deactivate(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public._admin_exec_reactivate(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public._admin_exec_region(uuid,uuid,uuid,text)') IS NULL
     OR to_regprocedure('public._admin_exec_role(uuid,uuid,text,text)') IS NULL
     OR to_regprocedure('public._admin_exec_supervisor(uuid,uuid,uuid,text)') IS NULL
     OR to_regprocedure('public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)') IS NULL
     OR to_regprocedure('public._member_exec_delete(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public._reward_config_exec(uuid,uuid,text,jsonb,text)') IS NULL THEN
    RAISE EXCEPTION '658 aborted: an exec function is missing';
  END IF;
END $pre$;

CREATE OR REPLACE FUNCTION public._exec_requires_grant(p_actor uuid, p_permission text, p_region_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  -- the owner holds every permission
  IF public._is_owner_uid(p_actor) THEN
    RETURN;
  END IF;
  -- operational paths reach the execs with a non-admin actor and keep their
  -- own authorization; an inactive admin account is refused outright
  IF NOT public._is_active_admin_uid(p_actor) THEN
    IF EXISTS (
      SELECT 1 FROM public.users u
       WHERE u.id = p_actor AND u.role IN ('admin','owner')
    ) THEN
      RAISE EXCEPTION 'Not authorized: admin account is not active'
        USING ERRCODE = '42501';
    END IF;
    RETURN;
  END IF;
  IF p_permission IS NULL OR NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Unknown permission' USING ERRCODE = '42501';
  END IF;
  -- the explicit grant is the only source; the default matrix does not count
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_permission_grants g
     WHERE g.admin_id = p_actor
       AND g.permission = p_permission
       AND (g.region_id IS NULL
            OR (p_region_id IS NOT NULL
                AND public._region_within(g.region_id, p_region_id)))
  ) THEN
    RAISE EXCEPTION 'Not authorized: % has not been granted to you', p_permission
      USING ERRCODE = '42501';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public._exec_requires_grant(uuid, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._exec_requires_grant(uuid, text, uuid) TO service_role;

DO $patch$
DECLARE
  r record;
  v_def text;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      -- the five admin lifecycle execs: owner-issued codes, region argument
      -- only matters once a code is delegable
      ('public._admin_exec_create(uuid,uuid,uuid,uuid,text)',
       $a$  SELECT role INTO v_role FROM public.users WHERE id = p_user_id;$a$,
       $i$  -- 658: the approver must hold the code (see _exec_requires_grant). /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_CREATE', p_region_id);
$i$),
      ('public._admin_exec_deactivate(uuid,uuid,text)',
       $a$  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot deactivate yourself';$a$,
       $i$  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_SUSPEND', NULL);
$i$),
      ('public._admin_exec_reactivate(uuid,uuid,text)',
       $a$  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot reactivate yourself';$a$,
       $i$  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_SUSPEND', NULL);
$i$),
      ('public._admin_exec_region(uuid,uuid,uuid,text)',
       $a$  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot change your own scope';$a$,
       $i$  -- 658: the approver must hold the code, covering the target region. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_REGION_ASSIGN', p_region_id);
$i$),
      ('public._admin_exec_role(uuid,uuid,text,text)',
       $a$  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot change your own role';$a$,
       $i$  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_ROLE_ASSIGN', NULL);
$i$),
      ('public._admin_exec_supervisor(uuid,uuid,uuid,text)',
       $a$  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot change your own supervisor';$a$,
       $i$  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_SUPERVISOR_ASSIGN', NULL);
$i$),
      -- the member execs: the code follows the sanction type, exactly as
      -- issue_sanction already maps it
      ('public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)',
       $a$  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';$a$,
       $i$  -- 658: the approver must hold the code for this sanction type. /* 658 */
  PERFORM public._exec_requires_grant(
    p_actor,
    CASE p_sanction_type
      WHEN 'warning' THEN 'MEMBER_WARN'
      WHEN 'fine' THEN 'MEMBER_RESTRICT'
      WHEN 'suspension' THEN 'MEMBER_SUSPEND'
      ELSE 'MEMBER_BAN'
    END,
    public._member_region_id(p_member_id));
$i$),
      ('public._member_exec_delete(uuid,uuid,text)',
       $a$  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';$a$,
       $i$  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'MEMBER_DELETE', NULL);
$i$),
      ('public._reward_config_exec(uuid,uuid,text,jsonb,text)',
       $a$  IF p_reward_type NOT IN ('birthday','anniversary') THEN$a$,
       $i$  -- 658: the approver must hold SETTINGS_EDIT, covering the region. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'SETTINGS_EDIT', p_region_id);
$i$)
    ) AS t(sig, anchor, ins)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('/* 658 */' in v_def) > 0 THEN
      CONTINUE; -- already applied to this function
    END IF;
    IF (length(v_def) - length(replace(v_def, r.anchor, ''))) / length(r.anchor) <> 1 THEN
      RAISE EXCEPTION '658 aborted: anchor not found exactly once in % - reconcile drift before patching', r.sig;
    END IF;
    EXECUTE replace(v_def, r.anchor, r.ins || r.anchor);
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('/* 658 */' in v_def) = 0 THEN
      RAISE EXCEPTION '658 postcheck failed for %', r.sig;
    END IF;
  END LOOP;
END $patch$;

-- CREATE OR REPLACE keeps existing grants, but these are internal helpers:
-- state the ACL explicitly so a fresh apply and a re-apply agree.
REVOKE ALL ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_exec_create(uuid, uuid, uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public._admin_exec_deactivate(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_exec_deactivate(uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public._admin_exec_reactivate(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_exec_reactivate(uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public._admin_exec_region(uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_exec_region(uuid, uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public._admin_exec_role(uuid, uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_exec_role(uuid, uuid, text, text) TO service_role;
REVOKE ALL ON FUNCTION public._admin_exec_supervisor(uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._admin_exec_supervisor(uuid, uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public._member_exec_sanction(uuid, uuid, text, text, integer, numeric, text, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._member_exec_sanction(uuid, uuid, text, text, integer, numeric, text, boolean) TO service_role;
REVOKE ALL ON FUNCTION public._member_exec_delete(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._member_exec_delete(uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public._reward_config_exec(uuid, uuid, text, jsonb, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._reward_config_exec(uuid, uuid, text, jsonb, text) TO service_role;
