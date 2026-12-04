-- 721: the drivers filter must match the driver row, not only the account
-- role (R4-05).
--
-- The dashboard counts 5 drivers (rows in the drivers table), but the
-- members list with the "driver" filter showed only 3: member_ops_list
-- filtered with `u.role = p_role`, so the two drivers whose account role is
-- a legacy value (one is 'delivery', created 2026-11-22) never appeared.
-- An admin searching for a captain by filter could not find them at all.
--
-- Fix: when p_role is 'driver', a user with a drivers row matches even when
-- their account role is something else. The role itself is deliberately NOT
-- rewritten: 'delivery' may still be referenced by older clients, and the
-- filter is the honest place to reconcile the two sources. The merchant /
-- provider filters keep the role-only pattern - no mismatch is evidenced
-- for them, and changing them without evidence would widen those filters.
--
-- Method: in-place anchor patch of the live body (as 652 does): exact anchor
-- checked, drift aborts, re-runnable no-op. Rollback:
-- supabase/rollback/721_member_ops_list_driver_row_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)') IS NULL THEN
    RAISE EXCEPTION 'A0: member_ops_list missing';
  END IF;
  IF position('AND (p_role IS NULL OR u.role = p_role)' in pg_get_functiondef('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'A0: member_ops_list lost the role filter anchor - reconcile drift first';
  END IF;
END $a0$;

CREATE TYPE pg_temp.p721_rep AS (anchor text, replacement text, expected int);

-- Anchor-patches the LIVE function body. Every anchor must occur exactly
-- the expected number of times (or the patch is already in: the replacement
-- is present and the anchor is not), else abort: reconcile drift first.
CREATE FUNCTION pg_temp.p721_fn(p_sig text, p_reps pg_temp.p721_rep[]) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE
  v_oid regprocedure := to_regprocedure(p_sig);
  v_def text; v_new text; r pg_temp.p721_rep; n int; m int;
BEGIN
  IF v_oid IS NULL THEN RAISE EXCEPTION '721 aborted: % missing', p_sig; END IF;
  v_def := pg_get_functiondef(v_oid);
  v_new := v_def;
  FOREACH r IN ARRAY p_reps LOOP
    n := (length(v_new) - length(replace(v_new, r.anchor, ''))) / length(r.anchor);
    m := (length(v_new) - length(replace(v_new, r.replacement, ''))) / length(r.replacement);
    IF m >= 1 AND (n = 0 OR position(r.anchor in r.replacement) > 0) THEN CONTINUE; END IF; -- already applied
    IF n <> r.expected THEN
      RAISE EXCEPTION '721 aborted: anchor found % times (expected %) in %: %', n, r.expected, p_sig, left(r.anchor, 80);
    END IF;
    v_new := replace(v_new, r.anchor, r.replacement);
  END LOOP;
  IF v_new <> v_def THEN EXECUTE v_new; END IF;
END $f$;

SELECT pg_temp.p721_fn('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)', ARRAY[
  ($a$     AND (p_role IS NULL OR u.role = p_role)$a$,
   $i$     AND (p_role IS NULL OR u.role = p_role
          OR (p_role = 'driver' AND EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = u.id)) /* 721 */)$i$, 1)
]::pg_temp.p721_rep[]);

DROP FUNCTION pg_temp.p721_fn(text, pg_temp.p721_rep[]);
DROP TYPE pg_temp.p721_rep;

DO $post$
BEGIN
  IF position('/* 721 */' in pg_get_functiondef('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '721: member_ops_list lost the driver-row clause';
  END IF;
  IF position('public._is_country_admin_uid(v_uid)' in pg_get_functiondef('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)'::regprocedure)) = 0
     AND position('v_admin_scoped' in pg_get_functiondef('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '721: member_ops_list lost its scope check';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '721: authenticated lost EXECUTE on member_ops_list';
  END IF;
END $post$;
