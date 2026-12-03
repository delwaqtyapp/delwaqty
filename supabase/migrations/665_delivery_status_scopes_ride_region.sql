-- 665: admin_update_delivery_status scopes a delivery on the ride's own region.
--
-- The gap (security postcheck of 652). The region-permission check in this RPC
-- is conditional on v_ride.merchant_id IS NOT NULL (652 line 75, 655 line 233),
-- so for a delivery with no merchant the only permission gate left is the
-- coarse one-argument admin_has_permission('ORDER_CANCEL' / 'ORDER_MANAGE') -
-- "holds this code somewhere". The _admin_write_scope(NULL) branch does block
-- regional admins there, but it blocks them by SCOPE, not by PERMISSION: a
-- country admin who holds ORDER_CANCEL only for region A passed both gates on a
-- merchant-less delivery anywhere in the country. That is the class 655 was
-- written for - a row that cannot be placed must demand an unscoped grant -
-- except here the row can be placed; the code simply never asked.
--
-- The fix. Resolve the delivery's region once with _ride_region(id) (374): the
-- merchant's region when there is a merchant, else the pickup point's region.
-- That is the same resolver rides_select_scoped_admin already uses for reads, so
-- write and read agree instead of guessing. Then apply both checks to that one
-- value:
--   * region resolvable   -> _admin_write_scope AND admin_has_row_permission on
--     it. Unchanged for merchant deliveries; now enforced for merchant-less
--     ones as well.
--   * region unresolvable -> 655's rule: owner, or an unscoped grant.
--
-- Named widening (approved in review). A regional admin whose region contains
-- the delivery's pickup point can now manage a merchant-less delivery in their
-- own region. Before, that admin could already SEE the delivery through
-- rides_select_scoped_admin and was then refused, with no way to act on it.
-- Owner and country admins are unaffected: _admin_write_scope short-circuits
-- true for the owner, and a country admin keeps root-level authority, which is
-- what an unresolved row maps to for them in 655.
--
-- The two region-less gates at the top of the function (ORDER_CANCEL /
-- ORDER_MANAGE with no region, lines 32 and 35 of the live body) stay. They run
-- before the ride is loaded and only filter callers who hold neither code
-- anywhere; after 665 the row-level check below is what decides, so their
-- region-less shape is no longer load-bearing. 655's test B pins that the
-- coarse gate itself is deliberately unchanged.
--
-- Pre-image: 655 must be applied, because this body calls
-- admin_has_row_permission. The 652 body it anchors on is prod
-- md5(functiondef) fc513e1ac923811e6fce3ced8deca2b5 /
-- md5(prosrc) 4d2b27aa9771788f6e8f693c64697867. Drift aborts, re-runnable
-- no-op.
-- Rollback: supabase/rollback/665_delivery_status_scopes_ride_region_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $g665$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public.admin_has_row_permission(text,uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '665 aborted: admin_has_row_permission is missing (apply 655 first)';
  END IF;
  IF to_regprocedure('public._ride_region(uuid)') IS NULL THEN
    RAISE EXCEPTION '665 aborted: _ride_region(uuid) is missing';
  END IF;
  v_def := pg_get_functiondef('public.admin_update_delivery_status(uuid,text,text)'::regprocedure);
  IF position('/* 665 */' in v_def) = 0
     AND position('admin_has_row_permission(' in v_def) = 0 THEN
    RAISE EXCEPTION '665 aborted: admin_update_delivery_status is not the 655 body (md5 %) - re-pin from prod',
      md5(pg_get_functiondef('public.admin_update_delivery_status(uuid,text,text)'::regprocedure));
  END IF;
END $g665$;

CREATE TYPE pg_temp.p665_rep AS (anchor text, replacement text, expected int);

CREATE FUNCTION pg_temp.p665_fn(p_sig text, p_reps pg_temp.p665_rep[]) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE
  v_oid regprocedure := to_regprocedure(p_sig);
  v_def text; v_new text; r pg_temp.p665_rep; n int; m int;
BEGIN
  IF v_oid IS NULL THEN RAISE EXCEPTION '665 aborted: % missing', p_sig; END IF;
  v_def := pg_get_functiondef(v_oid);
  v_new := v_def;
  FOREACH r IN ARRAY p_reps LOOP
    n := (length(v_new) - length(replace(v_new, r.anchor, ''))) / length(r.anchor);
    m := (length(v_new) - length(replace(v_new, r.replacement, ''))) / length(r.replacement);
    IF m >= 1 AND (n = 0 OR position(r.anchor in r.replacement) > 0) THEN CONTINUE; END IF; -- already applied
    IF n <> r.expected THEN
      RAISE EXCEPTION '665 aborted: anchor found % times (expected %) in %: %', n, r.expected, p_sig, left(r.anchor, 80);
    END IF;
    v_new := replace(v_new, r.anchor, r.replacement);
  END LOOP;
  IF v_new <> v_def THEN EXECUTE v_new; END IF;
END $f$;

DO $m665$
BEGIN
  PERFORM pg_temp.p665_fn('public.admin_update_delivery_status(uuid,text,text)', ARRAY[
      -- (1) one region for the whole check
      ($Q$  v_legal boolean := false;
$Q$, $Q$  v_legal boolean := false;
  v_region uuid;
$Q$, 1),
      -- (2) write scope: the ride's own region, resolved once
      ($Q$  IF v_ride.merchant_id IS NOT NULL THEN
    IF NOT public._admin_write_scope(public._merchant_region_id(v_ride.merchant_id)) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSIF NOT public._admin_write_scope(NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
$Q$, $Q$  -- 665: the ride's own region - the merchant's region when there is one,
  -- else the pickup point's region, the resolver rides_select_scoped_admin
  -- already uses for reads. /* 665 */
  v_region := public._ride_region(v_ride.id);
  IF NOT public._admin_write_scope(v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
$Q$, 1),
      -- (3) the permission: the grant must cover that same region
      ($Q$  -- 652: the permission must also cover the store's region /* 652 */
  IF v_ride.merchant_id IS NOT NULL
     AND NOT public.admin_has_row_permission(
           CASE WHEN p_status = 'cancelled' THEN 'ORDER_CANCEL' ELSE 'ORDER_MANAGE' END,
           public._merchant_region_id(v_ride.merchant_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
$Q$, $Q$  -- 665: and the grant must cover that same region; a row that cannot be
  -- placed needs an unscoped grant (655's rule), never the region-less gate.
  IF NOT public.admin_has_row_permission(
        CASE WHEN p_status = 'cancelled' THEN 'ORDER_CANCEL' ELSE 'ORDER_MANAGE' END,
        v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF; /* 652 */ /* 665 */
$Q$, 1)
  ]::pg_temp.p665_rep[]);
END $m665$;
