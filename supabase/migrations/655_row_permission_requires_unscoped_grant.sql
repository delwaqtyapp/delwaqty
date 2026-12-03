-- 655: a row whose region cannot be resolved must not widen a region-scoped grant.
--
-- 648 made has_permission honour a grant's region, but only when a region is
-- passed. A row-level check passes the row's region, and that region is NULL
-- whenever it cannot be resolved: a merchant with no coordinates or outside
-- every boundary (1 of 6 in prod), a member with no region preference, a ride
-- with no merchant and no pickup point. With NULL, has_permission's grant
-- clause short-circuits (any grant row counts) and the default matrix applies,
-- so a grant scoped to region A still satisfied the check for a row that
-- belongs to no known region - and a read whose policy carries no write-scope
-- conjunct would be opened by it.
--
-- Ruling (review #1475): a NULL row region requires an UNSCOPED grant.
--   * region resolvable -> unchanged (has_permission).
--   * region NULL -> owner passes; a country-level admin is checked against the
--     ROOT region (which is what an unresolved row is, and what
--     _admin_write_scope already does for them); anyone else needs a grant that
--     is unscoped or scoped at/above the root. The default matrix and a
--     sub-region grant never count.
--
-- Applied at every policy in public that passes a region to the permission
-- check (a text sweep over pg_policies, no per-policy anchors, so it cannot
-- drift) and at the 10 RPCs 652 converted. Today every policy that passes a
-- row region also pairs it with _admin_write_scope, so the practical change on
-- policies is nil; the helper is what makes the rule explicit and stops a new
-- policy or RPC from inheriting the region-less fallback. Member-side RPCs
-- (get_member_profile, get_member_ops_profile, list_members, ...) already wrap
-- their region in _ops_scope_region, which maps NULL to the root.
--
-- Pre-image: has_permission must be the 648 body; 652 must be applied.
-- Rollback: supabase/rollback/655_row_permission_requires_unscoped_grant_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $g655$
BEGIN
  IF position('648: a region-scoped grant' in pg_get_functiondef('public.has_permission(text,uuid,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '655 aborted: has_permission is not the 648 body (apply 648 first)';
  END IF;
  IF to_regprocedure('public._ops_scope_region(uuid)') IS NULL
     OR to_regprocedure('public._region_in_scope(uuid,uuid)') IS NULL
     OR to_regprocedure('public._is_country_admin_uid(uuid)') IS NULL
     OR to_regprocedure('public._valid_permission(text)') IS NULL
     OR to_regprocedure('public.is_supervisor_of(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '655 aborted: a permission helper is missing';
  END IF;
  IF position('/* 652 */' in pg_get_functiondef('public.cancel_order(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '655 aborted: 652 is not applied';
  END IF;
  -- 652 postcheck pin: security's 652 pin list covered 9 of the 10 bodies, so
  -- 655 pins the tenth it anchors on. A body 655 already patched passes too.
  IF md5(pg_get_functiondef('public.admin_update_delivery_status(uuid,text,text)'::regprocedure))
       <> 'fc513e1ac923811e6fce3ced8deca2b5'
     AND position('admin_has_row_permission(' in
                 pg_get_functiondef('public.admin_update_delivery_status(uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '655 aborted: admin_update_delivery_status is not the 652 body (md5 %) - re-pin from prod',
      md5(pg_get_functiondef('public.admin_update_delivery_status(uuid,text,text)'::regprocedure));
  END IF;
END $g655$;

-- The row-level permission check: a resolvable region behaves exactly like
-- has_permission; an unresolved one demands platform-wide authority.
CREATE OR REPLACE FUNCTION public.admin_has_row_permission(
  p_permission text,
  p_region_id uuid DEFAULT NULL::uuid,
  p_target_admin_id uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_root uuid;
BEGIN
  IF p_region_id IS NOT NULL THEN
    RETURN public.has_permission(p_permission, p_region_id, p_target_admin_id);
  END IF;

  IF v_actor IS NULL OR p_permission IS NULL OR btrim(p_permission) = '' THEN
    RETURN false;
  END IF;
  IF public._is_owner_uid(v_actor) THEN
    RETURN true;
  END IF;
  IF NOT public._valid_permission(p_permission) OR NOT public._is_active_admin_uid(v_actor) THEN
    RETURN false;
  END IF;
  IF p_target_admin_id IS NOT NULL AND NOT public.is_supervisor_of(v_actor, p_target_admin_id) THEN
    RETURN false;
  END IF;
  -- Same rule as has_permission: an admin with no region assignment has no
  -- footprint at all, whatever grants they hold.
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_region_assignments a WHERE a.admin_id = v_actor
  ) THEN
    RETURN false;
  END IF;

  -- An unresolved row sits at the root region. A country-level admin covers it,
  -- so their normal check (unscoped or root-scoped grant, plus the defaults) is
  -- exactly right.
  v_root := public._ops_scope_region(NULL);
  IF public._region_in_scope(v_actor, v_root) THEN
    RETURN public.has_permission(p_permission, v_root, p_target_admin_id);
  END IF;

  -- A regional admin has no claim on an unresolved row beyond an explicit
  -- platform-wide grant: a grant scoped to their region does not count, and
  -- neither does the default matrix.
  RETURN EXISTS (
    SELECT 1 FROM public.admin_permission_grants g
     WHERE g.admin_id = v_actor
       AND g.permission = p_permission
       AND g.region_id IS NULL
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_has_row_permission(text, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_has_row_permission(text, uuid, uuid) TO authenticated, service_role;

-- Every policy that passes a region to the permission check moves to the row
-- helper. Text sweep, idempotent: the 2-argument (and 3-argument) calls are
-- renamed, the single-argument coarse checks are left alone.
DO $p655$
DECLARE
  r record;
  v_q text; v_c text; v_sql text; v_n int := 0; v_total int := 0;
BEGIN
  FOR r IN
    SELECT tablename, policyname, qual, with_check
      FROM pg_policies WHERE schemaname = 'public'
  LOOP
    v_total := v_total + 1;
    v_q := r.qual; v_c := r.with_check;
    -- A literal NULL second argument is a deliberate coarse check, not a row
    -- region: protect it from the rename, then put it back verbatim.
    IF v_q IS NOT NULL THEN
      v_q := replace(v_q, ', NULL', ',__655NULL');
      v_q := regexp_replace(v_q, 'admin_has_permission\((''[A-Za-z_]+''(?:::text)?), ', 'admin_has_row_permission(\1, ', 'g');
      v_q := regexp_replace(v_q, 'has_permission\((''[A-Za-z_]+''(?:::text)?), ', 'admin_has_row_permission(\1, ', 'g');
      v_q := replace(v_q, ',__655NULL', ', NULL');
    END IF;
    IF v_c IS NOT NULL THEN
      v_c := replace(v_c, ', NULL', ',__655NULL');
      v_c := regexp_replace(v_c, 'admin_has_permission\((''[A-Za-z_]+''(?:::text)?), ', 'admin_has_row_permission(\1, ', 'g');
      v_c := regexp_replace(v_c, 'has_permission\((''[A-Za-z_]+''(?:::text)?), ', 'admin_has_row_permission(\1, ', 'g');
      v_c := replace(v_c, ',__655NULL', ', NULL');
    END IF;
    CONTINUE WHEN v_q IS NOT DISTINCT FROM r.qual AND v_c IS NOT DISTINCT FROM r.with_check;
    v_sql := format('ALTER POLICY %I ON public.%I', r.policyname, r.tablename);
    IF v_q IS NOT NULL THEN v_sql := v_sql || ' USING (' || v_q || ')'; END IF;
    IF v_c IS NOT NULL THEN v_sql := v_sql || ' WITH CHECK (' || v_c || ')'; END IF;
    EXECUTE v_sql;
    v_n := v_n + 1;
  END LOOP;
  RAISE NOTICE '655: moved % of % policies to admin_has_row_permission', v_n, v_total;
END $p655$;

-- The 10 RPCs 652 converted to pass the row's region (live bodies, exact
-- anchors; drift aborts, re-runnable no-op).
CREATE TYPE pg_temp.p655_rep AS (anchor text, replacement text, expected int);

CREATE FUNCTION pg_temp.p655_fn(p_sig text, p_reps pg_temp.p655_rep[]) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE
  v_oid regprocedure := to_regprocedure(p_sig);
  v_def text; v_new text; r pg_temp.p655_rep; n int; m int;
BEGIN
  IF v_oid IS NULL THEN RAISE EXCEPTION '655 aborted: % missing', p_sig; END IF;
  v_def := pg_get_functiondef(v_oid);
  v_new := v_def;
  FOREACH r IN ARRAY p_reps LOOP
    n := (length(v_new) - length(replace(v_new, r.anchor, ''))) / length(r.anchor);
    m := (length(v_new) - length(replace(v_new, r.replacement, ''))) / length(r.replacement);
    IF m >= 1 AND (n = 0 OR position(r.anchor in r.replacement) > 0) THEN CONTINUE; END IF; -- already applied
    IF n <> r.expected THEN
      RAISE EXCEPTION '655 aborted: anchor found % times (expected %) in %: %', n, r.expected, p_sig, left(r.anchor, 80);
    END IF;
    v_new := replace(v_new, r.anchor, r.replacement);
  END LOOP;
  IF v_new <> v_def THEN EXECUTE v_new; END IF;
END $f$;

DO $m655$
BEGIN
  PERFORM pg_temp.p655_fn('public.cancel_order(uuid,text)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, $Q$public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, 2)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.get_order_invoice(uuid)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_VIEW', v_region) /* 652 */$Q$, $Q$public.admin_has_row_permission('ORDER_VIEW', v_region) /* 652 */$Q$, 1),
      ($Q$public.admin_has_permission('FINANCIAL_VIEW', v_region)$Q$, $Q$public.admin_has_row_permission('FINANCIAL_VIEW', v_region)$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.merchant_dispatch_order_driver(uuid)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_DISPATCH', public._ops_scope_region(public._merchant_region_id(v_m))) /* 652 */$Q$, $Q$public.admin_has_row_permission('ORDER_DISPATCH', public._ops_scope_region(public._merchant_region_id(v_m))) /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.merchant_reject_order(uuid,text)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, $Q$public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.merchant_statement(uuid,date,date)', ARRAY[
      ($Q$public.admin_has_permission('FINANCIAL_VIEW', public._merchant_region_id(p_merchant_id)) /* 652 */$Q$, $Q$public.admin_has_row_permission('FINANCIAL_VIEW', public._merchant_region_id(p_merchant_id)) /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.order_chat_join_admin(uuid)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_MANAGE', public._merchant_region_id(o.merchant_id)) /* 652 */$Q$, $Q$public.admin_has_row_permission('ORDER_MANAGE', public._merchant_region_id(o.merchant_id)) /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.order_payment_summary(uuid)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_VIEW', public._merchant_region_id(v_order.merchant_id)) /* 652 */$Q$, $Q$public.admin_has_row_permission('ORDER_VIEW', public._merchant_region_id(v_order.merchant_id)) /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.update_order_status(uuid,text)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_MANAGE', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, $Q$public.admin_has_row_permission('ORDER_MANAGE', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, 1),
      ($Q$public.admin_has_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))$Q$, $Q$public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.admin_update_merchant_delivery_policy(uuid,numeric,numeric,integer,text)', ARRAY[
      ($Q$IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN /* 652 */$Q$, $Q$IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.admin_update_delivery_status(uuid,text,text)', ARRAY[
      ($Q$  ELSIF NOT public._admin_write_scope(NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 652: the permission must also cover the store's region /* 652 */
  IF v_ride.merchant_id IS NOT NULL
     AND NOT public.admin_has_permission(
           CASE WHEN p_status = 'cancelled' THEN 'ORDER_CANCEL' ELSE 'ORDER_MANAGE' END,
           public._merchant_region_id(v_ride.merchant_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
$Q$, $Q$  ELSIF NOT public._admin_write_scope(NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 652: the permission must also cover the store's region /* 652 */
  IF v_ride.merchant_id IS NOT NULL
     AND NOT public.admin_has_row_permission(
           CASE WHEN p_status = 'cancelled' THEN 'ORDER_CANCEL' ELSE 'ORDER_MANAGE' END,
           public._merchant_region_id(v_ride.merchant_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
$Q$, 1)
  ]::pg_temp.p655_rep[]);
END $m655$;
