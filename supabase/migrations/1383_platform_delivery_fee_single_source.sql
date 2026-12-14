-- 1383: admin-priced delivery. One server resolver prices every commerce
-- delivery fee; the merchant has no pricing authority at all.
--
-- Number 1383 re-issued by the DB keeper (2026-12-14, #1933 comment
-- 7711565382) for PR #1907. This migration first carried 1375
-- (assigned 2026-12-12), which collided with the applied
-- 1375_cashier_order_status_authority; the keeper re-issued 1383 and
-- the branch was re-cut onto master da1540f4, with every anchor
-- re-verified against the bodies that master leaves live. Depends on
-- 465, 479, 513, 528, 532, 592, 632, 673, 706, 726, 788, 941, 1014,
-- 1355 (declared in supabase/migrations/DEPENDENCIES.txt). No
-- top-level BEGIN/COMMIT (applier wraps). Re-runnable.
--
-- Owner decisions this implements (2026-12-12):
--   * 16:35 (F2): an order priced before this migration pays its captain
--     the fee stored on the order, exactly as priced. The 15 minimum
--     never reaches back into a stored fee.
--   * 16:36: 15 EGP is a binding minimum in every offer, including
--     direct-payment quotes (528).
--   * 16:38: the delivery price is set from the admin panel only. The
--     merchant's delivery-pricing authority is removed entirely,
--     enforced on the server (RPC refusals, guard trigger, mirror
--     trigger), not by hiding UI.
--   * 16:40: the full pricing model. The traffic admin prices by scope:
--     a specific shop, a specific place, a center (markaz), a city, a
--     village, a governorate, or several of each. Or Google automatic
--     pricing by distance is switched on. One admin-panel button toggles
--     the two modes.
--
-- Decision Team decisions this also implements (2026-12-12, comment
-- 7657983148, after the three review HOLDs):
--   * The road distance comes from the server, never the merchant: the
--     server fetches the Google road distance itself (shop coordinates
--     to destination) and that value is the reference; any client-sent
--     p_road_km is ignored. The [haversine, 3 x haversine] window stays
--     as a safety bound on the server's own value. If Google is
--     unavailable at pricing time the order keeps its checkout fee and
--     the failure is logged - an external outage never blocks a placed
--     order.
--   * The checkout fee is final: checkout quotes the fee through
--     quote_delivery_fee, which settles the road distance server-side
--     (cache, pending-response recovery, then a live fetch) and
--     stores the quote; create_order charges through
--     _delivery_charge_fee, which never charges above the customer's
--     confirmed quote (it charges the lesser of the freshly resolved
--     fee and the quoted fee), so a road distance recovered after
--     the quote landed can never raise the charged total above the
--     confirmed one; propose/accept confirm that same fee and never
--     raise the order total above the checkout total.
--   * The fee preview is bounded (security HOLD 2026-12-12): the
--     quote path never sleeps inside its transaction waiting for
--     Google (it enqueues and reports the distance as pending, and
--     the client re-quotes), quotes are rate-limited per user, and
--     definitive Google failures are negative-cached for 15
--     minutes, so preview abuse can neither spend Google quota
--     without bound nor hold database connections. The raw
--     resolver is not client-executable; preview goes through the
--     bounded quote RPC only.
--   * Window tolerances: a road distance is accepted when
--     road_km >= haversine - epsilon (epsilon = max(0.05 km, 1% of
--     haversine)) and road_km <= max(3 x haversine, haversine + 2 km);
--     haversine = 0 resolves to the floored base fee. A server value
--     outside the tolerances is rejected loudly in the failure log and
--     the straight-line fee stands.
--   * The final automatic fee rounds to the nearest whole pound.
--     admin_set_delivery_auto_rate refuses a negative base_fee/per_km
--     (already refused; the test now proves it).
--   * admin_list_delivery_pricing_rules is a read list gated by
--     is_admin() like admin_get_delivery_pricing_config, not by the
--     write gate (UI HOLD).
--
-- The split this closes, measured on master a587015e (2026-12-12):
--   * create_order charges the customer coalesce(v_merchant.delivery_fee, 0)
--     (221:117, the anchor 673:189 patches around; body carried through
--     403/523/526 surgeries, 788, 941). merchants.delivery_fee is a
--     per-merchant admin value bounded 0..500 (1014), default 0, nullable.
--     The 673 multi-store block adds +5 on stores after the first
--     (673:239), and the 941 referral waiver can still zero the fee
--     (941:376) even though referrals closed by owner decision 2026-12-09
--     and the client surface was removed in #1889 (server waiver stayed).
--   * Dispatch prices the captain's ride at
--     GREATEST(COALESCE(order.delivery_fee, merchant.delivery_fee, 20), 15)
--     (_cashier_order_dispatch_core, 632:151): 15 is a floor on the
--     captain's fare, not the price. A merchant fee of 0 charges the
--     customer 0 and still promises the captain 15; a merchant fee of 50
--     charges the customer 50.
--   * Earnings then read two bases that only agree when the floor does not
--     bind: the ride path grosses rides.fare (595:80), the order path
--     grosses orders.delivery_fee (595:334).
--   * The owner's fixed price already exists and is read almost nowhere:
--     platform_settings.manual_delivery_price_egp, default 15 (706:164),
--     read only by delivery_price_propose. create_order never reads it,
--     and the customer display reads merchants.delivery_fee through
--     merchants_public (726 view), so display, charge and captain pay
--     can all disagree. The 706 google_auto mode validates a
--     client-supplied Google price inside a band instead of computing
--     the price on the server. Direct-payment quotes (528) validate
--     against owner-set limits that can sit below 15.
--
-- What this does
--   1. public.platform_delivery_fee() stays the one reader of the admin
--      default price (platform_settings.manual_delivery_price_egp,
--      seeded 15). A missing price raises DELIVERY_FEE_MISSING and a
--      non-positive price raises DELIVERY_FEE_INVALID instead of pricing
--      an order at zero. admin_set_delivery_pricing now refuses a
--      manual price under 15.
--   2. public.delivery_pricing_rules holds the admin's scoped prices:
--      scope_type 'shop' (one merchant) or 'region' (one regions row:
--      governorate, markaz/center, city, district, village, area, new
--      city). "Several centers / governorates / shops" is several rows.
--      One active rule per shop and per region. The table is writable
--      only through the admin RPCs below (SETTINGS_EDIT at platform
--      scope, the 706 pair); RLS is on with no client policy.
--   3. public.resolve_delivery_fee(merchant, dest_lat, dest_lng) is the
--      one pricing function every charge path calls:
--        manual mode precedence, most specific first:
--          shop rule > deepest region rule on the destination chain
--          (village/area > markaz/city/district > governorate) > admin
--          default price. Region resolution is CONTAINMENT: the
--          deepest boundary the destination point is actually inside
--          (ST_Contains over geo_admin_boundaries), then up its
--          parent chain; a destination in no boundary takes the
--          default, never a nearest-region price (geo_region_for_point
--          is deliberately not used: its nearest-snap would price a
--          gap destination at a markaz it is not in).
--          Region scopes key on the DELIVERY DESTINATION coordinates
--          (Decision Team 2026-12-12: the fee is what the trip to
--          that place costs; keying on the shop's place instead is a
--          one-function change).
--        google_auto mode: the server computes the price itself:
--          fee = round(GREATEST(15, minimum_fee,
--                               base_fee + per_km * km))
--          (nearest whole pound) from the admin-edited delivery_pricing
--          'food_delivery' row. km is the Google road distance the
--          server fetches itself (_google_road_km_state: 24h cache,
--          pending pg_net response recovery, then Distance Matrix
--          via pg_net with the Vault key google_maps_server_key),
--          bounded by the safety window with tolerances (road >=
--          haversine - max(0.05, 1% haversine), road <= max(3 x
--          haversine, haversine + 2); haversine = 0 prices at the
--          floored base). When Google is unavailable or its value
--          falls outside the window, the failure is logged in
--          delivery_distance_failures and km is the straight-line
--          (haversine) distance. The client never names a price or a
--          distance.
--      Checkout never confirms a raw resolver value: it calls
--      public.quote_delivery_fee(merchant, dest_lat, dest_lng), which
--      resolves the fee (settling the road distance first when it
--      can), stores it as a 10-minute quote bound to the customer,
--      the merchant and the destination, and reports whether the
--      distance is final. On a cold route the first quote prices on
--      the straight line with is_final = false while the Google
--      fetch is in flight; the client re-quotes until the distance
--      settles. Either way the stored quote is the ceiling:
--      create_order charges through _delivery_charge_fee, the lesser
--      of the freshly resolved fee and the confirmed quote, so the
--      charged fee can never exceed the confirmed fee even when the
--      road response lands between quote and order. Quotes are
--      rate-limited per user and the quote path never polls inside
--      its transaction, so the preview cannot burn Google quota or
--      hold connections; resolve_delivery_fee itself is not
--      client-executable.
--        Both modes: every resolved fee is raised to a minimum of 15
--        server-side. A missing default price, a missing pricing row or
--        missing coordinates raise (DELIVERY_FEE_MISSING /
--        PRICING_UNAVAILABLE) - never a silent zero.
--      public.resolve_base_delivery_fee(merchant) is the per-shop base
--      price for display and the column mirror (manual: scoped on the
--      shop's own coordinates; auto: the distance-zero base). The
--      merchants_public view shows it through a display wrapper that
--      falls back to 15 only when pricing configuration is broken, so
--      a config fault degrades the label, never the charge (the charge
--      path raises loud).
--   4. create_order charges _delivery_charge_fee(...) (+ the 673 +5
--      on multi-store stores after the first, owner decision
--      2026-12-03): the resolved fee, capped at the customer's
--      confirmed quote when one is live. The 941 referral waiver
--      block and its usage insert are removed:
--      referrals are closed and a waived fee is a trip the captain
--      works unpaid. Referral tables/RPCs are not touched here (the
--      RPC revoke is its own lane, #1837).
--   5. Dispatch sets rides.fare to the fee the customer paid:
--      COALESCE(NULLIF(order.delivery_fee, 0), resolve_delivery_fee(...)).
--      F2: a pre-1383 order stored with a fee of 10 pays its captain
--      10 - the stored fee stands. The resolver stands in only when a
--      pre-1383 order stored no fee (NULL/0), so its captain is still
--      paid. For every order create_order writes after this migration
--      the fare equals the customer-paid fee exactly, even if prices
--      move between checkout and dispatch, so the ride-path and
--      order-path earnings bases (595) agree by construction.
--   6. delivery_price_accept preserves the surcharge above the resolved
--      fee (the 673 +5) instead of above a per-merchant fee, and caps
--      the agreed fee at the stored checkout fee for every order stored
--      at 15 or more, so the agreement can never raise the order total
--      above the checkout total. delivery_price_propose keeps its
--      3-arg signature for compatibility but ignores p_price and
--      p_road_km: it recomputes the server fee and proposes the lesser
--      of that fee and the stored checkout fee (pre-1383 orders stored
--      under 15 keep the legacy agreement path on the computed fee -
--      F2). The DISTANCE_REQUIRED / DISTANCE_OUT_OF_RANGE refusal
--      reasons are retired: there is no client distance left to refuse;
--      an out-of-window server distance is logged and priced on the
--      straight line instead.
--   7. merchants_public.delivery_fee shows the resolved base price, so
--      every customer display (home cards, checkout summary, 789
--      nearby_merchants) shows the price create_order charges for that
--      shop (before destination-scoped rules and the 673 +5, which only
--      checkout can know).
--   8. merchants.delivery_fee becomes a mirror, not a source: rows are
--      backfilled to the resolved base price and a BEFORE INSERT OR
--      UPDATE trigger rewrites the column on every write; pricing
--      changes (rules, mode, default, auto rate) refresh the mirrors.
--      The 673 guard trigger still fires first (name order) and still
--      refuses direct client writes loudly. The two admin policy RPCs
--      (592, 1014) and update_my_storefront refuse a fee distinct from
--      the resolved base price with DELIVERY_FEE_FIXED / the existing
--      42501 instead of storing a value nothing charges; passing the
--      resolved price itself stays a no-op for stale clients. The
--      merchant has no server path left that sets a delivery price.
--      The column stays for history and rollback; nothing prices from
--      it after this file.
--   9. Direct payment (528) is bound to the resolver: a merchant quote
--      must equal resolve_delivery_fee(order merchant, destination)
--      exactly, else FEE_OUT_OF_RANGE with min = max = the resolved
--      fee. Stored limits are set to (15, 15) and
--      owner_set_direct_payment_limits refuses a minimum under 15
--      (DELIVERY_FEE_FIXED). The limits stay as a legacy guardrail;
--      the resolver governs. Direct payment itself stays OFF
--      platform-wide until the owner flips it.
--
-- The automatic formula and the destination keying are presented to the
-- Decision Team in the PR before merge, per the 16:40 decision.
--
-- Rollback: supabase/rollback/1383_platform_delivery_fee_single_source_rollback.sql

-- ─── 1. the default-price reader ─────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.platform_delivery_fee()
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_fee numeric;
BEGIN
  SELECT s.manual_delivery_price_egp INTO v_fee
    FROM public.platform_settings s
   WHERE s.id = 'default';
  IF v_fee IS NULL THEN
    RAISE EXCEPTION 'DELIVERY_FEE_MISSING: platform_settings.manual_delivery_price_egp is not set'
      USING ERRCODE = 'P0001';
  END IF;
  IF v_fee <= 0 THEN
    RAISE EXCEPTION 'DELIVERY_FEE_INVALID: %', v_fee USING ERRCODE = 'P0001';
  END IF;
  RETURN v_fee;
END;
$fn$;
COMMENT ON FUNCTION public.platform_delivery_fee() IS
  '1383: the admin default delivery price (706 manual price, seeded 15 EGP). The last resort of resolve_delivery_fee; raises instead of pricing at zero.';
-- The price is public: merchants_public shows prices to anon today. This
-- returns the default price and nothing else from platform_settings.
REVOKE ALL ON FUNCTION public.platform_delivery_fee() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.platform_delivery_fee() TO anon, authenticated, service_role;

-- The manual default can no longer be set under the 15 minimum.
DO $apply1383setter$
DECLARE
  v_oid oid := to_regprocedure('public.admin_set_delivery_pricing(text,numeric)');
  v_def text;
  v_src text;
  v_old text := E'    IF p_price IS NULL OR p_price < 0 OR p_price > 500 THEN\n      RAISE EXCEPTION \'invalid_price: must be between 0 and 500 EGP\';';
  v_new text := E'    -- 1383: 15 EGP is the binding minimum in every offer (owner 2026-12-12).\n    IF p_price IS NULL OR p_price < 15 OR p_price > 500 THEN\n      RAISE EXCEPTION \'invalid_price: must be between 15 and 500 EGP\';';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 A0: admin_set_delivery_pricing(text,numeric) is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) > 0 THEN
    RAISE NOTICE '1383: admin_set_delivery_pricing already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: admin_set_delivery_pricing price anchor not found exactly once - body drifted, re-pin';
  END IF;
  v_src := pg_get_functiondef(v_oid);
  v_src := replace(v_src, v_old, v_new);
  EXECUTE v_src;
END
$apply1383setter$;

-- ─── 2. scoped pricing rules (admin only) ────────────────────────────────
CREATE TABLE IF NOT EXISTS public.delivery_pricing_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  scope_type text NOT NULL CHECK (scope_type IN ('shop', 'region')),
  merchant_id uuid REFERENCES public.merchants(id) ON DELETE CASCADE,
  region_id uuid REFERENCES public.regions(id) ON DELETE CASCADE,
  amount numeric(10,2) NOT NULL CHECK (amount > 0 AND amount <= 500),
  is_active boolean NOT NULL DEFAULT true,
  created_by uuid,
  updated_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((scope_type = 'shop' AND merchant_id IS NOT NULL AND region_id IS NULL)
      OR (scope_type = 'region' AND region_id IS NOT NULL AND merchant_id IS NULL))
);
COMMENT ON TABLE public.delivery_pricing_rules IS
  '1383: admin scoped delivery prices. scope_type shop = one merchant; region = one regions row (governorate/markaz/city/district/village/area). One active rule per shop and per region; resolve_delivery_fee applies shop > deepest region > default, minimum 15.';
CREATE UNIQUE INDEX IF NOT EXISTS delivery_pricing_rules_one_active_shop
  ON public.delivery_pricing_rules (merchant_id)
  WHERE scope_type = 'shop' AND is_active;
CREATE UNIQUE INDEX IF NOT EXISTS delivery_pricing_rules_one_active_region
  ON public.delivery_pricing_rules (region_id)
  WHERE scope_type = 'region' AND is_active;
ALTER TABLE public.delivery_pricing_rules ENABLE ROW LEVEL SECURITY;
-- No client policy: reads and writes go through the admin RPCs below
-- (SECURITY DEFINER, SETTINGS_EDIT at platform scope - the 706 pair).
REVOKE ALL ON TABLE public.delivery_pricing_rules FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.delivery_pricing_rules TO service_role;

-- The gate every pricing RPC shares (706): SETTINGS_EDIT at platform scope.
CREATE OR REPLACE FUNCTION public._delivery_pricing_admin_gate()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  IF NOT public.has_permission('SETTINGS_EDIT') THEN
    RAISE EXCEPTION 'insufficient_privilege: SETTINGS_EDIT required';
  END IF;
  IF NOT public._admin_write_scope(public._ops_scope_region(NULL)) THEN
    RAISE EXCEPTION 'insufficient_privilege: delivery pricing is platform-wide (owner or country scope)';
  END IF;
END;
$fn$;
REVOKE ALL ON FUNCTION public._delivery_pricing_admin_gate() FROM PUBLIC, anon, authenticated;

-- The UI asks this instead of guessing from a role: one gate, read by
-- both sides, so the page never offers an edit the server will refuse
-- (and never hides one it would accept).
CREATE OR REPLACE FUNCTION public.admin_can_edit_delivery_pricing()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  RETURN public.has_permission('SETTINGS_EDIT')
     AND public._admin_write_scope(public._ops_scope_region(NULL));
END;
$fn$;
REVOKE ALL ON FUNCTION public.admin_can_edit_delivery_pricing() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_can_edit_delivery_pricing() TO authenticated, service_role;

-- The page reads its config through this RPC, not table selects: the
-- delivery_pricing table policy admits only country admins (356), so a
-- direct select silently fell back to defaults for other admins. Any
-- admin may read pricing config (the platform_settings read policy,
-- 564); writes stay behind _delivery_pricing_admin_gate.
CREATE OR REPLACE FUNCTION public.admin_get_delivery_pricing_config()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  s public.platform_settings%ROWTYPE;
  d public.delivery_pricing%ROWTYPE;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'insufficient_privilege: admin required';
  END IF;
  SELECT * INTO s FROM public.platform_settings WHERE id = 'default';
  SELECT * INTO d FROM public.delivery_pricing
   WHERE service_type = 'food_delivery' AND is_active
   LIMIT 1;
  RETURN jsonb_build_object(
    'mode', COALESCE(s.delivery_pricing_mode, 'manual'),
    'manual_price', s.manual_delivery_price_egp,
    'base_fee', d.base_fee,
    'per_km', d.per_km,
    'minimum_fee', d.minimum_fee);
END;
$fn$;
REVOKE ALL ON FUNCTION public.admin_get_delivery_pricing_config() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_delivery_pricing_config() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_upsert_delivery_pricing_rule(
  p_scope_type text, p_merchant_id uuid, p_region_id uuid, p_amount numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_id uuid;
  v_amount numeric(10,2);
BEGIN
  PERFORM public._delivery_pricing_admin_gate();
  IF p_scope_type IS NULL OR p_scope_type NOT IN ('shop', 'region') THEN
    RAISE EXCEPTION 'invalid_scope: must be shop or region';
  END IF;
  IF p_scope_type = 'shop' AND (p_merchant_id IS NULL OR p_region_id IS NOT NULL) THEN
    RAISE EXCEPTION 'invalid_scope: a shop rule carries a merchant and no region';
  END IF;
  IF p_scope_type = 'region' AND (p_region_id IS NULL OR p_merchant_id IS NOT NULL) THEN
    RAISE EXCEPTION 'invalid_scope: a region rule carries a region and no merchant';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 500 THEN
    RAISE EXCEPTION 'invalid_amount: must be between 0.01 and 500 EGP (the 15 minimum applies at resolve time)';
  END IF;
  v_amount := round(p_amount, 2);
  IF p_scope_type = 'shop' THEN
    INSERT INTO public.delivery_pricing_rules(scope_type, merchant_id, amount, created_by, updated_by)
    VALUES ('shop', p_merchant_id, v_amount, auth.uid(), auth.uid())
    ON CONFLICT (merchant_id) WHERE scope_type = 'shop' AND is_active
    DO UPDATE SET amount = EXCLUDED.amount, updated_by = auth.uid(), updated_at = now()
    RETURNING id INTO v_id;
  ELSE
    INSERT INTO public.delivery_pricing_rules(scope_type, region_id, amount, created_by, updated_by)
    VALUES ('region', p_region_id, v_amount, auth.uid(), auth.uid())
    ON CONFLICT (region_id) WHERE scope_type = 'region' AND is_active
    DO UPDATE SET amount = EXCLUDED.amount, updated_by = auth.uid(), updated_at = now()
    RETURNING id INTO v_id;
  END IF;
  PERFORM public.write_audit('DELIVERY_PRICING_RULE_SET', 'delivery_pricing_rules', v_id::text,
    jsonb_build_object('scope_type', p_scope_type, 'merchant_id', p_merchant_id,
                       'region_id', p_region_id, 'amount', v_amount,
                       'actor', auth.uid()::text));
  RETURN jsonb_build_object('ok', true, 'id', v_id, 'amount', v_amount);
END;
$fn$;
REVOKE ALL ON FUNCTION public.admin_upsert_delivery_pricing_rule(text, uuid, uuid, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_delivery_pricing_rule(text, uuid, uuid, numeric) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_delete_delivery_pricing_rule(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  PERFORM public._delivery_pricing_admin_gate();
  DELETE FROM public.delivery_pricing_rules WHERE id = p_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND');
  END IF;
  PERFORM public.write_audit('DELIVERY_PRICING_RULE_DELETED', 'delivery_pricing_rules', p_id::text,
    jsonb_build_object('actor', auth.uid()::text));
  RETURN jsonb_build_object('ok', true);
END;
$fn$;
REVOKE ALL ON FUNCTION public.admin_delete_delivery_pricing_rule(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_delivery_pricing_rule(uuid) TO authenticated, service_role;

-- A read list, gated like admin_get_delivery_pricing_config: any admin
-- may read the rules; writes stay behind _delivery_pricing_admin_gate.
CREATE OR REPLACE FUNCTION public.admin_list_delivery_pricing_rules()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_out jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'insufficient_privilege: admin required';
  END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', r.id, 'scope_type', r.scope_type,
           'merchant_id', r.merchant_id, 'merchant_name', m.name,
           'region_id', r.region_id, 'region_name_ar', g.name_ar,
           'region_type', g.type, 'amount', r.amount,
           'is_active', r.is_active) ORDER BY r.scope_type, r.created_at), '[]'::jsonb)
    INTO v_out
    FROM public.delivery_pricing_rules r
    LEFT JOIN public.merchants m ON m.id = r.merchant_id
    LEFT JOIN public.regions g ON g.id = r.region_id;
  RETURN v_out;
END;
$fn$;
REVOKE ALL ON FUNCTION public.admin_list_delivery_pricing_rules() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_delivery_pricing_rules() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_search_pricing_regions(p_query text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_out jsonb;
BEGIN
  PERFORM public._delivery_pricing_admin_gate();
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', g.id, 'name_ar', g.name_ar, 'type', g.type,
           'parent_name_ar', p.name_ar) ORDER BY g.type, g.name_ar), '[]'::jsonb)
    INTO v_out
    FROM (SELECT * FROM public.regions
           WHERE is_active
             AND type IN ('governorate', 'markaz', 'city', 'district', 'village', 'area', 'new_city')
             AND (p_query IS NULL OR btrim(p_query) = ''
                  OR name_ar ILIKE '%' || btrim(p_query) || '%'
                  OR COALESCE(name_en, '') ILIKE '%' || btrim(p_query) || '%')
           ORDER BY type, name_ar LIMIT 20) g
    LEFT JOIN public.regions p ON p.id = g.parent_region_id;
  RETURN v_out;
END;
$fn$;
REVOKE ALL ON FUNCTION public.admin_search_pricing_regions(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_search_pricing_regions(text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_search_pricing_merchants(p_query text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_out jsonb;
BEGIN
  PERFORM public._delivery_pricing_admin_gate();
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name)
           ORDER BY m.name), '[]'::jsonb)
    INTO v_out
    FROM (SELECT id, name FROM public.merchants
           WHERE p_query IS NULL OR btrim(p_query) = ''
              OR name ILIKE '%' || btrim(p_query) || '%'
           ORDER BY name LIMIT 20) m;
  RETURN v_out;
END;
$fn$;
REVOKE ALL ON FUNCTION public.admin_search_pricing_merchants(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_search_pricing_merchants(text) TO authenticated, service_role;

-- The automatic rate: the food_delivery row of delivery_pricing. The RPC
-- pins minimum_fee to the 15 floor so estimate_delivery_fee (706 band
-- heritage, courier paths) agrees with the resolver.
CREATE OR REPLACE FUNCTION public.admin_set_delivery_auto_rate(p_base_fee numeric, p_per_km numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  PERFORM public._delivery_pricing_admin_gate();
  IF p_base_fee IS NULL OR p_base_fee < 0 OR p_base_fee > 500 THEN
    RAISE EXCEPTION 'invalid_base_fee: must be between 0 and 500 EGP';
  END IF;
  IF p_per_km IS NULL OR p_per_km < 0 OR p_per_km > 50 THEN
    RAISE EXCEPTION 'invalid_per_km: must be between 0 and 50 EGP';
  END IF;
  INSERT INTO public.delivery_pricing(service_type, base_fee, per_km, per_kg, minimum_fee, is_active)
  VALUES ('food_delivery', round(p_base_fee, 2), round(p_per_km, 2), 0, 15, true)
  ON CONFLICT (service_type) DO UPDATE
    SET base_fee = EXCLUDED.base_fee, per_km = EXCLUDED.per_km,
        minimum_fee = 15, is_active = true, updated_at = now();
  PERFORM public.write_audit('DELIVERY_AUTO_RATE_SET', 'delivery_pricing', 'food_delivery',
    jsonb_build_object('base_fee', round(p_base_fee, 2), 'per_km', round(p_per_km, 2),
                       'actor', auth.uid()::text));
  RETURN jsonb_build_object('ok', true, 'base_fee', round(p_base_fee, 2),
                            'per_km', round(p_per_km, 2), 'minimum_fee', 15);
END;
$fn$;
REVOKE ALL ON FUNCTION public.admin_set_delivery_auto_rate(numeric, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_delivery_auto_rate(numeric, numeric) TO authenticated, service_role;

-- The food_delivery row is the google_auto charge source, but the 356
-- table policy ("delivery_pricing admin manage", FOR ALL to any
-- country admin) lets that row be written directly over PostgREST,
-- bypassing the deliberate SETTINGS_EDIT grant, the RPC's 15 pin and
-- the audit row (security F1, 2026-12-15). This guard applies the
-- RPC gate to client writes of this row only, in the 706
-- guard_delivery_pricing shape: server writes (auth.uid() IS NULL:
-- migrations, jobs, service role) pass, and other service_type rows
-- keep their existing editing path untouched.
CREATE OR REPLACE FUNCTION public.guard_delivery_pricing_food_row()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  IF auth.uid() IS NULL THEN
    IF TG_OP = 'DELETE' THEN
      RETURN OLD;
    END IF;
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.service_type = 'food_delivery' THEN
      PERFORM public._delivery_pricing_admin_gate();
    END IF;
    RETURN NEW;
  ELSIF TG_OP = 'UPDATE' THEN
    IF NEW.service_type = 'food_delivery'
       OR OLD.service_type = 'food_delivery' THEN
      PERFORM public._delivery_pricing_admin_gate();
    END IF;
    RETURN NEW;
  ELSE
    IF OLD.service_type = 'food_delivery' THEN
      PERFORM public._delivery_pricing_admin_gate();
    END IF;
    RETURN OLD;
  END IF;
END;
$fn$;
REVOKE ALL ON FUNCTION public.guard_delivery_pricing_food_row() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_guard_delivery_pricing_food_row ON public.delivery_pricing;
CREATE TRIGGER trg_guard_delivery_pricing_food_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.delivery_pricing
  FOR EACH ROW EXECUTE FUNCTION public.guard_delivery_pricing_food_row();

-- ─── 3. the resolver ─────────────────────────────────────────────────────
-- Manual scoped resolution: shop rule > deepest region rule on the
-- destination chain > admin default. Region scopes key on the delivery
-- destination (documented lane decision). Every result is raised to the
-- 15 minimum; a missing default raises through platform_delivery_fee().
CREATE OR REPLACE FUNCTION public._delivery_scoped_fee(
  p_merchant_id uuid, p_lat double precision, p_lng double precision)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_amount numeric;
  v_start uuid;
BEGIN
  SELECT r.amount INTO v_amount
    FROM public.delivery_pricing_rules r
   WHERE r.scope_type = 'shop' AND r.merchant_id = p_merchant_id AND r.is_active;
  IF v_amount IS NOT NULL THEN
    RETURN GREATEST(15, v_amount);
  END IF;

  IF p_lat IS NOT NULL AND p_lng IS NOT NULL THEN
    -- Pricing keys on containment: the deepest boundary the destination
    -- is actually in, then up its parent chain. geo_region_for_point
    -- is not used here: it snaps a point in a governorate gap to the
    -- nearest markaz and then the nearest village (region naming for
    -- assignment), which would price a destination outside that markaz
    -- at the markaz rule. A destination in no boundary takes the
    -- default, never a nearest-region price.
    SELECT b.region_id INTO v_start
      FROM public.geo_admin_boundaries b
     WHERE ST_Contains(b.geometry, ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326))
     ORDER BY b.level DESC, ST_Area(b.geometry) ASC, b.region_id
     LIMIT 1;
    IF v_start IS NOT NULL THEN
        WITH RECURSIVE chain(id, depth) AS (
          SELECT v_start, 0
          UNION ALL
          SELECT r.parent_region_id, c.depth + 1
            FROM chain c JOIN public.regions r ON r.id = c.id
           WHERE r.parent_region_id IS NOT NULL AND c.depth < 10
        )
        SELECT ru.amount INTO v_amount
          FROM chain c
          JOIN public.delivery_pricing_rules ru
            ON ru.scope_type = 'region' AND ru.region_id = c.id AND ru.is_active
         ORDER BY c.depth ASC
         LIMIT 1;
        IF v_amount IS NOT NULL THEN
          RETURN GREATEST(15, v_amount);
        END IF;
    END IF;
  END IF;

  RETURN GREATEST(15, public.platform_delivery_fee());
END;
$fn$;
REVOKE ALL ON FUNCTION public._delivery_scoped_fee(uuid, double precision, double precision) FROM PUBLIC, anon, authenticated;

-- The automatic formula, one place: round(GREATEST(15, minimum_fee,
-- base_fee + per_km * km)) on the food_delivery pricing row - the
-- final automatic fee rounds to the nearest whole pound (Decision
-- Team 2026-12-12). Raises PRICING_UNAVAILABLE when the row is
-- missing or inactive.
CREATE OR REPLACE FUNCTION public._delivery_auto_fee(p_km numeric)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_base numeric;
  v_per_km numeric;
  v_min numeric;
BEGIN
  SELECT dp.base_fee, dp.per_km, dp.minimum_fee INTO v_base, v_per_km, v_min
    FROM public.delivery_pricing dp
   WHERE dp.service_type = 'food_delivery' AND dp.is_active;
  IF v_base IS NULL THEN
    RAISE EXCEPTION 'PRICING_UNAVAILABLE: the food_delivery pricing row is missing or inactive'
      USING ERRCODE = 'P0001';
  END IF;
  RETURN round(GREATEST(15, COALESCE(v_min, 15), v_base + v_per_km * GREATEST(p_km, 0)));
END;
$fn$;
REVOKE ALL ON FUNCTION public._delivery_auto_fee(numeric) FROM PUBLIC, anon, authenticated;

-- ─── 3b. the server-fetched road distance (google_auto) ──────────────────
-- Decision Team 2026-12-12: the road distance is fetched by the server
-- itself (shop coordinates to destination); a client-sent distance is
-- never read. _google_road_km returns the Google road distance or
-- NULL - it never raises: every failure is written to
-- delivery_distance_failures and the caller prices on the straight
-- line, so an external outage never blocks a placed order.
--
-- pg_net is created here if absent. The extension comment is the
-- rollback flag: rollback drops pg_net only when this migration
-- created it (comment present), never when it pre-existed.
DO $pgnet1383$
DECLARE
  v_existed boolean := EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_net');
  v_tbl text;
  v_grantee text;
  v_col record;
BEGIN
  CREATE EXTENSION IF NOT EXISTS pg_net;
  IF NOT v_existed THEN
    COMMENT ON EXTENSION pg_net IS '1383: created by migration 1383; rollback may drop it';
  END IF;
  -- The queued Distance Matrix URL carries the Vault key in its query
  -- string, so the pg_net queue and response tables must not be
  -- client-readable. The stock install grants them wider than this
  -- migration can accept (proven by the postcheck below on the CI
  -- stack: a plain REVOKE from PUBLIC/anon/authenticated did not
  -- close it, so the grant rides on another grantee or a column
  -- ACL); close the read path by revoking from every grantee the
  -- ACLs actually name, table- and column-level, owner excepted.
  -- Only definer functions owned by postgres read these tables, so
  -- the revoke costs nothing. Rollback deliberately does not
  -- re-grant: no key-bearing request exists before 1383, and
  -- re-opening the read would only restore the exposure.
  --
  -- Where pg_net pre-exists owned by supabase_admin, the applier
  -- (postgres, not owner, no grant option, not superuser) cannot
  -- revoke at all: the REVOKE warns and changes nothing (the 470 /
  -- 864 precedent on supabase_admin-owned relations). There the
  -- closure is behavioural and the postcheck below proves it: the
  -- net schema is absent from PostgREST's exposed schemas, so no
  -- client channel can route a query to these tables, and only
  -- definer functions touch them. Where this migration creates
  -- pg_net itself, the revoke lands and the privilege itself is
  -- gone; the postcheck accepts either proof and refuses neither.
  FOR v_tbl IN SELECT unnest(ARRAY['net._http_response', 'net.http_request_queue']) LOOP
    IF to_regclass(v_tbl) IS NULL THEN
      CONTINUE;
    END IF;
    FOR v_grantee IN
      SELECT DISTINCT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END
      FROM pg_class c, aclexplode(c.relacl) a
      WHERE c.oid = to_regclass(v_tbl) AND a.grantee <> c.relowner
      UNION
      SELECT DISTINCT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END
      FROM pg_attribute at, aclexplode(at.attacl) a
      WHERE at.attrelid = to_regclass(v_tbl) AND at.attnum > 0 AND at.attacl IS NOT NULL
        AND a.grantee <> (SELECT relowner FROM pg_class WHERE oid = to_regclass(v_tbl))
    LOOP
      -- PUBLIC is a keyword in REVOKE, not a quotable role name.
      EXECUTE format('REVOKE ALL ON TABLE %s FROM %s', v_tbl,
        CASE WHEN v_grantee = 'PUBLIC' THEN 'PUBLIC' ELSE quote_ident(v_grantee) END);
    END LOOP;
    -- Column-level grants survive a table-level revoke; clear them too.
    FOR v_col IN
      SELECT at.attname, CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END AS grantee
      FROM pg_attribute at, aclexplode(at.attacl) a
      WHERE at.attrelid = to_regclass(v_tbl) AND at.attnum > 0 AND at.attacl IS NOT NULL
        AND a.grantee <> (SELECT relowner FROM pg_class WHERE oid = to_regclass(v_tbl))
    LOOP
      EXECUTE format('REVOKE ALL (%I) ON TABLE %s FROM %s', v_col.attname, v_tbl,
        CASE WHEN v_col.grantee = 'PUBLIC' THEN 'PUBLIC' ELSE quote_ident(v_col.grantee) END);
    END LOOP;
  END LOOP;
END
$pgnet1383$;

-- Road-distance cache, keyed on coordinates rounded to 5 decimals
-- (~1 m). Locked from clients: RLS on with no policy and no client
-- grant; only definer functions (and service_role for operations)
-- touch it. A row with road_km NULL and pending_request_id set is an
-- in-flight pg_net request: pg_net queue rows become visible to its
-- worker only after the calling transaction commits, so a synchronous
-- wait inside checkout can time out even when Google answers a moment
-- later; the pending id lets the next call for the same route recover
-- that completed response into the cache instead of asking again.
CREATE TABLE IF NOT EXISTS public.delivery_distance_cache (
  shop_lat numeric(9,5) NOT NULL,
  shop_lng numeric(9,5) NOT NULL,
  dest_lat numeric(9,5) NOT NULL,
  dest_lng numeric(9,5) NOT NULL,
  road_km numeric(10,3) CHECK (road_km IS NULL OR road_km >= 0),
  source text NOT NULL DEFAULT 'google',
  pending_request_id bigint,
  fetched_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (shop_lat, shop_lng, dest_lat, dest_lng)
);
COMMENT ON TABLE public.delivery_distance_cache IS
  '1383: server-fetched Google road distances, keyed on coordinates rounded to 5 decimals, fresh for 24h. Definer-only (RLS deny, no client grant). road_km NULL with pending_request_id = an in-flight pg_net request whose response a later call recovers.';
ALTER TABLE public.delivery_distance_cache ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.delivery_distance_cache FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.delivery_distance_cache TO service_role;

-- Every Google failure and every out-of-window server distance lands
-- here (reason: NO_KEY, VAULT_ERROR, HTTP_ERROR, HTTP_TIMEOUT,
-- BAD_RESPONSE, ZERO_RESULTS, OUT_OF_WINDOW, TEST_SEAM_INVALID,
-- FETCH_ERROR). The detail never carries the API key or the request
-- URL. Locked from clients like the cache.
CREATE TABLE IF NOT EXISTS public.delivery_distance_failures (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  shop_lat double precision,
  shop_lng double precision,
  dest_lat double precision,
  dest_lng double precision,
  haversine_km numeric,
  road_km numeric,
  reason text NOT NULL,
  detail text,
  created_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.delivery_distance_failures IS
  '1383: log of Google road-distance failures (NO_KEY, VAULT_ERROR, HTTP_ERROR, HTTP_TIMEOUT, BAD_RESPONSE, ZERO_RESULTS, FETCH_ERROR, TEST_SEAM_INVALID) and safety-window rejections (OUT_OF_WINDOW). Definer-only; detail never carries the API key.';
ALTER TABLE public.delivery_distance_failures ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.delivery_distance_failures FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.delivery_distance_failures TO service_role;

-- The failure log must never break pricing: a logging fault is
-- swallowed here and pricing continues on the straight line (the
-- outage behavior the Decision Team chose); the pricing path itself
-- still fails loud on missing configuration.
CREATE OR REPLACE FUNCTION public._delivery_distance_log_failure(
  p_shop_lat double precision, p_shop_lng double precision,
  p_dest_lat double precision, p_dest_lng double precision,
  p_haversine_km numeric, p_road_km numeric, p_reason text, p_detail text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  INSERT INTO public.delivery_distance_failures(
    shop_lat, shop_lng, dest_lat, dest_lng, haversine_km, road_km, reason, detail)
  VALUES (p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng,
          p_haversine_km, p_road_km, p_reason, left(p_detail, 500));
EXCEPTION WHEN OTHERS THEN
  NULL;
END;
$fn$;
REVOKE ALL ON FUNCTION public._delivery_distance_log_failure(double precision, double precision, double precision, double precision, numeric, numeric, text, text) FROM PUBLIC, anon, authenticated;

-- The Google road distance for one route, with its settlement state.
-- Returns (road_km, state): state 'road' = road_km is the settled
-- server distance; 'pending' = a fetch is in flight (or the fetch
-- budget is spent) and road_km is NULL, so the caller prices on the
-- straight line for now and the distance settles on a later call;
-- 'unavailable' = a definitive failure (no key, ZERO_RESULTS,
-- unusable response) and road_km is NULL for good until the
-- negative cache expires. Order: test seam, fresh cache (24h),
-- fresh negative cache (15 min), pending-response recovery, then a
-- live Distance Matrix call via pg_net (key from Vault). With
-- p_wait the live call polls up to ~3s (the charge path, when no
-- quote protects the order); without it the call enqueues and
-- returns 'pending' at once, so the preview path never sleeps
-- inside its transaction holding a connection (security HOLD
-- 2026-12-12 F2). With p_allow_fetch false no new fetch is started
-- (the per-user fetch budget is spent) and the state is 'pending'.
-- Every failure is logged; nothing raises.
CREATE OR REPLACE FUNCTION public._google_road_km_state(
  p_shop_lat double precision, p_shop_lng double precision,
  p_dest_lat double precision, p_dest_lng double precision,
  p_wait boolean, p_allow_fetch boolean)
 RETURNS TABLE(road_km numeric, state text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_seam text;
  v_road numeric;
  v_slat numeric(9,5) := round(p_shop_lat::numeric, 5);
  v_slng numeric(9,5) := round(p_shop_lng::numeric, 5);
  v_dlat numeric(9,5) := round(p_dest_lat::numeric, 5);
  v_dlng numeric(9,5) := round(p_dest_lng::numeric, 5);
  v_pending bigint;
  v_pending_at timestamptz;
  v_source text;
  v_key text;
  v_url text;
  v_req bigint;
  v_status int;
  v_content text;
  v_timed_out boolean;
  v_err text;
  v_json jsonb;
  v_elem jsonb;
  v_meters numeric;
  v_tries int;
  v_reason text;
BEGIN
  -- (a) Test seam: honored only for postgres/service_role sessions.
  -- Merchant and customer sessions run as authenticated (PostgREST
  -- authenticator), so no client session can reach this branch; the
  -- seam exists so CI can drive checkout pricing without a live key.
  -- Seam values are never cached as Google rows. Forms:
  --   '<km>'        settled road distance, returned at once;
  --   'pending:<km>' cold route: the first call leaves the route
  --                  pending (straight-line pricing, fetch in
  --                  flight), the next call recovers <km> as the
  --                  landed response - the quote-then-charge
  --                  pending-recovery path, driven deterministically;
  --   'zero'         a definitive ZERO_RESULTS: the first call
  --                  writes the negative cache and logs, later
  --                  calls short-circuit on it without logging again.
  IF session_user IN ('postgres', 'service_role') THEN
    v_seam := current_setting('app.test_road_km', true);
    IF v_seam IS NOT NULL AND btrim(v_seam) <> '' THEN
      v_seam := btrim(v_seam);
      IF v_seam = 'zero' THEN
        SELECT c.source, c.fetched_at INTO v_source, v_pending_at
          FROM public.delivery_distance_cache c
         WHERE c.shop_lat = v_slat AND c.shop_lng = v_slng
           AND c.dest_lat = v_dlat AND c.dest_lng = v_dlng;
        IF v_source LIKE 'negative:%'
           AND v_pending_at > now() - interval '15 minutes' THEN
          RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
          RETURN;
        END IF;
        INSERT INTO public.delivery_distance_cache(
          shop_lat, shop_lng, dest_lat, dest_lng, road_km, source, pending_request_id, fetched_at)
        VALUES (v_slat, v_slng, v_dlat, v_dlng, NULL, 'negative:ZERO_RESULTS', NULL, now())
        ON CONFLICT (shop_lat, shop_lng, dest_lat, dest_lng)
        DO UPDATE SET road_km = NULL, source = 'negative:ZERO_RESULTS',
                      pending_request_id = NULL, fetched_at = now();
        PERFORM public._delivery_distance_log_failure(
          p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
          'ZERO_RESULTS', 'no driving route for this pair (test seam)');
        RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
        RETURN;
      END IF;
      IF v_seam LIKE 'pending:%' THEN
        BEGIN
          v_road := substring(v_seam FROM 9)::numeric;
        EXCEPTION WHEN OTHERS THEN
          PERFORM public._delivery_distance_log_failure(
            p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
            'TEST_SEAM_INVALID', 'app.test_road_km pending value is not numeric');
          RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
          RETURN;
        END;
        IF v_road < 0 THEN
          PERFORM public._delivery_distance_log_failure(
            p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, v_road,
            'TEST_SEAM_INVALID', 'app.test_road_km pending value is negative');
          RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
          RETURN;
        END IF;
        SELECT c.source, c.road_km INTO v_source, v_meters
          FROM public.delivery_distance_cache c
         WHERE c.shop_lat = v_slat AND c.shop_lng = v_slng
           AND c.dest_lat = v_dlat AND c.dest_lng = v_dlng;
        IF v_source = 'google' AND v_meters = v_road THEN
          -- This route already recovered this distance: settled.
          RETURN QUERY SELECT v_road, 'road'::text;
          RETURN;
        END IF;
        IF v_source = 'test_recovered' THEN
          UPDATE public.delivery_distance_cache
             SET source = 'google', pending_request_id = NULL, fetched_at = now()
           WHERE shop_lat = v_slat AND shop_lng = v_slng
             AND dest_lat = v_dlat AND dest_lng = v_dlng;
          RETURN QUERY SELECT v_road, 'road'::text;
          RETURN;
        END IF;
        INSERT INTO public.delivery_distance_cache(
          shop_lat, shop_lng, dest_lat, dest_lng, road_km, source, pending_request_id, fetched_at)
        VALUES (v_slat, v_slng, v_dlat, v_dlng, v_road, 'test_recovered', -1, now())
        ON CONFLICT (shop_lat, shop_lng, dest_lat, dest_lng)
        DO UPDATE SET road_km = EXCLUDED.road_km, source = 'test_recovered',
                      pending_request_id = -1, fetched_at = now();
        RETURN QUERY SELECT NULL::numeric, 'pending'::text;
        RETURN;
      END IF;
      BEGIN
        v_road := v_seam::numeric;
      EXCEPTION WHEN OTHERS THEN
        PERFORM public._delivery_distance_log_failure(
          p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
          'TEST_SEAM_INVALID', 'app.test_road_km is not numeric');
        RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
        RETURN;
      END;
      IF v_road < 0 THEN
        PERFORM public._delivery_distance_log_failure(
          p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, v_road,
          'TEST_SEAM_INVALID', 'app.test_road_km is negative');
        RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
        RETURN;
      END IF;
      RETURN QUERY SELECT v_road, 'road'::text;
      RETURN;
    END IF;
  END IF;

  -- (b) Fresh cache (< 24h), then fresh negative cache (< 15 min):
  -- a definitive failure is not re-fetched on every preview.
  SELECT c.road_km, c.pending_request_id, c.fetched_at, c.source
    INTO v_road, v_pending, v_pending_at, v_source
    FROM public.delivery_distance_cache c
   WHERE c.shop_lat = v_slat AND c.shop_lng = v_slng
     AND c.dest_lat = v_dlat AND c.dest_lng = v_dlng;
  IF v_road IS NOT NULL AND v_source IN ('google', 'test_recovered')
     AND v_pending_at > now() - interval '24 hours' THEN
    RETURN QUERY SELECT v_road, 'road'::text;
    RETURN;
  END IF;
  IF v_source LIKE 'negative:%'
     AND v_pending_at > now() - interval '15 minutes' THEN
    RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
    RETURN;
  END IF;

  -- (b2) Recover a completed response for an earlier in-flight
  -- request on this route (the pg_net worker saw the queue row only
  -- after that call's transaction committed).
  IF v_pending IS NOT NULL AND v_pending > 0 THEN
    SELECT r.status_code, r.content, r.timed_out, r.error_msg
      INTO v_status, v_content, v_timed_out, v_err
      FROM net._http_response r WHERE r.id = v_pending;
    IF FOUND THEN
      v_meters := NULL;
      v_reason := NULL;
      IF NOT COALESCE(v_timed_out, false) AND v_status = 200 THEN
        BEGIN
          v_json := v_content::jsonb;
          v_elem := v_json -> 'rows' -> 0 -> 'elements' -> 0;
          IF v_json ->> 'status' = 'OK' AND v_elem ->> 'status' = 'OK' THEN
            v_meters := (v_elem -> 'distance' ->> 'value')::numeric;
          ELSIF v_elem ->> 'status' = 'ZERO_RESULTS' THEN
            v_reason := 'ZERO_RESULTS';
          ELSE
            v_reason := 'BAD_RESPONSE';
          END IF;
        EXCEPTION WHEN OTHERS THEN
          v_meters := NULL;
          v_reason := 'BAD_RESPONSE';
        END;
      ELSIF COALESCE(v_timed_out, false) THEN
        v_reason := 'HTTP_TIMEOUT';
      ELSE
        v_reason := 'HTTP_ERROR';
      END IF;
      IF v_meters IS NOT NULL THEN
        v_road := v_meters / 1000;
        UPDATE public.delivery_distance_cache
           SET road_km = v_road, source = 'google',
               pending_request_id = NULL, fetched_at = now()
         WHERE shop_lat = v_slat AND shop_lng = v_slng
           AND dest_lat = v_dlat AND dest_lng = v_dlng;
        RETURN QUERY SELECT v_road, 'road'::text;
        RETURN;
      END IF;
      PERFORM public._delivery_distance_log_failure(
        p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
        v_reason,
        'recovered pending response unusable, status ' || COALESCE(v_status::text, 'none'));
      UPDATE public.delivery_distance_cache
         SET road_km = NULL, source = 'negative:' || v_reason,
             pending_request_id = NULL, fetched_at = now()
       WHERE shop_lat = v_slat AND shop_lng = v_slng
         AND dest_lat = v_dlat AND dest_lng = v_dlng;
      RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
      RETURN;
    ELSIF v_pending_at > now() - interval '60 seconds' THEN
      -- A request for this route is still in flight; do not duplicate
      -- it. This call prices on the straight line for now.
      RETURN QUERY SELECT NULL::numeric, 'pending'::text;
      RETURN;
    ELSE
      -- Stale pending request (worker never answered): fall through
      -- and ask again.
      v_pending := NULL;
    END IF;
  END IF;

  -- (c) The server key, from Vault only. Any vault fault (schema or
  -- secret missing) returns unavailable; the key itself is never logged.
  BEGIN
    EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1'
      INTO v_key USING 'google_maps_server_key';
  EXCEPTION WHEN OTHERS THEN
    PERFORM public._delivery_distance_log_failure(
      p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
      'VAULT_ERROR', 'vault.decrypted_secrets unreadable');
    RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
    RETURN;
  END;
  IF v_key IS NULL OR btrim(v_key) = '' THEN
    PERFORM public._delivery_distance_log_failure(
      p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
      'NO_KEY', 'google_maps_server_key is not set in Vault');
    RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
    RETURN;
  END IF;

  -- (d) Live Distance Matrix call via pg_net. The fetch budget
  -- (p_allow_fetch) is spent: no new request, the distance stays
  -- pending and the quote ceiling protects the charge.
  IF NOT p_allow_fetch THEN
    RETURN QUERY SELECT NULL::numeric, 'pending'::text;
    RETURN;
  END IF;
  v_url := 'https://maps.googleapis.com/maps/api/distancematrix/json?origins='
        || p_shop_lat::text || ',' || p_shop_lng::text
        || '&destinations=' || p_dest_lat::text || ',' || p_dest_lng::text
        || '&mode=driving&key=' || v_key;
  BEGIN
    v_req := net.http_get(v_url, '{}'::jsonb, '{}'::jsonb, 3000);
  EXCEPTION WHEN OTHERS THEN
    PERFORM public._delivery_distance_log_failure(
      p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
      'FETCH_ERROR', 'net.http_get refused the request');
    RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
    RETURN;
  END;
  INSERT INTO public.delivery_distance_cache(
    shop_lat, shop_lng, dest_lat, dest_lng, road_km, source, pending_request_id, fetched_at)
  VALUES (v_slat, v_slng, v_dlat, v_dlng, NULL, 'google', v_req, now())
  ON CONFLICT (shop_lat, shop_lng, dest_lat, dest_lng)
  DO UPDATE SET road_km = NULL, source = 'google',
                pending_request_id = EXCLUDED.pending_request_id, fetched_at = now();

  IF NOT p_wait THEN
    -- Preview path: the worker sees the queue row at commit; the
    -- response is recovered by the next call (b2). No sleep here.
    RETURN QUERY SELECT NULL::numeric, 'pending'::text;
    RETURN;
  END IF;

  v_status := NULL;
  FOR v_tries IN 1 .. 30 LOOP
    SELECT r.status_code, r.content, r.timed_out, r.error_msg
      INTO v_status, v_content, v_timed_out, v_err
      FROM net._http_response r WHERE r.id = v_req;
    EXIT WHEN FOUND;
    PERFORM pg_sleep(0.1);
  END LOOP;
  IF v_status IS NULL AND v_content IS NULL AND v_err IS NULL THEN
    -- No response inside the budget. Inside a checkout transaction
    -- the worker cannot see the queue row until commit, so this is
    -- the expected transactional path: the pending id stays cached
    -- and a later call recovers the response (b2). Logged so the
    -- straight-line pricing that follows is never silent.
    PERFORM public._delivery_distance_log_failure(
      p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
      'HTTP_TIMEOUT', 'no pg_net response within ~3s; response pending recovery');
    RETURN QUERY SELECT NULL::numeric, 'pending'::text;
    RETURN;
  END IF;
  IF COALESCE(v_timed_out, false) THEN
    PERFORM public._delivery_distance_log_failure(
      p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
      'HTTP_TIMEOUT', 'pg_net reported a timeout');
    UPDATE public.delivery_distance_cache
       SET road_km = NULL, source = 'negative:HTTP_TIMEOUT',
           pending_request_id = NULL, fetched_at = now()
     WHERE shop_lat = v_slat AND shop_lng = v_slng
       AND dest_lat = v_dlat AND dest_lng = v_dlng;
    RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
    RETURN;
  END IF;
  IF v_status IS DISTINCT FROM 200 THEN
    PERFORM public._delivery_distance_log_failure(
      p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
      'HTTP_ERROR', 'Distance Matrix HTTP ' || COALESCE(v_status::text, 'none')
                    || COALESCE(' ' || replace(left(v_err, 200), v_key, '***'), ''));
    UPDATE public.delivery_distance_cache
       SET road_km = NULL, source = 'negative:HTTP_ERROR',
           pending_request_id = NULL, fetched_at = now()
     WHERE shop_lat = v_slat AND shop_lng = v_slng
       AND dest_lat = v_dlat AND dest_lng = v_dlng;
    RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
    RETURN;
  END IF;
  BEGIN
    v_json := v_content::jsonb;
    v_elem := v_json -> 'rows' -> 0 -> 'elements' -> 0;
  EXCEPTION WHEN OTHERS THEN
    PERFORM public._delivery_distance_log_failure(
      p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
      'BAD_RESPONSE', 'Distance Matrix body is not JSON');
    UPDATE public.delivery_distance_cache
       SET road_km = NULL, source = 'negative:BAD_RESPONSE',
           pending_request_id = NULL, fetched_at = now()
     WHERE shop_lat = v_slat AND shop_lng = v_slng
       AND dest_lat = v_dlat AND dest_lng = v_dlng;
    RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
    RETURN;
  END;
  IF v_json ->> 'status' IS DISTINCT FROM 'OK' OR v_elem IS NULL THEN
    PERFORM public._delivery_distance_log_failure(
      p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
      'BAD_RESPONSE', 'Distance Matrix status ' || COALESCE(v_json ->> 'status', 'none'));
    UPDATE public.delivery_distance_cache
       SET road_km = NULL, source = 'negative:BAD_RESPONSE',
           pending_request_id = NULL, fetched_at = now()
     WHERE shop_lat = v_slat AND shop_lng = v_slng
       AND dest_lat = v_dlat AND dest_lng = v_dlng;
    RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
    RETURN;
  END IF;
  IF v_elem ->> 'status' = 'ZERO_RESULTS' THEN
    PERFORM public._delivery_distance_log_failure(
      p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
      'ZERO_RESULTS', 'no driving route for this pair');
    UPDATE public.delivery_distance_cache
       SET road_km = NULL, source = 'negative:ZERO_RESULTS',
           pending_request_id = NULL, fetched_at = now()
     WHERE shop_lat = v_slat AND shop_lng = v_slng
       AND dest_lat = v_dlat AND dest_lng = v_dlng;
    RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
    RETURN;
  END IF;
  IF v_elem ->> 'status' IS DISTINCT FROM 'OK'
     OR (v_elem -> 'distance' ->> 'value') IS NULL THEN
    PERFORM public._delivery_distance_log_failure(
      p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
      'BAD_RESPONSE', 'element status ' || COALESCE(v_elem ->> 'status', 'none'));
    UPDATE public.delivery_distance_cache
       SET road_km = NULL, source = 'negative:BAD_RESPONSE',
           pending_request_id = NULL, fetched_at = now()
     WHERE shop_lat = v_slat AND shop_lng = v_slng
       AND dest_lat = v_dlat AND dest_lng = v_dlng;
    RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
    RETURN;
  END IF;
  v_road := (v_elem -> 'distance' ->> 'value')::numeric / 1000;
  UPDATE public.delivery_distance_cache
     SET road_km = v_road, source = 'google',
         pending_request_id = NULL, fetched_at = now()
   WHERE shop_lat = v_slat AND shop_lng = v_slng
     AND dest_lat = v_dlat AND dest_lng = v_dlng;
  RETURN QUERY SELECT v_road, 'road'::text;
  RETURN;
EXCEPTION WHEN OTHERS THEN
  PERFORM public._delivery_distance_log_failure(
    p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, NULL, NULL,
    'FETCH_ERROR', 'unexpected fault in _google_road_km_state');
  RETURN QUERY SELECT NULL::numeric, 'unavailable'::text;
  RETURN;
END;
$fn$;
COMMENT ON FUNCTION public._google_road_km_state(double precision, double precision, double precision, double precision, boolean, boolean) IS
  '1383: the server-fetched Google road distance (km) for shop -> destination with its settlement state (road / pending / unavailable). Test seam app.test_road_km (postgres/service_role sessions only; forms: <km>, pending:<km>, zero), 24h cache, 15-minute negative cache, pending pg_net response recovery, then Distance Matrix via pg_net with the Vault key google_maps_server_key. p_wait polls up to ~3s (charge path); without it the fetch is enqueued and the state is pending at once (preview path never sleeps). p_allow_fetch false spends no fetch. Never raises; failures are logged in delivery_distance_failures.';
REVOKE ALL ON FUNCTION public._google_road_km_state(double precision, double precision, double precision, double precision, boolean, boolean) FROM PUBLIC, anon, authenticated;

-- The settled road distance or NULL, waiting for it: the charge-path
-- shape the rest of the migration already calls.
CREATE OR REPLACE FUNCTION public._google_road_km(
  p_shop_lat double precision, p_shop_lng double precision,
  p_dest_lat double precision, p_dest_lng double precision)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_road numeric;
BEGIN
  SELECT s.road_km INTO v_road
    FROM public._google_road_km_state(
      p_shop_lat, p_shop_lng, p_dest_lat, p_dest_lng, true, true) s;
  RETURN v_road;
END;
$fn$;
COMMENT ON FUNCTION public._google_road_km(double precision, double precision, double precision, double precision) IS
  '1383: the settled server road distance or NULL (waits for the fetch). Thin wrapper over _google_road_km_state; see its comment.';
REVOKE ALL ON FUNCTION public._google_road_km(double precision, double precision, double precision, double precision) FROM PUBLIC, anon, authenticated;

-- The automatic fee for one route with its settlement state: the
-- server road distance inside its safety window, else the straight
-- line. Window (Decision Team 2026-12-12): road >= haversine -
-- max(0.05 km, 1% of haversine) and road <= max(3 x haversine,
-- haversine + 2 km); haversine = 0 prices at the floored base
-- (km 0). is_final is false only while the road distance is still
-- pending: the fee shown is the straight-line fee and the distance
-- settles on a later call. A missing pricing row raises before any
-- fetch, so configuration faults stay loud and no Google call is
-- spent on them.
CREATE OR REPLACE FUNCTION public._delivery_auto_fee_state(
  p_merchant_id uuid, p_dest_lat double precision, p_dest_lng double precision,
  p_wait boolean, p_allow_fetch boolean)
 RETURNS TABLE(fee numeric, is_final boolean, source text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_mlat double precision;
  v_mlng double precision;
  v_h numeric;
  v_road numeric;
  v_state text;
  v_eps numeric;
BEGIN
  SELECT m.latitude, m.longitude INTO v_mlat, v_mlng
    FROM public.merchants m WHERE m.id = p_merchant_id;
  IF v_mlat IS NULL OR v_mlng IS NULL OR p_dest_lat IS NULL OR p_dest_lng IS NULL THEN
    RAISE EXCEPTION 'PRICING_UNAVAILABLE: automatic pricing needs shop and destination coordinates'
      USING ERRCODE = 'P0001';
  END IF;
  PERFORM public._delivery_auto_fee(0);
  v_h := public.haversine_km(v_mlat, v_mlng, p_dest_lat, p_dest_lng)::numeric;
  IF v_h <= 0 THEN
    RETURN QUERY SELECT public._delivery_auto_fee(0), true, 'base'::text;
    RETURN;
  END IF;
  SELECT s.road_km, s.state INTO v_road, v_state
    FROM public._google_road_km_state(v_mlat, v_mlng, p_dest_lat, p_dest_lng, p_wait, p_allow_fetch) s;
  IF v_state = 'pending' THEN
    RETURN QUERY SELECT public._delivery_auto_fee(v_h), false, 'straight'::text;
    RETURN;
  END IF;
  IF v_state IS DISTINCT FROM 'road' OR v_road IS NULL THEN
    -- _google_road_km_state already logged the specific failure.
    RETURN QUERY SELECT public._delivery_auto_fee(v_h), true, 'straight'::text;
    RETURN;
  END IF;
  v_eps := GREATEST(0.05, 0.01 * v_h);
  IF v_road < v_h - v_eps OR v_road > GREATEST(3 * v_h, v_h + 2) THEN
    PERFORM public._delivery_distance_log_failure(
      v_mlat, v_mlng, p_dest_lat, p_dest_lng, v_h, v_road,
      'OUT_OF_WINDOW',
      'server road distance outside [haversine - eps, max(3x haversine, haversine + 2)]');
    RETURN QUERY SELECT public._delivery_auto_fee(v_h), true, 'straight'::text;
    RETURN;
  END IF;
  RETURN QUERY SELECT public._delivery_auto_fee(v_road), true, 'road'::text;
  RETURN;
END;
$fn$;
REVOKE ALL ON FUNCTION public._delivery_auto_fee_state(uuid, double precision, double precision, boolean, boolean) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._delivery_auto_final_fee(
  p_merchant_id uuid, p_dest_lat double precision, p_dest_lng double precision)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_fee numeric;
BEGIN
  SELECT s.fee INTO v_fee
    FROM public._delivery_auto_fee_state(p_merchant_id, p_dest_lat, p_dest_lng, true, true) s;
  RETURN v_fee;
END;
$fn$;
REVOKE ALL ON FUNCTION public._delivery_auto_final_fee(uuid, double precision, double precision) FROM PUBLIC, anon, authenticated;

-- The resolver with settlement state. VOLATILE, not STABLE: the
-- google_auto arm fetches and caches the server road distance and
-- logs failures.
CREATE OR REPLACE FUNCTION public._resolve_delivery_fee_state(
  p_merchant_id uuid, p_dest_lat double precision, p_dest_lng double precision,
  p_wait boolean, p_allow_fetch boolean)
 RETURNS TABLE(fee numeric, is_final boolean, source text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_mode text;
BEGIN
  SELECT s.delivery_pricing_mode INTO v_mode
    FROM public.platform_settings s WHERE s.id = 'default';
  IF v_mode IS NULL THEN
    RAISE EXCEPTION 'DELIVERY_FEE_MISSING: platform_settings delivery pricing is not set'
      USING ERRCODE = 'P0001';
  END IF;
  IF v_mode = 'manual' THEN
    RETURN QUERY SELECT public._delivery_scoped_fee(p_merchant_id, p_dest_lat, p_dest_lng), true, 'scoped'::text;
    RETURN;
  END IF;
  RETURN QUERY SELECT s.fee, s.is_final, s.source
    FROM public._delivery_auto_fee_state(p_merchant_id, p_dest_lat, p_dest_lng, p_wait, p_allow_fetch) s;
  RETURN;
END;
$fn$;
REVOKE ALL ON FUNCTION public._resolve_delivery_fee_state(uuid, double precision, double precision, boolean, boolean) FROM PUBLIC, anon, authenticated;

-- The one resolver every server charge path reads. Not
-- client-executable: a direct authenticated preview could spend
-- Google quota and hold connections (security HOLD 2026-12-12 F2);
-- clients preview through quote_delivery_fee, which is bounded.
CREATE OR REPLACE FUNCTION public.resolve_delivery_fee(
  p_merchant_id uuid, p_dest_lat double precision, p_dest_lng double precision)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_fee numeric;
BEGIN
  SELECT s.fee INTO v_fee
    FROM public._resolve_delivery_fee_state(p_merchant_id, p_dest_lat, p_dest_lng, true, true) s;
  RETURN v_fee;
END;
$fn$;
COMMENT ON FUNCTION public.resolve_delivery_fee(uuid, double precision, double precision) IS
  '1383: the one delivery-fee resolver. Manual: shop rule > deepest destination region rule > admin default. Automatic: round(GREATEST(15, minimum_fee, base_fee + per_km * km)) on the server-fetched Google road distance inside its safety window, else the straight line (failure logged). Minimum 15 in both modes; missing configuration raises, never zero. Server-side only: clients quote through quote_delivery_fee.';
REVOKE ALL ON FUNCTION public.resolve_delivery_fee(uuid, double precision, double precision) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.resolve_delivery_fee(uuid, double precision, double precision) TO service_role;

-- ─── 3c. checkout quotes: the confirmed fee is the ceiling ──────────────
-- A quote is the fee the customer confirmed, stored server-side for
-- 10 minutes and bound to the customer, the merchant and the
-- destination (coordinates rounded to 5 decimals, the cache key).
-- create_order charges through _delivery_charge_fee, which claims
-- the live quote and charges the lesser of the freshly resolved
-- fee and the quoted fee: the charged fee can never exceed the
-- confirmed fee, even when the road response lands between quote
-- and order (security HOLD 2026-12-12 F1). Locked from clients
-- like the distance cache; only definer functions touch it.
CREATE TABLE IF NOT EXISTS public.delivery_fee_quotes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id),
  dest_lat numeric(9,5) NOT NULL,
  dest_lng numeric(9,5) NOT NULL,
  fee numeric NOT NULL CHECK (fee >= 15),
  mode text NOT NULL,
  distance_source text NOT NULL,
  is_final boolean NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz
);
CREATE INDEX IF NOT EXISTS delivery_fee_quotes_lookup_idx
  ON public.delivery_fee_quotes(user_id, merchant_id, dest_lat, dest_lng, created_at DESC);
COMMENT ON TABLE public.delivery_fee_quotes IS
  '1383: checkout delivery-fee quotes. quote_delivery_fee stores the fee the customer is about to confirm (10-minute life); _delivery_charge_fee claims it at create_order and never charges above it. Definer-only (RLS deny, no client grant).';
ALTER TABLE public.delivery_fee_quotes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.delivery_fee_quotes FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.delivery_fee_quotes TO service_role;

-- The bounded preview: resolves the fee without sleeping inside
-- the transaction (a cold route enqueues the Google fetch and
-- reports is_final = false; the client re-quotes until the
-- distance settles), stores the quote, and rate-limits per user
-- (60 quotes and 20 cold fetches per 5 minutes) so preview abuse
-- cannot spend Google quota or exhaust connections.
CREATE OR REPLACE FUNCTION public.quote_delivery_fee(
  p_merchant_id uuid, p_dest_lat double precision, p_dest_lng double precision)
 RETURNS TABLE(quote_id uuid, fee numeric, is_final boolean, expires_at timestamptz)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_uid uuid := auth.uid();
  v_fee numeric;
  v_final boolean;
  v_source text;
  v_mode text;
  v_recent int;
  v_pending_recent int;
  v_allow_fetch boolean;
  v_id uuid;
  v_exp timestamptz;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'insufficient_privilege: sign-in required to quote a delivery fee'
      USING ERRCODE = '42501';
  END IF;
  IF p_dest_lat IS NULL OR p_dest_lng IS NULL
     OR p_dest_lat < -90 OR p_dest_lat > 90
     OR p_dest_lng < -180 OR p_dest_lng > 180 THEN
    RAISE EXCEPTION 'DELIVERY_QUOTE_INVALID_COORDS: destination coordinates are missing or out of range'
      USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = p_merchant_id) THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND: %', p_merchant_id USING ERRCODE = 'P0001';
  END IF;
  SELECT count(*) INTO v_recent
    FROM public.delivery_fee_quotes q
   WHERE q.user_id = v_uid AND q.created_at > now() - interval '5 minutes';
  IF v_recent >= 60 THEN
    RAISE EXCEPTION 'DELIVERY_QUOTE_RATE_LIMITED: too many delivery-fee quotes; retry shortly'
      USING ERRCODE = 'P0001';
  END IF;
  SELECT count(*) INTO v_pending_recent
    FROM public.delivery_fee_quotes q
   WHERE q.user_id = v_uid AND q.distance_source = 'pending'
     AND q.created_at > now() - interval '5 minutes';
  v_allow_fetch := v_pending_recent < 20;
  SELECT s.fee, s.is_final, s.source INTO v_fee, v_final, v_source
    FROM public._resolve_delivery_fee_state(p_merchant_id, p_dest_lat, p_dest_lng, false, v_allow_fetch) s;
  SELECT s.delivery_pricing_mode INTO v_mode
    FROM public.platform_settings s WHERE s.id = 'default';
  v_exp := now() + interval '10 minutes';
  INSERT INTO public.delivery_fee_quotes(
    user_id, merchant_id, dest_lat, dest_lng, fee, mode, distance_source, is_final, expires_at)
  VALUES (v_uid, p_merchant_id, round(p_dest_lat::numeric, 5), round(p_dest_lng::numeric, 5),
          v_fee, v_mode, CASE WHEN v_final THEN v_source ELSE 'pending' END, v_final, v_exp)
  RETURNING id INTO v_id;
  DELETE FROM public.delivery_fee_quotes
   WHERE user_id = v_uid AND delivery_fee_quotes.expires_at < now() - interval '1 day';
  RETURN QUERY SELECT v_id, v_fee, v_final, v_exp;
  RETURN;
END;
$fn$;
COMMENT ON FUNCTION public.quote_delivery_fee(uuid, double precision, double precision) IS
  '1383: the checkout delivery-fee quote. Resolves the fee without sleeping for Google (a cold route reports is_final = false and the client re-quotes), stores it for 10 minutes bound to customer + merchant + destination, and rate-limits per user (60 quotes / 20 cold fetches per 5 minutes). create_order never charges above a live quote.';
REVOKE ALL ON FUNCTION public.quote_delivery_fee(uuid, double precision, double precision) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.quote_delivery_fee(uuid, double precision, double precision) TO authenticated, service_role;

-- The charge: the resolved fee, capped at the customer's confirmed
-- quote. The quote claim is one atomic UPDATE, so two concurrent
-- checkouts cannot both spend the same quote; a failed order rolls
-- the claim back with its transaction. With a live quote the
-- resolver runs without waiting (recovery and cache only - the
-- ceiling already protects the customer); without one it waits for
-- the settled distance, so an unquoted order still stores the
-- final fee.
CREATE OR REPLACE FUNCTION public._delivery_charge_fee(
  p_merchant_id uuid, p_dest_lat double precision, p_dest_lng double precision)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_uid uuid := auth.uid();
  v_qfee numeric;
  v_fee numeric;
BEGIN
  IF v_uid IS NOT NULL THEN
    UPDATE public.delivery_fee_quotes q
       SET consumed_at = now()
     WHERE q.id = (SELECT q2.id
                     FROM public.delivery_fee_quotes q2
                    WHERE q2.user_id = v_uid
                      AND q2.merchant_id = p_merchant_id
                      AND q2.dest_lat = round(p_dest_lat::numeric, 5)
                      AND q2.dest_lng = round(p_dest_lng::numeric, 5)
                      AND q2.consumed_at IS NULL
                      AND q2.expires_at > now()
                    ORDER BY q2.created_at DESC
                    LIMIT 1)
    RETURNING q.fee INTO v_qfee;
  END IF;
  IF v_qfee IS NOT NULL THEN
    SELECT s.fee INTO v_fee
      FROM public._resolve_delivery_fee_state(p_merchant_id, p_dest_lat, p_dest_lng, false, true) s;
    RETURN LEAST(v_fee, v_qfee);
  END IF;
  RETURN public.resolve_delivery_fee(p_merchant_id, p_dest_lat, p_dest_lng);
END;
$fn$;
COMMENT ON FUNCTION public._delivery_charge_fee(uuid, double precision, double precision) IS
  '1383: what create_order charges - the resolved fee capped at the customer''s live confirmed quote (the lesser of the two), so the charged fee never exceeds the confirmed fee.';
REVOKE ALL ON FUNCTION public._delivery_charge_fee(uuid, double precision, double precision) FROM PUBLIC, anon, authenticated;

-- The per-shop base price: what displays show and the column mirrors.
CREATE OR REPLACE FUNCTION public.resolve_base_delivery_fee(p_merchant_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_mode text;
  v_mlat double precision;
  v_mlng double precision;
BEGIN
  SELECT s.delivery_pricing_mode INTO v_mode
    FROM public.platform_settings s WHERE s.id = 'default';
  IF v_mode IS NULL THEN
    RAISE EXCEPTION 'DELIVERY_FEE_MISSING: platform_settings delivery pricing is not set'
      USING ERRCODE = 'P0001';
  END IF;
  SELECT m.latitude, m.longitude INTO v_mlat, v_mlng
    FROM public.merchants m WHERE m.id = p_merchant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'MERCHANT_NOT_FOUND: %', p_merchant_id USING ERRCODE = 'P0001';
  END IF;
  IF v_mode = 'manual' THEN
    RETURN public._delivery_scoped_fee(p_merchant_id, v_mlat, v_mlng);
  END IF;
  RETURN public._delivery_auto_fee(0);
END;
$fn$;
REVOKE ALL ON FUNCTION public.resolve_base_delivery_fee(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resolve_base_delivery_fee(uuid) TO authenticated, service_role;

-- Display only: a broken pricing configuration degrades the label to the
-- 15 floor instead of breaking every merchant listing; the charge path
-- (resolve_delivery_fee) still raises loud.
CREATE OR REPLACE FUNCTION public._delivery_fee_display(p_merchant_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  RETURN public.resolve_base_delivery_fee(p_merchant_id);
EXCEPTION WHEN OTHERS THEN
  RETURN 15;
END;
$fn$;
REVOKE ALL ON FUNCTION public._delivery_fee_display(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._delivery_fee_display(uuid) TO anon, authenticated, service_role;

-- ─── 4. merchants.delivery_fee becomes a mirror ──────────────────────────
CREATE OR REPLACE FUNCTION public.merchants_mirror_delivery_fee()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_mode text;
BEGIN
  -- 1383: the column mirrors the resolved base price; it prices nothing.
  -- trg_merchant_guard_sensitive fires before this trigger (name order)
  -- and still refuses direct client writes of the column loudly; this
  -- mirror normalizes definer/seed writes so the column can never
  -- diverge. Computed from NEW (the row may not exist yet on INSERT)
  -- and fault-tolerant: a pricing-config fault can never block a
  -- merchant write; charging still raises loud.
  BEGIN
    SELECT s.delivery_pricing_mode INTO v_mode
      FROM public.platform_settings s WHERE s.id = 'default';
    IF v_mode = 'google_auto' THEN
      NEW.delivery_fee := public._delivery_auto_fee(0);
    ELSE
      NEW.delivery_fee := public._delivery_scoped_fee(
        NEW.id, NEW.latitude::double precision, NEW.longitude::double precision);
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NEW.delivery_fee := 15;
  END;
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION public.merchants_mirror_delivery_fee() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_merchants_delivery_fee_mirror ON public.merchants;
CREATE TRIGGER trg_merchants_delivery_fee_mirror
  BEFORE INSERT OR UPDATE ON public.merchants
  FOR EACH ROW EXECUTE FUNCTION public.merchants_mirror_delivery_fee();
COMMENT ON COLUMN public.merchants.delivery_fee IS
  '1383: mirror of public.resolve_base_delivery_fee(id), rewritten on every write by trg_merchants_delivery_fee_mirror. Retired as a price source; kept for history and rollback.';

-- Backfill through the display wrapper so a pricing-config fault fails
-- at the postcheck with its clear message, not mid-migration.
UPDATE public.merchants m
   SET delivery_fee = public._delivery_fee_display(m.id)
 WHERE m.delivery_fee IS DISTINCT FROM public._delivery_fee_display(m.id);

-- Pricing changes refresh the mirrors (the view computes live either way).
CREATE OR REPLACE FUNCTION public._refresh_delivery_fee_mirrors()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  UPDATE public.merchants m
     SET delivery_fee = public._delivery_fee_display(m.id)
   WHERE m.delivery_fee IS DISTINCT FROM public._delivery_fee_display(m.id);
  RETURN NULL;
END;
$fn$;
REVOKE ALL ON FUNCTION public._refresh_delivery_fee_mirrors() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_delivery_pricing_rules_mirror ON public.delivery_pricing_rules;
CREATE TRIGGER trg_delivery_pricing_rules_mirror
  AFTER INSERT OR UPDATE OR DELETE ON public.delivery_pricing_rules
  FOR EACH STATEMENT EXECUTE FUNCTION public._refresh_delivery_fee_mirrors();
DROP TRIGGER IF EXISTS trg_platform_settings_pricing_mirror ON public.platform_settings;
CREATE TRIGGER trg_platform_settings_pricing_mirror
  AFTER UPDATE OF delivery_pricing_mode, manual_delivery_price_egp ON public.platform_settings
  FOR EACH STATEMENT EXECUTE FUNCTION public._refresh_delivery_fee_mirrors();
DROP TRIGGER IF EXISTS trg_delivery_pricing_mirror ON public.delivery_pricing;
CREATE TRIGGER trg_delivery_pricing_mirror
  AFTER INSERT OR UPDATE ON public.delivery_pricing
  FOR EACH STATEMENT EXECUTE FUNCTION public._refresh_delivery_fee_mirrors();

-- ─── 5. create_order: charge the quote-capped fee, retire the waiver ────
DO $apply1383co$
DECLARE
  v_oid oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_def text;
  v_new text;
  v_fee_old text := E'  v_delivery_fee := coalesce(v_merchant.delivery_fee, 0);\n';
  v_fee_new text := E'  v_delivery_fee := public._delivery_charge_fee(p_merchant_id, p_delivery_latitude::double precision, p_delivery_longitude::double precision); -- 1383: the admin-priced fee, capped at the customer''s confirmed quote; the customer pays it and the captain takes it\n';
  v_decl_old text := E'  v_referral_free boolean := false;\n';
  v_waiver_old text := $w941$  -- 941: referral free weekly delivery — one order per ISO week, first 50
  -- inviters, every invitee ordered within their first month, 30-day window.
  -- Checked twice (once before the lock, once under it) so two concurrent
  -- checkouts cannot both spend the same week. Silent: the inviter is never
  -- told why the benefit is off.
  if v_delivery_fee > 0 and public.referral_weekly_free_available(v_uid) then
    perform pg_advisory_xact_lock(hashtext('referral_free:' || v_uid::text));
    if public.referral_weekly_free_available(v_uid) then
      v_delivery_fee := 0;
      v_referral_free := true;
    end if;
  end if;

$w941$;
  v_waiver_new text := $w1383$  -- 1383: the 941 referral free-delivery waiver is retired with the
  -- referral feature (owner decision 2026-12-09; client removed in #1889).
  -- The delivery fee is the admin-priced resolved fee on every order: a
  -- waived fee pays the captain nothing for the trip.
$w1383$;
  v_usage_old text := $u941$    if v_referral_free then
      insert into public.referral_free_deliveries (inviter_id, order_id, week_start)
      values (v_uid, v_order_id, date_trunc('week', now())::date);
    end if;
$u941$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 A0: the 12-arg create_order is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) > 0 THEN
    RAISE NOTICE '1383: create_order already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_fee_old, ''))) / length(v_fee_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: create_order fee anchor not found exactly once - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_waiver_old, ''))) / length(v_waiver_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: create_order waiver anchor not found exactly once - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_usage_old, ''))) / length(v_usage_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: create_order waiver-usage anchor not found exactly once - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_decl_old, ''))) / length(v_decl_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: create_order waiver-declare anchor not found exactly once - body drifted, re-pin';
  END IF;

  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_fee_old, v_fee_new);
  v_new := replace(v_new, v_waiver_old, v_waiver_new);
  v_new := replace(v_new, v_usage_old, '');
  v_new := replace(v_new, v_decl_old, '');
  EXECUTE v_new;

  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('public._delivery_charge_fee(' in v_def) = 0 THEN
    RAISE EXCEPTION '1383: create_order does not charge through the quote-capped charge fee';
  END IF;
  IF position('referral_weekly_free_available' in v_def) > 0
     OR position('v_referral_free' in v_def) > 0 THEN
    RAISE EXCEPTION '1383: the referral waiver survived in create_order';
  END IF;
  IF position('v_merchant.delivery_fee' in v_def) > 0 THEN
    RAISE EXCEPTION '1383: create_order still prices from merchants.delivery_fee';
  END IF;
  IF position('checkout_group:' in v_def) = 0 THEN
    RAISE EXCEPTION '1383: create_order lost the 673 multi-store block';
  END IF;
  IF position('RECIPIENT_PHONE_REQUIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '1383: create_order lost the 788 recipient guard';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1383: anon can execute create_order';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1383: authenticated lost EXECUTE on create_order';
  END IF;
END
$apply1383co$;

-- ─── 6. dispatch: the fare is the fee the customer paid (F2) ─────────────
DO $apply1383dc$
DECLARE
  v_oid oid := to_regprocedure('public._cashier_order_dispatch_core(uuid)');
  v_def text;
  v_new text;
  v_fare_old text := '      GREATEST(COALESCE(v_order.delivery_fee, v_merchant.delivery_fee, 20), 15),';
  v_fare_new text := '      COALESCE(NULLIF(v_order.delivery_fee, 0), public.resolve_delivery_fee(v_order.merchant_id, v_order.delivery_latitude::double precision, v_order.delivery_longitude::double precision)), -- 1383: the fare is the fee the customer paid (F2: a stored fee stands); the resolver only when a pre-1383 order stored no fee';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 A0: _cashier_order_dispatch_core(uuid) is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) > 0 THEN
    RAISE NOTICE '1383: dispatch core already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_fare_old, ''))) / length(v_fare_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: dispatch fare anchor not found exactly once - body drifted, re-pin';
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_fare_old, v_fare_new);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('public.resolve_delivery_fee(' in v_def) = 0 THEN
    RAISE EXCEPTION '1383: dispatch core does not fall back to the resolver';
  END IF;
  IF position('v_merchant.delivery_fee' in v_def) > 0 THEN
    RAISE EXCEPTION '1383: dispatch core still reads merchants.delivery_fee';
  END IF;
END
$apply1383dc$;

-- ─── 7. delivery_price_accept: surcharge above the resolved fee, ─────────
-- ─── capped at the checkout fee ──────────────────────────────────────────
DO $apply1383pa$
DECLARE
  v_oid oid := to_regprocedure('public.delivery_price_accept(uuid)');
  v_def text;
  v_new text;
  v_old text := E'  SELECT m.delivery_fee INTO v_merchant_fee FROM public.merchants m WHERE m.id = o.merchant_id;\n  v_surcharge := GREATEST(COALESCE(o.delivery_fee, 0) - COALESCE(v_merchant_fee, 0), 0);';
  v_new_anchor text := E'  -- 1383: the preserved surcharge is what the order carries above the\n  -- admin-priced resolved fee (the 673 multi-store +5), not above a\n  -- per-merchant fee.\n  v_surcharge := GREATEST(COALESCE(o.delivery_fee, 0) - public.resolve_delivery_fee(o.merchant_id, o.delivery_latitude::double precision, o.delivery_longitude::double precision), 0);';
  v_fee_old text := E'  v_fee := round(o.delivery_price_proposed + v_surcharge, 2);\n';
  v_fee_new text := E'  v_fee := round(o.delivery_price_proposed + v_surcharge, 2);\n  -- 1383: the checkout fee is final. The agreement confirms it and\n  -- never raises the order total above the checkout total: for every\n  -- order stored at 15 or more (every post-1383 order) the agreed fee\n  -- is capped at the stored checkout fee. Pre-1383 orders stored\n  -- under 15 keep the legacy agreement path (F2).\n  IF COALESCE(o.delivery_fee, 0) >= 15 THEN\n    v_fee := LEAST(v_fee, o.delivery_fee);\n  END IF;\n';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 A0: delivery_price_accept(uuid) is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) > 0 THEN
    RAISE NOTICE '1383: delivery_price_accept already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: delivery_price_accept surcharge anchor not found exactly once - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_fee_old, ''))) / length(v_fee_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: delivery_price_accept fee anchor not found exactly once - body drifted, re-pin';
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_old, v_new_anchor);
  v_new := replace(v_new, v_fee_old, v_fee_new);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('COALESCE(v_merchant_fee' in v_def) > 0 THEN
    RAISE EXCEPTION '1383: delivery_price_accept still derives the surcharge from merchants.delivery_fee';
  END IF;
  IF (length(v_def) - length(replace(v_def, 'v_merchant_fee', ''))) / length('v_merchant_fee') <> 1 THEN
    RAISE EXCEPTION '1383: delivery_price_accept still uses v_merchant_fee beyond its declaration';
  END IF;
  IF position('public.resolve_delivery_fee(' in v_def) = 0 THEN
    RAISE EXCEPTION '1383: delivery_price_accept does not read the resolved fee';
  END IF;
  IF position('LEAST(v_fee, o.delivery_fee)' in v_def) = 0 THEN
    RAISE EXCEPTION '1383: delivery_price_accept does not cap the agreed fee at the checkout fee';
  END IF;
END
$apply1383pa$;

-- ─── 8. delivery_price_propose: the server confirms the checkout fee ─────
-- 706 validated a client-supplied Google price inside a band. 1383
-- prices on the server in both modes, and the fee is settled at
-- checkout (Decision Team 2026-12-12): propose recomputes the server
-- fee for the order and proposes the lesser of that fee and the fee
-- stored at checkout, so the agreement confirms the checkout fee and
-- can never raise the order total above the checkout total. Pre-1383
-- orders stored under 15 keep the legacy agreement path (the computed
-- fee; F2). p_price and p_road_km stay in the signature for client
-- compatibility and are ignored - the road distance is fetched by the
-- server, never sent by the merchant. The DISTANCE_REQUIRED /
-- DISTANCE_OUT_OF_RANGE reasons are retired with the client distance;
-- an out-of-window server distance is logged and priced on the
-- straight line instead of refusing the agreement.
DO $apply1383pp$
DECLARE
  v_oid oid := to_regprocedure('public.delivery_price_propose(uuid,numeric)');
  v_def text;
BEGIN
  IF v_oid IS NULL THEN
    IF to_regprocedure('public.delivery_price_propose(uuid,numeric,numeric)') IS NULL THEN
      RAISE EXCEPTION '1383 A0: delivery_price_propose is missing in both signatures';
    END IF;
    RAISE NOTICE '1383: delivery_price_propose already in 3-arg form';
    RETURN;
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('PRICE_OUT_OF_RANGE' in v_def) = 0 THEN
    RAISE EXCEPTION '1383 A0: delivery_price_propose is not the 706 body - re-pin';
  END IF;
END
$apply1383pp$;
DROP FUNCTION IF EXISTS public.delivery_price_propose(uuid, numeric);
CREATE OR REPLACE FUNCTION public.delivery_price_propose(
  p_order_id uuid, p_price numeric DEFAULT NULL, p_road_km numeric DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_mode text;
  v_price numeric;
  v_computed numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND');
  END IF;
  IF NOT (public.is_merchant_owner(o.merchant_id) OR public._is_owner_uid(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;
  IF o.status IN ('pending', 'cancelled', 'delivered') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_STATE');
  END IF;
  IF o.delivery_price_status = 'agreed' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_AGREED');
  END IF;
  IF o.status IN ('picked_up', 'in_transit') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_TOO_LATE');
  END IF;
  IF o.driver_id IS NULL AND NOT EXISTS (
       SELECT 1 FROM public.rides r
        WHERE r.order_id = p_order_id AND r.driver_id IS NOT NULL
          AND r.status IN ('matched', 'arrived')) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'DELIVERY_NOT_ASSIGNED');
  END IF;

  SELECT s.delivery_pricing_mode INTO v_mode
    FROM public.platform_settings s WHERE s.id = 'default';
  IF v_mode IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICING_UNAVAILABLE');
  END IF;
  -- 1383: p_price and p_road_km are ignored. The server settled the
  -- road distance and the fee at checkout; here it recomputes its own
  -- fee for this order (in google_auto that recomputation reads the
  -- same server-fetched distance machinery, cache first) and confirms
  -- the checkout fee: the proposed price is the lesser of the
  -- computed fee and the stored checkout fee, so the order total can
  -- never rise above the checkout total. Pre-1383 orders stored
  -- under 15 keep the legacy agreement path (the computed fee; F2).
  BEGIN
    v_computed := public.resolve_delivery_fee(
      o.merchant_id, o.delivery_latitude::double precision,
      o.delivery_longitude::double precision);
  EXCEPTION WHEN OTHERS THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICING_UNAVAILABLE');
  END;
  IF COALESCE(o.delivery_fee, 0) >= 15 THEN
    v_price := LEAST(v_computed, o.delivery_fee);
  ELSE
    v_price := v_computed;
  END IF;

  UPDATE public.orders
     SET delivery_price_status = 'proposed',
         delivery_price_proposed = v_price,
         delivery_price_proposed_at = now(),
         delivery_price_proposed_by = v_uid,
         updated_at = now()
   WHERE id = p_order_id;
  PERFORM public.write_audit('DELIVERY_PRICE_PROPOSED', 'order', p_order_id::text,
                             jsonb_build_object('price', v_price, 'mode', v_mode,
                                                'computed_fee', v_computed,
                                                'stored_fee', o.delivery_fee));
  RETURN jsonb_build_object('ok', true, 'price', v_price, 'mode', v_mode, 'status', 'proposed');
END;
$function$;
REVOKE ALL ON FUNCTION public.delivery_price_propose(uuid, numeric, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_price_propose(uuid, numeric, numeric) TO authenticated;

-- ─── 9. admin_save_merchant_delivery_policy: refuse a per-merchant fee ───
DO $apply1383as$
DECLARE
  v_oid oid := to_regprocedure('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])');
  v_def text;
  v_new text;
  v_bounds_old text := $b$  IF p_delivery_fee IS NOT NULL AND (p_delivery_fee < 0 OR p_delivery_fee > 500) THEN
    RAISE EXCEPTION 'Delivery fee must be between 0 and 500';
  END IF;$b$;
  v_bounds_new text := $b$  -- 1383: the per-merchant fee bounds are gone with the fee itself;
  -- setting or clearing a fee is refused above, before the
  -- nothing-to-change check (a fee-only call is a refusal, not an
  -- empty change).$b$;
  v_policy_old text := $b$  v_has_policy := p_delivery_fee IS NOT NULL
                  OR p_min_order IS NOT NULL
                  OR p_delivery_time_min IS NOT NULL
                  OR cardinality(v_clear) > 0;$b$;
  v_policy_new text := $b$  -- 1383: the type refusal keeps its precedence over the fee refusal
  -- below (the original check further down stays as the same guard).
  IF p_fulfillment_type IS NOT NULL AND p_fulfillment_type NOT IN ('delivery', 'shipping') THEN
    RAISE EXCEPTION 'Invalid fulfillment type';
  END IF;
  -- 1383: the delivery fee is admin-priced (scoped rules / automatic
  -- rate / default), never per-merchant. Setting one here is refused
  -- instead of stored-and-ignored; passing the resolved base price
  -- itself changes nothing (a stale client sending it alongside real
  -- fields still lands those fields).
  IF p_delivery_fee IS NOT NULL AND p_delivery_fee IS DISTINCT FROM public.resolve_base_delivery_fee(p_merchant_id) THEN
    RAISE EXCEPTION 'DELIVERY_FEE_FIXED: the delivery fee is admin-priced (% EGP for this shop) and cannot be set per merchant', public.resolve_base_delivery_fee(p_merchant_id);
  END IF;
  IF 'delivery_fee' = ANY(v_clear) THEN
    RAISE EXCEPTION 'DELIVERY_FEE_FIXED: the delivery fee is admin-priced and cannot be cleared per merchant';
  END IF;
  -- 1383: a delivery-fee parameter no longer counts as a policy change.
  v_has_policy := p_min_order IS NOT NULL
                  OR p_delivery_time_min IS NOT NULL
                  OR cardinality(v_clear) > 0;$b$;
  v_write_old text := $b$         delivery_fee      = CASE WHEN 'delivery_fee' = ANY(v_clear) THEN NULL
                                  ELSE COALESCE(p_delivery_fee, delivery_fee) END,$b$;
  v_write_new text := '         delivery_fee      = public.resolve_base_delivery_fee(p_merchant_id),';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 A0: the 7-arg admin_save_merchant_delivery_policy is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('DELIVERY_FEE_FIXED' in v_def) > 0 THEN
    RAISE NOTICE '1383: admin_save_merchant_delivery_policy already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_bounds_old, ''))) / length(v_bounds_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: admin_save fee-bounds anchor not found exactly once - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_policy_old, ''))) / length(v_policy_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: admin_save has-policy anchor not found exactly once - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_write_old, ''))) / length(v_write_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: admin_save fee-write anchor not found exactly once - body drifted, re-pin';
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_bounds_old, v_bounds_new);
  v_new := replace(v_new, v_policy_old, v_policy_new);
  v_new := replace(v_new, v_write_old, v_write_new);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('DELIVERY_FEE_FIXED' in v_def) = 0 THEN
    RAISE EXCEPTION '1383: admin_save does not refuse a per-merchant fee';
  END IF;
  IF position('Delivery fee must be between 0 and 500' in v_def) > 0 THEN
    RAISE EXCEPTION '1383: admin_save still bounds a per-merchant fee';
  END IF;
END
$apply1383as$;

-- ─── 10. admin_update_merchant_delivery_policy (592): same refusal ───────
DO $apply1383au$
DECLARE
  v_oid oid := to_regprocedure('public.admin_update_merchant_delivery_policy(uuid,numeric,numeric,integer,text)');
  v_def text;
  v_new text;
  v_bounds_old text := $b$  IF p_delivery_fee IS NOT NULL AND (p_delivery_fee < 0 OR p_delivery_fee > 500) THEN
    RAISE EXCEPTION 'Delivery fee must be between 0 and 500';
  END IF;$b$;
  v_bounds_new text := $b$  -- 1383: the delivery fee is admin-priced (see the admin_save arm);
  -- a per-merchant fee is refused, not stored.
  IF p_delivery_fee IS NOT NULL AND p_delivery_fee IS DISTINCT FROM public.resolve_base_delivery_fee(p_merchant_id) THEN
    RAISE EXCEPTION 'DELIVERY_FEE_FIXED: the delivery fee is admin-priced (% EGP for this shop) and cannot be set per merchant', public.resolve_base_delivery_fee(p_merchant_id);
  END IF;$b$;
  v_write_old text := '     SET delivery_fee      = COALESCE(p_delivery_fee, delivery_fee),';
  v_write_new text := '     SET delivery_fee      = public.resolve_base_delivery_fee(p_merchant_id),';
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '1383: admin_update_merchant_delivery_policy is absent - nothing to patch';
    RETURN;
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('DELIVERY_FEE_FIXED' in v_def) > 0 THEN
    RAISE NOTICE '1383: admin_update_merchant_delivery_policy already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_bounds_old, ''))) / length(v_bounds_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: admin_update fee-bounds anchor not found exactly once - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_write_old, ''))) / length(v_write_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: admin_update fee-write anchor not found exactly once - body drifted, re-pin';
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_bounds_old, v_bounds_new);
  v_new := replace(v_new, v_write_old, v_write_new);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('DELIVERY_FEE_FIXED' in v_def) = 0 THEN
    RAISE EXCEPTION '1383: admin_update does not refuse a per-merchant fee';
  END IF;
END
$apply1383au$;

-- ─── 11. update_my_storefront: the fee arm compares the resolved price ───
DO $apply1383sf$
DECLARE
  v_sig text;
  v_oid oid;
  v_def text;
  v_new text;
  v_cmp_old text := 'p_delivery_fee IS DISTINCT FROM m.delivery_fee';
  v_cmp_new text := 'p_delivery_fee IS DISTINCT FROM public._delivery_fee_display(m.id)';
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public.update_my_storefront(text,text,text,text,text,text,double precision,double precision,numeric,numeric,integer,boolean,text)',
    'public.update_my_storefront(text,text,text,text,text,text,double precision,double precision,numeric,numeric,integer)'
  ] LOOP
    v_oid := to_regprocedure(v_sig);
    IF v_oid IS NULL THEN
      CONTINUE;
    END IF;
    SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
    IF position('1383:' in v_def) > 0 THEN
      RAISE NOTICE '1383: % already patched', v_sig;
      CONTINUE;
    END IF;
    IF (length(v_def) - length(replace(v_def, v_cmp_old, ''))) / length(v_cmp_old) <> 1 THEN
      RAISE EXCEPTION '1383 A0: % fee-compare anchor not found exactly once - body drifted, re-pin', v_sig;
    END IF;
    IF position('COALESCE(p_delivery_fee, delivery_fee)' in v_def) = 0 THEN
      RAISE EXCEPTION '1383 A0: % fee-write anchor missing - body drifted, re-pin', v_sig;
    END IF;
    v_new := pg_get_functiondef(v_oid);
    v_new := replace(v_new, v_cmp_old, v_cmp_new);
    v_new := replace(v_new, 'COALESCE(p_delivery_fee, delivery_fee)',
                     'public._delivery_fee_display(id) /* 1383: mirror, never a merchant-set price */');
    EXECUTE v_new;
    SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
    IF position('IS DISTINCT FROM m.delivery_fee' in v_def) > 0 THEN
      RAISE EXCEPTION '1383: % still compares the fee to the merchant column', v_sig;
    END IF;
    IF position('public._delivery_fee_display(' in v_def) = 0 THEN
      RAISE EXCEPTION '1383: % does not read the resolved price', v_sig;
    END IF;
  END LOOP;
  IF to_regprocedure('public.update_my_storefront(text,text,text,text,text,text,double precision,double precision,numeric,numeric,integer,boolean,text)') IS NULL THEN
    RAISE EXCEPTION '1383 A0: the 13-arg update_my_storefront is missing';
  END IF;
END
$apply1383sf$;

-- ─── 12. direct payment (528): quotes bound to the resolver ──────────────
-- Owner 2026-12-12 16:36: the 15 minimum binds in every offer including
-- direct payment. A direct quote must now equal the resolved fee for
-- the order's shop and destination; the stored limits become (15, 15)
-- and can no longer be set under 15. Direct payment stays OFF
-- platform-wide until the owner flips direct_payment_live.
DO $apply1383dp$
DECLARE
  v_oid oid := to_regprocedure('public.merchant_propose_delivery_fee(uuid,numeric)');
  v_def text;
  v_new text;
  v_old text := $b$  IF p_fee IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_FEE'); END IF;
  v_fee := round(p_fee, 2);
  IF v_fee < s.direct_fee_min OR v_fee > s.direct_fee_max THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FEE_OUT_OF_RANGE', 'min', s.direct_fee_min, 'max', s.direct_fee_max);
  END IF;$b$;
  v_new_anchor text := $b$  -- 1383: a direct quote is the admin-priced resolved fee or it is
  -- refused. The 15 minimum binds here too (owner 2026-12-12); the
  -- stored limits remain a legacy guardrail, the resolver governs.
  -- A NULL p_fee proposes the resolved fee itself: the merchant
  -- confirms the admin price, he does not set one.
  v_resolved := public.resolve_delivery_fee(
    o.merchant_id, o.delivery_latitude::double precision,
    o.delivery_longitude::double precision);
  v_fee := COALESCE(round(p_fee, 2), v_resolved);
  IF v_fee IS DISTINCT FROM v_resolved THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FEE_OUT_OF_RANGE', 'min', v_resolved, 'max', v_resolved);
  END IF;$b$;
  v_decl_old text := E'  v_fee numeric;\n';
  v_decl_new text := E'  v_fee numeric;\n  v_resolved numeric;\n';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 A0: merchant_propose_delivery_fee(uuid,numeric) is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) > 0 THEN
    RAISE NOTICE '1383: merchant_propose_delivery_fee already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: direct-quote range anchor not found exactly once - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_decl_old, ''))) / length(v_decl_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: direct-quote declare anchor not found exactly once - body drifted, re-pin';
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_decl_old, v_decl_new);
  v_new := replace(v_new, v_old, v_new_anchor);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('public.resolve_delivery_fee(' in v_def) = 0 THEN
    RAISE EXCEPTION '1383: direct quotes are not bound to the resolver';
  END IF;
  IF position('v_fee < s.direct_fee_min' in v_def) > 0 THEN
    RAISE EXCEPTION '1383: direct quotes still price from the stored limits';
  END IF;
END
$apply1383dp$;

DO $apply1383dl$
DECLARE
  v_oid oid := to_regprocedure('public.owner_set_direct_payment_limits(numeric,numeric,integer,integer)');
  v_def text;
  v_new text;
  v_old text := $b$  IF p_fee_min IS NULL OR p_fee_max IS NULL OR p_fee_min < 0 OR p_fee_max < p_fee_min THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_LIMITS');
  END IF;$b$;
  v_new_anchor text := $b$  IF p_fee_min IS NULL OR p_fee_max IS NULL OR p_fee_min < 0 OR p_fee_max < p_fee_min THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_LIMITS');
  END IF;
  -- 1383: the 15 minimum binds in every offer, direct payment included.
  IF p_fee_min < 15 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DELIVERY_FEE_FIXED', 'min', 15);
  END IF;$b$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 A0: owner_set_direct_payment_limits(numeric,numeric,integer,integer) is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) > 0 THEN
    RAISE NOTICE '1383: owner_set_direct_payment_limits already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: direct-limits anchor not found exactly once - body drifted, re-pin';
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_old, v_new_anchor);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('DELIVERY_FEE_FIXED' in v_def) = 0 THEN
    RAISE EXCEPTION '1383: direct limits can still be set under 15';
  END IF;
END
$apply1383dl$;

-- 12b. direct_payment_context exposes the resolved fee so the merchant
-- card can show the admin price it is confirming. Display only: a
-- pricing-configuration fault yields NULL here, while the charge path
-- (merchant_propose_delivery_fee) still fails loud.
CREATE OR REPLACE FUNCTION public._delivery_fee_resolved_or_null(
  p_merchant_id uuid, p_lat double precision, p_lng double precision)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_fee numeric;
BEGIN
  -- Display-grade read for the direct-payment context: cache and
  -- recovery only, never a live fetch and never a sleep, so this
  -- authenticated-executable helper cannot spend Google quota or
  -- hold a connection (security HOLD 2026-12-12 F2).
  SELECT s.fee INTO v_fee
    FROM public._resolve_delivery_fee_state(p_merchant_id, p_lat, p_lng, false, false) s;
  RETURN v_fee;
EXCEPTION WHEN OTHERS THEN
  RETURN NULL;
END;
$fn$;
REVOKE ALL ON FUNCTION public._delivery_fee_resolved_or_null(uuid, double precision, double precision) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._delivery_fee_resolved_or_null(uuid, double precision, double precision) TO authenticated, service_role;

DO $apply1383ctx$
DECLARE
  v_oid oid := to_regprocedure('public.direct_payment_context(uuid)');
  v_def text;
  v_new text;
  v_old text := $b$   'quote_total',CASE WHEN q.id IS NOT NULL THEN GREATEST(COALESCE(o.total_amount,0)-COALESCE(o.delivery_fee,0)+q.fee,0) ELSE NULL END,$b$;
  v_new_anchor text := $b$   'resolved_delivery_fee',public._delivery_fee_resolved_or_null(o.merchant_id, o.delivery_latitude::double precision, o.delivery_longitude::double precision),
   'quote_total',CASE WHEN q.id IS NOT NULL THEN GREATEST(COALESCE(o.total_amount,0)-COALESCE(o.delivery_fee,0)+q.fee,0) ELSE NULL END,$b$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 A0: direct_payment_context(uuid) is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('resolved_delivery_fee' in v_def) > 0 THEN
    RAISE NOTICE '1383: direct_payment_context already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 THEN
    RAISE EXCEPTION '1383 A0: direct-context anchor not found exactly once - body drifted, re-pin';
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_old, v_new_anchor);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('resolved_delivery_fee' in v_def) = 0 THEN
    RAISE EXCEPTION '1383: direct_payment_context does not expose the resolved fee';
  END IF;
END
$apply1383ctx$;

-- Bind the stored limits to the floor. The 528 guard trigger passes
-- server-side writes (auth.uid() IS NULL in the applier).
UPDATE public.platform_settings
   SET direct_fee_min = 15, direct_fee_max = 15, updated_at = now()
 WHERE id = (SELECT id FROM public.platform_settings ORDER BY id LIMIT 1);

-- ─── 13. merchants_public displays the resolved base price ───────────────
DO $viewgate1383$
DECLARE
  v_def text := pg_get_viewdef('public.merchants_public'::regclass, true);
BEGIN
  IF position('_delivery_fee_display' in v_def) > 0 THEN
    RAISE NOTICE '1383: merchants_public already patched';
    RETURN;
  END IF;
  IF position('fulfillment_type' in v_def) = 0
     OR position('is_demo_hidden' in v_def) = 0
     OR position('busy_until' in v_def) = 0 THEN
    RAISE EXCEPTION '1383 abort: merchants_public drifted from the pinned 726 shape; re-pin with the migrations keeper';
  END IF;
END
$viewgate1383$;
CREATE OR REPLACE VIEW public.merchants_public
WITH (security_barrier = true) AS
SELECT id, name, type, status, description, logo_url, cover_url, phone,
       address, latitude, longitude, rating, total_reviews, total_orders,
       (public._delivery_fee_display(id))::numeric(10,2) AS delivery_fee, min_order, delivery_time_min, is_featured, is_open,
       created_at, updated_at,
       CASE WHEN busy_until > now() THEN busy_until ELSE NULL::timestamp with time zone END AS busy_until,
       fulfillment_type
  FROM public.merchants
 WHERE status = 'active'
   AND type <> 'pharmacy'
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));
GRANT SELECT ON public.merchants_public TO anon, authenticated;
GRANT ALL ON public.merchants_public TO service_role;

-- ─── 14. postchecks ──────────────────────────────────────────────────────
DO $post1383$
DECLARE
  v_mode text;
BEGIN
  IF to_regprocedure('public.platform_delivery_fee()') IS NULL THEN
    RAISE EXCEPTION '1383: platform_delivery_fee() is missing';
  END IF;
  IF to_regprocedure('public.resolve_delivery_fee(uuid,double precision,double precision)') IS NULL THEN
    RAISE EXCEPTION '1383: resolve_delivery_fee is missing';
  END IF;
  IF to_regprocedure('public.delivery_price_propose(uuid,numeric,numeric)') IS NULL THEN
    RAISE EXCEPTION '1383: the 3-arg delivery_price_propose is missing';
  END IF;
  IF to_regprocedure('public.delivery_price_propose(uuid,numeric)') IS NOT NULL THEN
    RAISE EXCEPTION '1383: the 2-arg delivery_price_propose survived';
  END IF;
  IF to_regclass('public.delivery_pricing_rules') IS NULL THEN
    RAISE EXCEPTION '1383: delivery_pricing_rules is missing';
  END IF;
  IF public.platform_delivery_fee() IS NULL OR public.platform_delivery_fee() <= 0 THEN
    RAISE EXCEPTION '1383: platform_delivery_fee() does not resolve to a price';
  END IF;
  SELECT s.delivery_pricing_mode INTO v_mode
    FROM public.platform_settings s WHERE s.id = 'default';
  IF v_mode = 'google_auto' AND NOT EXISTS (
       SELECT 1 FROM public.delivery_pricing
        WHERE service_type = 'food_delivery' AND is_active) THEN
    RAISE EXCEPTION '1383: google_auto is on but the food_delivery pricing row is missing - set the automatic rate first';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.merchants'::regclass
                    AND tgname = 'trg_merchants_delivery_fee_mirror'
                    AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1383: the delivery-fee mirror trigger is missing';
  END IF;
  IF position('pharmacy' in pg_get_viewdef('public.merchants_public'::regclass, true)) = 0 THEN
    RAISE EXCEPTION '1383: merchants_public lost the 1355 pharmacy exclusion';
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchants m
              WHERE m.delivery_fee IS DISTINCT FROM public.resolve_base_delivery_fee(m.id)) THEN
    RAISE EXCEPTION '1383: a merchant row still carries a fee distinct from its resolved base price';
  END IF;
  IF position('_delivery_fee_display' in pg_get_viewdef('public.merchants_public'::regclass, true)) = 0 THEN
    RAISE EXCEPTION '1383: merchants_public does not display the resolved price';
  END IF;
  IF position('public._delivery_charge_fee('
       in pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1383: create_order does not charge through the quote-capped charge fee';
  END IF;
  IF to_regprocedure('public.quote_delivery_fee(uuid,double precision,double precision)') IS NULL THEN
    RAISE EXCEPTION '1383: quote_delivery_fee is missing';
  END IF;
  IF to_regprocedure('public._delivery_charge_fee(uuid,double precision,double precision)') IS NULL THEN
    RAISE EXCEPTION '1383: _delivery_charge_fee is missing';
  END IF;
  IF to_regclass('public.delivery_fee_quotes') IS NULL THEN
    RAISE EXCEPTION '1383: delivery_fee_quotes is missing';
  END IF;
  IF position('delivery_fee_quotes'
       in pg_get_functiondef('public._delivery_charge_fee(uuid,double precision,double precision)'::regprocedure)) = 0
     OR position('LEAST('
       in pg_get_functiondef('public._delivery_charge_fee(uuid,double precision,double precision)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1383: the charge fee does not cap at the confirmed quote';
  END IF;
  IF has_function_privilege('authenticated',
       'public.resolve_delivery_fee(uuid,double precision,double precision)', 'EXECUTE') THEN
    RAISE EXCEPTION '1383: authenticated can execute the raw resolver - preview must go through the bounded quote RPC';
  END IF;
  IF NOT has_function_privilege('authenticated',
       'public.quote_delivery_fee(uuid,double precision,double precision)', 'EXECUTE') THEN
    RAISE EXCEPTION '1383: authenticated cannot quote a delivery fee';
  END IF;
  IF has_function_privilege('anon',
       'public.quote_delivery_fee(uuid,double precision,double precision)', 'EXECUTE') THEN
    RAISE EXCEPTION '1383: anon can quote a delivery fee';
  END IF;
  IF has_table_privilege('authenticated', 'public.delivery_fee_quotes', 'SELECT')
     OR has_table_privilege('authenticated', 'public.delivery_fee_quotes', 'INSERT') THEN
    RAISE EXCEPTION '1383: authenticated can reach delivery_fee_quotes directly';
  END IF;
  -- pg_net read closure, either proof: the privilege itself is gone
  -- (revoke landed), or the net schema is absent from PostgREST's
  -- exposed schemas so no client channel can route to the tables
  -- (the supabase_admin-owned case where the applier cannot revoke;
  -- see the pg_net block above and the 470/864 precedent). Neither
  -- proof, no apply: the queued URL carries the Vault key.
  DECLARE
    v_net_exposed boolean := EXISTS (
      SELECT 1
      FROM pg_roles r, unnest(COALESCE(r.rolconfig, '{}'::text[])) cfg
      WHERE r.rolname = 'authenticator'
        AND split_part(cfg, '=', 1) = 'pgrst.db_schemas'
        AND 'net' = ANY (SELECT btrim(s) FROM unnest(string_to_array(split_part(cfg, '=', 2), ',')) s)
    );
    v_tbl text;
  BEGIN
    FOREACH v_tbl IN ARRAY ARRAY['net._http_response', 'net.http_request_queue'] LOOP
      IF to_regclass(v_tbl) IS NOT NULL
         AND (has_table_privilege('authenticated', v_tbl, 'SELECT')
              OR has_table_privilege('anon', v_tbl, 'SELECT'))
         AND v_net_exposed THEN
        RAISE EXCEPTION '1383: clients can read % through PostgREST - the queued request URL carries the Vault key (acl: %)',
          v_tbl, (SELECT relacl::text FROM pg_class WHERE oid = to_regclass(v_tbl));
      END IF;
      IF to_regclass(v_tbl) IS NOT NULL
         AND (has_table_privilege('authenticated', v_tbl, 'SELECT')
              OR has_table_privilege('anon', v_tbl, 'SELECT'))
         AND NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator') THEN
        RAISE EXCEPTION '1383: clients can read % and no PostgREST boundary proves the read unreachable (acl: %)',
          v_tbl, (SELECT relacl::text FROM pg_class WHERE oid = to_regclass(v_tbl));
      END IF;
    END LOOP;
  END;
  IF position('public.resolve_delivery_fee('
       in pg_get_functiondef('public._cashier_order_dispatch_core(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1383: dispatch does not fall back to the resolver';
  END IF;
  IF position('public.resolve_delivery_fee('
       in pg_get_functiondef('public.merchant_propose_delivery_fee(uuid,numeric)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1383: direct quotes are not bound to the resolver';
  END IF;
  IF EXISTS (SELECT 1 FROM public.platform_settings
              WHERE id = (SELECT id FROM public.platform_settings ORDER BY id LIMIT 1)
                AND (direct_fee_min IS DISTINCT FROM 15 OR direct_fee_max IS DISTINCT FROM 15)) THEN
    RAISE EXCEPTION '1383: the direct-payment limits are not bound to 15';
  END IF;
  IF has_table_privilege('authenticated', 'public.delivery_pricing_rules', 'INSERT')
     OR has_table_privilege('authenticated', 'public.delivery_pricing_rules', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.delivery_pricing_rules', 'DELETE') THEN
    RAISE EXCEPTION '1383: authenticated can write delivery_pricing_rules directly';
  END IF;
  IF to_regprocedure('public._google_road_km(double precision,double precision,double precision,double precision)') IS NULL THEN
    RAISE EXCEPTION '1383: _google_road_km is missing';
  END IF;
  IF to_regprocedure('public._delivery_auto_final_fee(uuid,double precision,double precision)') IS NULL THEN
    RAISE EXCEPTION '1383: _delivery_auto_final_fee is missing';
  END IF;
  IF to_regclass('public.delivery_distance_cache') IS NULL
     OR to_regclass('public.delivery_distance_failures') IS NULL THEN
    RAISE EXCEPTION '1383: the distance cache or failure log is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_net') THEN
    RAISE EXCEPTION '1383: pg_net is missing';
  END IF;
  IF has_table_privilege('authenticated', 'public.delivery_distance_cache', 'SELECT')
     OR has_table_privilege('authenticated', 'public.delivery_distance_cache', 'INSERT')
     OR has_table_privilege('authenticated', 'public.delivery_distance_failures', 'SELECT')
     OR has_table_privilege('authenticated', 'public.delivery_distance_failures', 'INSERT') THEN
    RAISE EXCEPTION '1383: authenticated can reach the distance cache or failure log directly';
  END IF;
  IF has_function_privilege('authenticated',
       'public._google_road_km(double precision,double precision,double precision,double precision)', 'EXECUTE') THEN
    RAISE EXCEPTION '1383: authenticated can execute _google_road_km';
  END IF;
  IF (SELECT p.provolatile FROM pg_proc p
       WHERE p.oid = to_regprocedure('public.resolve_delivery_fee(uuid,double precision,double precision)')) <> 'v' THEN
    RAISE EXCEPTION '1383: resolve_delivery_fee is not VOLATILE - the google_auto arm writes cache and failure rows';
  END IF;
  IF position('p_price and p_road_km are ignored'
       in pg_get_functiondef('public.delivery_price_propose(uuid,numeric,numeric)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1383: delivery_price_propose does not document the ignored client inputs';
  END IF;
  IF position('''DISTANCE_REQUIRED'''
       in pg_get_functiondef('public.delivery_price_propose(uuid,numeric,numeric)'::regprocedure)) > 0
     OR position('''DISTANCE_OUT_OF_RANGE'''
       in pg_get_functiondef('public.delivery_price_propose(uuid,numeric,numeric)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1383: delivery_price_propose still refuses on a client distance';
  END IF;
  IF position('LEAST(v_fee, o.delivery_fee)'
       in pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1383: delivery_price_accept does not cap the agreed fee at the checkout fee';
  END IF;
  IF position('public.is_admin()'
       in pg_get_functiondef('public.admin_list_delivery_pricing_rules()'::regprocedure)) = 0
     OR position('_delivery_pricing_admin_gate'
       in pg_get_functiondef('public.admin_list_delivery_pricing_rules()'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1383: admin_list_delivery_pricing_rules is not gated as an admin read list';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.delivery_pricing'::regclass
                    AND tgname = 'trg_guard_delivery_pricing_food_row'
                    AND NOT tgisinternal
                    AND tgfoid = to_regprocedure('public.guard_delivery_pricing_food_row()')
                    AND (tgtype & 31) = 31) THEN
    RAISE EXCEPTION '1383: the food_delivery pricing guard trigger is missing or is not BEFORE INSERT/UPDATE/DELETE';
  END IF;
  IF position('_delivery_pricing_admin_gate'
       in pg_get_functiondef('public.guard_delivery_pricing_food_row()'::regprocedure)) = 0
     OR position('food_delivery'
       in pg_get_functiondef('public.guard_delivery_pricing_food_row()'::regprocedure)) = 0
     OR position('auth.uid() IS NULL'
       in pg_get_functiondef('public.guard_delivery_pricing_food_row()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1383: the food_delivery pricing guard does not apply the admin gate to client writes';
  END IF;
END
$post1383$;
