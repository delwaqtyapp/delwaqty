-- 1305: the appointment gate stops writing an appointment row.
--
-- WHY. `_assert_may_appoint` (885:135-176) is a gate: five wrappers call it to
-- decide whether the caller may act, and it writes
--
--     write_audit('ADMIN_APPOINTED', 'users', target,
--                 {actor, target, level, region, by})
--
-- as part of deciding. It writes that row before the change, for the owner
-- unconditionally, on every one of the five calls - so a demotion from admin to
-- customer leaves an "appointed, level country, region EG" row stamped at the
-- moment of the demotion, and a reader of the log alone concludes the opposite
-- of what happened. That row is in `public.activity_logs`, not
-- `public.audit_log`: `write_audit` inserts into activity_logs
-- (user_id, action, resource, resource_id, details, timestamp), and that is the
-- table the gate writes and the one a reviewer of this change should look at.
-- Both tables exist and both are in use; only one of them is misreported here.
-- It was written that way on
-- production at 09:08:43Z on 2026-12-10, next to the correct
-- ADMIN_ROLE_CHANGED, ADMIN_PERMISSIONS_CLEARED_ON_ROLE_CHANGE and
-- ADMIN_REGION_REMOVED rows for the same change.
--
-- THE FIVE CALL SITES, named. 885 patched exactly these five wrappers to call
-- the gate, and nothing else in the tree calls it:
--
--   admin_assign_region_by_id(text, uuid, text)   ADMIN_REGION_ASSIGN
--   assign_admin_region(uuid, uuid, text)         ADMIN_REGION_ASSIGN
--   assign_admin_region(text, text, text)         ADMIN_REGION_ASSIGN
--   admin_set_user_role(uuid, text)               ADMIN_ROLE_ASSIGN
--   admin_apply_role_template(uuid, uuid, text)   ADMIN_ROLE_ASSIGN
--
-- Checked, as asked: `admin_remove_region_assignment` (603:234) does not call
-- the gate at all - it carries its own checks and writes ADMIN_REGION_REMOVED -
-- so it is not part of this family and needs nothing here. The other lifecycle
-- executors (`_admin_exec_create`, `_admin_exec_role`, `_admin_exec_deactivate`,
-- `_admin_exec_reactivate`, `_admin_exec_region`) were never gated by this
-- function and each writes its own transition row already.
--
-- WHAT CHANGES. Three things, and nothing else:
--
--   1. The gate records nothing. It still refuses on APPOINT_NO_PERMISSION,
--      APPOINT_NOT_BELOW and APPOINT_OUTSIDE_REGION exactly as before; it just
--      stops claiming the appointment happened.
--   2. `_admin_exec_role`'s ADMIN_ROLE_CHANGED row gains `old_role`, so the row
--      that survives a role change says what it changed from and to rather than
--      only what it changed to. `v_target_role` is already read there under a
--      row lock, so this is one key in a jsonb object, not a new query.
--   3. `admin_set_user_role` takes the reason as a required argument and passes
--      it to `_admin_exec_role` instead of dropping it. This changes a
--      signature, so it is spelled out rather than slipped in: the two-argument
--      form is dropped and a three-argument form replaces it. A nullable reason
--      on the old form is how the nulls got there; the replacement refuses a
--      null or blank reason rather than writing one. No Dart call site calls
--      this RPC (checked: `lib/` has none; the app reaches role changes through
--      `admin_promote_and_configure_member` and `assign_admin_role`), so nothing
--      in the app breaks. The one in-tree caller is
--      `supabase/tests/admin_lockdown_534_regression.sql`, updated in this
--      patch. See section 4 for what is dropped and why.
--
-- After this, each of the five still has its own transition row where the
-- change happens: the three region wrappers end in `_admin_exec_region`
-- (ADMIN_REGION_CHANGED), `admin_set_user_role` ends in `_admin_exec_role`
-- (ADMIN_ROLE_CHANGED, now with both roles), and `admin_apply_role_template`
-- writes its own `log_admin_action('ADMIN_ROLE_CHANGE', ...)` with a before and
-- an after payload.
--
-- ORDER. This file assumes 1303 has run, which is what gives
-- `admin_assign_region_by_id` its transition row (1303 routes it through
-- `_admin_exec_region`). If 1305 is applied on its own, before 1303, that one
-- function would have no audit row for a region assignment, because until 1303
-- the only row it produced was the gate's. The last block below closes that
-- window in either order: it adds a transition row to that function only if the
-- function still writes the table itself. Once 1303 has run, the block finds
-- `_admin_exec_region` in the body and does nothing.
--
-- THE HISTORICAL ROWS ARE NOT TOUCHED. Production carries four ADMIN_APPOINTED
-- rows written by this defect. They are the record of what the code did, and
-- rewriting or deleting them would make the log say something that never
-- happened - the same defect this file is fixing, committed deliberately. Leave
-- them. If the log needs to explain them, that is a note appended to the
-- incident record, not an UPDATE to activity_logs.
--
-- ACCOUNT REGISTER. The two changes above are the ones this defect misreported;
-- the record of them belongs next to the migration that fixed the log.
--
-- On 2026-12-10 two accounts lost their admin authority on the owner's instruction, and one residue
-- was left on purpose.
--   4df46697 (delwaqty.app+sim-customer@gmail.com), a simulator account, held role 'admin', an active
--     admin_management row, one admin_region_assignments row at the country root with scope
--     'descendants' over EG, and 49 admin_permission_grants including VERIFICATION_GRANT,
--     FINANCIAL_SETTLEMENT_APPROVE, MEMBER_DELETE and MEMBER_VIEW_CHAT_HISTORY, from 2026-12-04
--     01:04:27Z to 2026-12-10 09:08:43Z. Removed through admin_set_user_role(...,'customer') and
--     admin_remove_region_assignment(...); the region preference it had written at source 'verified'
--     was downgraded to 'detected' by that RPC.
--   0775ddc0 (uireview.admin@delwaqty-test.invalid) held role 'admin' and an active admin_management row
--     while its account_status was 'suspended', so a single field stood between it and authority.
--     Defused on 2026-12-10 09:10:20Z through deactivate_admin, which sets is_active = false,
--     records role_before_deactivation = 'admin' and flips role to 'customer'.
--   Both rows keep user_type = 'admin' on purpose. Nothing reads it: no policy references user_type,
--     _is_active_admin_uid reads role, account_status and admin_management, and the owner's own row is
--     role 'owner' with user_type 'customer'. A later migration may normalise the field; nothing needs
--     it now, and a hand edit of a privileged column is what 1297 exists to prevent.
--   Two accounts have ever ended up with user_type = 'admin' and no authority: the two above. A third
--     was created as an admin the same way on 2026-11-30 (790f4290, mahmoudelmasrysoliman@gmail.com,
--     role changed three seconds later) and is now role 'merchant', user_type 'merchant', active, with
--     no tree row, no grants and no assignment. admin_users holds zero rows.
--
-- Both of those demotions went through `admin_set_user_role`, and both of their
-- ADMIN_ROLE_CHANGED rows carry `reason = null`: the wrapper had nowhere to put a
-- reason and the legacy body passed a literal NULL. The change is auditable by
-- actor, target and time, and not by why. Section 4 below closes that.

-- Rollback: supabase/rollback/1305_appointment_gate_stops_auditing_rollback.sql
-- Security reviewer GO is required before this is applied to prod.

BEGIN;

DO $gate$
DECLARE
  v_missing text[] := '{}';
  v_def text;
BEGIN
  IF to_regprocedure('public._assert_may_appoint(uuid,uuid,text,uuid,text)') IS NULL THEN
    v_missing := v_missing || '_assert_may_appoint(uuid,uuid,text,uuid,text) is missing';
  END IF;
  IF to_regprocedure('public._admin_exec_role(uuid,uuid,text,text)') IS NULL THEN
    v_missing := v_missing || '_admin_exec_role(uuid,uuid,text,text) is missing';
  END IF;

  -- Idempotency: a body that already has the shape this file leaves behind is
  -- not an error, so the two checks below are about being able to find the
  -- anchor, not about the file not having run yet.
  v_def := pg_get_functiondef('public._admin_exec_role(uuid,uuid,text,text)'::regprocedure);
  IF position('''new_role'', p_new_role' in v_def) = 0
     AND position('''old_role'', v_target_role' in v_def) = 0 THEN
    v_missing := v_missing || '_admin_exec_role no longer carries the ADMIN_ROLE_CHANGED payload this file anchors on';
  END IF;

  IF array_length(v_missing, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1305 abort: %', array_to_string(v_missing, '; ');
  END IF;
END
$gate$;

-- ── 1. The gate asserts; it does not record ──────────────────────────────────
-- Everything but the two write_audit calls is 885's body, unchanged: the owner
-- short-circuit, the permission ask without a region, the level rank, the
-- containment check and the three error codes.
CREATE OR REPLACE FUNCTION public._assert_may_appoint(
  p_actor uuid, p_target uuid, p_target_level text, p_region uuid, p_permission text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_actor_level text;
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  -- 1305: the owner short-circuits here, and this is where the ADMIN_APPOINTED
  -- row used to be written before anything had happened.
  IF public._is_owner_uid(p_actor) THEN
    RETURN;
  END IF;
  -- The action's own code, asked without a region on purpose: has_permission()
  -- applies _region_in_scope itself, so passing the region here would turn every
  -- out-of-region attempt into APPOINT_NO_PERMISSION and APPOINT_OUTSIDE_REGION
  -- could never fire.
  IF NOT public.has_permission(p_permission, NULL) THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  v_actor_level := public._admin_level_uid(p_actor);
  IF public._admin_level_rank(p_target_level) >= public._admin_level_rank(v_actor_level)
     OR public._admin_level_rank(p_target_level) = 0 THEN
    RAISE EXCEPTION 'APPOINT_NOT_BELOW' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public._region_in_scope(p_actor, p_region) THEN
    RAISE EXCEPTION 'APPOINT_OUTSIDE_REGION' USING ERRCODE = 'P0001';
  END IF;
END
$f$;

-- ── 2. The role-change row says from and to ──────────────────────────────────
-- An anchor patch rather than a rewrite: this body has been patched four times
-- (553, 572, 610, 876) and re-emitting it by hand is how a migration loses
-- somebody else's fix. The anchor is the audit call as it stands, and the count
-- check aborts if it is not exactly once.
DO $role_row$
DECLARE
  v_def text;
  v_anchor text := $q$    jsonb_build_object('actor', p_actor::text, 'new_role', p_new_role,
                       'reason', p_reason));$q$;
  v_repl text := $q$    jsonb_build_object('actor', p_actor::text, 'old_role', v_target_role,
                       'new_role', p_new_role, 'reason', p_reason));$q$;
  n int;
BEGIN
  v_def := pg_get_functiondef('public._admin_exec_role(uuid,uuid,text,text)'::regprocedure);
  IF position('old_role' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  n := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF n <> 1 THEN
    RAISE EXCEPTION '1305 abort: the ADMIN_ROLE_CHANGED payload anchor appears % times in _admin_exec_role (expected 1)', n;
  END IF;
  EXECUTE replace(v_def, v_anchor, v_repl);
END
$role_row$;

-- ── 3. No audit gap if this lands before 1303 ────────────────────────────────
-- `admin_assign_region_by_id` produces its transition row through
-- `_admin_exec_region` after 1303 and produced it only through the gate before.
-- This block adds a transition row to the pre-1303 body and does nothing at all
-- to the post-1303 one, so the order these two land in does not matter.
DO $audit_gap$
DECLARE
  v_def text;
  v_anchor text := $q$    END;
  END IF;
END;$q$;
  v_repl text := $q$    END;
  END IF;

  PERFORM public.write_audit(
    'ADMIN_REGION_CHANGED', 'admin_region_assignments', v_admin_id::text,
    jsonb_build_object('actor', auth.uid()::text, 'region_id', p_region_id,
                       'scope', p_scope, 'by', 'admin_assign_region_by_id'));
END;$q$;
  n int;
BEGIN
  v_def := pg_get_functiondef('public.admin_assign_region_by_id(text,uuid,text)'::regprocedure);
  IF position('_admin_exec_region' in v_def) > 0 THEN
    RETURN; -- 1303 is in place: the executor writes the row.
  END IF;
  IF position('ADMIN_REGION_CHANGED' in v_def) > 0 THEN
    RETURN; -- already patched by an earlier run of this file.
  END IF;
  n := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF n <> 1 THEN
    RAISE EXCEPTION '1305 abort: the audit-gap anchor appears % times in admin_assign_region_by_id (expected 1)', n;
  END IF;
  EXECUTE replace(v_def, v_anchor, v_repl);
END
$audit_gap$;

-- ── 4. the reason is plumbed, not dropped ────────────────────────────────────
-- `admin_set_user_role` -> `_legacy_admin_set_user_role` -> `_admin_exec_role`,
-- and the literal NULL was in the middle of that chain. A reason cannot be
-- added to a call that has no parameter for it, so both functions get one:
--
--   admin_set_user_role(p_user_id uuid, p_role text, p_reason text)
--   _legacy_admin_set_user_role(p_user_id uuid, p_role text, p_reason text)
--
-- Both two-argument forms are dropped in the same transaction. They are not
-- kept as nullable-reason shims: a shim would take the call, write the null and
-- look healthy, which is exactly the failure this section exists to remove. A
-- caller that has not been updated fails at the call instead, and the error
-- names the missing argument.
--
-- The legacy body is taken from the live definition and patched in two places
-- (the parameter list and the NULL), not retyped: it carries the baseline's own
-- authority checks and the "Use create_admin_account to create admins"
-- refusal, and a hand-written copy of those is how they get lost.
--
-- What this does not do: it does not invent reasons for the two demotions
-- already in the log, and it does not make the reason mandatory everywhere.
-- `_admin_exec_role` still accepts a null from the approval executor
-- (`_approval_execute`, baseline 1367, which passes
-- COALESCE(p_reason, payload->>'reason') and can still be null). That is a
-- different caller with its own payload and is named here so the next reader
-- does not assume the log is complete.
DO $reason$
DECLARE
  v_def text;
  v_a1 text := $q$FUNCTION public._legacy_admin_set_user_role(p_user_id uuid, p_role text)$q$;
  v_a2 text := $q$  PERFORM public._admin_exec_role(auth.uid(), p_user_id, p_role, NULL);$q$;
  n int;
BEGIN
  IF to_regprocedure('public._legacy_admin_set_user_role(uuid,text,text)') IS NULL THEN
    v_def := pg_get_functiondef('public._legacy_admin_set_user_role(uuid,text)'::regprocedure);

    n := (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1);
    IF n <> 1 THEN
      RAISE EXCEPTION '1305 abort: the _legacy_admin_set_user_role signature appears % times (expected 1)', n;
    END IF;
    v_def := replace(v_def, v_a1, $r$FUNCTION public._legacy_admin_set_user_role(p_user_id uuid, p_role text, p_reason text)$r$);

    n := (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2);
    IF n <> 1 THEN
      RAISE EXCEPTION '1305 abort: the null reason call appears % times in _legacy_admin_set_user_role (expected 1)', n;
    END IF;
    v_def := replace(v_def, v_a2, $r$  PERFORM public._admin_exec_role(auth.uid(), p_user_id, p_role, p_reason);$r$);

    EXECUTE v_def;
    REVOKE ALL ON FUNCTION public._legacy_admin_set_user_role(uuid, text, text) FROM PUBLIC, anon, authenticated;
  END IF;

  IF to_regprocedure('public.admin_set_user_role(uuid,text,text)') IS NULL THEN
    EXECUTE $f$
      CREATE FUNCTION public.admin_set_user_role(p_user_id uuid, p_role text, p_reason text)
       RETURNS void
       LANGUAGE plpgsql
       SECURITY DEFINER
       SET search_path TO 'public', 'pg_temp'
      AS $body$
      BEGIN
        IF auth.uid() IS NULL THEN
          RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
        END IF;
        IF p_reason IS NULL OR btrim(p_reason) = '' THEN
          RAISE EXCEPTION 'ROLE_CHANGE_REASON_REQUIRED' USING ERRCODE = '22023',
            HINT = 'Pass the reason the role is changing; it is written to the ADMIN_ROLE_CHANGED row.';
        END IF;
        PERFORM public._assert_may_appoint(auth.uid(), p_user_id,
          public._admin_level_uid(p_user_id),
          (SELECT a.region_id FROM public.admin_region_assignments a
            WHERE a.admin_id = p_user_id ORDER BY a.region_id LIMIT 1),
          'ADMIN_ROLE_ASSIGN');
        PERFORM public._legacy_admin_set_user_role(p_user_id => p_user_id,
                                                   p_role => p_role,
                                                   p_reason => p_reason);
      END;
      $body$;
    $f$;
    REVOKE ALL ON FUNCTION public.admin_set_user_role(uuid, text, text) FROM PUBLIC, anon;
    GRANT EXECUTE ON FUNCTION public.admin_set_user_role(uuid, text, text) TO authenticated, service_role;
  END IF;

  -- The two-argument forms go last, so there is no moment inside this
  -- transaction in which neither exists.
  IF to_regprocedure('public.admin_set_user_role(uuid,text)') IS NOT NULL THEN
    DROP FUNCTION public.admin_set_user_role(uuid, text);
  END IF;
  IF to_regprocedure('public._legacy_admin_set_user_role(uuid,text)') IS NOT NULL THEN
    DROP FUNCTION public._legacy_admin_set_user_role(uuid, text);
  END IF;
END
$reason$;

-- ── Postcheck ────────────────────────────────────────────────────────────────
DO $post$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._assert_may_appoint(uuid,uuid,text,uuid,text)'::regprocedure);
  IF position('write_audit' in v_def) > 0 THEN
    RAISE EXCEPTION '1305 postcheck: _assert_may_appoint still writes an audit row';
  END IF;
  IF position('APPOINT_OUTSIDE_REGION' in v_def) = 0
     OR position('APPOINT_NOT_BELOW' in v_def) = 0
     OR position('APPOINT_NO_PERMISSION' in v_def) = 0 THEN
    RAISE EXCEPTION '1305 postcheck: _assert_may_appoint lost one of its three refusals - this file must remove the audit write and nothing else';
  END IF;

  v_def := pg_get_functiondef('public._admin_exec_role(uuid,uuid,text,text)'::regprocedure);
  IF position('''old_role'', v_target_role' in v_def) = 0 THEN
    RAISE EXCEPTION '1305 postcheck: _admin_exec_role does not record the previous role';
  END IF;

  v_def := pg_get_functiondef('public.admin_assign_region_by_id(text,uuid,text)'::regprocedure);
  IF position('_admin_exec_region' in v_def) = 0
     AND position('ADMIN_REGION_CHANGED' in v_def) = 0 THEN
    RAISE EXCEPTION '1305 postcheck: admin_assign_region_by_id has no transition row in either shape';
  END IF;

  IF to_regprocedure('public.admin_set_user_role(uuid,text)') IS NOT NULL
     OR to_regprocedure('public._legacy_admin_set_user_role(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1305 postcheck: a two-argument form survived, so a caller can still write a null reason';
  END IF;
  v_def := pg_get_functiondef('public._legacy_admin_set_user_role(uuid,text,text)'::regprocedure);
  IF position('p_reason' in v_def) = 0 OR position('p_role, NULL' in v_def) > 0 THEN
    RAISE EXCEPTION '1305 postcheck: _legacy_admin_set_user_role still drops the reason';
  END IF;
  v_def := pg_get_functiondef('public.admin_set_user_role(uuid,text,text)'::regprocedure);
  IF position('ROLE_CHANGE_REASON_REQUIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '1305 postcheck: admin_set_user_role does not refuse a missing reason';
  END IF;
END
$post$;

COMMIT;
