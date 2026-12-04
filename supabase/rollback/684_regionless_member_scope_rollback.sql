-- Rollback for 684: region-less members go back to being un-actionable.
--
-- WARNING: after this rollback, a country admin can no longer warn, fine,
-- suspend or verify a member with no region preference (ADM-001 returns:
-- "MEMBER_WARN has not been granted to you" / "Not authorized"), exactly
-- as before 684. The 658 inserts and the 361 verification check are
-- restored byte-for-byte; no other function changes.
--
-- The four patched call sites are reverted by the same anchor loop 684
-- used, with anchor and replacement swapped. Each site must still carry
-- its /* 684 */ marker; a site without one aborts the rollback.
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback684$
DECLARE
  r record;
  v_def text;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)',
       $a$    public._ops_scope_region(public._member_region_id(p_member_id)) /* 684 */);$a$,
       $i$    public._member_region_id(p_member_id));$i$),
      ('public._member_exec_delete(uuid,uuid,text)',
       $a$  PERFORM public._exec_requires_grant(p_actor, 'MEMBER_DELETE', public._ops_scope_region(public._member_region_id(p_member_id)) /* 684 */);$a$,
       $i$  PERFORM public._exec_requires_grant(p_actor, 'MEMBER_DELETE', NULL);$i$),
      ('public.issue_sanction(uuid,text,text,integer,numeric,text)',
       $a$  IF NOT public.has_permission(v_perm, public._ops_scope_region(public._member_region_id(p_member_id)) /* 684 */) THEN$a$,
       $i$  IF NOT public.has_permission(v_perm, public._member_region_id(p_member_id)) THEN$i$),
      ('public.decide_user_verification(uuid,text,text)',
       $a$  IF NOT (public._is_owner_uid(auth.uid())
          OR public.has_permission('MEMBER_MODERATE', public._ops_scope_region(v_target_regid) /* 684 */)) THEN$a$,
       $i$  IF NOT (public._is_owner_uid(auth.uid())
          OR (v_target_regid IS NOT NULL
              AND public.has_permission('MEMBER_MODERATE', public._ops_scope_region(v_target_regid)))) THEN$i$)
    ) AS t(sig, anchor, ins)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('/* 684 */' in v_def) = 0 THEN
      RAISE EXCEPTION '684 rollback aborted: % carries no 684 marker', r.sig;
    END IF;
    IF (length(v_def) - length(replace(v_def, r.anchor, ''))) / length(r.anchor) <> 1 THEN
      RAISE EXCEPTION '684 rollback aborted: anchor not found exactly once in %', r.sig;
    END IF;
    EXECUTE replace(v_def, r.anchor, r.ins);
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF position('/* 684 */' in v_def) > 0 THEN
      RAISE EXCEPTION '684 rollback postcheck failed for %', r.sig;
    END IF;
  END LOOP;
END $rollback684$;
