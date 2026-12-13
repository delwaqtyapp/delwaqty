-- 1372_tip_recording_server_closure_test.sql — pgTAP suite for migration
-- 1372 (tip recording closed on the server).
--
-- Founder correction 2026-12-12 16:38 EET: a tip is cash from the
-- customer's hand to the captain's hand, outside the platform — the
-- platform neither asks for a tip nor records one. The client removal
-- merged as #1910 (master b4eb8fe6) and lib/ has zero callers, but two
-- server paths stayed callable through the API: driver_record_tip
-- (749, EXECUTE granted to authenticated) writing driver_tips_ledger,
-- and rate_ride's p_tip (392/424b) writing rides.tip. 1372 closes both.
--
-- Red before 1372: an authenticated customer records a tip (ok=true, a
-- ledger row lands), rate_ride stores tip=20, and the writer census
-- finds the ledger insert. Green from 1372: every recording attempt is
-- refused (42501 at the privilege wall, TIPS_OFF_PLATFORM in the body),
-- no row lands anywhere, and rating without a tip is unchanged.
-- Positive controls prove the checks can distinguish: authenticated
-- keeps rate_ride EXECUTE, a tip-less rating still lands, and the
-- insert census still finds other ledgers' writers.
--
-- Style follows 749_settlement_fix_test.sql: BEGIN / plan / one
-- lives_ok DO block per section / finish / ROLLBACK. Money and state
-- are asserted from the tables, not from RPC payloads alone.
BEGIN;
SELECT plan(9);

SELECT lives_ok($setup$
DO $do$
DECLARE
  c uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  cu uuid := gen_random_uuid();
  rg uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email)
  SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[c,mu,du,cu]) z;
  INSERT INTO public.users(id,email,full_name,role)
  SELECT z, z::text||'@example.invalid','1372 fixture','customer'
  FROM unnest(ARRAY[c,mu,du,cu]) z ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.regions(id,code,type,name_ar,name_en,created_at)
  VALUES (rg,'EG1372','country','مصر','Egypt', now() - interval '2 days');
  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m1,mu,'1372 store','active',true,0,0,15);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status,status,location_updated_at,current_latitude,current_longitude,accepts_deliveries)
  VALUES (d1,du,'1372 captain',true,true,'verified','online',now(),0,0,true);
  INSERT INTO public.driver_insurance_accounts(driver_id,balance,reserved)
  VALUES (d1,500,0)
  ON CONFLICT (driver_id) DO UPDATE SET balance=500, reserved=0;
  UPDATE public.insurance_settings SET insurance_enabled = true WHERE id = 1;
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
  VALUES (o,c,m1,d1,'delivered','pending','cash',220,15,235);
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,cash_collected_at,completed_at,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
  VALUES (r1,c,d1,'courier','motorcycle','completed','paid','cash',40,now()-interval '1 hour',now()-interval '1 hour',0,0,0.001,0.001);
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
  VALUES (r2,c,d1,'courier','motorcycle','completed','pending','wallet',40,0,0,0.001,0.001);
  CREATE TEMP TABLE _1372_fx(k text PRIMARY KEY, v uuid) ON COMMIT DROP;
  INSERT INTO _1372_fx(k,v) VALUES ('c',c),('mu',mu),('du',du),('cu',cu),('m1',m1),('d1',d1),('o',o),('r1',r1),('r2',r2);
END $do$;
$setup$, '1372 setup: customer, merchant, captain, delivered order, two completed rides');

-- ══════════ S1: the privilege wall — client roles cannot execute
-- driver_record_tip; rate_ride stays executable (positive control) ══════════
SELECT lives_ok($s1$
DO $do$
BEGIN
  IF has_function_privilege('authenticated','public.driver_record_tip(uuid,numeric,text)','EXECUTE') THEN
    RAISE EXCEPTION 'S1: authenticated still holds EXECUTE on driver_record_tip';
  END IF;
  IF has_function_privilege('anon','public.driver_record_tip(uuid,numeric,text)','EXECUTE') THEN
    RAISE EXCEPTION 'S1: anon holds EXECUTE on driver_record_tip';
  END IF;
  IF NOT has_function_privilege('authenticated','public.rate_ride(uuid,integer,text,numeric)','EXECUTE') THEN
    RAISE EXCEPTION 'S1: positive control failed — authenticated lost rate_ride EXECUTE, rating would break';
  END IF;
END $do$;
$s1$, 'S1: driver_record_tip EXECUTE revoked from client roles; rate_ride EXECUTE intact');

-- ══════════ S2: the order's own customer attempts a tip — refused,
-- nothing written, commission untouched ══════════
SELECT lives_ok($s2$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='c');
  d1 uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='d1');
  o uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='o');
  v jsonb; v_refused boolean := false; v_bal numeric;
BEGIN
  SELECT COALESCE((SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1),0) INTO v_bal;
  PERFORM set_config('request.jwt.claim.sub',c::text,true);
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v := public.driver_record_tip(o,20,'customer');
    v_refused := COALESCE((v->>'ok')::boolean,true) = false AND COALESCE(v->>'code','') = 'TIPS_OFF_PLATFORM';
  EXCEPTION WHEN insufficient_privilege THEN
    v_refused := true;
  END;
  PERFORM set_config('role','none',true);
  IF NOT v_refused THEN
    RAISE EXCEPTION 'S2: customer tip recording must be refused, got %', COALESCE(v::text,'<no result>');
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_tips_ledger WHERE order_id=o) THEN
    RAISE EXCEPTION 'S2: a refused tip wrote a tips-ledger row';
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE driver_id=d1 AND order_id=o) THEN
    RAISE EXCEPTION 'S2: a tip attempt wrote a commission-ledger row';
  END IF;
  IF COALESCE((SELECT balance FROM public.driver_commission_accounts WHERE driver_id=d1),0) <> v_bal THEN
    RAISE EXCEPTION 'S2: a tip attempt moved the commission balance';
  END IF;
END $do$;
$s2$, 'S2: customer tip attempt refused, no ledger row, commission untouched');

-- ══════════ S3: the merchant owner attempts a shop tip — refused ══════════
SELECT lives_ok($s3$
DO $do$
DECLARE
  mu uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='mu');
  o uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='o');
  v jsonb; v_refused boolean := false;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',mu::text,true);
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v := public.driver_record_tip(o,10,'merchant');
    v_refused := COALESCE((v->>'ok')::boolean,true) = false AND COALESCE(v->>'code','') = 'TIPS_OFF_PLATFORM';
  EXCEPTION WHEN insufficient_privilege THEN
    v_refused := true;
  END;
  PERFORM set_config('role','none',true);
  IF NOT v_refused THEN
    RAISE EXCEPTION 'S3: merchant tip recording must be refused, got %', COALESCE(v::text,'<no result>');
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_tips_ledger WHERE order_id=o) THEN
    RAISE EXCEPTION 'S3: a refused merchant tip wrote a tips-ledger row';
  END IF;
END $do$;
$s3$, 'S3: merchant tip attempt refused, no ledger row');

-- ══════════ S4: the body itself refuses — even a privileged caller
-- (session role, valid customer claim) records nothing ══════════
SELECT lives_ok($s4$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='c');
  o uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='o');
  v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',c::text,true);
  v := public.driver_record_tip(o,20,'customer');
  IF COALESCE((v->>'ok')::boolean,true) OR COALESCE(v->>'code','') <> 'TIPS_OFF_PLATFORM' THEN
    RAISE EXCEPTION 'S4: driver_record_tip body must refuse by name, got %', v::text;
  END IF;
  IF EXISTS (SELECT 1 FROM public.driver_tips_ledger WHERE order_id=o) THEN
    RAISE EXCEPTION 'S4: the refusing body still wrote a tips-ledger row';
  END IF;
END $do$;
$s4$, 'S4: driver_record_tip body refuses every caller by name and writes nothing');

-- ══════════ S5: writer census — no function body inserts into the
-- tips ledger any more (positive control: the census finds writers
-- of another ledger) ══════════
SELECT lives_ok($s5$
DO $do$
DECLARE v_n int; v_ctrl int;
BEGIN
  SELECT count(*) INTO v_n
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.prosrc ILIKE '%insert into public.driver_tips_ledger%';
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'S5: % function bodies still insert into driver_tips_ledger', v_n;
  END IF;
  SELECT count(*) INTO v_ctrl
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.prosrc ILIKE '%insert into public.notifications%';
  IF v_ctrl < 1 THEN
    RAISE EXCEPTION 'S5: positive control failed — census found no notifications writer, so a zero above proves nothing';
  END IF;
END $do$;
$s5$, 'S5: no function body writes driver_tips_ledger; census positive control holds');

-- ══════════ S6: rate_ride with a tip — refused by name, rating and
-- tip columns untouched ══════════
SELECT lives_ok($s6$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='c');
  r1 uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='r1');
  v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',c::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.rate_ride(r1,5,NULL,20);
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,true) OR COALESCE(v->>'reason','') <> 'TIPS_OFF_PLATFORM' THEN
    RAISE EXCEPTION 'S6: rate_ride with p_tip=20 must refuse TIPS_OFF_PLATFORM, got %', v::text;
  END IF;
  IF EXISTS (SELECT 1 FROM public.rides WHERE id=r1 AND (rating IS NOT NULL OR COALESCE(tip,0) <> 0)) THEN
    RAISE EXCEPTION 'S6: a refused tip rating still wrote rating/tip on the ride';
  END IF;
END $do$;
$s6$, 'S6: rate_ride refuses a tip by name and writes nothing');

-- ══════════ S7: rating without a tip still lands (positive control —
-- the rating itself is not broken), tip stored as 0 ══════════
SELECT lives_ok($s7$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='c');
  r1 uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='r1');
  v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',c::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.rate_ride(r1,5);
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION 'S7: tip-less rating must succeed, got %', v::text;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.rides WHERE id=r1 AND rating=5 AND COALESCE(tip,0)=0) THEN
    RAISE EXCEPTION 'S7: rating 5 with tip 0 must be stored on the ride';
  END IF;
END $do$;
$s7$, 'S7: rating without a tip succeeds and stores tip 0');

-- ══════════ S8: a negative tip is refused too (no silent clamp into
-- a recording); p_tip=0 rates normally ══════════
SELECT lives_ok($s8$
DO $do$
DECLARE
  c uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='c');
  r2 uuid := (SELECT f.v FROM _1372_fx f WHERE f.k='r2');
  v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',c::text,true);
  PERFORM set_config('role','authenticated',true);
  v := public.rate_ride(r2,4,NULL,-5);
  IF COALESCE((v->>'ok')::boolean,true) OR COALESCE(v->>'reason','') <> 'TIPS_OFF_PLATFORM' THEN
    PERFORM set_config('role','none',true);
    RAISE EXCEPTION 'S8: rate_ride with p_tip=-5 must refuse TIPS_OFF_PLATFORM, got %', v::text;
  END IF;
  v := public.rate_ride(r2,4,NULL,0);
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION 'S8: rate_ride with p_tip=0 must succeed, got %', v::text;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.rides WHERE id=r2 AND rating=4 AND COALESCE(tip,0)=0) THEN
    RAISE EXCEPTION 'S8: rating 4 with tip 0 must be stored on the ride';
  END IF;
END $do$;
$s8$, 'S8: negative tip refused by name; p_tip=0 rates normally');

SELECT * FROM finish();
ROLLBACK;
