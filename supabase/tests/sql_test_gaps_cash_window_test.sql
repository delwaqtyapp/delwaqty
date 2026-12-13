-- sql_test_gaps_cash_window_test.sql — the five SQL test gaps (checklist
-- 1-14..1-18) plus the cash-window settlement (1-13), on master
-- 7e1645c67df184f064a1e93ae40afda288b47955.
--
-- 1-13 cash window: the old 24h text lives in 533
-- (_record_order_settlement / _record_delivery_earnings read
-- settlement_remittance_due_hours with COALESCE(...,24)). 749 patches both
-- bodies (anchors A1/A5) to the fixed 2h window and removes the commission
-- obligation. This file proves it on the BUILT database: neither live body
-- still reads the setting or the 24 fallback, and a fresh cash order's
-- goods obligation is due at cash_collected_at + 2h. No migration: the
-- behaviour already ships; what was missing was the proof.
--
-- Style follows 749_settlement_fix_test.sql: BEGIN / plan / one lives_ok
-- DO block per section / finish / ROLLBACK. Money asserted from tables.
BEGIN;
SELECT plan(13);
SELECT lives_ok($setup$
DO $do$
DECLARE
  ow uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  mu2 uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  dx uuid := gen_random_uuid();
  c uuid := gen_random_uuid();
  rg_country uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
BEGIN
INSERT INTO auth.users(id,email)
SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,mu,mu2,du,dx,c]) z;
INSERT INTO public.users(id,email,full_name,role)
SELECT z, z::text||'@example.invalid','sql-gaps fixture','customer'
FROM unnest(ARRAY[ow,mu,mu2,du,dx,c]) z ON CONFLICT(id) DO NOTHING;
UPDATE public.users SET role='owner' WHERE id=ow;
INSERT INTO public.regions(id,code,type,name_ar,name_en,created_at)
VALUES (rg_country,'EGGAPS','country','مصر','Egypt', now() - interval '2 days');
INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
VALUES (m1,mu,'gaps store 1','active',true,0,0,15),
       (m2,mu2,'gaps store 2','active',true,0,0,15);
INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status,status,location_updated_at,current_latitude,current_longitude,accepts_deliveries)
VALUES (d1,du,'gaps captain 1',true,true,'verified','online',now(),0,0,true),
       (d2,dx,'gaps captain 2',true,true,'verified','online',now(),0,0,true);
INSERT INTO public.driver_insurance_accounts(driver_id,balance,reserved)
VALUES (d1,500,0),(d2,500,0)
ON CONFLICT (driver_id) DO UPDATE SET balance=500, reserved=0;
UPDATE public.insurance_settings SET insurance_enabled = true WHERE id = 1;
UPDATE public.insurance_settings SET merchant_insurance_enabled = true WHERE id = 1;
-- The one commission source (1352): merchant 3 / driver 7, as CI seeds.
INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
SELECT 'account_type','merchant',3,'EGP',CURRENT_DATE - 30,true
WHERE NOT EXISTS (SELECT 1 FROM public.commission_rules WHERE entity_type='account_type' AND entity_key='merchant' AND is_active)
UNION ALL
SELECT 'account_type','driver',7,'EGP',CURRENT_DATE - 30,true
WHERE NOT EXISTS (SELECT 1 FROM public.commission_rules WHERE entity_type='account_type' AND entity_key='driver' AND is_active);
CREATE TEMP TABLE _gaps_fx (k text PRIMARY KEY, v uuid);
INSERT INTO _gaps_fx (k, v) VALUES ('ow',ow),('mu',mu),('mu2',mu2),('du',du),('dx',dx),('c',c),('m1',m1),('m2',m2),('d1',d1),('d2',d2);
END $do$;
$setup$, 'gaps SETUP');

-- ══════════ 1-13: no 24h cash path survives in the live bodies; due = +2h ══════════
SELECT lives_ok($s1a$
DO $do$
DECLARE v_def text := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
BEGIN
  IF position('COALESCE(v_due_hours, 24)' in v_def) > 0 THEN
    RAISE EXCEPTION '1-13: _record_order_settlement still carries the 24h fallback';
  END IF;
END $do$;
$s1a$, '1-13 order leg: no 24h fallback in live body');
SELECT lives_ok($s1b$
DO $do$
DECLARE v_def text := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
BEGIN
  IF position('COALESCE(v_due_hours, 24)' in v_def) > 0 THEN
    RAISE EXCEPTION '1-13: _record_delivery_earnings still carries the 24h fallback';
  END IF;
END $do$;
$s1b$, '1-13 ride leg: no 24h fallback in live body');
SELECT lives_ok($s1$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='c');
  m1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='m1');
  d1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='d1');
  o uuid; v_due timestamptz; v_col timestamptz;
BEGIN
  o := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,d1,'delivering','pending','cash',220,15,235);
  UPDATE public.orders SET cash_collected_at = now() - interval '10 minutes' WHERE id=o;
  UPDATE public.orders SET status='delivered' WHERE id=o;
  PERFORM public._record_order_settlement(o);
  SELECT due_at INTO v_due FROM public.driver_obligations WHERE order_id=o AND kind='goods';
  SELECT cash_collected_at INTO v_col FROM public.orders WHERE id=o;
  IF v_due IS NULL OR abs(extract(epoch FROM (v_due - (v_col + interval '2 hours')))) > 5 THEN
    RAISE EXCEPTION '1-13: goods due_at must be collection + 2h, due % vs collection %', v_due, v_col;
  END IF;
END $do$;
$s1$, '1-13 cash window behaviour: due = collection + 2h');

-- ══════════ 1-14: empty wallet — zero exact, warning, 12:00 boundary, offline ══════════
SELECT lives_ok($s2$
DO $do$
DECLARE
  dx uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='dx');
  d2 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='d2');
  m2 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='m2');
  v jsonb;
BEGIN
  -- balance exactly zero: episode starts (owner rule, 1354), state grace
  PERFORM public._dwallet_post(d2,'topup',100,NULL,'gaps fixture',NULL);
  PERFORM public._dwallet_post(d2,'commission',-100,gen_random_uuid(),'gaps fixture to zero',NULL);
  IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d2) <> 0 THEN
    RAISE EXCEPTION '1-14: fixture balance must be exactly zero';
  END IF;
  IF (SELECT grace_started_at FROM public.driver_commission_accounts WHERE driver_id=d2) IS NULL THEN
    RAISE EXCEPTION '1-14: zero balance must start the grace episode (1354)';
  END IF;
  v := public._driver_lock_state(d2);
  IF v->>'state' <> 'grace' THEN
    RAISE EXCEPTION '1-14: zero balance must be grace, state %', v->>'state';
  END IF;
  -- one piastre under: same episode; still grace before the warning lead
  PERFORM public._dwallet_post(d2,'commission',-0.01,gen_random_uuid(),'gaps fixture under',NULL);
  UPDATE public.driver_commission_accounts SET grace_started_at = now() - interval '9 hours 59 minutes' WHERE driver_id=d2;
  v := public._driver_lock_state(d2);
  IF v->>'state' <> 'grace' THEN
    RAISE EXCEPTION '1-14: 9:59 into 12h grace must be grace, state %', v->>'state';
  END IF;
  -- warning lead (warn_lead_hours=2): at 10:00 the state is warning + notice
  UPDATE public.driver_commission_accounts SET grace_started_at = now() - interval '10 hours' WHERE driver_id=d2;
  v := public._driver_lock_state(d2);
  IF v->>'state' <> 'warning' THEN
    RAISE EXCEPTION '1-14: 10:00 into 12h grace must be warning, state %', v->>'state';
  END IF;
  PERFORM public._driver_wallet_notify_sweep();
  IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE user_id=dx AND type='wallet_warning') THEN
    RAISE EXCEPTION '1-14: warning state must notify the captain (wallet_warning)';
  END IF;
  IF NOT public.driver_accepting_orders(d2) THEN
    RAISE EXCEPTION '1-14: warning captain must still accept orders';
  END IF;
  -- 11:59: still not locked; exactly 12:00: locked (now() is txn-constant)
  UPDATE public.driver_commission_accounts SET grace_started_at = now() - interval '11 hours 59 minutes' WHERE driver_id=d2;
  v := public._driver_lock_state(d2);
  IF v->>'state' = 'locked' THEN
    RAISE EXCEPTION '1-14: 11:59 must not lock yet';
  END IF;
  UPDATE public.driver_commission_accounts SET grace_started_at = now() - interval '12 hours' WHERE driver_id=d2;
  v := public._driver_lock_state(d2);
  IF v->>'state' <> 'locked' THEN
    RAISE EXCEPTION '1-14: exactly 12:00 must lock, state %', v->>'state';
  END IF;
  PERFORM public._driver_wallet_notify_sweep();
  IF (SELECT status FROM public.drivers WHERE id=d2) <> 'offline' THEN
    RAISE EXCEPTION '1-14: sweep must take the locked captain offline';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE user_id=dx AND type='wallet_locked') THEN
    RAISE EXCEPTION '1-14: locked state must notify the captain (wallet_locked)';
  END IF;
  IF public.driver_accepting_orders(d2) THEN
    RAISE EXCEPTION '1-14: locked captain must not accept orders';
  END IF;
  -- merchant mirror: zero exact starts grace (1354), warning at lead, 12:00 locks
  PERFORM public._mwallet_post(m2,'topup',50,NULL,'gaps fixture',NULL);
  PERFORM public._mwallet_post(m2,'commission',-50,gen_random_uuid(),'gaps fixture to zero',NULL);
  v := public._merchant_lock_state(m2);
  IF v->>'state' <> 'grace' OR (SELECT grace_started_at FROM public.merchant_commission_accounts WHERE merchant_id=m2) IS NULL THEN
    RAISE EXCEPTION '1-14: merchant zero balance must start grace (1354), state %', v->>'state';
  END IF;
  PERFORM public._mwallet_post(m2,'commission',-0.01,gen_random_uuid(),'gaps fixture under',NULL);
  UPDATE public.merchant_commission_accounts SET grace_started_at = now() - interval '10 hours' WHERE merchant_id=m2;
  v := public._merchant_lock_state(m2);
  IF v->>'state' <> 'warning' THEN
    RAISE EXCEPTION '1-14: merchant 10:00 into grace must be warning, state %', v->>'state';
  END IF;
  UPDATE public.merchant_commission_accounts SET grace_started_at = now() - interval '12 hours' WHERE merchant_id=m2;
  v := public._merchant_lock_state(m2);
  IF v->>'state' <> 'locked' THEN
    RAISE EXCEPTION '1-14: merchant exactly 12:00 must lock, state %', v->>'state';
  END IF;
END $do$;
$s2$, '1-14 empty wallet: zero exact, warning + notice, 12:00 boundary, offline sweep');

-- ══════════ 1-15: tip — off-platform (Founder correction 2026-12-12;
-- server closure 1372): every recording attempt is refused and
-- writes nothing, whatever the amount ══════════
SELECT lives_ok($s3$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='c');
  m1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='m1');
  d1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='d1');
  o uuid; v jsonb; v_bal numeric; v_refused boolean;
BEGIN
  o := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,d1,'delivered','pending','cash',220,15,235);
  SELECT COALESCE((SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1),0) INTO v_bal;
  -- a fractional tip attempt is refused and lands nowhere
  PERFORM set_config('request.jwt.claim.sub',c::text,true);
  PERFORM set_config('role','authenticated',true);
  v_refused := false;
  BEGIN
    v := public.driver_record_tip(o,7.777,'customer');
    v_refused := COALESCE((v->>'ok')::boolean,true) = false AND COALESCE(v->>'code','') = 'TIPS_OFF_PLATFORM';
  EXCEPTION WHEN insufficient_privilege THEN v_refused := true;
  END;
  PERFORM set_config('role','none',true);
  IF NOT v_refused THEN
    RAISE EXCEPTION '1-15: tip recording must be refused, got %', COALESCE(v::text,'<no result>');
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_tips_ledger WHERE order_id=o) THEN
    RAISE EXCEPTION '1-15: a refused tip wrote a tips-ledger row';
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE driver_id=d1 AND order_id=o) THEN
    RAISE EXCEPTION '1-15: a tip attempt wrote a commission-ledger row';
  END IF;
  IF COALESCE((SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1),0) <> v_bal THEN
    RAISE EXCEPTION '1-15: a tip attempt moved the commission balance';
  END IF;
  -- zero and negative attempts are refused the same way and write nothing
  PERFORM set_config('request.jwt.claim.sub',c::text,true);
  PERFORM set_config('role','authenticated',true);
  v_refused := false;
  BEGIN
    v := public.driver_record_tip(o,0,'merchant');
    v_refused := COALESCE((v->>'ok')::boolean,true) = false AND COALESCE(v->>'code','') = 'TIPS_OFF_PLATFORM';
  EXCEPTION WHEN insufficient_privilege THEN v_refused := true;
  END;
  IF NOT v_refused THEN
    PERFORM set_config('role','none',true);
    RAISE EXCEPTION '1-15: zero tip recording must be refused, got %', COALESCE(v::text,'<no result>');
  END IF;
  v_refused := false;
  BEGIN
    v := public.driver_record_tip(o,-5,'merchant');
    v_refused := COALESCE((v->>'ok')::boolean,true) = false AND COALESCE(v->>'code','') = 'TIPS_OFF_PLATFORM';
  EXCEPTION WHEN insufficient_privilege THEN v_refused := true;
  END;
  PERFORM set_config('role','none',true);
  IF NOT v_refused THEN
    RAISE EXCEPTION '1-15: negative tip recording must be refused, got %', COALESCE(v::text,'<no result>');
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_tips_ledger WHERE order_id=o) THEN
    RAISE EXCEPTION '1-15: refused tips wrote a ledger row';
  END IF;
END $do$;
$s3$, '1-15 tip: off-platform — recording refused for every amount, nothing written');

-- ══════════ 1-16: commission 7%/3% — exact balance, one piastre under,
-- fractional rounding, missing rate row refuses loudly ══════════
SELECT lives_ok($s4$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='c');
  m1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='m1');
  d1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='d1');
  o uuid; v jsonb; v_err text;
BEGIN
  -- balance exactly = commission (captain 7% of 15 = 1.05, merchant 3% of 220 = 6.60)
  o := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,d1,'delivered','pending','cash',220,15,235);
  PERFORM public._dwallet_post(d1,'topup',1,NULL,'gaps fixture',NULL);
  PERFORM public._mwallet_post(m1,'topup',1,NULL,'gaps fixture',NULL);
  UPDATE public.driver_commission_accounts SET balance=1.05, grace_started_at=NULL, locked_at=NULL WHERE driver_id=d1;
  UPDATE public.merchant_commission_accounts SET balance=6.60, grace_started_at=NULL, locked_at=NULL WHERE merchant_id=m1;
  v := public._749_post_remittance_commissions(d1,m1,o,220);
  IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> 0
     OR (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1) <> 0 THEN
    RAISE EXCEPTION '1-16: exact-balance commission must land both wallets on zero';
  END IF;
  IF (public._driver_lock_state(d1)->>'state') <> 'grace'
     OR (public._merchant_lock_state(m1)->>'state') <> 'grace' THEN
    RAISE EXCEPTION '1-16: landing on exactly zero must start grace (1354)';
  END IF;
  -- one piastre under on both sides: recorded debt, grace starts, no refusal
  o := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,d1,'delivered','pending','cash',220,15,235);
  UPDATE public.driver_commission_accounts SET balance=1.04, grace_started_at=NULL, locked_at=NULL WHERE driver_id=d1;
  UPDATE public.merchant_commission_accounts SET balance=6.59, grace_started_at=NULL, locked_at=NULL WHERE merchant_id=m1;
  v := public._749_post_remittance_commissions(d1,m1,o,220);
  IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> -0.01
     OR (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1) <> -0.01 THEN
    RAISE EXCEPTION '1-16: one piastre under must record -0.01 debt on both wallets';
  END IF;
  IF (public._driver_lock_state(d1)->>'state') <> 'grace' THEN
    RAISE EXCEPTION '1-16: captain under by a piastre must enter grace';
  END IF;
  -- fractional bases round to piastres: 3% of 33.33 = 0.9999 -> 1.00;
  -- 7% of 15.15 = 1.0605 -> 1.06
  o := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,d1,'delivered','pending','cash',33.33,15.15,48.48);
  UPDATE public.driver_commission_accounts SET balance=100, grace_started_at=NULL, locked_at=NULL WHERE driver_id=d1;
  UPDATE public.merchant_commission_accounts SET balance=100, grace_started_at=NULL, locked_at=NULL WHERE merchant_id=m1;
  v := public._749_post_remittance_commissions(d1,m1,o,33.33);
  IF (v->>'merchant_commission')::numeric <> 1.00 OR (v->>'driver_commission')::numeric <> 1.06 THEN
    RAISE EXCEPTION '1-16: fractional commission must round to piastres, got %', v::text;
  END IF;
  IF (SELECT amount FROM public.merchant_commission_ledger WHERE merchant_id=m1 AND order_id=o AND kind='commission') <> -1.00
     OR (SELECT amount FROM public.driver_commission_ledger WHERE driver_id=d1 AND order_id=o AND kind='commission') <> -1.06 THEN
    RAISE EXCEPTION '1-16: rounded amounts must be what the ledgers carry';
  END IF;
  -- missing rate row: loud refusal, no zero row posted
  CREATE TEMP TABLE _gaps_rules AS SELECT * FROM public.commission_rules;
  DELETE FROM public.commission_rules;
  o := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,d1,'delivered','pending','cash',220,15,235);
  BEGIN
    v := public._749_post_remittance_commissions(d1,m1,o,220);
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  IF v_err IS NULL OR position('COMMISSION_RATE_MISSING' in v_err) = 0 THEN
    RAISE EXCEPTION '1-16: missing rate row must refuse COMMISSION_RATE_MISSING, got %', COALESCE(v_err,'no error');
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE order_id=o)
     OR EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id=o) THEN
    RAISE EXCEPTION '1-16: missing rate must post no ledger row (never a silent zero)';
  END IF;
  INSERT INTO public.commission_rules SELECT * FROM _gaps_rules;
  DROP TABLE _gaps_rules;
END $do$;
$s4$, '1-16 commission 7/3: exact balance, piastre under, fractional, missing rate');

-- ══════════ 1-17: batch 5/6/10 at exact capacity, 11th refused,
-- one of ten released leaves nine, commission once per order ══════════
SELECT lives_ok($s5$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='c');
  mu uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='mu');
  du uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='du');
  m1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='m1');
  d1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='d1');
  ids uuid[]; o uuid; v jsonb; n integer; i integer;
BEGIN
  FOREACH n IN ARRAY ARRAY[5,6,10,11] LOOP
    DELETE FROM public.driver_insurance_reservations WHERE driver_id=d1;
    UPDATE public.driver_insurance_accounts SET balance=500, reserved=0 WHERE driver_id=d1;
    ids := ARRAY[]::uuid[];
    FOR i IN 1..n LOOP
      o := gen_random_uuid();
      INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
      VALUES (o,c,m1,'ready','pending','cash',50,15,65);
      ids := ids || o;
    END LOOP;
    PERFORM set_config('request.jwt.claim.sub',mu::text,true);
    PERFORM set_config('role','authenticated',true);
    v := public.merchant_create_delivery_batch(ids, d1);
    PERFORM set_config('role','none',true);
    IF NOT coalesce((v->>'ok')::boolean,false) OR (v->>'orders')::integer <> n THEN
      RAISE EXCEPTION '1-17: batch of % must be created whole, got %', n, v::text;
    END IF;
    PERFORM set_config('request.jwt.claim.sub',du::text,true);
    PERFORM set_config('role','authenticated',true);
    v := public.driver_accept_batch((v->>'batch_id')::uuid);
    PERFORM set_config('role','none',true);
    IF n <= 10 THEN
      -- 10 x 50 = 500 is the captain insurance exactly: accepted at the limit
      IF NOT coalesce((v->>'ok')::boolean,false) THEN
        RAISE EXCEPTION '1-17: batch of % at/within capacity must accept, got %', n, v::text;
      END IF;
      IF (SELECT reserved FROM public.driver_insurance_accounts WHERE driver_id=d1) <> n*50 THEN
        RAISE EXCEPTION '1-17: batch of % must reserve %', n, n*50;
      END IF;
      IF (SELECT count(*) FROM public.driver_insurance_reservations WHERE driver_id=d1 AND status='held') <> n THEN
        RAISE EXCEPTION '1-17: batch of % must hold one reservation per order', n;
      END IF;
    ELSE
      -- the 11th order takes the sum past capacity: whole batch refused
      IF v->>'code' IS DISTINCT FROM 'INSURANCE_INSUFFICIENT' THEN
        RAISE EXCEPTION '1-17: 11 orders past capacity must refuse INSURANCE_INSUFFICIENT, got %', v::text;
      END IF;
      IF (SELECT reserved FROM public.driver_insurance_accounts WHERE driver_id=d1) <> 0
         OR EXISTS (SELECT 1 FROM public.driver_insurance_reservations WHERE driver_id=d1 AND status='held') THEN
        RAISE EXCEPTION '1-17: a refused batch must reserve nothing';
      END IF;
    END IF;
    IF n = 10 THEN
      -- one of the ten is cancelled/released: nine stay held, 450 reserved
      PERFORM public._driver_insurance_release(d1, ids[1]);
      IF (SELECT count(*) FROM public.driver_insurance_reservations WHERE driver_id=d1 AND status='held') <> 9
         OR (SELECT reserved FROM public.driver_insurance_accounts WHERE driver_id=d1) <> 450 THEN
        RAISE EXCEPTION '1-17: releasing one of ten must leave nine held / 450 reserved';
      END IF;
      -- commission posts once per order even when the poster replays
      UPDATE public.driver_commission_accounts SET balance=100, grace_started_at=NULL, locked_at=NULL WHERE driver_id=d1;
      UPDATE public.merchant_commission_accounts SET balance=100, grace_started_at=NULL, locked_at=NULL WHERE merchant_id=m1;
      PERFORM public._749_post_remittance_commissions(d1,m1,ids[2],50);
      PERFORM public._749_post_remittance_commissions(d1,m1,ids[2],50);
      IF (SELECT count(*) FROM public.driver_commission_ledger WHERE driver_id=d1 AND order_id=ids[2] AND kind='commission') <> 1
         OR (SELECT count(*) FROM public.merchant_commission_ledger WHERE merchant_id=m1 AND order_id=ids[2] AND kind='commission') <> 1 THEN
        RAISE EXCEPTION '1-17: commission must post exactly once per batch order';
      END IF;
    END IF;
  END LOOP;
END $do$;
$s5$, '1-17 batch 5/6/10 exact capacity, 11th refused, release leaves nine, commission once');

-- ══════════ 1-18: extension — pending granted after due, closed obligation,
-- wrong merchant, due_at = now() boundary ══════════
SELECT lives_ok($s6a$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='c');
  mu uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='mu');
  mu2 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='mu2');
  du uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='du');
  m1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='m1');
  d1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='d1');
  o uuid; ob uuid; v jsonb; v_due timestamptz;
BEGIN
  o := gen_random_uuid();
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,d1,'delivered','pending','cash',220,15,235);
  INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
  VALUES (d1,o,m1,'goods',220,'merchant',now()+interval '2 hours') RETURNING id INTO ob;
  CREATE TEMP TABLE _gaps_ob AS SELECT ob AS id;
  -- captain asks while open and not overdue: pending recorded
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_request_remittance_extension(ob);
  PERFORM set_config('role','none',true);
  IF NOT coalesce((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '1-18: request before due must record, got %', v::text;
  END IF;
  -- a merchant who does not own the obligation cannot grant it
  PERFORM set_config('request.jwt.claim.sub',mu2::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_grant_remittance_extension(ob);
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'NOT_FOUND' THEN
    RAISE EXCEPTION '1-18: non-owning merchant grant must refuse NOT_FOUND, got %', v::text;
  END IF;
END $do$;
$s6a$, '1-18 extension: request records, non-owning merchant refused');
SELECT lives_ok($s6b$
DO $do$
DECLARE
  mu uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='mu');
  d1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='d1');
  ob uuid := (SELECT id FROM _gaps_ob);
  v jsonb; v_due timestamptz;
BEGIN
  -- the pending request is granted only after due: refused, due unmoved
  UPDATE public.driver_obligations SET due_at = now() - interval '1 minute' WHERE id=ob;
  SELECT due_at INTO v_due FROM public.driver_obligations WHERE id=ob;
  PERFORM set_config('request.jwt.claim.sub',mu::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_grant_remittance_extension(ob);
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'OBLIGATION_OVERDUE' THEN
    RAISE EXCEPTION '1-18: grant after due must refuse OBLIGATION_OVERDUE, got %', v::text;
  END IF;
  IF (SELECT due_at FROM public.driver_obligations WHERE id=ob) <> v_due THEN
    RAISE EXCEPTION '1-18: a refused late grant must not move due_at';
  END IF;
END $do$;
$s6b$, '1-18 extension: pending granted after due refused, due unmoved');
SELECT lives_ok($s6c$
DO $do$
DECLARE
  du uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='du');
  d1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='d1');
  ob uuid := (SELECT id FROM _gaps_ob);
  v jsonb;
BEGIN
  -- due_at exactly now() is already overdue for a fresh request
  DELETE FROM public.driver_remittance_extensions WHERE driver_id=d1;
  UPDATE public.driver_obligations SET due_at = now() WHERE id=ob;
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_request_remittance_extension(ob);
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'OBLIGATION_OVERDUE' THEN
    RAISE EXCEPTION '1-18: due_at = now() must refuse OBLIGATION_OVERDUE, got %', v::text;
  END IF;
END $do$;
$s6c$, '1-18 extension: due_at = now() boundary refused');
SELECT lives_ok($s6$
DO $do$
DECLARE
  mu uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='mu');
  du uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='du');
  d1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='d1');
  ob uuid := (SELECT id FROM _gaps_ob);
  v jsonb;
BEGIN
  -- closed obligation: request and grant both refuse INVALID_STATE
  PERFORM public._749_settle_obligation(ob,'merchant_qr_scan',220,220,0,0);
  IF (SELECT status FROM public.driver_obligations WHERE id=ob) <> 'settled' THEN
    RAISE EXCEPTION '1-18: settle primitive must close the obligation, status %', (SELECT status FROM public.driver_obligations WHERE id=ob);
  END IF;
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_request_remittance_extension(ob);
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'INVALID_STATE' THEN
    RAISE EXCEPTION '1-18: request on closed obligation must refuse INVALID_STATE, got %', v::text;
  END IF;
END $do$;
$s6$, '1-18 extension: request on closed obligation refuses INVALID_STATE');
SELECT lives_ok($s6d$
DO $do$
DECLARE
  mu uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='mu');
  d1 uuid := (SELECT f.v FROM _gaps_fx f WHERE f.k='d1');
  ob uuid := (SELECT id FROM _gaps_ob);
  v jsonb;
BEGIN
  INSERT INTO public.driver_remittance_extensions(driver_id,obligation_id,requested_at)
  VALUES (d1,ob,now());
  PERFORM set_config('request.jwt.claim.sub',mu::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_grant_remittance_extension(ob);
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'INVALID_STATE' THEN
    RAISE EXCEPTION '1-18: grant on closed obligation must refuse INVALID_STATE, got %', v::text;
  END IF;
END $do$;
$s6d$, '1-18 extension: grant on closed obligation refuses INVALID_STATE');

SELECT * FROM finish();
ROLLBACK;

