-- 680: a member file must not show a region the member does not have (R4-04).
--
-- The Round 4 admin test opened a merchant's file and found it written that
-- he is in region "Egypt", while the member's real record has no region at
-- all (26 of 28 members are regionless). Two display fields lied, in
-- opposite ways, because they reused the permission scope instead of the
-- member's real region:
--   * get_member_profile returns location.region_id from v_region, which is
--     wrapped in _ops_scope_region for the permission checks above (NULL
--     maps to the root region), while region_name comes from the preference
--     join, which finds nothing - so the file showed {region_id: the Egypt
--     root, region_name: null}.
--   * get_member_ops_profile (the drawer behind the member file) returns
--     region.label from the preference; a preference of the root region
--     itself - the default, not a real governorate - renders as "Egypt".
-- Meanwhile the guard that decides sanctions sees the real (absent) region
-- and refuses, so the file promised an action the admin could not take.
--
-- Fix (display only; every permission check keeps the scoped region):
-- both RPCs now report the member's REAL region - the newest preference -
-- and treat the root region itself as "no region" (NULL id, NULL name /
-- NULL region object), because the root is the default, not a place the
-- member is in. A member with a real region (Alexandria) is unchanged.
-- The guard side is a separate item (ADM-001 / migration 684, R4-15).
--
-- Method: in-place anchor patches of the live bodies (as 652 does): exact
-- anchors checked, drift aborts, re-runnable no-op. Rollback:
-- supabase/rollback/680_member_profile_real_region_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public.get_member_profile(uuid)') IS NULL THEN
    RAISE EXCEPTION 'A0: get_member_profile missing';
  END IF;
  IF to_regprocedure('public.get_member_ops_profile(uuid)') IS NULL THEN
    RAISE EXCEPTION 'A0: get_member_ops_profile missing';
  END IF;
  IF to_regprocedure('public._ops_scope_region(uuid)') IS NULL THEN
    RAISE EXCEPTION 'A0: _ops_scope_region missing';
  END IF;
  IF position('v_region := public._ops_scope_region(public._member_region_id(p_member_id));' in pg_get_functiondef('public.get_member_profile(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'A0: get_member_profile is not the 361 body (scoped-region line missing) - reconcile drift first';
  END IF;
  IF position('v_member_regid := public._ops_scope_region(v_member_regid);' in pg_get_functiondef('public.get_member_ops_profile(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'A0: get_member_ops_profile is not the 361 body (scoped-region line missing) - reconcile drift first';
  END IF;
END $a0$;

CREATE TYPE pg_temp.p680_rep AS (anchor text, replacement text, expected int);

-- Anchor-patches the LIVE function body. Every anchor must occur exactly
-- the expected number of times (or the patch is already in: the replacement
-- is present and the anchor is not), else abort: reconcile drift first.
CREATE FUNCTION pg_temp.p680_fn(p_sig text, p_reps pg_temp.p680_rep[]) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE
  v_oid regprocedure := to_regprocedure(p_sig);
  v_def text; v_new text; r pg_temp.p680_rep; n int; m int;
BEGIN
  IF v_oid IS NULL THEN RAISE EXCEPTION '680 aborted: % missing', p_sig; END IF;
  v_def := pg_get_functiondef(v_oid);
  v_new := v_def;
  FOREACH r IN ARRAY p_reps LOOP
    n := (length(v_new) - length(replace(v_new, r.anchor, ''))) / length(r.anchor);
    m := (length(v_new) - length(replace(v_new, r.replacement, ''))) / length(r.replacement);
    IF m >= 1 AND (n = 0 OR position(r.anchor in r.replacement) > 0) THEN CONTINUE; END IF; -- already applied
    IF n <> r.expected THEN
      RAISE EXCEPTION '680 aborted: anchor found % times (expected %) in %: %', n, r.expected, p_sig, left(r.anchor, 80);
    END IF;
    v_new := replace(v_new, r.anchor, r.replacement);
  END LOOP;
  IF v_new <> v_def THEN EXECUTE v_new; END IF;
END $f$;

SELECT pg_temp.p680_fn('public.get_member_profile(uuid)', ARRAY[
  ($a$  v_region_name text;$a$,
   $i$  v_region_name text;
  v_real_region uuid;$i$, 1),
  ($a$  IF v_loc THEN
    SELECT r.name_en INTO v_region_name
    FROM public.user_region_preferences p
    LEFT JOIN public.regions r ON r.id = p.region_id
    WHERE p.user_id = p_member_id
    ORDER BY p.updated_at DESC
    LIMIT 1;
    v_result := v_result || jsonb_build_object(
      'location', jsonb_build_object('region_id', v_region, 'region_name', v_region_name));
  END IF;$a$,
   $i$  IF v_loc THEN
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
  END IF;$i$, 1)
]::pg_temp.p680_rep[]);

SELECT pg_temp.p680_fn('public.get_member_ops_profile(uuid)', ARRAY[
  ($a$    'region', (
      SELECT jsonb_build_object(
        'region_id', up.region_id,
        'label', public._region_label_path(up.region_id))
        FROM public.user_region_preferences up
       WHERE up.user_id = p_member_id ORDER BY up.updated_at DESC LIMIT 1
    ),$a$,
   $i$    'region', (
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
    ),$i$, 1)
]::pg_temp.p680_rep[]);

DROP FUNCTION pg_temp.p680_fn(text, pg_temp.p680_rep[]);
DROP TYPE pg_temp.p680_rep;

DO $post$
BEGIN
  IF position('v_real_region' in pg_get_functiondef('public.get_member_profile(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '680: get_member_profile lost the real-region display';
  END IF;
  IF position('IS DISTINCT FROM public._ops_scope_region(NULL)' in pg_get_functiondef('public.get_member_ops_profile(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '680: get_member_ops_profile lost the root exclusion';
  END IF;
  IF position('v_region := public._ops_scope_region(public._member_region_id(p_member_id));' in pg_get_functiondef('public.get_member_profile(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '680: get_member_profile lost its scoped permission region';
  END IF;
  IF position('v_member_regid := public._ops_scope_region(v_member_regid);' in pg_get_functiondef('public.get_member_ops_profile(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '680: get_member_ops_profile lost its scoped permission region';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.get_member_profile(uuid)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.get_member_ops_profile(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '680: authenticated lost EXECUTE on a member profile RPC';
  END IF;
END $post$;
