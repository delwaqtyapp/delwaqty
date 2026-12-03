-- 661: lifting a sanction needs the code that imposing it needs.
--
-- Code review #1492: _member_exec_revoke_sanction had no permission check of
-- its own. revoke_sanction and restore_user gated on
-- has_permission('MEMBER_MODERATE', region), and MEMBER_MODERATE is one of the
-- 22 codes in _default_admin_permissions() (651), so every active admin passed
-- it without a single grant. After 658 imposing a sanction needs an explicit
-- grant while lifting one needed none: a zero-grant admin could undo a
-- suspension the owner had just imposed, and could undo a permanent ban the
-- owner alone can issue.
--
-- The guard goes in the exec, the same choke point 658 used, and calls 658's
-- _exec_requires_grant: explicit grant only, the default matrix does not
-- count, the owner passes. 661 therefore applies AFTER 658.
--
-- The code is the one that imposing needs, read from the sanction row's own
-- sanction_type with issue_sanction's mapping (warning -> MEMBER_WARN,
-- fine -> MEMBER_RESTRICT, suspension -> MEMBER_SUSPEND, else -> MEMBER_BAN).
-- MEMBER_MODERATE was the alternative and is rejected: it is not delegable
-- (603), so gating on it would make every revocation owner-only and the owner
-- could delegate no lift authority at all. With the per-type code the owner can
-- hand out MEMBER_WARN / MEMBER_RESTRICT / MEMBER_SUSPEND through the panel,
-- while lifting a ban needs MEMBER_BAN, which stays owner-issued.
--
-- Blast radius: the callers are revoke_sanction (client), decide_appeal (the
-- region's duty admin, or the owner) and restore_user (reactivation loop).
-- All three are admin actors, so unlike 658 there is no non-admin operational
-- path to exempt. Behaviour change worth naming: a duty admin approving an
-- appeal now needs the specific code for the sanction being lifted, not just
-- the duty assignment.
--
-- Preimage verified against security's live dump (2026-12-03):
-- _member_exec_revoke_sanction(uuid,uuid,text) md5(prosrc)
-- af9f5fea75807cf68a1ea74be6a245b4, DEFINER, search_path=public,pg_temp,
-- EXECUTE service_role only (authenticated=False). The anchor occurs exactly
-- once in that body. The same two statements also open revoke_sanction, so the
-- anchor check must stay scoped to the signature - it is.
--
-- Automatic expiry is untouched: _lift_expired_member_sanctions() loops over
-- sanctions whose end_date has passed and calls only _enforce_member_status. It
-- never calls this exec and passes no actor, so nothing scheduled starts
-- refusing.
--
-- restore_user revokes every active sanction of a member in one loop, so if the
-- member also holds a ban and the caller lacks MEMBER_BAN, the whole call
-- aborts and nothing is revoked - all-or-nothing, not a partial restore, which
-- would leave the member in a state nobody asked for.
--
-- Anchor patch of the LIVE body (as 584/649/658 do): one block is inserted;
-- everything else is preserved. Aborts unless the anchor is present exactly
-- once and the 661 marker is absent (re-runnable no-op).
-- Rollback: supabase/rollback/661_sanction_revoke_requires_grant_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $pre$
BEGIN
  IF to_regprocedure('public._exec_requires_grant(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '661 aborted: _exec_requires_grant missing (apply 658 first)';
  END IF;
  IF to_regprocedure('public._member_region_id(uuid)') IS NULL THEN
    RAISE EXCEPTION '661 aborted: _member_region_id missing';
  END IF;
  IF to_regprocedure('public._member_exec_revoke_sanction(uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '661 aborted: _member_exec_revoke_sanction missing';
  END IF;
END $pre$;

DO $patch$
DECLARE
  v_def text;
  v_sig constant text := 'public._member_exec_revoke_sanction(uuid,uuid,text)';
  v_anchor constant text := $a$  SELECT target_user_id INTO v_member_id FROM public.sanctions WHERE id = p_sanction_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sanction not found';
  END IF;
$a$;
  v_insert constant text := $i$  -- 661: lifting a sanction needs the code imposing it needs. /* 661 */
  PERFORM public._exec_requires_grant(
    p_actor,
    CASE (SELECT s.sanction_type FROM public.sanctions s WHERE s.id = p_sanction_id)
      WHEN 'warning' THEN 'MEMBER_WARN'
      WHEN 'fine' THEN 'MEMBER_RESTRICT'
      WHEN 'suspension' THEN 'MEMBER_SUSPEND'
      ELSE 'MEMBER_BAN'
    END,
    public._member_region_id(v_member_id));
$i$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 661 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '661 aborted: anchor not found exactly once in _member_exec_revoke_sanction - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || v_insert);
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 661 */' in v_def) = 0 THEN
    RAISE EXCEPTION '661 postcheck failed';
  END IF;
END $patch$;

-- CREATE OR REPLACE keeps existing grants; state them explicitly so a fresh
-- apply and a re-apply agree. This one is an internal helper: service_role only.
REVOKE ALL ON FUNCTION public._member_exec_revoke_sanction(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._member_exec_revoke_sanction(uuid, uuid, text) TO service_role;
