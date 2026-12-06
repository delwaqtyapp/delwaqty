-- Rollback for 655: policies and the 10 RPCs go back to has_permission, and the
-- row helper is dropped. No top-level BEGIN/COMMIT here (the applier wraps the batch).

-- Policies: reverse text sweep (idempotent; only policies that still call the
-- row helper are rewritten).
DO $rp655$
DECLARE
  r record; v_q text; v_c text; v_sql text; v_n int := 0;
BEGIN
  FOR r IN
    SELECT tablename, policyname, qual, with_check FROM pg_policies WHERE schemaname = 'public'
  LOOP
    v_q := r.qual; v_c := r.with_check;
    IF v_q IS NOT NULL THEN
      v_q := replace(v_q, 'admin_has_row_permission(', 'admin_has_permission(');
    END IF;
    IF v_c IS NOT NULL THEN
      v_c := replace(v_c, 'admin_has_row_permission(', 'admin_has_permission(');
    END IF;
    CONTINUE WHEN v_q IS NOT DISTINCT FROM r.qual AND v_c IS NOT DISTINCT FROM r.with_check;
    v_sql := format('ALTER POLICY %I ON public.%I', r.policyname, r.tablename);
    IF v_q IS NOT NULL THEN v_sql := v_sql || ' USING (' || v_q || ')'; END IF;
    IF v_c IS NOT NULL THEN v_sql := v_sql || ' WITH CHECK (' || v_c || ')'; END IF;
    EXECUTE v_sql;
    v_n := v_n + 1;
  END LOOP;
  RAISE NOTICE '655 rollback: restored % policies', v_n;
END $rp655$;

CREATE TYPE pg_temp.p655_rep AS (anchor text, replacement text, expected int);

CREATE FUNCTION pg_temp.p655_fn(p_sig text, p_reps pg_temp.p655_rep[]) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE
  v_oid regprocedure := to_regprocedure(p_sig);
  v_def text; v_new text; r pg_temp.p655_rep; n int; m int;
BEGIN
  IF v_oid IS NULL THEN RAISE EXCEPTION '655 rollback aborted: % missing', p_sig; END IF;
  v_def := pg_get_functiondef(v_oid);
  v_new := v_def;
  FOREACH r IN ARRAY p_reps LOOP
    n := (length(v_new) - length(replace(v_new, r.anchor, ''))) / length(r.anchor);
    m := (length(v_new) - length(replace(v_new, r.replacement, ''))) / length(r.replacement);
    IF m >= 1 AND (n = 0 OR position(r.anchor in r.replacement) > 0) THEN CONTINUE; END IF; -- already reverted
    IF n <> r.expected THEN
      RAISE EXCEPTION '655 rollback aborted: anchor found % times (expected %) in %: %', n, r.expected, p_sig, left(r.anchor, 80);
    END IF;
    v_new := replace(v_new, r.anchor, r.replacement);
  END LOOP;
  IF v_new <> v_def THEN EXECUTE v_new; END IF;
END $f$;

DO $rm655$
BEGIN
  PERFORM pg_temp.p655_fn('public.cancel_order(uuid,text)', ARRAY[
      ($Q$public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, $Q$public.admin_has_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, 2)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.get_order_invoice(uuid)', ARRAY[
      ($Q$public.admin_has_row_permission('ORDER_VIEW', v_region) /* 652 */$Q$, $Q$public.admin_has_permission('ORDER_VIEW', v_region) /* 652 */$Q$, 1),
      ($Q$public.admin_has_row_permission('FINANCIAL_VIEW', v_region)$Q$, $Q$public.admin_has_permission('FINANCIAL_VIEW', v_region)$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.merchant_dispatch_order_driver(uuid)', ARRAY[
      ($Q$public.admin_has_row_permission('ORDER_DISPATCH', public._ops_scope_region(public._merchant_region_id(v_m))) /* 652 */$Q$, $Q$public.admin_has_permission('ORDER_DISPATCH', public._ops_scope_region(public._merchant_region_id(v_m))) /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.merchant_reject_order(uuid,text)', ARRAY[
      ($Q$public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, $Q$public.admin_has_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.merchant_statement(uuid,date,date)', ARRAY[
      ($Q$public.admin_has_row_permission('FINANCIAL_VIEW', public._merchant_region_id(p_merchant_id)) /* 652 */$Q$, $Q$public.admin_has_permission('FINANCIAL_VIEW', public._merchant_region_id(p_merchant_id)) /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.order_chat_join_admin(uuid)', ARRAY[
      ($Q$public.admin_has_row_permission('ORDER_MANAGE', public._merchant_region_id(o.merchant_id)) /* 652 */$Q$, $Q$public.admin_has_permission('ORDER_MANAGE', public._merchant_region_id(o.merchant_id)) /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.order_payment_summary(uuid)', ARRAY[
      ($Q$public.admin_has_row_permission('ORDER_VIEW', public._merchant_region_id(v_order.merchant_id)) /* 652 */$Q$, $Q$public.admin_has_permission('ORDER_VIEW', public._merchant_region_id(v_order.merchant_id)) /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.update_order_status(uuid,text)', ARRAY[
      ($Q$public.admin_has_row_permission('ORDER_MANAGE', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, $Q$public.admin_has_permission('ORDER_MANAGE', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, 1),
      ($Q$public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))$Q$, $Q$public.admin_has_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.admin_update_merchant_delivery_policy(uuid,numeric,numeric,integer,text)', ARRAY[
      ($Q$IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN /* 652 */$Q$, $Q$IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN /* 652 */$Q$, 1)
  ]::pg_temp.p655_rep[]);
  PERFORM pg_temp.p655_fn('public.admin_update_delivery_status(uuid,text,text)', ARRAY[
      ($Q$  ELSIF NOT public._admin_write_scope(NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 652: the permission must also cover the store's region /* 652 */
  IF v_ride.merchant_id IS NOT NULL
     AND NOT public.admin_has_row_permission(
           CASE WHEN p_status = 'cancelled' THEN 'ORDER_CANCEL' ELSE 'ORDER_MANAGE' END,
           public._merchant_region_id(v_ride.merchant_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
$Q$, $Q$  ELSIF NOT public._admin_write_scope(NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 652: the permission must also cover the store's region /* 652 */
  IF v_ride.merchant_id IS NOT NULL
     AND NOT public.admin_has_permission(
           CASE WHEN p_status = 'cancelled' THEN 'ORDER_CANCEL' ELSE 'ORDER_MANAGE' END,
           public._merchant_region_id(v_ride.merchant_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
$Q$, 1)
  ]::pg_temp.p655_rep[]);
END $rm655$;

-- The helper is dropped last, and only if nothing still calls it. PostgreSQL does
-- not track a function body's dependency on another function, so the DROP would
-- succeed and leave the caller failing at runtime on every call. 965 adds a caller
-- this file does not un-patch; its rollback has to run first.
DO $rg655$
DECLARE
  v_left text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text)
    INTO v_left
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     -- excluded by OID, not by name: proname is shared by every overload, so a
     -- name filter would also excuse a surviving overload that calls the dropped
     -- signature, and the guard would pass while that caller breaks.
     AND p.oid IS DISTINCT FROM to_regprocedure('public.admin_has_row_permission(text,uuid,uuid)')
     AND p.prosrc LIKE '%admin_has_row_permission%';
  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION '655 rollback refused: % still call admin_has_row_permission. Run supabase/rollback/965_admin_fulfillment_type_grant_region_rollback.sql first, then this file.', v_left;
  END IF;
END
$rg655$;

DROP FUNCTION IF EXISTS public.admin_has_row_permission(text, uuid, uuid);
