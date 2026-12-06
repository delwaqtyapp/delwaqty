-- 925: a money action that did not happen must not answer ok:true.
--
-- Proves, on the real schema, that each of the seven functions 925 changed now
-- answers ok:false with its named code when the switch it depends on is off, and
-- that the three it deliberately left alone still answer as they did:
--   §925a merchant refund        MERCHANT_INSURANCE_OFF
--   §925b merchant shortfall     MERCHANT_INSURANCE_OFF
--   §925c admin refusal          CAPTAIN_INSURANCE_OFF
--   §925d admin settle from cover CAPTAIN_INSURANCE_OFF
--   §925e captain accepts batch  CAPTAIN_INSURANCE_OFF
--   §925f captain reserves       CAPTAIN_INSURANCE_OFF
--   §925g under-insured captain  CAPTAIN_INSURANCE_OFF
--   §925h the unchanged three    order_insurance_cover applies=false and
--                                set_platform_feature unchanged=true still answer ok:true
--
-- Why this test exists in this shape: the old answers were ok:true, so a caller
-- that reads only `ok` - which is every caller we have, `_ok()` in
-- lib/features/insurance/data/insurance_api.dart throws only on ok != true -
-- rendered "nothing happened" as "done". Asserting the code, not just ok:false,
-- is what keeps the two refusal reasons apart: a merchant refund refused by the
-- merchant switch must not be reported as the captain switch.
--
-- Fixtures are 749's own SETUP block, reused verbatim so the regions, admins,
-- merchants and drivers are the ones the rest of the suite already builds.
-- Every fixture rolls back.
BEGIN;
SELECT plan(9);

SELECT lives_ok($setup$
DO $do$
DECLARE
  ow uuid := gen_random_uuid();
  ad uuid := gen_random_uuid();
  c uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  mu2 uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  dx uuid := gen_random_uuid();
  cu uuid := gen_random_uuid();
  rg_cairo uuid := gen_random_uuid();
  rg_alex uuid := gen_random_uuid();
  rg_v1 uuid := gen_random_uuid();
  rg_v2 uuid := gen_random_uuid();
  rg_country uuid := gen_random_uuid();
  adc uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
  v1 uuid := gen_random_uuid();
  v2 uuid := gen_random_uuid();
BEGIN
-- ══════════ SETUP ══════════
INSERT INTO auth.users(id,email)
SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,ad,c,mu,mu2,du,dx,cu]) z;
INSERT INTO public.users(id,email,full_name,role)
SELECT z, z::text||'@example.invalid','749 fixture','customer'
FROM unnest(ARRAY[ow,ad,c,mu,mu2,du,dx,cu]) z ON CONFLICT(id) DO NOTHING;
UPDATE public.users SET role='owner' WHERE id=ow;
UPDATE public.users SET role='admin' WHERE id=ad;
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true);
-- 557/601: the six money RPCs 749 adds need a country-scope region plus the
-- financial-settlement approve permission (the owner passes both by himself),
-- so the admin fixture carries both. §4x proves the grant is load-bearing.
INSERT INTO public.regions(id,code,type,name_ar,name_en) VALUES
  (rg_cairo, rg_cairo::text, 'governorate','القاهرة','Cairo'),
  (rg_alex,  rg_alex::text,  'governorate','الإسكندرية','Alexandria'),
  (rg_v1,    rg_v1::text,    'village','قرية ١','Village 1'),
  (rg_v2,    rg_v2::text,    'village','قرية ٢','Village 2');
-- The country root, deliberately older than every governorate so that
-- _ops_scope_region (oldest region with parent_region_id IS NULL) resolves an
-- account with no region to THIS row every time. Without it the four
-- governorates are all roots with one identical created_at and the resolver
-- picks among them arbitrarily.
INSERT INTO public.regions(id,code,type,name_ar,name_en,created_at)
VALUES (rg_country,'EG749','country','مصر','Egypt', now() - interval '1 day');
-- The region must exist before anything references it: 648 added
-- admin_region_assignments_region_id_fkey, so assigning a region first is a
-- 23503 in SETUP and every test in this file dies with it.
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
VALUES (ad, rg_cairo, 'descendants');
INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
VALUES (ad, 'FINANCIAL_SETTLEMENT_APPROVE', NULL, ow);
-- ad above is a CAIRO admin on purpose: §4z(a) proves a Cairo admin is refused
-- an Alexandria refund. The money RPCs that resolve an account with no region
-- fall back to the ROOT, and only a country-level admin covers it, so those
-- tests need an actor of their own. adc is that actor: assigned to the country
-- root with descendants, carrying the same unscoped grant.
INSERT INTO auth.users(id,email) VALUES (adc, adc::text||'@example.invalid');
INSERT INTO public.users(id,email,full_name,role)
VALUES (adc, adc::text||'@example.invalid','749 fixture country admin','admin')
ON CONFLICT (id) DO UPDATE SET role='admin';
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (adc, ow, true);
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
VALUES (adc, rg_country, 'descendants');
INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
VALUES (adc, 'FINANCIAL_SETTLEMENT_APPROVE', NULL, ow);
UPDATE public.users SET region_id=rg_cairo WHERE id IN (mu,du);
UPDATE public.users SET region_id=rg_alex  WHERE id IN (mu2,dx);
UPDATE public.users SET region_id=rg_v1    WHERE id=cu;
INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
VALUES (m1,mu,'749 store 1','active',true,0,0,15),
       (m2,mu2,'749 store 2','active',true,0,0,15);
INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
VALUES (d1,du,'749 captain 1',true,true,'verified'),
       (d2,dx,'749 captain 2',true,true,'verified');
INSERT INTO public.vehicles(id,driver_id,category,plate_number,is_active)
VALUES (v1,d1,'motorcycle','749-1',true), (v2,d2,'motorcycle','749-2',true);
UPDATE public.drivers SET status='online', location_updated_at=now(),
  current_latitude=0, current_longitude=0,
  accepts_deliveries=true, active_vehicle_id=v1 WHERE id=d1;
UPDATE public.drivers SET status='online', location_updated_at=now(),
  current_latitude=0, current_longitude=0,
  accepts_deliveries=true, active_vehicle_id=v2 WHERE id=d2;
-- 749 objects must exist (migration applied before this test runs).
IF to_regprocedure('public.captain_confirm_remittance_qr(text)') IS NULL THEN
  RAISE EXCEPTION '749: captain_confirm_remittance_qr(text) missing — apply migration 749 first';
END IF;
IF NOT EXISTS (SELECT 1 FROM information_schema.columns
  WHERE table_schema='public' AND table_name='driver_obligations'
  AND column_name='settled_via') THEN
  RAISE EXCEPTION '749: driver_obligations.settled_via missing';
END IF;
IF EXISTS (SELECT 1 FROM information_schema.columns
  WHERE table_schema='public' AND table_name='merchants'
  AND column_name='remittance_window_hours') THEN
  RAISE EXCEPTION '749: merchants.remittance_window_hours must NOT exist (fixed 2h, §4a)';
END IF;
-- Seed both captains' insurance directly (NOT via the top-up RPCs — §4l/§4m
-- test the RPC flow from zero and reset the accounts there first). The seed
-- exists so the §4d/§4e dispatch checks are not blocked by the capacity
-- check (§4m) before the RPC-funded balances exist.
INSERT INTO public.driver_insurance_accounts(driver_id,balance,reserved)
VALUES (d1,500,0),(d2,500,0)
ON CONFLICT (driver_id) DO UPDATE SET balance=500, reserved=0;
-- The suite exercises the insurance feature, so it turns it on explicitly. The
-- product default is false now (owner ruling 2026-12-05 20:42:55: there is no captain
-- top-up flow in the app and no single-order shortfall acceptance), and a suite
-- that leaned on the default would quietly stop testing the feature the day it
-- ships off.
UPDATE public.insurance_settings SET insurance_enabled = true WHERE id = 1;

-- DT-19: share the fixture ids with the section blocks.
CREATE TEMP TABLE _749_fx (k text PRIMARY KEY, v uuid);
INSERT INTO _749_fx (k, v) VALUES ('ow', ow), ('ad', ad), ('adc', adc), ('rg_country', rg_country), ('c', c), ('mu', mu), ('mu2', mu2), ('du', du), ('dx', dx), ('cu', cu), ('rg_cairo', rg_cairo), ('rg_alex', rg_alex), ('rg_v1', rg_v1), ('rg_v2', rg_v2), ('m1', m1), ('m2', m2), ('d1', d1), ('d2', d2), ('v1', v1), ('v2', v2);
END $do$;
$setup$, '749 SETUP');

SELECT lives_ok($s925a$
DO $do$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',(SELECT f.v FROM _749_fx f WHERE f.k='ow')::text,true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.set_platform_feature('insurance_captain', false, '925: captain off', true);
  PERFORM public.set_platform_feature('insurance_merchant', false, '925: merchant off', true);
  v := public.admin_settle_customer_refund_from_merchant_insurance(gen_random_uuid(), 10, '925 refund while merchant off');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean, true) THEN
    RAISE EXCEPTION '925a: the merchant refund answered ok while the merchant switch was off, got %', v::text;
  END IF;
  IF (v->>'code') IS DISTINCT FROM 'MERCHANT_INSURANCE_OFF' THEN
    RAISE EXCEPTION '925a: the merchant refund must refuse with MERCHANT_INSURANCE_OFF, got %', v::text;
  END IF;
END $do$;
$s925a$, '925a merchant refund refuses with MERCHANT_INSURANCE_OFF');

SELECT lives_ok($s925b$
DO $do$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',(SELECT f.v FROM _749_fx f WHERE f.k='mu')::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_accept_order_shortfall(gen_random_uuid());
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean, true) THEN
    RAISE EXCEPTION '925b: the shortfall acceptance answered ok while the merchant switch was off, got %', v::text;
  END IF;
  IF (v->>'code') IS DISTINCT FROM 'MERCHANT_INSURANCE_OFF' THEN
    RAISE EXCEPTION '925b: the shortfall must refuse with MERCHANT_INSURANCE_OFF, got %', v::text;
  END IF;
END $do$;
$s925b$, '925b merchant shortfall refuses with MERCHANT_INSURANCE_OFF');

SELECT lives_ok($s925c$
DO $do$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',(SELECT f.v FROM _749_fx f WHERE f.k='ow')::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refusal(gen_random_uuid(), 100, '925 refusal while captain off');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean, true) THEN
    RAISE EXCEPTION '925c: admin_settle_customer_refusal answered ok while the captain switch was off, got %', v::text;
  END IF;
  IF (v->>'code') IS DISTINCT FROM 'CAPTAIN_INSURANCE_OFF' THEN
    RAISE EXCEPTION '925c: admin_settle_customer_refusal must refuse with CAPTAIN_INSURANCE_OFF, got %', v::text;
  END IF;
END $do$;
$s925c$, '925c admin refusal refuses with CAPTAIN_INSURANCE_OFF');

SELECT lives_ok($s925d$
DO $do$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',(SELECT f.v FROM _749_fx f WHERE f.k='ow')::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_from_insurance(gen_random_uuid(), '925 settle while captain off');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean, true) THEN
    RAISE EXCEPTION '925d: admin_settle_from_insurance answered ok while the captain switch was off, got %', v::text;
  END IF;
  IF (v->>'code') IS DISTINCT FROM 'CAPTAIN_INSURANCE_OFF' THEN
    RAISE EXCEPTION '925d: admin_settle_from_insurance must refuse with CAPTAIN_INSURANCE_OFF, got %', v::text;
  END IF;
END $do$;
$s925d$, '925d admin settle from cover refuses with CAPTAIN_INSURANCE_OFF');

SELECT lives_ok($s925e$
DO $do$
DECLARE v jsonb; b uuid := gen_random_uuid();
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k='du');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k='d1');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k='m1');
BEGIN
  -- the batch is looked up before the switch check, so the refusal needs a real
  -- one: a batch assigned to this captain, awaiting acceptance.
  INSERT INTO public.delivery_batches(id, merchant_id, driver_id, status)
  VALUES (b, m1, d1, 'assigned');
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_accept_batch(b);
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean, true) THEN
    RAISE EXCEPTION '925e: driver_accept_batch answered ok while the captain switch was off, got %', v::text;
  END IF;
  IF (v->>'code') IS DISTINCT FROM 'CAPTAIN_INSURANCE_OFF' THEN
    RAISE EXCEPTION '925e: driver_accept_batch must refuse with CAPTAIN_INSURANCE_OFF, got %', v::text;
  END IF;
END $do$;
$s925e$, '925e captain accepts batch refuses with CAPTAIN_INSURANCE_OFF');

SELECT lives_ok($s925f$
DO $do$
DECLARE v jsonb; o uuid := gen_random_uuid();
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k='du');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k='d1');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k='m1');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k='c');
BEGIN
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,d1,'ready','pending','cash',100,15,115);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_reserve_for_order(o);
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean, true) THEN
    RAISE EXCEPTION '925f: driver_reserve_for_order answered ok while the captain switch was off, got %', v::text;
  END IF;
  IF (v->>'code') IS DISTINCT FROM 'CAPTAIN_INSURANCE_OFF' THEN
    RAISE EXCEPTION '925f: driver_reserve_for_order must refuse with CAPTAIN_INSURANCE_OFF, got %', v::text;
  END IF;
END $do$;
$s925f$, '925f captain reserves refuses with CAPTAIN_INSURANCE_OFF');

SELECT lives_ok($s925g$
DO $do$
DECLARE v jsonb;
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k='mu');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k='d1');
BEGIN
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_accept_underinsured_captain(gen_random_uuid(), d1);
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean, true) THEN
    RAISE EXCEPTION '925g: merchant_accept_underinsured_captain answered ok while the captain switch was off, got %', v::text;
  END IF;
  IF (v->>'code') IS DISTINCT FROM 'CAPTAIN_INSURANCE_OFF' THEN
    RAISE EXCEPTION '925g: merchant_accept_underinsured_captain must refuse with CAPTAIN_INSURANCE_OFF, got %', v::text;
  END IF;
END $do$;
$s925g$, '925g under-insured captain refuses with CAPTAIN_INSURANCE_OFF');

SELECT lives_ok($s925h$
DO $do$
DECLARE v jsonb; o uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,(SELECT f.v FROM _749_fx f WHERE f.k='c'),(SELECT f.v FROM _749_fx f WHERE f.k='m1'),
    (SELECT f.v FROM _749_fx f WHERE f.k='d1'),'ready','pending','cash',100,15,115);
  -- order_insurance_cover is a read: with the switch off the honest answer is
  -- ok:true, applies:false, and 925 must not have changed that.
  -- The caller has to be someone order_insurance_cover recognises: its first
  -- gate is merchant owner OR the driver OR a country admin, and everyone else
  -- gets NOT_FOUND (853:477-480). Called as the customer, this assertion was
  -- testing that gate, not the switch, and it failed for that reason.
  PERFORM set_config('request.jwt.claim.sub',(SELECT f.v FROM _749_fx f WHERE f.k='mu')::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.order_insurance_cover(o);
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '925h: order_insurance_cover must still answer ok:true, got %', v::text;
  END IF;
  IF COALESCE((v->>'applies')::boolean,true) THEN
    RAISE EXCEPTION '925h: order_insurance_cover must still answer applies=false with the switch off, got %', v::text;
  END IF;
  -- set_platform_feature is an idempotent set: setting the value it already has
  -- answers ok:true unchanged:true, and 925 must not have changed that either.
  PERFORM set_config('request.jwt.claim.sub',(SELECT f.v FROM _749_fx f WHERE f.k='ow')::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_captain', false, '925: already off', true);
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean,false) OR COALESCE((v->>'unchanged')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '925h: set_platform_feature must still answer ok:true unchanged:true, got %', v::text;
  END IF;
END $do$;
$s925h$, '925h the unchanged three still answer as they did');

SELECT * FROM finish();
ROLLBACK;
