-- 608: Area A discovery findings 8-25 (platform) — SQL half.
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Base: master 1da91534. Migration number 608: 605 is taken (admin money
-- review UI, PR #389), 606 is taken (Area E EGP sweep), 607 is taken
-- (Area D commissions residuals, branch fix/commissions-residuals, commit
-- ed8ad514 — this file was first drafted as 607 and renumbered 2026-12-02).
-- 608 verified free at master HEAD and in all sibling night workspaces
-- (delwaqty-night-admin/commissions/discovery/egp/review: no 608_* file,
-- no 608 migration reference; remaining "608" hits are geo-seed/UUID data).
-- MERGE ORDER (binding; recorded here because it affects this branch):
--   604 -> 600 -> 607 -> 608.
-- 604 must land before 600 (604's A0 md5-pins the 533
-- _direct_commission_post body, so 604 aborts if 600 landed first), 600
-- must land before 607 (600 redefines merchant_complete_order wholesale),
-- and 608 must land last of the four: its DO $do12$ loop rewrites every
-- live function body that still calls is_merchant_owner(, and its expected
-- rewritten set (25 functions, listed at DO $do12$) was derived for
-- master + 604 + 600 + 607.
--   Verified against the live sibling files (2026-12-02): 600's N1 body
-- uses _is_merchant_owner_only (commit cdd478c1 on fix/commissions-n1-n4;
-- zero is_merchant_owner( calls in 600_commission_silent_rates.sql), so
-- with 600 landed first the loop naturally skips merchant_complete_order;
-- 607's swap (607_commission_residuals.sql) counts public.is_merchant_owner(
-- in merchant_complete_order and skips when the count is 0 AND
-- _is_merchant_owner_only( is present, so it also passes cleanly after 600.
-- If 608 landed before 607 without 600, 607's swap would abort (0 calls,
-- not owner-only): 608's loop would have rewritten the call to
-- _merchant_owner_or_scoped_admin( instead. 604 contains no
-- is_merchant_owner( call and redefines none of the 25. If any other
-- branch lands first and adds or removes an is_merchant_owner( caller,
-- DO $do12$ fails loudly naming the unexpected function; re-derive the
-- expected list from the repo (method in ADR-143) instead of weakening it.
--
-- Item 10 is covered by item 8 (same root cause); no separate code.
-- Item 12 overlaps Area D (commissions residuals): 607's one-call swap of
-- merchant_complete_order composes with this migration in the merge order
-- above (600 first makes 607's swap a clean skip, and 608's loop then
-- skips the function too). No rebase/drop of either branch is needed as
-- long as the order 604 -> 600 -> 607 -> 608 is kept.
-- Item 15 needs no migration (server already enforces merchant scope).
-- Item 17: zero policies already deny anon/authenticated, so revoking
-- grants changes no working behaviour; it removes the live-grant hazard.
-- The 11 tables with zero policies AND no RLS enabled are deliberately
-- NOT revoked here: with RLS off, grants are their only control and
-- revoking could break service paths (_cashier_keys, direct_handoffs,
-- merchant_commission_*, merchant_wallet_*, staff_admin_refusals,
-- staff_provisioning). They need a per-table access audit first.
-- Item 18: 206/213 already closed the RLS bypass; only the residual
-- vehicle_plate column is removed from the view. Ride-party plate display
-- comes from the rides row, which the tracking page already renders.
-- Item 16: offers RLS already relies on _is_merchant_owner_only (359),
-- so no policy change is needed here; the merchant app is routed through
-- the manage_offer RPC (Dart half) and direct-write grants are NOT
-- revoked because the admin "offers admin manage" policy still serves
-- direct admin writes.
-- Item 9 total comparison — RESIDUAL (explicit, not implied): the priced
-- total is not compared on replay. The existing order's stored total_amount
-- IS readable at the replay point, but the new request's priced total is
-- not computable there without repricing, and repricing would re-run
-- stock/coupon side effects. Merchant + item-set comparison is the
-- fail-loud guard; identical items are server-priced identically, so a
-- total drift with identical items cannot silently slip through pricing.
-- The client key now also hashes delivery address, payment method and
-- special instructions (Dart half), so those edits get a fresh key.
-- Item 8 runbook: when an alert fires, set an active commission rule,
-- then retry the stuck completion. The raise still rolls the completion
-- back (fail-loud stays); the alert is recorded out-of-band by the client
-- calling report_commission_rate_missing when it sees the
-- COMMISSION_RATE_MISSING error. The admin watch page that would surface
-- commission_rate_watch is DESCOPEd to a tracked follow-up (ADR-143);
-- until it exists, a country admin reads the view / events table directly.

-- ============================ 8: alerting ============================
CREATE TABLE IF NOT EXISTS public.commission_rate_missing_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind text NOT NULL CHECK (kind IN ('driver', 'merchant', 'provider')),
  reference_type text NOT NULL,
  reference_id uuid NOT NULL,
  entity_key text,
  reported_at timestamptz NOT NULL DEFAULT now(),
  reported_by uuid,
  resolved_at timestamptz,
  resolved_by uuid
);
ALTER TABLE public.commission_rate_missing_events ENABLE ROW LEVEL SECURITY;
-- Idempotent per kind + reference + day: repeat reports collapse to one row.
CREATE UNIQUE INDEX IF NOT EXISTS commission_rate_missing_events_day_uidx
  ON public.commission_rate_missing_events
  (kind, reference_type, reference_id, ((reported_at AT TIME ZONE 'UTC')::date));

CREATE OR REPLACE FUNCTION public.report_commission_rate_missing(
  p_kind text, p_reference_type text, p_reference_id uuid,
  p_entity_key text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_kind NOT IN ('driver', 'merchant', 'provider') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_KIND');
  END IF;
  INSERT INTO public.commission_rate_missing_events
    (kind, reference_type, reference_id, entity_key, reported_by)
  VALUES (p_kind, p_reference_type, p_reference_id, p_entity_key, auth.uid())
  ON CONFLICT (kind, reference_type, reference_id, ((reported_at AT TIME ZONE 'UTC')::date))
  DO NOTHING;
  RETURN jsonb_build_object('ok', true);
END;
$function$;
REVOKE ALL ON FUNCTION public.report_commission_rate_missing(text, text, uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.report_commission_rate_missing(text, text, uuid, text) TO authenticated;

DROP POLICY IF EXISTS commission_rate_missing_events_admin_select
  ON public.commission_rate_missing_events;
CREATE POLICY commission_rate_missing_events_admin_select
  ON public.commission_rate_missing_events FOR SELECT TO authenticated
  USING (public._is_country_admin_uid(auth.uid()));
-- The policy alone is not enough: without a grant, even a country admin
-- gets "permission denied for table". RLS still restricts rows to admins.
REVOKE ALL ON public.commission_rate_missing_events FROM PUBLIC, anon;
GRANT SELECT ON public.commission_rate_missing_events TO authenticated;

-- Admin watch view: (a) account types with no active rule, (b) delivered
-- orders / completed rides with no commission row (stuck by the raise).
-- Country-admin only: each branch requires _is_country_admin_uid, so a
-- non-admin SELECT returns no rows.
-- Runs as the view owner (security_invoker = false, PG 15+): as a
-- security-invoker view granted to authenticated it was dead on arrival —
-- authenticated has no SELECT on the underlying commission_rules /
-- platform_commissions, so every query failed with permission denied.
-- The per-branch _is_country_admin_uid(auth.uid()) check still runs as
-- the CALLER (auth.uid() is caller-scoped), so the owner execution only
-- opens the underlying tables, never the rows: non-admins still see
-- nothing.
CREATE OR REPLACE VIEW public.commission_rate_watch AS
SELECT 'missing_rule'::text AS kind,
       'commission_rule'::text AS reference_type,
       NULL::uuid AS reference_id,
       a.account_type AS entity_key,
       'No active commission rule for ' || a.account_type AS detail,
       now() AS detected_at
  FROM (VALUES ('merchant'), ('driver'), ('provider')) a(account_type)
 WHERE public._is_country_admin_uid(auth.uid())
   AND NOT EXISTS (
   SELECT 1 FROM public.commission_rules c
    WHERE c.entity_type = 'account_type' AND c.entity_key = a.account_type
      AND c.is_active AND c.effective_from <= CURRENT_DATE
      AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE))
UNION ALL
SELECT 'stuck_order'::text, 'order'::text, o.id, o.merchant_id::text,
       'Delivered order with no commission row'::text, o.updated_at
  FROM public.orders o
 WHERE o.status = 'delivered'
   AND public._is_country_admin_uid(auth.uid())
   AND NOT EXISTS (SELECT 1 FROM public.platform_commissions pc
                    WHERE pc.reference_type = 'order' AND pc.reference_id = o.id)
UNION ALL
SELECT 'stuck_ride'::text, 'ride'::text, r.id, r.driver_id::text,
       'Completed ride with no commission row'::text, r.created_at
  FROM public.rides r
 WHERE r.status = 'completed'
   AND public._is_country_admin_uid(auth.uid())
   AND NOT EXISTS (SELECT 1 FROM public.platform_commissions pc
                    WHERE pc.reference_type = 'ride' AND pc.reference_id = r.id);
REVOKE ALL ON public.commission_rate_watch FROM PUBLIC, anon;
GRANT SELECT ON public.commission_rate_watch TO authenticated;
ALTER VIEW public.commission_rate_watch SET (security_invoker = false);

-- ==================== 9: replay comparison helper ====================
CREATE OR REPLACE FUNCTION public._assert_idempotency_match(
  p_order_id uuid, p_merchant_id uuid, p_items jsonb
) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_new text[];
  v_old text[];
BEGIN
  SELECT merchant_id INTO v_merchant FROM public.orders WHERE id = p_order_id;
  IF v_merchant IS NULL THEN RETURN; END IF;
  IF v_merchant IS DISTINCT FROM p_merchant_id THEN
    RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH merchant' USING ERRCODE = 'P0001';
  END IF;
  -- No GROUP BY: the request lines are a multiset, and order_items holds
  -- one row per line. GROUP BY pid, qty collapsed duplicate identical
  -- lines into one, so a cart with two identical lines falsely mismatched
  -- its own order. array_agg over the raw rows keeps duplicates; ORDER BY
  -- pid, qty makes the comparison order-deterministic on both sides.
  SELECT array_agg(pid || ':' || qty ORDER BY pid, qty) INTO v_new
    FROM (SELECT (x->>'product_id') AS pid,
                 COALESCE((x->>'quantity')::int, 1) AS qty
            FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) x) s;
  SELECT array_agg(pid || ':' || qty ORDER BY pid, qty) INTO v_old
    FROM (SELECT product_id::text AS pid, quantity AS qty
            FROM public.order_items WHERE order_id = p_order_id) s;
  IF COALESCE(v_new, ARRAY[]::text[]) IS DISTINCT FROM COALESCE(v_old, ARRAY[]::text[]) THEN
    RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH items' USING ERRCODE = 'P0001';
  END IF;
END;
$function$;
-- Helper only: called from create_order. No grant — PUBLIC EXECUTE on a
-- SECURITY DEFINER helper would let any caller probe an order's
-- merchant/item set through its three outcomes (match / merchant /
-- items mismatch).
REVOKE ALL ON FUNCTION public._assert_idempotency_match(uuid, uuid, jsonb) FROM PUBLIC;

-- Patch both replay sites in create_order (526 body) to compare before
-- returning the existing order. 589-style live-def rewrite; aborts if the
-- body no longer has exactly the two identical replay returns.
DO $do9$
DECLARE
  v_def text; v_new text; v_cnt int;
  v_pat text := $$      return jsonb_build_object(
        'ok', true, 'order_id', v_existing, 'idempotent_replay', true
      );$$;
  v_rep text := $$      PERFORM public._assert_idempotency_match(v_existing, p_merchant_id, p_items);
      return jsonb_build_object(
        'ok', true, 'order_id', v_existing, 'idempotent_replay', true
      );$$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'create_order';
  IF v_def IS NULL THEN RAISE EXCEPTION '608/9: create_order not found'; END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_pat, ''))) / length(v_pat);
  IF v_cnt <> 2 THEN
    RAISE EXCEPTION '608/9: create_order has % replay returns, expected 2', v_cnt;
  END IF;
  v_new := replace(v_def, v_pat, v_rep);
  EXECUTE v_new;
END $do9$;

-- ==================== 11: stop staff auto-create ====================
-- resolve_my_merchant (406): staff (owner/admin role) must no longer get
-- an active + open store auto-created. Merchants/providers keep the
-- existing behaviour (pending unless approved). Callers are null-safe:
-- set_my_busy (526) returns NO_MERCHANT on NULL; update_my_storefront
-- (479) raises on NULL (verified at apply time).
DO $do11$
DECLARE
  v_def text; v_new text; v_cnt int;
  v_pat text := $$  if v_user.id is not null and (
    v_is_staff
    or v_user.role in ('merchant', 'provider')
    or v_user.user_type in ('merchant', 'provider')
  ) then$$;
  v_rep text := $$  -- 608: staff never auto-create a store (was: active + open).
  if v_user.id is not null and (
    v_user.role in ('merchant', 'provider')
    or v_user.user_type in ('merchant', 'provider')
  ) then$$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'resolve_my_merchant';
  IF v_def IS NULL THEN RAISE EXCEPTION '608/11: resolve_my_merchant not found'; END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_pat, ''))) / length(v_pat);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '608/11: resolve_my_merchant insert guard changed, expected 1 got %', v_cnt;
  END IF;
  v_new := replace(v_def, v_pat, v_rep);
  EXECUTE v_new;
END $do11$;

-- ==================== 12: is_merchant_owner owner-only ====================
-- New explicit helper preserving the old semantics for live RPC callers:
-- owner OR region-scoped admin write scope over the merchant's region.
CREATE OR REPLACE FUNCTION public._merchant_owner_or_scoped_admin(p_merchant_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public._is_merchant_owner_only(p_merchant_id)
      OR public._admin_write_scope(
           public._ops_scope_region(public._merchant_region_id(p_merchant_id)));
$function$;
GRANT EXECUTE ON FUNCTION public._merchant_owner_or_scoped_admin(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public._merchant_owner_or_scoped_admin(uuid) FROM PUBLIC;
-- (REVOKE after GRANT: the helper is SECURITY DEFINER; only authenticated
-- callers may use it, and only through the RPCs/policies that call it.)

-- Rewrite every live function body that relied on the pass-through to the
-- explicit helper (589 pattern, repo-wide). RLS policies keep calling
-- is_merchant_owner, which becomes owner-only below; admin access to those
-- tables flows through the existing scoped admin policies (e.g. orders
-- admin policy, "offers admin manage", admin RPCs) plus the new scoped
-- admin policies at the end of this section.
--
-- GUARD: the loop asserts the exact rewritten set. Expected = 25 functions
-- (re-derived 2026-12-02 by scripts/derive_item12_expected.py for
-- master + 604 + 600 + 607; method in ADR-143): the 34 functions in the
-- last-CREATE-per-function text scan whose stored body contains
-- is_merchant_owner(, minus the 8 that 589 already rewrote to
-- _is_merchant_owner_only (cashier_apply_moh_prices, cashier_daily_close,
-- cashier_set_reorder_level, cashier_shortage_list, cashier_sync_pull,
-- cashier_sync_push, pos_create_sale, pos_insurance_statement — their
-- last CREATE predates 589, so a text scan still shows the call, but the
-- live body no longer has it), minus merchant_complete_order (600's N1
-- body uses _is_merchant_owner_only). CORRECTION 2026-12-02: the first
-- version of this comment said "32 minus 6" — both numbers were wrong by
-- 2 (the earlier derivation missed pos_create_sale and cashier_sync_push);
-- the re-derivation proves 34 - 8 - 1 = 25, and that the only wrong entry
-- was merchant_order_contacts, whose live signature is one-arg
-- (361:3024), not (uuid, uuid, text, text).
-- The 9 pharmacy functions (435 dropped them) and the 3-arg
-- cashier_license_issue overload (378 dropped it) are already gone, so
-- they are not in the 34. Anything else the loop touches aborts the
-- migration naming the function; a missing expected function aborts too.
-- A post-check then asserts no live body still contains the call.
-- CORRECTION 2026-12-02 (guard signature bug): the first version of this
-- loop built v_sig with pg_get_function_identity_arguments, which keeps
-- declared parameter names ('dispatch_delivery(p_ride_id uuid, ...)'),
-- so v_sig could never equal a bare-type v_expected entry and the loop
-- aborted on the first caller it met. Signatures are now built from
-- proargtypes via format_type: IN/INOUT arg types only (no names, no
-- defaults, no OUT/TABLE columns), canonical type names ('timestamp with
-- time zone', not 'timestamptz') — exactly the form
-- scripts/derive_item12_expected.py produces.
-- LAND-ORDER ALLOWANCE: standalone (master + 608 only, i.e. CI) one extra
-- live caller exists — merchant_complete_order(uuid). It is gone in the
-- binding merge order: 600's N1 body uses _is_merchant_owner_only and
-- 607's swap removes the call, so the loop never meets it there. The
-- guard therefore rewrites it when present (the post-check below requires
-- no live body to still contain the call) but counts it separately in
-- v_extra_rewritten — at most this one named function — and still
-- requires exactly the 25 expected rewrites and aborts on any other
-- unexpected caller. This is not a weakening of the guard: the allowed
-- extra is a single named function, and the allowance is temporary — it
-- disappears from the live set the moment 600/607 land.
DO $do12$
DECLARE
  r record; v_def text; v_new text;
  v_expected text[] := ARRAY[
    '_cashier_has_pro(uuid)',
    '_resolve_owned_merchant(uuid)',
    'cashier_license_check(uuid)',
    'cashier_license_issue(uuid, text, integer, boolean)',
    'cashier_license_validate(text, text)',
    'delivery_handoff_code(text, uuid, uuid)',
    'dispatch_delivery(uuid, numeric, integer)',
    'get_merchant_deliveries(uuid, text)',
    'merchant_dispatch_order_driver(uuid)',
    'merchant_order_contacts(uuid)',
    'merchant_ready_for_dispatch(uuid, uuid)',
    'merchant_reject_order(uuid, text)',
    'order_has_linked_delivery(uuid)',
    'orders_guard_sensitive()',
    'redispatch_delayed_order(uuid, text)',
    'reservations_guard_customer_updates()',
    'shop_end_of_day_report(uuid, date, uuid)',
    'staff_admin_audit_refusal(uuid, text)',
    'staff_admin_mark_password_rotated(uuid, uuid)',
    'staff_admin_provision_begin(uuid, text, text, text, uuid, text)',
    'staff_admin_provision_complete(uuid, uuid)',
    'staff_admin_record_password_reset(uuid)',
    'staff_admin_set_active(uuid, boolean)',
    'staff_admin_sync_complete(uuid, uuid)',
    'staff_admin_sync_failed(uuid, uuid)'];
  v_rewritten text[] := ARRAY[]::text[];
  -- Land-order extra(s): see the header comment. Rewritten when present,
  -- counted separately, never a member of v_expected.
  v_allowed_extra text[] := ARRAY['merchant_complete_order(uuid)'];
  v_extra_rewritten text[] := ARRAY[]::text[];
  v_sig text;
BEGIN
  FOR r IN SELECT p.oid, p.proname, p.proargtypes FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace
              AND p.proname NOT IN ('is_merchant_owner', '_merchant_owner_or_scoped_admin')
              AND p.prosrc LIKE '%is_merchant_owner(%' LOOP
    -- Bare-type signature from proargtypes (IN/INOUT arg types only, no
    -- names, no defaults, no OUT/TABLE columns), e.g.
    -- 'cashier_license_issue(uuid, text, integer, boolean)'. Do NOT use
    -- pg_get_function_identity_arguments here: it keeps declared
    -- parameter names ('dispatch_delivery(p_ride_id uuid, ...)'), which
    -- can never equal a bare-type v_expected entry.
    v_sig := r.proname || '(' ||
      array_to_string(ARRAY(SELECT format_type(a, NULL)
                              FROM unnest(r.proargtypes::oid[]) AS a), ', ') || ')';
    IF NOT (v_sig = ANY(v_expected) OR v_sig = ANY(v_allowed_extra)) THEN
      RAISE EXCEPTION '608/12: unexpected is_merchant_owner caller %, re-derive the expected list before applying', v_sig;
    END IF;
    v_def := pg_get_functiondef(r.oid);
    v_new := replace(replace(v_def, 'public.is_merchant_owner(', 'public._merchant_owner_or_scoped_admin('),
                     'is_merchant_owner(', '_merchant_owner_or_scoped_admin(');
    -- The second replace must not corrupt the first one's output (it does
    -- not: the helper name contains no 'is_merchant_owner(' substring) nor
    -- _is_merchant_owner_only( (no 'is_merchant_owner(' substring either).
    IF v_new <> v_def THEN
      EXECUTE v_new;
      IF v_sig = ANY(v_expected) THEN
        v_rewritten := v_rewritten || v_sig;
      ELSE
        v_extra_rewritten := v_extra_rewritten || v_sig;
      END IF;
    END IF;
  END LOOP;
  IF array_length(v_rewritten, 1) IS DISTINCT FROM 25 THEN
    RAISE EXCEPTION '608/12: rewrote % functions, expected 25: %',
      COALESCE(array_length(v_rewritten, 1), 0), v_rewritten;
  END IF;
  IF COALESCE(array_length(v_extra_rewritten, 1), 0) > array_length(v_allowed_extra, 1) THEN
    RAISE EXCEPTION '608/12: rewrote % land-order extra callers, expected at most %: %',
      array_length(v_extra_rewritten, 1), array_length(v_allowed_extra, 1), v_extra_rewritten;
  END IF;
  FOREACH v_sig IN ARRAY v_expected LOOP
    IF NOT (v_sig = ANY(v_rewritten)) THEN
      RAISE EXCEPTION '608/12: expected function % was not rewritten', v_sig;
    END IF;
  END LOOP;
  -- Post-check: no live body (other than is_merchant_owner itself, which
  -- is redefined below, and the new helper) may still contain the call.
  IF EXISTS (SELECT 1 FROM pg_proc p
              WHERE p.pronamespace = 'public'::regnamespace
                AND p.proname NOT IN ('is_merchant_owner', '_merchant_owner_or_scoped_admin')
                AND p.prosrc LIKE '%is_merchant_owner(%') THEN
    RAISE EXCEPTION '608/12: is_merchant_owner( still present after the rewrite loop';
  END IF;
  RAISE NOTICE '608/12: rewrote % functions to _merchant_owner_or_scoped_admin (+ % land-order extra)', array_length(v_rewritten, 1), COALESCE(array_length(v_extra_rewritten, 1), 0);
END $do12$;

-- Global redefine: owner only. Any later caller that needs admin access
-- must use _merchant_owner_or_scoped_admin explicitly.
CREATE OR REPLACE FUNCTION public.is_merchant_owner(merchant_uuid uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1
      FROM public.merchants m
     WHERE m.id = merchant_uuid
       AND (m.owner_user_id = auth.uid() OR m.id = auth.uid())
  );
$function$;

-- ==================== 12b: scoped admin policies ====================
-- The policies above now treat regional admins as non-owners. The tables
-- below had NO scoped-admin companion policy, so a regional admin lost
-- that access outright:
--   reservations SELECT/UPDATE (merchant policies only);
--   product_inventory INSERT/UPDATE/DELETE (merchant policies only; the
--     563 SELECT policy already admits is_admin(), so SELECT needs nothing).
-- New policies preserve exactly the pre-608 pass-through, in the 358
-- pattern (_admin_write_scope over the merchant's region, no permission
-- gate — the pass-through had none either). The region goes through
-- _ops_scope_region, exactly as pre-608 is_merchant_owner did (361:30):
-- a NULL merchant region (no coordinates) maps to the root region, so a
-- root-region scope='self' admin keeps access for coordinate-less
-- merchants; owner/country pass regardless. Routing the policies through
-- _merchant_region_id directly would have denied that admin (356:60-88:
-- _admin_write_scope returns false on a NULL region for region admins),
-- which is NOT the pre-608 behaviour — the first version of this section
-- had that bug. Country admins pass via _is_country_admin_uid inside
-- _admin_write_scope; other region-scoped admins pass when the merchant's
-- geo-derived region is in their scope.
-- NOT added, deliberately: product_lead_times SELECT is already readable
-- by any authenticated user for active merchants (_merchant_is_active
-- disjunct, 519) and its writes use _owns_merchant_row (449, owner-only,
-- untouched by this migration) — 608 changes nothing there. offers /
-- products / branches merchant policies were already made owner-only by
-- 359 with scoped admin paths (admin RPCs / "offers admin manage"), and
-- orders keeps its "Admins can view/update any order" policies — none of
-- those lose access here.
DROP POLICY IF EXISTS reservations_select_scoped_admin ON public.reservations;
CREATE POLICY reservations_select_scoped_admin ON public.reservations
  FOR SELECT TO authenticated
  USING (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))));
DROP POLICY IF EXISTS reservations_update_scoped_admin ON public.reservations;
CREATE POLICY reservations_update_scoped_admin ON public.reservations
  FOR UPDATE TO authenticated
  USING (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))))
  WITH CHECK (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))));
DROP POLICY IF EXISTS inventory_insert_scoped_admin ON public.product_inventory;
CREATE POLICY inventory_insert_scoped_admin ON public.product_inventory
  FOR INSERT TO authenticated
  WITH CHECK (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))));
DROP POLICY IF EXISTS inventory_update_scoped_admin ON public.product_inventory;
CREATE POLICY inventory_update_scoped_admin ON public.product_inventory
  FOR UPDATE TO authenticated
  USING (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))))
  WITH CHECK (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))));
DROP POLICY IF EXISTS inventory_delete_scoped_admin ON public.product_inventory;
CREATE POLICY inventory_delete_scoped_admin ON public.product_inventory
  FOR DELETE TO authenticated
  USING (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))));

-- ==================== 13: explicit-store ledger ====================
DROP FUNCTION IF EXISTS public.get_my_merchant_ledger();
CREATE OR REPLACE FUNCTION public.get_my_merchant_ledger(p_merchant_id uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant_id uuid;
  v_merchant_name text;
  v_balance numeric;
  v_count int;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_merchant_id IS NULL THEN
    SELECT count(*) INTO v_count FROM public.merchants
     WHERE owner_user_id = auth.uid();
    IF v_count = 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    ELSIF v_count > 1 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'MULTIPLE_MERCHANTS');
    END IF;
    SELECT id, name INTO v_merchant_id, v_merchant_name FROM public.merchants
     WHERE owner_user_id = auth.uid();
  ELSE
    IF NOT EXISTS (SELECT 1 FROM public.merchants
                    WHERE id = p_merchant_id AND owner_user_id = auth.uid()) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOT_OWNER');
    END IF;
    v_merchant_id := p_merchant_id;
    SELECT name INTO v_merchant_name FROM public.merchants
     WHERE id = p_merchant_id;
  END IF;
  SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
    INTO v_balance FROM public.merchant_ledger WHERE merchant_id = v_merchant_id;
  RETURN jsonb_build_object(
    'ok', true, 'merchant_id', v_merchant_id, 'merchant_name', v_merchant_name,
    'balance', v_balance,
    'entries', COALESCE((
      SELECT jsonb_agg(row_to_json(l) ORDER BY l.created_at DESC)
        FROM (SELECT * FROM public.merchant_ledger
               WHERE merchant_id = v_merchant_id
               ORDER BY created_at DESC LIMIT 100) l
    ), '[]'::jsonb)
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.get_my_merchant_ledger(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_merchant_ledger(uuid) TO authenticated;

-- ==================== 14: driver earnings summary ====================
CREATE OR REPLACE FUNCTION public.get_driver_earnings_summary(p_driver_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ok boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT EXISTS (
    SELECT 1 FROM public.drivers d
     WHERE d.id = p_driver_id
       AND (d.user_id = auth.uid() OR public._is_country_admin_uid(auth.uid()))
  ) INTO v_ok;
  IF NOT COALESCE(v_ok, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 'total' is earnings (trip + bonus + tip + adjustment); 'count' counts
  -- exactly the rows that make up the total. Withdrawals are money out,
  -- never earnings, so they are reported in their own bucket and excluded
  -- from both (previously count covered ALL rows including withdrawals,
  -- while total excluded them — and 'adjustment' rows were in neither).
  RETURN (SELECT jsonb_build_object(
    'ok', true,
    'trip_net', COALESCE(sum(amount) FILTER (WHERE type = 'trip'), 0),
    'bonus', COALESCE(sum(amount) FILTER (WHERE type = 'bonus'), 0),
    'tips', COALESCE(sum(amount) FILTER (WHERE type = 'tip'), 0),
    'adjustments', COALESCE(sum(amount) FILTER (WHERE type = 'adjustment'), 0),
    'withdrawals', COALESCE(sum(amount) FILTER (WHERE type = 'withdrawal'), 0),
    'total', COALESCE(sum(amount) FILTER (WHERE type IN ('trip', 'bonus', 'tip', 'adjustment')), 0),
    'count', count(*) FILTER (WHERE type IN ('trip', 'bonus', 'tip', 'adjustment')),
    'currency', COALESCE(max(currency), 'EGP')
  ) FROM public.driver_earnings WHERE driver_id = p_driver_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.get_driver_earnings_summary(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_driver_earnings_summary(uuid) TO authenticated;

-- ==================== 16: manage_offer RPC ====================
-- RESIDUAL (explicit): no discount_type whitelist / discount_value range
-- check here. Adding validation to the RPC alone would be a bypass: the
-- direct-write grants on offers are NOT revoked (the admin "offers admin
-- manage" policy still serves direct admin writes), so a caller could
-- skip the RPC and write any discount straight to the table. A whitelist
-- belongs with a CHECK on the table (or with revoking direct writes),
-- which is a follow-up, not this migration.
CREATE OR REPLACE FUNCTION public.manage_offer(p_action text, p_offer jsonb)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_id uuid;
  v_row public.offers%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_action = 'delete' THEN
    v_id := (p_offer->>'id')::uuid;
    SELECT merchant_id INTO v_merchant FROM public.offers WHERE id = v_id;
  ELSE
    v_merchant := (p_offer->>'merchant_id')::uuid;
    v_id := NULLIF(p_offer->>'id', '')::uuid;
  END IF;
  IF v_merchant IS NULL
     OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_action = 'create' THEN
    INSERT INTO public.offers
      (merchant_id, branch_id, category_id, title, description,
       discount_type, discount_value, minimum_order, maximum_discount,
       product_ids, is_active, is_automatic, starts_at, expires_at)
    VALUES (v_merchant,
      NULLIF(p_offer->>'branch_id', '')::uuid,
      NULLIF(p_offer->>'category_id', '')::uuid,
      p_offer->>'title', p_offer->>'description',
      COALESCE(p_offer->>'discount_type', 'percentage'),
      (p_offer->>'discount_value')::numeric,
      COALESCE((p_offer->>'minimum_order')::numeric, 0),
      (p_offer->>'maximum_discount')::numeric,
      COALESCE(p_offer->'product_ids', '[]'::jsonb),
      COALESCE((p_offer->>'is_active')::boolean, true),
      COALESCE((p_offer->>'is_automatic')::boolean, false),
      (p_offer->>'starts_at')::timestamptz,
      (p_offer->>'expires_at')::timestamptz)
    RETURNING * INTO v_row;
  ELSIF p_action = 'update' THEN
    IF v_id IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'MISSING_ID');
    END IF;
    UPDATE public.offers SET
      branch_id = NULLIF(p_offer->>'branch_id', '')::uuid,
      category_id = NULLIF(p_offer->>'category_id', '')::uuid,
      title = p_offer->>'title',
      description = p_offer->>'description',
      discount_type = COALESCE(p_offer->>'discount_type', 'percentage'),
      discount_value = (p_offer->>'discount_value')::numeric,
      minimum_order = COALESCE((p_offer->>'minimum_order')::numeric, 0),
      maximum_discount = (p_offer->>'maximum_discount')::numeric,
      product_ids = COALESCE(p_offer->'product_ids', '[]'::jsonb),
      is_active = COALESCE((p_offer->>'is_active')::boolean, true),
      is_automatic = COALESCE((p_offer->>'is_automatic')::boolean, false),
      starts_at = (p_offer->>'starts_at')::timestamptz,
      expires_at = (p_offer->>'expires_at')::timestamptz
     WHERE id = v_id AND merchant_id = v_merchant
    RETURNING * INTO v_row;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
    END IF;
  ELSIF p_action = 'delete' THEN
    DELETE FROM public.offers WHERE id = v_id AND merchant_id = v_merchant;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
    END IF;
    RETURN jsonb_build_object('ok', true, 'deleted', true);
  ELSE
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_ACTION');
  END IF;
  RETURN jsonb_build_object('ok', true, 'offer', row_to_json(v_row));
END;
$function$;
REVOKE ALL ON FUNCTION public.manage_offer(text, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.manage_offer(text, jsonb) TO authenticated;

-- ==================== 17: revoke broad grants ====================
-- RLS-ON, zero-policy tables (repo-wide audit at master HEAD; 38 tables
-- after excluding the _449/_556/_561 bookkeeping tables, which the
-- report's count of 42 included). Zero policies already deny
-- anon/authenticated, so this changes no working behaviour.
DO $do17$
DECLARE
  t text;
  v_tables text[] := ARRAY[
    '_cashier_key_failures', 'admin_availability', 'admin_roles',
    'area_admin_performance_rules', 'area_admin_profiles',
    'area_admin_share_periods', 'area_admin_terms', 'auth_login_attempts',
    'campaign_seen', 'cashier_audit_log', 'cashier_permission_catalog',
    'cashier_policy_pins', 'cashier_role_ceiling', 'commission_rules',
    'customer_id_verifications', 'delivery_handoff_challenges',
    'delivery_incidents', 'delivery_proof_access_log',
    'direct_payment_events', 'dispatch_config', 'driver_delay_events',
    'identifier_lookup_attempts', 'merchant_fee_dues',
    'merchant_payment_methods', 'merchant_payment_settings',
    'notification_destinations', 'notification_push_config',
    'order_delivery_quotes', 'order_direct_payments', 'order_edit_events',
    'platform_commissions', 'radar_rules', 'radar_thresholds',
    'refusal_events', 'regions_name_fix_backup', 'ride_pricing',
    'whatsapp_otp_verifications', 'whatsapp_webhook_messages'];
BEGIN
  FOREACH t IN ARRAY v_tables LOOP
    IF EXISTS (SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = t) THEN
      EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', t);
    END IF;
  END LOOP;
END $do17$;

-- ==================== 18: drop plate from driver_directory ====================
-- CREATE OR REPLACE VIEW cannot drop a column: replacing the view while
-- it still has vehicle_plate is rejected by Postgres. Drop + recreate.
-- Guard first: abort if any other view depends on driver_directory
-- (none in the repo at master HEAD — the only app read selects capability
-- columns only, delivery data source:455; ride-party plate display comes
-- from the rides row).
DO $do18$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_depend d
      JOIN pg_rewrite r ON r.oid = d.objid
      JOIN pg_class c ON c.oid = r.ev_class
     WHERE d.classid = 'pg_rewrite'::regclass
       AND d.refclassid = 'pg_class'::regclass
       AND d.refobjid = 'public.driver_directory'::regclass
       AND c.relkind = 'v'
       AND c.relname <> 'driver_directory'
  ) THEN
    RAISE EXCEPTION '608/18: a view depends on driver_directory; re-check before dropping';
  END IF;
END $do18$;
DROP VIEW IF EXISTS public.driver_directory;
CREATE VIEW public.driver_directory AS
SELECT id,
    full_name,
    profile_photo_url,
    vehicle_type,
    vehicle_model,
    vehicle_color,
    rating,
    total_deliveries,
    service_types,
    accepts_deliveries,
    max_delivery_distance_km,
    max_weight_kg,
    is_online
   FROM drivers d
  WHERE ((is_online = true) AND (is_verified = true));
ALTER VIEW public.driver_directory SET (security_invoker = true);
REVOKE ALL ON public.driver_directory FROM anon, authenticated;
GRANT SELECT ON public.driver_directory TO authenticated;
-- DROP VIEW also dropped the baseline's service_role / postgres SELECT
-- grants (000:21023-21024); restore them. No repo reader uses the view
-- as service_role (only the authenticated client read above, delivery
-- data source:470, verified by grep) — this restores the baseline grant
-- shape, nothing more. The baseline's write grants on the view
-- (DELETE/INSERT/UPDATE/TRIGGER/TRUNCATE) are NOT restored: a view with
-- no INSTEAD OF triggers is not writable, so those dump grants were inert.
GRANT SELECT ON public.driver_directory TO service_role, postgres;

-- ==================== 19: atomic stock RPCs ====================
CREATE OR REPLACE FUNCTION public.adjust_stock(
  p_product_id uuid, p_delta int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_inv public.product_inventory%ROWTYPE;
  v_merchant uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_inv FROM public.product_inventory
   WHERE product_id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN
    SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
    IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
    INSERT INTO public.product_inventory
      (product_id, merchant_id, stock_quantity, reserved_quantity,
       low_stock_threshold, is_in_stock)
    VALUES (p_product_id, v_merchant, GREATEST(p_delta, 0), 0,
      COALESCE(p_low_stock_threshold, 10), GREATEST(p_delta, 0) > 0)
    -- Two concurrent first-adjusts can both take the NOT FOUND branch and
    -- both INSERT; without ON CONFLICT the loser dies with a unique
    -- violation on product_id. On conflict, apply this delta on top of
    -- the row the winner just inserted instead of failing.
    ON CONFLICT (product_id) DO UPDATE SET
      stock_quantity = GREATEST(product_inventory.stock_quantity + EXCLUDED.stock_quantity, 0),
      low_stock_threshold = COALESCE(p_low_stock_threshold, product_inventory.low_stock_threshold),
      is_in_stock = (GREATEST(product_inventory.stock_quantity + EXCLUDED.stock_quantity, 0) > 0)
    RETURNING * INTO v_inv;
  ELSE
    IF NOT public._is_merchant_owner_only(v_inv.merchant_id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
    UPDATE public.product_inventory SET
      stock_quantity = GREATEST(stock_quantity + p_delta, 0),
      low_stock_threshold = COALESCE(p_low_stock_threshold, low_stock_threshold),
      is_in_stock = (GREATEST(stock_quantity + p_delta, 0) > 0)
     WHERE product_id = p_product_id
    RETURNING * INTO v_inv;
  END IF;
  UPDATE public.products SET
    stock_quantity = v_inv.stock_quantity,
    is_available = v_inv.is_in_stock
   WHERE id = p_product_id;
  RETURN jsonb_build_object('ok', true, 'stock_quantity', v_inv.stock_quantity,
    'is_in_stock', v_inv.is_in_stock);
END;
$function$;
REVOKE ALL ON FUNCTION public.adjust_stock(uuid, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.adjust_stock(uuid, int, int) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_stock_absolute(
  p_product_id uuid, p_quantity int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_inv public.product_inventory%ROWTYPE;
  v_merchant uuid;
  v_qty int := GREATEST(p_quantity, 0);
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
  IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  INSERT INTO public.product_inventory
    (product_id, merchant_id, stock_quantity, reserved_quantity,
     low_stock_threshold, is_in_stock)
  VALUES (p_product_id, v_merchant, v_qty, 0,
    COALESCE(p_low_stock_threshold, 10), v_qty > 0)
  ON CONFLICT (product_id) DO UPDATE SET
    stock_quantity = EXCLUDED.stock_quantity,
    low_stock_threshold = COALESCE(p_low_stock_threshold, product_inventory.low_stock_threshold),
    is_in_stock = EXCLUDED.is_in_stock
  RETURNING * INTO v_inv;
  UPDATE public.products SET
    stock_quantity = v_qty, is_available = (v_qty > 0)
   WHERE id = p_product_id;
  RETURN jsonb_build_object('ok', true, 'stock_quantity', v_qty,
    'is_in_stock', v_qty > 0);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_stock_absolute(uuid, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_stock_absolute(uuid, int, int) TO authenticated;

NOTIFY pgrst, 'reload schema';
