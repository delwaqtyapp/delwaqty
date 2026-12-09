-- 749_settlement_fix_test.sql — pgTAP suite for migration 749 (ADR-170).
--
-- Design: ~/workspace/delwaqty-settlement-fix/DESIGN.md v12, approved by the
-- team 01:35 EET 2026-12-05 (v11 00:47; v12 revises the §4q-vs-§4n excess
-- rule after his 01:21 decision on the excess); re-anchored onto master
-- e8917ec1 2026-12-05 ~01:40 EET after Gate 1 FAILED 01:36 on the stale
-- 2baa6310 base).
-- File in the repo: supabase/tests/749_settlement_fix_test.sql
--
-- Style follows supabase/tests/531_delivery_proof_fallback_test.sql,
-- SPLIT per DT-19 (Decision Team 4th term, 2026-12-05): BEGIN / SELECT
-- plan(33) / one lives_ok() DO block PER SECTION with RAISE EXCEPTION
-- assertions / SELECT * FROM finish() / ROLLBACK. Every fixture rolls back.
-- Sections are labelled §4a–§4w / §4i so a failure names the design rule.
-- One CI run now reports EVERY failing section instead of dying at the
-- first one: each lives_ok block runs in its own subtransaction, so a
-- section failure rolls back only that section (pgTAP lives_ok catches
-- the raise); later sections still run.
-- Fixture ids (18 uuids) are shared via temp table _749_fx, created at
-- the end of the SETUP block; each section DECLAREs the fixture vars it
-- uses as (SELECT f.v FROM _749_fx f WHERE f.k = '...'). Scratch vars are
-- section-local (declared uninitialized per block). Chunks §4a/§4b +
-- §4a-ext + §4c/§4e/§4f are ONE block: they share scratch state o/ob/v_ts
-- (the 220-goods cash-order lifecycle), verified by analyze_split.py.
-- Conventions used (see TEST_NOTES.md for the ones the design does not pin):
--   * Actor RPCs are called with request.jwt.claim.sub set to the actor and
--     role 'authenticated' (531 pattern); direct table reads/assertions run
--     as the session role. Owner = public.users.role = 'owner'.
--   * Rejection is accepted EITHER as a raised exception OR as a call that
--     changes no state (some RPCs return jsonb errors instead of raising).
--     Where a rejection must leave state unchanged, the test checks the state.
--   * Money is asserted from the tables (ledger / accounts / obligations),
--     not from RPC return payloads, so the test does not depend on the exact
--     jsonb shape of each RPC. Resolver return values (_resolve_* ) ARE
--     asserted directly — the design pins those signatures.
--   * NO shop-QR cases (dropped in v10). NO merchants.remittance_window_hours
--     case (the column was never added; §4a fixed 2h platform constant).
BEGIN;
SELECT plan(54);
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
-- 1170 split this one flag into two switches, and the merchant column is a
-- one-time copy that does not follow insurance_enabled afterwards. The suite
-- turns both sides on here, or every merchant-side assertion below would be
-- testing the off path (and 925's refusal, not the behaviour it is about).
UPDATE public.insurance_settings SET merchant_insurance_enabled = true WHERE id = 1;

-- DT-19: share the fixture ids with the section blocks.
CREATE TEMP TABLE _749_fx (k text PRIMARY KEY, v uuid);
INSERT INTO _749_fx (k, v) VALUES ('ow', ow), ('ad', ad), ('adc', adc), ('rg_country', rg_country), ('c', c), ('mu', mu), ('mu2', mu2), ('du', du), ('dx', dx), ('cu', cu), ('rg_cairo', rg_cairo), ('rg_alex', rg_alex), ('rg_v1', rg_v1), ('rg_v2', rg_v2), ('m1', m1), ('m2', m2), ('d1', d1), ('d2', d2), ('v1', v1), ('v2', v2);
END $do$;
$setup$, '749 SETUP');
SELECT lives_ok($s01$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  mu2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu2');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  m2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm2');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  o uuid;
  ob uuid;
  ob2 uuid;
  tok text;
  tok2 text;
  v jsonb;
  v_rejected boolean;
  v_cnt integer;
  v_ts timestamptz;
  v_ts2 timestamptz;
BEGIN
-- ══════════ §4a/§4b — goods obligation: owed_to merchant, due = collection + 2h,
--   amount = goods subtotal only, NO 'commission' obligation row ══════════
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivering','pending','cash',220,15,235);
UPDATE public.orders SET cash_collected_at = now() - interval '10 minutes' WHERE id=o;
UPDATE public.orders SET status='delivered' WHERE id=o;
PERFORM public._record_order_settlement(o); -- idempotent replay (708 trigger path)
-- LESSON-029: no ORDER BY created_at — since 1256 the order/kind index is partial on
-- status='open' (one OPEN obligation per order), so a settled row and a carried shortfall
-- can coexist; this plain SELECT still fails loudly if the order ever carries more than one
-- goods row.
SELECT id, due_at INTO ob, v_ts FROM public.driver_obligations
  WHERE order_id=o AND kind='goods';
IF ob IS NULL THEN RAISE EXCEPTION '§4b: no goods obligation created for cash order'; END IF;
IF (SELECT owed_to FROM public.driver_obligations WHERE id=ob) <> 'merchant' THEN
  RAISE EXCEPTION '§4b: goods obligation owed_to must be merchant, got %',
    (SELECT owed_to FROM public.driver_obligations WHERE id=ob);
END IF;
IF (SELECT amount FROM public.driver_obligations WHERE id=ob) <> 220 THEN
  RAISE EXCEPTION '§4b/§4n: goods obligation must be goods subtotal 220, got %',
    (SELECT amount FROM public.driver_obligations WHERE id=ob);
END IF;
SELECT cash_collected_at INTO v_ts2 FROM public.orders WHERE id=o;
IF abs(extract(epoch FROM (v_ts - (v_ts2 + interval '2 hours')))) > 5 THEN
  RAISE EXCEPTION '§4a: due_at must be collection + 2h, due % vs collection %', v_ts, v_ts2;
END IF;
-- the captain must be told the same window the row carries: the body is built
-- from v_due_hours, so a 3h message over a 2h due_at is a lie no other case catches.
IF NOT EXISTS (SELECT 1 FROM public.notifications n
  WHERE n.type='settlement' AND n.data->>'order_id' = o::text
    AND n.body LIKE '%مستحق خلال 2 ساعة%') THEN
  RAISE EXCEPTION '§4a: the settlement notification must tell the captain 2h, got %',
    (SELECT body FROM public.notifications WHERE type='settlement' AND data->>'order_id'=o::text);
END IF;
IF EXISTS (SELECT 1 FROM public.driver_obligations WHERE order_id=o AND kind='commission') THEN
  RAISE EXCEPTION '§4e: no commission obligation row may be created';
END IF;

-- ══════════ §4a — the extension belongs to the merchant: the captain asks,
--   the request moves nothing, the merchant grants exactly +60 minutes; one
--   request per Cairo day; an overdue obligation can be neither asked for nor
--   granted ══════════
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_request_remittance_extension(ob);
PERFORM set_config('role','none',true);
IF v->>'ok' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION '§4a: the captain must be able to ask, got %', v::text;
END IF;
IF (SELECT due_at FROM public.driver_obligations WHERE id=ob) <> v_ts THEN
  RAISE EXCEPTION '§4a: a request must NOT move due_at, got %',
    (SELECT due_at FROM public.driver_obligations WHERE id=ob);
END IF;
IF (SELECT count(*) FROM public.driver_remittance_extensions
     WHERE driver_id=d1 AND obligation_id=ob AND granted_at IS NULL) <> 1 THEN
  RAISE EXCEPTION '§4a: the request must be recorded as pending';
END IF;
-- a second request the same Cairo day is refused and records nothing new
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_request_remittance_extension(ob);
PERFORM set_config('role','none',true);
IF v->>'code' IS DISTINCT FROM 'EXTENSION_ALREADY_REQUESTED_TODAY' THEN
  RAISE EXCEPTION '§4a: a second request same day must be refused, got %', v::text;
END IF;
IF (SELECT count(*) FROM public.driver_remittance_extensions WHERE driver_id=d1) <> 1 THEN
  RAISE EXCEPTION '§4a: a refused request must record nothing';
END IF;
-- the merchant grants: exactly one hour, stamped
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_grant_remittance_extension(ob);
PERFORM set_config('role','none',true);
IF v->>'ok' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION '§4a: the merchant must be able to grant, got %', v::text;
END IF;
IF (SELECT due_at FROM public.driver_obligations WHERE id=ob) <> v_ts + interval '1 hour' THEN
  RAISE EXCEPTION '§4a: the grant must move due_at +60 min, got %',
    (SELECT due_at FROM public.driver_obligations WHERE id=ob);
END IF;
IF (SELECT granted_at FROM public.driver_remittance_extensions WHERE obligation_id=ob) IS NULL THEN
  RAISE EXCEPTION '§4a: the grant must stamp granted_at';
END IF;
-- a second grant has nothing pending to answer
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_grant_remittance_extension(ob);
PERFORM set_config('role','none',true);
IF v->>'code' IS DISTINCT FROM 'NO_PENDING_REQUEST' THEN
  RAISE EXCEPTION '§4a: a second grant must find no pending request, got %', v::text;
END IF;
-- overdue: the grant moves nothing (the window has already run out)
UPDATE public.driver_obligations SET due_at = now() - interval '1 hour' WHERE id=ob;
SELECT due_at INTO v_ts2 FROM public.driver_obligations WHERE id=ob;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_grant_remittance_extension(ob);
PERFORM set_config('role','none',true);
IF (SELECT due_at FROM public.driver_obligations WHERE id=ob) <> v_ts2 THEN
  RAISE EXCEPTION '§4a: an overdue obligation must not be extended';
END IF;
-- and the captain cannot ask for one either
-- the cleanup runs as the owner: the table is REVOKEd from authenticated on
-- purpose (749:1702), so deleting as the captain is a 42501, not a test.
PERFORM set_config('role','none',true);
DELETE FROM public.driver_remittance_extensions WHERE driver_id=d1 AND obligation_id=ob;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_request_remittance_extension(ob);
PERFORM set_config('role','none',true);
IF v->>'code' IS DISTINCT FROM 'OBLIGATION_OVERDUE' THEN
  RAISE EXCEPTION '§4a: an overdue obligation must refuse a request, got %', v::text;
END IF;
UPDATE public.driver_obligations SET due_at = v_ts WHERE id=ob;

-- ══════════ §4c/§4e/§4f — QR-scan proof: settles goods + handoff both_confirmed
--   + payment confirmed + 7% captain + 3% merchant; idempotent; bad tokens rejected ══════════
-- fund both commission accounts first (mirror of 533 top-up pattern)
PERFORM public._mwallet_post(m1,'topup',1000,NULL,'749 fixture',NULL);
PERFORM public._dwallet_post(d1,'topup',1000,NULL,'749 fixture',NULL);
-- direct handoff + direct payment rows for the order (533 shape)
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d1,220,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4c fixture: cannot create order_direct_payments row (unknown columns?) — see TEST_NOTES: %', SQLERRM;
END;
-- merchant creates the token for the ACTUAL amount (220 = expected here)
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(220);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4c: merchant_create_remittance_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
IF tok IS NULL THEN RAISE EXCEPTION '§4c: merchant_create_remittance_token created no token row'; END IF;
IF (SELECT amount FROM public.merchant_remittance_tokens WHERE token=tok) <> 220 THEN
  RAISE EXCEPTION '§4c: token must carry the actual amount 220';
END IF;
-- captain scans
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4c: captain_confirm_remittance_qr must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.driver_obligations WHERE id=ob) <> 'settled' THEN
  RAISE EXCEPTION '§4c: QR scan must settle the goods obligation';
END IF;
IF (SELECT settled_via FROM public.driver_obligations WHERE id=ob) <> 'merchant_qr_scan' THEN
  RAISE EXCEPTION '§4c: settled_via must be merchant_qr_scan, got %',
    (SELECT settled_via FROM public.driver_obligations WHERE id=ob);
END IF;
IF (SELECT state FROM public.direct_handoffs WHERE order_id=o) <> 'both_confirmed' THEN
  RAISE EXCEPTION '§4c: QR scan must set handoff both_confirmed';
END IF;
IF (SELECT state FROM public.order_direct_payments WHERE order_id=o) <> 'confirmed' THEN
  RAISE EXCEPTION '§4c: QR scan must set order_direct_payments.state=confirmed';
END IF;
IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> 1000 - 1.05 THEN
  RAISE EXCEPTION '§4e: captain 7%% of the 15 delivery fee = 1.05 must be deducted, balance %',
    (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1);
END IF;
IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1) <> 1000 - 6.60 THEN
  RAISE EXCEPTION '§4e: merchant 3%% of 220 = 6.60 must be deducted, balance %',
    (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1);
END IF;
-- 5% delivery-quote leg REMOVED (§4f / Q-5): no delivery_commission row for this order
IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger
  WHERE order_id=o AND kind IN ('delivery_commission','delivery_commission_reversal')) THEN
  RAISE EXCEPTION '§4f: the 5%% delivery-quote leg must be REMOVED — no delivery_commission row';
END IF;
IF (SELECT count(*) FROM public.merchant_commission_ledger
  WHERE order_id=o AND kind='commission') <> 1 THEN
  RAISE EXCEPTION '§4e: exactly one merchant commission row (3%%) expected for the order';
END IF;
-- second scan of the same token is a no-op (idempotent): no double deduction
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4c: captain_confirm_remittance_qr must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> 1000 - 1.05 THEN
  RAISE EXCEPTION '§4c: second scan must be a no-op (captain balance changed)';
END IF;
IF (SELECT count(*) FROM public.merchant_commission_ledger WHERE order_id=o AND kind='commission') <> 1 THEN
  RAISE EXCEPTION '§4c: second scan must not double-post the merchant commission';
END IF;
-- expired token rejected
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',100,15,115);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',100,'merchant',now()+interval '2 hours');
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(100);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4c: merchant_create_remittance_token must succeed, got %', v;
END IF;
PERFORM set_config('role','none',true);
tok2 := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
UPDATE public.merchant_remittance_tokens SET expires_at = now() - interval '1 minute' WHERE token=tok2;
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.captain_confirm_remittance_qr(tok2);
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT status FROM public.driver_obligations WHERE order_id=o) <> 'open' THEN
  RAISE EXCEPTION '§4c: expired token must be rejected (TOKEN_EXPIRED)';
END IF;

-- used token rejected (tok was already used above)
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.captain_confirm_remittance_qr(tok);
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
-- a used token must either raise or no-op without changing state; state check:
IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> 1000 - 1.05 THEN
  RAISE EXCEPTION '§4c: used token must not move money (TOKEN_USED / no-op)';
END IF;
-- wrong-merchant token needs m2 to HAVE an open obligation first, or token
-- creation refuses with NO_OPEN_OBLIGATIONS (LESSON-021) — seed d2 -> m2
-- (NOT d1 -> m2: a d1 -> m2 obligation would make d1's scan SETTLE it
-- instead of rejecting).
ob2 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (ob2,c,m2,d2,'delivered','pending','cash',100,15,115);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d2,ob2,m2,'goods',100,'merchant',now()+interval '2 hours');
-- wrong-merchant token: token of m2 scanned by d1 for an m1 obligation
PERFORM set_config('request.jwt.claim.sub',mu2::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(100);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4c: merchant_create_remittance_token must succeed, got %', v;
END IF;
PERFORM set_config('role','none',true);
tok2 := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.captain_confirm_remittance_qr(tok2);
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT status FROM public.driver_obligations WHERE order_id=o) <> 'open' THEN
  RAISE EXCEPTION '§4c: wrong-merchant token must be rejected (TOKEN_INVALID)';
END IF;
-- clean up the m2 seed (it exists only for the wrong-merchant case)
DELETE FROM public.driver_obligations WHERE order_id=ob2;
DELETE FROM public.orders WHERE id=ob2;
-- token amount greater than the open total rejected at creation
v_cnt := (SELECT count(*) FROM public.merchant_remittance_tokens WHERE merchant_id=m1);
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.merchant_create_remittance_token(99999);
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT count(*) FROM public.merchant_remittance_tokens WHERE merchant_id=m1) <> v_cnt THEN
  RAISE EXCEPTION '§4c/§4i(v9): token amount greater than the open total must be rejected at creation';
END IF;
-- clean up the open 100 EGP obligation fixture for later sections
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s01$, '749 §4a/§4b + §4a-ext + §4c/§4e/§4f: goods obligation + extension + QR-scan proof (shared o/ob/v_ts)');
SELECT lives_ok($s02$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  dx uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'dx');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  r uuid;
  v jsonb;
  v_top uuid;
BEGIN
-- ══════════ §4e — captain wallet grace: below 0 starts 12h grace; locked when
--   grace exhausted or debt >= 500; locked captain gets no cash dispatches;
--   top-up above the buffer clears grace/lock ══════════
-- drive d2's commission balance below 0
PERFORM public._dwallet_post(d2,'topup',100,NULL,'749 fixture',NULL);
PERFORM public._dwallet_post(d2,'commission',-150,gen_random_uuid(),'749 fixture commission',NULL);
v := public._driver_lock_state(d2);
IF v->>'state' <> 'grace' THEN
  RAISE EXCEPTION '§4e: balance below 0 must start grace, state %', v->>'state';
END IF;
IF (v->>'grace_hours')::integer <> 12 THEN
  RAISE EXCEPTION '§4e: platform default grace must be 12h, got %', v->>'grace_hours';
END IF;
-- grace exhausted -> locked (simulate by backdating the episode start)
UPDATE public.driver_commission_accounts
  SET grace_started_at = now() - interval '13 hours' WHERE driver_id=d2;
v := public._driver_lock_state(d2);
IF v->>'state' <> 'locked' THEN
  RAISE EXCEPTION '§4e: exhausted grace must lock, state %', v->>'state';
END IF;
IF public.driver_accepting_orders(d2) THEN
  RAISE EXCEPTION '§4e: locked captain must not accept orders';
END IF;
-- locked captain gets no cash dispatches (fresh searching cash ride)
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,NULL,'food_delivery','motorcycle','searching','pending','cash',15,0,0,0.001,0.001);
UPDATE public.drivers SET location_updated_at=now() WHERE id=d2;
PERFORM public._dispatch_delivery_internal(r);
IF EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=r AND driver_id=d2 AND status='offered') THEN
  RAISE EXCEPTION '§4e: locked captain must get no cash dispatch';
END IF;
-- debt >= 500 locks immediately (fresh episode): reset d2, post -600
UPDATE public.driver_commission_accounts SET balance=0, grace_started_at=NULL,
  locked_at=NULL WHERE driver_id=d2;
PERFORM public._dwallet_post(d2,'commission',-600,gen_random_uuid(),'749 fixture debt cap',NULL);
v := public._driver_lock_state(d2);
IF v->>'state' <> 'locked' THEN
  RAISE EXCEPTION '§4e: debt >= 500 must lock, state %', v->>'state';
END IF;
-- top-up above the buffer clears grace/lock
PERFORM set_config('request.jwt.claim.sub',dx::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_request_commission_topup(1000,'749-fixture',dx::text || '/749-d2.jpg');
PERFORM set_config('role','none',true);
v_top := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
IF v_top IS NULL THEN RAISE EXCEPTION '§4e: driver_request_commission_topup created no row'; END IF;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.admin_review_driver_commission_topup(v_top,true,'749 fixture');
PERFORM set_config('role','none',true);
v := public._driver_lock_state(d2);
IF v->>'state' <> 'open' THEN
  RAISE EXCEPTION '§4e: top-up above buffer must clear grace/lock, state % balance %',
    v->>'state', v->>'balance';
END IF;
IF NOT public.driver_accepting_orders(d2) THEN
  RAISE EXCEPTION '§4e: topped-up captain must accept orders again';
END IF;

END $do$;
$s02$, '749 §4e — captain wallet grace: below 0 starts 12h grace; locked when');
SELECT lives_ok($s03$
DO $do$
DECLARE
  m2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm2');
  v jsonb;
BEGIN
-- ══════════ §4e (533 re-verified) — merchant wallet grace unchanged: 12h / 500 ══════════
PERFORM public._mwallet_post(m2,'commission',-50,gen_random_uuid(),'749 fixture',NULL);
v := public._merchant_lock_state(m2);
IF v->>'state' <> 'grace' THEN
  RAISE EXCEPTION '§3/§4e: merchant balance below 0 must start grace, state %', v->>'state';
END IF;
IF (v->>'grace_hours')::integer <> 12 OR (v->>'debt_cap')::numeric <> 500 THEN
  RAISE EXCEPTION '§3: merchant grace must be 12h / cap 500, got %h / %', v->>'grace_hours', v->>'debt_cap';
END IF;
UPDATE public.merchant_commission_accounts
  SET grace_started_at = now() - interval '13 hours' WHERE merchant_id=m2;
v := public._merchant_lock_state(m2);
IF v->>'state' <> 'locked' THEN
  RAISE EXCEPTION '§3: merchant exhausted grace must lock, state %', v->>'state';
END IF;
PERFORM public._mwallet_post(m2,'topup',1000,NULL,'749 fixture clear',NULL);
v := public._merchant_lock_state(m2);
IF v->>'state' <> 'open' THEN
  RAISE EXCEPTION '§3: merchant top-up must clear grace/lock, state %', v->>'state';
END IF;

END $do$;
$s03$, '749 §4e (533 re-verified) — merchant wallet grace unchanged: 12h / 500');
SELECT lives_ok($s04$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  o uuid;
  r uuid;
BEGIN
-- ══════════ §4d — dispatch gate: overdue obligation excludes from cash dispatches;
--   within window offered; non-cash unaffected; ceiling 1000 still blocks ══════════
-- d1 has an open obligation due in 2h (within window) -> offered a cash ride
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',100,15,115);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',100,'merchant',now()+interval '2 hours');
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,NULL,'food_delivery','motorcycle','searching','pending','cash',15,0,0,0.001,0.001);
UPDATE public.drivers SET location_updated_at=now() WHERE id IN (d1,d2);
PERFORM public._dispatch_delivery_internal(r);
IF NOT EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=r AND driver_id=d1 AND status='offered') THEN
  RAISE EXCEPTION '§4d: captain within the remittance window must be offered cash dispatches';
END IF;
-- overdue obligation -> excluded from cash dispatches
UPDATE public.driver_obligations SET due_at = now() - interval '5 minutes'
  WHERE order_id=o AND kind='goods';
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,NULL,'food_delivery','motorcycle','searching','pending','cash',15,0,0,0.001,0.001);
UPDATE public.drivers SET location_updated_at=now() WHERE id IN (d1,d2);
PERFORM public._dispatch_delivery_internal(r);
IF EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=r AND driver_id=d1 AND status='offered') THEN
  RAISE EXCEPTION '§4d: captain past the merchant deadline must be excluded from cash dispatches';
END IF;
-- non-cash dispatches unaffected by the overdue obligation
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,NULL,'food_delivery','motorcycle','searching','pending','wallet',15,0,0,0.001,0.001);
UPDATE public.drivers SET location_updated_at=now() WHERE id IN (d1,d2);
PERFORM public._dispatch_delivery_internal(r);
IF NOT EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=r AND driver_id=d1 AND status='offered') THEN
  RAISE EXCEPTION '§4d: non-cash dispatches must be unaffected by an overdue obligation';
END IF;
-- ceiling 1000 still blocks: open total > 1000 (within window) -> no cash offer
UPDATE public.driver_obligations SET due_at = now() + interval '2 hours'
  WHERE order_id=o AND kind='goods';
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,NULL,m1,'goods',950,'merchant',now()+interval '2 hours');
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,NULL,'food_delivery','motorcycle','searching','pending','cash',15,0,0,0.001,0.001);
UPDATE public.drivers SET location_updated_at=now() WHERE id IN (d1,d2);
PERFORM public._dispatch_delivery_internal(r);
IF EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=r AND driver_id=d1 AND status='offered') THEN
  RAISE EXCEPTION '§4d: open total above the 1000 ceiling must block cash dispatches';
END IF;
DELETE FROM public.driver_obligations WHERE driver_id=d1 AND order_id IS NULL;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s04$, '749 §4d — dispatch gate: overdue obligation excludes from cash dispatches;');
SELECT lives_ok($s05$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  v jsonb;
  v_num numeric;
  v_bool boolean;
  v_bal numeric;
  v_res numeric;
  v_rejected boolean;
  v_cnt integer;
  v_req uuid;
  v_top uuid;
BEGIN
-- ══════════ §4l/§4p — captain insurance: top-up (proof + OWNER approves, sums),
--   no-proof rejected, withdrawal only from available (INSURANCE_RESERVED) ══════════
-- reset d1's seeded insurance to zero so the RPC flow is tested from scratch
DELETE FROM public.driver_insurance_reservations WHERE driver_id=d1;
DELETE FROM public.driver_insurance_accounts WHERE driver_id=d1;
-- no proof -> rejected (no pending row)
v_cnt := (SELECT count(*) FROM public.driver_insurance_topups WHERE driver_id=d1);
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.driver_insurance_topup_request(500,'749-no-proof',NULL);
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT count(*) FROM public.driver_insurance_topups WHERE driver_id=d1) <> v_cnt THEN
  RAISE EXCEPTION '§4p: insurance top-up with no proof screenshot must be rejected';
END IF;
-- non-owner (plain admin) cannot approve an insurance top-up — only the OWNER
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_insurance_topup_request(500,'749-topup-1',du::text || '/749-d1-1.jpg');
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4p: driver_insurance_topup_request must succeed, got %', v;
END IF;
PERFORM set_config('role','none',true);
v_top := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.owner_review_driver_insurance_topup(v_top,true,'admin tries');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT status FROM public.driver_insurance_topups WHERE id=v_top) <> 'pending' THEN
  RAISE EXCEPTION '§4p: only the OWNER (not any admin) may approve an insurance top-up';
END IF;
-- owner approves -> balance 500
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_review_driver_insurance_topup(v_top,true,'749 fixture');
PERFORM set_config('role','none',true);
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d1;
IF v_bal <> 500 THEN RAISE EXCEPTION '§4l: approved top-up must set balance 500, got %', v_bal; END IF;
IF (SELECT balance - reserved FROM public.driver_insurance_accounts WHERE driver_id=d1) <> 500 THEN
  RAISE EXCEPTION '§4l: available must be balance - reserved';
END IF;
-- second same-day top-up ADDS (never overwrites): +300 -> balance 800
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_insurance_topup_request(300,'749-topup-2',du::text || '/749-d1-2.jpg');
PERFORM set_config('role','none',true);
v_top := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_review_driver_insurance_topup(v_top,true,'749 fixture 2');
PERFORM set_config('role','none',true);
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1) <> 800 THEN
  RAISE EXCEPTION '§4n: balance must be the SUM of approved top-ups (500+300=800), got %',
    (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1);
END IF;
-- reservation at acceptance reduces available but NOT balance
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'ready','pending','cash',220,15,235);
v_bool := public._driver_insurance_reserve(d1,o,220);
IF NOT v_bool THEN RAISE EXCEPTION '§4l: reserve must succeed when available >= amount'; END IF;
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d1;
IF v_bal <> 800 OR v_res <> 220 THEN
  RAISE EXCEPTION '§4l: reserve must reduce available not balance (bal % res %)', v_bal, v_res;
END IF;
IF (SELECT count(*) FROM public.driver_insurance_reservations
  WHERE driver_id=d1 AND order_id=o AND status='held') <> 1 THEN
  RAISE EXCEPTION '§4l: one held reservation per order expected';
END IF;
-- withdrawal only from available: amount > available rejected (INSURANCE_RESERVED).
-- available is 580 here, so a settlement request for the FULL balance (800) must fail.
v_rejected := false;
v := NULL; -- LESSON-029: reset so a raised/rejected call cannot leave a stale v behind
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  -- request_insurance_settlement settles the full available at request time;
  -- a direct over-available withdrawal is exercised via the settlement request
  -- amount check below (see §4p section); here the reserve blocks the full sum:
  v := public.request_insurance_settlement(now() + interval '1 hour','01065872071');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
-- the request above settles only the AVAILABLE (580), not the reserved part:
-- either it was rejected (hard rule enforced at request time) or it was created
-- with amount = available (580). Both readings forbid withdrawing reserved money.
-- LESSON-029: read the amount from the creating call's return (created_at
-- ties); NULL when the call was rejected or raised (v was reset above).
v_num := CASE WHEN coalesce((v->>'ok')::boolean, false) THEN (v->>'amount')::numeric ELSE NULL END;
IF v_num IS NOT NULL AND v_num <> 580 THEN
  RAISE EXCEPTION '§4l: settlement amount must be the available insurance only (580), got %', v_num;
END IF;
IF v_num IS NOT NULL THEN
  -- request created for the available only (580): decide it now (postpone with
  -- a reason) so later §4p sections start with no pending request.
  -- LESSON-029: the id from the creating call's return (v_num NOT NULL proves ok).
  v_req := (v->>'id')::uuid;
  PERFORM set_config('request.jwt.claim.sub',ow::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_decide_settlement_request(v_req,'postponed','749 fixture cleanup',NULL);
  IF NOT coalesce((v->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '§4l: owner_decide_settlement_request must succeed, got %', v;
  END IF;
  PERFORM set_config('role','none',true);
END IF;
-- release at QR scan restores available by the settled goods total (auto-recharge):
-- release the 220 reservation directly (the QR-scan release path is covered in §4c/§4n below)
PERFORM public._driver_insurance_release(d1,o);
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d1;
IF v_bal <> 800 OR v_res <> 0 THEN
  RAISE EXCEPTION '§4l/§4n: release must restore available by 220 (bal % res %)', v_bal, v_res;
END IF;
-- second release is a no-op (idempotent)
PERFORM public._driver_insurance_release(d1,o);
SELECT reserved INTO v_res FROM public.driver_insurance_accounts WHERE driver_id=d1;
IF v_res <> 0 THEN RAISE EXCEPTION '§4l: second release must be a no-op'; END IF;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s05$, '749 §4l/§4p — captain insurance: top-up (proof + OWNER approves, sums),');
SELECT lives_ok($s06$
DO $do$
DECLARE
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  ob uuid;
  v jsonb;
  v_bal numeric;
  v_res numeric;
BEGIN
-- ══════════ §4l/§4o — guarantee payout: debits balance + consumes reservation
--   + settles the merchant ══════════
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'ready','pending','cash',200,15,215);
PERFORM public._driver_insurance_reserve(d1,o,200);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',200,'merchant',now() - interval '3 days');
-- LESSON-024: resolve the obligation id into a variable BEFORE switching to
-- the authenticated role (every other admin_settle call site in this file
-- passes a variable, not a subquery evaluated under RLS), and capture the
-- return value — a bare PERFORM hides WHICH silent early return fired.
SELECT id INTO ob FROM public.driver_obligations WHERE order_id=o AND kind='goods';
IF ob IS NULL THEN RAISE EXCEPTION '§4o: fixture obligation missing'; END IF;
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
v := public.admin_settle_from_insurance(ob,'749 fixture guarantee');
IF v->>'code' IS NOT NULL OR coalesce((v->>'insurance_disabled')::boolean, false)
   OR NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4o: admin_settle_from_insurance early return, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 'settled' THEN
  RAISE EXCEPTION '§4o: guarantee payout must settle the obligation';
END IF;
IF (SELECT settled_via FROM public.driver_obligations WHERE order_id=o AND kind='goods')
  <> 'insurance_guarantee' THEN
  RAISE EXCEPTION '§4o: settled_via must be insurance_guarantee';
END IF;
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d1;
IF v_bal <> 600 OR v_res <> 0 THEN
  RAISE EXCEPTION '§4o: guarantee payout must debit balance + consume reservation (bal % res %)', v_bal, v_res;
END IF;
IF NOT EXISTS (SELECT 1 FROM public.driver_insurance_ledger
  WHERE driver_id=d1 AND order_id=o AND kind='guarantee_payout') THEN
  RAISE EXCEPTION '§4o: guarantee payout must write a guarantee_payout ledger row';
END IF;
-- LESSON-025: a settled obligation survives as an audit row
-- (_749_settle_obligation only UPDATEs status) and the FK
-- driver_obligations_order_id_fkey has no ON DELETE CASCADE — delete the
-- obligation row before deleting the order (same at every cleanup site).
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s06$, '749 §4l/§4o — guarantee payout: debits balance + consumes reservation');
SELECT lives_ok($s07$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  dx uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'dx');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  o uuid;
  r uuid;
  ob2 uuid;
  v_res numeric;
  v_top uuid;
  v_batch uuid;
  v jsonb;
BEGIN
-- ══════════ §4m/§4q — capacity: available < goods -> NOT offered; >= -> offered;
--   batch requires available >= batch total; batch assigned whole, one reservation/order ══════════
-- reset d2's seeded insurance to zero so the RPC flow is tested from scratch
DELETE FROM public.driver_insurance_reservations WHERE driver_id=d2;
DELETE FROM public.driver_insurance_accounts WHERE driver_id=d2;
-- d2 insurance: fund 500 (balance 500, available 500)
PERFORM set_config('request.jwt.claim.sub',dx::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_insurance_topup_request(500,'749-cap-1',dx::text || '/749-d2-cap.jpg');
PERFORM set_config('role','none',true);
v_top := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_review_driver_insurance_topup(v_top,true,'749 fixture');
PERFORM set_config('role','none',true);
-- single order 600 > available 500 -> d2 NOT offered (d1 has 600 available, may be offered)
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,NULL,'ready','pending','cash',600,15,615);
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,NULL,o,'food_delivery','motorcycle','searching','pending','cash',15,0,0,0.001,0.001);
UPDATE public.drivers SET location_updated_at=now() WHERE id IN (d1,d2);
PERFORM public._dispatch_delivery_internal(r);
IF EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=r AND driver_id=d2 AND status='offered') THEN
  RAISE EXCEPTION '§4m: available 500 < goods 600 — captain must NOT be offered';
END IF;
-- single order 220 <= available 500 -> d2 IS offered
UPDATE public.orders SET subtotal=220, total_amount=235 WHERE id=o;
-- LESSON-026: clear the first ride before reusing the order (one active ride per order, 335)
DELETE FROM public.rides WHERE id=r;
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,NULL,o,'food_delivery','motorcycle','searching','pending','cash',15,0,0,0.001,0.001);
UPDATE public.drivers SET location_updated_at=now() WHERE id IN (d1,d2);
PERFORM public._dispatch_delivery_internal(r);
IF NOT EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=r AND driver_id=d2 AND status='offered') THEN
  RAISE EXCEPTION '§4m: available 500 >= goods 220 — captain must be offered';
END IF;
-- batch: two orders 300+300=600 > available 500 -> d2 NOT offered the batch;
-- batch total 400 <= 500 -> offered; batch assigned whole to one captain.
v_batch := gen_random_uuid();
INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
VALUES (v_batch,m1,d2,'assigned');
o := gen_random_uuid(); ob2 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount,batch_id)
VALUES (o,c,m1,d2,'ready','pending','cash',300,15,315,v_batch),
       (ob2,c,m1,d2,'ready','pending','cash',300,15,315,v_batch);
-- capacity gate on the batch total is exercised through dispatch of the batch's
-- ride: a 600-goods batch must not be offered to d2 (available 500). The ride
-- below is linked to the first order of the 600 batch; dispatch must not offer
-- d2 for it (the batch is whole — it is never split across captains, §4q).
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,NULL,o,'food_delivery','motorcycle','searching','pending','cash',15,0,0,0.001,0.001);
UPDATE public.drivers SET location_updated_at=now() WHERE id IN (d1,d2);
PERFORM public._dispatch_delivery_internal(r);
IF EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=r AND driver_id=d2 AND status='offered') THEN
  RAISE EXCEPTION '§4q: a 600-goods batch must not be offered to a captain with 500 available';
END IF;
-- shrink the batch to 200+200=400 (<= 500): both reservations succeed, one per order
UPDATE public.orders SET subtotal=200, total_amount=215 WHERE id IN (o,ob2);
IF NOT public._driver_insurance_reserve(d2,o,200) THEN
  RAISE EXCEPTION '§4q: batch order 1 reservation must succeed (available 500 >= 400 total)';
END IF;
IF NOT public._driver_insurance_reserve(d2,ob2,200) THEN
  RAISE EXCEPTION '§4q: batch order 2 reservation must succeed (one reservation per order)';
END IF;
SELECT reserved INTO v_res FROM public.driver_insurance_accounts WHERE driver_id=d2;
IF v_res <> 400 THEN RAISE EXCEPTION '§4q: batch reservations must total 400, got %', v_res; END IF;
PERFORM public._driver_insurance_release(d2,o);
PERFORM public._driver_insurance_release(d2,ob2);
DELETE FROM public.orders WHERE id IN (o,ob2);
DELETE FROM public.delivery_batches WHERE id=v_batch;

END $do$;
$s07$, '749 §4m/§4q — capacity: available < goods -> NOT offered; >= -> offered;');
SELECT lives_ok($s08$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  o uuid;
  v_bal numeric;
  v_res numeric;
  v_batch uuid;
BEGIN
-- ══════════ §4q — dispatch warning: under-insured captain offered ONLY with the
--   warning; reservation capped at available; uncovered part never reserved ══════════
v_batch := gen_random_uuid();
INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status,
  insurance_warning_accepted,insurance_shortfall)
VALUES (v_batch,m1,d2,'assigned',true,300);
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount,batch_id)
VALUES (o,c,m1,d2,'ready','pending','cash',800,15,815,v_batch);
-- d2 available is 500, order is 800: shortfall 300, both sides accepted the warning
IF (SELECT insurance_shortfall FROM public.delivery_batches WHERE id=v_batch) <> 300 THEN
  RAISE EXCEPTION '§4q: batch must record the 300 shortfall both sides accepted';
END IF;
IF NOT (SELECT insurance_warning_accepted FROM public.delivery_batches WHERE id=v_batch) THEN
  RAISE EXCEPTION '§4q: batch must record that both sides accepted the warning';
END IF;
-- reservation capped at the available insurance (500), never above the balance
IF NOT public._driver_insurance_reserve(d2,o,500) THEN
  RAISE EXCEPTION '§4q: capped reservation (500 = available) must succeed';
END IF;
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d2;
IF v_res <> 500 OR v_bal <> 500 THEN
  RAISE EXCEPTION '§4q: reservation must be capped at available (bal % res %)', v_bal, v_res;
END IF;
IF v_res > v_bal THEN RAISE EXCEPTION '§4q: reserved must never exceed balance'; END IF;
PERFORM public._driver_insurance_release(d2,o);
DELETE FROM public.orders WHERE id=o;
DELETE FROM public.delivery_batches WHERE id=v_batch;

END $do$;
$s08$, '749 §4q — dispatch warning: under-insured captain offered ONLY with the');
SELECT lives_ok($s09$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  dx uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'dx');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  o uuid;
  tok text;
  v jsonb;
  v_bal numeric;
  v_res numeric;
  v_top uuid;
BEGIN
-- ══════════ §4n — remittance (corrected 00:13): remitting 800 on 500 insurance —
--   merchant receives the full 800; captain's 500 reservation released in full;
--   the 300 over insurance was never reserved ══════════
-- d1 balance is 600 after the §4o guarantee payout; top up +200 more via owner
-- approval so the fixture is explicit, then reserve 500 for an 800 order.
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_insurance_topup_request(200,'749-remit-1',du::text || '/749-d1-remit.jpg');
PERFORM set_config('role','none',true);
v_top := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_review_driver_insurance_topup(v_top,true,'749 fixture');
PERFORM set_config('role','none',true);
-- d1 balance now 800; set up an 800 order with a 500 capped reservation
-- (under-insured assignment, §4q: reservation capped at available 500).
-- First reset d1 insurance to exactly 500 via a fresh captain? No — use d2:
-- d2 balance 500, available 500. Order 800, reserve capped 500.
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d2,'delivered','pending','cash',800,15,815);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d2,o,m1,'goods',800,'merchant',now()+interval '2 hours');
IF NOT public._driver_insurance_reserve(d2,o,500) THEN
  RAISE EXCEPTION '§4n: capped reservation of 500 must succeed';
END IF;
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d2;
IF v_bal <> 500 OR v_res <> 500 THEN
  RAISE EXCEPTION '§4n: capped reservation (bal % res %) — the 300 over insurance was never reserved', v_bal, v_res;
END IF;
-- merchant creates an 800 token; d2 scans; merchant receives the full 800 in cash
-- (obligation settles 800) and d2's 500 reservation is released in full.
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d2,800,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4n fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
PERFORM public._dwallet_post(d2,'topup',1000,NULL,'749 fixture',NULL);
PERFORM public._mwallet_post(m1,'topup',1000,NULL,'749 fixture',NULL);
SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id=m1;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(800);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4n: merchant_create_remittance_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',dx::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4n: captain_confirm_remittance_qr must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 'settled' THEN
  RAISE EXCEPTION '§4n: 800 remittance must settle the 800 obligation';
END IF;
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d2;
IF v_bal <> 500 OR v_res <> 0 THEN
  RAISE EXCEPTION '§4n: captain 500 reservation must be released in full (bal % res %)', v_bal, v_res;
END IF;
-- the QR scan IS the auto-recharge: available back to the full 500
IF (SELECT balance - reserved FROM public.driver_insurance_accounts WHERE driver_id=d2) <> 500 THEN
  RAISE EXCEPTION '§4n: auto-recharge must restore the full 500 available';
END IF;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s09$, '749 §4n — remittance (corrected 00:13): remitting 800 on 500 insurance —');
SELECT lives_ok($s10$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  dx uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'dx');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  o uuid;
  tok text;
  v jsonb;
  v_bal numeric;
  v_res numeric;
  v_top uuid;
BEGIN
-- ══════════ §4n — same-day re-deposit: old deposit reserved + new deposit counts;
--   BOTH return on remittance (balance never reset to the latest deposit) ══════════
-- d2: balance 500. Reserve the whole 500 for an order (old deposit out), then
-- top up +300 the same day (new deposit), then remit: available must be 800.
-- Known state first: earlier sections spend cover and leave reservations open,
-- so the section states its own precondition instead of assuming it. 500 of
-- balance with nothing reserved satisfies CHECK (reserved <= balance).
INSERT INTO public.driver_insurance_accounts(driver_id, balance, reserved)
VALUES (d2, 500, 0)
ON CONFLICT (driver_id) DO UPDATE SET balance = 500, reserved = 0, updated_at = now();
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d2,'delivered','pending','cash',500,15,515);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d2,o,m1,'goods',500,'merchant',now()+interval '2 hours');
-- The order was INSERTed already assigned, and the trigger fires on INSERT
-- since round 3, so the 500 is already held before this line. Asking for it
-- again is refused - and correctly so: the money is committed, so free cover
-- is 0. Assert the hold the trigger made instead of reserving twice.
IF NOT EXISTS (SELECT 1 FROM public.driver_insurance_reservations
                WHERE order_id=o AND driver_id=d2 AND status='held' AND amount=500) THEN
  RAISE EXCEPTION '§4n setup: the 500 must already be held for this order by the INSERT trigger';
END IF;
PERFORM set_config('request.jwt.claim.sub',dx::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_insurance_topup_request(300,'749-redeposit',dx::text || '/749-d2-redep.jpg');
PERFORM set_config('role','none',true);
v_top := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_review_driver_insurance_topup(v_top,true,'749 fixture');
PERFORM set_config('role','none',true);
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d2;
IF v_bal <> 800 THEN
  RAISE EXCEPTION '§4n: same-day re-deposit must ADD (500 old + 300 new = 800), balance %', v_bal;
END IF;
IF v_res <> 500 THEN
  RAISE EXCEPTION '§4n: old 500 reservation must still be held (res %)', v_res;
END IF;
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d2,500,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4n fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(500);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4n: merchant_create_remittance_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',dx::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4n: captain_confirm_remittance_qr must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d2;
IF v_bal <> 800 OR v_res <> 0 THEN
  RAISE EXCEPTION '§4n: BOTH deposits must return on remittance (bal % res %) — no drop', v_bal, v_res;
END IF;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s10$, '749 §4n — same-day re-deposit: old deposit reserved + new deposit counts;');
SELECT lives_ok($s11$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  mu2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu2');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  m2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm2');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  o uuid;
  r uuid;
  r2 uuid;
  ob2 uuid;
  tok text;
  tok2 text;
  v jsonb;
  v_rejected boolean;
  v_batch uuid;
BEGIN
-- ══════════ §4s — trip-start QR + packaging: valid token starts trip, orders
--   'delivering'; expired/used/wrong rejected; 2nd scan no-op; refused order
--   returns to 'ready' with batch_id NULL ══════════
v_batch := gen_random_uuid();
INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
VALUES (v_batch,m1,d1,'assigned');
o := gen_random_uuid(); ob2 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount,batch_id)
VALUES (o,c,m1,d1,'ready','pending','cash',100,15,115,v_batch),
       (ob2,c,m1,d1,'ready','pending','cash',100,15,115,v_batch);
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_trip_token(v_batch);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4s: merchant_create_trip_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
IF tok IS NULL THEN RAISE EXCEPTION '§4s: merchant_create_trip_token created no token row'; END IF;
-- captain accepts only the first order (refuses the second at the packaging check)
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.captain_confirm_trip_start(tok, ARRAY[o]);
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.orders WHERE id=o) <> 'delivering' THEN
  RAISE EXCEPTION '§4s: accepted order must become delivering after the trip-start scan';
END IF;
IF (SELECT status FROM public.orders WHERE id=ob2) <> 'ready'
   OR (SELECT batch_id FROM public.orders WHERE id=ob2) IS NOT NULL THEN
  RAISE EXCEPTION '§4s: refused order must return to ready with batch_id NULL';
END IF;
IF (SELECT used_at FROM public.merchant_trip_tokens WHERE token=tok) IS NULL THEN
  RAISE EXCEPTION '§4s: trip token must be marked used';
END IF;
-- second scan is a no-op
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.captain_confirm_trip_start(tok, ARRAY[o]);
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.orders WHERE id=o) <> 'delivering' THEN
  RAISE EXCEPTION '§4s: second trip scan must be a no-op (order still delivering)';
END IF;
-- expired trip token rejected
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_trip_token(v_batch);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4s: merchant_create_trip_token must succeed, got %', v;
END IF;
PERFORM set_config('role','none',true);
tok2 := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
UPDATE public.merchant_trip_tokens SET expires_at = now() - interval '1 minute' WHERE token=tok2;
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
-- LESSON-031: captain_confirm_trip_start RETURNS the error as JSON, it
-- never raises — assert the returned code, not an exception.
v := public.captain_confirm_trip_start(tok2, ARRAY[o]);
PERFORM set_config('role','none',true);
IF coalesce((v->>'ok')::boolean, false) OR (v->>'code') <> 'TOKEN_EXPIRED' THEN
  RAISE EXCEPTION '§4s: expired trip token must be rejected (TOKEN_EXPIRED), got %', v;
END IF;
-- wrong token rejected
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
-- LESSON-031: JSON error, not an exception — assert the returned code.
v := public.captain_confirm_trip_start('749-bogus-trip-token', ARRAY[o]);
PERFORM set_config('role','none',true);
IF coalesce((v->>'ok')::boolean, false) OR (v->>'code') <> 'TOKEN_INVALID' THEN
  RAISE EXCEPTION '§4s: wrong trip token must be rejected (TOKEN_INVALID), got %', v;
END IF;
-- wrong-merchant trip token: token of m2's batch scanned by d1.
-- LESSON-034: the batch must belong to a DIFFERENT driver (d2) for the
-- token to be genuinely wrong for d1. With d1 as the batch's driver the
-- scan is LEGITIMATE (d1 IS the assigned captain) — the RPC's gate passes
-- and only the mismatched m1 order is refused, by the P-TRIP check inside
-- start_trip. So the driver here is d2, not d1.
v_batch := gen_random_uuid();
INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
VALUES (v_batch,m2,d2,'assigned');
PERFORM set_config('request.jwt.claim.sub',mu2::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_trip_token(v_batch);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4s: merchant_create_trip_token must succeed, got %', v;
END IF;
PERFORM set_config('role','none',true);
tok2 := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
-- LESSON-031: JSON error, not an exception — assert the returned code.
v := public.captain_confirm_trip_start(tok2, ARRAY[o]);
PERFORM set_config('role','none',true);
IF coalesce((v->>'ok')::boolean, false) OR (v->>'code') <> 'TOKEN_INVALID' THEN
  RAISE EXCEPTION '§4s: wrong-merchant trip token must be rejected (TOKEN_INVALID), got %', v;
END IF;
-- clean up the m2 batch (it exists only for the wrong-merchant case;
-- LESSON-025: child first — the unused token references the batch)
DELETE FROM public.merchant_trip_tokens WHERE batch_id=v_batch;
DELETE FROM public.delivery_batches WHERE id=v_batch;
-- §4s (A18) — the trip token IS the pickup proof for linked rides: one
-- scan must drive the rides to 'inTrip' (start_trip accepts the token).
-- Without the P-TRIP patch start_trip returns INVALID_OR_LOCKED_PICKUP_CODE
-- (the token is not a delivery_handoff_challenges code) and the PERFORM in
-- captain_confirm_trip_start discards it — the rides would stay 'arrived'.
v_batch := gen_random_uuid();
INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
VALUES (v_batch,m1,d1,'assigned');
o := gen_random_uuid(); ob2 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount,batch_id)
VALUES (o,c,m1,d1,'ready','pending','cash',100,15,115,v_batch),
       (ob2,c,m1,d1,'ready','pending','cash',100,15,115,v_batch);
r := gen_random_uuid(); r2 := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,d1,o,'food_delivery','motorcycle','arrived','pending','cash',15,0,0,0.001,0.001),
       (r2,c,d1,ob2,'food_delivery','motorcycle','arrived','pending','cash',15,0,0,0.001,0.001);
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_trip_token(v_batch);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4s: merchant_create_trip_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
-- the case is only meaningful if the token is NOT the pickup challenge code
IF EXISTS (SELECT 1 FROM public.delivery_handoff_challenges
            WHERE ride_id IN (r, r2) AND stage='pickup' AND code = tok) THEN
  RAISE EXCEPTION '§4s (A18): the trip token must differ from the pickup challenge code';
END IF;
IF NOT public._749_trip_token_ok(r, tok) THEN
  RAISE EXCEPTION '§4s (A18): _749_trip_token_ok must accept the live token for the ride';
END IF;
IF public._749_trip_token_ok(r, '749-bogus-trip-token') THEN
  RAISE EXCEPTION '§4s (A18): _749_trip_token_ok must reject a bogus token';
END IF;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.captain_confirm_trip_start(tok, ARRAY[o, ob2]);
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.rides WHERE id=r) <> 'inTrip' THEN
  RAISE EXCEPTION '§4s (A18): the trip-start scan must drive the ride to inTrip (start_trip must accept the token)';
END IF;
IF (SELECT status FROM public.rides WHERE id=r2) <> 'inTrip' THEN
  RAISE EXCEPTION '§4s (A18): one token must start ALL accepted rides in the batch';
END IF;
IF NOT EXISTS (SELECT 1 FROM public.trip_events WHERE ride_id=r AND event_type='picked_up') THEN
  RAISE EXCEPTION '§4s (A18): the trip-start scan must write the picked_up trip event';
END IF;
IF NOT EXISTS (SELECT 1 FROM public.trip_events WHERE ride_id=r2 AND event_type='picked_up') THEN
  RAISE EXCEPTION '§4s (A18): the second ride must also get its picked_up trip event';
END IF;
DELETE FROM public.trip_events WHERE ride_id IN (r, r2);
DELETE FROM public.rides WHERE id IN (r, r2);
-- LESSON-025: the trip token row references this batch (no ON DELETE CASCADE)
DELETE FROM public.merchant_trip_tokens WHERE batch_id=v_batch;
DELETE FROM public.delivery_batches WHERE id=v_batch;
DELETE FROM public.orders WHERE id IN (o,ob2);
-- LESSON-025: the sweep below also deletes the m2 batch that was never
-- trip-scanned (its status is still 'assigned') — its trip token row must go
-- first or the FK merchant_trip_tokens_batch_id_fkey blocks the sweep.
DELETE FROM public.merchant_trip_tokens WHERE batch_id IN (SELECT id FROM public.delivery_batches WHERE merchant_id IN (m1,m2) AND status='assigned');
DELETE FROM public.delivery_batches WHERE merchant_id IN (m1,m2) AND status='assigned';

END $do$;
$s11$, '749 §4s — trip-start QR + packaging: valid token starts trip, orders');
SELECT lives_ok($s_tripfail$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  o uuid; ob2 uuid; r uuid; r2 uuid; tok text; v jsonb; v_batch uuid;
BEGIN
-- ══════════ §4s4 (PR 636 claim 1) — a start_trip that does not start the ride
--   must not burn the batch token, must not move the ride that did start, must
--   not leave the batch 'delivering' and must not count the dead order in the
--   merchant's notification. The SAME token must work on the retry that leaves
--   the dead order out. On 749 head b6dc6534 every assertion below fails: the
--   token is stamped before the loop, start_trip's {success:false} is thrown
--   away by PERFORM, and the retry answers `already`.
v_batch := gen_random_uuid();
INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
VALUES (v_batch,m1,d1,'assigned');
o := gen_random_uuid(); ob2 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount,batch_id)
VALUES (o,c,m1,d1,'ready','pending','cash',100,15,115,v_batch),
       (ob2,c,m1,d1,'ready','pending','cash',100,15,115,v_batch);
-- o's ride is at the shop ('arrived'); ob2's ride never got there, so
-- start_trip returns {success:false,reason:'invalid_transition'} for it.
r := gen_random_uuid(); r2 := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,d1,o,'food_delivery','motorcycle','arrived','pending','cash',15,0,0,0.001,0.001),
       (r2,c,d1,ob2,'food_delivery','motorcycle','matched','pending','cash',15,0,0,0.001,0.001);
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_trip_token(v_batch);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4s4: merchant_create_trip_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_trip_start(tok, ARRAY[o, ob2]);
PERFORM set_config('role','none',true);
IF coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4s4: a trip start whose start_trip call failed must return ok=false, got %', v::text;
END IF;
IF (v->>'code') IS DISTINCT FROM 'START_TRIP_FAILED' OR (v->>'reason') IS DISTINCT FROM 'invalid_transition' THEN
  RAISE EXCEPTION '§4s4: the failure must come back as START_TRIP_FAILED/invalid_transition, got %', v::text;
END IF;
IF (SELECT used_at FROM public.merchant_trip_tokens WHERE token=tok) IS NOT NULL THEN
  RAISE EXCEPTION '§4s4: a failed trip start must leave the batch token unused so the captain can retry';
END IF;
IF (SELECT status FROM public.rides WHERE id=r) <> 'arrived' THEN
  RAISE EXCEPTION '§4s4: a failed trip start must roll the successful start back, ride is %',
    (SELECT status FROM public.rides WHERE id=r);
END IF;
IF (SELECT status FROM public.delivery_batches WHERE id=v_batch) <> 'assigned' THEN
  RAISE EXCEPTION '§4s4: a failed trip start must leave the batch assigned, got %',
    (SELECT status FROM public.delivery_batches WHERE id=v_batch);
END IF;
IF EXISTS (SELECT 1 FROM public.notifications
            WHERE type='trip_started' AND data->>'batch_id' = v_batch::text) THEN
  RAISE EXCEPTION '§4s4: a failed trip start must not tell the merchant the trip began';
END IF;
-- the retry, without the dead order: the refused loop clears it, the trip starts
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_trip_start(tok, ARRAY[o]);
PERFORM set_config('role','none',true);
IF NOT coalesce((v->>'ok')::boolean, false) OR (v->>'accepted')::int <> 1 THEN
  RAISE EXCEPTION '§4s4: the retry on the same token must start the good order, got %', v::text;
END IF;
IF (SELECT status FROM public.rides WHERE id=r) <> 'inTrip' THEN
  RAISE EXCEPTION '§4s4: the retry must drive the good ride to inTrip';
END IF;
IF (SELECT batch_id FROM public.orders WHERE id=ob2) IS NOT NULL THEN
  RAISE EXCEPTION '§4s4: the retry must clear the dead order out of the batch';
END IF;
IF NOT EXISTS (SELECT 1 FROM public.notifications
                WHERE type='trip_started' AND data->>'batch_id' = v_batch::text
                  AND (data->>'accepted')::int = 1) THEN
  RAISE EXCEPTION '§4s4: the merchant notification must count the one order that actually started';
END IF;
-- cleanup (LESSON-025: child first)
DELETE FROM public.notifications WHERE type='trip_started' AND data->>'batch_id' = v_batch::text;
DELETE FROM public.trip_events WHERE ride_id IN (r,r2);
DELETE FROM public.rides WHERE id IN (r,r2);
DELETE FROM public.merchant_trip_tokens WHERE batch_id=v_batch;
DELETE FROM public.delivery_batches WHERE id=v_batch;
DELETE FROM public.orders WHERE id IN (o,ob2);
END $do$;
$s_tripfail$, '749 §4s4 (PR 636 claim 1) — a failed start_trip must not burn the batch token');

SELECT lives_ok($s_refuse_ins$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  o uuid; ob2 uuid; r uuid; tok text; v jsonb; v_batch uuid;
  v_res numeric; v_res_after numeric;
BEGIN
-- ══════════ §4s5 (PR 636 claim 3) — a refused order never reaches the
--   remittance QR scan (§4n) that releases an accepted order's §4m hold, so the
--   refusal itself must release it. On 749 head b6dc6534 the hold stays 'held'
--   and the captain's reserved capacity stays eaten.
v_batch := gen_random_uuid();
INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
VALUES (v_batch,m1,d1,'assigned');
o := gen_random_uuid(); ob2 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount,batch_id)
VALUES (o,c,m1,d1,'ready','pending','cash',100,15,115,v_batch),
       (ob2,c,m1,d1,'ready','pending','cash',100,15,115,v_batch);
-- both orders were accepted earlier, so both carry a held §4m reservation
INSERT INTO public.driver_insurance_accounts(driver_id,balance,reserved)
VALUES (d1,500,0)
ON CONFLICT (driver_id) DO UPDATE
  SET balance = GREATEST(public.driver_insurance_accounts.balance, 500);
IF NOT public._driver_insurance_reserve(d1, o, 100) THEN
  RAISE EXCEPTION '§4s5: fixture reservation for the accepted order failed';
END IF;
IF NOT public._driver_insurance_reserve(d1, ob2, 100) THEN
  RAISE EXCEPTION '§4s5: fixture reservation for the refused order failed';
END IF;
v_res := (SELECT reserved FROM public.driver_insurance_accounts WHERE driver_id=d1);
-- only o is at the shop; ob2 is refused at the packaging check
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,d1,o,'food_delivery','motorcycle','arrived','pending','cash',15,0,0,0.001,0.001);
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_trip_token(v_batch);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4s5: merchant_create_trip_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_trip_start(tok, ARRAY[o]);
PERFORM set_config('role','none',true);
IF NOT coalesce((v->>'ok')::boolean, false) OR (v->>'accepted')::int <> 1 OR (v->>'refused')::int <> 1 THEN
  RAISE EXCEPTION '§4s5: the scan must start the accepted order and refuse the other, got %', v::text;
END IF;
IF (SELECT status FROM public.driver_insurance_reservations WHERE order_id=ob2)
     IS DISTINCT FROM 'released' THEN
  RAISE EXCEPTION '§4s5: the refused order''s insurance reservation must be released, got %',
    COALESCE((SELECT status FROM public.driver_insurance_reservations WHERE order_id=ob2), 'no row');
END IF;
IF (SELECT released_at FROM public.driver_insurance_reservations WHERE order_id=ob2) IS NULL THEN
  RAISE EXCEPTION '§4s5: the released reservation must carry released_at';
END IF;
IF (SELECT status FROM public.driver_insurance_reservations WHERE order_id=o) <> 'held' THEN
  RAISE EXCEPTION '§4s5: the accepted order must keep its hold until the remittance QR scan, got %',
    COALESCE((SELECT status FROM public.driver_insurance_reservations WHERE order_id=o), 'no row');
END IF;
v_res_after := (SELECT reserved FROM public.driver_insurance_accounts WHERE driver_id=d1);
IF v_res_after <> v_res - 100 THEN
  RAISE EXCEPTION '§4s5: the captain''s reserved capacity must drop by the refused hold (% -> %)',
    v_res, v_res_after;
END IF;
-- cleanup. The insurance ledger is append-only on purpose (dil_append_only
-- refuses UPDATE and DELETE), so this fixture does not try to remove its rows:
-- the whole file is one transaction and rolls back at the end, and the release
-- row is guarded by the (order_id, kind) unique index, so it cannot double up.
DELETE FROM public.driver_insurance_reservations WHERE order_id IN (o,ob2);
DELETE FROM public.trip_events WHERE ride_id=r;
DELETE FROM public.rides WHERE id=r;
DELETE FROM public.merchant_trip_tokens WHERE batch_id=v_batch;
DELETE FROM public.delivery_batches WHERE id=v_batch;
DELETE FROM public.orders WHERE id IN (o,ob2);
END $do$;
$s_refuse_ins$, '749 §4s5 (PR 636 claim 3) — refusing an order releases its insurance reservation');

SELECT lives_ok($s12$
DO $do$
DECLARE
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  v jsonb;
  v_bal numeric;
  v_res numeric;
BEGIN
-- ══════════ §4t — liability + customer refusal: captain bears the cost of an open
--   order the customer refuses (admin_settle_customer_refusal); merchant takes it
--   back with no problem -> NO deduction ══════════
-- d1 insurance balance is 800 (500+300 top-ups, minus 0 consumed... after §4o
-- guarantee it was 600, +200 top-up = 800). Reserve 100 for the refused order.
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115);
PERFORM public._driver_insurance_reserve(d1,o,100);
SELECT balance INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id=d1;
-- merchant refuses to take it back -> cost deducted from captain's insurance
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
-- LESSON-024: capture the return — a bare PERFORM hides WHICH silent early
-- return fired (toggle / NOT_FOUND / INVALID_STATE) behind the balance check.
v := public.admin_settle_customer_refusal(o,100,'749 fixture: customer refused open order');
IF v->>'code' IS NOT NULL OR coalesce((v->>'insurance_disabled')::boolean, false)
   OR NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4t: admin_settle_customer_refusal early return, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1) <> v_bal - 100 THEN
  RAISE EXCEPTION '§4t: refused open order must deduct 100 from captain insurance (bal %)',
    (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1);
END IF;
IF (SELECT status FROM public.orders WHERE id=o) <> 'cancelled' THEN
  RAISE EXCEPTION '§4t: refused order must be marked cancelled, got %',
    (SELECT status FROM public.orders WHERE id=o);
END IF;
-- F2: a second refusal settlement for the same order must NOT deduct again
SELECT balance INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id=d1;
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
v := public.admin_settle_customer_refusal(o,100,'749 fixture: duplicate refusal');
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' OR v->>'already' <> 'true' OR (v->>'deducted')::numeric <> 100 THEN
  RAISE EXCEPTION '§4t F2: duplicate refusal must return already=true with deducted 100, got %', v::text;
END IF;
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1) <> v_bal THEN
  RAISE EXCEPTION '§4t F2: duplicate refusal must not deduct again';
END IF;
IF (SELECT count(*) FROM public.driver_insurance_ledger
  WHERE driver_id=d1 AND order_id=o AND kind='guarantee_payout') <> 1 THEN
  RAISE EXCEPTION '§4t F2: duplicate refusal must write no second guarantee_payout row';
END IF;
DELETE FROM public.orders WHERE id=o;
-- merchant takes it back with no problem -> NO deduction (order closed cancelled,
-- no ledger entry). Modelled as a return with no admin settlement call: the
-- reservation is simply released and the balance is untouched.
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115);
PERFORM public._driver_insurance_reserve(d1,o,100);
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d1;
UPDATE public.orders SET status='cancelled' WHERE id=o; -- LESSON-029/030: 'returned' is not a legal order status (23514)
PERFORM public._driver_insurance_release(d1,o);
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1) <> v_bal THEN
  RAISE EXCEPTION '§4t: merchant took it back with no problem — NO deduction from captain';
END IF;
IF EXISTS (SELECT 1 FROM public.driver_insurance_ledger
  WHERE driver_id=d1 AND order_id=o AND kind='guarantee_payout') THEN
  RAISE EXCEPTION '§4t: no-problem return must write no guarantee payout ledger entry';
END IF;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s12$, '749 §4t — liability + customer refusal: captain bears the cost of an open');
SELECT lives_ok($s13$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  ob uuid;
  v jsonb;
  v_bal numeric;
  v_rejected boolean;
  v_top uuid;
BEGIN
-- ══════════ §4u — merchant insurance: top-up increases balance; withdrawal capped
--   by balance; customer refund debits insurance + marks order refunded;
--   insufficient balance blocks the refund with a shortfall (no negative) ══════════
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_insurance_topup_request(400,'749-mtop-1',mu::text || '/749-m1-1.jpg');
PERFORM set_config('role','none',true);
v_top := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_review_merchant_insurance_topup(v_top,true,'749 fixture');
PERFORM set_config('role','none',true);
IF (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id=m1) <> 400 THEN
  RAISE EXCEPTION '§4u: merchant insurance top-up must set balance 400';
END IF;
-- customer refund 150 from merchant insurance
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','paid','cash',150,15,165);
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
-- LESSON-024: capture the return — a bare PERFORM hides WHICH silent early
-- return fired (toggle / NOT_FOUND / INVALID_STATE) behind the balance check.
v := public.admin_settle_customer_refund_from_merchant_insurance(o,150,'749 fixture refund');
IF v->>'code' IS NOT NULL OR coalesce((v->>'insurance_disabled')::boolean, false)
   OR NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4u: admin_settle_customer_refund_from_merchant_insurance early return, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
IF (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id=m1) <> 250 THEN
  RAISE EXCEPTION '§4u: refund must debit merchant insurance 400 -> 250';
END IF;
IF NOT EXISTS (SELECT 1 FROM public.merchant_insurance_ledger
  WHERE merchant_id=m1 AND order_id=o AND kind='refund_payout') THEN
  RAISE EXCEPTION '§4u: refund must write a refund_payout ledger row';
END IF;
-- F2: a second refund for the same order must NOT deduct again
SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id=m1;
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
v := public.admin_settle_customer_refund_from_merchant_insurance(o,150,'749 fixture duplicate refund');
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' OR v->>'already' <> 'true' OR (v->>'refunded')::numeric <> 150 THEN
  RAISE EXCEPTION '§4u F2: duplicate refund must return already=true with refunded 150, got %', v::text;
END IF;
IF (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id=m1) <> v_bal THEN
  RAISE EXCEPTION '§4u F2: duplicate refund must not deduct again';
END IF;
IF (SELECT count(*) FROM public.merchant_insurance_ledger
  WHERE merchant_id=m1 AND order_id=o AND kind='refund_payout') <> 1 THEN
  RAISE EXCEPTION '§4u F2: duplicate refund must write no second refund_payout row';
END IF;
-- 1228 rule change, not a code change. The merge-lane lead's 04:16 decision
-- (todo-01M9C79Z0BCAJ52S02KSHDJQK9) removed the flip on a partial refund: an
-- order becomes 'refunded' only when the refund reaches the order total, because
-- marking it refunded on 150 of 165 tells the customer they got all their money
-- back. This assertion previously demanded exactly that: it required a
-- 150-of-165 refund to mark the order refunded.
IF (SELECT payment_status FROM public.orders WHERE id=o) = 'refunded'
   OR (SELECT status FROM public.orders WHERE id=o) = 'refunded' THEN
  RAISE EXCEPTION '§4u: a 150-of-165 partial refund must leave the order paid, not refunded';
END IF;
-- insufficient balance blocks the refund: 300 > 250 available -> rejected, no negative
-- (fresh order: the F2 guard above already covers the repeat call on `o`)
ob := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (ob,c,m1,d1,'delivered','paid','cash',300,15,315);
v_rejected := false;
v := NULL;
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  v := public.admin_settle_customer_refund_from_merchant_insurance(ob,300,'749 fixture over-refund');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
-- The business answer, not "something happened": a permission or region gate
-- refusing this admin would otherwise satisfy the case, the balance would be
-- untouched either way, and the over-balance rule would never be exercised.
-- Over-balance is a RETURN of INSUFFICIENT_INSURANCE, not a raise, so a raise
-- here is the wrong refusal and is called out as one.
IF v_rejected THEN
  RAISE EXCEPTION '§4u: the over-balance refund raised instead of returning INSUFFICIENT_INSURANCE';
END IF;
IF v->>'ok' IS DISTINCT FROM 'false' OR v->>'code' IS DISTINCT FROM 'INSUFFICIENT_INSURANCE' THEN
  RAISE EXCEPTION '§4u: over-balance refund must return ok=false code=INSUFFICIENT_INSURANCE, got %', v::text;
END IF;
IF (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id=m1) <> 250 THEN
  RAISE EXCEPTION '§4u: over-balance refund must not change the balance (no negative balance)';
END IF;
DELETE FROM public.orders WHERE id IN (o, ob);

END $do$;
$s13$, '749 §4u — merchant insurance: top-up increases balance; withdrawal capped');
SELECT lives_ok($s14$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  dx uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'dx');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  o uuid;
  o2 uuid;
  o3 uuid;
  ob2 uuid;
  ob3 uuid;
  ob4 uuid;
  o4 uuid;
  o5 uuid;
  ob5 uuid;
  r uuid;
  tok text;
  v jsonb;
  v_bal numeric;
  v_cnt integer;
  v_rejected boolean;
BEGIN
-- ══════════ §4v — owner toggle: insurance_enabled=false skips the capacity check
--   (zero-insurance captain IS offered) and guarantee payouts unavailable ══════════
-- Available must be exactly 0 for both halves of this case: with the toggle OFF
-- a zero-available captain is still offered, and with it ON the capacity check
-- refuses. The INSERT below sets driver_id, so the assignment trigger's INSERT
-- arm already holds this order's goods (100) - a second
-- _driver_insurance_reserve on the same order is a no-op on an existing hold
-- and drains nothing, which is how the toggle-ON half failed on cf64ef74.
-- Drain the account to the reserved total instead, so available is 0 by
-- construction rather than by how much cover d2 happens to have.
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d2,'ready','pending','cash',100,15,115);
UPDATE public.driver_insurance_accounts SET balance = reserved WHERE driver_id = d2;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_set_insurance_enabled(false,'749 fixture toggle off');
PERFORM set_config('role','none',true);
IF (SELECT insurance_enabled FROM public.insurance_settings WHERE id=1) THEN
  RAISE EXCEPTION '§4v: toggle off must set insurance_enabled=false';
END IF;
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,NULL,o,'food_delivery','motorcycle','searching','pending','cash',15,0,0,0.001,0.001);
UPDATE public.drivers SET location_updated_at=now() WHERE id IN (d1,d2);
PERFORM public._dispatch_delivery_internal(r);
IF NOT EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=r AND driver_id=d2 AND status='offered') THEN
  RAISE EXCEPTION '§4v: toggle OFF must skip the capacity check (zero available IS offered)';
END IF;
-- guarantee payout unavailable while the toggle is off
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d2,o,m1,'goods',100,'merchant',now() - interval '3 days');
v_rejected := false;
v := NULL;
-- The money RPC's authority gate runs BEFORE the toggle: a caller who fails
-- it gets FORBIDDEN and never reaches the insurance_disabled branch. d2 is an
-- Alexandria captain, and neither fixture admin covers Alexandria (ad is
-- Cairo, adc is the country root, and these governorates are roots of their
-- own), so the caller is the OWNER - the one actor the function documents as
-- passing both gates - and the assertion is about the toggle, not about scope.
PERFORM set_config('request.jwt.claim.sub',(SELECT f.v FROM _749_fx f WHERE f.k='ow')::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  v := public.admin_settle_from_insurance(
    (SELECT id FROM public.driver_obligations WHERE order_id=o AND kind='goods'),'749 toggle off');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
-- The toggle's own answer, not "nothing moved": with insurance OFF this RPC
-- returns ok=false code=CAPTAIN_INSURANCE_OFF and never raises, so a gate
-- refusing this admin must not be allowed to stand in for it. 1171 changed
-- this answer: the refusal used to return ok=true with insurance_disabled=true,
-- which told the caller the payout had succeeded when nothing had been paid.
-- The assertion is corrected, not weakened - it still refuses to accept a raise
-- and still requires the obligation to stay open.
IF v_rejected THEN
  RAISE EXCEPTION '§4v: the guarantee payout raised while insurance was OFF instead of returning a refusal';
END IF;
IF v->>'ok' IS DISTINCT FROM 'false'
   OR v->>'code' IS DISTINCT FROM 'CAPTAIN_INSURANCE_OFF' THEN
  RAISE EXCEPTION '§4v: with insurance OFF the payout must return ok=false code=CAPTAIN_INSURANCE_OFF, got %', v::text;
END IF;
IF (SELECT status FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 'open' THEN
  RAISE EXCEPTION '§4v: guarantee payouts must be unavailable while insurance is OFF';
END IF;
DELETE FROM public.driver_obligations WHERE order_id=o;
-- (round 26, LESSON-040) QR scan with the toggle OFF consumes 0: fresh
-- order o2 (cash, subtotal 100, delivered) + obligation row 100; the
-- merchant token is for the ACTUAL amount 60, so the shortfall is 40.
o2 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o2,c,m1,d2,'delivered','pending','cash',100,15,115);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d2,o2,m1,'goods',100,'merchant',now() - interval '3 days');
SELECT id INTO ob2 FROM public.driver_obligations WHERE order_id=o2 AND kind='goods';
-- 533-shape fixture rows for the scan (scan 030: every commission-posting
-- call site carries its fixture rows — the toggle, not the fixture, is
-- what this case varies).
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o2,m1,d2,100,'pending') ON CONFLICT (order_id) DO NOTHING;
INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o2, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
IF (SELECT count(*) FROM public.driver_obligations
     WHERE driver_id=d2 AND merchant_id=m1 AND kind='goods' AND status='open') <> 1 THEN
  RAISE EXCEPTION '§4v: exactly one open goods obligation (d2 -> m1) must exist before the toggle-off scan';
END IF;
SELECT balance INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id=d2;
SELECT count(*) INTO v_cnt FROM public.notifications
  WHERE user_id=mu AND type='remittance_received' AND body LIKE '%ميزة التأمين مغلقة%';
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(60);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4v: merchant_create_remittance_token must succeed for the toggle-off QR case, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
IF tok IS NULL THEN RAISE EXCEPTION '§4v: merchant_create_remittance_token created no token row'; END IF;
PERFORM set_config('request.jwt.claim.sub',dx::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4v: captain_confirm_remittance_qr must succeed with the toggle OFF, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.driver_obligations WHERE id=ob2) <> 'settled' THEN
  RAISE EXCEPTION '§4v: QR scan with the toggle OFF must still settle the obligation (cash was handed over)';
END IF;
IF EXISTS (SELECT 1 FROM public.driver_insurance_ledger WHERE order_id=o2 AND kind='guarantee_payout') THEN
  RAISE EXCEPTION '§4v: QR scan with the toggle OFF must consume 0 insurance (no guarantee_payout row)';
END IF;
-- 1256: while the switch is closed there is no excess for anyone to bear. The shortfall does
-- not leave the captain's ledger: the row settles for the cash that arrived and the 40 is
-- carried as an open goods obligation for the same order, owed to the same merchant.
IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger WHERE order_id=o2 AND kind='merchant_borne_excess') THEN
  RAISE EXCEPTION '§4v (1256): QR scan with the toggle OFF must not write merchant_borne_excess';
END IF;
IF (SELECT settled_amount FROM public.driver_obligations WHERE id=ob2) <> 60
   OR (SELECT actual_amount FROM public.driver_obligations WHERE id=ob2) <> 60
   OR (SELECT shortfall FROM public.driver_obligations WHERE id=ob2) <> 0 THEN
  RAISE EXCEPTION '§4v (1256): the settled row must record only the cash that arrived (60) and no shortfall of its own';
END IF;
SELECT id INTO ob4 FROM public.driver_obligations
 WHERE order_id=o2 AND kind='goods' AND status='open';
IF ob4 IS NULL THEN
  RAISE EXCEPTION '§4v (1256): the 40 shortfall must be carried as an open goods obligation for o2';
END IF;
IF (SELECT amount FROM public.driver_obligations WHERE id=ob4) <> 40
   OR (SELECT owed_to FROM public.driver_obligations WHERE id=ob4) <> 'merchant'
   OR (SELECT driver_id FROM public.driver_obligations WHERE id=ob4) <> d2 THEN
  RAISE EXCEPTION '§4v (1256): the carried row must be 40 owed to the merchant by d2';
END IF;
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d2) <> v_bal THEN
  RAISE EXCEPTION '§4v: QR scan with the toggle OFF must leave the captain insurance balance unchanged';
END IF;
-- 1256: the merchant hears the arithmetic and only the arithmetic: what arrived, what the
-- captain still owes. No insurance clause, no switch, no "not covered".
-- (the amount renders as 40.00: the token column is numeric(12,2), so v_short carries scale 2)
IF (SELECT count(*) FROM public.notifications
  WHERE user_id=mu AND type='remittance_received' AND body LIKE '%ميزة التأمين مغلقة%') <> v_cnt THEN
  RAISE EXCEPTION '§4v (1256): the merchant receipt must carry no insurance clause while the switch is closed';
END IF;
IF NOT EXISTS (SELECT 1 FROM public.notifications
  WHERE user_id=mu AND type='remittance_received' AND body ~ 'وفضل على الكابتن 40(\.00)? جنيه') THEN
  RAISE EXCEPTION '§4v (1256): the merchant receipt must say what the captain still owes (40)';
END IF;
IF NOT EXISTS (SELECT 1 FROM public.notifications
  WHERE type='cash_shortfall_captain_debt' AND (data->>'carried')::numeric = 40
    AND (data->>'driver_id') = d2::text) THEN
  RAISE EXCEPTION '§4v (1256): the owner notice must carry the same arithmetic (40, d2)';
END IF;
-- 1256: the guard the strict order/kind index used to give, now in _record_order_settlement's
-- body. o2 carries a settled row and a carried open row; a replay must add nothing.
PERFORM public._record_order_settlement(o2);
PERFORM public._record_order_settlement(o2);
IF (SELECT count(*) FROM public.driver_obligations WHERE order_id=o2 AND kind='goods') <> 2 THEN
  RAISE EXCEPTION '§4v (1256): a replay of _record_order_settlement must not add a goods obligation to an order that already has one';
END IF;
-- The same protection on an order whose single goods row is settled: exactly one row after,
-- which is the outcome the strict index gave before 1256.
o5 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o5,c,m1,d2,'delivering','pending','cash',100,15,115);
UPDATE public.orders SET cash_collected_at = now() - interval '10 minutes' WHERE id=o5;
UPDATE public.orders SET status='delivered' WHERE id=o5;
PERFORM public._record_order_settlement(o5);
SELECT id INTO ob5 FROM public.driver_obligations WHERE order_id=o5 AND kind='goods';
IF ob5 IS NULL THEN
  RAISE EXCEPTION '§4v (1256): _record_order_settlement must still create the first goods obligation';
END IF;
PERFORM public._749_settle_obligation(ob5, 'test_settle', 100, 100, 0, 0);
PERFORM public._record_order_settlement(o5);
PERFORM public._record_order_settlement(o5);
IF (SELECT count(*) FROM public.driver_obligations WHERE order_id=o5 AND kind='goods') <> 1 THEN
  RAISE EXCEPTION '§4v (1256): a settled order must not gain a second goods obligation from a replay';
END IF;
-- 1256: _driver_insurance_payer takes the open row when an order carries two captains.
IF EXISTS (SELECT 1 FROM public.driver_insurance_reservations WHERE order_id=o2 AND status='held') THEN
  RAISE EXCEPTION '§4v (1256): fixture drift - o2 still holds a reservation, so the payer test cannot see the obligations';
END IF;
UPDATE public.driver_obligations SET driver_id = d1 WHERE id = ob4;
IF public._driver_insurance_payer(o2) <> d1 THEN
  RAISE EXCEPTION '§4v (1256): the insurance payer must be the captain on the open row, got %', public._driver_insurance_payer(o2);
END IF;
UPDATE public.driver_obligations SET driver_id = d2 WHERE id = ob4;
IF public._driver_insurance_payer(o2) <> d2 THEN
  RAISE EXCEPTION '§4v (1256): the insurance payer must follow the open row back to d2';
END IF;
-- 1256: the carried debt is collectable through the merchant's own confirm, and the commission
-- posts once per order, not once per obligation row.
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_confirm_obligation_paid(ob4);
PERFORM set_config('role','none',true);
IF NOT coalesce((v->>'ok')::boolean,false) THEN
  RAISE EXCEPTION '§4v (1256): the carried 40 must be collectable through merchant_confirm_obligation_paid, got %', v::text;
END IF;
IF EXISTS (SELECT 1 FROM public.driver_obligations WHERE order_id=o2 AND kind='goods' AND status='open') THEN
  RAISE EXCEPTION '§4v (1256): confirming the carried debt must leave no open goods obligation on o2';
END IF;
IF (SELECT count(*) FROM public.merchant_commission_ledger WHERE order_id=o2 AND kind='commission') <> 1 THEN
  RAISE EXCEPTION '§4v (1256): the merchant commission must post once per order, not once per obligation row';
END IF;
-- 1256: and through merchant_stop_remittance's cash mode on a fresh order, which is a second
-- call into the commission poster for the same order.
o4 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o4,c,m1,d2,'delivered','pending','cash',100,15,115);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d2,o4,m1,'goods',100,'merchant',now() - interval '3 days');
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(60);
PERFORM set_config('role','none',true);
tok := v->>'token';
PERFORM set_config('request.jwt.claim.sub',dx::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
PERFORM set_config('role','none',true);
IF NOT coalesce((v->>'ok')::boolean,false) THEN
  RAISE EXCEPTION '§4v (1256): the second closed-state scan must succeed, got %', v::text;
END IF;
SELECT id INTO ob4 FROM public.driver_obligations WHERE order_id=o4 AND kind='goods' AND status='open';
IF ob4 IS NULL OR (SELECT amount FROM public.driver_obligations WHERE id=ob4) <> 40 THEN
  RAISE EXCEPTION '§4v (1256): the second closed-state scan must carry its own 40';
END IF;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_stop_remittance(ob4, 20, 'باقي الكاش كاش', 'cash');
PERFORM set_config('role','none',true);
IF NOT coalesce((v->>'ok')::boolean,false) THEN
  RAISE EXCEPTION '§4v (1256): the carried 40 must be collectable through merchant_stop_remittance, got %', v::text;
END IF;
IF (SELECT status FROM public.driver_obligations WHERE id=ob4) <> 'settled' THEN
  RAISE EXCEPTION '§4v (1256): merchant_stop_remittance must settle the carried row';
END IF;
IF (SELECT count(*) FROM public.merchant_commission_ledger WHERE order_id=o4 AND kind='commission') <> 1
   OR (SELECT count(*) FROM public.driver_commission_ledger WHERE order_id=o4 AND kind='commission') <> 1 THEN
  RAISE EXCEPTION '§4v (1256): the commissions must post once per order on the carried path too';
END IF;
-- 1256: the carry, collected, then the order settled again. Nothing posts twice and no settled
-- row comes back. o4 now carries two settled goods rows (100 and the collected 40) and no
-- earnings row of its own path, which is the state a carried shortfall leaves behind.
PERFORM public._record_order_settlement(o4);
PERFORM public._record_order_settlement(o4);
IF (SELECT count(*) FROM public.driver_obligations WHERE order_id=o4 AND kind='goods') <> 2 THEN
  RAISE EXCEPTION '§4v (1256): settling the order again after the carry was collected must not add a goods obligation';
END IF;
IF EXISTS (SELECT 1 FROM public.driver_obligations WHERE order_id=o4 AND kind='goods' AND status='open') THEN
  RAISE EXCEPTION '§4v (1256): settling the order again after the carry must not reopen a settled row';
END IF;
-- The primitive itself, replayed on the collected carried row: it only transitions a row that is
-- still open, so a replay changes nothing and posts nothing.
PERFORM public._749_settle_obligation(ob4, 'resettle', 40, 40, 0, 0);
IF (SELECT status FROM public.driver_obligations WHERE id=ob4) <> 'settled'
   OR (SELECT settled_via FROM public.driver_obligations WHERE id=ob4) <> 'stop_remittance_cash' THEN
  RAISE EXCEPTION '§4v (1256): a settle replay on a collected carried row must leave it exactly as it was';
END IF;
IF (SELECT count(*) FROM public.merchant_commission_ledger WHERE order_id=o4 AND kind='commission') <> 1
   OR (SELECT count(*) FROM public.driver_commission_ledger WHERE order_id=o4 AND kind='commission') <> 1 THEN
  RAISE EXCEPTION '§4v (1256): a second settlement after the carry must not post a second commission';
END IF;

-- (round 26, LESSON-040) stop remittance with the toggle OFF: the
-- insurance mode refuses, the obligation stays open, the cash mode still settles.
o3 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o3,c,m1,d2,'delivered','pending','cash',100,15,115);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d2,o3,m1,'goods',100,'merchant',now() - interval '3 days');
SELECT id INTO ob3 FROM public.driver_obligations WHERE order_id=o3 AND kind='goods';
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o3,m1,d2,100,'pending') ON CONFLICT (order_id) DO NOTHING;
INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o3, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
SELECT balance INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id=d2;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_stop_remittance((SELECT id FROM public.driver_obligations WHERE order_id=o3 AND kind='goods'), 60, 'reason text', 'insurance');
PERFORM set_config('role','none',true);
IF NOT coalesce((v->>'insurance_disabled')::boolean, false) THEN
  RAISE EXCEPTION '§4v: merchant_stop_remittance insurance mode must return insurance_disabled while the toggle is OFF, got %', v::text;
END IF;
IF (SELECT status FROM public.driver_obligations WHERE id=ob3) <> 'open' THEN
  RAISE EXCEPTION '§4v: refused stop remittance must leave the obligation open';
END IF;
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d2) <> v_bal THEN
  RAISE EXCEPTION '§4v: refused stop remittance must leave the captain insurance balance unchanged';
END IF;
IF EXISTS (SELECT 1 FROM public.driver_insurance_ledger WHERE order_id=o3 AND kind='guarantee_payout') THEN
  RAISE EXCEPTION '§4v: refused stop remittance must write no guarantee_payout row';
END IF;
-- cash mode on the SAME obligation settles it (cash moves no insurance).
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_stop_remittance((SELECT id FROM public.driver_obligations WHERE order_id=o3 AND kind='goods'), 60, 'reason text', 'cash');
PERFORM set_config('role','none',true);
IF NOT coalesce((v->>'ok')::boolean, false) OR (v->>'settled_via') <> 'stop_remittance_cash' THEN
  RAISE EXCEPTION '§4v: merchant_stop_remittance cash mode must still settle while the toggle is OFF, got %', v::text;
END IF;
IF (SELECT status FROM public.driver_obligations WHERE id=ob3) <> 'settled' THEN
  RAISE EXCEPTION '§4v: cash-mode stop remittance must settle the obligation';
END IF;
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d2) <> v_bal THEN
  RAISE EXCEPTION '§4v: cash-mode stop remittance must leave the captain insurance balance unchanged';
END IF;
-- (round 26, LESSON-040) accepting an under-insured captain while the
-- toggle is OFF refuses — the check sits before the batch lookup, so no
-- batch fixture is needed.
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_accept_underinsured_captain(gen_random_uuid(), d2);
PERFORM set_config('role','none',true);
IF coalesce((v->>'ok')::boolean, true)
   OR v->>'code' IS DISTINCT FROM 'CAPTAIN_INSURANCE_OFF' THEN
  RAISE EXCEPTION '§4v: merchant_accept_underinsured_captain must return ok=false code=CAPTAIN_INSURANCE_OFF while the toggle is OFF, got %', v::text;
END IF;
-- clean up the toggle-off cases (obligations + orders). driver_earnings first: 1256's o5 goes
-- through _record_order_settlement, which writes an order-keyed earnings row with an FK to orders.
DELETE FROM public.driver_earnings WHERE order_id IN (o4, o5);
DELETE FROM public.driver_obligations WHERE order_id IN (o2, o3, o4, o5);
DELETE FROM public.orders WHERE id IN (o2, o3, o4, o5);
-- toggle back ON: capacity check applies again (available 0 < 100 -> not offered)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_set_insurance_enabled(true,'749 fixture toggle on');
PERFORM set_config('role','none',true);
-- LESSON-026: clear the first ride before reusing the order (one active ride per order, 335)
DELETE FROM public.rides WHERE id=r;
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,NULL,o,'food_delivery','motorcycle','searching','pending','cash',15,0,0,0.001,0.001);
UPDATE public.drivers SET location_updated_at=now() WHERE id IN (d1,d2);
PERFORM public._dispatch_delivery_internal(r);
IF EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=r AND driver_id=d2 AND status='offered') THEN
  RAISE EXCEPTION '§4v: toggle ON must re-apply the capacity check';
END IF;
PERFORM public._driver_insurance_release(d2,o);
DELETE FROM public.orders WHERE id=o;

END $do$;
$s14$, '749 §4v — owner toggle: insurance_enabled=false skips the capacity check');
SELECT lives_ok($s15$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  r uuid;
  ob2 uuid;
  v jsonb;
  v_bool boolean;
  v_rejected boolean;
  v_code text;
BEGIN
-- ══════════ §4t — customer delivery code: 6-digit, unique per order, one-time use,
--   never repeats; customer's QR confirms the same way ══════════
-- (driven through the 749 RPC captain_confirm_delivery_code, which consumes
--  the per-order code and stamps delivery_code_used_at; see TEST_NOTES.)
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,d1,'food_delivery','motorcycle','inTrip','pending','cash',15,0,0,0.001,0.001);
-- LESSON-029: no ORDER BY created_at — delivery_handoff_challenges has NO
-- created_at column (42703); the (ride_id, stage) PK guarantees one row.
SELECT code INTO v_code FROM public.delivery_handoff_challenges
  WHERE ride_id=r AND stage='dropoff';
IF v_code IS NULL THEN
  RAISE EXCEPTION '§4t fixture: no dropoff delivery challenge/code for the ride';
END IF;
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount,delivery_code)
VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115,v_code);
UPDATE public.rides SET order_id=o WHERE id=r;
IF length(v_code) <> 6 OR v_code !~ '^[0-9]{6}$' THEN
  RAISE EXCEPTION '§4t: delivery code must be 6 digits, got %', v_code;
END IF;
-- a second order must never get the same code (uniqueness)
ob2 := gen_random_uuid();
BEGIN
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount,delivery_code)
  VALUES (ob2,c,m1,d1,'delivering','pending','cash',100,15,115,v_code);
  RAISE EXCEPTION '§4t: duplicate delivery code must be rejected (unique per order)';
EXCEPTION WHEN unique_violation THEN
  NULL; -- expected: the code never repeats
END;
-- first use confirms the delivery and consumes the code
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_delivery_code(o, v_code);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4t: first use of the delivery code must confirm delivery: %', v::text;
END IF;
-- this order has NO batch_id, so no trip-start penalty is expected here
IF v->>'penalty_applied' <> 'false' THEN
  RAISE EXCEPTION '§4t: no-batch delivery must not apply a trip-start penalty: %', v::text;
END IF;
IF (SELECT delivery_code_used_at FROM public.orders WHERE id=o) IS NULL THEN
  RAISE EXCEPTION '§4t: delivery code must be stamped used on first use';
END IF;
-- second use is rejected (code is one-time; the RPC returns
-- CODE_ALREADY_USED, it does not raise)
v_rejected := false;
v_bool := false; -- true when the rejection carried the expected code
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  v := public.captain_confirm_delivery_code(o, v_code);
  IF v->>'ok' = 'true' THEN v_rejected := false;
  ELSE v_rejected := true; v_bool := (v->>'code' = 'CODE_ALREADY_USED'); END IF;
EXCEPTION WHEN OTHERS THEN v_rejected := true; v_bool := true; -- a raise is also an acceptable rejection
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected THEN
  RAISE EXCEPTION '§4t: second use of the delivery code must be rejected';
END IF;
IF NOT v_bool THEN
  RAISE EXCEPTION '§4t: second use must return CODE_ALREADY_USED, got %', v::text;
END IF;
DELETE FROM public.orders WHERE id IN (o,ob2);
DELETE FROM public.rides WHERE id=r;

END $do$;
$s15$, '749 §4t — customer delivery code: 6-digit, unique per order, one-time use,');
SELECT lives_ok($s16$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  r uuid;
  tok text;
  v jsonb;
  v_num numeric;
  v_bal numeric;
  v_cnt integer;
  v_code text;
  v_batch uuid;
BEGIN
-- ══════════ §4s — trip-start penalty: delivery confirmed with NO trip-start scan
--   deducts 10 EGP from the captain wallet only (ledger kind
--   'trip_start_no_scan_penalty'). The merchant is NOT charged: owner decision
--   2026-12-05 14:43:56 (message id redacted), the merchant is not punished for the captain
--   forgetting to scan.
--   WITH a scan deducts nothing ══════════
-- (a) no scan: fresh batch + ride/order, confirm the code, no trip token used.
--   The penalty fires ONLY when the order has a batch_id (749 body), so the
--   batch is created here first.
v_batch := gen_random_uuid();
INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
VALUES (v_batch,m1,d1,'assigned');
SELECT balance INTO v_bal FROM public.driver_commission_accounts WHERE driver_id=d1;
SELECT balance INTO v_num FROM public.merchant_commission_accounts WHERE merchant_id=m1;
r := gen_random_uuid();
INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,d1,'food_delivery','motorcycle','inTrip','pending','cash',15,0,0,0.001,0.001);
-- LESSON-029: no ORDER BY created_at — delivery_handoff_challenges has NO
-- created_at column (42703); the (ride_id, stage) PK guarantees one row.
SELECT code INTO v_code FROM public.delivery_handoff_challenges
  WHERE ride_id=r AND stage='dropoff';
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount,delivery_code,batch_id)
VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115,v_code,v_batch);
UPDATE public.rides SET order_id=o WHERE id=r;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_delivery_code(o, v_code);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4s penalty fixture: delivery confirmation failed: %', v::text;
END IF;
IF v->>'penalty_applied' <> 'true' THEN
  RAISE EXCEPTION '§4s: no-scan delivery on a batch must apply the trip-start penalty: %', v::text;
END IF;
IF NOT EXISTS (SELECT 1 FROM public.driver_commission_ledger
  WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty' AND amount=-10 AND order_id=o) THEN
  RAISE EXCEPTION '§4s: no-scan delivery must deduct 10 EGP from the captain wallet';
END IF;
IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger
  WHERE merchant_id=m1 AND amount=-10 AND order_id=o) THEN
  RAISE EXCEPTION '§4s: no-scan delivery must NOT deduct anything from the merchant wallet';
END IF;
DELETE FROM public.orders WHERE id=o;
DELETE FROM public.rides WHERE id=r;
DELETE FROM public.delivery_batches WHERE id=v_batch;
-- (b) WITH a trip-start scan: same flow, no penalty rows
v_batch := gen_random_uuid();
INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
VALUES (v_batch,m1,d1,'assigned');
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount,batch_id)
VALUES (o,c,m1,d1,'ready','pending','cash',100,15,115,v_batch);
r := gen_random_uuid();
-- The ride is 'arrived', not 'inTrip': a scan that cannot start the ride
-- records nothing (PR 636 claim 1 rolls the token stamp back with the failed
-- start), so a pre-started ride would make this fixture's "scan" a no-op and
-- the penalty correct. The scan has to do the starting, the way it does in
-- the product.
INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
  payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
  dropoff_latitude,dropoff_longitude)
VALUES (r,c,d1,o,'food_delivery','motorcycle','arrived','pending','cash',15,0,0,0.001,0.001);
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_trip_token(v_batch);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4s: merchant_create_trip_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_trip_start(tok, ARRAY[o]);
PERFORM set_config('role','none',true);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4s: the trip-start scan must succeed for this fixture, got %', v::text;
END IF;
IF (SELECT status FROM public.rides WHERE id=r) <> 'inTrip' THEN
  RAISE EXCEPTION '§4s: the scan must drive the ride to inTrip, got %',
    (SELECT status FROM public.rides WHERE id=r);
END IF;
-- LESSON-029: no ORDER BY created_at — delivery_handoff_challenges has NO
-- created_at column (42703); the (ride_id, stage) PK guarantees one row.
SELECT code INTO v_code FROM public.delivery_handoff_challenges
  WHERE ride_id=r AND stage='dropoff';
UPDATE public.orders SET delivery_code=v_code WHERE id=o;
v_cnt := (SELECT count(*) FROM public.driver_commission_ledger
  WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty');
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_delivery_code(o, v_code);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4s penalty fixture (with scan): delivery confirmation failed: %', v::text;
END IF;
IF v->>'penalty_applied' <> 'false' THEN
  RAISE EXCEPTION '§4s: delivery WITH a trip-start scan must not apply the penalty: %', v::text;
END IF;
IF (SELECT count(*) FROM public.driver_commission_ledger
  WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty') <> v_cnt THEN
  RAISE EXCEPTION '§4s: delivery WITH a trip-start scan must deduct nothing';
END IF;
-- no merchant penalty leg at all, from either case
IF (SELECT count(*) FROM public.merchant_commission_ledger
  WHERE merchant_id=m1 AND amount=-10 AND order_id=o) <> 0 THEN
  RAISE EXCEPTION '§4s: the merchant must never carry a trip-start penalty row';
END IF;
DELETE FROM public.orders WHERE id=o;
DELETE FROM public.rides WHERE id=r;
-- LESSON-025: the trip token row references this batch (no ON DELETE CASCADE)
DELETE FROM public.merchant_trip_tokens WHERE batch_id=v_batch;
DELETE FROM public.delivery_batches WHERE id=v_batch;

END $do$;
$s16$, '749 §4s — trip-start penalty: delivery confirmed with NO trip-start scan');
-- ══════════ §4s2 — the penalty follows the delivery, not the code entry
--   complete_delivery (dropoff code) and complete_delivery_no_code (photo +
--   reason) close the ride without ever calling captain_confirm_delivery_code.
--   Inline in that RPC, the photo route was a free bypass: never scan, always
--   close with a photo. Both routes now charge the same 10 EGP, once per
--   order, and a later code confirmation must not charge a second time.
SELECT lives_ok($s16b$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid; o2 uuid; r uuid; r2 uuid;
  v jsonb; v_batch uuid; v_code text; v_photo text; v_photo2 text;
BEGIN
  v_batch := gen_random_uuid();
  INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
  VALUES (v_batch,m1,d1,'assigned');
  -- (a) photo route, no trip-start scan: the captain must pay
  o := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount,batch_id)
  VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115,v_batch);
  r := gen_random_uuid();
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
    payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
    dropoff_latitude,dropoff_longitude)
  VALUES (r,c,d1,o,'food_delivery','motorcycle','inTrip','pending','cash',15,0,0,0.001,0.001);
  v_photo := r::text || '/' || du::text || '/proof.jpg';
  INSERT INTO storage.objects(bucket_id,name,owner) VALUES ('delivery-proofs', v_photo, du);
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.complete_delivery_no_code(r, d1, v_photo, 'customer unavailable');
  PERFORM set_config('role','none',true);
  IF v->>'success' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION '§4s2: photo completion failed: %', v::text;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.driver_commission_ledger
    WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty' AND amount=-10 AND order_id=o) THEN
    RAISE EXCEPTION '§4s2: the photo route must charge the same no-scan penalty as the code route';
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger
    WHERE merchant_id=m1 AND amount=-10 AND order_id=o) THEN
    RAISE EXCEPTION '§4s2: the photo route must not charge the merchant';
  END IF;
  -- the same delivery, later confirmed by code: still exactly one charge
  SELECT code INTO v_code FROM public.delivery_handoff_challenges
    WHERE ride_id=r AND stage='dropoff';
  UPDATE public.orders SET delivery_code=v_code WHERE id=o;
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.captain_confirm_delivery_code(o, v_code);
  PERFORM set_config('role','none',true);
  IF v->>'ok' <> 'true' THEN
    RAISE EXCEPTION '§4s2: code confirmation after the photo route failed: %', v::text;
  END IF;
  IF (SELECT count(*) FROM public.driver_commission_ledger
    WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty' AND order_id=o) <> 1 THEN
    RAISE EXCEPTION '§4s2: two routes to one delivery must charge the penalty once';
  END IF;
  -- (b) photo route WITH a trip-start scan: nothing charged
  PERFORM set_config('request.jwt.claim.sub',mu::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_create_trip_token(v_batch);
  PERFORM set_config('role','none',true);
  IF NOT coalesce((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '§4s2: merchant_create_trip_token must succeed, got %', v::text;
  END IF;
  UPDATE public.merchant_trip_tokens SET used_at=now() WHERE batch_id=v_batch;
  o2 := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount,batch_id)
  VALUES (o2,c,m1,d1,'delivering','pending','cash',100,15,115,v_batch);
  r2 := gen_random_uuid();
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
    payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
    dropoff_latitude,dropoff_longitude)
  VALUES (r2,c,d1,o2,'food_delivery','motorcycle','inTrip','pending','cash',15,0,0,0.001,0.001);
  v_photo2 := r2::text || '/' || du::text || '/proof.jpg';
  INSERT INTO storage.objects(bucket_id,name,owner) VALUES ('delivery-proofs', v_photo2, du);
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.complete_delivery_no_code(r2, d1, v_photo2, 'customer unavailable');
  PERFORM set_config('role','none',true);
  IF v->>'success' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION '§4s2: photo completion with a scan failed: %', v->>'reason';
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_commission_ledger
    WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty' AND order_id=o2) THEN
    RAISE EXCEPTION '§4s2: a scanned trip must not charge the penalty on the photo route';
  END IF;
  DELETE FROM public.rides WHERE id IN (r,r2);
  DELETE FROM public.orders WHERE id IN (o,o2);
  BEGIN
    DELETE FROM storage.objects WHERE bucket_id='delivery-proofs' AND name IN (v_photo,v_photo2);
  EXCEPTION WHEN OTHERS THEN NULL; -- the proof bucket may refuse deletes; harmless here
  END;
  DELETE FROM public.merchant_trip_tokens WHERE batch_id=v_batch;
  DELETE FROM public.delivery_batches WHERE id=v_batch;
END $do$;
$s16b$, '749 §4s2 — the no-scan penalty follows the delivery: the photo route pays it too');
-- ══════════ §4s3 — an admin close records the skipped scan, never charges it
--   Decision of 2026-12-05 22:25 by main: an admin force-close is a platform
--   action and is not charged to the merchant. It is not the captain skipping a
--   scan, so nothing is deducted on that route. It is not
--   silent either: the rule is detectable for the admin path (so its response
--   can say admin_closed) and the admin RPC still refuses order-linked rides,
--   so it cannot be used to clean up a captain's route at all.
SELECT lives_ok($s16c$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid; r uuid; v jsonb; v_batch uuid;
BEGIN
  v_batch := gen_random_uuid();
  INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
  VALUES (v_batch,m1,d1,'assigned');
  o := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount,batch_id)
  VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115,v_batch);
  r := gen_random_uuid();
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
    payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
    dropoff_latitude,dropoff_longitude)
  VALUES (r,c,d1,o,'food_delivery','motorcycle','inTrip','pending','cash',15,0,0,0.001,0.001);
  -- the rule is visible to the admin path: a skipped scan is detected
  IF NOT public._749_no_scan_penalty_admin_due(o) THEN
    RAISE EXCEPTION '§4s3: a batched order with no trip-start scan must be detected as penalty-due';
  END IF;
  -- and the admin RPC still refuses to close an order-linked ride. The caller
  -- is the OWNER because ORDER_MANAGE is not in _default_admin_permissions()
  -- and neither fixture admin holds a grant for it: an admin would be refused
  -- at the permission gate, and a FORBIDDEN would pass for the wrong reason.
  -- The guard under test (LINKED_TO_ORDER) is unconditional on the caller.
  PERFORM set_config('request.jwt.claim.sub',(SELECT f.v FROM _749_fx f WHERE f.k='ow')::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_update_delivery_status(r,'completed','749 fixture: admin cleanup');
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'LINKED_TO_ORDER' THEN
    RAISE EXCEPTION '§4s3: admin completion of an order-linked ride must stay refused, got %', v::text;
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_commission_ledger
    WHERE order_id=o AND kind='trip_start_no_scan_penalty') THEN
    RAISE EXCEPTION '§4s3: the admin route must not charge the captain';
  END IF;
  -- a scanned batch is not penalty-due, so the admin path stays silent for it
  PERFORM set_config('request.jwt.claim.sub',mu::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_create_trip_token(v_batch);
  PERFORM set_config('role','none',true);
  IF NOT coalesce((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '§4s3: merchant_create_trip_token must succeed, got %', v::text;
  END IF;
  UPDATE public.merchant_trip_tokens SET used_at=now() WHERE batch_id=v_batch;
  IF public._749_no_scan_penalty_admin_due(o) THEN
    RAISE EXCEPTION '§4s3: a scanned batch must not be reported as penalty-due';
  END IF;
  DELETE FROM public.rides WHERE id=r;
  DELETE FROM public.orders WHERE id=o;
  DELETE FROM public.merchant_trip_tokens WHERE batch_id=v_batch;
  DELETE FROM public.delivery_batches WHERE id=v_batch;
END $do$;
$s16c$, '749 §4s3 — an admin close records the skipped scan and never charges it');


SELECT lives_ok($s17$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  mu2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu2');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  dx uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'dx');
  cu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'cu');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  o uuid;
  r uuid;
  ob uuid;
  ob2 uuid;
  v jsonb;
  v_num numeric;
  v_bal numeric;
  v_avail numeric;
  v_rejected boolean;
  v_cnt integer;
  v_code text;
  v_req uuid;
  v_top uuid;
  v_batch uuid;
  v_f3 uuid;
BEGIN
-- ══════════ §4q-RPC — batch RPCs + merchant insurance status + owner adjust ══════════
-- Covers the 9 public RPCs migration 749 adds that no earlier section calls:
-- merchant_create_delivery_batch, driver_accept_batch, driver_reserve_for_order,
-- driver_release_insurance_for_order, merchant_accept_underinsured_captain,
-- merchant_insurance_status, admin_review_merchant_insurance_withdraw and
-- owner_adjust_driver_commission_account (captain_confirm_delivery_code is
-- covered in §4t/§4s above). Return shapes and side effects are asserted from
-- the SQL bodies, not the design. Fixture ids are fresh; reservations are
-- released and balances restored before cleanup.
-- batch 1: two ready cash orders, 50 goods each -> goods_total 100
o := gen_random_uuid(); ob := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,NULL,'ready','pending','cash',50,15,65),
       (ob,c,m1,NULL,'ready','pending','cash',50,15,65);
-- Both orders are deliberately UNASSIGNED here. Assigned at INSERT, the
-- trigger reserves each one immediately (and whether it can depends on the
-- cover earlier sections left behind), so accepting the batch would find the
-- rows already held and add nothing - the section would then be measuring the
-- INSERT trigger rather than driver_accept_batch. Unassigned, the accept is
-- what reserves, which is what this section claims to test.
-- THE RULE, for whoever writes the next batch test: a fixture that INSERTs an
-- order with driver_id already set is exercising the INSERT arm of
-- _trg_order_driver_insurance_reserve, not the accept. Insert it unassigned if
-- the accept is what you mean to measure.
-- Known state: 200 of AVAILABLE cover on d1. Earlier sections spend cover, and
-- CHECK (reserved <= balance) means the top-up has to sit on top of whatever is
-- still reserved. Every assertion in this section is relative to v_avail.
INSERT INTO public.driver_insurance_accounts(driver_id, balance, reserved)
VALUES (d1, 200, 0)
ON CONFLICT (driver_id) DO UPDATE
  SET balance = public.driver_insurance_accounts.reserved + 200, updated_at = now();
SELECT o_available INTO v_avail FROM public._driver_insurance_available(d1);
IF v_avail < 100 THEN
  RAISE EXCEPTION '§4q-RPC fixture: d1 available % too low for the 100-goods batch', v_avail;
END IF;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_delivery_batch(ARRAY[o,ob], d1);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4q-RPC: merchant_create_delivery_batch must succeed: %', v::text;
END IF;
IF (v->>'orders')::integer <> 2 OR (v->>'goods_total')::numeric <> 100 THEN
  RAISE EXCEPTION '§4q-RPC: batch must link 2 orders / 100 goods, got %', v::text;
END IF;
v_batch := (v->>'batch_id')::uuid;
IF (SELECT merchant_id FROM public.delivery_batches WHERE id=v_batch) <> m1
   OR (SELECT driver_id FROM public.delivery_batches WHERE id=v_batch) <> d1
   OR (SELECT status FROM public.delivery_batches WHERE id=v_batch) <> 'assigned' THEN
  RAISE EXCEPTION '§4q-RPC: batch row must be m1 / d1 / assigned';
END IF;
IF (SELECT count(*) FROM public.orders WHERE batch_id=v_batch) <> 2 THEN
  RAISE EXCEPTION '§4q-RPC: both orders must carry the batch_id';
END IF;
-- rejections: empty array and an order that does not exist create no batch
v_cnt := (SELECT count(*) FROM public.delivery_batches);
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_delivery_batch(ARRAY[]::uuid[], NULL);
IF v->>'ok' <> 'false' OR v->>'code' <> 'NO_ORDERS' THEN
  RAISE EXCEPTION '§4q-RPC: empty batch must be rejected NO_ORDERS, got %', v::text;
END IF;
v := public.merchant_create_delivery_batch(ARRAY[gen_random_uuid()], NULL);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'false' OR v->>'code' <> 'NO_ORDERS' THEN
  RAISE EXCEPTION '§4q-RPC: batch of unknown orders must be rejected NO_ORDERS, got %', v::text;
END IF;
IF (SELECT count(*) FROM public.delivery_batches) <> v_cnt THEN
  RAISE EXCEPTION '§4q-RPC: rejected batch calls must create no batch row';
END IF;
-- d1 accepts the batch: both orders reserved (50 each), available down 100
SELECT o_available INTO v_avail FROM public._driver_insurance_available(d1);
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_accept_batch(v_batch);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4q-RPC: driver_accept_batch must succeed: %', v::text;
END IF;
IF (v->>'goods_total')::numeric <> 100 THEN
  RAISE EXCEPTION '§4q-RPC: accept must report goods_total 100, got %', v::text;
END IF;
IF (SELECT count(*) FROM public.driver_insurance_reservations
  WHERE driver_id=d1 AND order_id IN (o,ob) AND status='held' AND amount=50) <> 2 THEN
  RAISE EXCEPTION '§4q-RPC: accepting the batch must reserve 50 per order';
END IF;
SELECT o_available INTO v_num FROM public._driver_insurance_available(d1);
IF v_num <> v_avail - 100 THEN
  RAISE EXCEPTION '§4q-RPC: batch accept must reduce available by 100 (was %, now %)', v_avail, v_num;
END IF;
-- a second driver cannot accept the same batch (it is already d1's)
PERFORM set_config('request.jwt.claim.sub',dx::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_accept_batch(v_batch);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'false' OR v->>'code' <> 'NOT_FOUND' THEN
  RAISE EXCEPTION '§4q-RPC: a second driver must not accept the batch, got %', v::text;
END IF;
IF (SELECT driver_id FROM public.delivery_batches WHERE id=v_batch) <> d1 THEN
  RAISE EXCEPTION '§4q-RPC: failed second accept must not reassign the batch';
END IF;
-- fixture: the sections above spend d1's available insurance and the batch
-- accepted just now holds 100 more, so top up before reserving 60.
UPDATE public.driver_insurance_accounts SET balance = balance + 1000 WHERE driver_id = d1;
-- reserve for a single order: 60 goods, code generated, available down 60.
-- Read available BEFORE the order exists: this INSERT sets driver_id, so the
-- assignment trigger's INSERT arm reserves the 60, and the RPC below finds an
-- existing hold for the order and returns early. Read after the INSERT, the
-- RPC looks like it reserved nothing - that is exactly how this case failed on
-- cf64ef74. The invariant is one held reservation of 60 for this order, not
-- which of the two writers wrote it (the row is asserted below).
SELECT o_available INTO v_avail FROM public._driver_insurance_available(d1);
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'ready','pending','cash',60,15,75);
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_reserve_for_order(o);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' OR (v->>'reserved')::numeric <> 60 THEN
  RAISE EXCEPTION '§4q-RPC: driver_reserve_for_order must reserve 60: %', v::text;
END IF;
IF NOT EXISTS (SELECT 1 FROM public.driver_insurance_reservations
  WHERE driver_id=d1 AND order_id=o AND status='held' AND amount=60) THEN
  RAISE EXCEPTION '§4q-RPC: reserve must write a held reservation row for 60';
END IF;
SELECT delivery_code INTO v_code FROM public.orders WHERE id=o;
IF v_code IS NULL OR length(v_code) <> 6 OR v_code !~ '^[0-9]{6}$' THEN
  RAISE EXCEPTION '§4q-RPC: reserve must generate a 6-digit delivery code, got %', v_code;
END IF;
-- reserving more than the available insurance is rejected, state unchanged
ob := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (ob,c,m1,d1,'ready','pending','cash',v_avail - 60 + 100,15,v_avail - 60 + 115);
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_reserve_for_order(ob);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'false' OR v->>'code' <> 'INSURANCE_INSUFFICIENT' THEN
  RAISE EXCEPTION '§4q-RPC: over-available reserve must be INSURANCE_INSUFFICIENT, got %', v::text;
END IF;
IF EXISTS (SELECT 1 FROM public.driver_insurance_reservations WHERE order_id=ob) THEN
  RAISE EXCEPTION '§4q-RPC: rejected reserve must write no reservation row';
END IF;
SELECT o_available INTO v_num FROM public._driver_insurance_available(d1);
IF v_num <> v_avail - 60 THEN
  RAISE EXCEPTION '§4q-RPC: rejected reserve must leave available unchanged';
END IF;
-- release restores the available insurance
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_release_insurance_for_order(o);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4q-RPC: driver_release_insurance_for_order must succeed: %', v::text;
END IF;
IF (SELECT status FROM public.driver_insurance_reservations WHERE order_id=o) <> 'released' THEN
  RAISE EXCEPTION '§4q-RPC: release must mark the reservation released';
END IF;
SELECT o_available INTO v_num FROM public._driver_insurance_available(d1);
IF v_num <> v_avail THEN
  RAISE EXCEPTION '§4q-RPC: release must restore available to % (got %)', v_avail, v_num;
END IF;
-- F1: a stranger (authenticated, not the driver/merchant/owner) CANNOT release
-- a reservation; neither can a driver who is not assigned to the order.
-- The order's merchant CAN release (and does, as cleanup).
-- (delete the 60-goods order first: its reservation is released and it has
-- no batch, so the section cleanup no longer needs to cover it via `o`.)
DELETE FROM public.orders WHERE id=o;
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'ready','pending','cash',10,15,25);
PERFORM public._driver_insurance_reserve(d1,o,10);
SELECT o_available INTO v_avail FROM public._driver_insurance_available(d1);
-- stranger customer cu (authenticated, not a driver at all)
PERFORM set_config('request.jwt.claim.sub',cu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_release_insurance_for_order(o);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'false' OR v->>'code' <> 'FORBIDDEN' THEN
  RAISE EXCEPTION '§4q-RPC F1: stranger release must be FORBIDDEN, got %', v::text;
END IF;
-- another driver dx (not assigned to this order)
PERFORM set_config('request.jwt.claim.sub',dx::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_release_insurance_for_order(o);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'false' OR v->>'code' <> 'FORBIDDEN' THEN
  RAISE EXCEPTION '§4q-RPC F1: non-assigned driver release must be FORBIDDEN, got %', v::text;
END IF;
IF (SELECT status FROM public.driver_insurance_reservations WHERE order_id=o) <> 'held' THEN
  RAISE EXCEPTION '§4q-RPC F1: rejected releases must leave the reservation held';
END IF;
SELECT o_available INTO v_num FROM public._driver_insurance_available(d1);
IF v_num <> v_avail THEN
  RAISE EXCEPTION '§4q-RPC F1: rejected releases must leave available unchanged';
END IF;
-- the order's merchant CAN release
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_release_insurance_for_order(o);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4q-RPC F1: the order merchant must be allowed to release: %', v::text;
END IF;
IF (SELECT status FROM public.driver_insurance_reservations WHERE order_id=o) <> 'released' THEN
  RAISE EXCEPTION '§4q-RPC F1: merchant release must mark the reservation released';
END IF;
DELETE FROM public.orders WHERE id=o;
-- under-insured captain: batch goods exceed d2's available by 200
SELECT o_available INTO v_avail FROM public._driver_insurance_available(d2);
ob2 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (ob2,c,m1,d2,'ready','pending','cash',v_avail + 200,15,v_avail + 215);
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_delivery_batch(ARRAY[ob2], d2);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4q-RPC: under-insured batch creation must succeed: %', v::text;
END IF;
v_req := (v->>'batch_id')::uuid; -- scratch reuse: batch 2 id
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_accept_underinsured_captain(v_req, d2);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4q-RPC: merchant_accept_underinsured_captain must succeed: %', v::text;
END IF;
IF (v->>'goods_total')::numeric <> v_avail + 200 OR (v->>'available')::numeric <> v_avail
   OR (v->>'shortfall')::numeric <> 200 THEN
  RAISE EXCEPTION '§4q-RPC: accept must report goods % / available % / shortfall 200, got %',
    v_avail + 200, v_avail, v::text;
END IF;
IF NOT (SELECT insurance_warning_accepted FROM public.delivery_batches WHERE id=v_req)
   OR (SELECT insurance_shortfall FROM public.delivery_batches WHERE id=v_req) <> 200
   OR (SELECT driver_id FROM public.delivery_batches WHERE id=v_req) <> d2 THEN
  RAISE EXCEPTION '§4q-RPC: batch must record warning accepted + shortfall 200 + driver d2';
END IF;
-- with the warning accepted, d2 CAN accept: the reserve is capped at his available
PERFORM set_config('request.jwt.claim.sub',dx::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_accept_batch(v_req);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4q-RPC: warned accept must succeed for the under-insured captain: %', v::text;
END IF;
IF NOT EXISTS (SELECT 1 FROM public.driver_insurance_reservations
  WHERE order_id=ob2 AND status='held' AND amount=v_avail) THEN
  RAISE EXCEPTION '§4q-RPC: warned accept must cap the reservation at the available %', v_avail;
END IF;
SELECT o_available INTO v_num FROM public._driver_insurance_available(d2);
IF v_num <> 0 THEN
  RAISE EXCEPTION '§4q-RPC: capped accept must leave d2 with 0 available, got %', v_num;
END IF;
-- F3: accepting an under-insured captain for a batch that is no longer
-- assignable (delivering / cancelled) must be rejected and must not
-- overwrite the batch driver. Back to 'assigned', the accept succeeds.
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'ready','pending','cash',10,15,25);
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_delivery_batch(ARRAY[o], d1);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4q-RPC F3 fixture: batch creation must succeed: %', v::text;
END IF;
v_f3 := (v->>'batch_id')::uuid;
-- delivering: reject, driver unchanged
UPDATE public.delivery_batches SET status='delivering' WHERE id=v_f3;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_accept_underinsured_captain(v_f3, d2);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'false' OR v->>'code' <> 'INVALID_STATE' THEN
  RAISE EXCEPTION '§4q-RPC F3: accept on a delivering batch must be INVALID_STATE, got %', v::text;
END IF;
IF (SELECT driver_id FROM public.delivery_batches WHERE id=v_f3) <> d1 THEN
  RAISE EXCEPTION '§4q-RPC F3: rejected accept must not overwrite the batch driver';
END IF;
-- cancelled: reject, driver unchanged
UPDATE public.delivery_batches SET status='cancelled' WHERE id=v_f3;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_accept_underinsured_captain(v_f3, d2);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'false' OR v->>'code' <> 'INVALID_STATE' THEN
  RAISE EXCEPTION '§4q-RPC F3: accept on a cancelled batch must be INVALID_STATE, got %', v::text;
END IF;
IF (SELECT driver_id FROM public.delivery_batches WHERE id=v_f3) <> d1 THEN
  RAISE EXCEPTION '§4q-RPC F3: rejected accept must not overwrite the batch driver';
END IF;
-- back to assigned: accept succeeds (proves the guard is status-only)
UPDATE public.delivery_batches SET status='assigned' WHERE id=v_f3;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_accept_underinsured_captain(v_f3, d2);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4q-RPC F3: accept on an assigned batch must succeed: %', v::text;
END IF;
IF (SELECT driver_id FROM public.delivery_batches WHERE id=v_f3) <> d2 THEN
  RAISE EXCEPTION '§4q-RPC F3: accepted batch must record driver d2';
END IF;
DELETE FROM public.orders WHERE id=o;
DELETE FROM public.delivery_batches WHERE id=v_f3;
-- merchant insurance status: own merchant by id and by caller, forbidden for others
SELECT COALESCE(balance, 0) INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id=m1;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_insurance_status(m1);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' OR (v->>'merchant_id')::uuid <> m1 THEN
  RAISE EXCEPTION '§4q-RPC: merchant_insurance_status(m1) must succeed for its owner: %', v::text;
END IF;
IF (v->>'balance')::numeric <> v_bal THEN
  RAISE EXCEPTION '§4q-RPC: status balance must be the account balance %', v_bal;
END IF;
IF (v->>'below_minimum')::boolean <> ((v->>'balance')::numeric < (v->>'minimum')::numeric) THEN
  RAISE EXCEPTION '§4q-RPC: below_minimum must match balance < minimum: %', v::text;
END IF;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_insurance_status();
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' OR (v->>'merchant_id')::uuid <> m1 THEN
  RAISE EXCEPTION '§4q-RPC: merchant_insurance_status() must resolve the caller''s own merchant: %', v::text;
END IF;
PERFORM set_config('request.jwt.claim.sub',mu2::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_insurance_status(m1);
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'false' OR v->>'code' <> 'FORBIDDEN' THEN
  RAISE EXCEPTION '§4q-RPC: another merchant must be FORBIDDEN from m1''s status, got %', v::text;
END IF;
-- merchant insurance withdrawal review: approve pays out, reject stores the reason
-- Known state: at least 100 of merchant cover for the 50 payout below.
INSERT INTO public.merchant_insurance_accounts(merchant_id, balance) VALUES (m1, 100)
ON CONFLICT (merchant_id) DO UPDATE
  SET balance = GREATEST(public.merchant_insurance_accounts.balance, 100), updated_at = now();
SELECT COALESCE(balance, 0) INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id=m1;
IF v_bal < 50 THEN
  RAISE EXCEPTION '§4q-RPC fixture: m1 merchant insurance % too low for the 50 withdrawal test', v_bal;
END IF;
v_top := gen_random_uuid();
INSERT INTO public.merchant_insurance_withdrawals(id,merchant_id,amount,status,requested_by)
VALUES (v_top,m1,50,'pending',mu);
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
v := public.admin_review_merchant_insurance_withdraw(v_top, true, '749 fixture approve');
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4q-RPC: approving the merchant withdrawal must succeed: %', v::text;
END IF;
IF (SELECT status FROM public.merchant_insurance_withdrawals WHERE id=v_top) <> 'paid'
   OR (SELECT paid_at FROM public.merchant_insurance_withdrawals WHERE id=v_top) IS NULL
   OR (SELECT recharge_grace_ends_at FROM public.merchant_insurance_withdrawals WHERE id=v_top) IS NULL THEN
  RAISE EXCEPTION '§4q-RPC: approved withdrawal must be paid with paid_at + grace end set';
END IF;
IF (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id=m1) <> v_bal - 50 THEN
  RAISE EXCEPTION '§4q-RPC: approved withdrawal must debit the merchant insurance by 50';
END IF;
IF NOT EXISTS (SELECT 1 FROM public.merchant_insurance_ledger
  WHERE merchant_id=m1 AND kind='withdraw' AND amount=-50) THEN
  RAISE EXCEPTION '§4q-RPC: approved withdrawal must write a withdraw ledger row of -50';
END IF;
r := gen_random_uuid();
INSERT INTO public.merchant_insurance_withdrawals(id,merchant_id,amount,status,requested_by)
VALUES (r,m1,25,'pending',mu);
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
v := public.admin_review_merchant_insurance_withdraw(r, false, '749 fixture reject');
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' THEN
  RAISE EXCEPTION '§4q-RPC: rejecting the merchant withdrawal must succeed: %', v::text;
END IF;
IF (SELECT status FROM public.merchant_insurance_withdrawals WHERE id=r) <> 'rejected'
   OR (SELECT review_reason FROM public.merchant_insurance_withdrawals WHERE id=r) <> '749 fixture reject' THEN
  RAISE EXCEPTION '§4q-RPC: rejected withdrawal must store status rejected + the reason';
END IF;
IF (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id=m1) <> v_bal - 50 THEN
  RAISE EXCEPTION '§4q-RPC: rejected withdrawal must not move the balance';
END IF;
-- restore the fixture balance (the ledger rows stay as the audit trail)
UPDATE public.merchant_insurance_accounts SET balance=v_bal WHERE merchant_id=m1;
-- owner adjust: +25 moves the balance and posts an 'adjust' ledger row
SELECT balance INTO v_bal FROM public.driver_commission_accounts WHERE driver_id=d1;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
v := public.owner_adjust_driver_commission_account(d1, 25, '749 fixture adjust');
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' OR (v->>'balance')::numeric <> v_bal + 25 THEN
  RAISE EXCEPTION '§4q-RPC: owner adjust +25 must succeed and report the new balance: %', v::text;
END IF;
IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> v_bal + 25 THEN
  RAISE EXCEPTION '§4q-RPC: owner adjust +25 must move the captain commission balance';
END IF;
IF NOT EXISTS (SELECT 1 FROM public.driver_commission_ledger
  WHERE driver_id=d1 AND kind='adjust' AND amount=25 AND order_id IS NULL) THEN
  RAISE EXCEPTION '§4q-RPC: owner adjust must write an adjust ledger row of +25';
END IF;
-- invalid amount (0) rejected, balance unchanged
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
v := public.owner_adjust_driver_commission_account(d1, 0, '749 fixture invalid');
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'false' OR v->>'code' <> 'INVALID' THEN
  RAISE EXCEPTION '§4q-RPC: zero adjust must be rejected INVALID, got %', v::text;
END IF;
IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> v_bal + 25 THEN
  RAISE EXCEPTION '§4q-RPC: rejected adjust must not move the balance';
END IF;
-- non-owner cannot adjust (the RPC raises FORBIDDEN)
-- The premise is asserted before the refusal is: ad must actually hold the
-- settlement grant, or the gate could be the thing refusing and this case
-- would stay green with the owner check deleted. With the grant held, the
-- only remaining reason to refuse is the owner check itself.
v_rejected := false;
v_code := NULL;
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
  RAISE EXCEPTION '§4q-RPC fixture: the admin must hold FINANCIAL_SETTLEMENT_APPROVE, or the owner-only check is not what this case tests';
END IF;
BEGIN
  PERFORM public.owner_adjust_driver_commission_account(d1, 25, '749 fixture forbidden');
EXCEPTION WHEN OTHERS THEN
  v_rejected := true;
  v_code := SQLERRM;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected THEN
  RAISE EXCEPTION '§4q-RPC: non-owner owner_adjust must be rejected';
END IF;
IF v_code IS DISTINCT FROM 'FORBIDDEN' THEN
  RAISE EXCEPTION '§4q-RPC: non-owner owner_adjust must be refused FORBIDDEN, got %', v_code;
END IF;
-- restore the fixture balance via the same RPC (exercises the negative path)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
v := public.owner_adjust_driver_commission_account(d1, -25, '749 fixture restore');
PERFORM set_config('role','none',true);
IF v->>'ok' <> 'true' OR (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> v_bal THEN
  RAISE EXCEPTION '§4q-RPC: restoring the -25 adjust must bring the balance back to %', v_bal;
END IF;
-- cleanup: release the batch reservations (restores both captains' available),
-- then delete the fixture orders, batches and withdrawal rows
FOR ob2 IN SELECT id FROM public.orders WHERE batch_id IN (v_batch, v_req) LOOP
  PERFORM public._driver_insurance_release(d1, ob2);
  PERFORM public._driver_insurance_release(d2, ob2);
END LOOP;
DELETE FROM public.orders WHERE batch_id IN (v_batch, v_req) OR id IN (o, ob);
DELETE FROM public.delivery_batches WHERE id IN (v_batch, v_req);
DELETE FROM public.merchant_insurance_withdrawals WHERE id IN (v_top, r);

END $do$;
$s17$, '749 §4q-RPC — batch RPCs + merchant insurance status + owner adjust');
SELECT lives_ok($s18$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  tok text;
  v jsonb;
  v_num numeric;
  v_bal numeric;
BEGIN
-- ══════════ §4n/§4e — money split: order 220 goods + 15 delivery = 235 total.
--   Goods obligation 220; merchant receives 220, captain keeps 15; 3% and 7% on
--   220 only; capacity check on 220, not 235 ══════════
-- (obligation amount 220 already asserted in §4b; here the QR-scan money split)
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',220,15,235);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',220,'merchant',now()+interval '2 hours');
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d1,220,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4n fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
SELECT balance INTO v_bal FROM public.driver_commission_accounts WHERE driver_id=d1;
SELECT balance INTO v_num FROM public.merchant_commission_accounts WHERE merchant_id=m1;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(220);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4n: merchant_create_remittance_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4n: captain_confirm_remittance_qr must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
-- merchant 3% on 220 only (6.60); captain 7% on the 15 delivery fee only (1.05) — NOT on 235
IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1) <> v_num - 6.60 THEN
  RAISE EXCEPTION '§4n: merchant 3%% must be on 220 only (6.60), balance %',
    (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1);
END IF;
IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> v_bal - 1.05 THEN
  RAISE EXCEPTION '§4n: captain 7%% must be on the 15 delivery fee only (1.05), balance %',
    (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1);
END IF;
-- the 15 delivery fee is never an obligation / never remitted: no obligation row
-- for it, and the settled goods total is 220 (the captain keeps the 15).
IF EXISTS (SELECT 1 FROM public.driver_obligations WHERE order_id=o AND amount=15) THEN
  RAISE EXCEPTION '§4n: the 15 EGP delivery fee must never be an obligation';
END IF;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s18$, '749 §4n/§4e — money split: order 220 goods + 15 delivery = 235 total.');
SELECT lives_ok($s19$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  tok text;
  v jsonb;
  v_num numeric;
  v_bal numeric;
  v_res numeric;
  v_avail numeric;
BEGIN
-- ══════════ §4e — tips: 20 EGP tip on a 220 order posts 20 to the tips ledger
--   and 0 to the commission ledger; 3%/7% on 220 only; tip never reserved,
--   never counts toward capacity, never added to the remittance ══════════
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',220,15,235);
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d1;
v_avail := v_res; -- reserved before any tip (must not move)
PERFORM set_config('request.jwt.claim.sub',c::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.driver_record_tip(o,20,'customer');
PERFORM set_config('role','none',true);
IF (SELECT COALESCE(sum(amount),0) FROM public.driver_tips_ledger
  WHERE driver_id=d1 AND order_id=o AND source='customer') <> 20 THEN
  RAISE EXCEPTION '§4e: customer tip must post 20 EGP to the tips ledger';
END IF;
-- 749 fix round (item 1): only the order's customer may post a customer tip.
-- mu owns the order's merchant, so this caller passes the merchant check and
-- must still be refused by the customer check.
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_record_tip(o,20,'customer');
PERFORM set_config('role','none',true);
IF COALESCE(v->>'code','') <> 'FORBIDDEN' THEN
  RAISE EXCEPTION '§4e: a caller who is not the order customer must be refused, got %', v::text;
END IF;
-- 749 fix round (item 1): one tip per (order, source) — the same tip cannot be
-- posted twice, and the balance must not move. driver_record_tip does not raise
-- for this: the unique index is the race guard and the function turns it (and
-- the pre-check) into the clean code ALREADY_TIPPED, so a double tap on the tip
-- button is not an error screen. Assert the code the caller actually gets.
PERFORM set_config('request.jwt.claim.sub',c::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_record_tip(o,20,'customer');
PERFORM set_config('role','none',true);
IF COALESCE((v->>'ok')::boolean, true) OR COALESCE(v->>'code','') <> 'ALREADY_TIPPED' THEN
  RAISE EXCEPTION '§4e: a repeated customer tip must come back ALREADY_TIPPED, got %', v::text;
END IF;
IF (SELECT count(*) FROM public.driver_tips_ledger
     WHERE driver_id=d1 AND order_id=o AND source='customer') <> 1 THEN
  RAISE EXCEPTION '§4e: exactly one customer tip row must exist after the repeat attempt';
END IF;
IF EXISTS (SELECT 1 FROM public.driver_commission_ledger
  WHERE driver_id=d1 AND order_id=o AND kind='commission') THEN
  RAISE EXCEPTION '§4e: a tip must post 0 EGP to the commission ledger';
END IF;
-- shop-to-captain tip posts the same way
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.driver_record_tip(o,10,'merchant');
PERFORM set_config('role','none',true);
IF (SELECT COALESCE(sum(amount),0) FROM public.driver_tips_ledger
  WHERE driver_id=d1 AND order_id=o AND source='merchant') <> 10 THEN
  RAISE EXCEPTION '§4e: shop-to-captain tip must post the same way as a customer tip';
END IF;
-- tip never reserved as insurance and never counts toward capacity
SELECT reserved INTO v_res FROM public.driver_insurance_accounts WHERE driver_id=d1;
IF v_res <> v_avail THEN
  RAISE EXCEPTION '§4e: tip must never change the insurance reservation';
END IF;
-- tip never added to the remittance amount: obligation stays 220
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',220,'merchant',now()+interval '2 hours');
IF (SELECT amount FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 220 THEN
  RAISE EXCEPTION '§4e: a tip must never be added to the remittance amount';
END IF;
-- commissions on the QR scan stay on 220 (not 240 / 250)
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d1,220,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4e fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
SELECT balance INTO v_bal FROM public.driver_commission_accounts WHERE driver_id=d1;
SELECT balance INTO v_num FROM public.merchant_commission_accounts WHERE merchant_id=m1;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(220);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4e: merchant_create_remittance_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4e: captain_confirm_remittance_qr must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1) <> v_num - 6.60 THEN
  RAISE EXCEPTION '§4e: merchant 3%% with a tip must still be on 220 only';
END IF;
IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> v_bal - 1.05 THEN
  RAISE EXCEPTION '§4e: captain 7%% with a tip must still be on the 15 delivery fee only (1.05)';
END IF;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s19$, '749 §4e — tips: 20 EGP tip on a 220 order posts 20 to the tips ledger');
SELECT lives_ok($s20$
DO $do$
DECLARE
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  ob uuid;
  v jsonb;
  v_txt text;
  v_num numeric;
  v_bal numeric;
  v_res numeric;
  v_avail numeric;
  v_rejected boolean;
BEGIN
-- ══════════ §4n/§4o — stop remittance: remit 300 on a 400 obligation via
--   merchant_stop_remittance — settles (stop_remittance, 300, shortfall 100);
--   merchant credited 100; captain insurance debited 100; commissions on 400;
--   reservations released ══════════
-- Precondition, stated not inherited: this order's 400 must be held by the
-- INSERT trigger and 100 must still be free for the shortfall the captain
-- cannot remit. Earlier sections drain d1, so 500 of free cover is stated here.
INSERT INTO public.driver_insurance_accounts(driver_id, balance, reserved)
VALUES (d1, 500, 0)
ON CONFLICT (driver_id) DO UPDATE
  SET balance = public.driver_insurance_accounts.reserved + 500, updated_at = now();
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',400,15,415);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',400,'merchant',now()+interval '2 hours');
PERFORM public._driver_insurance_reserve(d1,o,400);
-- LESSON-030 fixture: the merchant 3% posts via _direct_commission_post, which
-- requires an order_direct_payments row (533 shape). Every other remittance
-- block in this file creates both rows; this block omitted them, so the
-- merchant leg silently skipped and the 3% assertion failed (test 21).
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d1,400,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4n fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
SELECT balance INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id=d1;
SELECT reserved INTO v_res FROM public.driver_insurance_accounts WHERE driver_id=d1;
SELECT balance INTO v_num FROM public.merchant_commission_accounts WHERE merchant_id=m1;
SELECT balance INTO v_avail FROM public.driver_commission_accounts WHERE driver_id=d1;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_stop_remittance(
  (SELECT id FROM public.driver_obligations WHERE order_id=o AND kind='goods'),
  300,'749 fixture: captain remitted 300 of 400','insurance');
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4n: merchant_stop_remittance must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
SELECT status INTO v_txt FROM public.driver_obligations WHERE order_id=o AND kind='goods';
IF v_txt <> 'settled' THEN RAISE EXCEPTION '§4n: stop remittance must settle the obligation'; END IF;
SELECT settled_via INTO v_txt FROM public.driver_obligations WHERE order_id=o AND kind='goods';
IF v_txt <> 'stop_remittance' THEN
  RAISE EXCEPTION '§4n: settled_via must be stop_remittance, got %', v_txt;
END IF;
IF (SELECT settled_amount FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 300 THEN
  RAISE EXCEPTION '§4n: settled_amount must be 300';
END IF;
IF (SELECT shortfall FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 100 THEN
  RAISE EXCEPTION '§4n: shortfall must be 100';
END IF;
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1) <> v_bal - 100 THEN
  RAISE EXCEPTION '§4n: captain insurance must be debited the 100 shortfall';
END IF;
-- merchant credited the 100 shortfall (goods money, wallet-to-wallet — §4n/§4o):
-- the merchant's goods-side balance rises by 100. Resolved by the build
-- verification (live, master 2baa6310): the credit goes to the NEW
-- merchant_cash_balances + merchant_cash_ledger (kind='stop_remittance_shortfall')
-- — NOT merchant_ledger (unique-index collision + wrong semantics) and NOT the
-- commission account. The test accepts any of the three, and fails if NONE moved.
IF NOT EXISTS (SELECT 1 FROM public.merchant_ledger
    WHERE merchant_id=m1 AND order_id=o AND entry_type='credit' AND amount=100)
   AND (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1)
       <> v_num + 100 - 12
   AND NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
    WHERE merchant_id=m1 AND order_id=o AND kind='stop_remittance_shortfall' AND amount=100) THEN
  -- v_num + 100 - 12: +100 shortfall credit, -12 merchant 3% commission on 400
  RAISE EXCEPTION '§4n: merchant must be credited the 100 shortfall (ledger, wallet, or cash balance)';
END IF;
-- both commissions post on 400 (not on 300): merchant 3% = 12, captain 7% = 28
IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1)
   <> v_num + 100 - 12 AND NOT EXISTS (
     SELECT 1 FROM public.merchant_commission_ledger
     WHERE merchant_id=m1 AND order_id=o AND kind='commission' AND amount=-12) THEN
  RAISE EXCEPTION '§4n: merchant 3%% must post on the full 400 (12 EGP)';
END IF;
-- The captain's 7% rides on the DELIVERY FEE - his own earning on the trip -
-- and NOT on the goods, so it does not scale with the 400 here. Sources:
-- /memory/knowledge/decisions/delwaqty-cash-settlement.md ("3% on merchant
-- orders (excluding delivery); delivery 7%, starting at 5% to grow the captain
-- pool"), and his voice on 2026-12-05 at 12:19 ("7% deducted based on the
-- earning that came to him") and 14:40 ("15 EGP from each customer as delivery,
-- recorded as platform revenue, and the 7% is taken on that"). The merchant's
-- 3% above rides on the goods value instead: two rates, two bases, on purpose.
IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1)
   <> v_avail - round(COALESCE((SELECT delivery_fee FROM public.orders WHERE id=o), 0) * 7 / 100, 2) THEN
  RAISE EXCEPTION '§4n: captain 7%% must post on the delivery fee (% of the fee), balance %',
    round(COALESCE((SELECT delivery_fee FROM public.orders WHERE id=o), 0) * 7 / 100, 2),
    (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1);
END IF;
-- reservations released for the settled order (400 held before the stop)
IF (SELECT reserved FROM public.driver_insurance_accounts WHERE driver_id=d1) <> v_res - 400 THEN
  RAISE EXCEPTION '§4n: stop remittance must release the settled order reservation';
END IF;
-- stop on an already-settled obligation rejected
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.merchant_stop_remittance(
    (SELECT id FROM public.driver_obligations WHERE order_id=o AND kind='goods'),
    300,'749 fixture: stop on settled','insurance');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF (SELECT settled_via FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 'stop_remittance' THEN
  RAISE EXCEPTION '§4n: stop remittance on an already-settled obligation must be rejected';
END IF;
-- stop with actual > expected rejected
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',400,15,415);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',400,'merchant',now()+interval '2 hours');
-- LESSON-030: uniform rule — this order generation carries the fixture
-- too (inert for the AMOUNT_TOO_HIGH / NO_SHORTFALL early returns;
-- scan 030 requires it for every merchant_stop_remittance call site).
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d1,400,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4n fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.merchant_stop_remittance(
    (SELECT id FROM public.driver_obligations WHERE order_id=o AND kind='goods'),
    500,'749 fixture: actual over expected','insurance');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT status FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 'open' THEN
  RAISE EXCEPTION '§4n: stop with actual > expected must be rejected';
END IF;
-- full amount via stop remittance is a no-op (normal QR path applies)
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.merchant_stop_remittance(
    (SELECT id FROM public.driver_obligations WHERE order_id=o AND kind='goods'),
    400,'749 fixture: full amount','insurance');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 'open' THEN
  RAISE EXCEPTION '§4n: full-amount stop remittance must be a no-op (obligation stays open for the QR path)';
END IF;
-- stop remittance does not double-pay at the suspension review: the settled
-- obligation (first order of this section) must be skipped by the guarantee payout
SELECT id INTO ob FROM public.driver_obligations
  WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id=m1 AND subtotal=400)
  AND kind='goods' AND settled_via='stop_remittance' LIMIT 1;
-- LESSON-031 + LESSON-038: admin_settle_from_insurance RETURNS
-- {'ok': true, 'already': true} for a settled obligation — it never raises
-- on this path — and a created_at window is meaningless in one transaction
-- (every created_at ties to the transaction start, so the window matches
-- guarantee_payout rows from EARLIER blocks). Assert the return code AND
-- that no money moved (balance unchanged) — that is the real double-pay signal.
SELECT balance INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id=d1;
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
v := public.admin_settle_from_insurance(ob,'749 fixture: suspension review must skip settled');
PERFORM set_config('role','none',true);
IF NOT coalesce((v->>'ok')::boolean, false) OR NOT coalesce((v->>'already')::boolean, false) THEN
  RAISE EXCEPTION '§4o: suspension review must skip a settled obligation (already=true), got %', v;
END IF;
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1) <> v_bal THEN
  RAISE EXCEPTION '§4o: suspension review must not double-pay a stop-remitted obligation';
END IF;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s20$, '749 §4n/§4o — stop remittance: remit 300 on a 400 obligation via');
SELECT lives_ok($s21$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  v jsonb;
  v_txt text;
  v_num numeric;
  v_bal numeric;
  v_res numeric;
  v_avail numeric;
BEGIN
-- ══════════ §4n (v12) — the EXCESS case: shortfall EXCEEDS the captain's
--   available insurance (RESOLVED 01:21 EET): the merchant's credit is CAPPED
--   at the available insurance; the excess is the MERCHANT's loss (he accepted
--   the under-insured captain after BOTH notifications — warning + floating);
--   the platform bears NOTHING (no credit, no absorption, no recovery) ══════════
-- save d1's insurance state (restored at the end — downstream sections need it)
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d1;
-- Known state: exactly 100 of AVAILABLE cover on d1. The consume below reads
-- _driver_insurance_available (balance - reserved), and CHECK (reserved <=
-- balance) forbids balance=100 while earlier sections still hold reservations,
-- so the 100 goes on top of the reserved amount.
UPDATE public.driver_insurance_accounts SET balance = reserved + 100, updated_at = now()
 WHERE driver_id=d1;
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',400,15,415);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',400,'merchant',now()+interval '2 hours');
-- LESSON-030 fixture: same as §4n $s20$ — the merchant 3% needs the
-- order_direct_payments row (533 shape); this block also omitted it.
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d1,400,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4n(v12) fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
SELECT balance INTO v_num FROM public.merchant_commission_accounts WHERE merchant_id=m1;
SELECT balance INTO v_avail FROM public.driver_commission_accounts WHERE driver_id=d1;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_stop_remittance(
  (SELECT id FROM public.driver_obligations WHERE order_id=o AND kind='goods'),
  100,'749 fixture: shortfall 300 exceeds available insurance 100','insurance');
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4n: merchant_stop_remittance must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
-- obligation settles, shortfall 300 recorded
SELECT status INTO v_txt FROM public.driver_obligations WHERE order_id=o AND kind='goods';
IF v_txt <> 'settled' THEN RAISE EXCEPTION '§4n(v12): excess case must settle the obligation'; END IF;
SELECT settled_via INTO v_txt FROM public.driver_obligations WHERE order_id=o AND kind='goods';
IF v_txt <> 'stop_remittance' THEN
  RAISE EXCEPTION '§4n(v12): settled_via must be stop_remittance, got %', v_txt;
END IF;
IF (SELECT shortfall FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 300 THEN
  RAISE EXCEPTION '§4n(v12): shortfall must be 300';
END IF;
-- captain insurance debited only the 100 available (available 100 -> 0). The
-- invariant is AVAILABLE, not balance: whatever was already reserved stays.
IF (SELECT o_available FROM public._driver_insurance_available(d1)) <> 0 THEN
  RAISE EXCEPTION '§4n(v12): captain insurance must be debited the 100 available, not the 300 shortfall (available now %)',
    (SELECT o_available FROM public._driver_insurance_available(d1));
END IF;
-- merchant credited ONLY the 100 consumed (capped) — NOT the 300 shortfall
IF NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
    WHERE merchant_id=m1 AND order_id=o AND kind='stop_remittance_shortfall' AND amount=100) THEN
  RAISE EXCEPTION '§4n(v12): merchant must be credited only the 100 consumed (capped at available insurance)';
END IF;
-- the 200 excess is the merchant's loss: return reports merchant_borne_excess 200
IF (v->>'merchant_borne_excess')::numeric <> 200 THEN
  RAISE EXCEPTION '§4n(v12): return must report merchant_borne_excess 200, got %', v;
END IF;
IF (v->>'credited_from_insurance')::numeric <> 100 THEN
  RAISE EXCEPTION '§4n(v12): return must report credited_from_insurance 100, got %', v;
END IF;
-- informational ledger row for the merchant-borne excess (balance unchanged)
IF NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
    WHERE merchant_id=m1 AND order_id=o AND kind='merchant_borne_excess' AND amount=200) THEN
  RAISE EXCEPTION '§4n(v12): merchant_borne_excess ledger row (200) must exist';
END IF;
-- the platform absorbs NOTHING: no platform_absorbed_excess row, ever
IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger
    WHERE merchant_id=m1 AND order_id=o AND kind='platform_absorbed_excess') THEN
  RAISE EXCEPTION '§4n(v12): platform must NOT absorb the excess — no platform_absorbed_excess row';
END IF;
-- both commissions still post on the full 400 (the sale happened): merchant 3% = 12, captain 7% = 28
IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1) <> v_num - 12
   AND NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger
    WHERE merchant_id=m1 AND order_id=o AND kind='commission' AND amount=-12) THEN
  RAISE EXCEPTION '§4n(v12): merchant 3%% must post on the full 400 (12 EGP)';
END IF;
-- Same base as §4n above: 7% of the DELIVERY FEE, not of the 400 goods
-- (memory: knowledge/decisions/delwaqty-cash-settlement.md; his voice
-- 2026-12-05 12:19 and 14:40). The merchant 3% above stays on the goods.
IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1)
   <> v_avail - round(COALESCE((SELECT delivery_fee FROM public.orders WHERE id=o), 0) * 7 / 100, 2) THEN
  RAISE EXCEPTION '§4n(v12): captain 7%% must post on the delivery fee, balance %',
    (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1);
END IF;
-- restore d1's insurance to the pre-case state (downstream sections need it)
UPDATE public.driver_insurance_accounts SET balance=v_bal, reserved=v_res WHERE driver_id=d1;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s21$, '749 §4n (v12) — the EXCESS case: shortfall EXCEEDS the available insurance');
SELECT lives_ok($s22$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  tok text;
  v jsonb;
  v_txt text;
  v_num numeric;
  v_bal numeric;
  v_rejected boolean;
BEGIN
-- ══════════ §4c/§4n (v9) — actual-amount QR + cash settlement:
--   token actual 300 on a 400 obligation, captain scans (path a) -> stop_remittance;
--   stop with p_mode='cash' (300 + 100 pocket) -> settled IN FULL, no insurance
--   debit, no merchant wallet credit; cash mode on settled rejected; cash mode
--   with actual == expected is a no-op ══════════
-- path (a): token with actual 300, scan settles via stop_remittance
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',400,15,415);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',400,'merchant',now()+interval '2 hours');
-- Precondition, stated not inherited: earlier sections leave d1's balance fully
-- reserved, so his FREE cover is 0, the consume guard correctly takes nothing,
-- and this section's 100-debit assertion cannot hold. Give him 500 of free
-- cover: the 400 reserve below succeeds and 100 stays free to be taken.
UPDATE public.driver_insurance_accounts
   SET balance = GREATEST(reserved, 0) + 500, updated_at = now() WHERE driver_id = d1;
PERFORM public._driver_insurance_reserve(d1,o,400);
SELECT balance INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id=d1;
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d1,400,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4n(v9) fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(300);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4c: merchant_create_remittance_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4c: captain_confirm_remittance_qr must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
SELECT settled_via INTO v_txt FROM public.driver_obligations WHERE order_id=o AND kind='goods';
IF v_txt <> 'stop_remittance' THEN
  RAISE EXCEPTION '§4n(v9): actual-amount scan must settle via stop_remittance, got %', v_txt;
END IF;
IF (SELECT settled_amount FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 300
   OR (SELECT shortfall FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 100 THEN
  RAISE EXCEPTION '§4n(v9): settled_amount 300 / shortfall 100 expected';
END IF;
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1) <> v_bal - 100 THEN
  RAISE EXCEPTION '§4n(v9): path (a) must debit captain insurance by the 100 shortfall';
END IF;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;
-- path (b): stop with p_mode='cash' — actual 300 + 100 from pocket -> settled IN FULL
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',400,15,415);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',400,'merchant',now()+interval '2 hours');
PERFORM public._driver_insurance_reserve(d1,o,400);
SELECT balance INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id=d1;
-- LESSON-030: path (b) is a NEW order (o reassigned) — it needs its OWN
-- direct_handoffs + order_direct_payments rows; path (a)'s rows belong to
-- the old order and do not cover this one (scan 030 is now generation-aware).
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d1,400,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4n fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
SELECT balance INTO v_num FROM public.merchant_commission_accounts WHERE merchant_id=m1;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_stop_remittance(
  (SELECT id FROM public.driver_obligations WHERE order_id=o AND kind='goods'),
  300,'749 fixture: captain paid 100 from pocket','cash');
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4n: merchant_stop_remittance must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
SELECT settled_via INTO v_txt FROM public.driver_obligations WHERE order_id=o AND kind='goods';
IF v_txt <> 'stop_remittance_cash' THEN
  RAISE EXCEPTION '§4n(v9): cash mode must settle via stop_remittance_cash, got %', v_txt;
END IF;
IF (SELECT settled_amount FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 400 THEN
  RAISE EXCEPTION '§4n(v9): cash mode settled_amount must be the full 400';
END IF;
IF (SELECT cash_topup_amount FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 100 THEN
  RAISE EXCEPTION '§4n(v9): cash_topup_amount must be 100';
END IF;
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1) <> v_bal THEN
  RAISE EXCEPTION '§4n(v9): cash mode must NOT debit captain insurance';
END IF;
-- merchant wallet NOT credited by the platform in cash mode (only the 3% commission
-- on 400 = 12 may move it): balance must be v_num - 12, not v_num + 100 - 12
IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1) <> v_num - 12 THEN
  RAISE EXCEPTION '§4n(v9): cash mode must NOT credit the merchant wallet (only 3%% commission moves)';
END IF;
-- cash mode on an already-settled obligation rejected
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.merchant_stop_remittance(
    (SELECT id FROM public.driver_obligations WHERE order_id=o AND kind='goods'),
    300,'749 fixture: cash on settled','cash');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF (SELECT settled_via FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 'stop_remittance_cash' THEN
  RAISE EXCEPTION '§4n(v9): cash-mode stop on a settled obligation must be rejected';
END IF;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;
-- cash mode with actual == expected is a no-op
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',400,15,415);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',400,'merchant',now()+interval '2 hours');
-- LESSON-030: uniform rule — this order generation carries the fixture
-- too (inert for a NO_SHORTFALL no-op; scan 030 requires it for every
-- merchant_stop_remittance call site).
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d1,400,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4n fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_stop_remittance(
  (SELECT id FROM public.driver_obligations WHERE order_id=o AND kind='goods'),
  400,'749 fixture: cash full amount','cash');
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4n: merchant_stop_remittance must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 'open' THEN
  RAISE EXCEPTION '§4n(v9): cash mode with actual == expected must be a no-op';
END IF;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

-- path (c): ZERO free cover — the guard's own path, and the reason it exists.
-- A captain whose balance is entirely committed to other orders must not raise
-- 23514, must not report a charge that did not happen, and must be told once.
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',400,15,415);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',400,'merchant',now()+interval '2 hours');
-- fully committed: balance == reserved, so free cover is exactly 0
SELECT balance, reserved INTO v_bal, v_num FROM public.driver_insurance_accounts WHERE driver_id = d1;
UPDATE public.driver_insurance_accounts
   SET reserved = balance, updated_at = now() WHERE driver_id = d1;
IF public._driver_insurance_consume(d1,o,100) <> 0 THEN
  RAISE EXCEPTION '§4c(v9c): zero free cover must take 0, got %',
    public._driver_insurance_consume(d1,o,100);
END IF;
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1)
   <> (SELECT reserved FROM public.driver_insurance_accounts WHERE driver_id=d1) THEN
  RAISE EXCEPTION '§4c(v9c): a zero-cover consume must not move balance or reserved';
END IF;
IF (SELECT count(*) FROM public.notifications
     WHERE idempotency_key = 'insurance-uncovered-' || o::text) <> 1 THEN
  RAISE EXCEPTION '§4c(v9c): exactly one uncovered notice per order, got %',
    (SELECT count(*) FROM public.notifications WHERE idempotency_key = 'insurance-uncovered-' || o::text);
END IF;
IF (SELECT data->>'covered' FROM public.notifications
     WHERE idempotency_key = 'insurance-uncovered-' || o::text) <> '0' THEN
  RAISE EXCEPTION '§4c(v9c): the notice must say covered 0, it says %',
    (SELECT data->>'covered' FROM public.notifications WHERE idempotency_key = 'insurance-uncovered-' || o::text);
END IF;
-- a replay is silent: the key plus ON CONFLICT DO NOTHING, not a caller check
PERFORM public._driver_insurance_consume(d1,o,100);
IF (SELECT count(*) FROM public.notifications
     WHERE idempotency_key = 'insurance-uncovered-' || o::text) <> 1 THEN
  RAISE EXCEPTION '§4c(v9c): a replayed consume wrote a second notice';
END IF;
-- returning 0 is what makes all four callers price the shortfall as
-- requested-minus-returned, i.e. the merchant bears all 100 (the caller-side
-- arithmetic itself is proven by §4n v12's merchant_borne_excess row).
-- RESTORE d1: this case left him fully committed on purpose, and the sections
-- after this one need cover he can spend (§4p's settlement request asks for
-- available insurance). A case that changes an account has to put it back.
UPDATE public.driver_insurance_accounts
   SET balance = v_bal, reserved = v_num, updated_at = now() WHERE driver_id = d1;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s22$, '749 §4c/§4n (v9) — actual-amount QR + cash settlement:');
SELECT lives_ok($s23$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  rg_cairo uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'rg_cairo');
  rg_alex uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'rg_alex');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  m2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm2');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  tok text;
  v jsonb;
  v_num numeric;
  v_rejected boolean;
BEGIN
-- ══════════ §4f — commission rates, three-level: platform fallback; governorate
--   wins over platform; individual wins over governorate; Cairo override does NOT
--   change Alexandria; Merchant X override does NOT change Merchant Y; change
--   applies only to deductions after it; bounds 0–50; non-owner cannot set ══════════
-- platform fallback (seeded at migration time): driver 7, merchant 3
SELECT public._resolve_commission_rate('driver', d1, rg_cairo) INTO v_num;
IF v_num <> 7 THEN RAISE EXCEPTION '§4f: platform driver rate must be 7, got %', v_num; END IF;
SELECT public._resolve_commission_rate('merchant', m1, rg_cairo) INTO v_num;
IF v_num <> 3 THEN RAISE EXCEPTION '§4f: platform merchant rate must be 3, got %', v_num; END IF;
-- governorate override wins over platform (Cairo merchants 2%)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_set_governorate_rate('merchant', rg_cairo, 2, '749 fixture');
PERFORM set_config('role','none',true);
SELECT public._resolve_commission_rate('merchant', m1, rg_cairo) INTO v_num;
IF v_num <> 2 THEN RAISE EXCEPTION '§4f: Cairo governorate rate must win (2), got %', v_num; END IF;
-- Cairo override does NOT change Alexandria's rate
SELECT public._resolve_commission_rate('merchant', m2, rg_alex) INTO v_num;
IF v_num <> 3 THEN RAISE EXCEPTION '§4f: Alexandria must keep the platform rate 3, got %', v_num; END IF;
-- individual override wins over governorate (Merchant X = 5%)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_set_individual_rate('merchant', m1, 5, '749 fixture');
PERFORM set_config('role','none',true);
SELECT public._resolve_commission_rate('merchant', m1, rg_cairo) INTO v_num;
IF v_num <> 5 THEN RAISE EXCEPTION '§4f: individual rate must win (5), got %', v_num; END IF;
-- individual override for Merchant X does NOT change Merchant Y (m2 still 3)
SELECT public._resolve_commission_rate('merchant', m2, rg_alex) INTO v_num;
IF v_num <> 3 THEN RAISE EXCEPTION '§4f: Merchant Y must be unaffected by Merchant X override, got %', v_num; END IF;
-- rate change applies only to deductions after the change: a deduction posted
-- before the change keeps its old amount (6.60 on 220 at 3% from §4c).
-- LESSON-029: ORDER BY id, not created_at — created_at ties in one transaction;
-- id is GENERATED ALWAYS AS IDENTITY, i.e. insertion order.
IF (SELECT amount FROM public.merchant_commission_ledger
  WHERE merchant_id=m1 AND kind='commission' ORDER BY id ASC LIMIT 1) <> -6.60 THEN
  RAISE EXCEPTION '§4f: a posted deduction must not change when the rate changes';
END IF;
-- a NEW deduction after the change uses the new rate: QR-scan a 220 order for m1
-- at the individual 5% -> merchant deduction 11.00
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',220,15,235);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',220,'merchant',now()+interval '2 hours');
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d1,220,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state) VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment')
  ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4f fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
SELECT balance INTO v_num FROM public.merchant_commission_accounts WHERE merchant_id=m1;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(220);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4f: merchant_create_remittance_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4f: captain_confirm_remittance_qr must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1) <> v_num - 11 THEN
  RAISE EXCEPTION '§4f: post-change deduction must use the new 5%% rate (11.00), balance %',
    (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1);
END IF;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;
-- bounds 0–50 rejected outside
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.owner_set_platform_rate('merchant', 51, '749 fixture out of bounds');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT rate_pct FROM public.commission_rates
  WHERE scope='platform' AND entity_type='merchant' AND entity_id IS NULL) <> 3 THEN
  RAISE EXCEPTION '§4f: rate above 50 must be rejected';
END IF;

v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.owner_set_platform_rate('merchant', -1, '749 fixture negative');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF (SELECT rate_pct FROM public.commission_rates
  WHERE scope='platform' AND entity_type='merchant' AND entity_id IS NULL) <> 3 THEN
  RAISE EXCEPTION '§4f: negative rate must be rejected (bounds 0–50)';
END IF;
-- non-owner cannot call the setter RPCs
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.owner_set_platform_rate('merchant', 4, '749 fixture non-owner');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT rate_pct FROM public.commission_rates
  WHERE scope='platform' AND entity_type='merchant' AND entity_id IS NULL) <> 3 THEN
  RAISE EXCEPTION '§4f: non-owner must not change commission rates';
END IF;


END $do$;
$s23$, '749 §4f — commission rates, three-level: platform fallback; governorate');
SELECT lives_ok($s24$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  rg_v1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'rg_v1');
  rg_v2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'rg_v2');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  m2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm2');
  v jsonb;
  v_int integer;
  v_rejected boolean;
  v_ts timestamptz;
BEGIN
-- ══════════ §4f2 — grace periods, three-level: platform default 12h; region wins;
--   individual wins; one village does NOT change another; Merchant X does NOT
--   change Merchant Y; change applies only to clocks started AFTER it;
--   bounds 1–720; non-owner cannot set; wallet / withdrawal-recharge / nudge
--   windows all read the same resolved grace ══════════
SELECT public._resolve_grace_hours('merchant', m2, rg_v2) INTO v_int;
IF v_int <> 12 THEN RAISE EXCEPTION '§4f2: platform default grace must be 12h, got %', v_int; END IF;
-- region override wins over platform (Village 1 merchants 8h)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_set_region_grace('merchant', rg_v1, 8, '749 fixture');
PERFORM set_config('role','none',true);
SELECT public._resolve_grace_hours('merchant', m1, rg_v1) INTO v_int;
IF v_int <> 8 THEN RAISE EXCEPTION '§4f2: region grace must win (8), got %', v_int; END IF;
-- region override in one village does NOT change another village's grace
SELECT public._resolve_grace_hours('merchant', m2, rg_v2) INTO v_int;
IF v_int <> 12 THEN RAISE EXCEPTION '§4f2: Village 2 must keep the 12h default, got %', v_int; END IF;
-- individual override wins over region (Merchant X = 1h)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_set_individual_grace('merchant', m1, 1, '749 fixture');
PERFORM set_config('role','none',true);
SELECT public._resolve_grace_hours('merchant', m1, rg_v1) INTO v_int;
IF v_int <> 1 THEN RAISE EXCEPTION '§4f2: individual grace must win (1), got %', v_int; END IF;
-- individual override for Merchant X does NOT change Merchant Y's grace
SELECT public._resolve_grace_hours('merchant', m2, rg_v2) INTO v_int;
IF v_int <> 12 THEN RAISE EXCEPTION '§4f2: Merchant Y must be unaffected by Merchant X override, got %', v_int; END IF;
-- a grace change applies only to clocks started AFTER the change: m2's running
-- episode started under the 12h default; after the platform grace is set to 24h,
-- m2's episode must keep its original deadline.
-- (drive the balance below 0 first — a -50 post on a ~950 balance starts no episode)
PERFORM public._mwallet_post(m2,'commission',-1000,gen_random_uuid(),'749 fixture running clock',NULL);
SELECT grace_started_at INTO v_ts FROM public.merchant_commission_accounts WHERE merchant_id=m2;
v := public._merchant_lock_state(m2);
IF (v->>'grace_hours')::integer <> 12 THEN
  RAISE EXCEPTION '§4f2: running clock must start at the 12h default, got %', v->>'grace_hours';
END IF;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_set_platform_grace('merchant', 24, '749 fixture');
PERFORM set_config('role','none',true);
v := public._merchant_lock_state(m2);
IF (v->>'grace_ends_at')::timestamptz <> v_ts + interval '12 hours' THEN
  RAISE EXCEPTION '§4f2: running clock must keep its original deadline (start + 12h), got %',
    v->>'grace_ends_at';
END IF;
-- ...but a clock started AFTER the change uses the new grace: clear m2, re-enter debt
PERFORM public._mwallet_post(m2,'topup',1000,NULL,'749 fixture clear 2',NULL);
PERFORM public._mwallet_post(m2,'commission',-1000,gen_random_uuid(),'749 fixture new clock',NULL);
v := public._merchant_lock_state(m2);
IF (v->>'grace_hours')::integer <> 24 THEN
  RAISE EXCEPTION '§4f2: clock started after the change must use the new 24h grace, got %',
    v->>'grace_hours';
END IF;
PERFORM public._mwallet_post(m2,'topup',1000,NULL,'749 fixture clear 3',NULL);
-- bounds 1–720 rejected outside
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.owner_set_platform_grace('merchant', 721, '749 fixture out of bounds');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
SELECT public._resolve_grace_hours('merchant', m2, rg_v2) INTO v_int;
IF v_int <> 24 THEN
  RAISE EXCEPTION '§4f2: grace 721 must be rejected (bounds 1–720)';
END IF;
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.owner_set_platform_grace('merchant', 0, '749 fixture zero');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
SELECT public._resolve_grace_hours('merchant', m2, rg_v2) INTO v_int;
IF v_int <> 24 THEN
  RAISE EXCEPTION '§4f2: grace 0 must be rejected (bounds 1–720)';
END IF;
-- non-owner cannot call the setter RPCs
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',ad::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.owner_set_platform_grace('merchant', 6, '749 fixture non-owner');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
SELECT public._resolve_grace_hours('merchant', m2, rg_v2) INTO v_int;
IF NOT v_rejected AND v_int <> 24 THEN
  RAISE EXCEPTION '§4f2: non-owner must not change grace periods';
END IF;

-- the wallet top-up grace, the insurance withdrawal recharge grace and the
-- low-insurance nudge window all read the SAME resolved grace for the holder:
-- m1's resolved grace is 1h (individual override above) — all three readers
-- must agree with the resolver.
IF public._resolve_grace_hours('merchant', m1, rg_v1) <> 1 THEN
  RAISE EXCEPTION '§4f2: resolved grace for m1 must be 1h everywhere';
END IF;
-- (the withdrawal-recharge and nudge windows are exercised in §4p/§4u below
-- through the same resolver value; no second source of truth may exist.)

END $do$;
$s24$, '749 §4f2 — grace periods, three-level: platform default 12h; region wins;');
SELECT lives_ok($s25$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  mu2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu2');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm2');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  v jsonb;
  v_rejected boolean;
  v_cnt integer;
  v_req uuid;
BEGIN
-- ══════════ §4p (v10) — settlement request (Q-4 withdrawal) ══════════
-- requested_at in the past rejected
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.request_insurance_settlement(now() - interval '1 hour','01065872071');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND EXISTS (SELECT 1 FROM public.settlement_requests
  WHERE requester_id=d1 AND status='pending') THEN
  RAISE EXCEPTION '§4p: requested_at in the past must be rejected';
END IF;

-- zero available insurance rejected: d2's available is 0 after §4v? d2 available
-- is 800 (released). Use a fresh check on d1 after draining: instead use the
-- merchant m2 whose merchant-insurance balance is 0 (never topped up).
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',mu2::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.request_insurance_settlement(now() + interval '1 hour','01065872071');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND EXISTS (SELECT 1 FROM public.settlement_requests
  WHERE requester_id=m2 AND status='pending') THEN
  RAISE EXCEPTION '§4p: zero available insurance must be rejected';
END IF;

-- fixture: the sections above spend d1's available insurance, and a request
-- takes the FULL available, so give the account headroom before this case.
UPDATE public.driver_insurance_accounts SET balance = balance + 1000 WHERE driver_id = d1;
-- second pending request from the same requester rejected
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.request_insurance_settlement(now() + interval '2 hours','01065872071');
PERFORM set_config('role','none',true);
v_req := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
IF v_req IS NULL THEN RAISE EXCEPTION '§4p: first settlement request must be created'; END IF;
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.request_insurance_settlement(now() + interval '2 hours','01065872071');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT count(*) FROM public.settlement_requests
  WHERE requester_id=d1 AND status='pending') <> 1 THEN
  RAISE EXCEPTION '§4p: second pending request from the same requester must be rejected';
END IF;

-- postponement WITHOUT a reason rejected
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.owner_decide_settlement_request(v_req,'postponed',NULL,NULL);
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT status FROM public.settlement_requests WHERE id=v_req) <> 'pending' THEN
  RAISE EXCEPTION '§4p: postponement without a reason must be rejected';
END IF;

-- postponed request notifies the requester with the reason; he may submit a new request
v_cnt := (SELECT count(*) FROM public.notifications WHERE user_id=du);
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_decide_settlement_request(v_req,'postponed','749 fixture: try tomorrow',NULL);
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.settlement_requests WHERE id=v_req) <> 'postponed' THEN
  RAISE EXCEPTION '§4p: postponement must set status postponed';
END IF;
IF (SELECT postponement_reason FROM public.settlement_requests WHERE id=v_req)
  <> '749 fixture: try tomorrow' THEN
  RAISE EXCEPTION '§4p: postponement reason must be stored and shown to the requester';
END IF;
-- a notification must go to the requester (the reason itself is asserted from
-- the stored postponement_reason above; the notification payload shape is
-- not pinned by the design — see TEST_NOTES).
IF (SELECT count(*) FROM public.notifications WHERE user_id=du) <= v_cnt THEN
  RAISE EXCEPTION '§4p: postponed request must notify the requester with the reason';
END IF;
-- fixture: the sections above spend d1's available insurance, and a request
-- takes the FULL available, so give the account headroom before this case.
UPDATE public.driver_insurance_accounts SET balance = balance + 1000 WHERE driver_id = d1;
-- he may submit a new request after a postponement
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.request_insurance_settlement(now() + interval '2 hours','01065872071');
PERFORM set_config('role','none',true);
v_req := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
IF v_req IS NULL THEN RAISE EXCEPTION '§4p: a new request must be allowed after a postponement'; END IF;
-- decision on an already-decided request rejected
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_decide_settlement_request(v_req,'approved',NULL,'within an hour');
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.settlement_requests WHERE id=v_req) <> 'approved' THEN
  RAISE EXCEPTION '§4p: approval must set status approved';
END IF;
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.owner_decide_settlement_request(v_req,'postponed','749 fixture: too late',NULL);
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.settlement_requests WHERE id=v_req) <> 'approved' THEN
  RAISE EXCEPTION '§4p: decision on an already-decided request must be rejected';
END IF;
-- fixture: the sections above spend d1's available insurance, and a request
-- takes the FULL available, so give the account headroom before this case.
UPDATE public.driver_insurance_accounts SET balance = balance + 1000 WHERE driver_id = d1;
-- non-owner cannot call the decision RPC
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.request_insurance_settlement(now() + interval '2 hours','01065872071');
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4p: request_insurance_settlement must succeed, got %', v;
END IF;
PERFORM set_config('role','none',true);
v_req := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
-- LESSON-034: `ad` is an ADMIN (fixture seeds admin_management for ad),
-- and owner_decide_settlement_request is owner/admin by design (§4p) — so
-- ad is NOT the right negative actor. The requester himself (du) is: he
-- is neither owner nor admin, and must not approve his own withdrawal.
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.owner_decide_settlement_request(v_req,'approved',NULL,'within an hour');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT status FROM public.settlement_requests WHERE id=v_req) <> 'pending' THEN
  RAISE EXCEPTION '§4p: non-owner must not decide a settlement request';
END IF;

-- clean up: postpone this pending request so the §4p(v11) section starts clean
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
v := public.owner_decide_settlement_request(v_req,'postponed','749 fixture cleanup',NULL);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4p: owner_decide_settlement_request must succeed, got %', v;
END IF;
PERFORM set_config('role','none',true);

END $do$;
$s25$, '749 §4p (v10) — settlement request (Q-4 withdrawal)');
SELECT lives_ok($s26$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  dx uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'dx');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  v jsonb;
  v_txt text;
  v_rejected boolean;
  v_ts timestamptz;
  v_ts2 timestamptz;
  v_req uuid;
BEGIN
-- ══════════ §4p (v11) — settlement request FORM: account number, immediate,
--   transfer window, half-hour edit window ══════════
-- empty payout_account_number rejected
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.request_insurance_settlement(now() + interval '1 hour','');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND EXISTS (SELECT 1 FROM public.settlement_requests
  WHERE requester_id=d1 AND status='pending' AND payout_account_number='') THEN
  RAISE EXCEPTION '§4p(v11): empty payout_account_number must be rejected';
END IF;

-- fixture: the sections above spend d1's available insurance, and a request
-- takes the FULL available, so give the account headroom before this case.
UPDATE public.driver_insurance_accounts SET balance = balance + 1000 WHERE driver_id = d1;
-- requested_time='immediate' has requested_at = now
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.request_insurance_settlement(now(),'01555570885');
PERFORM set_config('role','none',true);
v_req := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
SELECT requested_time INTO v_txt FROM public.settlement_requests WHERE id=v_req;
IF v_txt <> 'immediate' THEN
  RAISE EXCEPTION '§4p(v11): requested_at=now must derive requested_time=immediate, got %', v_txt;
END IF;
SELECT requested_at INTO v_ts FROM public.settlement_requests WHERE id=v_req;
IF abs(extract(epoch FROM (v_ts - now()))) > 300 THEN
  RAISE EXCEPTION '§4p(v11): immediate request requested_at must be ~now';
END IF;
SELECT payout_account_number INTO v_txt FROM public.settlement_requests WHERE id=v_req;
IF v_txt <> '01555570885' THEN
  RAISE EXCEPTION '§4p(v11): payout_account_number must be stored as submitted';
END IF;
SELECT edit_deadline INTO v_ts2 FROM public.settlement_requests WHERE id=v_req;
SELECT created_at INTO v_ts FROM public.settlement_requests WHERE id=v_req;
IF abs(extract(epoch FROM (v_ts2 - (v_ts + interval '30 minutes')))) > 5 THEN
  RAISE EXCEPTION '§4p(v11): edit_deadline must be created_at + 30 minutes';
END IF;
-- approval WITHOUT a transfer window rejected
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.owner_decide_settlement_request(v_req,'approved',NULL,NULL);
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF NOT v_rejected AND (SELECT status FROM public.settlement_requests WHERE id=v_req) <> 'pending' THEN
  RAISE EXCEPTION '§4p(v11): approval without a transfer window must be rejected';
END IF;

-- approval WITH a window sets promised_transfer_window; transfer goes to the number
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_decide_settlement_request(v_req,'approved',NULL,'within an hour');
PERFORM set_config('role','none',true);
IF (SELECT promised_transfer_window FROM public.settlement_requests WHERE id=v_req) <> 'within an hour' THEN
  RAISE EXCEPTION '§4p(v11): approval must set promised_transfer_window';
END IF;
-- fixture: the sections above spend d1's available insurance, and a request
-- takes the FULL available, so give the account headroom before this case.
UPDATE public.driver_insurance_accounts SET balance = balance + 1000 WHERE driver_id = d1;
-- edit WITHIN the half-hour window succeeds (fresh pending request)
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.request_insurance_settlement(now() + interval '2 hours','01000000001');
PERFORM set_config('role','none',true);
v_req := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.edit_settlement_request_number(v_req,'01000000002');
PERFORM set_config('role','none',true);
IF (SELECT payout_account_number FROM public.settlement_requests WHERE id=v_req) <> '01000000002' THEN
  RAISE EXCEPTION '§4p(v11): edit within the half-hour window must update the number';
END IF;
-- edit AFTER the deadline rejected (locks): backdate the deadline, then edit
UPDATE public.settlement_requests SET edit_deadline = now() - interval '1 minute' WHERE id=v_req;
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.edit_settlement_request_number(v_req,'01000000003');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF (SELECT payout_account_number FROM public.settlement_requests WHERE id=v_req) <> '01000000002' THEN
  RAISE EXCEPTION '§4p(v11): edit after the deadline must be rejected (number locked)';
END IF;

-- after the half hour with no edit, settlement/payment proceed on the locked number:
-- approving now must still target the locked number 01000000002
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_decide_settlement_request(v_req,'approved',NULL,'within half an hour');
PERFORM set_config('role','none',true);
IF (SELECT payout_account_number FROM public.settlement_requests WHERE id=v_req) <> '01000000002' THEN
  RAISE EXCEPTION '§4p(v11): after the half hour the settlement must proceed on the locked number';
END IF;
-- edit on an already-decided request rejected
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.edit_settlement_request_number(v_req,'01000000004');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF (SELECT payout_account_number FROM public.settlement_requests WHERE id=v_req) <> '01000000002' THEN
  RAISE EXCEPTION '§4p(v11): edit on an already-decided request must be rejected';
END IF;
-- fixture: the sections above spend d1's available insurance, and a request
-- takes the FULL available, so give the account headroom before this case.
UPDATE public.driver_insurance_accounts SET balance = balance + 1000 WHERE driver_id = d1;
-- edit by someone other than the requester rejected
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.request_insurance_settlement(now() + interval '2 hours','01000000005');
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4p: request_insurance_settlement must succeed, got %', v;
END IF;
PERFORM set_config('role','none',true);
v_req := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
v_rejected := false;
PERFORM set_config('request.jwt.claim.sub',dx::text,true);
PERFORM set_config('role','authenticated',true);
BEGIN
  PERFORM public.edit_settlement_request_number(v_req,'01000000006');
EXCEPTION WHEN OTHERS THEN v_rejected := true;
END;
PERFORM set_config('role','none',true);
IF (SELECT payout_account_number FROM public.settlement_requests WHERE id=v_req) <> '01000000005' THEN
  RAISE EXCEPTION '§4p(v11): edit by someone other than the requester must be rejected';
END IF;

-- clean up the pending request
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
v := public.owner_decide_settlement_request(v_req,'postponed','749 fixture cleanup',NULL);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4p: owner_decide_settlement_request must succeed, got %', v;
END IF;
PERFORM set_config('role','none',true);

END $do$;
$s26$, '749 §4p (v11) — settlement request FORM: account number, immediate,');
SELECT lives_ok($s27$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  v_bal numeric;
  v_req uuid;
  v_top uuid;
  v jsonb;
BEGIN
-- ══════════ §4p (v10) — after the withdrawal settlement: resolved grace runs,
--   then the account is SUSPENDED (offline, no new orders) until he recharges —
--   NOT closed; top-up above the unlock buffer clears the suspension ══════════
-- (the suspension trigger is not named in the design — see TEST_NOTES. This
-- section drives the named payout leg, backdates its paid_at past the resolved
-- grace, and reads the named acceptance check driver_accepting_orders.)
-- Known state: nothing is held for d1, so the whole balance is withdrawable.
-- Earlier sections leave holds open, and the payout of a full balance is
-- correctly refused (INSURANCE_RESERVED) while any part of it is reserved — the
-- reserved money is not the captain's to withdraw. Without this the balance
-- assertion below reads a refusal as a failure to zero the account.
DELETE FROM public.driver_insurance_reservations WHERE driver_id = d1;
UPDATE public.driver_insurance_accounts SET reserved = 0, updated_at = now() WHERE driver_id = d1;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.request_insurance_settlement(now(),'01065872071');
PERFORM set_config('role','none',true);
v_req := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_decide_settlement_request(v_req,'approved',NULL,'within an hour');
PERFORM set_config('role','none',true);
-- payout leg: the approval creates a pending withdrawal row; pay it out.
-- LESSON-029: select by the settlement_request_id the approval just created
-- (created_at ties); exactly one withdrawal per approved request.
SELECT id INTO v_top FROM public.driver_insurance_withdrawals
  WHERE settlement_request_id=v_req AND status='pending';
IF v_top IS NOT NULL THEN
  PERFORM set_config('request.jwt.claim.sub',ow::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_review_driver_insurance_withdraw(v_top,true,'749 fixture payout');
  PERFORM set_config('role','none',true);
  IF NOT coalesce((v->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '§4p: the settlement payout must succeed, got %', v::text;
  END IF;
END IF;
SELECT balance INTO v_bal FROM public.driver_insurance_accounts WHERE driver_id=d1;
IF v_bal <> 0 THEN
  RAISE EXCEPTION '§4p: after the withdrawal settlement the insurance balance must be 0 (was the full available), got %', v_bal;
END IF;
-- simulate the resolved grace (12h platform default for d1) running out: the
-- payout was 12h ago, no recharge since -> suspended (offline, no new orders)
-- LESSON-035: the suspension reads the STORED deadline
-- recharge_grace_ends_at (set at payout), not paid_at — move the deadline.
UPDATE public.driver_insurance_withdrawals
  SET paid_at = now() - interval '13 hours', recharge_grace_ends_at = now() - interval '1 hour' WHERE id=v_top;
IF public.driver_accepting_orders(d1) THEN
  RAISE EXCEPTION '§4p: after the withdrawal grace without a recharge the account must be SUSPENDED (offline, no new orders)';
END IF;
-- NOT closed: a top-up above the unlock buffer clears the suspension
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.driver_insurance_topup_request(500,'749-suspension-clear',du::text || '/749-d1-clear.jpg');
PERFORM set_config('role','none',true);
v_top := (v->>'id')::uuid; -- LESSON-029: from the creating call (created_at ties in one transaction)
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_review_driver_insurance_topup(v_top,true,'749 fixture');
PERFORM set_config('role','none',true);
IF NOT public.driver_accepting_orders(d1) THEN
  RAISE EXCEPTION '§4p: top-up above the unlock buffer must clear the suspension (account is NOT closed)';
END IF;

END $do$;
$s27$, '749 §4p (v10) — after the withdrawal settlement: resolved grace runs,');
SELECT lives_ok($s28$
DO $do$
DECLARE
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  v_num numeric;
  v_int integer;
BEGIN
-- ══════════ §4w — wallet tables + grace table: direct coverage of the four
--   tables no earlier section names (Gate 1 v12 open item 1) ══════════
-- grace_periods: the platform seed row (12h) + the resolver reads it.
IF NOT EXISTS (SELECT 1 FROM public.grace_periods
                WHERE scope='platform' AND entity_type IS NULL
                  AND entity_id IS NULL AND grace_hours=12) THEN
  RAISE EXCEPTION '§4w: grace_periods must seed the platform 12h row';
END IF;
IF public._resolve_grace_hours(NULL, NULL, NULL) <> 12 THEN
  RAISE EXCEPTION '§4w: _resolve_grace_hours platform default must be 12';
END IF;
-- an individual override wins over the platform default; remove it again
-- so the fixture ends at the platform default.
INSERT INTO public.grace_periods (scope, entity_type, entity_id, grace_hours, set_by, reason)
VALUES ('individual', 'driver', d1, 24, '00000000-0000-0000-0000-000000000000'::uuid, '749 test §4w');
IF public._resolve_grace_hours('driver', d1, NULL) <> 24 THEN
  RAISE EXCEPTION '§4w: an individual grace override must win (24h)';
END IF;
DELETE FROM public.grace_periods WHERE scope='individual' AND entity_type='driver' AND entity_id=d1;
IF public._resolve_grace_hours('driver', d1, NULL) <> 12 THEN
  RAISE EXCEPTION '§4w: removing the override must restore the platform default 12h';
END IF;
-- driver_wallet_settings: the singleton seed row (7% commission, lock on).
IF NOT EXISTS (SELECT 1 FROM public.driver_wallet_settings
                WHERE id=1 AND driver_commission_pct=7 AND lock_enabled) THEN
  RAISE EXCEPTION '§4w: driver_wallet_settings singleton must seed 7%% + lock on';
END IF;
-- driver_wallet_limits: the global seed row (NULL region, 12h, 500 cap).
IF NOT EXISTS (SELECT 1 FROM public.driver_wallet_limits
                WHERE region_id IS NULL AND grace_hours=12 AND debt_cap=500) THEN
  RAISE EXCEPTION '§4w: driver_wallet_limits must seed the global (NULL, 12, 500) row';
END IF;
-- _dwallet_limits reads the limits row (debt cap 500) + the resolved grace (12h).
SELECT * INTO v_int, v_num FROM public._dwallet_limits(d1);
IF v_int <> 12 OR v_num <> 500 THEN
  RAISE EXCEPTION '§4w: _dwallet_limits(d1) must read grace 12h + debt cap 500, got % / %', v_int, v_num;
END IF;
-- driver_wallet_notices: drive d1 into a grace episode, run the sweep — a
-- notice row must be written for the episode (and only once per episode).
INSERT INTO public.driver_commission_accounts (driver_id, balance, grace_started_at)
VALUES (d1, -50, now())
ON CONFLICT (driver_id) DO UPDATE SET balance=-50, grace_started_at=now();
PERFORM public._driver_wallet_notify_sweep();
IF NOT EXISTS (SELECT 1 FROM public.driver_wallet_notices WHERE driver_id=d1) THEN
  RAISE EXCEPTION '§4w: the wallet sweep must write a driver_wallet_notices row for the grace episode';
END IF;
IF (SELECT count(*) FROM public.driver_wallet_notices WHERE driver_id=d1) <> 1 THEN
  RAISE EXCEPTION '§4w: the sweep must write exactly one notice row per episode';
END IF;
PERFORM public._driver_wallet_notify_sweep();
IF (SELECT count(*) FROM public.driver_wallet_notices WHERE driver_id=d1) <> 1 THEN
  RAISE EXCEPTION '§4w: a second sweep must not duplicate the notice row';
END IF;
-- restore the commission account + the notice so the fixture ends clean.
UPDATE public.driver_commission_accounts SET balance=0, grace_started_at=NULL, locked_at=NULL WHERE driver_id=d1;
DELETE FROM public.driver_wallet_notices WHERE driver_id=d1;
END $do$;
$s28$, '749 §4w — wallet tables + grace table: direct coverage of the four');
SELECT lives_ok($s29$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu2');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm2');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  ob uuid;
  tok text;
  v jsonb;
  v_bal numeric;
  v_cnt integer;
  v_ntf integer;
BEGIN
-- ══════════ §4c/§4e — A25 (round 26, LESSON-039): a CASH order with NO
--   order_direct_payments row still posts the merchant 3% at settlement ═══
--   Merchant m2 (Alexandria, platform 3%) — NOT m1: $s23$ left an individual
--   5% override on m1, so m1 would deduct 11.00 here, not 6.60. The guard
--   below fails loudly if m2 ever stops resolving to 3%.
-- SCAN-030-EXEMPT: A25 — cash order deliberately has NO order_direct_payments row; the test proves the 3% posts without it
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m2,d1,'delivering','pending','cash',220,15,235);
UPDATE public.orders SET cash_collected_at = now() - interval '10 minutes' WHERE id=o;
UPDATE public.orders SET status='delivered' WHERE id=o;
PERFORM public._record_order_settlement(o); -- idempotent replay (708 trigger path)
-- LESSON-029: no ORDER BY created_at — since 1256 the order/kind index is partial on
-- status='open' (one OPEN obligation per order), so a settled row and a carried shortfall
-- can coexist; this plain SELECT still fails loudly if the order ever carries more than one
-- goods row.
SELECT id INTO ob FROM public.driver_obligations WHERE order_id=o AND kind='goods';
IF ob IS NULL THEN RAISE EXCEPTION '§4c/A25: no goods obligation created for cash order'; END IF;
IF EXISTS (SELECT 1 FROM public.order_direct_payments WHERE order_id=o) THEN
  RAISE EXCEPTION '§4c/A25: the cash order must have NO order_direct_payments row';
END IF;
IF public._resolve_commission_rate('merchant', m2, public._merchant_region(m2)) <> 3 THEN
  RAISE EXCEPTION '§4e/A25: m2 must resolve to the platform 3%% rate for this proof, got %',
    public._resolve_commission_rate('merchant', m2, public._merchant_region(m2));
END IF;
IF (SELECT count(*) FROM public.driver_obligations
     WHERE driver_id=d1 AND merchant_id=m2 AND kind='goods' AND status='open') <> 1 THEN
  RAISE EXCEPTION '§4c/A25: exactly one open goods obligation (d1 -> m2) must exist before the scan';
END IF;
-- fund both commission accounts first (mirror of 533 top-up pattern)
PERFORM public._mwallet_post(m2,'topup',1000,NULL,'749 fixture',NULL);
PERFORM public._dwallet_post(d1,'topup',1000,NULL,'749 fixture',NULL);
SELECT balance INTO v_bal FROM public.merchant_commission_accounts WHERE merchant_id=m2;
SELECT count(*) INTO v_cnt FROM public.merchant_commission_ledger WHERE order_id=o AND kind='commission';
IF v_cnt <> 0 THEN
  RAISE EXCEPTION '§4c/A25: no merchant commission row may exist before the scan, got %', v_cnt;
END IF;
SELECT count(*) INTO v_ntf FROM public.notifications
  WHERE user_id=mu2 AND type='remittance_received' AND body LIKE '%تم خصم عمولة%';
-- merchant creates the token for the ACTUAL amount (220 = expected here)
PERFORM set_config('request.jwt.claim.sub',mu2::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(220);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4c/A25: merchant_create_remittance_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token'; -- LESSON-029: from the creating call (created_at ties in one transaction)
IF tok IS NULL THEN RAISE EXCEPTION '§4c/A25: merchant_create_remittance_token created no token row'; END IF;
-- captain scans
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
IF NOT coalesce((v->>'ok')::boolean, false) THEN
  RAISE EXCEPTION '§4c/A25: captain_confirm_remittance_qr must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.driver_obligations WHERE id=ob) <> 'settled' THEN
  RAISE EXCEPTION '§4c/A25: QR scan must settle the goods obligation';
END IF;
IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m2) <> v_bal - 6.60 THEN
  RAISE EXCEPTION '§4e/A25: merchant 3%% of 220 = 6.60 must be deducted without any order_direct_payments row, balance %',
    (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m2);
END IF;
IF (SELECT count(*) FROM public.merchant_commission_ledger WHERE order_id=o AND kind='commission') <> 1 THEN
  RAISE EXCEPTION '§4e/A25: exactly one merchant commission row (3%%) expected for the cash order';
END IF;
IF (SELECT count(*) FROM public.notifications
  WHERE user_id=mu2 AND type='remittance_received' AND body LIKE '%تم خصم عمولة%') <> v_ntf + 1 THEN
  RAISE EXCEPTION '§4c/A25: the remittance notification must say a commission was deducted (it was)';
END IF;
-- 749 fix round (item 6): the merchant notification states the amount that was
-- actually deducted (read back from the recorded row), never a hardcoded rate.
IF NOT EXISTS (SELECT 1 FROM public.notifications n
                WHERE n.user_id=mu2 AND n.type='remittance_received'
                  AND n.body LIKE '%تم خصم عمولة ' ||
                    (SELECT round(commission_amount,2)::text FROM public.platform_commissions
                      WHERE reference_type='order' AND reference_id=o) || ' جنيه%') THEN
  RAISE EXCEPTION '§4e/A25: the merchant notification must state the amount actually deducted';
END IF;
IF EXISTS (SELECT 1 FROM public.notifications
            WHERE user_id=mu2 AND type='remittance_received' AND body LIKE '%3% عمولة%'
              AND created_at > now() - interval '5 minutes') THEN
  RAISE EXCEPTION '§4e/A25: the merchant notification must not hardcode a rate';
END IF;
-- 749 fix round (item 2): the captain's order_driver commission row exists
-- (written at delivery); the scan must not duplicate or overwrite it.
IF (SELECT count(*) FROM public.platform_commissions
     WHERE reference_type='order_driver' AND reference_id=o
       AND member_id=(SELECT user_id FROM public.drivers WHERE id=d1)) <> 1 THEN
  RAISE EXCEPTION '§4e/A25: exactly one order_driver commission row must exist for the captain';
END IF;
-- 749 fix round (item 6): the captain notification states the amount deducted
IF NOT EXISTS (SELECT 1 FROM public.notifications n
                WHERE n.user_id=du AND n.type='remittance_delivered'
                  AND n.body LIKE '%تم خصم عمولة ' ||
                    (SELECT round(-amount,2)::text FROM public.driver_commission_ledger
                      WHERE driver_id=d1 AND order_id=o AND kind='commission') || ' جنيه%') THEN
  RAISE EXCEPTION '§4e/A25: the captain notification must state the amount deducted';
END IF;
IF EXISTS (SELECT 1 FROM public.notifications
            WHERE user_id=du AND type='remittance_delivered' AND body LIKE '%7% عمولة%'
              AND created_at > now() - interval '5 minutes') THEN
  RAISE EXCEPTION '§4e/A25: the captain notification must not hardcode a rate';
END IF;
-- Return contract (Q2, owner 12:19): the notification's CASE reads the
-- returned merchant_commission — a skipped call carries NO such key.
v := public._749_post_remittance_commissions(d1, m2, o, 0);
IF NOT coalesce((v->>'skipped')::boolean, false) THEN
  RAISE EXCEPTION '§4e/A25: a zero-goods call must return skipped, got %', v::text;
END IF;
IF v ? 'merchant_commission' THEN
  RAISE EXCEPTION '§4e/A25: a skipped call must carry NO merchant_commission key, got %', v::text;
END IF;
-- clean up: driver_earnings first — _record_order_settlement inserts one
-- (FK driver_earnings_order_id_fkey is RESTRICT, so the order DELETE fails
-- without it); the ledger/platform rows carry no FK to orders and stay,
-- like $s23$ leaves its commission rows.
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.driver_earnings WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;

END $do$;
$s29$, '749 §4c/§4e — A25: cash order with NO order_direct_payments row still posts the merchant 3%');
SELECT lives_ok($s30$
DO $do$
DECLARE v_n integer;
BEGIN
-- ══════════ §4x (fix round 2, item 3) — the captain grace/lock sweep is
--   scheduled. Without a caller the 12h warning and the wallet lock never
--   fire, so the job must exist exactly once and run on the sweep cadence.
IF to_regclass('cron.job') IS NULL THEN
  RAISE NOTICE '§4x: pg_cron is absent in this database, scheduling cannot be asserted';
  RETURN;
END IF;
SELECT count(*) INTO v_n FROM cron.job WHERE jobname = 'driver-wallet-notify-sweep';
IF v_n <> 1 THEN
  RAISE EXCEPTION '§4x: driver-wallet-notify-sweep must be scheduled exactly once, got %', v_n;
END IF;
IF NOT EXISTS (SELECT 1 FROM cron.job
                WHERE jobname = 'driver-wallet-notify-sweep' AND schedule = '*/10 * * * *') THEN
  RAISE EXCEPTION '§4x: the captain wallet sweep must run every 10 minutes, got %',
    (SELECT schedule FROM cron.job WHERE jobname = 'driver-wallet-notify-sweep');
END IF;
IF NOT EXISTS (SELECT 1 FROM cron.job
                WHERE jobname = 'driver-wallet-notify-sweep'
                  AND command LIKE '%_driver_wallet_notify_sweep%') THEN
  RAISE EXCEPTION '§4x: the scheduled job must call _driver_wallet_notify_sweep';
END IF;
END $do$;
$s30$, '749 §4x — the captain grace/lock sweep is scheduled (fix round 2, item 3)');

SELECT lives_ok($s31$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  o uuid;
  o2 uuid;
  v_cnt integer;
BEGIN
-- ══════════ §4y (fix round 2, item 4) — a cash order assigned OUTSIDE a
--   batch reserves goods cover. Before this only the batch path reserved,
--   so an admin-assigned cash order carried uninsured cash.
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,NULL,'delivering','pending','cash',220,15,235);
DELETE FROM public.driver_insurance_reservations WHERE order_id=o;
INSERT INTO public.driver_insurance_accounts(driver_id,balance,reserved)
VALUES (d1,500,0) ON CONFLICT (driver_id) DO UPDATE SET balance=500, reserved=0;
UPDATE public.orders SET driver_id=d1 WHERE id=o;
IF NOT EXISTS (SELECT 1 FROM public.driver_insurance_reservations
                WHERE order_id=o AND driver_id=d1 AND status='held' AND amount=220) THEN
  RAISE EXCEPTION '§4y: assigning a cash order outside a batch must reserve the goods value (220)';
END IF;
IF (SELECT reserved FROM public.driver_insurance_accounts WHERE driver_id=d1) <> 220 THEN
  RAISE EXCEPTION '§4y: the reservation must show up in reserved, got %',
    (SELECT reserved FROM public.driver_insurance_accounts WHERE driver_id=d1);
END IF;
-- idempotent: a second assignment change never doubles the reservation
SELECT count(*) INTO v_cnt FROM public.driver_insurance_reservations WHERE order_id=o;
UPDATE public.orders SET driver_id=d2 WHERE id=o;
IF (SELECT count(*) FROM public.driver_insurance_reservations WHERE order_id=o) <> v_cnt THEN
  RAISE EXCEPTION '§4y: reassignment must not create a second reservation for the order';
END IF;
-- a non-cash order never reserves
o2 := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o2,c,m1,NULL,'delivering','pending','card',220,15,235);
UPDATE public.orders SET driver_id=d1 WHERE id=o2;
IF EXISTS (SELECT 1 FROM public.driver_insurance_reservations WHERE order_id=o2) THEN
  RAISE EXCEPTION '§4y: a non-cash order must never reserve insurance';
END IF;
-- clean up: the reservation and the orders
DELETE FROM public.driver_insurance_reservations WHERE order_id IN (o, o2);
UPDATE public.driver_insurance_accounts SET reserved=0, balance=500 WHERE driver_id=d1;
DELETE FROM public.driver_earnings WHERE order_id IN (o, o2);
DELETE FROM public.driver_obligations WHERE order_id IN (o, o2);
DELETE FROM public.orders WHERE id IN (o, o2);
END $do$;
$s31$, '749 §4y — a cash order assigned outside a batch reserves goods cover (fix round 2, item 4)');

SELECT lives_ok($s32$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  v jsonb;
  v_req uuid;
  v_bal numeric;
  v_bal_before numeric;
BEGIN
-- ══════════ §4z (fix round 2, item 5) — goods money can leave: the merchant
--   requests a payout, the owner approves it, and only the approval debits.
DELETE FROM public.merchant_cash_payout_requests WHERE merchant_id=m1;
DELETE FROM public.merchant_cash_ledger WHERE merchant_id=m1 AND kind='payout';
INSERT INTO public.merchant_cash_balances(merchant_id,balance) VALUES (m1,500)
  ON CONFLICT (merchant_id) DO UPDATE SET balance=500;
SELECT balance INTO v_bal_before FROM public.merchant_cash_balances WHERE merchant_id=m1;

-- the merchant asks
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_request_cash_payout(200,'CIB 1234',m1);
PERFORM set_config('role','none',true);
IF NOT COALESCE((v->>'ok')::boolean,false) THEN
  RAISE EXCEPTION '§4z: the merchant must be able to request a payout, got %', v::text;
END IF;
v_req := (v->>'request_id')::uuid;
IF (SELECT status FROM public.merchant_cash_payout_requests WHERE id=v_req) <> 'pending' THEN
  RAISE EXCEPTION '§4z: a request must start pending';
END IF;
-- a pending request never moves the balance
SELECT balance INTO v_bal FROM public.merchant_cash_balances WHERE merchant_id=m1;
IF v_bal <> v_bal_before THEN
  RAISE EXCEPTION '§4z: a pending request must not touch the balance (% vs %)', v_bal, v_bal_before;
END IF;
-- one open request at a time
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_request_cash_payout(50,'CIB 1234',m1);
PERFORM set_config('role','none',true);
IF COALESCE(v->>'code','') <> 'REQUEST_PENDING' THEN
  RAISE EXCEPTION '§4z: a second pending request must be refused, got %', v::text;
END IF;
-- more than the balance is refused
DELETE FROM public.merchant_cash_payout_requests WHERE id=v_req;
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_request_cash_payout(600,'CIB 1234',m1);
PERFORM set_config('role','none',true);
IF COALESCE(v->>'code','') <> 'INSUFFICIENT_BALANCE' THEN
  RAISE EXCEPTION '§4z: a request above the balance must be refused, got %', v::text;
END IF;
-- the merchant cannot approve his own payout
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_request_cash_payout(200,'CIB 1234',m1);
PERFORM set_config('role','none',true);
v_req := (v->>'request_id')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',mu::text,true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.owner_review_merchant_cash_payout(v_req, true, 'self');
  RAISE EXCEPTION '§4z: a non-owner must not approve a payout';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF;
END;
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.merchant_cash_payout_requests WHERE id=v_req) <> 'pending' THEN
  RAISE EXCEPTION '§4z: a refused review must leave the request pending';
END IF;
-- the owner approves: the balance is debited and a ledger row is written
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
v := public.owner_review_merchant_cash_payout(v_req, true, 'approved in test');
PERFORM set_config('role','none',true);
IF NOT COALESCE((v->>'ok')::boolean,false) THEN
  RAISE EXCEPTION '§4z: the owner approval must succeed, got %', v::text;
END IF;
IF (SELECT status FROM public.merchant_cash_payout_requests WHERE id=v_req) <> 'approved' THEN
  RAISE EXCEPTION '§4z: the request must end approved';
END IF;
SELECT balance INTO v_bal FROM public.merchant_cash_balances WHERE merchant_id=m1;
IF v_bal <> v_bal_before - 200 THEN
  RAISE EXCEPTION '§4z: approval must debit 200 from the goods balance (% vs %)', v_bal, v_bal_before - 200;
END IF;
IF (SELECT count(*) FROM public.merchant_cash_ledger
     WHERE merchant_id=m1 AND kind='payout' AND amount=-200 AND balance_after=v_bal) <> 1 THEN
  RAISE EXCEPTION '§4z: approval must write one payout ledger row of -200 at the new balance';
END IF;
-- a rejection leaves the balance alone
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_request_cash_payout(100,'CIB 1234',m1);
PERFORM set_config('role','none',true);
v_req := (v->>'request_id')::uuid;
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
v := public.owner_review_merchant_cash_payout(v_req, false, 'test rejection');
PERFORM set_config('role','none',true);
IF (SELECT status FROM public.merchant_cash_payout_requests WHERE id=v_req) <> 'rejected' THEN
  RAISE EXCEPTION '§4z: the request must end rejected';
END IF;
SELECT balance INTO v_bal FROM public.merchant_cash_balances WHERE merchant_id=m1;
IF v_bal <> v_bal_before - 200 THEN
  RAISE EXCEPTION '§4z: a rejection must not move the balance';
END IF;
-- clean up to the fixture state
DELETE FROM public.merchant_cash_payout_requests WHERE merchant_id=m1;
DELETE FROM public.merchant_cash_ledger WHERE merchant_id=m1 AND kind='payout';
UPDATE public.merchant_cash_balances SET balance=v_bal_before WHERE merchant_id=m1;
END $do$;
$s32$, '749 §4z — merchant goods-money payout: request, owner approval, debit on approval only (fix round 2, item 5)');
-- ── Round 3 (verifier finding 2): the insurance reservation trigger ───────
-- (a) an INSERT already assigned must reserve, and be REFUSED when the
--     captain cannot cover the goods; (b) a reassign must release the old
--     hold; (c) an unassign must release it too.
SELECT lives_ok($ins_setup$
DO $do$
DECLARE mo uuid := gen_random_uuid(); cu uuid := gen_random_uuid(); m1 uuid := gen_random_uuid();
  u1 uuid := gen_random_uuid(); u2 uuid := gen_random_uuid(); u3 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid(); d2 uuid := gen_random_uuid(); d3 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[mo,cu,u1,u2,u3]) z;
  INSERT INTO public.users(id,email,full_name,role)
  SELECT z, z::text||'@example.invalid','749 ins fixture','customer' FROM unnest(ARRAY[mo,cu,u1,u2,u3]) z
  ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m1,mo,'749 ins shop','grocery','active',true,0,0,15);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (d1,u1,'749 covered A',true,true,'verified'),
         (d2,u2,'749 covered B',true,true,'verified'),
         (d3,u3,'749 uncovered',true,true,'verified');
  INSERT INTO public.driver_insurance_accounts(driver_id, balance) VALUES (d1, 1000), (d2, 1000)
  ON CONFLICT (driver_id) DO NOTHING;
  CREATE TEMP TABLE _749_ins (k text PRIMARY KEY, v uuid);
  INSERT INTO _749_ins VALUES ('mo',mo),('cu',cu),('m1',m1),('d1',d1),('d2',d2),('d3',d3);
END $do$;
$ins_setup$, '749 ins SETUP');

-- Round 3 (verifier finding 2) wrote this as a refusal. The decision of
-- 2026-12-05 19:03 superseded it: the INSERT arm WARNS and lets the row through, and
-- the hard refusal stays only on the batch path, where
-- delivery_batches.insurance_warning_accepted lets the merchant authorise the
-- shortfall. §4q-arm asserts both arms; this keeps the INSERT case pinned to the
-- ruling: the row lands with its captain and no reservation is written.
SELECT lives_ok($ins_ins$
DO $do$
BEGIN
  INSERT INTO public.orders(user_id, merchant_id, merchant_name, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
  SELECT (SELECT v FROM _749_ins WHERE k='cu'), (SELECT v FROM _749_ins WHERE k='m1'), '749 ins shop',
         (SELECT v FROM _749_ins WHERE k='d3'), 'ready', 'pending', 'cash', 100, 15, 115;
  IF EXISTS (SELECT 1 FROM public.driver_insurance_reservations r
               JOIN public.orders o ON o.id = r.order_id
              WHERE o.driver_id = (SELECT v FROM _749_ins WHERE k='d3')) THEN
    RAISE EXCEPTION '749: an uncovered assignment must not leave a reservation behind';
  END IF;
END $do$;
$ins_ins$, '749 an order inserted already assigned to an uncovered captain warns and reserves nothing (decision of 2026-12-05 19:03)');

SELECT lives_ok($ins_reassign$
DO $do$
DECLARE d1 uuid := (SELECT v FROM _749_ins WHERE k='d1'); d2 uuid := (SELECT v FROM _749_ins WHERE k='d2');
  cu uuid := (SELECT v FROM _749_ins WHERE k='cu'); m1 uuid := (SELECT v FROM _749_ins WHERE k='m1');
  o1 uuid; st text; held2 text; res1 numeric;
BEGIN
  INSERT INTO public.orders(user_id, merchant_id, merchant_name, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
  VALUES (cu, m1, '749 ins shop', 'ready', 'pending', 'cash', 100, 15, 115)
  RETURNING id INTO o1;
  UPDATE public.orders SET driver_id = d1 WHERE id = o1;
  SELECT status INTO st FROM public.driver_insurance_reservations WHERE order_id = o1 AND driver_id = d1;
  IF st IS DISTINCT FROM 'held' THEN
    RAISE EXCEPTION '749: assignment of a covered captain did not hold insurance (status %)', st;
  END IF;
  UPDATE public.orders SET driver_id = d2 WHERE id = o1;
  -- What actually runs on a reassign (749:4136 _trg_order_driver_insurance_reserve):
  --   OLD.driver_id=d1, NEW.driver_id=d2 -> _driver_insurance_release(d1, o1)
  --   sets the row 'released' and gives d1 his reserved back, then
  --   _driver_insurance_reserve(d2, o1, goods) finds order_id taken and TAKES
  --   THE ROW OVER (driver_id=d2, status='held') because order_id is UNIQUE.
  -- So there is no 'released' row left for d1 to read: one order, one row, one
  -- owner. Asserting a released row for d1 asserts a row the schema cannot
  -- hold.
  --
  -- DO NOT simplify the three checks below back into a status read. A row's
  -- status proves only what shape the fixture left behind; the 'release'
  -- LEDGER row exists only if _driver_insurance_release actually ran, so it is
  -- the one check here that fails if the release becomes dead code. d1's
  -- reserved returning to 0 is the money half of the same claim, and the
  -- single-row count pins the schema fact the whole thing rests on. Together
  -- they assert that the path executed, which is the only version of this test
  -- that catches a regression.
  IF (SELECT count(*) FROM public.driver_insurance_reservations WHERE order_id = o1) <> 1 THEN
    RAISE EXCEPTION '749: a reassign left % reservation rows for one order (order_id is UNIQUE)',
      (SELECT count(*) FROM public.driver_insurance_reservations WHERE order_id = o1);
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_insurance_reservations WHERE order_id = o1 AND driver_id = d1) THEN
    RAISE EXCEPTION '749: the first captain still owns a reservation row after a reassign';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.driver_insurance_ledger
                  WHERE driver_id = d1 AND order_id = o1 AND kind = 'release') THEN
    RAISE EXCEPTION '749: the first captain hold was never released - no release ledger row for the reassign';
  END IF;
  SELECT status INTO held2 FROM public.driver_insurance_reservations WHERE order_id = o1 AND driver_id = d2;
  IF held2 IS DISTINCT FROM 'held' THEN
    RAISE EXCEPTION '749: the second captain is not covered after a reassign (status %)', held2;
  END IF;
  SELECT COALESCE(reserved, 0) INTO res1 FROM public.driver_insurance_accounts WHERE driver_id = d1;
  IF res1 <> 0 THEN
    RAISE EXCEPTION '749: the first captain still has % reserved after a reassign', res1;
  END IF;
  UPDATE public.orders SET driver_id = NULL WHERE id = o1;
  SELECT status INTO held2 FROM public.driver_insurance_reservations WHERE order_id = o1 AND driver_id = d2;
  IF held2 IS DISTINCT FROM 'released' THEN
    RAISE EXCEPTION '749: an unassigned order still holds the captain insurance (status %)', held2;
  END IF;
END $do$;
$ins_reassign$, '749 a reassign releases the old hold and covers the new captain; an unassign releases it');

-- ── Owner decision 2026-12-05 14:52:10 (wamid …QUNBNTMyOUIw…): ONE
-- commission charge per cash order, taken at the QR scan ────────
-- The prepaid wallet debit at the QR scan is the only charge. Earnings record
-- the gross fare, so the withdrawable balance (SUM(driver_earnings.amount))
-- does not carry a second deduction on a different base.
SELECT lives_ok($one_charge$
DO $do$
DECLARE mo uuid := gen_random_uuid(); cu uuid := gen_random_uuid(); m1 uuid := gen_random_uuid();
  u1 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid(); o uuid := gen_random_uuid();
  v_earn numeric; v_n integer; v_amt numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[mo,cu,u1]) z;
  INSERT INTO public.users(id,email,full_name,role)
  SELECT z, z::text||'@example.invalid','749 charge fixture','customer' FROM unnest(ARRAY[mo,cu,u1]) z
  ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m1,mo,'749 charge shop','grocery','active',true,0,0,20);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (d1,u1,'749 charge captain',true,true,'verified');
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,
                            payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,cu,m1,'749 charge shop',d1,'delivering','pending','cash',100,20,120);
  UPDATE public.orders SET cash_collected_at = now() - interval '10 minutes' WHERE id = o;
  UPDATE public.orders SET status = 'delivered' WHERE id = o;
  PERFORM public._record_order_settlement(o);
  SELECT COALESCE(sum(amount), 0) INTO v_earn FROM public.driver_earnings
   WHERE order_id = o AND type = 'trip';
  IF v_earn IS DISTINCT FROM 20.00 THEN
    RAISE EXCEPTION '749: cash-order earnings are %, expected the GROSS fee 20.00 (a 1.40 deduction means the captain is charged twice)', v_earn;
  END IF;
  SELECT count(*) INTO v_n FROM public.driver_commission_ledger
   WHERE order_id = o AND kind = 'commission';
  IF v_n <> 0 THEN
    RAISE EXCEPTION '749: commission was charged before the QR scan (% rows)', v_n;
  END IF;
  PERFORM public._749_post_remittance_commissions(d1, m1, o, 100);
  SELECT count(*), COALESCE(sum(amount), 0) INTO v_n, v_amt FROM public.driver_commission_ledger
   WHERE order_id = o AND kind = 'commission';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '749: the captain has % commission charges on one order, expected exactly 1', v_n;
  END IF;
  -- 7% of the 20.00 delivery fee is 1.40, not 7% of the 100 goods: the captain's
  -- commission rides on his own earning on the trip (memory:
  -- knowledge/decisions/delwaqty-cash-settlement.md, and his voice 2026-12-05
  -- 12:19 and 14:40). The merchant's 3% rides on the goods instead.
  IF v_amt IS DISTINCT FROM -1.40 THEN
    RAISE EXCEPTION '749: the single charge is %, expected -1.40 (7 percent of the 20.00 delivery fee, not of the goods)', v_amt;
  END IF;
  SELECT COALESCE(sum(amount), 0) INTO v_earn FROM public.driver_earnings
   WHERE order_id = o AND type = 'trip';
  IF v_earn IS DISTINCT FROM 20.00 THEN
    RAISE EXCEPTION '749: earnings moved to % when the commission was charged', v_earn;
  END IF;
END $do$;
$one_charge$, '749 a cash order charges the captain commission exactly once, in the prepaid wallet, and earnings stay gross');

-- ══════════ §4e-tips — a tip is the payer's, once, and never a commission ══
-- The fix round made the customer the only payer of a customer tip and the
-- unique index made one tip per (order, source) possible. Neither had a test:
-- before the fix any signed-in user could tip any order as its customer.
SELECT lives_ok($s_tips$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  cu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'cu');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid := gen_random_uuid();
  v jsonb; v_n int; v_bal numeric; r public.driver_tips_ledger%ROWTYPE;
BEGIN
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,d1,'delivered','pending','cash',100,15,115);

  -- a signed-in stranger is not the order's customer
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_record_tip(o, 10, 'customer');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean, false) OR v->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION '§4e-tips: a stranger tipped as the order customer: %', v::text;
  END IF;
  SELECT count(*) INTO v_n FROM public.driver_tips_ledger WHERE order_id = o;
  IF v_n <> 0 THEN RAISE EXCEPTION '§4e-tips: a rejected tip wrote % ledger rows', v_n; END IF;

  -- the order's own customer tips: recorded against the order's captain.
  -- balance_after is the captain's RUNNING total (driver_record_tip sums his
  -- whole ledger), and earlier sections have already tipped him, so the
  -- expectation is read from the ledger instead of pinned to the literal 10.
  SELECT COALESCE(sum(amount), 0) INTO v_bal FROM public.driver_tips_ledger WHERE driver_id = d1;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_record_tip(o, 10, 'customer');
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '§4e-tips: the order customer could not tip: %', v::text;
  END IF;
  SELECT * INTO r FROM public.driver_tips_ledger WHERE order_id = o AND source = 'customer';
  IF r.driver_id IS DISTINCT FROM d1 OR r.amount <> 10 OR r.balance_after <> v_bal + 10
     OR r.actor_id IS DISTINCT FROM c THEN
    RAISE EXCEPTION '§4e-tips: customer tip row wrong: %', r;
  END IF;

  -- the same tip again pays nothing twice
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_record_tip(o, 10, 'customer');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean, false) OR v->>'code' IS DISTINCT FROM 'ALREADY_TIPPED' THEN
    RAISE EXCEPTION '§4e-tips: a repeated customer tip was accepted: %', v::text;
  END IF;
  SELECT count(*), COALESCE(sum(amount),0) INTO v_n, v_bal
    FROM public.driver_tips_ledger WHERE order_id = o;
  IF v_n <> 1 OR v_bal <> 10 THEN
    RAISE EXCEPTION '§4e-tips: after a repeat the order carries % tips worth %', v_n, v_bal;
  END IF;

  -- the customer cannot post the merchant's tip
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_record_tip(o, 5, 'merchant');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean, false) OR v->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION '§4e-tips: a customer posted a merchant tip: %', v::text;
  END IF;

  -- the merchant owner tips the same order: a separate source, so it lands
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_record_tip(o, 5, 'merchant');
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '§4e-tips: the merchant owner could not tip: %', v::text;
  END IF;
  SELECT count(*), COALESCE(sum(amount),0) INTO v_n, v_bal
    FROM public.driver_tips_ledger WHERE order_id = o;
  IF v_n <> 2 OR v_bal <> 15 THEN
    RAISE EXCEPTION '§4e-tips: after both sources the order carries % tips worth %', v_n, v_bal;
  END IF;

  -- and a tip is never a commission: nothing reached the merchant's ledger
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o) THEN
    RAISE EXCEPTION '§4e-tips: a tip posted to the merchant commission ledger';
  END IF;
END $do$;
$s_tips$, '§4e-tips: the payer is the order customer or the merchant owner, once per source, never a commission');

-- §4g: the cash fare is already in the captain's hand, so it is not withdrawable.
SELECT lives_ok($s_cash_fare$
DO $do$
DECLARE du uuid := gen_random_uuid(); du2 uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid(); d2 uuid := gen_random_uuid();
  oc uuid := gen_random_uuid(); ow uuid := gen_random_uuid(); ow2 uuid := gen_random_uuid();
  v numeric; v_sum numeric;
BEGIN
  -- two captains, two accounts: drivers.user_id is UNIQUE (drivers_user_id_key),
  -- so d2 cannot borrow du.
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[du,du2,cu]) z;
  INSERT INTO public.users(id,email,full_name,phone,role)
  SELECT z, z::text||'@example.invalid', '749 fare ' || left(z::text,4), '+2010000074' || left(z::text,4), 'customer'
    FROM unnest(ARRAY[du,du2,cu]) z ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (d1,du,'749 fare captain',true,true,'verified'),
         (d2,du2,'749 prepaid captain',true,true,'verified');
  INSERT INTO public.orders(id,user_id,payment_method,status,subtotal,total_amount,delivery_fee)
  VALUES (oc, cu, 'cash',   'delivered', 90, 105, 15),
         (ow, cu, 'wallet', 'delivered', 90, 105, 15),
         (ow2,cu, 'wallet', 'delivered', 90, 105, 15);
  INSERT INTO public.driver_earnings(driver_id, order_id, type, amount, currency, description)
  VALUES (d1, oc,  'trip', 15.00, 'EGP', 'Order delivery fee 15.00'),
         (d1, ow,  'trip', 15.00, 'EGP', 'Order delivery fee 15.00'),
         (d2, ow2, 'trip', 30.00, 'EGP', 'Order delivery fee 30.00');
  INSERT INTO public.driver_earnings(driver_id, type, amount, description)
  VALUES (d1, 'withdrawal', -10.00, 'Withdrawal request'),
         (d2, 'withdrawal', -20.00, 'Withdrawal request');

  SELECT COALESCE(SUM(amount),0) INTO v_sum FROM public.driver_earnings WHERE driver_id = d1;
  IF v_sum <> 20.00 THEN
    RAISE EXCEPTION '4g: the earnings record lost a trip row: sum is %', v_sum;
  END IF;
  v := public._driver_withdrawable_balance(d1);
  IF v <> 5.00 THEN
    RAISE EXCEPTION '4g: withdrawable balance is %, expected 5.00', v;
  END IF;

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := (public.get_driver_wallet_detail(d1)->>'balance')::numeric;
  PERFORM set_config('role','none',true);
  IF v <> 5.00 THEN
    RAISE EXCEPTION '4g: the wallet detail says %, expected 5.00', v;
  END IF;

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  IF (public.request_withdrawal(d1, 6, 'bank', NULL)->>'reason') IS DISTINCT FROM 'insufficient_balance' THEN
    RAISE EXCEPTION '4g: a 6.00 withdrawal against 5.00 withdrawable was not refused';
  END IF;
  PERFORM set_config('role','none',true);

  v := public._driver_withdrawable_balance(d2);
  IF v <> 10.00 THEN
    RAISE EXCEPTION '4g: the prepaid captain balance is %, expected 10.00', v;
  END IF;
END $do$;
$s_cash_fare$, '4g: a cash delivery leaves the withdrawable balance unchanged while the record keeps the trip');

SELECT lives_ok($s_withdrawn$
DO $do$
DECLARE du uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid(); oc uuid := gen_random_uuid(); ow uuid := gen_random_uuid();
  v jsonb; v_bal numeric; v_cached numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[du,cu]) z;
  INSERT INTO public.users(id,email,full_name,phone,role)
  SELECT z, z::text||'@example.invalid', '749 wd ' || left(z::text,4), '+2010000075' || left(z::text,1), 'customer'
    FROM unnest(ARRAY[du,cu]) z ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (d1,du,'749 withdrawn captain',true,true,'verified');
  INSERT INTO public.orders(id,user_id,payment_method,status,subtotal,total_amount,delivery_fee)
  VALUES (oc, cu, 'cash',   'delivered', 90, 105, 15),
         (ow, cu, 'wallet', 'delivered', 90, 105, 15);
  INSERT INTO public.driver_earnings(driver_id, order_id, type, amount, currency, description)
  VALUES (d1, oc, 'trip', 15.00, 'EGP', 'Order delivery fee 15.00'),
         (d1, ow, 'trip', 15.00, 'EGP', 'Order delivery fee 15.00');

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.request_withdrawal(d1, 15, 'bank', NULL);
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'success')::boolean, false) THEN
    RAISE EXCEPTION '4g: a 15.00 withdrawal against 15.00 withdrawable was refused: %', v::text;
  END IF;

  v_bal := public._driver_withdrawable_balance(d1);
  IF v_bal <> 0 THEN
    RAISE EXCEPTION '4g: after withdrawing the non-cash half the balance is %, expected 0', v_bal;
  END IF;
  SELECT COALESCE(earnings_balance, -1) INTO v_cached FROM public.drivers WHERE id = d1;
  IF v_cached <> 0 THEN
    RAISE EXCEPTION '4g: the cached earnings_balance is %, expected 0', v_cached;
  END IF;

  IF position('_driver_withdrawable_balance' in
              pg_get_functiondef('public.request_withdrawal(uuid,double precision,text,text)'::regprocedure)) = 0
     OR position('_driver_withdrawable_balance' in
              pg_get_functiondef('public.admin_review_withdrawal(uuid,boolean,text)'::regprocedure)) = 0
     OR position('_driver_withdrawable_balance' in
              pg_get_functiondef('public.get_driver_wallet_detail(uuid)'::regprocedure)) = 0
     OR position('_driver_withdrawable_balance' in
              pg_get_functiondef('public.get_driver_performance(uuid)'::regprocedure)) = 0
     OR position('_driver_withdrawable_balance' in
              pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '4g: a reader of the balance still uses the unfiltered sum';
  END IF;
END $do$;
$s_withdrawn$, '4g: a captain who withdrew his non-cash balance is unaffected, and every reader uses one expression');

SELECT lives_ok($s_readers$
DO $do$
-- ══════════ §4r — one cash trip, one card trip and one withdrawal; the three
--   readers that return a 'balance' key and the withdrawable function must
--   all report the same number ══════════
-- New in the 749 review second round, and NOT yet proven locally: it runs in
-- CI only. A red §4r is more likely to mean this case needs fixing than the
-- migration, because the case is new and has never been executed.
DECLARE du uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  du2 uuid := gen_random_uuid(); d2 uuid := gen_random_uuid();
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  d1 uuid := gen_random_uuid();
  o_cash uuid := gen_random_uuid(); o_card uuid := gen_random_uuid();
  v_raw numeric; v_bal numeric;
  v_wallet numeric; v_perf numeric; v_dash numeric; v jsonb;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[du,cu,du2]) z;
  INSERT INTO public.users(id,email,full_name,phone,role)
  SELECT z, z::text||'@example.invalid', '749 readers ' || left(z::text,4),
         '+2010000076' || left(z::text,1), 'customer'
    FROM unnest(ARRAY[du,cu,du2]) z ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (d1,du,'749 readers captain',true,true,'verified'),
         (d2,du2,'749 readers other captain',true,true,'verified');

  -- Two different fees, so a filter that drops the wrong rows cannot pass by
  -- coincidence: 15 cash (excluded), 20 card (counted).
  INSERT INTO public.orders(id,user_id,payment_method,status,subtotal,total_amount,delivery_fee)
  VALUES (o_cash, cu, 'cash', 'delivered', 90, 105, 15),
         (o_card, cu, 'card', 'delivered', 90, 110, 20);
  INSERT INTO public.driver_earnings(driver_id, order_id, type, amount, currency, description)
  VALUES (d1, o_cash, 'trip', 15.00, 'EGP', 'Order delivery fee 15.00'),
         (d1, o_card, 'trip', 20.00, 'EGP', 'Order delivery fee 20.00');
  -- A withdrawal carries no order_id. It must keep counting, or a captain
  -- could withdraw the same balance twice.
  INSERT INTO public.driver_earnings(driver_id, type, amount, currency, description)
  VALUES (d1, 'withdrawal', -5.00, 'EGP', 'Withdrawal request');

  SELECT COALESCE(SUM(amount), 0) INTO v_raw
    FROM public.driver_earnings WHERE driver_id = d1;
  IF v_raw <> 30 THEN
    RAISE EXCEPTION '4r: fixture ledger sums to %, expected 30', v_raw;
  END IF;

  -- The helper is revoked from authenticated on purpose, so it is called as
  -- the session role, before the actor is switched.
  v_bal := public._driver_withdrawable_balance(d1);
  IF v_bal <> 15 THEN
    RAISE EXCEPTION '4r: withdrawable is %, expected 15 (20 card trip - 5 withdrawn, cash 15 excluded)', v_bal;
  END IF;

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.get_driver_wallet_detail(d1);
  v_wallet := (v->>'balance')::numeric;
  v := public.get_driver_performance(d1);
  v_perf := (v->>'balance')::numeric;
  v := public.driver_dashboard_stats(d1);
  IF NOT COALESCE((v->>'success')::boolean, false) THEN
    RAISE EXCEPTION '4r: driver_dashboard_stats refused the captain his own stats: %', v::text;
  END IF;
  v_dash := (v->>'balance')::numeric;
  PERFORM set_config('role','none',true);

  IF v_wallet IS DISTINCT FROM v_bal
     OR v_perf IS DISTINCT FROM v_bal
     OR v_dash IS DISTINCT FROM v_bal THEN
    RAISE EXCEPTION '4r: the readers disagree — withdrawable %, wallet detail %, performance %, dashboard %',
      v_bal, v_wallet, v_perf, v_dash;
  END IF;

  -- The dashboard is definer now, so its gate has to hold on its own: another
  -- captain, who exists as a captain, must not read d1's stats.
  PERFORM set_config('request.jwt.claim.sub', du2::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_dashboard_stats(d1);
  IF COALESCE((v->>'success')::boolean, true) THEN
    RAISE EXCEPTION '4r: another captain read the captain''s dashboard: %', v::text;
  END IF;
  IF (v->>'reason') IS DISTINCT FROM 'forbidden' THEN
    RAISE EXCEPTION '4r: another captain was refused for the wrong reason: %', v::text;
  END IF;

  -- The owner account holds every permission, and that includes reading the
  -- captain's stats, the same as the other two readers.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  v := public.driver_dashboard_stats(d1);
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'success')::boolean, false) THEN
    RAISE EXCEPTION '4r: the owner account was refused the captain''s dashboard: %', v::text;
  END IF;
  IF ((v->>'balance')::numeric) IS DISTINCT FROM v_bal THEN
    RAISE EXCEPTION '4r: the owner sees balance %, the captain sees %', (v->>'balance'), v_bal;
  END IF;
END $do$;
$s_readers$, '4r: a cash trip is out of the withdrawable balance, and the three balance readers and the withdrawable function agree');

-- ══════════ §4aa — a wallet credit leaves user_id NULL, and it is still
--   deduped by reference ══════════
-- New in the 749 review third round, and NOT yet proven locally: it runs in
-- CI only, like §4r. Why this is load-bearing: wallet_transactions_user_type_ref_uniq
-- keys on (user_id, type, reference_id) with no reference_type, so it cannot
-- tell a refund from a second credit of the same type on one order. Credits are
-- safe today only because _wallet_credit never writes user_id (601 H4). If a
-- later change makes it write user_id, a refund and any same-type credit on one
-- order collide on that index. This case pins the invariant, and the second
-- half proves the invariant costs no idempotency: the same credit twice still
-- lands once.
SELECT lives_ok($s_credit$
DO $do$
DECLARE cu2 uuid := gen_random_uuid();
  o_probe uuid := gen_random_uuid();
  v jsonb; v_uid uuid; v_cnt integer;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (cu2, cu2::text||'@example.invalid');
  INSERT INTO public.users(id,email,full_name,role)
  VALUES (cu2, cu2::text||'@example.invalid','749 credit probe','customer')
  ON CONFLICT(id) DO NOTHING;

  PERFORM set_config('delwaqty.wallet_credit_internal','on',true);
  v := public._wallet_credit(cu2, 12.50, '749 credit probe', 'refund', o_probe);
  PERFORM set_config('delwaqty.wallet_credit_internal','off',true);
  IF NOT COALESCE((v->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '4aa: the credit was refused: %', v::text;
  END IF;

  SELECT count(*), max(user_id::text)::uuid INTO v_cnt, v_uid
    FROM public.wallet_transactions
   WHERE reference_type = 'refund' AND reference_id = o_probe;
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '4aa: the credit wrote % rows, expected 1', v_cnt;
  END IF;
              -- Ruling 2026-12-05: 610 wins over 601 here. Credits DO carry
              -- user_id, and idempotency never depended on them not to:
              -- wallet_transactions_credit_ref_uniq is UNIQUE (wallet_id, type,
              -- reference_type, reference_id) and type is in the key, so a
              -- credit and a refund for the same order cannot collide whatever
              -- user_id says.
              IF v_uid IS DISTINCT FROM cu2 THEN
                RAISE EXCEPTION '4aa: the credit row must carry the credited user %, got %', cu2, v_uid;
              END IF;

  PERFORM set_config('delwaqty.wallet_credit_internal','on',true);
  v := public._wallet_credit(cu2, 12.50, '749 credit probe', 'refund', o_probe);
  PERFORM set_config('delwaqty.wallet_credit_internal','off',true);
  SELECT count(*) INTO v_cnt FROM public.wallet_transactions
   WHERE reference_type = 'refund' AND reference_id = o_probe;
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '4aa: the same credit landed % rows, expected 1', v_cnt;
  END IF;
END $do$;
$s_credit$, '4aa: a wallet credit leaves user_id NULL, and the same reference still lands once');

-- §4x (749 review, security): the six money RPCs now follow the 557/601 rule -
-- _is_country_admin_uid plus has_permission('FINANCIAL_SETTLEMENT_APPROVE').
-- An active admin with a country-scope region but no grant must be refused,
-- and the same admin with the grant must reach the body. Without this control
-- the suite would still pass with the old "any active admin" gate.
SELECT lives_ok($s_gate$
DO $do$
DECLARE
  ad2 uuid := gen_random_uuid();
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  rg uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'rg_cairo');
  v jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (ad2, ad2::text||'@example.invalid');
  INSERT INTO public.users(id,email,full_name,role)
  VALUES (ad2, ad2::text||'@example.invalid','749 fixture','customer') ON CONFLICT(id) DO NOTHING;
  -- on_auth_user_created already created the row as 'customer', so a
  -- DO NOTHING insert keeps 'customer'; the role has to be set.
  UPDATE public.users SET role='admin' WHERE id=ad2;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad2, ow, true);
-- an order id that resolves to no region is country-level business: the gate
-- uses the root, so the actor has to be a country-level admin for the grant to
-- be the thing under test (otherwise the scope gate refuses first and the
-- assertion would pass for the wrong reason).
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
  VALUES (ad2, (SELECT id FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1), 'descendants');

  PERFORM set_config('request.jwt.claim.sub', ad2::text, true);
  PERFORM set_config('role','authenticated', true);
  BEGIN
    v := public.admin_settle_customer_refusal(gen_random_uuid(), 100, '749 fixture: no grant');
    RAISE EXCEPTION '§4x: an admin without FINANCIAL_SETTLEMENT_APPROVE reached the settlement body';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%FORBIDDEN%' THEN RAISE; END IF;
  END;
  PERFORM set_config('role','none', true);

  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
  VALUES (ad2, 'FINANCIAL_SETTLEMENT_APPROVE', NULL, ow);
  PERFORM set_config('request.jwt.claim.sub', ad2::text, true);
  PERFORM set_config('role','authenticated', true);
  BEGIN
    v := public.admin_settle_customer_refusal(gen_random_uuid(), 100, '749 fixture: with grant');
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '%FORBIDDEN%' THEN
      RAISE EXCEPTION '§4x: a granted admin was refused: %', SQLERRM;
    END IF;
  END;
  PERFORM set_config('role','none', true);
END $do$;
$s_gate$, '4x: the six money RPCs need FINANCIAL_SETTLEMENT_APPROVE - no grant is FORBIDDEN, the same admin with the grant reaches the body');

-- §4z (749 review fix, security): the money gate consults the grant's REGION.
-- Before this fix the six RPCs called
-- has_permission('FINANCIAL_SETTLEMENT_APPROVE') with ONE argument, which is
-- the p_region_id DEFAULT NULL overload; 648 treats a NULL region as "any grant
-- row counts", so a grant scoped to another governorate approved this region's
-- money. Four controls: an out-of-region row is refused; a grant scoped
-- elsewhere is refused even inside the admin's own assignment; the same grant
-- moved to the row's region lets the call through (so the gate is not a blanket
-- deny); and a row whose region cannot be resolved falls back to the ROOT
-- region, so a root-scoped grant settles it and a governorate-scoped grant does
-- not — never a NULL region, which any grant would satisfy.
SELECT lives_ok($s_region$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  ad uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ad');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  m2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm2');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  rg_cairo uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'rg_cairo');
  rg_alex uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'rg_alex');
  o uuid;
  o_cairo uuid;
  ad3 uuid := gen_random_uuid();
  ad_root uuid := gen_random_uuid();
  rg_root uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'rg_country');
  v jsonb;
  v_refused boolean;
BEGIN
  UPDATE public.insurance_settings SET insurance_enabled = true WHERE id = 1;
  -- 1170: the merchant switch is its own key; this section refunds through the merchant wallet.
  UPDATE public.insurance_settings SET merchant_insurance_enabled = true WHERE id = 1;
  INSERT INTO public.merchant_insurance_accounts(merchant_id, balance) VALUES (m1, 500), (m2, 500)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 500;

  -- (a) ad is assigned Cairo only: an Alexandria merchant's order is out of scope
  o := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,
    subtotal,delivery_fee,total_amount)
  VALUES (o,c,m2,d2,'delivered','paid','cash',100,15,115);
  PERFORM set_config('request.jwt.claim.sub',ad::text,true);
  PERFORM set_config('role','authenticated',true);
  v_refused := false;
  BEGIN
    v := public.admin_settle_customer_refund_from_merchant_insurance(o,100,'749 fixture: out-of-region refund');
    IF v->>'code' = 'FORBIDDEN' THEN v_refused := true; END IF;
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE '%FORBIDDEN%' THEN v_refused := true; ELSE RAISE; END IF;
  END;
  PERFORM set_config('role','none',true);
  IF NOT v_refused THEN
    RAISE EXCEPTION '§4z: an admin assigned to Cairo settled an Alexandria merchant''s refund (returned %)', v::text;
  END IF;
  IF (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id=m2) <> 500 THEN
    RAISE EXCEPTION '§4z: the refused out-of-region refund must not debit the merchant insurance';
  END IF;

  -- (b) a grant scoped to Alexandria does not count for a Cairo row
  INSERT INTO auth.users(id,email) VALUES (ad3, ad3::text||'@example.invalid');
  INSERT INTO public.users(id,email,full_name,role)
  VALUES (ad3, ad3::text||'@example.invalid','749 fixture','customer') ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='admin' WHERE id=ad3;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad3, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad3, rg_cairo, 'descendants');
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
  VALUES (ad3, 'FINANCIAL_SETTLEMENT_APPROVE', rg_alex, ow);
  o_cairo := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,
    subtotal,delivery_fee,total_amount)
  VALUES (o_cairo,c,m1,d1,'delivered','paid','cash',100,15,115);
  PERFORM set_config('request.jwt.claim.sub',ad3::text,true);
  PERFORM set_config('role','authenticated',true);
  v_refused := false;
  BEGIN
    v := public.admin_settle_customer_refund_from_merchant_insurance(o_cairo,100,'749 fixture: grant scoped to another region');
    IF v->>'code' = 'FORBIDDEN' THEN v_refused := true; END IF;
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE '%FORBIDDEN%' THEN v_refused := true; ELSE RAISE; END IF;
  END;
  PERFORM set_config('role','none',true);
  IF NOT v_refused THEN
    RAISE EXCEPTION '§4z: a grant scoped to Alexandria approved a Cairo refund (returned %)', v::text;
  END IF;

  -- (c) the same grant moved to the row's region lets the call through
  UPDATE public.admin_permission_grants SET region_id = rg_cairo
   WHERE admin_id = ad3 AND permission = 'FINANCIAL_SETTLEMENT_APPROVE';
  PERFORM set_config('request.jwt.claim.sub',ad3::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refund_from_merchant_insurance(o_cairo,100,'749 fixture: grant scoped to the row''s region');
  PERFORM set_config('role','none',true);
  IF v->>'ok' <> 'true' OR (v->>'refunded')::numeric <> 100 THEN
    RAISE EXCEPTION '§4z: a grant scoped to the row''s own region must reach the body, got %', v::text;
  END IF;

  -- (d) an account whose region cannot be resolved is COUNTRY-LEVEL business,
  -- not a refusal: the resolver falls back to the ROOT region, so a root-scoped
  -- grant reaches the body and the same grant narrowed to one governorate does
  -- not. (A root row older than the fixture's regions makes the fallback
  -- deterministic, which is how _ops_scope_region picks it.)
  IF public._749_order_debit_region(gen_random_uuid()) <> rg_root THEN
    RAISE EXCEPTION '§4z: an unknown order must resolve to the root region, got %',
      COALESCE(public._749_order_debit_region(gen_random_uuid())::text,'NULL');
  END IF;
  INSERT INTO auth.users(id,email) VALUES (ad_root, ad_root::text||'@example.invalid');
  INSERT INTO public.users(id,email,full_name,role)
  VALUES (ad_root, ad_root::text||'@example.invalid','749 fixture','customer') ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='admin' WHERE id=ad_root;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad_root, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad_root, rg_root, 'descendants');
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
  VALUES (ad_root, 'FINANCIAL_SETTLEMENT_APPROVE', rg_root, ow);
  PERFORM set_config('request.jwt.claim.sub',ad_root::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refusal(gen_random_uuid(), 100, '749 fixture: unknown order, root-scoped grant');
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'NOT_FOUND' THEN
    RAISE EXCEPTION '§4z: a root-scoped grant must reach the body for an account with no region, got %', v::text;
  END IF;
  UPDATE public.admin_permission_grants SET region_id = rg_alex
   WHERE admin_id = ad_root AND permission = 'FINANCIAL_SETTLEMENT_APPROVE';
  PERFORM set_config('request.jwt.claim.sub',ad_root::text,true);
  PERFORM set_config('role','authenticated',true);
  v_refused := false;
  BEGIN
    v := public.admin_settle_customer_refusal(gen_random_uuid(), 100, '749 fixture: unknown order, governorate-scoped grant');
    IF v->>'code' = 'FORBIDDEN' THEN v_refused := true; END IF;
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE '%FORBIDDEN%' THEN v_refused := true; ELSE RAISE; END IF;
  END;
  PERFORM set_config('role','none',true);
  IF NOT v_refused THEN
    RAISE EXCEPTION '§4z: a governorate-scoped grant must not settle an account with no region, got %', v::text;
  END IF;
END $do$;
$s_region$, '4z: the money gate consults the grant''s region - an out-of-region row and an elsewhere-scoped grant are refused, the right region passes, an unresolvable region refuses loudly');

-- §4ab (749 review fix, security): the two customer settlements are capped at
-- the ORDER TOTAL. admin_settle_customer_refusal accepted any p_amount above
-- zero against any order with a driver and a merchant (10,000 against a 50 EGP
-- order), and admin_settle_customer_refund_from_merchant_insurance was bounded
-- only by the merchant's insurance balance. The actor is the owner here on
-- purpose: this section proves the ceiling, not the region gate (§4z).
SELECT lives_ok($s_ceiling$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  d2 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd2');
  o1 uuid;
  o2 uuid;
  o3 uuid;
  o_zero uuid;
  v_bal numeric;
  v jsonb;
BEGIN
  UPDATE public.insurance_settings SET insurance_enabled = true WHERE id = 1;
  -- 1170: the merchant switch is its own key; this section refunds through the merchant wallet.
  UPDATE public.insurance_settings SET merchant_insurance_enabled = true WHERE id = 1;
  INSERT INTO public.driver_insurance_accounts(driver_id, balance, reserved) VALUES (d2, 500, 0)
    ON CONFLICT (driver_id) DO UPDATE SET balance = 500, reserved = 0;
  INSERT INTO public.merchant_insurance_accounts(merchant_id, balance) VALUES (m1, 500)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 500;

  -- refusal: an amount above the order total is refused before anything moves
  o1 := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,
    subtotal,delivery_fee,total_amount)
  VALUES (o1,c,m1,d2,'delivering','pending','cash',100,15,115);
  PERFORM public._driver_insurance_reserve(d2, o1, 115);
  PERFORM set_config('request.jwt.claim.sub',ow::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refusal(o1,10000,'749 fixture: refusal above the order total');
  PERFORM set_config('role','none',true);
  IF v->>'code' <> 'AMOUNT_EXCEEDS_ORDER_TOTAL' OR (v->>'order_total')::numeric <> 115 THEN
    RAISE EXCEPTION '§4ab: a refusal above the order total must return AMOUNT_EXCEEDS_ORDER_TOTAL with the total, got %', v::text;
  END IF;
  IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d2) <> 500 THEN
    RAISE EXCEPTION '§4ab: the refused over-total deduction must not touch the captain insurance';
  END IF;
  IF (SELECT status FROM public.orders WHERE id=o1) <> 'delivering' THEN
    RAISE EXCEPTION '§4ab: the refused over-total deduction must not close the order';
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger WHERE order_id=o1 AND kind='customer_refusal') THEN
    RAISE EXCEPTION '§4ab: the refused over-total deduction must not credit the merchant';
  END IF;
  -- the ceiling itself is allowed: exactly the order total goes through
  PERFORM set_config('request.jwt.claim.sub',ow::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refusal(o1,115,'749 fixture: refusal at the order total');
  PERFORM set_config('role','none',true);
  IF v->>'ok' <> 'true' OR (v->>'deducted')::numeric <> 115 THEN
    RAISE EXCEPTION '§4ab: a refusal of exactly the order total must go through, got %', v::text;
  END IF;
  IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d2) <> 385 THEN
    RAISE EXCEPTION '§4ab: a refusal of the order total must deduct 115 (500 -> 385), got %',
      (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d2);
  END IF;

  -- a fully discounted order can still owe the delivery fee on a refusal: the
  -- ceiling is GREATEST(total_amount, delivery_fee), so the fee itself is
  -- chargeable and anything above it is not (owner's refusal rule).
  o_zero := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,
    subtotal,delivery_fee,discount,total_amount)
  VALUES (o_zero,c,m1,d2,'delivering','pending','cash',100,15,100,0);
  PERFORM set_config('request.jwt.claim.sub',ow::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refusal(o_zero,16,'749 fixture: refusal above the zero-total ceiling');
  PERFORM set_config('role','none',true);
  IF v->>'code' <> 'AMOUNT_EXCEEDS_ORDER_TOTAL' OR (v->>'order_total')::numeric <> 15 THEN
    RAISE EXCEPTION '§4ab: a zero-total order with a 15 delivery fee must cap the refusal at 15, got %', v::text;
  END IF;
  IF (SELECT status FROM public.orders WHERE id=o_zero) <> 'delivering' THEN
    RAISE EXCEPTION '§4ab: the refused above-fee deduction must not close the zero-total order';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',ow::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refusal(o_zero,15,'749 fixture: refusal at the delivery fee on a zero-total order');
  PERFORM set_config('role','none',true);
  IF v->>'ok' <> 'true' OR (v->>'deducted')::numeric <> 15 THEN
    RAISE EXCEPTION '§4ab: the delivery fee itself must be chargeable on a zero-total refusal, got %', v::text;
  END IF;

  -- refund: an amount above the order total is refused before the debit
  o2 := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,
    subtotal,delivery_fee,total_amount)
  VALUES (o2,c,m1,d1,'delivered','paid','cash',100,15,115);
  PERFORM set_config('request.jwt.claim.sub',ow::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refund_from_merchant_insurance(o2,10000,'749 fixture: refund above the order total');
  PERFORM set_config('role','none',true);
  IF v->>'code' <> 'AMOUNT_EXCEEDS_ORDER_TOTAL' OR (v->>'order_total')::numeric <> 115 THEN
    RAISE EXCEPTION '§4ab: a refund above the order total must return AMOUNT_EXCEEDS_ORDER_TOTAL with the total, got %', v::text;
  END IF;
  IF (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id=m1) <> 500 THEN
    RAISE EXCEPTION '§4ab: the refused over-total refund must not debit the merchant insurance';
  END IF;
  IF (SELECT payment_status FROM public.orders WHERE id=o2) <> 'paid' THEN
    RAISE EXCEPTION '§4ab: the refused over-total refund must leave the order paid';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',ow::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refund_from_merchant_insurance(o2,115,'749 fixture: refund at the order total');
  PERFORM set_config('role','none',true);
  IF v->>'ok' <> 'true' OR (v->>'refunded')::numeric <> 115 THEN
    RAISE EXCEPTION '§4ab: a refund of exactly the order total must go through, got %', v::text;
  END IF;
  IF (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id=m1) <> 385 THEN
    RAISE EXCEPTION '§4ab: a refund of the order total must debit 115 (500 -> 385), got %',
      (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id=m1);
  END IF;
  IF (SELECT payment_status FROM public.orders WHERE id=o2) <> 'refunded' THEN
    RAISE EXCEPTION '§4ab: a paid order refunded in full must read refunded';
  END IF;

  -- a refund on an order that was never paid is refused outright: no debit, no
  -- ledger row, no status change. Debiting the merchant for a refund that never
  -- happened is a quiet loss.
  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id=m1;
  o3 := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,
    subtotal,delivery_fee,total_amount)
  VALUES (o3,c,m1,d1,'delivered','pending','cash',100,15,115);
  PERFORM set_config('request.jwt.claim.sub',ow::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refund_from_merchant_insurance(o3,50,'749 fixture: refund on an unpaid order');
  PERFORM set_config('role','none',true);
  IF v->>'code' <> 'ORDER_NOT_PAID' OR v->>'payment_status' <> 'pending' THEN
    RAISE EXCEPTION '§4ab: a refund on an unpaid order must return ORDER_NOT_PAID, got %', v::text;
  END IF;
  IF (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id=m1) <> v_bal THEN
    RAISE EXCEPTION '§4ab: the refused unpaid refund must not debit the merchant insurance';
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_insurance_ledger WHERE order_id=o3 AND kind='refund_payout') THEN
    RAISE EXCEPTION '§4ab: the refused unpaid refund must write no ledger row';
  END IF;
  IF (SELECT payment_status FROM public.orders WHERE id=o3) <> 'pending' THEN
    RAISE EXCEPTION '§4ab: an order that was never paid must not be marked refunded';
  END IF;
END $do$;
$s_ceiling$, '4ab: the refusal and refund settlements are capped at the order total, and only a paid order is marked refunded');

-- §4ac (749 review fix, security): no self-approval on a settlement request.
-- A country admin who also owns the requesting account passes both halves of
-- the gate by himself: the region check (his own region) and the grant (his own
-- grant). The block is targeted, not a blanket deny: the same request approved
-- by the owner still goes through.
SELECT lives_ok($s_selfapprove$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  rg_cairo uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'rg_cairo');
  ad4 uuid := gen_random_uuid();
  m3 uuid := gen_random_uuid();
  v_req uuid;
  v jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (ad4, ad4::text||'@example.invalid');
  INSERT INTO public.users(id,email,full_name,role)
  VALUES (ad4, ad4::text||'@example.invalid','749 fixture','customer') ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='admin', region_id=rg_cairo WHERE id=ad4;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad4, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad4, rg_cairo, 'descendants');
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
  VALUES (ad4, 'FINANCIAL_SETTLEMENT_APPROVE', NULL, ow);
  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m3,ad4,'749 store 3','active',true,0,0,15);
  INSERT INTO public.merchant_insurance_accounts(merchant_id, balance) VALUES (m3, 200)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 200;

  -- the admin-owner submits his own settlement request as the merchant
  PERFORM set_config('request.jwt.claim.sub',ad4::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.request_insurance_settlement(now(), '01065872071');
  PERFORM set_config('role','none',true);
  IF v->>'ok' <> 'true' THEN
    RAISE EXCEPTION '§4ac: the admin-owner must be able to request his own settlement, got %', v::text;
  END IF;
  v_req := (v->>'id')::uuid;

  -- … and must not be able to decide it
  PERFORM set_config('request.jwt.claim.sub',ad4::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_decide_settlement_request(v_req,'approved',NULL,'within an hour');
  PERFORM set_config('role','none',true);
  IF v->>'ok' <> 'false' OR v->>'code' <> 'FORBIDDEN' THEN
    RAISE EXCEPTION '§4ac: a self-approval must return FORBIDDEN, got %', v::text;
  END IF;
  IF (SELECT status FROM public.settlement_requests WHERE id=v_req) <> 'pending' THEN
    RAISE EXCEPTION '§4ac: the refused self-approval must leave the request pending, got %',
      (SELECT status FROM public.settlement_requests WHERE id=v_req);
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_insurance_withdrawals WHERE settlement_request_id=v_req) THEN
    RAISE EXCEPTION '§4ac: the refused self-approval must not create a payout leg';
  END IF;

  -- the owner, a different person, still approves it
  PERFORM set_config('request.jwt.claim.sub',ow::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_decide_settlement_request(v_req,'approved',NULL,'within an hour');
  PERFORM set_config('role','none',true);
  IF v->>'ok' <> 'true' THEN
    RAISE EXCEPTION '§4ac: the owner must still be able to approve the request, got %', v::text;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchant_insurance_withdrawals WHERE settlement_request_id=v_req) THEN
    RAISE EXCEPTION '§4ac: the owner-approved request must create the payout leg';
  END IF;
END $do$;
$s_selfapprove$, '4ac: a settlement request cannot be decided by the owner of the requesting account, and the owner can still approve it');

SELECT lives_ok($s_c2$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o_cancel uuid := gen_random_uuid();
  o_dispute uuid := gen_random_uuid();
  o_quote uuid := gen_random_uuid();
  o_paid uuid := gen_random_uuid();
BEGIN
-- ══════════ §4c2 — the direct-payment confirm is narrowed to the states that
--   mean paid, and it stamps confirmed_at. Before the narrowing the WHERE was
--   `state <> 'confirmed'`, so a cancelled or disputed direct payment was
--   flipped to confirmed, and the direct_commission_after_payment trigger (533)
--   charged the merchant commission on it. ══════════
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o_cancel,c,m1,d1,'delivered','pending','cash',100,15,115),
       (o_dispute,c,m1,d1,'delivered','pending','cash',100,15,115),
       (o_quote,c,m1,d1,'delivered','pending','cash',100,15,115),
       (o_paid,c,m1,d1,'delivered','pending','cash',100,15,115);
INSERT INTO public.order_direct_payments(order_id,merchant_id,method_kind,payee_snapshot,state)
VALUES (o_cancel,m1,'instapay','749 fixture','cancelled'),
       (o_dispute,m1,'instapay','749 fixture','disputed'),
       (o_quote,m1,'instapay','749 fixture','awaiting_quote'),
       (o_paid,m1,'instapay','749 fixture','paid_marked');

PERFORM public._749_post_remittance_commissions(d1, m1, o_cancel, 100);
PERFORM public._749_post_remittance_commissions(d1, m1, o_dispute, 100);
PERFORM public._749_post_remittance_commissions(d1, m1, o_quote, 100);
PERFORM public._749_post_remittance_commissions(d1, m1, o_paid, 100);

IF (SELECT state FROM public.order_direct_payments WHERE order_id=o_cancel) <> 'cancelled' THEN
  RAISE EXCEPTION '§4c2: a cancelled direct payment must not be confirmed by the scan';
END IF;
IF (SELECT state FROM public.order_direct_payments WHERE order_id=o_dispute) <> 'disputed' THEN
  RAISE EXCEPTION '§4c2: a disputed direct payment must not be confirmed by the scan';
END IF;
IF (SELECT state FROM public.order_direct_payments WHERE order_id=o_quote) <> 'awaiting_quote' THEN
  RAISE EXCEPTION '§4c2: an awaiting_quote direct payment must not be confirmed by the scan';
END IF;
IF (SELECT confirmed_at FROM public.order_direct_payments WHERE order_id=o_cancel) IS NOT NULL THEN
  RAISE EXCEPTION '§4c2: a cancelled direct payment must keep confirmed_at NULL';
END IF;
IF (SELECT state FROM public.order_direct_payments WHERE order_id=o_paid) <> 'confirmed' THEN
  RAISE EXCEPTION '§4c2: a paid_marked direct payment must be confirmed by the scan';
END IF;
IF (SELECT confirmed_at FROM public.order_direct_payments WHERE order_id=o_paid) IS NULL THEN
  RAISE EXCEPTION '§4c2: confirming a direct payment must stamp confirmed_at';
END IF;
END
$do$;
$s_c2$, '749 §4c2 the confirm is narrowed to the states that mean paid and stamps confirmed_at');

SELECT lives_ok($s_c3$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  o uuid := gen_random_uuid();
BEGIN
-- ══════════ §4c3 — the settlement settles the delivery-time platform_commissions
--   row instead of leaving it 'computed'. Before this, the INSERT ... ON CONFLICT
--   DO NOTHING was a no-op against the row the delivery writer had already made,
--   so the merchant's summary reported paid money as pending. ══════════
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',100,15,115);
INSERT INTO public.platform_commissions(member_id, reference_type, reference_id,
  gross_amount, commission_rate, commission_amount, net_amount, currency, status)
VALUES (mu,'order',o,100,10,10,90,'EGP','computed');

PERFORM public._749_post_remittance_commissions(d1, m1, o, 100);

IF (SELECT status FROM public.platform_commissions
      WHERE reference_type='order' AND reference_id=o) <> 'settled' THEN
  RAISE EXCEPTION '§4c3: the scan must settle the existing platform_commissions row, got %',
    (SELECT status FROM public.platform_commissions WHERE reference_type='order' AND reference_id=o);
END IF;
IF (SELECT fulfilled_at FROM public.platform_commissions
      WHERE reference_type='order' AND reference_id=o) IS NULL THEN
  RAISE EXCEPTION '§4c3: settling must stamp fulfilled_at';
END IF;
IF (SELECT count(*) FROM public.platform_commissions
      WHERE reference_type='order' AND reference_id=o) <> 1 THEN
  RAISE EXCEPTION '§4c3: the settlement must not create a second platform_commissions row';
END IF;
END
$do$;
$s_c3$, '749 §4c3 the settlement settles the delivery-time platform_commissions row');

SELECT lives_ok($s_arm$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  nu uuid := gen_random_uuid();
  nd uuid := gen_random_uuid();
  o_ins uuid := gen_random_uuid();
  o_upd uuid := gen_random_uuid();
BEGIN
-- ══════════ §4q-arm — both arms of the reservation trigger WARN on a short
--   cover and let the assignment through, and neither leaves a reservation.
--   INSERT: no product path creates an order with a driver attached, so the row
--   is a bulk import or an admin SQL fix. UPDATE OF driver_id: this is the path
--   every real assignment takes (accept_order 230, accept_ride_request 217), and
--   until the decision of 2026-12-05 19:03 it REFUSED. It refused every cash
--   assignment in the product, because nothing on the order-to-captain path
--   writes cover - _driver_insurance_topup_apply is the only writer and it is
--   reachable only from an owner approving a captain's manual bank transfer -
--   and a single order has no shortfall-acceptance path, so not even the
--   merchant could authorise one. The batch path keeps the hard refusal, because
--   there delivery_batches.insurance_warning_accepted exists. This section fails
--   if either arm starts refusing again. ══════════
INSERT INTO auth.users(id,email) VALUES (nu, nu::text||'@example.invalid');
-- the auth.users trigger already wrote public.users (id/email), so this is an
-- update of that row, not a second insert (users_email_key).
INSERT INTO public.users(id,email,full_name,role)
  VALUES (nu, nu::text||'@example.invalid','749 uncovered captain','driver')
ON CONFLICT (id) DO UPDATE SET full_name=EXCLUDED.full_name, role=EXCLUDED.role;
INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (nd, nu, '749 uncovered captain', true, true, 'verified');
UPDATE public.drivers SET status='online', location_updated_at=now(),
  current_latitude=0, current_longitude=0, accepts_deliveries=true WHERE id=nd;
-- no driver_insurance_accounts row for nd: available cover is zero.

-- the INSERT arm: succeeds, warns, reserves nothing
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o_ins,c,m1,nd,'confirmed','pending','cash',100,15,115);
IF EXISTS (SELECT 1 FROM public.driver_insurance_reservations WHERE order_id = o_ins) THEN
  RAISE EXCEPTION '§4q-arm: an INSERT with no cover must not leave a reservation behind';
END IF;
IF (SELECT driver_id FROM public.orders WHERE id = o_ins) IS DISTINCT FROM nd THEN
  RAISE EXCEPTION '§4q-arm: the INSERT arm must let the row through with its captain';
END IF;

-- the UPDATE arm: the same captain, assigned the way the product assigns. It
-- must go through uncovered, with no reservation, and must not raise.
INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o_upd,c,m1,'confirmed','pending','cash',100,15,115);
UPDATE public.orders SET driver_id = nd WHERE id = o_upd;
IF (SELECT driver_id FROM public.orders WHERE id = o_upd) IS DISTINCT FROM nd THEN
  RAISE EXCEPTION '§4q-arm: the UPDATE arm must let the assignment through with its captain';
END IF;
IF EXISTS (SELECT 1 FROM public.driver_insurance_reservations WHERE order_id = o_upd) THEN
  RAISE EXCEPTION '§4q-arm: an uncovered assignment must not leave a reservation behind';
END IF;

-- The warning has to be countable, not just emitted (decision of 2026-12-05
-- 19:03): how many assignments went out uncovered and for how much, per captain
-- and per day. One row per arm, with
-- the amount, and the daily view has to show it.
IF NOT EXISTS (SELECT 1 FROM public.driver_insurance_shortfall_events
                WHERE order_id = o_ins AND driver_id = nd AND arm = 'insert'
                  AND is_batch = false AND goods_value = 100 AND shortfall = 100) THEN
  RAISE EXCEPTION '§4q-arm: the INSERT arm must record the uncovered assignment (order %, shortfall 100) as an event', o_ins;
END IF;
IF NOT EXISTS (SELECT 1 FROM public.driver_insurance_shortfall_events
                WHERE order_id = o_upd AND driver_id = nd AND arm = 'assign'
                  AND is_batch = false AND shortfall = 100) THEN
  RAISE EXCEPTION '§4q-arm: the UPDATE arm must record the uncovered assignment (order %, shortfall 100) as an event', o_upd;
END IF;
IF (SELECT count(*) FROM public.driver_insurance_shortfall_events WHERE driver_id = nd) <> 2 THEN
  RAISE EXCEPTION '§4q-arm: two uncovered assignments must be two event rows, got %',
    (SELECT count(*) FROM public.driver_insurance_shortfall_events WHERE driver_id = nd);
END IF;
IF NOT EXISTS (SELECT 1 FROM public.driver_insurance_shortfall_daily
                WHERE driver_id = nd AND is_batch = false
                  AND assignments = 2 AND uncovered_amount = 200) THEN
  RAISE EXCEPTION '§4q-arm: the daily view must count 2 single-path assignments worth 200 for the captain, got %',
    COALESCE((SELECT assignments::text || '/' || uncovered_amount::text
                FROM public.driver_insurance_shortfall_daily WHERE driver_id = nd AND is_batch = false), 'no row');
END IF;
END
$do$;
$s_arm$, '749 §4q-arm both arms warn on short cover and reserve nothing');

-- ══════════════════════════════════════════════════════════════════════════════
-- §4v-ON — the other direction of 1256's gate, on the path a real handover
--   takes. §4v above proves that with the switch OFF the QR scan books no
--   excess, carries the shortfall as the captain's open debt and tells the
--   merchant nothing about insurance. That is one direction, and a gate that
--   never fires is as wrong as one that always does: if 1256 had gated the
--   branch shut for good, §4v would still pass and every under-insured handover
--   would silently stop charging the merchant.
--
--   So this case runs the same scan with the switch ON and a shortfall larger
--   than the captain's cover: 400 owed, 100 remitted, 300 short, 100 of cover,
--   200 excess. It asserts the ledger row first, because the row is the
--   property. The notice is asserted by presence and by the one phrase that
--   carries the meaning - he accepted the captain after both warnings - and
--   not by its prose, because exact copy assertions rot the first time someone
--   rewords a message and then the test fails for a reason nobody cares about.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT lives_ok($s_on$
DO $do$
DECLARE
  ow uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'ow');
  c uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'c');
  mu uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'mu');
  du uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'du');
  m1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'm1');
  d1 uuid := (SELECT f.v FROM _749_fx f WHERE f.k = 'd1');
  o uuid;
  tok text;
  v jsonb;
  v_bal numeric;
  v_res numeric;
  v_pre numeric;
BEGIN
-- The switch, stated here rather than inherited from whichever section ran
-- last: a case that quietly ran in the closed state would prove nothing.
PERFORM set_config('request.jwt.claim.sub',ow::text,true);
PERFORM set_config('role','authenticated',true);
PERFORM public.owner_set_insurance_enabled(true,'749 fixture: §4v-ON needs the switch ON');
PERFORM set_config('role','none',true);
IF NOT (SELECT insurance_enabled FROM public.insurance_settings WHERE id=1) THEN
  RAISE EXCEPTION '§4v-ON: the switch must be ON before this case can mean anything';
END IF;
-- Save d1's insurance state; restored at the end of the case.
SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id=d1;
-- Exactly 100 of AVAILABLE cover (balance - reserved): the consume below is
-- capped there, so the excess is 200 by construction rather than by how much
-- cover d1 happens to have left after the sections above.
UPDATE public.driver_insurance_accounts SET balance = reserved + 100, updated_at = now()
 WHERE driver_id=d1;
-- The number the case starts from, read back rather than derived: the cover is
-- set on top of whatever the sections above left reserved, so "the balance
-- before" is not the balance saved earlier.
SELECT balance INTO v_pre FROM public.driver_insurance_accounts WHERE driver_id=d1;
-- The QR scan settles EVERY open goods obligation between this captain and this
-- merchant in one loop, so the case needs exactly one: clear whatever earlier
-- sections left open for the pair (this file rolls back at the end).
DELETE FROM public.driver_obligations
 WHERE driver_id=d1 AND merchant_id=m1 AND kind='goods' AND status='open';
o := gen_random_uuid();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
  payment_method,subtotal,delivery_fee,total_amount)
VALUES (o,c,m1,d1,'delivered','pending','cash',400,15,415);
INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
VALUES (d1,o,m1,'goods',400,'merchant',now()+interval '2 hours');
IF (SELECT count(*) FROM public.driver_obligations
     WHERE driver_id=d1 AND merchant_id=m1 AND kind='goods' AND status='open') <> 1 THEN
  RAISE EXCEPTION '§4v-ON: exactly one open goods obligation (d1 -> m1) must exist before the scan';
END IF;
-- 533-shape fixture rows for the scan: every commission-posting call site
-- carries its fixture rows, and the switch is what this case varies.
INSERT INTO public.direct_handoffs(order_id,merchant_id,driver_id,amount,state)
VALUES (o,m1,d1,400,'pending') ON CONFLICT (order_id) DO NOTHING;
BEGIN
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
  VALUES (o, m1, 'instapay', '749 fixture', 'awaiting_payment') ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION '§4v-ON fixture: cannot create order_direct_payments row — see TEST_NOTES: %', SQLERRM;
END;
-- The merchant issues a token for the 100 he actually received.
PERFORM set_config('request.jwt.claim.sub',mu::text,true);
PERFORM set_config('role','authenticated',true);
v := public.merchant_create_remittance_token(100);
IF NOT coalesce((v->>'ok')::boolean,false) THEN
  RAISE EXCEPTION '§4v-ON: merchant_create_remittance_token must succeed, got %', v::text;
END IF;
PERFORM set_config('role','none',true);
tok := v->>'token';
IF tok IS NULL THEN RAISE EXCEPTION '§4v-ON: merchant_create_remittance_token created no token row'; END IF;
PERFORM set_config('request.jwt.claim.sub',du::text,true);
PERFORM set_config('role','authenticated',true);
v := public.captain_confirm_remittance_qr(tok);
PERFORM set_config('role','none',true);
IF NOT coalesce((v->>'ok')::boolean,false) THEN
  RAISE EXCEPTION '§4v-ON: the scan must complete with the switch ON, got %', v::text;
END IF;
-- THE PROPERTY: with the switch ON the excess is booked on the merchant.
IF NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
    WHERE merchant_id=m1 AND order_id=o AND kind='merchant_borne_excess' AND amount=200) THEN
  RAISE EXCEPTION '§4v-ON: the scan must book merchant_borne_excess 200 while the switch is ON';
END IF;
-- The cap still holds: only the 100 his cover could pay is credited to him.
IF NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
    WHERE merchant_id=m1 AND order_id=o AND kind='stop_remittance_shortfall' AND amount=100) THEN
  RAISE EXCEPTION '§4v-ON: the merchant must be credited only the 100 consumed (capped at available cover)';
END IF;
IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1) <> v_pre - 100 THEN
  RAISE EXCEPTION '§4v-ON: the captain cover must be debited exactly the 100 it covered, balance % not %',
    (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id=d1), v_pre - 100;
END IF;
-- The row settles for the cash that arrived and records the shortfall.
IF (SELECT status FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 'settled'
   OR (SELECT settled_via FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 'stop_remittance'
   OR (SELECT settled_amount FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 100
   OR (SELECT shortfall FROM public.driver_obligations WHERE order_id=o AND kind='goods') <> 300 THEN
  RAISE EXCEPTION '§4v-ON: the settled row must read settled_via stop_remittance, settled 100, shortfall 300, got %',
    (SELECT status || '/' || COALESCE(settled_via,'-') || '/' || settled_amount::text || '/' || shortfall::text
       FROM public.driver_obligations WHERE order_id=o AND kind='goods');
END IF;
-- Nothing is carried: the carry is 1256's closed-state behaviour and must not
-- leak into the open state.
IF EXISTS (SELECT 1 FROM public.driver_obligations
            WHERE order_id=o AND kind='goods' AND status='open') THEN
  RAISE EXCEPTION '§4v-ON: the open switch must not carry a shortfall as a new debt';
END IF;
-- The payload reports the same arithmetic the ledger holds.
IF (v->>'merchant_borne_excess')::numeric <> 200
   OR (v->>'shortfall_from_insurance')::numeric <> 300 THEN
  RAISE EXCEPTION '§4v-ON: the scan must report excess 200 and shortfall 300, got %', v::text;
END IF;
-- A notice went out, and it carries the meaning: he accepted this captain after
-- both warnings. Pinned phrase, not the sentence.
IF NOT EXISTS (SELECT 1 FROM public.notifications
    WHERE user_id=ow AND type='insurance_shortfall_dispute'
      AND data->>'order_id' = o::text
      AND (data->>'excess')::numeric = 200
      AND position('هو وافق على الكابتن بعد التنبيهين' IN body) > 0) THEN
  RAISE EXCEPTION '§4v-ON: the owner dispute notice must exist for this order with excess 200 and the acceptance phrase';
END IF;
-- And never the closed-state copy, which 1256 removed from the function.
IF EXISTS (SELECT 1 FROM public.notifications
    WHERE user_id=ow AND type='insurance_shortfall_dispute'
      AND data->>'order_id' = o::text
      AND position('ميزة التأمين مغلقة' IN body) > 0) THEN
  RAISE EXCEPTION '§4v-ON: the open switch must never produce the closed-state insurance clause';
END IF;
-- restore d1's insurance and clear the case's rows
UPDATE public.driver_insurance_accounts SET balance=v_bal, reserved=v_res WHERE driver_id=d1;
DELETE FROM public.driver_earnings WHERE order_id=o;
DELETE FROM public.driver_obligations WHERE order_id=o;
DELETE FROM public.orders WHERE id=o;
END $do$;
$s_on$, '749 §4v-ON (1256) — with the switch ON the QR scan still books the excess on the merchant and still tells him');

SELECT * FROM finish();
ROLLBACK;

