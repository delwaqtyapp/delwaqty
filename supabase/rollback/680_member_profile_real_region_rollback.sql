-- 680 rollback: restore the scoped-root display in the member profile RPCs
-- (R4-04). Reverses the 680 anchor patches (same helper as 652). The
-- pre-image is the 361 body: get_member_profile's location block returns
-- v_region (scoped root) with the preference-join name, and
-- get_member_ops_profile's region field returns the preference as-is.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public.get_member_profile(uuid)') IS NULL THEN
    RAISE EXCEPTION 'A0: get_member_profile missing';
  END IF;
  IF to_regprocedure('public.get_member_ops_profile(uuid)') IS NULL THEN
    RAISE EXCEPTION 'A0: get_member_ops_profile missing';
  END IF;
  IF position('v_real_region' in pg_get_functiondef('public.get_member_profile(uuid)'::regprocedure)) = 0
     OR position('IS DISTINCT FROM public._ops_scope_region(NULL)' in pg_get_functiondef('public.get_member_ops_profile(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '680 rollback: the fix is not applied - nothing to roll back';
  END IF;
END $a0$;

CREATE TYPE pg_temp.p680r_rep AS (anchor text, replacement text, expected int);

CREATE FUNCTION pg_temp.p680r_fn(p_sig text, p_reps pg_temp.p680r_rep[]) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE
  v_oid regprocedure := to_regprocedure(p_sig);
  v_def text; v_new text; r pg_temp.p680r_rep; n int; m int;
BEGIN
  IF v_oid IS NULL THEN RAISE EXCEPTION '680 rollback aborted: % missing', p_sig; END IF;
  v_def := pg_get_functiondef(v_oid);
  v_new := v_def;
  FOREACH r IN ARRAY p_reps LOOP
    n := (length(v_new) - length(replace(v_new, r.anchor, ''))) / length(r.anchor);
    m := (length(v_new) - length(replace(v_new, r.replacement, ''))) / length(r.replacement);
    IF m >= 1 AND (n = 0 OR position(r.anchor in r.replacement) > 0) THEN CONTINUE; END IF; -- already rolled back
    IF n <> r.expected THEN
      RAISE EXCEPTION '680 rollback aborted: anchor found % times (expected %) in %: %', n, r.expected, p_sig, left(r.anchor, 80);
    END IF;
    v_new := replace(v_new, r.anchor, r.replacement);
  END LOOP;
  IF v_new <> v_def THEN EXECUTE v_new; END IF;
END $f$;

SELECT pg_temp.p680r_fn('public.get_member_profile(uuid)', ARRAY[
  ($a$  v_region_name text;
  v_real_region uuid;$a$,
   $i$  v_region_name text;$i$, 1),
  ($a$  IF v_loc THEN
    -- 680: show the member's REAL region, not the scoped one. v_region is
    -- wrapped in _ops_scope_region (NULL -> root) for the permission checks
    -- above, so a regionless member displayed as the root ("Egypt") with an
    -- empty name. A preference of the root itself is the same default, not
    -- a real region: report "no region" (NULL id and name).
    SELECT p.region_id, r.name_en INTO v_real_region, v_region_name
    FROM public.user_region_preferences p
    LEFT JOIN public.regions r ON r.id = p.region_id
    WHERE p.user_id = p_member_id
    ORDER BY p.updated_at DESC
    LIMIT 1;
    IF v_real_region IS NOT NULL AND v_real_region = public._ops_scope_region(NULL) THEN
      v_real_region := NULL;
      v_region_name := NULL;
    END IF;
    v_result := v_result || jsonb_build_object(
      'location', jsonb_build_object('region_id', v_real_region, 'region_name', v_region_name));
  END IF;$a$,
   $i$  IF v_loc THEN
    SELECT r.name_en INTO v_region_name
    FROM public.user_region_preferences p
    LEFT JOIN public.regions r ON r.id = p.region_id
    WHERE p.user_id = p_member_id
    ORDER BY p.updated_at DESC
    LIMIT 1;
    v_result := v_result || jsonb_build_object(
      'location', jsonb_build_object('region_id', v_region, 'region_name', v_region_name));
  END IF;$i$, 1)
]::pg_temp.p680r_rep[]);

SELECT pg_temp.p680r_fn('public.get_member_ops_profile(uuid)', ARRAY[
  ($a$    'region', (
      -- 680: a preference of the root region is the default, not a real
      -- region - report no region (NULL) instead of "Egypt". A real
      -- preference is unchanged.
      SELECT CASE WHEN up.region_id IS DISTINCT FROM public._ops_scope_region(NULL)
        THEN jsonb_build_object(
          'region_id', up.region_id,
          'label', public._region_label_path(up.region_id))
        ELSE NULL END
        FROM public.user_region_preferences up
       WHERE up.user_id = p_member_id ORDER BY up.updated_at DESC LIMIT 1
    ),$a$,
   $i$    'region', (
      SELECT jsonb_build_object(
        'region_id', up.region_id,
        'label', public._region_label_path(up.region_id))
        FROM public.user_region_preferences up
       WHERE up.user_id = p_member_id ORDER BY up.updated_at DESC LIMIT 1
    ),$i$, 1)
]::pg_temp.p680r_rep[]);

DROP FUNCTION pg_temp.p680r_fn(text, pg_temp.p680r_rep[]);
DROP TYPE pg_temp.p680r_rep;

DO $post$
BEGIN
  IF position('v_real_region' in pg_get_functiondef('public.get_member_profile(uuid)'::regprocedure)) > 0
     OR position('IS DISTINCT FROM public._ops_scope_region(NULL)' in pg_get_functiondef('public.get_member_ops_profile(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '680 rollback: a profile RPC still carries the fix';
  END IF;
  IF position('v_region := public._ops_scope_region(public._member_region_id(p_member_id));' in pg_get_functiondef('public.get_member_profile(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '680 rollback: get_member_profile lost its scoped permission region';
  END IF;
END $post$;
