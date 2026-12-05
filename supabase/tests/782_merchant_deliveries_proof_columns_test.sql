-- Run after migration 782. Fixtures rolled back.
--   S.  The declared column list carries proof_method and no_code_reason and
--       still carries none of the columns 659 banned.
--   V.  The merchant reads how each delivery was closed: photo_no_code with the
--       reason, and code for the one proven with the code.
--   G.  The access gate is unchanged: another merchant reads nothing.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role','authenticated',true);
END $f$;

DO $$
DECLARE
  o   uuid := gen_random_uuid();
  mu  uuid := gen_random_uuid();
  mu2 uuid := gen_random_uuid();
  c1  uuid := gen_random_uuid();
  du  uuid := gen_random_uuid();
  dr  uuid := gen_random_uuid();
  m1  uuid := gen_random_uuid();
  m2  uuid := gen_random_uuid();
  r1  uuid := gen_random_uuid();
  r2  uuid := gen_random_uuid();
  v_args text[];
  n int;
  v_method text;
  v_reason text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid'
    FROM unnest(ARRAY[o,mu,mu2,c1,du]) z;
  INSERT INTO public.users(id,email,full_name,role)
    SELECT z,z::text||'@example.invalid','782 fixture','customer' FROM unnest(ARRAY[o,mu,mu2,c1,du]) z
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=o;
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
    VALUES (dr,du,'Projection Captain',true,true,'verified');
  INSERT INTO public.merchants(id,name,owner_user_id) VALUES
    (m1,'782 merchant',mu),(m2,'782 other merchant',mu2);
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,
                           payment_method,fare,merchant_id,pickup_latitude,pickup_longitude,
                           dropoff_latitude,dropoff_longitude,
                           proof_method,no_code_reason,delivered_at,completed_at)
    VALUES (r1,c1,dr,'courier','motorcycle','completed','pending','cash',30,m1,0,0,0.001,0.001,
            'photo_no_code','Customer did not answer the door',now(),now()),
           (r2,c1,dr,'courier','motorcycle','completed','pending','cash',30,m1,0,0,0.001,0.001,
            'code',NULL,now(),now());

  SELECT proargnames INTO v_args FROM pg_proc
   WHERE oid = 'public.get_merchant_deliveries(uuid,text)'::regprocedure;
  IF NOT ('proof_method' = ANY(v_args) AND 'no_code_reason' = ANY(v_args)) THEN
    RAISE EXCEPTION '782 S1: proof_method and no_code_reason must be declared';
  END IF;
  IF v_args && ARRAY['pickup_otp','driver_phone','driver_latitude','driver_longitude',
                     'cash_collected_by','cash_collected_at','emergency_contact_id']::text[] THEN
    RAISE EXCEPTION '782 S2: a column 659 banned is declared again: %', v_args;
  END IF;

  PERFORM pg_temp.as_user(mu);
  SELECT proof_method, no_code_reason INTO v_method, v_reason
    FROM public.get_merchant_deliveries(m1) WHERE id = r1;
  IF v_method IS DISTINCT FROM 'photo_no_code' THEN
    RAISE EXCEPTION '782 V1: the merchant must see the proof method, got %', COALESCE(v_method,'<null>');
  END IF;
  IF v_reason IS DISTINCT FROM 'Customer did not answer the door' THEN
    RAISE EXCEPTION '782 V2: the merchant must see the reason, got %', COALESCE(v_reason,'<null>');
  END IF;
  SELECT proof_method INTO v_method FROM public.get_merchant_deliveries(m1) WHERE id = r2;
  IF v_method IS DISTINCT FROM 'code' THEN
    RAISE EXCEPTION '782 V3: a code-proven delivery must say so, got %', COALESCE(v_method,'<null>');
  END IF;

  PERFORM pg_temp.as_user(mu2);
  SELECT count(*) INTO n FROM public.get_merchant_deliveries(m1);
  IF n <> 0 THEN RAISE EXCEPTION '782 G1: another merchant must read nothing, got %', n; END IF;

  RAISE NOTICE '782: all checks passed';
END $$;

ROLLBACK;
