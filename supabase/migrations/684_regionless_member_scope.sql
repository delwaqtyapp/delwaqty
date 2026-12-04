-- 684: region-less members can be sanctioned / verified by a country admin.
--
-- Live hole, proven by the admin test (ADM-001): the test admin holds all
-- 49 codes scoped to Egypt, has_permission says true for MEMBER_WARN /
-- MEMBER_RESTRICT / MEMBER_SUSPEND, yet issue_sanction answers
-- "MEMBER_WARN has not been granted to you" for every member without a
-- region (26 of 28 users on prod). The same trap blocks
-- decide_user_verification ("Not authorized") for those members.
--
-- Root cause: two different NULL-region rules. has_permission (651) treats
-- a NULL region as "any grant row counts", so the read-side gate passes.
-- But the write side resolves the member's region with _member_region_id,
-- which returns NULL for a member with no region preference, and passes
-- that NULL into _exec_requires_grant (658), whose predicate only accepts
-- an UNSCOPED grant when the region is NULL:
--   (g.region_id IS NULL OR (p_region_id IS NOT NULL
--                            AND _region_within(g.region_id, p_region_id)))
-- An Egypt-scoped grant therefore never covers a region-less member.
--
-- Fix, following the ruling 655 already made for row regions ("an
-- unresolved row sits at the root region. A country-level admin covers
-- it"): route the member-derived region through _ops_scope_region, which
-- maps NULL to the root region. Only the call sites that pass a
-- member-derived region change; _exec_requires_grant itself is untouched,
-- so the genuinely unscoped execs (role / supervisor / suspend /
-- delete-by-approval, which pass NULL because the operation has no
-- region) keep today's strict rule (unscoped grant only). A small-region
-- admin still cannot act on a region-less member: their grant does not
-- cover the root, exactly as 655 rules for rows. The country admin can,
-- which is the reported case.
--
-- Call sites changed (anchor-patched, 658 style; each anchor must occur
-- exactly once or the migration aborts):
--   * _member_exec_sanction (658 insert): the grant region becomes
--     _ops_scope_region(_member_region_id(p_member_id)).
--   * _member_exec_delete (658 insert): same mapping instead of NULL, so
--     a country admin's MEMBER_DELETE grant covers a region-less member
--     (same trap, same family; the approval flow still gates the call).
--   * issue_sanction (baseline): the has_permission pre-check uses the
--     same mapped region, so the gate and the exec agree.
--   * decide_user_verification (361): the "target region must be known"
--     conjunct is dropped; the check becomes
--     has_permission('MEMBER_MODERATE', _ops_scope_region(v_target_regid)),
--     which the 361 body already uses for known regions.
--
-- Deliberately NOT changed: giving every member a default region at
-- signup would also fix the symptom, but it is a product decision (which
-- region is "default" for a new user?) and a bigger change; this patch
-- fixes the guard, which is the bug. No Dart change: the buttons already
-- render enabled; the server was the only broken part.
--
-- Pre-image: _member_exec_sanction / _member_exec_delete carry the 658
-- inserts; issue_sanction is the baseline body; decide_user_verification
-- is the 361 body. The DO block below aborts on any drift (anchor count
-- <> 1). Apply after 674 and 675. Depends on 658 (_exec_requires_grant)
-- and 652 (_ops_scope_region).
-- Rollback: supabase/rollback/684_regionless_member_scope_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $pre684$
BEGIN
  IF to_regprocedure('public._exec_requires_grant(uuid,text,uuid)') IS NULL
     OR to_regprocedure('public._ops_scope_region(uuid)') IS NULL
     OR to_regprocedure('public._member_region_id(uuid)') IS NULL THEN
    RAISE EXCEPTION '684 aborted: a permission helper is missing';
  END IF;
  IF to_regprocedure('public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)') IS NULL
     OR to_regprocedure('public._member_exec_delete(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.issue_sanction(uuid,text,text,integer,numeric,text)') IS NULL
     OR to_regprocedure('public.decide_user_verification(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '684 aborted: a patched function is missing';
  END IF;
END $pre684$;

DO $patch684$
DECLARE
  r record;
  v_def text;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      -- Sanction exec: the member's region, NULL-mapped to the root.
      ('public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)',
       $a$    public._member_region_id(p_member_id));$a$,
       $i$    public._ops_scope_region(public._member_region_id(p_member_id)) /* 684 */);$i$),
      -- Delete exec: same mapping instead of a bare NULL.
      ('public._member_exec_delete(uuid,uuid,text)',
       $a$  PERFORM public._exec_requires_grant(p_actor, 'MEMBER_DELETE', NULL);$a$,
       $i$  PERFORM public._exec_requires_grant(p_actor, 'MEMBER_DELETE', public._ops_scope_region(public._member_region_id(p_member_id)) /* 684 */);$i$),
      -- issue_sanction pre-check: same mapped region as the exec.
      ('public.issue_sanction(uuid,text,text,integer,numeric,text)',
       $a$  IF NOT public.has_permission(v_perm, public._member_region_id(p_member_id)) THEN$a$,
       $i$  IF NOT public.has_permission(v_perm, public._ops_scope_region(public._member_region_id(p_member_id)) /* 684 */) THEN$i$),
      -- Verification decisions: a missing target region no longer vetoes;
      -- _ops_scope_region maps it to the root (country admins cover it).
      ('public.decide_user_verification(uuid,text,text)',
       $a$  IF NOT (public._is_owner_uid(auth.uid())
          OR (v_target_regid IS NOT NULL
              AND public.has_permission('MEMBER_MODERATE', public._ops_scope_region(v_target_regid)))) THEN$a$,
       $i$  IF NOT (public._is_owner_uid(auth.uid())
          OR public.has_permission('MEMBER_MODERATE', public._ops_scope_region(v_target_regid) /* 684 */)) THEN$i$)
    ) AS t(sig, anchor, ins)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('/* 684 */' in v_def) > 0 THEN
      CONTINUE; -- already applied to this function
    END IF;
    IF (length(v_def) - length(replace(v_def, r.anchor, ''))) / length(r.anchor) <> 1 THEN
      RAISE EXCEPTION '684 aborted: anchor not found exactly once in % - reconcile drift before patching', r.sig;
    END IF;
    EXECUTE replace(v_def, r.anchor, r.ins);
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('/* 684 */' in v_def) = 0 THEN
      RAISE EXCEPTION '684 postcheck failed for %', r.sig;
    END IF;
  END LOOP;
END $patch684$;
