-- 721 rollback: restore the role-only drivers filter (R4-05). Reverses
-- the 721 anchor patch (same helper as 652). The pre-image is the
-- `AND (p_role IS NULL OR u.role = p_role)` line. No top-level
-- BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)') IS NULL THEN
    RAISE EXCEPTION 'A0: member_ops_list missing';
  END IF;
  IF position('/* 721 */' in pg_get_functiondef('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '721 rollback: the fix is not applied - nothing to roll back';
  END IF;
END $a0$;

CREATE TYPE pg_temp.p721r_rep AS (anchor text, replacement text, expected int);

CREATE FUNCTION pg_temp.p721r_fn(p_sig text, p_reps pg_temp.p721r_rep[]) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE
  v_oid regprocedure := to_regprocedure(p_sig);
  v_def text; v_new text; r pg_temp.p721r_rep; n int; m int;
BEGIN
  IF v_oid IS NULL THEN RAISE EXCEPTION '721 rollback aborted: % missing', p_sig; END IF;
  v_def := pg_get_functiondef(v_oid);
  v_new := v_def;
  FOREACH r IN ARRAY p_reps LOOP
    n := (length(v_new) - length(replace(v_new, r.anchor, ''))) / length(r.anchor);
    m := (length(v_new) - length(replace(v_new, r.replacement, ''))) / length(r.replacement);
    IF m >= 1 AND (n = 0 OR position(r.anchor in r.replacement) > 0) THEN CONTINUE; END IF; -- already rolled back
    IF n <> r.expected THEN
      RAISE EXCEPTION '721 rollback aborted: anchor found % times (expected %) in %: %', n, r.expected, p_sig, left(r.anchor, 80);
    END IF;
    v_new := replace(v_new, r.anchor, r.replacement);
  END LOOP;
  IF v_new <> v_def THEN EXECUTE v_new; END IF;
END $f$;

SELECT pg_temp.p721r_fn('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)', ARRAY[
  ($a$     AND (p_role IS NULL OR u.role = p_role
          OR (p_role = 'driver' AND EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = u.id)) /* 721 */)$a$,
   $i$     AND (p_role IS NULL OR u.role = p_role)$i$, 1)
]::pg_temp.p721r_rep[]);

DROP FUNCTION pg_temp.p721r_fn(text, pg_temp.p721r_rep[]);
DROP TYPE pg_temp.p721r_rep;

DO $post$
BEGIN
  IF position('/* 721 */' in pg_get_functiondef('public.member_ops_list(text,text,text,text,text,text,uuid,text,text,timestamptz,uuid,integer,integer)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '721 rollback: member_ops_list still carries the driver-row clause';
  END IF;
END $post$;
