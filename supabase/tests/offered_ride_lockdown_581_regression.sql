-- Run after 577 + 581. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  rider uuid := gen_random_uuid(); dr_u uuid := gen_random_uuid(); ot_u uuid := gen_random_uuid();
  dr uuid := gen_random_uuid(); r uuid := gen_random_uuid();
  rec record; n int; ok boolean;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (rider,rider::text||'@x.invalid'),(dr_u,dr_u::text||'@x.invalid'),(ot_u,ot_u::text||'@x.invalid');
  INSERT INTO public.drivers(id,user_id,full_name) VALUES (dr,dr_u,'f581');
  INSERT INTO public.rides(id,rider_id,ride_type,status,fare,recipient_name,recipient_phone,pickup_latitude,pickup_longitude,pickup_address,dropoff_latitude,dropoff_longitude,dropoff_address,dropoff_notes)
    VALUES (r,rider,'motorcycle','searching',25,'Recip','01000000002',30.55555555,31.66666666,'3 Pick St, Nasr City, Cairo',30.12345678,31.23456789,'12 Some St, Maadi, Cairo','call 01999999999');
  INSERT INTO public.ride_requests(ride_id, driver_id, status, offered_at, expires_at) VALUES (r, dr, 'offered', now(), now() + interval '1 minute');

  PERFORM set_config('request.jwt.claim.sub', dr_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',dr_u,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  -- base row is closed to an offered driver
  SELECT count(*) INTO n FROM public.rides WHERE id=r;
  ASSERT n = 0, format('581: offered driver read the rides row (%s)', n);
  -- the RPC gives area + approximate coords only
  SELECT * INTO rec FROM public.get_delivery_offer_ride(r);
  ASSERT rec.fare = 25, '581: offer fields missing';
  ASSERT rec.dropoff_address = 'Maadi, Cairo', format('581: dropoff %s', rec.dropoff_address);
  ASSERT rec.dropoff_latitude = 30.12::numeric(10,8) AND rec.dropoff_longitude = 31.23::numeric(11,8), '581: dropoff coords exact';
  ASSERT rec.pickup_address = 'Nasr City, Cairo' AND rec.pickup_latitude = 30.56::numeric(10,8), format('581: courier pickup %s', rec.pickup_address);
  RESET ROLE;

  -- an unrelated driver gets nothing
  PERFORM set_config('request.jwt.claim.sub', ot_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',ot_u,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.get_delivery_offer_ride(r);
  ASSERT n = 0, '581: stranger got the offer';
  RESET ROLE;

  -- the rider still reads their own ride
  PERFORM set_config('request.jwt.claim.sub', rider::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',rider,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.rides WHERE id=r;
  ASSERT n = 1, '581: rider lost their own ride';
  RESET ROLE;

  -- after acceptance the assigned driver reads the base row; the RPC closes
  UPDATE public.rides SET status='matched', driver_id=dr WHERE id=r;
  UPDATE public.ride_requests SET status='accepted' WHERE ride_id=r;
  PERFORM set_config('request.jwt.claim.sub', dr_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',dr_u,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.rides WHERE id=r;
  ASSERT n = 1, '581: assigned driver cannot read the ride';
  SELECT count(*) INTO n FROM public.get_delivery_offer_ride(r);
  ASSERT n = 0, '581: offer RPC still answers after acceptance';
  RESET ROLE;
END $$;
ROLLBACK;
