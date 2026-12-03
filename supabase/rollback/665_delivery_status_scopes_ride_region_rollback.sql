-- Rollback for 665: admin_update_delivery_status goes back to the 655 body -
-- write scope and the permission check conditional on the merchant, with the
-- region-less _admin_write_scope(NULL) branch for everything else. The function
-- itself is not dropped: 602 owns it. No top-level BEGIN/COMMIT here (the
-- applier wraps the batch).

DO $rg665$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.admin_update_delivery_status(uuid,text,text)'::regprocedure);
  IF position('/* 665 */' in v_def) = 0 THEN
    RAISE NOTICE '665 rollback: body is not the 665 one, nothing to revert';
  END IF;
END $rg665$;

CREATE TYPE pg_temp.p665_rep AS (anchor text, replacement text, expected int);

CREATE FUNCTION pg_temp.p665_fn(p_sig text, p_reps pg_temp.p665_rep[]) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE
  v_oid regprocedure := to_regprocedure(p_sig);
  v_def text; v_new text; r pg_temp.p665_rep; n int; m int;
BEGIN
  IF v_oid IS NULL THEN RAISE EXCEPTION '665 rollback aborted: % missing', p_sig; END IF;
  v_def := pg_get_functiondef(v_oid);
  v_new := v_def;
  FOREACH r IN ARRAY p_reps LOOP
    n := (length(v_new) - length(replace(v_new, r.anchor, ''))) / length(r.anchor);
    m := (length(v_new) - length(replace(v_new, r.replacement, ''))) / length(r.replacement);
    IF m >= 1 AND (n = 0 OR position(r.anchor in r.replacement) > 0) THEN CONTINUE; END IF; -- already reverted
    IF n <> r.expected THEN
      RAISE EXCEPTION '665 rollback aborted: anchor found % times (expected %) in %: %', n, r.expected, p_sig, left(r.anchor, 80);
    END IF;
    v_new := replace(v_new, r.anchor, r.replacement);
  END LOOP;
  IF v_new <> v_def THEN EXECUTE v_new; END IF;
END $f$;

DO $rm665$
BEGIN
  PERFORM pg_temp.p665_fn('public.admin_update_delivery_status(uuid,text,text)', ARRAY[
      -- (3) the permission check goes back to the merchant-conditional 655 form
      ($Q$  -- 665: and the grant must cover that same region; a row that cannot be
  -- placed needs an unscoped grant (655's rule), never the region-less gate.
  IF NOT public.admin_has_row_permission(
        CASE WHEN p_status = 'cancelled' THEN 'ORDER_CANCEL' ELSE 'ORDER_MANAGE' END,
        v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF; /* 652 */ /* 665 */
$Q$, $Q$  -- 652: the permission must also cover the store's region /* 652 */
  IF v_ride.merchant_id IS NOT NULL
     AND NOT public.admin_has_row_permission(
           CASE WHEN p_status = 'cancelled' THEN 'ORDER_CANCEL' ELSE 'ORDER_MANAGE' END,
           public._merchant_region_id(v_ride.merchant_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
$Q$, 1),
      -- (2) write scope goes back to the merchant-conditional block
      ($Q$  -- 665: the ride's own region - the merchant's region when there is one,
  -- else the pickup point's region, the resolver rides_select_scoped_admin
  -- already uses for reads. /* 665 */
  v_region := public._ride_region(v_ride.id);
  IF NOT public._admin_write_scope(v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
$Q$, $Q$  IF v_ride.merchant_id IS NOT NULL THEN
    IF NOT public._admin_write_scope(public._merchant_region_id(v_ride.merchant_id)) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSIF NOT public._admin_write_scope(NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
$Q$, 1),
      -- (1) the declaration
      ($Q$  v_legal boolean := false;
  v_region uuid;
$Q$, $Q$  v_legal boolean := false;
$Q$, 1)
  ]::pg_temp.p665_rep[]);
END $rm665$;
