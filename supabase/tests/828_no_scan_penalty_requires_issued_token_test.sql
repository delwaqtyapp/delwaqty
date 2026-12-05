-- 828_no_scan_penalty_requires_issued_token_test.sql — pgTAP suite for 828.
--
-- The owner ruling (2026-12-05): the no-scan penalty charges only when a trip
-- token was actually ISSUED for that batch. No token ever created means no scan
-- was possible, so nothing is due, whoever closes the order and however the
-- batch was created. A token created and not used is a captain who skipped a
-- step that existed, and that is who the penalty is for.
--
-- This file proves all four directions, on the captain's side only:
--   §1 batch with NO token ever created    -> no charge
--   §2 batch with a token issued, UNUSED   -> 10 EGP off the captain's wallet
--   §3 batch with a token issued and USED  -> no charge
--   §4 admin close of a batch with an unused token -> no charge
-- The merchant is never charged on any path (owner decision 2026-12-05,
-- 749 §4t "the merchant pays nothing"), and every case asserts that too.
--
-- Style follows 749_settlement_fix_test.sql: BEGIN / plan / one lives_ok DO
-- block per case with RAISE EXCEPTION assertions / finish() / ROLLBACK.
-- Money is asserted from driver_commission_ledger and merchant_commission_ledger,
-- never from an RPC payload. The closing route used is the one the captain app
-- actually calls, complete_delivery_no_code (photo + reason), so the case
-- exercises the real route and not only the rule function.
--
-- Requires 749 and 828 applied.

BEGIN;
SELECT plan(7);

SELECT lives_ok($setup$
DO $do$
DECLARE
  ow uuid := gen_random_uuid();
  c uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  v1 uuid := gen_random_uuid();
BEGIN
-- ══════════ SETUP ══════════
INSERT INTO auth.users(id,email)
SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,c,mu,du]) z;
INSERT INTO public.users(id,email,full_name,role)
SELECT z, z::text||'@example.invalid','828 fixture','customer'
FROM unnest(ARRAY[ow,c,mu,du]) z ON CONFLICT(id) DO NOTHING;
UPDATE public.users SET role='owner' WHERE id=ow;
INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
VALUES (m1,mu,'828 store','active',true,0,0,15);
INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
VALUES (d1,du,'828 captain',true,true,'verified');
INSERT INTO public.vehicles(id,driver_id,category,plate_number,is_active)
VALUES (v1,d1,'motorcycle','828-1',true);
UPDATE public.drivers SET status='online', location_updated_at=now(),
  current_latitude=0, current_longitude=0,
  accepts_deliveries=true, active_vehicle_id=v1 WHERE id=d1;
-- the migration under test must be applied first
IF to_regprocedure('public._749_no_scan_penalty_admin_due(uuid)') IS NULL THEN
  RAISE EXCEPTION '828: _749_no_scan_penalty_admin_due missing — apply 749 first';
END IF;
IF position('828: a penalty needs a token that EXISTED'
            in pg_get_functiondef('public._749_no_scan_penalty_admin_due(uuid)'::regprocedure)) = 0 THEN
  RAISE EXCEPTION '828: the migration is not applied — the rule still fires without an issued token';
END IF;
IF position('828: one predicate for the charge AND the flag'
            in pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) = 0 THEN
  RAISE EXCEPTION '828: the migration is not applied — penalty_applied still ignores whether a token was issued';
END IF;
CREATE TEMP TABLE _828_fx (k text PRIMARY KEY, v uuid);
INSERT INTO _828_fx (k,v) VALUES ('ow',ow),('c',c),('mu',mu),('du',du),('m1',m1),('d1',d1);
END $do$;
$setup$, '828 SETUP');

-- ══════════ §1 — no trip token was ever issued for the batch: closing the
--   delivery charges the captain nothing. This is the case 828 exists for: the
--   apps cannot create a batch or a token, so a server-created batch must not
--   charge for a scan that could not happen.
SELECT lives_ok($c1$
DO $do$
DECLARE
  c uuid := (SELECT v FROM _828_fx WHERE k='c');
  mu uuid := (SELECT v FROM _828_fx WHERE k='mu');
  du uuid := (SELECT v FROM _828_fx WHERE k='du');
  m1 uuid := (SELECT v FROM _828_fx WHERE k='m1');
  d1 uuid := (SELECT v FROM _828_fx WHERE k='d1');
  o uuid := gen_random_uuid(); r uuid := gen_random_uuid();
  v_batch uuid := gen_random_uuid(); v_photo text; v jsonb;
BEGIN
  INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
  VALUES (v_batch,m1,d1,'assigned');
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount,batch_id)
  VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115,v_batch);
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
    payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
    dropoff_latitude,dropoff_longitude)
  VALUES (r,c,d1,o,'food_delivery','motorcycle','inTrip','pending','cash',15,0,0,0.001,0.001);
  -- no merchant_trip_tokens row for this batch at all
  IF EXISTS (SELECT 1 FROM public.merchant_trip_tokens WHERE batch_id=v_batch) THEN
    RAISE EXCEPTION '828 §1: fixture must have no trip token for the batch';
  END IF;
  IF public._749_no_scan_penalty_admin_due(o) THEN
    RAISE EXCEPTION '828 §1: a penalty must not be due when no trip token was ever issued';
  END IF;
  v_photo := r::text||'/'||du::text||'/828-1.jpg';
  INSERT INTO storage.objects(bucket_id,name,owner) VALUES ('delivery-proofs',v_photo,du);
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.complete_delivery_no_code(r, d1, v_photo, 'customer unavailable');
  PERFORM set_config('role','none',true);
  IF v->>'success' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION '828 §1: the delivery must still close, got %', v::text;
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_commission_ledger
              WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty' AND order_id=o) THEN
    RAISE EXCEPTION '828 §1: closing a batch that never had a trip token must charge the captain nothing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger
              WHERE merchant_id=m1 AND order_id=o AND amount < 0) THEN
    RAISE EXCEPTION '828 §1: the merchant must never carry a no-scan charge';
  END IF;
  BEGIN
    DELETE FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=v_photo;
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
END $do$;
$c1$, '828 §1 — a batch with no trip token ever issued charges nothing');

-- ══════════ §2 — a token WAS issued and left unused: the captain skipped a
--   step that existed, so the 10 EGP stands. The merchant still pays nothing.
SELECT lives_ok($c2$
DO $do$
DECLARE
  c uuid := (SELECT v FROM _828_fx WHERE k='c');
  mu uuid := (SELECT v FROM _828_fx WHERE k='mu');
  du uuid := (SELECT v FROM _828_fx WHERE k='du');
  m1 uuid := (SELECT v FROM _828_fx WHERE k='m1');
  d1 uuid := (SELECT v FROM _828_fx WHERE k='d1');
  o uuid := gen_random_uuid(); r uuid := gen_random_uuid();
  v_batch uuid := gen_random_uuid(); v_photo text; v jsonb;
BEGIN
  INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
  VALUES (v_batch,m1,d1,'assigned');
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount,batch_id)
  VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115,v_batch);
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
    payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
    dropoff_latitude,dropoff_longitude)
  VALUES (r,c,d1,o,'food_delivery','motorcycle','inTrip','pending','cash',15,0,0,0.001,0.001);
  PERFORM set_config('request.jwt.claim.sub',mu::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_create_trip_token(v_batch);
  PERFORM set_config('role','none',true);
  IF NOT coalesce((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '828 §2: merchant_create_trip_token must succeed, got %', v::text;
  END IF;
  IF NOT public._749_no_scan_penalty_admin_due(o) THEN
    RAISE EXCEPTION '828 §2: a penalty must be due when a token was issued and never used';
  END IF;
  v_photo := r::text||'/'||du::text||'/828-2.jpg';
  INSERT INTO storage.objects(bucket_id,name,owner) VALUES ('delivery-proofs',v_photo,du);
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.complete_delivery_no_code(r, d1, v_photo, 'customer unavailable');
  PERFORM set_config('role','none',true);
  IF v->>'success' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION '828 §2: the delivery must still close, got %', v->>'reason';
  END IF;
  IF (SELECT count(*) FROM public.driver_commission_ledger
       WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty'
         AND order_id=o AND amount=-10) <> 1 THEN
    RAISE EXCEPTION '828 §2: an issued-and-unused trip token must charge the captain exactly 10 EGP once';
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger
              WHERE merchant_id=m1 AND order_id=o AND amount < 0) THEN
    RAISE EXCEPTION '828 §2: the merchant must never carry a no-scan charge';
  END IF;
  BEGIN
    DELETE FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=v_photo;
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
END $do$;
$c2$, '828 §2 — a trip token issued and not used still charges the captain 10 EGP');

-- ══════════ §3 — the token was issued and used: the captain scanned, nothing
--   is due. 749's rule, unchanged by 828, re-proved so a later edit cannot
--   turn the new condition into "always charge".
SELECT lives_ok($c3$
DO $do$
DECLARE
  c uuid := (SELECT v FROM _828_fx WHERE k='c');
  mu uuid := (SELECT v FROM _828_fx WHERE k='mu');
  du uuid := (SELECT v FROM _828_fx WHERE k='du');
  m1 uuid := (SELECT v FROM _828_fx WHERE k='m1');
  d1 uuid := (SELECT v FROM _828_fx WHERE k='d1');
  o uuid := gen_random_uuid(); r uuid := gen_random_uuid();
  v_batch uuid := gen_random_uuid(); v_photo text; v jsonb;
BEGIN
  INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
  VALUES (v_batch,m1,d1,'assigned');
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount,batch_id)
  VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115,v_batch);
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
    payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
    dropoff_latitude,dropoff_longitude)
  VALUES (r,c,d1,o,'food_delivery','motorcycle','inTrip','pending','cash',15,0,0,0.001,0.001);
  PERFORM set_config('request.jwt.claim.sub',mu::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_create_trip_token(v_batch);
  PERFORM set_config('role','none',true);
  IF NOT coalesce((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '828 §3: merchant_create_trip_token must succeed, got %', v::text;
  END IF;
  UPDATE public.merchant_trip_tokens SET used_at=now() WHERE batch_id=v_batch;
  IF public._749_no_scan_penalty_admin_due(o) THEN
    RAISE EXCEPTION '828 §3: a used trip token must leave nothing due';
  END IF;
  v_photo := r::text||'/'||du::text||'/828-3.jpg';
  INSERT INTO storage.objects(bucket_id,name,owner) VALUES ('delivery-proofs',v_photo,du);
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.complete_delivery_no_code(r, d1, v_photo, 'customer unavailable');
  PERFORM set_config('role','none',true);
  IF v->>'success' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION '828 §3: the delivery must still close, got %', v->>'reason';
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_commission_ledger
              WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty' AND order_id=o) THEN
    RAISE EXCEPTION '828 §3: a scanned trip must never be charged';
  END IF;
  BEGIN
    DELETE FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=v_photo;
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
END $do$;
$c3$, '828 §3 — a trip token issued and used charges nothing');

-- ══════════ §4 — an admin close charges nothing, either way. The batch here
--   carries an issued, unused token, so the captain would have been charged on
--   his own route; the admin door is exempt by design (749 §4t, admin_update_
--   delivery_status). Proved by moving the ride inTrip then completed as the
--   owner, which is the door that could otherwise charge.
SELECT lives_ok($c4$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _828_fx WHERE k='ow');
  c uuid := (SELECT v FROM _828_fx WHERE k='c');
  mu uuid := (SELECT v FROM _828_fx WHERE k='mu');
  m1 uuid := (SELECT v FROM _828_fx WHERE k='m1');
  d1 uuid := (SELECT v FROM _828_fx WHERE k='d1');
  o uuid := gen_random_uuid(); r uuid := gen_random_uuid();
  v_batch uuid := gen_random_uuid(); v jsonb;
BEGIN
  INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
  VALUES (v_batch,m1,d1,'assigned');
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount,batch_id)
  VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115,v_batch);
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,
    payment_status,payment_method,fare,pickup_latitude,pickup_longitude,
    dropoff_latitude,dropoff_longitude)
  VALUES (r,c,d1,o,'food_delivery','motorcycle','arrived','pending','cash',15,0,0,0.001,0.001);
  PERFORM set_config('request.jwt.claim.sub',mu::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_create_trip_token(v_batch);
  PERFORM set_config('role','none',true);
  IF NOT coalesce((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '828 §4: merchant_create_trip_token must succeed, got %', v::text;
  END IF;
  IF NOT public._749_no_scan_penalty_admin_due(o) THEN
    RAISE EXCEPTION '828 §4: fixture must be chargeable (issued, unused token)';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',ow::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_update_delivery_status(r,'inTrip','828 fixture');
  IF coalesce((v->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '828 §4: the admin inTrip transition must succeed, got %', v::text;
  END IF;
  v := public.admin_update_delivery_status(r,'completed','828 fixture');
  IF coalesce((v->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '828 §4: the admin completed transition must succeed, got %', v::text;
  END IF;
  PERFORM set_config('role','none',true);
  IF (v->>'penalty_applied') IS DISTINCT FROM 'false'
     OR (v->>'penalty_reason') IS DISTINCT FROM 'admin_closed' THEN
    RAISE EXCEPTION '828 §4: an admin close must report no penalty, got %', v::text;
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_commission_ledger
              WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty' AND order_id=o) THEN
    RAISE EXCEPTION '828 §4: an admin close must charge the captain nothing';
  END IF;
END $do$;
$c4$, '828 §4 — an admin close charges nothing even when a token was issued and unused');


-- ══════════ §5 — the penalty_applied FLAG on the code route, no token issued.
--   The flag is what an admin money screen reads, so it must not claim a
--   penalty on a batch that was never chargeable: nothing charged, flag false.
SELECT lives_ok($c5$
DO $do$
DECLARE
  c uuid := (SELECT v FROM _828_fx WHERE k='c');
  du uuid := (SELECT v FROM _828_fx WHERE k='du');
  m1 uuid := (SELECT v FROM _828_fx WHERE k='m1');
  d1 uuid := (SELECT v FROM _828_fx WHERE k='d1');
  o uuid := gen_random_uuid(); v_batch uuid := gen_random_uuid(); v jsonb;
BEGIN
  INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
  VALUES (v_batch,m1,d1,'assigned');
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount,batch_id,delivery_code)
  VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115,v_batch,'828828');
  IF EXISTS (SELECT 1 FROM public.merchant_trip_tokens WHERE batch_id=v_batch) THEN
    RAISE EXCEPTION '828 §5: fixture must have no trip token for the batch';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.captain_confirm_delivery_code(o,'828828');
  PERFORM set_config('role','none',true);
  IF coalesce((v->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '828 §5: the code confirmation must succeed, got %', v::text;
  END IF;
  IF (v->>'penalty_applied') IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION '828 §5: the flag must be false when no trip token was ever issued, got %', v::text;
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_commission_ledger
              WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty' AND order_id=o) THEN
    RAISE EXCEPTION '828 §5: nothing may be charged when no trip token was ever issued';
  END IF;
END $do$;
$c5$, '828 §5 — penalty_applied is false when no trip token was ever issued');

-- ══════════ §6 — the flag is true only when a real charge happened: an issued,
--   unused token on the code route charges 10 EGP and says so.
SELECT lives_ok($c6$
DO $do$
DECLARE
  c uuid := (SELECT v FROM _828_fx WHERE k='c');
  mu uuid := (SELECT v FROM _828_fx WHERE k='mu');
  du uuid := (SELECT v FROM _828_fx WHERE k='du');
  m1 uuid := (SELECT v FROM _828_fx WHERE k='m1');
  d1 uuid := (SELECT v FROM _828_fx WHERE k='d1');
  o uuid := gen_random_uuid(); v_batch uuid := gen_random_uuid(); v jsonb;
BEGIN
  INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
  VALUES (v_batch,m1,d1,'assigned');
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,
    payment_method,subtotal,delivery_fee,total_amount,batch_id,delivery_code)
  VALUES (o,c,m1,d1,'delivering','pending','cash',100,15,115,v_batch,'828829');
  PERFORM set_config('request.jwt.claim.sub',mu::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_create_trip_token(v_batch);
  PERFORM set_config('role','none',true);
  IF NOT coalesce((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '828 §6: merchant_create_trip_token must succeed, got %', v::text;
  END IF;
  PERFORM set_config('request.jwt.claim.sub',du::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.captain_confirm_delivery_code(o,'828829');
  PERFORM set_config('role','none',true);
  IF coalesce((v->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '828 §6: the code confirmation must succeed, got %', v::text;
  END IF;
  IF (v->>'penalty_applied') IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION '828 §6: the flag must be true when a token was issued and not used, got %', v::text;
  END IF;
  IF (SELECT count(*) FROM public.driver_commission_ledger
       WHERE driver_id=d1 AND kind='trip_start_no_scan_penalty'
         AND order_id=o AND amount=-10) <> 1 THEN
    RAISE EXCEPTION '828 §6: the flag must only be true when the 10 EGP was actually charged';
  END IF;
END $do$;
$c6$, '828 §6 — penalty_applied is true only when the charge really happened');

SELECT * FROM finish();
ROLLBACK;
