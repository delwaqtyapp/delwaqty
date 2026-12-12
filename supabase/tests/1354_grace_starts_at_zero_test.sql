-- 1354_grace_starts_at_zero_test.sql — owner rule: empty wallet, warning,
-- 12 hours, offline. On pre-1354 master every zero assertion here fails
-- (episode starts only below zero; zero debt answers 'grace' forever):
-- this file is the red proof, run before the migration lands.
-- Sections 7-8 (HOLD fix, code 7647667114 / security 7647667513):
-- debt_cap = 0 is a permitted owner configuration; at exactly zero the
-- cap comparisons must not fire (0 >= 0), so zero warns/locks by TIME
-- only, while a real negative debt still locks instantly at cap 0.
-- On the pre-fix 1354 head sections 7-8 fail ('locked' at zero).
-- Style follows 749_settlement_fix_test.sql / sql_test_gaps: BEGIN / plan /
-- lives_ok DO blocks / finish / ROLLBACK. Money asserted from tables.
BEGIN;
SELECT plan(9);
SELECT lives_ok($setup$
DO $do$
DECLARE
  mu uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();
BEGIN
INSERT INTO auth.users(id,email)
SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[mu,du]) z;
INSERT INTO public.users(id,email,full_name,role)
SELECT z, z::text||'@example.invalid','grace-zero fixture','customer'
FROM unnest(ARRAY[mu,du]) z ON CONFLICT(id) DO NOTHING;
INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
VALUES (m1,mu,'grace-zero store','active',true,0,0,15);
INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status,status,location_updated_at,current_latitude,current_longitude,accepts_deliveries)
VALUES (d1,du,'grace-zero captain',true,true,'verified','online',now(),0,0,true);
CREATE TEMP TABLE _gz_fx (k text PRIMARY KEY, v uuid);
INSERT INTO _gz_fx (k, v) VALUES ('mu',mu),('du',du),('m1',m1),('d1',d1);
END $do$;
$setup$, '1354 setup');

-- 1. Captain lands exactly on zero: episode starts, snapshot taken, grace.
SELECT lives_ok($s1$
DO $do$
DECLARE d1 uuid := (SELECT v FROM _gz_fx WHERE k='d1'); v jsonb;
BEGIN
  PERFORM public._dwallet_post(d1,'topup',100,NULL,'gz fixture',NULL);
  PERFORM public._dwallet_post(d1,'commission',-100,gen_random_uuid(),'gz to zero',NULL);
  IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> 0 THEN
    RAISE EXCEPTION '1354: fixture balance must be exactly zero';
  END IF;
  IF (SELECT grace_started_at FROM public.driver_commission_accounts WHERE driver_id=d1) IS NULL THEN
    RAISE EXCEPTION '1354: zero balance must start the grace episode';
  END IF;
  IF (SELECT grace_hours_at_start FROM public.driver_commission_accounts WHERE driver_id=d1) IS NULL THEN
    RAISE EXCEPTION '1354: zero-start episode must snapshot grace hours';
  END IF;
  v := public._driver_lock_state(d1);
  IF v->>'state' <> 'grace' THEN
    RAISE EXCEPTION '1354: zero balance inside 12h must be grace, state %', v->>'state';
  END IF;
  IF NOT public.driver_accepting_orders(d1) THEN
    RAISE EXCEPTION '1354: grace captain must still accept orders';
  END IF;
END $do$;
$s1$, '1354 captain: exactly zero starts grace with snapshot');

-- 2. Zero clock runs: warning at 10:00 (warn lead 2h), 11:59 not locked,
--    exactly 12:00 locked, sweep offline + wallet_locked, orders refused.
SELECT lives_ok($s2$
DO $do$
DECLARE d1 uuid := (SELECT v FROM _gz_fx WHERE k='d1');
        du uuid := (SELECT v FROM _gz_fx WHERE k='du'); v jsonb;
BEGIN
  UPDATE public.driver_commission_accounts SET grace_started_at = now() - interval '10 hours' WHERE driver_id=d1;
  v := public._driver_lock_state(d1);
  IF v->>'state' <> 'warning' THEN
    RAISE EXCEPTION '1354: zero at 10:00 into grace must warn, state %', v->>'state';
  END IF;
  PERFORM public._driver_wallet_notify_sweep();
  IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE user_id=du AND type='wallet_warning') THEN
    RAISE EXCEPTION '1354: warning at zero must notify the captain';
  END IF;
  UPDATE public.driver_commission_accounts SET grace_started_at = now() - interval '11 hours 59 minutes' WHERE driver_id=d1;
  IF (public._driver_lock_state(d1)->>'state') = 'locked' THEN
    RAISE EXCEPTION '1354: zero at 11:59 must not lock yet';
  END IF;
  UPDATE public.driver_commission_accounts SET grace_started_at = now() - interval '12 hours' WHERE driver_id=d1;
  v := public._driver_lock_state(d1);
  IF v->>'state' <> 'locked' THEN
    RAISE EXCEPTION '1354: zero at exactly 12:00 must lock, state %', v->>'state';
  END IF;
  PERFORM public._driver_wallet_notify_sweep();
  IF (SELECT status FROM public.drivers WHERE id=d1) <> 'offline' THEN
    RAISE EXCEPTION '1354: sweep must take the zero-locked captain offline';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE user_id=du AND type='wallet_locked') THEN
    RAISE EXCEPTION '1354: zero lock must notify wallet_locked';
  END IF;
  IF public.driver_accepting_orders(d1) THEN
    RAISE EXCEPTION '1354: zero-locked captain must not accept orders';
  END IF;
END $do$;
$s2$, '1354 captain: zero warns at 10:00, locks at 12:00, sweep offline');

-- 3. One piastre above zero clears the episode (buffer default 0).
SELECT lives_ok($s3$
DO $do$
DECLARE d1 uuid := (SELECT v FROM _gz_fx WHERE k='d1'); v jsonb;
BEGIN
  PERFORM public._dwallet_post(d1,'topup',0.01,NULL,'gz one piastre',NULL);
  IF (SELECT grace_started_at FROM public.driver_commission_accounts WHERE driver_id=d1) IS NOT NULL THEN
    RAISE EXCEPTION '1354: 0.01 above zero must clear the episode';
  END IF;
  v := public._driver_lock_state(d1);
  IF v->>'state' <> 'open' THEN
    RAISE EXCEPTION '1354: topped-up captain must be open, state %', v->>'state';
  END IF;
END $do$;
$s3$, '1354 captain: +0.01 clears zero episode');

-- 4. Positive below a positive buffer: episode kept, never locks by time.
SELECT lives_ok($s4$
DO $do$
DECLARE d1 uuid := (SELECT v FROM _gz_fx WHERE k='d1'); v jsonb;
BEGIN
  UPDATE public.driver_wallet_settings SET unlock_buffer = 5 WHERE id = 1;
  PERFORM public._dwallet_post(d1,'commission',-0.01,gen_random_uuid(),'gz back to zero',NULL);
  PERFORM public._dwallet_post(d1,'topup',1,NULL,'gz below buffer',NULL);
  IF (SELECT grace_started_at FROM public.driver_commission_accounts WHERE driver_id=d1) IS NULL THEN
    RAISE EXCEPTION '1354: positive below buffer must keep the episode';
  END IF;
  UPDATE public.driver_commission_accounts SET grace_started_at = now() - interval '13 hours' WHERE driver_id=d1;
  v := public._driver_lock_state(d1);
  IF v->>'state' <> 'grace' THEN
    RAISE EXCEPTION '1354: positive balance must not time-lock, state %', v->>'state';
  END IF;
  UPDATE public.driver_wallet_settings SET unlock_buffer = 0 WHERE id = 1;
  PERFORM public._dwallet_post(d1,'topup',10,NULL,'gz restore',NULL);
END $do$;
$s4$, '1354 captain: positive below buffer keeps episode, no time lock');

-- 5. Merchant mirror: zero starts, 12:00 locks, +0.01 clears.
SELECT lives_ok($s5$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _gz_fx WHERE k='m1'); v jsonb;
BEGIN
  PERFORM public._mwallet_post(m1,'topup',50,NULL,'gz fixture',NULL);
  PERFORM public._mwallet_post(m1,'commission',-50,gen_random_uuid(),'gz to zero',NULL);
  IF (SELECT grace_started_at FROM public.merchant_commission_accounts WHERE merchant_id=m1) IS NULL THEN
    RAISE EXCEPTION '1354: merchant zero must start the episode';
  END IF;
  v := public._merchant_lock_state(m1);
  IF v->>'state' <> 'grace' THEN
    RAISE EXCEPTION '1354: merchant zero inside 12h must be grace, state %', v->>'state';
  END IF;
  UPDATE public.merchant_commission_accounts SET grace_started_at = now() - interval '12 hours' WHERE merchant_id=m1;
  v := public._merchant_lock_state(m1);
  IF v->>'state' <> 'locked' THEN
    RAISE EXCEPTION '1354: merchant zero at 12:00 must lock, state %', v->>'state';
  END IF;
  PERFORM public._mwallet_post(m1,'topup',0.01,NULL,'gz one piastre',NULL);
  IF (SELECT grace_started_at FROM public.merchant_commission_accounts WHERE merchant_id=m1) IS NOT NULL THEN
    RAISE EXCEPTION '1354: merchant +0.01 must clear the episode';
  END IF;
END $do$;
$s5$, '1354 merchant: zero starts, 12:00 locks, +0.01 clears');

-- 6. Bodies carry the zero rule (the built database, not the file text).
SELECT lives_ok($s6$
DO $do$
BEGIN
  IF position('v_new <= 0 AND grace_started_at IS NULL' in pg_get_functiondef('public._dwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure)) = 0
     OR position('v_new <= 0 AND grace_started_at IS NULL' in pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1354: post bodies must start grace at zero';
  END IF;
  IF position('ELSIF a.balance > 0 THEN' in pg_get_functiondef('public._driver_lock_state(uuid)'::regprocedure)) = 0
     OR position('ELSIF a.balance > 0 THEN' in pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1354: lock-state bodies must let zero warn/lock by time';
  END IF;
  IF position('(v_debt > 0 AND v_debt >= v_cap)' in pg_get_functiondef('public._driver_lock_state(uuid)'::regprocedure)) = 0
     OR position('(v_debt > 0 AND v_debt >= v_cap)' in pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure)) = 0
     OR position('(v_debt > 0 AND v_debt >= 0.8 * v_cap)' in pg_get_functiondef('public._driver_lock_state(uuid)'::regprocedure)) = 0
     OR position('(v_debt > 0 AND v_debt >= 0.8 * v_cap)' in pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1354: cap comparisons must require positive debt (debt_cap = 0 must not lock a zero wallet)';
  END IF;
END $do$;
$s6$, '1354 bodies: zero rule + positive-debt cap guard in all four functions');


-- 7. Captain at debt_cap = 0: zero is grace/warning/lock by TIME only
--    (0 >= 0 must not lock); a real negative debt still locks instantly.
SELECT lives_ok($s7$
DO $do$
DECLARE d1 uuid := (SELECT v FROM _gz_fx WHERE k='d1'); v jsonb; bal numeric;
BEGIN
  UPDATE public.driver_wallet_limits SET debt_cap = 0;
  UPDATE public.drivers SET status = 'online' WHERE id = d1; -- s2 sweep took him offline
  SELECT balance INTO bal FROM public.driver_commission_accounts WHERE driver_id=d1;
  PERFORM public._dwallet_post(d1,'commission',-bal,gen_random_uuid(),'gz cap0 to zero',NULL);
  IF (SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1) <> 0 THEN
    RAISE EXCEPTION '1354 cap0: fixture balance must be exactly zero';
  END IF;
  v := public._driver_lock_state(d1);
  IF (v->>'debt_cap')::numeric <> 0 THEN
    RAISE EXCEPTION '1354 cap0: fixture must run at debt_cap 0, cap %', v->>'debt_cap';
  END IF;
  IF v->>'state' <> 'grace' THEN
    RAISE EXCEPTION '1354 cap0: zero at debt_cap 0 inside 12h must be grace, not instant lock, state %', v->>'state';
  END IF;
  IF NOT public.driver_accepting_orders(d1) THEN
    RAISE EXCEPTION '1354 cap0: zero captain at cap 0 must still accept orders during grace';
  END IF;
  UPDATE public.driver_commission_accounts SET grace_started_at = now() - interval '10 hours' WHERE driver_id=d1;
  v := public._driver_lock_state(d1);
  IF v->>'state' <> 'warning' THEN
    RAISE EXCEPTION '1354 cap0: zero at 10:00 must warn by time, state %', v->>'state';
  END IF;
  UPDATE public.driver_commission_accounts SET grace_started_at = now() - interval '11 hours 59 minutes' WHERE driver_id=d1;
  IF (public._driver_lock_state(d1)->>'state') = 'locked' THEN
    RAISE EXCEPTION '1354 cap0: zero at 11:59 must not lock yet';
  END IF;
  UPDATE public.driver_commission_accounts SET grace_started_at = now() - interval '12 hours' WHERE driver_id=d1;
  v := public._driver_lock_state(d1);
  IF v->>'state' <> 'locked' THEN
    RAISE EXCEPTION '1354 cap0: zero at exactly 12:00 must lock by time, state %', v->>'state';
  END IF;
  PERFORM public._dwallet_post(d1,'commission',-1,gen_random_uuid(),'gz cap0 real debt',NULL);
  UPDATE public.driver_commission_accounts SET grace_started_at = now() WHERE driver_id=d1;
  v := public._driver_lock_state(d1);
  IF v->>'state' <> 'locked' THEN
    RAISE EXCEPTION '1354 cap0: negative debt at cap 0 must lock instantly, state %', v->>'state';
  END IF;
  UPDATE public.driver_wallet_limits SET debt_cap = 500;
  PERFORM public._dwallet_post(d1,'topup',2,NULL,'gz cap0 restore',NULL);
END $do$;
$s7$, '1354 captain cap0: zero by time only, real debt locks instantly');

-- 8. Merchant mirror at debt_cap = 0.
SELECT lives_ok($s8$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _gz_fx WHERE k='m1'); v jsonb; bal numeric;
BEGIN
  UPDATE public.merchant_wallet_limits SET debt_cap = 0;
  SELECT balance INTO bal FROM public.merchant_commission_accounts WHERE merchant_id=m1;
  PERFORM public._mwallet_post(m1,'commission',-bal,gen_random_uuid(),'gz cap0 to zero',NULL);
  IF (SELECT balance FROM public.merchant_commission_accounts WHERE merchant_id=m1) <> 0 THEN
    RAISE EXCEPTION '1354 cap0: merchant fixture balance must be exactly zero';
  END IF;
  v := public._merchant_lock_state(m1);
  IF (v->>'debt_cap')::numeric <> 0 THEN
    RAISE EXCEPTION '1354 cap0: merchant fixture must run at debt_cap 0, cap %', v->>'debt_cap';
  END IF;
  IF v->>'state' <> 'grace' THEN
    RAISE EXCEPTION '1354 cap0: merchant zero at debt_cap 0 inside 12h must be grace, not instant lock, state %', v->>'state';
  END IF;
  UPDATE public.merchant_commission_accounts SET grace_started_at = now() - interval '10 hours' WHERE merchant_id=m1;
  v := public._merchant_lock_state(m1);
  IF v->>'state' <> 'warning' THEN
    RAISE EXCEPTION '1354 cap0: merchant zero at 10:00 must warn by time, state %', v->>'state';
  END IF;
  UPDATE public.merchant_commission_accounts SET grace_started_at = now() - interval '12 hours' WHERE merchant_id=m1;
  v := public._merchant_lock_state(m1);
  IF v->>'state' <> 'locked' THEN
    RAISE EXCEPTION '1354 cap0: merchant zero at exactly 12:00 must lock by time, state %', v->>'state';
  END IF;
  PERFORM public._mwallet_post(m1,'commission',-1,gen_random_uuid(),'gz cap0 real debt',NULL);
  UPDATE public.merchant_commission_accounts SET grace_started_at = now() WHERE merchant_id=m1;
  v := public._merchant_lock_state(m1);
  IF v->>'state' <> 'locked' THEN
    RAISE EXCEPTION '1354 cap0: merchant negative debt at cap 0 must lock instantly, state %', v->>'state';
  END IF;
  UPDATE public.merchant_wallet_limits SET debt_cap = 500;
  PERFORM public._mwallet_post(m1,'topup',2,NULL,'gz cap0 restore',NULL);
END $do$;
$s8$, '1354 merchant cap0: zero by time only, real debt locks instantly');

SELECT * FROM finish();
ROLLBACK;
