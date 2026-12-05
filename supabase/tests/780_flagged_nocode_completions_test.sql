-- Run after migration 780. Fixtures rolled back.
--   C.  complete_delivery_no_code tells the customer how the delivery was
--       closed: one notification, carrying the captain's reason, keyed on the
--       ride so a replay cannot duplicate it.
--   L.  admin_flagged_no_code_completions lists flagged completions over a
--       period and counts them per captain; a ride proven with the code is not
--       in the list; the region scope and the admin gate hold.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role','authenticated',true);
END $f$;

CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT 'P0001') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

DO $$
DECLARE
  o   uuid := gen_random_uuid();   -- owner
  a1  uuid := gen_random_uuid();   -- country admin
  c1  uuid := gen_random_uuid();   -- customer
  du  uuid := gen_random_uuid();   -- captain's user
  du2 uuid := gen_random_uuid();   -- second captain's user
  dr  uuid := gen_random_uuid();   -- captain
  dr2 uuid := gen_random_uuid();   -- second captain
  m1  uuid := gen_random_uuid();   -- merchant
  od1 uuid := gen_random_uuid();   -- order behind the first flagged ride
  od2 uuid := gen_random_uuid();   -- order behind the second flagged ride
  r1  uuid := gen_random_uuid();   -- flagged ride 1 (captain dr)
  r2  uuid := gen_random_uuid();   -- flagged ride 2 (captain dr)
  r3  uuid := gen_random_uuid();   -- code-proven ride (not flagged)
  rg  uuid := gen_random_uuid();
  p1 text;
  p2 text;
  v jsonb;
  n int;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid'
    FROM unnest(ARRAY[o,a1,c1,du,du2]) z;
  INSERT INTO public.users(id,email,full_name,role)
    SELECT z,z::text||'@example.invalid','780 fixture','customer' FROM unnest(ARRAY[o,a1,c1,du,du2]) z
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id=a1;
  INSERT INTO public.regions(id,code,type,name_ar,name_en) VALUES(rg,rg::text,'area','Fixture','Fixture');
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES(a1,o,true,o);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope,created_by) VALUES(a1,rg,'descendants',o);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
    VALUES (dr,du,'Flagged Captain',true,true,'verified'),
           (dr2,du2,'Other Captain',true,true,'verified');
  INSERT INTO public.merchants(id,name) VALUES (m1,'780 merchant') ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.orders(id,user_id,merchant_id,status,subtotal,total_amount,delivery_address)
    VALUES (od1,c1,m1,'delivered',30,30,'addr 780'),
           (od2,c1,m1,'delivered',30,30,'addr 780b');
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,
                           payment_method,fare,merchant_id,order_id,
                           pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
    VALUES (r1,c1,dr ,'courier','motorcycle','inTrip','pending','cash',30,m1,od1,0,0,0.001,0.001),
           (r2,c1,dr ,'courier','motorcycle','inTrip','pending','cash',30,m1,od2,0,0,0.001,0.001),
           (r3,c1,dr2,'courier','motorcycle','completed','pending','cash',30,m1,NULL,0,0,0.001,0.001);
  UPDATE public.rides SET proof_method='code', completed_at=now() WHERE id=r3;

  -- ===================== C. the customer is told =====================
  p1 := r1::text||'/'||du::text||'/proof.jpg';
  p2 := r2::text||'/'||du::text||'/proof.jpg';
  INSERT INTO storage.objects(bucket_id,name,owner)
    VALUES ('delivery-proofs',p1,du),('delivery-proofs',p2,du);

  PERFORM pg_temp.as_user(du);
  v := public.complete_delivery_no_code(r1,dr,p1,'Customer did not answer the door');
  IF v->>'success' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION '780 C1: the no-code completion failed: %', v; END IF;
  v := public.complete_delivery_no_code(r2,dr,p2,'Gate was open, left at the door');
  IF v->>'success' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION '780 C2: the second no-code completion failed: %', v; END IF;

  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = c1 AND type = 'delivery_no_code';
  IF n <> 2 THEN RAISE EXCEPTION '780 C3: each flagged completion must notify the customer once, got %', n; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.notifications
     WHERE user_id = c1 AND idempotency_key = 'delivery-no-code-'||r1::text
       AND body LIKE '%Customer did not answer the door%'
  ) THEN
    RAISE EXCEPTION '780 C4: the notification must carry the captain''s reason and be keyed on the ride';
  END IF;
  IF (SELECT count(*) FROM public.notifications
       WHERE user_id = c1 AND idempotency_key = 'delivery-no-code-'||r1::text) <> 1 THEN
    RAISE EXCEPTION '780 C5: the notification must not duplicate';
  END IF;

  -- ===================== L. the admin list =====================
  PERFORM pg_temp.as_user(a1);
  v := public.admin_flagged_no_code_completions(now() - interval '1 day');
  IF (v->>'total')::int <> 2 THEN
    RAISE EXCEPTION '780 L1: the list must hold the two flagged rides, got %', v->>'total';
  END IF;
  IF jsonb_array_length(v->'captains') <> 1 THEN
    RAISE EXCEPTION '780 L2: the two rides belong to one captain, got %', jsonb_array_length(v->'captains');
  END IF;
  IF (v->'captains'->0->>'flag_count')::int <> 2 THEN
    RAISE EXCEPTION '780 L3: the captain must be counted twice, got %', v->'captains'->0->>'flag_count';
  END IF;
  IF v->'captains'->0->>'driver_name' IS DISTINCT FROM 'Flagged Captain' THEN
    RAISE EXCEPTION '780 L3: the captain name must be the driver name, got %', v->'captains'->0->>'driver_name';
  END IF;
  IF jsonb_array_length(v->'completions') <> 2 THEN
    RAISE EXCEPTION '780 L4: two completions expected, got %', jsonb_array_length(v->'completions');
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v->'completions') e WHERE (e->>'ride_id')::uuid = r3) THEN
    RAISE EXCEPTION '780 L5: a ride proven with the code must not be listed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'completions') e WHERE (e->>'ride_id')::uuid = r1) THEN
    RAISE EXCEPTION '780 L5: the flagged ride must be listed';
  END IF;

  -- A period that excludes the completions lists nothing.
  v := public.admin_flagged_no_code_completions(now() - interval '30 days', now() - interval '20 days');
  IF (v->>'total')::int <> 0 THEN
    RAISE EXCEPTION '780 L6: an empty period must list nothing, got %', v->>'total';
  END IF;

  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_flagged_no_code_completions(NULL)'),
    '780 L7: a missing period start', '22023');
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_flagged_no_code_completions(%L,%L)', now(), now() - interval '1 day'),
    '780 L8: a period that ends before it starts', '22023');

  PERFORM pg_temp.as_user(c1);
  PERFORM pg_temp.must_fail(
    format('SELECT public.admin_flagged_no_code_completions(%L)', now() - interval '1 day'),
    '780 L9: a customer cannot read the admin list');

  RAISE NOTICE '780: all checks passed';
END $$;

ROLLBACK;
