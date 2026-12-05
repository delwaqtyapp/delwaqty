-- Run after migration 781. Fixtures rolled back.
--   R.  Who may read a proof: the customer of the ride, the captain who
--       uploaded that folder, the merchant who owns the order, and an admin
--       holding DRIVER_VIEW by an explicit grant for the ride's region. A
--       different merchant and an admin without the explicit grant read
--       nothing.
--   L.  Every allowed read through the bucket gate appends to
--       delivery_proof_access_log, deduped per actor per ride inside five
--       minutes, and the owner can read the log.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role','authenticated',true);
END $f$;

DO $$
DECLARE
  o    uuid := gen_random_uuid();   -- owner
  a1   uuid := gen_random_uuid();   -- admin WITH an explicit DRIVER_VIEW grant
  a2   uuid := gen_random_uuid();   -- admin with the default only
  c1   uuid := gen_random_uuid();   -- customer of the ride
  c2   uuid := gen_random_uuid();   -- another customer
  du   uuid := gen_random_uuid();   -- captain's user
  mu   uuid := gen_random_uuid();   -- merchant owner
  mu2  uuid := gen_random_uuid();   -- another merchant's owner
  dr   uuid := gen_random_uuid();   -- captain
  m1   uuid := gen_random_uuid();   -- merchant behind the order
  m2   uuid := gen_random_uuid();   -- another merchant
  od1  uuid := gen_random_uuid();   -- order
  r1   uuid := gen_random_uuid();   -- ride with the proof
  rg   uuid := gen_random_uuid();
  p    text;
  n    int;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid'
    FROM unnest(ARRAY[o,a1,a2,c1,c2,du,mu,mu2]) z;
  INSERT INTO public.users(id,email,full_name,role)
    SELECT z,z::text||'@example.invalid','781 fixture','customer' FROM unnest(ARRAY[o,a1,a2,c1,c2,du,mu,mu2]) z
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id IN (a1,a2);
  UPDATE public.users SET region_id=rg WHERE id IN (c1,c2);
  INSERT INTO public.regions(id,code,type,name_ar,name_en) VALUES(rg,rg::text,'area','Fixture','Fixture');
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES(a1,o,true,o),(a2,o,true,o);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope,created_by)
    VALUES (a1,rg,'descendants',o),(a2,rg,'descendants',o);
  -- a1 reviews proofs by an explicit grant; a2 has only the default matrix.
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'DRIVER_VIEW',NULL,o);

  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
    VALUES (dr,du,'Proof Captain',true,true,'verified');
  INSERT INTO public.merchants(id,name,owner_user_id) VALUES
    (m1,'781 merchant',mu),(m2,'781 other merchant',mu2);
  INSERT INTO public.orders(id,user_id,merchant_id,status,subtotal,total_amount,delivery_address)
    VALUES (od1,c1,m1,'delivered',30,30,'addr 781');
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,
                           payment_method,fare,merchant_id,order_id,
                           pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
    VALUES (r1,c1,dr,'courier','motorcycle','completed','pending','cash',30,m1,od1,0,0,0.001,0.001);
  p := r1::text||'/'||du::text||'/proof.jpg';
  INSERT INTO storage.objects(bucket_id,name,owner) VALUES ('delivery-proofs',p,du);

  -- ===================== R. who reads =====================
  PERFORM pg_temp.as_user(c1);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
  IF n<>1 THEN RAISE EXCEPTION '781 R1: the customer must read the proof, got %', n; END IF;

  PERFORM pg_temp.as_user(du);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
  IF n<>1 THEN RAISE EXCEPTION '781 R2: the captain who uploaded must read it, got %', n; END IF;

  PERFORM pg_temp.as_user(mu);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
  IF n<>1 THEN RAISE EXCEPTION '781 R3: the merchant who owns the order must read it, got %', n; END IF;

  PERFORM pg_temp.as_user(mu2);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
  IF n<>0 THEN RAISE EXCEPTION '781 R4: another merchant must read nothing, got %', n; END IF;

  PERFORM pg_temp.as_user(c2);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
  IF n<>0 THEN RAISE EXCEPTION '781 R5: another customer must read nothing, got %', n; END IF;

  PERFORM pg_temp.as_user(a1);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
  IF n<>1 THEN RAISE EXCEPTION '781 R6: an admin with the explicit grant must read it, got %', n; END IF;

  PERFORM pg_temp.as_user(a2);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
  IF n<>0 THEN RAISE EXCEPTION '781 R7: the default matrix alone must not open a proof, got %', n; END IF;

  PERFORM pg_temp.as_user(o);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
  IF n<>1 THEN RAISE EXCEPTION '781 R8: the owner must read it, got %', n; END IF;

  -- ===================== L. the log =====================
  SELECT count(DISTINCT actor_id) INTO n FROM public.delivery_proof_access_log WHERE ride_id = r1;
  IF n <> 5 THEN
    RAISE EXCEPTION '781 L1: five distinct readers (customer, captain, merchant, admin, owner) must be logged, got %', n;
  END IF;
  IF EXISTS (SELECT 1 FROM public.delivery_proof_access_log WHERE actor_id IN (a2, c2, mu2)) THEN
    RAISE EXCEPTION '781 L2: a refused read must not be logged';
  END IF;
  IF (SELECT count(*) FROM public.delivery_proof_access_log WHERE ride_id = r1 AND actor_id = c1) <> 1 THEN
    RAISE EXCEPTION '781 L3: one actor reading once is one row';
  END IF;

  -- A second read inside the window is the same access.
  PERFORM pg_temp.as_user(c1);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
  IF (SELECT count(*) FROM public.delivery_proof_access_log WHERE ride_id = r1 AND actor_id = c1) <> 1 THEN
    RAISE EXCEPTION '781 L4: a repeat read inside five minutes must not add a row';
  END IF;

  -- The owner reads the log through the existing reader.
  PERFORM pg_temp.as_user(o);
  SELECT count(*) INTO n FROM public.owner_list_delivery_proof_access(r1, 100);
  IF n < 5 THEN RAISE EXCEPTION '781 L5: the owner must see the log rows, got %', n; END IF;

  RAISE NOTICE '781: all checks passed';
END $$;

ROLLBACK;
