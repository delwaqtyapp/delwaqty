-- 652: thread the row's region into the permission check (review #1458).
--
-- Migration 648 made has_permission honour a grant's region, but only when a
-- region is passed. These 10 RLS policies and 10 functions (from the live
-- prod dump of every single-argument has_permission / admin_has_permission
-- caller, 2026-12-03) paired a region-less permission with a row-scope check,
-- so a grant scoped to region A still passed for rows in another region the
-- admin also covers. Each call now passes the same region its scope check
-- uses: the ops variants (_ops_scope_region) where the scope check already
-- maps an unknown region to the root, the plain merchant/ride region where
-- the scope check does not. A NULL region keeps today's behaviour; the owner
-- always passes; an admin holding the permission unscoped is unaffected.
-- Left alone on purpose: dashboard / command-center RPCs (a pure gate before
-- a query already scoped elsewhere) and global money gates.
-- In-place anchor patches of the live bodies (as 584/649 do): exact anchors
-- checked, drift aborts, re-runnable no-op. Apply after 648.
-- Rollback: supabase/rollback/652_thread_region_into_permission_checks_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

CREATE TYPE pg_temp.p652_rep AS (anchor text, replacement text, expected int);

-- Anchor-patches the LIVE function body. Every anchor must occur exactly
-- the expected number of times (or the patch is already in: the replacement
-- is present and the anchor is not), else abort: reconcile drift first.
CREATE FUNCTION pg_temp.p652_fn(p_sig text, p_reps pg_temp.p652_rep[]) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE
  v_oid regprocedure := to_regprocedure(p_sig);
  v_def text; v_new text; r pg_temp.p652_rep; n int; m int;
BEGIN
  IF v_oid IS NULL THEN RAISE EXCEPTION '652 aborted: % missing', p_sig; END IF;
  v_def := pg_get_functiondef(v_oid);
  v_new := v_def;
  FOREACH r IN ARRAY p_reps LOOP
    n := (length(v_new) - length(replace(v_new, r.anchor, ''))) / length(r.anchor);
    m := (length(v_new) - length(replace(v_new, r.replacement, ''))) / length(r.replacement);
    IF m >= 1 AND (n = 0 OR position(r.anchor in r.replacement) > 0) THEN CONTINUE; END IF; -- already applied
    IF n <> r.expected THEN
      RAISE EXCEPTION '652 aborted: anchor found % times (expected %) in %: %', n, r.expected, p_sig, left(r.anchor, 80);
    END IF;
    v_new := replace(v_new, r.anchor, r.replacement);
  END LOOP;
  IF v_new <> v_def THEN EXECUTE v_new; END IF;
END $f$;

-- Rewrites one policy's USING / WITH CHECK by exact text replacement.
CREATE FUNCTION pg_temp.p652_pol(p_table text, p_policy text, p_old text, p_new text) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE
  v_q text; v_c text; v_cmd text; sql text;
BEGIN
  SELECT qual, with_check INTO v_q, v_c FROM pg_policies
   WHERE schemaname = 'public' AND tablename = p_table AND policyname = p_policy;
  IF NOT FOUND THEN RAISE EXCEPTION '652 aborted: policy %.% missing', p_table, p_policy; END IF;
  IF position(p_old in COALESCE(v_q,'') || COALESCE(v_c,'')) = 0 THEN
    IF position(p_new in COALESCE(v_q,'') || COALESCE(v_c,'')) > 0 THEN RETURN; END IF; -- already applied
    RAISE EXCEPTION '652 aborted: policy %.% has drifted (anchor not found)', p_table, p_policy;
  END IF;
  sql := format('ALTER POLICY %I ON public.%I', p_policy, p_table);
  IF v_q IS NOT NULL THEN sql := sql || ' USING (' || replace(v_q, p_old, p_new) || ')'; END IF;
  IF v_c IS NOT NULL THEN sql := sql || ' WITH CHECK (' || replace(v_c, p_old, p_new) || ')'; END IF;
  EXECUTE sql;
END $f$;

DO $m652$
BEGIN
  IF position('648: a region-scoped grant' in pg_get_functiondef('public.has_permission(text,uuid,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '652 aborted: has_permission is not the 648 body (apply 648 first)';
  END IF;
  PERFORM pg_temp.p652_fn('public.cancel_order(uuid,text)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_CANCEL')$Q$, $Q$public.admin_has_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, 2)
  ]::pg_temp.p652_rep[]);
  PERFORM pg_temp.p652_fn('public.get_order_invoice(uuid)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_VIEW')$Q$, $Q$public.admin_has_permission('ORDER_VIEW', v_region) /* 652 */$Q$, 1),
      ($Q$public.admin_has_permission('FINANCIAL_VIEW')$Q$, $Q$public.admin_has_permission('FINANCIAL_VIEW', v_region)$Q$, 1)
  ]::pg_temp.p652_rep[]);
  PERFORM pg_temp.p652_fn('public.merchant_dispatch_order_driver(uuid)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_DISPATCH')$Q$, $Q$public.admin_has_permission('ORDER_DISPATCH', public._ops_scope_region(public._merchant_region_id(v_m))) /* 652 */$Q$, 1)
  ]::pg_temp.p652_rep[]);
  PERFORM pg_temp.p652_fn('public.merchant_reject_order(uuid,text)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_CANCEL')$Q$, $Q$public.admin_has_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, 1)
  ]::pg_temp.p652_rep[]);
  PERFORM pg_temp.p652_fn('public.merchant_statement(uuid,date,date)', ARRAY[
      ($Q$public.admin_has_permission('FINANCIAL_VIEW')$Q$, $Q$public.admin_has_permission('FINANCIAL_VIEW', public._merchant_region_id(p_merchant_id)) /* 652 */$Q$, 1)
  ]::pg_temp.p652_rep[]);
  PERFORM pg_temp.p652_fn('public.order_chat_join_admin(uuid)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_MANAGE')$Q$, $Q$public.admin_has_permission('ORDER_MANAGE', public._merchant_region_id(o.merchant_id)) /* 652 */$Q$, 1)
  ]::pg_temp.p652_rep[]);
  PERFORM pg_temp.p652_fn('public.order_payment_summary(uuid)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_VIEW')$Q$, $Q$public.admin_has_permission('ORDER_VIEW', public._merchant_region_id(v_order.merchant_id)) /* 652 */$Q$, 1)
  ]::pg_temp.p652_rep[]);
  PERFORM pg_temp.p652_fn('public.update_order_status(uuid,text)', ARRAY[
      ($Q$public.admin_has_permission('ORDER_MANAGE')$Q$, $Q$public.admin_has_permission('ORDER_MANAGE', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */$Q$, 1),
      ($Q$public.admin_has_permission('ORDER_CANCEL')$Q$, $Q$public.admin_has_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))$Q$, 1)
  ]::pg_temp.p652_rep[]);
  PERFORM pg_temp.p652_fn('public.admin_update_merchant_delivery_policy(uuid,numeric,numeric,integer,text)', ARRAY[
      ($Q$IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN$Q$, $Q$IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN /* 652 */$Q$, 1)
  ]::pg_temp.p652_rep[]);
  PERFORM pg_temp.p652_fn('public.admin_update_delivery_status(uuid,text,text)', ARRAY[
      ($Q$  ELSIF NOT public._admin_write_scope(NULL) THEN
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
  ]::pg_temp.p652_rep[]);
  PERFORM pg_temp.p652_pol('delivery_zones', $Q$delivery_zones admin manage$Q$, $Q$admin_has_permission('MERCHANT_EDIT'::text)$Q$, $Q$admin_has_permission('MERCHANT_EDIT'::text, _merchant_region_id(merchant_id))$Q$);
  PERFORM pg_temp.p652_pol('merchant_payment_accounts', $Q$merchant_payment_accounts_select$Q$, $Q$admin_has_permission('ORDER_VIEW'::text)$Q$, $Q$admin_has_permission('ORDER_VIEW'::text, _merchant_region_id(merchant_id))$Q$);
  PERFORM pg_temp.p652_pol('merchants', $Q$merchants admin update$Q$, $Q$admin_has_permission('MERCHANT_EDIT'::text)$Q$, $Q$admin_has_permission('MERCHANT_EDIT'::text, _merchant_region_id(id))$Q$);
  PERFORM pg_temp.p652_pol('offers', $Q$offers admin manage$Q$, $Q$admin_has_permission('OFFER_CREATE'::text)$Q$, $Q$admin_has_permission('OFFER_CREATE'::text, _merchant_region_id(merchant_id))$Q$);
  PERFORM pg_temp.p652_pol('order_deposit_terms', $Q$order_deposit_terms_select$Q$, $Q$admin_has_permission('ORDER_VIEW'::text)$Q$, $Q$admin_has_permission('ORDER_VIEW'::text, _merchant_region_id(o.merchant_id))$Q$);
  PERFORM pg_temp.p652_pol('order_items', $Q$order_items_select_admin$Q$, $Q$admin_has_permission('ORDER_VIEW'::text)$Q$, $Q$admin_has_permission('ORDER_VIEW'::text, _merchant_region_id(o.merchant_id))$Q$);
  PERFORM pg_temp.p652_pol('order_payments', $Q$order_payments_select$Q$, $Q$admin_has_permission('ORDER_VIEW'::text)$Q$, $Q$admin_has_permission('ORDER_VIEW'::text, _merchant_region_id(o.merchant_id))$Q$);
  PERFORM pg_temp.p652_pol('orders', $Q$Admins can update any order$Q$, $Q$admin_has_permission('ORDER_MANAGE'::text)$Q$, $Q$admin_has_permission('ORDER_MANAGE'::text, _merchant_region_id(merchant_id))$Q$);
  PERFORM pg_temp.p652_pol('orders', $Q$Admins can view all orders$Q$, $Q$admin_has_permission('ORDER_VIEW'::text)$Q$, $Q$admin_has_permission('ORDER_VIEW'::text, _merchant_region_id(merchant_id))$Q$);
  PERFORM pg_temp.p652_pol('rides', $Q$rides_select_scoped_admin$Q$, $Q$admin_has_permission('ORDER_VIEW'::text)$Q$, $Q$admin_has_permission('ORDER_VIEW'::text, _ride_region(id))$Q$);
END
$m652$;
