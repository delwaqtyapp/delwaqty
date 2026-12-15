-- Run after 1383. Synthetic fixtures, rolled back.
--   A. one resolver: platform_delivery_fee() resolves to the 706 manual
--      price (15); the installed bodies (create_order, dispatch, accept,
--      direct propose, merchants_public) read resolve_delivery_fee /
--      _delivery_fee_display instead of merchants.delivery_fee; the 941
--      waiver is gone; propose is 3-arg and the 2-arg form is gone.
--   B. the column is a mirror: merchants inserted with fees 50 and 0 both
--      store 15, and merchants_public displays 15.
--   C. create_order charges 15 on both merchants (total = goods + 15).
--   D. dispatch pays what the customer paid: fare 15 on a fresh order,
--      15 on a pre-1383 order stored with fee 0 (no fee stored: the
--      resolver stands in), 10 on a pre-1383 order stored with fee 10
--      (F2: the stored fee stands, no retroactive floor), 20 on a
--      grouped order stored with fee 20 (15 + the 673 surcharge).
--   E. settlement grosses the same 15: the captain's earning and the
--      order_driver commission row both carry the customer-paid fee.
--   F. delivery_price_accept preserves the +5 above the resolved fee.
--   G. the admin policy RPCs refuse a per-merchant fee (DELIVERY_FEE_FIXED)
--      and a fee clear; the resolved price itself is a no-op, min_order
--      still lands.
--   H. update_my_storefront refuses a fee distinct from the resolved
--      price and accepts the resolved price.
--   I. moving the admin default moves everything: manual price 18 ->
--      new orders charge 18 and the public view shows 18; an order
--      charged 15 before the move still dispatches at the 15 its
--      customer paid.
--   J. a missing price fails loudly on the charge path:
--      platform_delivery_fee() and resolve_delivery_fee raise
--      DELIVERY_FEE_MISSING, create_order raises instead of pricing at
--      zero and writes no order, a zero price raises
--      DELIVERY_FEE_INVALID. A merchant write still succeeds (the
--      mirror degrades to the 15 floor; only charging fails loud).
--   K. direct payment is bound: stored limits are 15/15; quotes of 10
--      and 25 are refused FEE_OUT_OF_RANGE with min = max = 15, 15 is
--      accepted; owner_set_direct_payment_limits refuses (10, 30) with
--      DELIVERY_FEE_FIXED and accepts (15, 15); a merchant's direct
--      UPDATE of delivery_fee is refused by the guard trigger; the
--      idempotent checkout wrapper delegates to create_order and never
--      inserts an order itself; when the price moves to 18 a 15 quote
--      is refused and an 18 quote lands.
--   L. scoped manual pricing: governorate rule 20, markaz rule 22,
--      village rule 24, shop rule 25 - the most specific wins at each
--      step; a shop rule of 10 resolves to the 15 floor; create_order
--      charges the shop rule; a destination outside every polygon
--      falls back to the default; a merchant cannot write a rule.
--   M. google_auto (Decision Team 2026-12-12): the server fetches the
--      road distance itself and the checkout fee is final. With no
--      Google key (CI) create_order stores the straight-line fee as
--      final and the failure is logged; the app.test_road_km seam
--      (postgres/service_role sessions only) drives checkout pricing
--      on a server road distance; propose ignores any client price
--      and distance (999/null alike) and confirms the stored final
--      fee, and propose/accept never raise the total above the
--      checkout total; window tolerances accept a road distance a
--      hair under the straight line and up to max(3x, +2 km), and a
--      value above the window falls back to the straight-line fee
--      with an OUT_OF_WINDOW log; haversine 0 prices at the floored
--      base; the final fee rounds to a whole pound; a short trip is
--      raised to 15; a pre-1383 order stored under 15 keeps the
--      legacy agreement path; negative auto rates are refused; a
--      missing pricing row raises PRICING_UNAVAILABLE and
--      create_order writes no order.
--   N. checkout quotes (security HOLD 2026-12-12 F1/F2): the quote
--      is the ceiling. Across a pending road-distance recovery the
--      charged fee equals the confirmed quote, never the recovered
--      road fee; a re-quote after recovery confirms the road fee;
--      a price move between quote and order never raises the
--      charge above the quote (a drop still reaches the customer);
--      an expired quote is ignored; definitive Google failures are
--      negative-cached (one log, no re-fetch); quotes are
--      rate-limited per user; the raw resolver is not
--      client-executable and the quotes table is locked.
--   O. the food_delivery pricing row is not directly writable by a
--      country admin without the deliberate SETTINGS_EDIT grant
--      (security F1, 2026-12-15): direct UPDATE/DELETE/INSERT are
--      refused by the guard trigger and the row does not move,
--      other service rows keep their editing path, and
--      admin_set_delivery_auto_rate still lands and audits.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;
CREATE FUNCTION pg_temp.no_user() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $f$;
CREATE FUNCTION pg_temp.assert_ctx(u uuid, r text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF auth.uid() IS DISTINCT FROM u THEN RAISE EXCEPTION 'harness: auth.uid() is %, expected %', auth.uid(), u; END IF;
  IF current_user <> r THEN RAISE EXCEPTION 'harness: current_user is %, expected %', current_user, r; END IF;
END $f$;
-- The client preview contract: the fee half of quote_delivery_fee.
-- The raw resolver is not client-executable (1383 F2), so preview
-- assertions read the fee through the quote RPC like checkout does.
CREATE FUNCTION pg_temp.quote_fee(m uuid, la double precision, ln double precision)
RETURNS numeric LANGUAGE plpgsql AS $f$
DECLARE v numeric;
BEGIN
  SELECT q.fee INTO v FROM public.quote_delivery_fee(m, la, ln) q;
  RETURN v;
END $f$;

CREATE TEMP TABLE t1383 AS SELECT gen_random_uuid() AS owner_id,
  gen_random_uuid() AS adm_id,
  gen_random_uuid() AS cust_id, gen_random_uuid() AS mown_id,
  gen_random_uuid() AS drv_uid, gen_random_uuid() AS drv_id,
  gen_random_uuid() AS m50_id, gen_random_uuid() AS m0_id,
  gen_random_uuid() AS p50_id, gen_random_uuid() AS p0_id,
  gen_random_uuid() AS o_legacy0_id, gen_random_uuid() AS o_legacy10_id,
  gen_random_uuid() AS o_grouped_id,
  gen_random_uuid() AS o_accept_id, gen_random_uuid() AS r_accept_id,
  gen_random_uuid() AS o_direct_id,
  gen_random_uuid() AS o_auto_id, gen_random_uuid() AS r_auto_id,
  gen_random_uuid() AS o_autoshort_id, gen_random_uuid() AS r_autoshort_id,
  gen_random_uuid() AS reg_gov_id, gen_random_uuid() AS reg_markaz_id,
  gen_random_uuid() AS reg_village_id;
GRANT SELECT ON t1383 TO PUBLIC;
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT owner_id,'zz1383-owner@example.invalid','{"user_type":"owner"}'::jsonb FROM t1383 UNION ALL
SELECT adm_id,'zz1383-admin@example.invalid','{"user_type":"admin"}'::jsonb FROM t1383 UNION ALL
SELECT cust_id,'zz1383-cust@example.invalid','{"user_type":"customer"}'::jsonb FROM t1383 UNION ALL
SELECT mown_id,'zz1383-mown@example.invalid','{"user_type":"merchant"}'::jsonb FROM t1383 UNION ALL
SELECT drv_uid,'zz1383-drv@example.invalid','{"user_type":"driver"}'::jsonb FROM t1383;
UPDATE public.users SET role='owner',user_type='owner',verification_status='approved' WHERE id=(SELECT owner_id FROM t1383);
-- The read admin: is_admin() true, but SETTINGS_EDIT is not in the
-- default admin matrix, so the write gate refuses him - the gate
-- split section L exercises.
UPDATE public.users SET role='admin',user_type='admin',verification_status='approved',account_status='active' WHERE id=(SELECT adm_id FROM t1383);
INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) SELECT adm_id,owner_id,true FROM t1383;
UPDATE public.users SET role='customer',user_type='customer',verification_status='approved' WHERE id=(SELECT cust_id FROM t1383);
UPDATE public.users SET role='merchant',user_type='merchant',verification_status='approved' WHERE id=(SELECT mown_id FROM t1383);
UPDATE public.users SET role='driver',user_type='driver',verification_status='approved' WHERE id=(SELECT drv_uid FROM t1383);
INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
  accepts_deliveries, service_types, max_delivery_distance_km, max_weight_kg)
SELECT drv_id, drv_uid, 'zz1383 driver', 'approved', true, true, true,
  ARRAY['parcel']::text[], 15, 20 FROM t1383;
INSERT INTO public.merchants(id,owner_user_id,name,email,phone,type,status,is_open,delivery_fee,min_order,delivery_time_min,rating,latitude,longitude,fulfillment_type)
SELECT m50_id,mown_id,'zz1383 fifty','zz1383-m50@example.invalid','000','grocery','active',true,50,0,30,5,30.0,31.0,'delivery' FROM t1383 UNION ALL
SELECT m0_id,mown_id,'zz1383 zero','zz1383-m0@example.invalid','000','grocery','active',true,0,0,30,5,30.0,31.0,'delivery' FROM t1383;
INSERT INTO public.products(id,merchant_id,name,price,is_available,stock_quantity)
SELECT p50_id,m50_id,'zz1383 item 50',100,true,100 FROM t1383 UNION ALL
SELECT p0_id,m0_id,'zz1383 item 0',100,true,100 FROM t1383;
-- Settlement (E) needs live merchant/driver rates or it refuses with
-- COMMISSION_RATE_MISSING (595); pin both from this file's own rows.
UPDATE public.commission_rules SET is_active = false
 WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
  VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true),
         ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);
-- Legacy + accept fixtures, written as the session role (orders INSERT
-- needs the row's own user under RLS; the harness role bypasses it).
INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
  subtotal, delivery_fee, discount, total_amount, delivery_address, delivery_latitude, delivery_longitude)
SELECT o_legacy0_id, cust_id, m50_id, 'confirmed', 'pending', 'cash',
  100, 0, 0, 100, 'zz1383 address', 30.01, 31.01 FROM t1383 UNION ALL
SELECT o_legacy10_id, cust_id, m50_id, 'confirmed', 'pending', 'cash',
  100, 10, 0, 110, 'zz1383 address', 30.01, 31.01 FROM t1383 UNION ALL
SELECT o_grouped_id, cust_id, m50_id, 'confirmed', 'pending', 'cash',
  100, 20, 0, 120, 'zz1383 address', 30.01, 31.01 FROM t1383;
INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status, payment_method,
  subtotal, delivery_fee, discount, total_amount, delivery_address, delivery_latitude, delivery_longitude)
SELECT o_accept_id, cust_id, m50_id, drv_id, 'preparing', 'pending', 'cash',
  100, 20, 0, 120, 'zz1383 address', 30.01, 31.01 FROM t1383 UNION ALL
SELECT o_direct_id, cust_id, m50_id, drv_id, 'preparing', 'pending', 'instapay',
  100, 15, 0, 115, 'zz1383 address', 30.01, 31.01 FROM t1383 UNION ALL
SELECT o_auto_id, cust_id, m50_id, drv_id, 'preparing', 'pending', 'cash',
  100, 15, 0, 115, 'zz1383 address', 30.1, 31.1 FROM t1383 UNION ALL
SELECT o_autoshort_id, cust_id, m50_id, drv_id, 'preparing', 'pending', 'cash',
  100, 15, 0, 115, 'zz1383 address', 30.01, 31.01 FROM t1383;
INSERT INTO public.rides(id, rider_id, driver_id, merchant_id, order_id, service_type, ride_type, status, payment_method, fare, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
SELECT r_accept_id, cust_id, drv_id, m50_id, o_accept_id, 'food_delivery', 'motorcycle', 'matched', 'cash', 20, 30.0, 31.0, 30.1, 31.1 FROM t1383 UNION ALL
SELECT r_auto_id, cust_id, drv_id, m50_id, o_auto_id, 'food_delivery', 'motorcycle', 'matched', 'cash', 15, 30.0, 31.0, 30.1, 31.1 FROM t1383 UNION ALL
SELECT r_autoshort_id, cust_id, drv_id, m50_id, o_autoshort_id, 'food_delivery', 'motorcycle', 'matched', 'cash', 15, 30.0, 31.0, 30.01, 31.01 FROM t1383;
-- Direct-payment fixture (K): an order awaiting its quote.
INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
SELECT o_direct_id, m50_id, 'instapay', 'zz1383-payee', 'awaiting_quote' FROM t1383;
-- Region fixtures (L): governorate > markaz > village, nested boxes.
-- The boxes sit far from Egypt on purpose: the seeded Egypt boundaries
-- contain real Egyptian points at level 2/3 and would win the
-- deepest-polygon match over a level-1 fixture box, so the chain under
-- test would be a seeded chain, not this one. Destination
-- -9.99/-19.99 sits in all three boxes; -9.95/-19.95 sits in
-- governorate + markaz; -9.85/-19.85 in the governorate only.
INSERT INTO public.regions(id, code, parent_region_id, type, name_ar, name_en)
SELECT reg_gov_id, 'ZZ1383GOV', NULL, 'governorate', 'zz1383 محافظة', 'zz1383 gov' FROM t1383 UNION ALL
SELECT reg_markaz_id, 'ZZ1383MRK', reg_gov_id, 'markaz', 'zz1383 مركز', 'zz1383 markaz' FROM t1383 UNION ALL
SELECT reg_village_id, 'ZZ1383VIL', reg_markaz_id, 'village', 'zz1383 قرية', 'zz1383 village' FROM t1383;
INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref)
SELECT reg_gov_id, 1, ST_Multi(ST_MakeEnvelope(-20.1, -10.1, -19.8, -9.8, 4326)), 'zz1383', 'zz1383-gov' FROM t1383 UNION ALL
SELECT reg_markaz_id, 2, ST_Multi(ST_MakeEnvelope(-20.05, -10.05, -19.9, -9.9, 4326)), 'zz1383', 'zz1383-markaz' FROM t1383 UNION ALL
SELECT reg_village_id, 3, ST_Multi(ST_MakeEnvelope(-20.01, -10.01, -19.98, -9.98, 4326)), 'zz1383', 'zz1383-village' FROM t1383;

-- A: one resolver, and the installed bodies read it
DO $t$
DECLARE v_def text;
BEGIN
  ASSERT public.platform_delivery_fee() = 15,
    'A: the platform price must resolve to the seeded 15';
  ASSERT public.resolve_delivery_fee((SELECT m50_id FROM t1383), 30.01, 31.01) = 15,
    'A: the resolver must resolve the seeded default 15';
  SELECT pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure) INTO v_def;
  ASSERT position('public._delivery_charge_fee(' in v_def) > 0,
    'A: create_order does not charge through the quote-capped charge fee';
  SELECT pg_get_functiondef('public._delivery_charge_fee(uuid,double precision,double precision)'::regprocedure) INTO v_def;
  ASSERT position('delivery_fee_quotes' in v_def) > 0
     AND position('LEAST(' in v_def) > 0,
    'A: the charge fee does not cap at the confirmed quote';
  ASSERT to_regprocedure('public.quote_delivery_fee(uuid,double precision,double precision)') IS NOT NULL,
    'A: the checkout quote RPC is missing';
  ASSERT NOT has_function_privilege('authenticated',
      'public.resolve_delivery_fee(uuid,double precision,double precision)', 'EXECUTE'),
    'A: authenticated can execute the raw resolver - preview must go through the bounded quote RPC';
  ASSERT has_function_privilege('authenticated',
      'public.quote_delivery_fee(uuid,double precision,double precision)', 'EXECUTE'),
    'A: authenticated cannot quote a delivery fee';
  ASSERT NOT has_table_privilege('authenticated', 'public.delivery_fee_quotes', 'SELECT'),
    'A: clients can read delivery_fee_quotes';
  SELECT pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure) INTO v_def;
  ASSERT position('v_merchant.delivery_fee' in v_def) = 0,
    'A: create_order still prices from merchants.delivery_fee';
  ASSERT position('referral_weekly_free_available' in v_def) = 0
     AND position('v_referral_free' in v_def) = 0,
    'A: the 941 referral waiver is still in create_order';
  ASSERT position('RECIPIENT_PHONE_REQUIRED' in v_def) > 0,
    'A: the 788 recipient guard is missing - the absence asserts above would be meaningless';
  ASSERT position('MERCHANT_LOCATION_MISSING' in v_def) > 0,
    'A: the 1374 merchant-location refusal did not survive the fee surgery';
  -- The queued Distance Matrix URL carries the Vault key, so the
  -- pg_net tables must stay unreadable to clients after 1383:
  -- either the privilege is gone, or the net schema is absent from
  -- PostgREST's exposed schemas (the supabase_admin-owned case the
  -- applier cannot revoke; 470/864 precedent).
  DECLARE
    v_net_exposed boolean := EXISTS (
      SELECT 1
      FROM pg_roles r, unnest(COALESCE(r.rolconfig, '{}'::text[])) cfg
      WHERE r.rolname = 'authenticator'
        AND split_part(cfg, '=', 1) = 'pgrst.db_schemas'
        AND 'net' = ANY (SELECT btrim(s) FROM unnest(string_to_array(split_part(cfg, '=', 2), ',')) s)
    );
  BEGIN
    ASSERT to_regclass('net._http_response') IS NULL
      OR NOT has_table_privilege('authenticated', 'net._http_response', 'SELECT')
      OR NOT v_net_exposed,
      'A: clients can read pg_net responses through PostgREST';
    ASSERT to_regclass('net.http_request_queue') IS NULL
      OR NOT has_table_privilege('authenticated', 'net.http_request_queue', 'SELECT')
      OR NOT v_net_exposed,
      'A: clients can read the pg_net request queue through PostgREST';
  END;
  SELECT pg_get_functiondef('public._cashier_order_dispatch_core(uuid)'::regprocedure) INTO v_def;
  ASSERT position('public.resolve_delivery_fee(' in v_def) > 0
     AND position('v_merchant.delivery_fee' in v_def) = 0,
    'A: dispatch does not fall back to the resolver alone';
  SELECT pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure) INTO v_def;
  ASSERT position('public.resolve_delivery_fee(' in v_def) > 0,
    'A: accept does not preserve the surcharge above the resolved fee';
  SELECT pg_get_functiondef('public.merchant_propose_delivery_fee(uuid,numeric)'::regprocedure) INTO v_def;
  ASSERT position('public.resolve_delivery_fee(' in v_def) > 0,
    'A: direct quotes are not bound to the resolver';
  ASSERT position('_delivery_fee_display' in pg_get_viewdef('public.merchants_public'::regclass, true)) > 0,
    'A: merchants_public does not display the resolved price';
  ASSERT position('pharmacy' in pg_get_viewdef('public.merchants_public'::regclass, true)) > 0,
    'A: merchants_public lost the 1355 pharmacy exclusion';
  ASSERT to_regprocedure('public.delivery_price_propose(uuid,numeric,numeric)') IS NOT NULL,
    'A: the 3-arg delivery_price_propose is missing';
  ASSERT to_regprocedure('public.delivery_price_propose(uuid,numeric)') IS NULL,
    'A: the 2-arg delivery_price_propose survived';
  SELECT pg_get_functiondef('public.delivery_price_propose(uuid,numeric,numeric)'::regprocedure) INTO v_def;
  ASSERT position('p_price and p_road_km are ignored' in v_def) > 0,
    'A: propose does not ignore the client price and distance';
  ASSERT position('''DISTANCE_REQUIRED''' in v_def) = 0
     AND position('''DISTANCE_OUT_OF_RANGE''' in v_def) = 0,
    'A: propose still refuses on a client distance - the retired reasons survived';
  SELECT pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure) INTO v_def;
  ASSERT position('LEAST(v_fee, o.delivery_fee)' in v_def) > 0,
    'A: accept does not cap the agreed fee at the checkout fee';
  ASSERT to_regprocedure('public._google_road_km(double precision,double precision,double precision,double precision)') IS NOT NULL,
    'A: the server road-distance fetcher is missing';
  ASSERT to_regclass('public.delivery_distance_cache') IS NOT NULL
     AND to_regclass('public.delivery_distance_failures') IS NOT NULL,
    'A: the distance cache or failure log is missing';
  ASSERT NOT has_table_privilege('authenticated', 'public.delivery_distance_cache', 'SELECT')
     AND NOT has_table_privilege('authenticated', 'public.delivery_distance_failures', 'SELECT'),
    'A: clients can read the distance cache or failure log';
  SELECT pg_get_functiondef('public.admin_list_delivery_pricing_rules()'::regprocedure) INTO v_def;
  ASSERT position('public.is_admin()' in v_def) > 0
     AND position('_delivery_pricing_admin_gate' in v_def) = 0,
    'A: the rules list is not gated as an admin read list';
END $t$;

-- B: the column is a mirror, the view shows the charged price
DO $t$
BEGIN
  ASSERT EXISTS(SELECT 1 FROM public.merchants m, t1383 t WHERE m.id=t.m50_id AND m.delivery_fee=15),
    'B: a merchant inserted with fee 50 does not store the resolved price';
  ASSERT EXISTS(SELECT 1 FROM public.merchants m, t1383 t WHERE m.id=t.m0_id AND m.delivery_fee=15),
    'B: a merchant inserted with fee 0 does not store the resolved price';
  ASSERT EXISTS(SELECT 1 FROM public.merchants_public v, t1383 t WHERE v.id=t.m50_id AND v.delivery_fee=15),
    'B: merchants_public does not show 15 for the fee-50 merchant';
  ASSERT EXISTS(SELECT 1 FROM public.merchants_public v, t1383 t WHERE v.id=t.m0_id AND v.delivery_fee=15),
    'B: merchants_public does not show 15 for the fee-0 merchant';
  -- A direct UPDATE of the column cannot diverge it either: the 673 guard
  -- may refuse the write loudly, or the mirror rewrites it; either way
  -- the stored value stays the resolved price.
  BEGIN
    UPDATE public.merchants SET delivery_fee = 99 WHERE id = (SELECT m50_id FROM t1383);
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
  ASSERT EXISTS(SELECT 1 FROM public.merchants m, t1383 t WHERE m.id=t.m50_id AND m.delivery_fee=15),
    'B: a direct fee UPDATE diverged the mirror column';
END $t$;

SET LOCAL ROLE authenticated;

-- C: create_order charges 15 on both merchants
DO $t$
DECLARE t record; r jsonb;
BEGIN
  SELECT * INTO t FROM t1383;
  PERFORM pg_temp.as_user(t.cust_id);
  PERFORM pg_temp.assert_ctx(t.cust_id, 'authenticated');
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.01, 31.01, 'cash', null, null, 'zz1383-k1', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 15
     AND (r->>'total_amount')::numeric = 115,
    'C: the fee-50 merchant did not charge the resolved 15: ' || r::text;
  r := public.create_order(t.m0_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p0_id, 'quantity', 1)),
    'zz1383 address', 30.01, 31.01, 'cash', null, null, 'zz1383-k2', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 15
     AND (r->>'total_amount')::numeric = 115,
    'C: the fee-0 merchant did not charge the resolved 15: ' || r::text;
END $t$;

-- D: dispatch pays what the customer paid (fresh 15, legacy 0 -> 15,
-- legacy 10 -> 10 (F2), grouped 20 -> 20)
DO $t$
DECLARE t record; v jsonb; v_oid uuid; v_fare numeric;
BEGIN
  SELECT * INTO t FROM t1383;
  PERFORM pg_temp.as_user(t.mown_id);
  PERFORM pg_temp.assert_ctx(t.mown_id, 'authenticated');
  SELECT o.id INTO v_oid FROM public.orders o
   WHERE o.merchant_id = t.m50_id AND o.user_id = t.cust_id AND o.delivery_fee = 15
     AND o.status = 'pending' AND o.payment_method = 'cash'
   ORDER BY o.created_at DESC LIMIT 1;
  ASSERT v_oid IS NOT NULL, 'D: harness: the section-C order is missing';
  v := public.merchant_dispatch_order_driver(v_oid);
  ASSERT (v->>'ok')::boolean, 'D: dispatch of the fresh order refused: ' || v::text;
  -- rides rows are not readable by the merchant under RLS; the fare is
  -- read as the harness (role none), the dispatch above ran as the owner.
  PERFORM set_config('role','none',true);
  SELECT fare INTO v_fare FROM public.rides WHERE order_id = v_oid;
  PERFORM set_config('role','authenticated',true);
  ASSERT v_fare = 15, 'D: the fresh order fare is not the customer-paid 15: ' || COALESCE(v_fare::text,'null');
  v := public.merchant_dispatch_order_driver(t.o_legacy0_id);
  ASSERT (v->>'ok')::boolean, 'D: dispatch of the legacy fee-0 order refused: ' || v::text;
  PERFORM set_config('role','none',true);
  SELECT fare INTO v_fare FROM public.rides WHERE order_id = t.o_legacy0_id;
  PERFORM set_config('role','authenticated',true);
  ASSERT v_fare = 15, 'D: a pre-1383 fee-0 order must still pay its captain 15: ' || COALESCE(v_fare::text,'null');
  v := public.merchant_dispatch_order_driver(t.o_grouped_id);
  ASSERT (v->>'ok')::boolean, 'D: dispatch of the grouped order refused: ' || v::text;
  PERFORM set_config('role','none',true);
  SELECT fare INTO v_fare FROM public.rides WHERE order_id = t.o_grouped_id;
  PERFORM set_config('role','authenticated',true);
  ASSERT v_fare = 20, 'D: the grouped order fare is not the customer-paid 20: ' || COALESCE(v_fare::text,'null');
  v := public.merchant_dispatch_order_driver(t.o_legacy10_id);
  ASSERT (v->>'ok')::boolean, 'D: dispatch of the legacy fee-10 order refused: ' || v::text;
  PERFORM set_config('role','none',true);
  SELECT fare INTO v_fare FROM public.rides WHERE order_id = t.o_legacy10_id;
  PERFORM set_config('role','authenticated',true);
  ASSERT v_fare = 10, 'D: F2 - a pre-1383 fee-10 order must pay its captain the stored 10, not the 15 floor: ' || COALESCE(v_fare::text,'null');
END $t$;

-- F: the price agreement preserves the +5 above the resolved fee
DO $t$
DECLARE t record; v jsonb;
BEGIN
  SELECT * INTO t FROM t1383;
  PERFORM pg_temp.as_user(t.mown_id);
  v := public.delivery_price_propose(t.o_accept_id);
  ASSERT (v->>'ok')::boolean AND (v->>'price')::numeric = 15,
    'F: manual propose did not return the resolved fee: ' || v::text;
  PERFORM pg_temp.as_user(t.drv_uid);
  v := public.delivery_price_accept(t.o_accept_id);
  ASSERT (v->>'ok')::boolean AND (v->>'delivery_fee')::numeric = 20
     AND (v->>'total_amount')::numeric = 120,
    'F: accept did not preserve the +5 above the resolved fee: ' || v::text;
END $t$;

-- G: the admin policy RPCs refuse a per-merchant fee; min_order still lands
DO $t$
DECLARE t record; r jsonb;
BEGIN
  SELECT * INTO t FROM t1383;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  ASSERT public.admin_can_edit_delivery_pricing(),
    'G: the owner is refused by the unified pricing gate';
  r := public.admin_get_delivery_pricing_config();
  ASSERT r->>'mode' = 'manual' AND (r->>'manual_price')::numeric = 15,
    'G: the config RPC does not return the live pricing config: ' || r::text;
  PERFORM pg_temp.as_user(t.cust_id);
  ASSERT NOT public.admin_can_edit_delivery_pricing(),
    'G: a customer passes the unified pricing gate';
  BEGIN
    PERFORM public.admin_get_delivery_pricing_config();
    RAISE EXCEPTION 'ZZ1383 G: a customer read the pricing config';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'insufficient_privilege%' THEN RAISE EXCEPTION 'G: wrong config refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  PERFORM pg_temp.as_user(t.owner_id);
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m50_id, NULL::text, 20::numeric, NULL::numeric, NULL::integer, 'zz1383 fee 20');
    RAISE EXCEPTION 'ZZ1383 G: a per-merchant fee was accepted by admin_save';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'DELIVERY_FEE_FIXED%' THEN RAISE EXCEPTION 'G: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m50_id, NULL::text, NULL::numeric, NULL::numeric, NULL::integer, 'zz1383 clear fee', ARRAY['delivery_fee']::text[]);
    RAISE EXCEPTION 'ZZ1383 G: a delivery-fee clear was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'DELIVERY_FEE_FIXED%' THEN RAISE EXCEPTION 'G: wrong clear refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  BEGIN
    PERFORM public.admin_update_merchant_delivery_policy(t.m50_id, 20);
    RAISE EXCEPTION 'ZZ1383 G: a per-merchant fee was accepted by admin_update';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'DELIVERY_FEE_FIXED%' THEN RAISE EXCEPTION 'G: wrong admin_update refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  r := public.admin_save_merchant_delivery_policy(t.m50_id, NULL::text, 15::numeric, 33::numeric, NULL::integer, 'zz1383 resolved fee + min');
  ASSERT (r->>'delivery_fee')::numeric = 15 AND (r->>'min_order')::numeric = 33,
    'G: the resolved price as a no-op plus a min_order change did not land: ' || r::text;
  PERFORM public.admin_update_merchant_delivery_policy(t.m50_id, 15);
  PERFORM set_config('role','none',true);
  ASSERT EXISTS(SELECT 1 FROM public.merchants WHERE id = t.m50_id AND delivery_fee = 15),
    'G: admin_update with the resolved price itself must stay a no-op';
  PERFORM set_config('role','authenticated',true);
END $t$;

-- H: the storefront refuses a fee distinct from the resolved price
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM t1383;
  PERFORM pg_temp.as_user(t.mown_id);
  PERFORM pg_temp.assert_ctx(t.mown_id, 'authenticated');
  BEGIN
    PERFORM public.update_my_storefront(p_is_open := true, p_delivery_fee := 20);
    RAISE EXCEPTION 'ZZ1383 H: a storefront fee change was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> '42501' THEN RAISE EXCEPTION 'H: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  PERFORM public.update_my_storefront(p_is_open := true, p_delivery_fee := 15);
END $t$;

-- E: settlement grosses the customer-paid 15 (run as service role: the
-- settlement writer is a definer path the harness drives directly, the
-- 941J pattern)
RESET ROLE;
SELECT pg_temp.no_user();
DO $t$
DECLARE t record; v_oid uuid; v_paid numeric; v_gross numeric;
BEGIN
  SELECT * INTO t FROM t1383;
  SELECT o.id INTO v_oid FROM public.orders o
   WHERE o.merchant_id = t.m0_id AND o.user_id = t.cust_id AND o.delivery_fee = 15
   ORDER BY o.created_at DESC LIMIT 1;
  ASSERT v_oid IS NOT NULL, 'E: harness: the section-C fee-0-merchant order is missing';
  UPDATE public.orders SET driver_id = t.drv_id, status = 'delivered', cash_collected_at = now()
   WHERE id = v_oid;
  PERFORM public._record_order_settlement(v_oid);
  SELECT coalesce(sum(amount), 0) INTO v_paid FROM public.driver_earnings WHERE order_id = v_oid;
  ASSERT v_paid = 15, 'E: the captain was not paid the customer-paid 15: ' || v_paid::text;
  SELECT gross_amount INTO v_gross FROM public.platform_commissions
   WHERE reference_type = 'order_driver' AND reference_id = v_oid;
  ASSERT v_gross = 15, 'E: the order_driver commission gross is not 15: ' || COALESCE(v_gross::text,'null');
END $t$;

-- I: moving the admin default moves charge and display together
SET LOCAL ROLE authenticated;
DO $t$
DECLARE t record; r jsonb; v jsonb; v_pre_oid uuid; v_fare numeric;
BEGIN
  SELECT * INTO t FROM t1383;
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.01, 31.01, 'cash', null, null, 'zz1383-k3pre', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 15,
    'I: harness: the pre-move order did not charge 15: ' || r::text;
  v_pre_oid := (r->>'order_id')::uuid;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  v := public.admin_set_delivery_pricing('manual', 18);
  ASSERT (v->>'manual_delivery_price_egp')::numeric = 18,
    'I: the owner could not move the default price: ' || v::text;
  ASSERT public.platform_delivery_fee() = 18, 'I: the reader did not follow the moved price';
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.01, 31.01, 'cash', null, null, 'zz1383-k3', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 18
     AND (r->>'total_amount')::numeric = 118,
    'I: a new order did not charge the moved price: ' || r::text;
  ASSERT EXISTS(SELECT 1 FROM public.merchants_public pv WHERE pv.id = t.m50_id AND pv.delivery_fee = 18),
    'I: the public view did not follow the moved price';
  PERFORM pg_temp.as_user(t.mown_id);
  v := public.merchant_dispatch_order_driver(v_pre_oid);
  ASSERT (v->>'ok')::boolean, 'I: dispatch of the pre-move order refused: ' || v::text;
  PERFORM set_config('role','none',true);
  SELECT fare INTO v_fare FROM public.rides WHERE order_id = v_pre_oid;
  PERFORM set_config('role','authenticated',true);
  ASSERT v_fare = 15, 'I: an order charged 15 before the price move must dispatch at the 15 its customer paid, not 18: ' || COALESCE(v_fare::text,'null');
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_pricing('manual', 15);
END $t$;

-- J: a missing price fails loudly on the charge path, never a silent zero
RESET ROLE;
SELECT pg_temp.no_user();
DO $t$
DECLARE t record; v_n0 int; v_n1 int; v_ps public.platform_settings%ROWTYPE;
BEGIN
  SELECT * INTO t FROM t1383;
  SELECT * INTO v_ps FROM public.platform_settings WHERE id = 'default';
  ASSERT v_ps.id IS NOT NULL, 'J: harness: the platform settings row is missing before the section';
  -- The price column is NOT NULL and the singleton id is immutable
  -- (393), so a missing price is simulated the 393 way: backend
  -- context (auth.uid() IS NULL) deletes the row, clients cannot.
  DELETE FROM public.platform_settings WHERE id = 'default';
  BEGIN
    PERFORM public.platform_delivery_fee();
    RAISE EXCEPTION 'ZZ1383 J: a missing price resolved instead of raising';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'DELIVERY_FEE_MISSING%' THEN RAISE EXCEPTION 'J: wrong missing-price refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  BEGIN
    PERFORM public.resolve_delivery_fee(t.m50_id, 30.01, 31.01);
    RAISE EXCEPTION 'ZZ1383 J: the resolver priced with no default price';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'DELIVERY_FEE_MISSING%' THEN RAISE EXCEPTION 'J: wrong resolver refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  -- The mirror degrades to the 15 floor: a merchant write is not blocked
  -- by a pricing-config fault; only charging fails loud.
  UPDATE public.merchants SET is_open = is_open WHERE id = t.m50_id;
  ASSERT EXISTS(SELECT 1 FROM public.merchants WHERE id = t.m50_id AND delivery_fee = 15),
    'J: the mirror did not degrade to the 15 floor under a missing price';
  SELECT count(*) INTO v_n0 FROM public.orders WHERE user_id = t.cust_id;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM pg_temp.as_user(t.cust_id);
  BEGIN
    PERFORM public.create_order(t.m50_id,
      jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
      'zz1383 address', 30.01, 31.01, 'cash', null, null, 'zz1383-k4', null, 'Test Recipient', '+201012345678');
    RAISE EXCEPTION 'ZZ1383 J: create_order priced an order with no platform price';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'DELIVERY_FEE_MISSING%' THEN RAISE EXCEPTION 'J: wrong create_order refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  PERFORM set_config('role', 'none', true);
  PERFORM pg_temp.no_user();
  SELECT count(*) INTO v_n1 FROM public.orders WHERE user_id = t.cust_id;
  ASSERT v_n1 = v_n0, 'J: create_order wrote an order with no platform price';
  INSERT INTO public.platform_settings SELECT (v_ps).*;
  UPDATE public.platform_settings SET manual_delivery_price_egp = 0 WHERE id = 'default';
  BEGIN
    PERFORM public.platform_delivery_fee();
    RAISE EXCEPTION 'ZZ1383 J: a zero price resolved instead of raising';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'DELIVERY_FEE_INVALID%' THEN RAISE EXCEPTION 'J: wrong zero-price refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  UPDATE public.platform_settings SET manual_delivery_price_egp = 15 WHERE id = 'default';
  ASSERT public.platform_delivery_fee() = 15, 'J: the price did not restore to 15';
END $t$;

-- K: direct payment is bound to the resolver; the merchant cannot price
SET LOCAL ROLE authenticated;
DO $t$
DECLARE t record; v jsonb; v_def text; v_rows int := -1; v_err text := NULL;
BEGIN
  SELECT * INTO t FROM t1383;
  -- platform_settings is admin-readable only (564); read the stored
  -- limits as the harness, not as the anonymous authenticated role.
  PERFORM set_config('role','none',true);
  ASSERT EXISTS(SELECT 1 FROM public.platform_settings
                 WHERE id = (SELECT id FROM public.platform_settings ORDER BY id LIMIT 1)
                   AND direct_fee_min = 15 AND direct_fee_max = 15),
    'K: the stored direct limits are not bound to 15/15';
  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.as_user(t.mown_id);
  PERFORM pg_temp.assert_ctx(t.mown_id, 'authenticated');
  v := public.merchant_propose_delivery_fee(t.o_direct_id, 10);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'code' = 'FEE_OUT_OF_RANGE'
     AND (v->>'min')::numeric = 15 AND (v->>'max')::numeric = 15,
    'K: a direct quote under 15 was not refused at the resolved fee: ' || v::text;
  v := public.merchant_propose_delivery_fee(t.o_direct_id, 25);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'code' = 'FEE_OUT_OF_RANGE'
     AND (v->>'min')::numeric = 15 AND (v->>'max')::numeric = 15,
    'K: a direct quote above the resolved fee was not refused: ' || v::text;
  v := public.merchant_propose_delivery_fee(t.o_direct_id, 15);
  ASSERT (v->>'ok')::boolean AND (v->>'fee')::numeric = 15,
    'K: a direct quote at the resolved fee did not land: ' || v::text;
  -- The merchant has no pricing authority: a direct column write is
  -- refused (guard trigger, or RLS admits no row) and the value does
  -- not move either way.
  BEGIN
    UPDATE public.merchants SET delivery_fee = 99 WHERE id = t.m50_id;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err IS NOT NULL OR v_rows = 0,
    'K: a merchant wrote delivery_fee directly (' || COALESCE(v_rows::text,'?') || ' rows)';
  IF v_err IS NOT NULL THEN
    ASSERT v_err LIKE '%delivery_fee is managed by the admin RPCs%'
        OR v_err LIKE 'permission denied%',
      'K: wrong merchant-write refusal: ' || v_err;
  END IF;
  PERFORM set_config('role','none',true);
  ASSERT EXISTS(SELECT 1 FROM public.merchants WHERE id = t.m50_id AND delivery_fee = 15),
    'K: the merchant write moved the fee';
  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.as_user(t.owner_id);
  v := public.owner_set_direct_payment_limits(10, 30);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'code' = 'DELIVERY_FEE_FIXED',
    'K: direct limits under 15 were accepted: ' || v::text;
  v := public.owner_set_direct_payment_limits(15, 15);
  ASSERT (v->>'ok')::boolean, 'K: direct limits 15/15 were refused: ' || v::text;
  -- The idempotent checkout wrapper delegates; it is not a second
  -- pricing path.
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p
   WHERE p.proname = 'create_order_idempotent'
     AND p.pronamespace = 'public'::regnamespace LIMIT 1;
  ASSERT v_def IS NOT NULL, 'K: harness: create_order_idempotent is missing';
  ASSERT position('create_order(' in v_def) > 0,
    'K: create_order_idempotent does not delegate to create_order';
  ASSERT position('insert into public.orders' in lower(v_def)) = 0,
    'K: create_order_idempotent inserts orders itself - a second pricing path';
  -- The binding follows the price: at 18, a 15 quote is refused and an
  -- 18 quote lands.
  PERFORM public.admin_set_delivery_pricing('manual', 18);
  PERFORM pg_temp.as_user(t.mown_id);
  v := public.merchant_propose_delivery_fee(t.o_direct_id, 15);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'code' = 'FEE_OUT_OF_RANGE'
     AND (v->>'min')::numeric = 18 AND (v->>'max')::numeric = 18,
    'K: a stale 15 quote was not refused after the price moved to 18: ' || v::text;
  v := public.merchant_propose_delivery_fee(t.o_direct_id, 18);
  ASSERT (v->>'ok')::boolean AND (v->>'fee')::numeric = 18,
    'K: an 18 quote did not land after the price moved: ' || v::text;
  -- A NULL fee proposes the resolved fee itself: the merchant confirms
  -- the admin price, he does not set one.
  v := public.merchant_propose_delivery_fee(t.o_direct_id, NULL);
  ASSERT (v->>'ok')::boolean AND (v->>'fee')::numeric = 18,
    'K: a NULL-fee propose did not land at the resolved fee: ' || v::text;
  v := public.direct_payment_context(t.o_direct_id);
  ASSERT (v->>'resolved_delivery_fee')::numeric = 18,
    'K: direct_payment_context does not expose the resolved fee: ' || v::text;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_pricing('manual', 15);
END $t$;

-- L: scoped manual pricing - the most specific rule wins
DO $t$
DECLARE t record; v jsonb; r jsonb;
BEGIN
  SELECT * INTO t FROM t1383;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  v := public.admin_upsert_delivery_pricing_rule('region', NULL, t.reg_gov_id, 20);
  ASSERT (v->>'ok')::boolean, 'L: the governorate rule did not land: ' || v::text;
  ASSERT pg_temp.quote_fee(t.m50_id, -9.99, -19.99) = 20,
    'L: a village destination did not take the governorate rule';
  ASSERT pg_temp.quote_fee(t.m50_id, -9.85, -19.85) = 20,
    'L: a governorate-only destination did not take the governorate rule';
  v := public.admin_upsert_delivery_pricing_rule('region', NULL, t.reg_markaz_id, 22);
  ASSERT (v->>'ok')::boolean, 'L: the markaz rule did not land: ' || v::text;
  ASSERT pg_temp.quote_fee(t.m50_id, -9.99, -19.99) = 22,
    'L: the markaz rule did not beat the governorate rule';
  ASSERT pg_temp.quote_fee(t.m50_id, -9.85, -19.85) = 20,
    'L: a destination outside the markaz took the markaz rule';
  v := public.admin_upsert_delivery_pricing_rule('region', NULL, t.reg_village_id, 24);
  ASSERT (v->>'ok')::boolean, 'L: the village rule did not land: ' || v::text;
  ASSERT pg_temp.quote_fee(t.m50_id, -9.99, -19.99) = 24,
    'L: the village rule did not beat the markaz rule';
  ASSERT pg_temp.quote_fee(t.m50_id, -9.95, -19.95) = 22,
    'L: a markaz destination outside the village took the village rule';
  v := public.admin_upsert_delivery_pricing_rule('shop', t.m50_id, NULL, 25);
  ASSERT (v->>'ok')::boolean, 'L: the shop rule did not land: ' || v::text;
  ASSERT pg_temp.quote_fee(t.m50_id, -9.99, -19.99) = 25,
    'L: the shop rule did not beat the village rule';
  ASSERT pg_temp.quote_fee(t.m50_id, 0.0, 0.0) = 25,
    'L: the shop rule did not follow the shop to an outside destination';
  ASSERT pg_temp.quote_fee(t.m0_id, -9.99, -19.99) = 24,
    'L: another shop took the first shop''s rule';
  -- The display base follows the shop rule (shop sits in the village).
  ASSERT EXISTS(SELECT 1 FROM public.merchants_public pv WHERE pv.id = t.m50_id AND pv.delivery_fee = 25),
    'L: the public view did not follow the shop rule';
  -- A rule under the floor resolves to the floor.
  PERFORM public.admin_upsert_delivery_pricing_rule('shop', t.m50_id, NULL, 10);
  ASSERT pg_temp.quote_fee(t.m50_id, -9.99, -19.99) = 15,
    'L: a shop rule of 10 was not raised to the 15 floor';
  PERFORM public.admin_upsert_delivery_pricing_rule('shop', t.m50_id, NULL, 25);
  -- create_order charges the shop rule.
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.01, 31.01, 'cash', null, null, 'zz1383-k5', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 25
     AND (r->>'total_amount')::numeric = 125,
    'L: create_order did not charge the shop rule: ' || r::text;
  -- A merchant cannot write a rule.
  PERFORM pg_temp.as_user(t.mown_id);
  BEGIN
    PERFORM public.admin_upsert_delivery_pricing_rule('shop', t.m50_id, NULL, 30);
    RAISE EXCEPTION 'ZZ1383 L: a merchant wrote a pricing rule';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%SETTINGS_EDIT%' THEN
      RAISE EXCEPTION 'L: wrong merchant-rule refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  -- The gate split (UI HOLD): the rules list is an admin read list.
  -- The editor (owner) lists and writes; the read admin lists and
  -- reads the config but the write gate refuses him; a customer is
  -- refused the list itself.
  PERFORM pg_temp.as_user(t.adm_id);
  PERFORM pg_temp.assert_ctx(t.adm_id, 'authenticated');
  ASSERT public.is_admin(), 'L: harness: the read-admin fixture is not an admin';
  ASSERT NOT public.admin_can_edit_delivery_pricing(),
    'L: harness: the read admin passes the write gate - the split is not exercised';
  v := public.admin_list_delivery_pricing_rules();
  ASSERT jsonb_array_length(v) >= 1,
    'L: the read admin cannot list the pricing rules: ' || v::text;
  v := public.admin_get_delivery_pricing_config();
  ASSERT v->>'mode' = 'manual',
    'L: the read admin cannot read the pricing config: ' || v::text;
  BEGIN
    PERFORM public.admin_upsert_delivery_pricing_rule('shop', t.m50_id, NULL, 30);
    RAISE EXCEPTION 'ZZ1383 L: the read admin wrote a pricing rule';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%SETTINGS_EDIT%' THEN
      RAISE EXCEPTION 'L: wrong read-admin write refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  PERFORM pg_temp.as_user(t.cust_id);
  BEGIN
    PERFORM public.admin_list_delivery_pricing_rules();
    RAISE EXCEPTION 'ZZ1383 L: a customer listed the pricing rules';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'insufficient_privilege: admin required%' THEN
      RAISE EXCEPTION 'L: wrong customer list refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  -- Removing the rules returns the destination to the default.
  PERFORM pg_temp.as_user(t.owner_id);
  FOR v IN SELECT value FROM jsonb_array_elements(public.admin_list_delivery_pricing_rules()) LOOP
    PERFORM public.admin_delete_delivery_pricing_rule((v->>'id')::uuid);
  END LOOP;
  ASSERT pg_temp.quote_fee(t.m50_id, -9.99, -19.99) = 15,
    'L: the destination did not return to the default after rule removal';
  ASSERT pg_temp.quote_fee(t.m50_id, 0.0, 0.0) = 15,
    'L: an outside destination did not take the default';
END $t$;

-- M: google_auto - the server computes the price from distance
RESET ROLE;
SELECT pg_temp.no_user();
INSERT INTO public.delivery_pricing(service_type, base_fee, per_km, per_kg, minimum_fee, priority_multiplier, express_multiplier, currency, is_active)
  VALUES ('food_delivery', 10, 1, 0, 15, 1, 1.5, 'EGP', true)
  ON CONFLICT (service_type) DO UPDATE SET base_fee = 10, per_km = 1, minimum_fee = 15, is_active = true;
SET LOCAL ROLE authenticated;
DO $t$
DECLARE t record; v jsonb; r jsonb;
  v_h numeric; v_hav_fee numeric; v_eps numeric; v_km numeric; v_fee numeric;
  v_oid uuid; v_oid2 uuid; v_legacy uuid; v_rid uuid;
  v_n0 int; v_n1 int; v_f0 int; v_f1 int;
BEGIN
  SELECT * INTO t FROM t1383;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  v := public.admin_set_delivery_pricing('google_auto', NULL);
  ASSERT (v->>'delivery_pricing_mode') = 'google_auto',
    'M: the owner could not switch to google_auto: ' || v::text;
  v := public.admin_set_delivery_auto_rate(10, 1);
  ASSERT (v->>'ok')::boolean AND (v->>'base_fee')::numeric = 10 AND (v->>'per_km')::numeric = 1,
    'M: the owner could not set the automatic rate: ' || v::text;
  -- Negative rates are refused and the live rate does not move.
  BEGIN
    PERFORM public.admin_set_delivery_auto_rate(-1, 1);
    RAISE EXCEPTION 'ZZ1383 M: a negative base_fee was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'invalid_base_fee%' THEN RAISE EXCEPTION 'M: wrong negative-base refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  BEGIN
    PERFORM public.admin_set_delivery_auto_rate(10, -1);
    RAISE EXCEPTION 'ZZ1383 M: a negative per_km was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'invalid_per_km%' THEN RAISE EXCEPTION 'M: wrong negative-per_km refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  v := public.admin_get_delivery_pricing_config();
  ASSERT (v->>'base_fee')::numeric = 10 AND (v->>'per_km')::numeric = 1,
    'M: a refused negative rate moved the live rate: ' || v::text;
  -- No Google in CI (no Vault key): the straight-line fee is final
  -- and the failure is logged, never silent.
  PERFORM set_config('app.test_road_km', '', true);
  v_h := public.haversine_km(30.0, 31.0, 30.1, 31.1)::numeric;
  v_hav_fee := round(GREATEST(15, 10 + v_h));
  PERFORM set_config('role', 'none', true);
  SELECT count(*) INTO v_f0 FROM public.delivery_distance_failures
   WHERE dest_lat = 30.1 AND dest_lng = 31.1;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM pg_temp.as_user(t.owner_id);
  ASSERT pg_temp.quote_fee(t.m50_id, 30.1, 31.1) = v_hav_fee,
    'M: with Google unavailable the fee is not the final straight-line fee';
  PERFORM set_config('role', 'none', true);
  SELECT count(*) INTO v_f1 FROM public.delivery_distance_failures
   WHERE dest_lat = 30.1 AND dest_lng = 31.1;
  PERFORM set_config('role', 'authenticated', true);
  ASSERT v_f1 > v_f0, 'M: the Google failure was not logged';
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.1, 31.1, 'cash', null, null, 'zz1383-k6', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = v_hav_fee
     AND (r->>'total_amount')::numeric = 100 + v_hav_fee,
    'M: create_order did not store the final straight-line fee with Google down: ' || r::text;
  -- The test seam (this harness session is postgres; a merchant
  -- session could not use it) drives checkout pricing on a server
  -- road distance: 20 road km at 10 + 1/km prices at 30, final at
  -- checkout.
  PERFORM set_config('app.test_road_km', '20', true);
  PERFORM pg_temp.as_user(t.owner_id);
  ASSERT pg_temp.quote_fee(t.m50_id, 30.1, 31.1) = 30,
    'M: the seam road distance did not price the checkout fee at 30';
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.1, 31.1, 'cash', null, null, 'zz1383-k6b', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 30
     AND (r->>'total_amount')::numeric = 130,
    'M: create_order did not store the final road-distance fee: ' || r::text;
  v_oid := (r->>'order_id')::uuid;
  PERFORM set_config('role', 'none', true);
  PERFORM pg_temp.no_user();
  UPDATE public.orders SET driver_id = t.drv_id, status = 'preparing' WHERE id = v_oid;
  v_rid := gen_random_uuid();
  INSERT INTO public.rides(id, rider_id, driver_id, merchant_id, order_id, service_type, ride_type, status, payment_method, fare, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
  VALUES (v_rid, t.cust_id, t.drv_id, t.m50_id, v_oid, 'food_delivery', 'motorcycle', 'matched', 'cash', 30, 30.0, 31.0, 30.1, 31.1);
  PERFORM set_config('role', 'authenticated', true);
  -- Propose confirms the stored final fee and ignores every client
  -- input: an inflated price and distance, and a missing distance,
  -- all return the checkout fee.
  PERFORM pg_temp.as_user(t.mown_id);
  v := public.delivery_price_propose(v_oid, 999, 999);
  ASSERT (v->>'ok')::boolean AND (v->>'price')::numeric = 30,
    'M: propose with a client price/distance did not confirm the stored final fee: ' || v::text;
  v := public.delivery_price_propose(v_oid, NULL, NULL);
  ASSERT (v->>'ok')::boolean AND (v->>'price')::numeric = 30,
    'M: propose with no client distance did not confirm the stored final fee: ' || v::text;
  v := public.delivery_price_propose(v_oid, 1, 0);
  ASSERT (v->>'ok')::boolean AND (v->>'price')::numeric = 30,
    'M: propose with a zero client distance did not confirm the stored final fee: ' || v::text;
  ASSERT (SELECT delivery_price_proposed FROM public.orders WHERE id = v_oid) = 30,
    'M: the proposal did not record the stored final fee';
  PERFORM pg_temp.as_user(t.drv_uid);
  v := public.delivery_price_accept(v_oid);
  ASSERT (v->>'ok')::boolean AND (v->>'delivery_fee')::numeric = 30
     AND (v->>'total_amount')::numeric = 130,
    'M: auto accept did not confirm fee 30 / total 130: ' || v::text;
  -- The agreement never raises the total above the checkout total:
  -- a second order stored at 30, then the server distance moves to
  -- 25 km (computed 35) - propose and accept still land on 30/130.
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.1, 31.1, 'cash', null, null, 'zz1383-k6c', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 30,
    'M: harness: the second seam order did not store 30: ' || r::text;
  v_oid2 := (r->>'order_id')::uuid;
  PERFORM set_config('role', 'none', true);
  PERFORM pg_temp.no_user();
  UPDATE public.orders SET driver_id = t.drv_id, status = 'preparing' WHERE id = v_oid2;
  v_rid := gen_random_uuid();
  INSERT INTO public.rides(id, rider_id, driver_id, merchant_id, order_id, service_type, ride_type, status, payment_method, fare, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
  VALUES (v_rid, t.cust_id, t.drv_id, t.m50_id, v_oid2, 'food_delivery', 'motorcycle', 'matched', 'cash', 30, 30.0, 31.0, 30.1, 31.1);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('app.test_road_km', '25', true);
  PERFORM pg_temp.as_user(t.owner_id);
  ASSERT pg_temp.quote_fee(t.m50_id, 30.1, 31.1) = 35,
    'M: harness: the moved server distance did not compute 35';
  PERFORM pg_temp.as_user(t.mown_id);
  v := public.delivery_price_propose(v_oid2, NULL, 25);
  ASSERT (v->>'ok')::boolean AND (v->>'price')::numeric = 30,
    'M: propose raised the fee above the stored checkout fee: ' || v::text;
  PERFORM pg_temp.as_user(t.drv_uid);
  v := public.delivery_price_accept(v_oid2);
  ASSERT (v->>'ok')::boolean AND (v->>'delivery_fee')::numeric = 30
     AND (v->>'total_amount')::numeric = 130,
    'M: accept raised the total above the checkout total: ' || v::text;
  -- Window tolerances at a steep rate, so a hair under the straight
  -- line prices measurably differently from the straight line.
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_auto_rate(10, 10);
  v_hav_fee := round(GREATEST(15, 10 + 10 * v_h));
  v_eps := GREATEST(0.05, 0.01 * v_h);
  v_km := v_h - 0.9 * v_eps;
  v_fee := round(GREATEST(15, 10 + 10 * v_km));
  ASSERT v_fee <> v_hav_fee,
    'M: harness: the under-haversine seam fee must differ from the haversine fee or the tolerance assert proves nothing';
  PERFORM set_config('role', 'none', true);
  SELECT count(*) INTO v_f0 FROM public.delivery_distance_failures
   WHERE dest_lat = 30.1 AND dest_lng = 31.1 AND reason = 'OUT_OF_WINDOW';
  PERFORM set_config('role', 'authenticated', true);
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM set_config('app.test_road_km', v_km::text, true);
  ASSERT pg_temp.quote_fee(t.m50_id, 30.1, 31.1) = v_fee,
    'M: a road distance a hair under the straight line was not accepted inside the tolerance';
  PERFORM set_config('role', 'none', true);
  SELECT count(*) INTO v_f1 FROM public.delivery_distance_failures
   WHERE dest_lat = 30.1 AND dest_lng = 31.1 AND reason = 'OUT_OF_WINDOW';
  PERFORM set_config('role', 'authenticated', true);
  ASSERT v_f1 = v_f0, 'M: an in-tolerance road distance was logged as out of window';
  -- Above max(3x haversine, haversine + 2): straight-line fee, logged.
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM set_config('app.test_road_km', (GREATEST(3 * v_h, v_h + 2) + 5)::text, true);
  ASSERT pg_temp.quote_fee(t.m50_id, 30.1, 31.1) = v_hav_fee,
    'M: an out-of-window server distance did not fall back to the straight-line fee';
  PERFORM set_config('role', 'none', true);
  SELECT count(*) INTO v_f1 FROM public.delivery_distance_failures
   WHERE dest_lat = 30.1 AND dest_lng = 31.1 AND reason = 'OUT_OF_WINDOW';
  PERFORM set_config('role', 'authenticated', true);
  ASSERT v_f1 = v_f0 + 1, 'M: the out-of-window rejection was not logged';
  -- The haversine + 2 arm: on a sub-1km trip it, not 3x, is the
  -- binding cap, and a road distance between them is accepted.
  PERFORM pg_temp.as_user(t.owner_id);
  v_km := public.haversine_km(30.0, 31.0, 30.005, 31.005)::numeric;
  ASSERT v_km < 1, 'M: harness: the short-trip haversine must be under 1 km for the +2 arm to bind';
  PERFORM set_config('app.test_road_km', '2.5', true);
  ASSERT pg_temp.quote_fee(t.m50_id, 30.005, 31.005) = 35,
    'M: a road distance inside the haversine + 2 arm was not accepted';
  -- Whole-pound rounding: 10.40 + 1.25 * 20 = 35.40 before rounding.
  PERFORM public.admin_set_delivery_auto_rate(10.4, 1.25);
  PERFORM set_config('app.test_road_km', '20', true);
  v_fee := pg_temp.quote_fee(t.m50_id, 30.1, 31.1);
  ASSERT v_fee = 35 AND v_fee = trunc(v_fee),
    'M: the final automatic fee did not round to a whole pound: ' || v_fee::text;
  -- haversine 0 prices at the floored base, road ignored; a short
  -- trip is raised to the 15 floor.
  PERFORM public.admin_set_delivery_auto_rate(20, 1);
  PERFORM set_config('app.test_road_km', '1.5', true);
  ASSERT pg_temp.quote_fee(t.m50_id, 30.0, 31.0) = 20,
    'M: a zero-distance trip did not price at the floored base';
  PERFORM public.admin_set_delivery_auto_rate(10, 1);
  ASSERT pg_temp.quote_fee(t.m50_id, 30.01, 31.01) = 15,
    'M: a short automatic trip was not raised to the 15 floor';
  -- A pre-1383 order stored under 15 keeps the legacy agreement
  -- path: the computed fee is proposed and accepted (F2).
  PERFORM set_config('role', 'none', true);
  PERFORM pg_temp.no_user();
  v_legacy := gen_random_uuid();
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status, payment_method,
    subtotal, delivery_fee, discount, total_amount, delivery_address, delivery_latitude, delivery_longitude)
  VALUES (v_legacy, t.cust_id, t.m50_id, t.drv_id, 'preparing', 'pending', 'cash',
    100, 10, 0, 110, 'zz1383 address', 30.1, 31.1);
  v_rid := gen_random_uuid();
  INSERT INTO public.rides(id, rider_id, driver_id, merchant_id, order_id, service_type, ride_type, status, payment_method, fare, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
  VALUES (v_rid, t.cust_id, t.drv_id, t.m50_id, v_legacy, 'food_delivery', 'motorcycle', 'matched', 'cash', 10, 30.0, 31.0, 30.1, 31.1);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('app.test_road_km', '20', true);
  PERFORM pg_temp.as_user(t.mown_id);
  v := public.delivery_price_propose(v_legacy, 999, 999);
  ASSERT (v->>'ok')::boolean AND (v->>'price')::numeric = 30,
    'M: a legacy sub-15 order did not take the computed fee on the legacy path: ' || v::text;
  PERFORM pg_temp.as_user(t.drv_uid);
  v := public.delivery_price_accept(v_legacy);
  ASSERT (v->>'ok')::boolean AND (v->>'delivery_fee')::numeric = 30
     AND (v->>'total_amount')::numeric = 130,
    'M: legacy accept did not set fee 30 / total 130: ' || v::text;
  PERFORM set_config('app.test_road_km', '', true);
  -- A missing pricing row fails loud and writes no order.
  PERFORM set_config('role', 'none', true);
  PERFORM pg_temp.no_user();
  DELETE FROM public.delivery_pricing WHERE service_type = 'food_delivery';
  BEGIN
    PERFORM public.resolve_delivery_fee(t.m50_id, 30.1, 31.1);
    RAISE EXCEPTION 'ZZ1383 M: automatic pricing resolved with no pricing row';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'PRICING_UNAVAILABLE%' THEN RAISE EXCEPTION 'M: wrong missing-row refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  SELECT count(*) INTO v_n0 FROM public.orders WHERE user_id = t.cust_id;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM pg_temp.as_user(t.cust_id);
  BEGIN
    PERFORM public.create_order(t.m50_id,
      jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
      'zz1383 address', 30.1, 31.1, 'cash', null, null, 'zz1383-k7', null, 'Test Recipient', '+201012345678');
    RAISE EXCEPTION 'ZZ1383 M: create_order priced an order with no pricing row';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'PRICING_UNAVAILABLE%' THEN RAISE EXCEPTION 'M: wrong create_order refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  PERFORM set_config('role', 'none', true);
  PERFORM pg_temp.no_user();
  SELECT count(*) INTO v_n1 FROM public.orders WHERE user_id = t.cust_id;
  ASSERT v_n1 = v_n0, 'M: create_order wrote an order with no pricing row';
  INSERT INTO public.delivery_pricing(service_type, base_fee, per_km, per_kg, minimum_fee, priority_multiplier, express_multiplier, currency, is_active)
    VALUES ('food_delivery', 10, 1, 0, 15, 1, 1.5, 'EGP', true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_pricing('manual', 15);
  ASSERT pg_temp.quote_fee(t.m50_id, 30.1, 31.1) = 15,
    'M: the resolver did not return to the manual default after the mode flip back';
END $t$;

-- N: checkout quotes - the confirmed fee is the ceiling (F1/F2)
SET LOCAL ROLE authenticated;
DO $t$
DECLARE t record; r jsonb; v jsonb;
  v_h numeric; v_hav_fee numeric;
  v_qid uuid; v_qfee numeric; v_qfinal boolean;
  v_f0 int; v_f1 int; v_i int;
  v_src text; v_fetched timestamptz; v_fetched2 timestamptz;
BEGIN
  SELECT * INTO t FROM t1383;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  v := public.admin_set_delivery_pricing('google_auto', NULL);
  ASSERT (v->>'delivery_pricing_mode') = 'google_auto',
    'N: harness: the owner could not switch to google_auto: ' || v::text;
  PERFORM public.admin_set_delivery_auto_rate(10, 1);
  v_h := public.haversine_km(30.0, 31.0, 30.1, 31.1)::numeric;
  v_hav_fee := round(GREATEST(15, 10 + v_h));
  ASSERT v_hav_fee < 30,
    'N: harness: the straight-line fee must sit under the 30 road fee or the pending-recovery assert proves nothing';

  -- N1: across a pending recovery the charge equals the quote.
  -- The cold quote prices on the straight line (is_final false);
  -- the road response lands before create_order, and the charge
  -- still honors the confirmed straight-line fee.
  PERFORM set_config('app.test_road_km', 'pending:20', true);
  PERFORM pg_temp.as_user(t.cust_id);
  SELECT q.quote_id, q.fee, q.is_final INTO v_qid, v_qfee, v_qfinal
    FROM public.quote_delivery_fee(t.m50_id, 30.1, 31.1) q;
  ASSERT v_qfee = v_hav_fee AND NOT v_qfinal,
    'N1: the cold quote is not the pending straight-line fee: ' || COALESCE(v_qfee::text,'null') || '/' || COALESCE(v_qfinal::text,'null');
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.1, 31.1, 'cash', null, null, 'zz1383-k8', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = v_hav_fee
     AND (r->>'total_amount')::numeric = 100 + v_hav_fee,
    'N1: the charge rose above the confirmed quote across the pending recovery: ' || r::text;
  PERFORM set_config('role', 'none', true);
  ASSERT EXISTS(SELECT 1 FROM public.delivery_fee_quotes
                 WHERE id = v_qid AND consumed_at IS NOT NULL),
    'N1: the honored quote was not consumed by the order';
  PERFORM set_config('role', 'authenticated', true);

  -- N2: a re-quote after recovery confirms the road fee, and the
  -- order charges exactly that.
  PERFORM pg_temp.as_user(t.cust_id);
  SELECT q.quote_id, q.fee, q.is_final INTO v_qid, v_qfee, v_qfinal
    FROM public.quote_delivery_fee(t.m50_id, 30.1, 31.1) q;
  ASSERT v_qfee = 30 AND v_qfinal,
    'N2: the post-recovery quote is not the final road fee: ' || COALESCE(v_qfee::text,'null') || '/' || COALESCE(v_qfinal::text,'null');
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.1, 31.1, 'cash', null, null, 'zz1383-k9', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 30
     AND (r->>'total_amount')::numeric = 130,
    'N2: the order did not charge the confirmed road fee: ' || r::text;

  -- N3: a price move between quote and order never raises the
  -- charge above the quote; a drop still reaches the customer.
  PERFORM set_config('app.test_road_km', '20', true);
  SELECT q.quote_id, q.fee, q.is_final INTO v_qid, v_qfee, v_qfinal
    FROM public.quote_delivery_fee(t.m50_id, 30.1, 31.1) q;
  ASSERT v_qfee = 30 AND v_qfinal, 'N3: harness: the settled quote is not 30 final';
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_auto_rate(20, 1);
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.1, 31.1, 'cash', null, null, 'zz1383-k10', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 30,
    'N3: a rate rise between quote and order raised the charge above the quote: ' || r::text;
  SELECT q.quote_id, q.fee, q.is_final INTO v_qid, v_qfee, v_qfinal
    FROM public.quote_delivery_fee(t.m50_id, 30.1, 31.1) q;
  ASSERT v_qfee = 40, 'N3: harness: the raised-rate quote is not 40: ' || COALESCE(v_qfee::text,'null');
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_auto_rate(5, 1);
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.1, 31.1, 'cash', null, null, 'zz1383-k11', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 25,
    'N3: a rate drop between quote and order did not reach the customer: ' || r::text;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_auto_rate(10, 1);

  -- N4: an expired quote is ignored; the resolved fee stands.
  PERFORM pg_temp.as_user(t.cust_id);
  SELECT q.quote_id, q.fee, q.is_final INTO v_qid, v_qfee, v_qfinal
    FROM public.quote_delivery_fee(t.m50_id, 30.1, 31.1) q;
  ASSERT v_qfee = 30, 'N4: harness: the pre-expiry quote is not 30';
  PERFORM set_config('role', 'none', true);
  UPDATE public.delivery_fee_quotes SET expires_at = now() - interval '1 minute' WHERE id = v_qid;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_auto_rate(20, 1);
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.1, 31.1, 'cash', null, null, 'zz1383-k12', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 40,
    'N4: an expired quote still capped the charge: ' || r::text;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_auto_rate(10, 1);

  -- N5: a definitive Google failure is negative-cached: one log,
  -- no re-fetch on the next quote.
  PERFORM set_config('role', 'none', true);
  DELETE FROM public.delivery_distance_cache
   WHERE dest_lat = round(30.2::numeric, 5) AND dest_lng = round(31.2::numeric, 5);
  SELECT count(*) INTO v_f0 FROM public.delivery_distance_failures
   WHERE dest_lat = 30.2 AND dest_lng = 31.2 AND reason = 'ZERO_RESULTS';
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('app.test_road_km', 'zero', true);
  PERFORM pg_temp.as_user(t.cust_id);
  SELECT q.quote_id, q.fee, q.is_final INTO v_qid, v_qfee, v_qfinal
    FROM public.quote_delivery_fee(t.m50_id, 30.2, 31.2) q;
  ASSERT v_qfinal, 'N5: a definitive failure did not settle the quote as final';
  PERFORM set_config('role', 'none', true);
  SELECT source, fetched_at INTO v_src, v_fetched
    FROM public.delivery_distance_cache
   WHERE dest_lat = round(30.2::numeric, 5) AND dest_lng = round(31.2::numeric, 5);
  ASSERT v_src = 'negative:ZERO_RESULTS',
    'N5: the definitive failure was not negative-cached: ' || COALESCE(v_src,'null');
  SELECT count(*) INTO v_f1 FROM public.delivery_distance_failures
   WHERE dest_lat = 30.2 AND dest_lng = 31.2 AND reason = 'ZERO_RESULTS';
  ASSERT v_f1 = v_f0 + 1, 'N5: the definitive failure was not logged exactly once';
  PERFORM set_config('role', 'authenticated', true);
  SELECT q.quote_id, q.fee, q.is_final INTO v_qid, v_qfee, v_qfinal
    FROM public.quote_delivery_fee(t.m50_id, 30.2, 31.2) q;
  PERFORM set_config('role', 'none', true);
  SELECT fetched_at INTO v_fetched2
    FROM public.delivery_distance_cache
   WHERE dest_lat = round(30.2::numeric, 5) AND dest_lng = round(31.2::numeric, 5);
  SELECT count(*) INTO v_f1 FROM public.delivery_distance_failures
   WHERE dest_lat = 30.2 AND dest_lng = 31.2 AND reason = 'ZERO_RESULTS';
  ASSERT v_fetched2 = v_fetched AND v_f1 = v_f0 + 1,
    'N5: the negative cache did not short-circuit the second quote (re-fetch or re-log)';
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('app.test_road_km', '', true);

  -- N6: quotes are rate-limited per user.
  PERFORM pg_temp.as_user(t.drv_uid);
  FOR v_i IN 1 .. 60 LOOP
    PERFORM public.quote_delivery_fee(t.m50_id, 30.1, 31.1);
  END LOOP;
  BEGIN
    PERFORM public.quote_delivery_fee(t.m50_id, 30.1, 31.1);
    RAISE EXCEPTION 'ZZ1383 N6: the 61st quote in 5 minutes was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'DELIVERY_QUOTE_RATE_LIMITED%' THEN
      RAISE EXCEPTION 'N6: wrong rate-limit refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;

  -- N7: the preview surface is bounded - no raw resolver, no anon
  -- quote, no direct table reach.
  PERFORM pg_temp.as_user(t.cust_id);
  BEGIN
    PERFORM public.resolve_delivery_fee(t.m50_id, 30.1, 31.1);
    RAISE EXCEPTION 'ZZ1383 N7: a client executed the raw resolver';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> '42501' THEN
      RAISE EXCEPTION 'N7: wrong raw-resolver refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  BEGIN
    PERFORM public.quote_delivery_fee(t.m50_id, 999, 31.1);
    RAISE EXCEPTION 'ZZ1383 N7: an out-of-range destination was quoted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'DELIVERY_QUOTE_INVALID_COORDS%' THEN
      RAISE EXCEPTION 'N7: wrong invalid-coords refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  PERFORM set_config('role', 'anon', true);
  PERFORM pg_temp.no_user();
  BEGIN
    PERFORM public.quote_delivery_fee(t.m50_id, 30.1, 31.1);
    RAISE EXCEPTION 'ZZ1383 N7: anon quoted a delivery fee';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> '42501' THEN
      RAISE EXCEPTION 'N7: wrong anon quote refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  PERFORM set_config('role', 'authenticated', true);

  -- N8: a manual quote is honored across an admin price move.
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_pricing('manual', 15);
  PERFORM pg_temp.as_user(t.cust_id);
  SELECT q.quote_id, q.fee, q.is_final INTO v_qid, v_qfee, v_qfinal
    FROM public.quote_delivery_fee(t.m50_id, 30.01, 31.01) q;
  ASSERT v_qfee = 15 AND v_qfinal, 'N8: harness: the manual quote is not 15 final';
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_pricing('manual', 18);
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.01, 31.01, 'cash', null, null, 'zz1383-k13', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 15,
    'N8: an admin price move raised the charge above the manual quote: ' || r::text;
  SELECT q.quote_id, q.fee, q.is_final INTO v_qid, v_qfee, v_qfinal
    FROM public.quote_delivery_fee(t.m50_id, 30.01, 31.01) q;
  ASSERT v_qfee = 18, 'N8: harness: the moved-price quote is not 18';
  r := public.create_order(t.m50_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p50_id, 'quantity', 1)),
    'zz1383 address', 30.01, 31.01, 'cash', null, null, 'zz1383-k14', null, 'Test Recipient', '+201012345678');
  ASSERT (r->>'ok')::boolean AND (r->>'delivery_fee')::numeric = 18,
    'N8: the moved-price quote did not charge 18: ' || r::text;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM public.admin_set_delivery_pricing('manual', 15);
END $t$;

-- O: the food_delivery row cannot be written directly by a country
-- admin without the deliberate SETTINGS_EDIT grant (security F1,
-- 2026-12-15). The 356 FOR ALL policy admits him to the table, so
-- without the 1383 guard his UPDATE below lands (minimum_fee 500,
-- no audit row) - that is the red this section proves first.
RESET ROLE;
SELECT pg_temp.no_user();
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
  SELECT adm_id, reg_gov_id, 'descendants', owner_id FROM t1383;
INSERT INTO public.delivery_pricing(service_type, base_fee, per_km, per_kg, minimum_fee, priority_multiplier, express_multiplier, currency, is_active)
  VALUES ('food_delivery', 10, 1, 0, 15, 1, 1.5, 'EGP', true)
  ON CONFLICT (service_type) DO UPDATE SET base_fee = 10, per_km = 1, minimum_fee = 15, is_active = true;
INSERT INTO public.delivery_pricing(service_type, base_fee, per_km, per_kg, minimum_fee, priority_multiplier, express_multiplier, currency, is_active)
  VALUES ('courier', 12, 2, 0, 10, 1, 1.5, 'EGP', true)
  ON CONFLICT (service_type) DO UPDATE SET base_fee = 12, is_active = true;
SET LOCAL ROLE authenticated;
DO $t$
DECLARE t record; v jsonb; v_a0 int; v_a1 int; v_fee numeric;
BEGIN
  SELECT * INTO t FROM t1383;
  ASSERT public._is_country_admin_uid(t.adm_id),
    'O: harness: the read admin is not a country admin';
  PERFORM pg_temp.as_user(t.adm_id);
  PERFORM pg_temp.assert_ctx(t.adm_id, 'authenticated');
  ASSERT NOT public.admin_can_edit_delivery_pricing(),
    'O: harness: the country admin passes the write gate';
  BEGIN
    UPDATE public.delivery_pricing SET minimum_fee = 500
     WHERE service_type = 'food_delivery';
    RAISE EXCEPTION 'ZZ1383 O: a country admin without SETTINGS_EDIT updated the food_delivery row directly';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%SETTINGS_EDIT%' THEN
      RAISE EXCEPTION 'O: wrong direct-update refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  BEGIN
    DELETE FROM public.delivery_pricing WHERE service_type = 'food_delivery';
    RAISE EXCEPTION 'ZZ1383 O: a country admin without SETTINGS_EDIT deleted the food_delivery row directly';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%SETTINGS_EDIT%' THEN
      RAISE EXCEPTION 'O: wrong direct-delete refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  SELECT minimum_fee INTO v_fee FROM public.delivery_pricing
   WHERE service_type = 'food_delivery';
  ASSERT v_fee = 15, 'O: a refused direct write moved the food_delivery row';
  -- Other service rows keep their existing editing path.
  UPDATE public.delivery_pricing SET base_fee = 13
   WHERE service_type = 'courier';
  SELECT base_fee INTO v_fee FROM public.delivery_pricing
   WHERE service_type = 'courier';
  ASSERT v_fee = 13, 'O: the guard blocked a courier row write it does not scope';
  -- INSERT is guarded too: the owner removes the row (the gate
  -- passes him), the country admin cannot recreate it directly,
  -- and the RPC recreates it with its audit row.
  PERFORM pg_temp.as_user(t.owner_id);
  DELETE FROM public.delivery_pricing WHERE service_type = 'food_delivery';
  PERFORM pg_temp.as_user(t.adm_id);
  BEGIN
    INSERT INTO public.delivery_pricing(service_type, base_fee, per_km, per_kg, minimum_fee, priority_multiplier, express_multiplier, currency, is_active)
      VALUES ('food_delivery', 10, 1, 0, 500, 1, 1.5, 'EGP', true);
    RAISE EXCEPTION 'ZZ1383 O: a country admin without SETTINGS_EDIT inserted the food_delivery row directly';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%SETTINGS_EDIT%' THEN
      RAISE EXCEPTION 'O: wrong direct-insert refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  PERFORM set_config('role', 'none', true);
  SELECT count(*) INTO v_a0 FROM public.audit_log
   WHERE action = 'DELIVERY_AUTO_RATE_SET' AND resource = 'delivery_pricing'
     AND resource_id = 'food_delivery' AND actor = t.owner_id;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM pg_temp.as_user(t.owner_id);
  v := public.admin_set_delivery_auto_rate(12, 2);
  ASSERT (v->>'ok')::boolean AND (v->>'minimum_fee')::numeric = 15,
    'O: the RPC did not recreate the food_delivery row: ' || v::text;
  PERFORM set_config('role', 'none', true);
  SELECT count(*) INTO v_a1 FROM public.audit_log
   WHERE action = 'DELIVERY_AUTO_RATE_SET' AND resource = 'delivery_pricing'
     AND resource_id = 'food_delivery' AND actor = t.owner_id;
  ASSERT v_a1 = v_a0 + 1, 'O: the RPC rate set wrote no audit row';
  SELECT base_fee INTO v_fee FROM public.delivery_pricing
   WHERE service_type = 'food_delivery';
  ASSERT v_fee = 12, 'O: the RPC rate did not land on the food_delivery row';
  PERFORM set_config('role', 'authenticated', true);
END $t$;

RESET ROLE;
SELECT pg_temp.no_user();
SELECT 'PASS1383: admin-priced delivery - scoped rules or automatic distance pricing, minimum 15 everywhere, F2 stored fees stand, the merchant cannot price' result;
ROLLBACK;
