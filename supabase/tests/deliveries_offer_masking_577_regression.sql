-- Run after 577. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  rider uuid := gen_random_uuid(); dr_u uuid := gen_random_uuid(); ow uuid := gen_random_uuid(); st uuid := gen_random_uuid();
  dr uuid := gen_random_uuid(); m uuid := gen_random_uuid(); r uuid := gen_random_uuid(); o uuid := gen_random_uuid();
  rec record;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (rider,rider::text||'@x.invalid'),(dr_u,dr_u::text||'@x.invalid'),(ow,ow::text||'@x.invalid'),(st,st::text||'@x.invalid');
  UPDATE public.users SET full_name='Rider Name', phone='01000000001' WHERE id=rider;
  INSERT INTO public.merchants(id,owner_user_id,name,address,status,latitude,longitude) VALUES (m,ow,'M','Cairo','active',30.0444,31.2357);
  INSERT INTO public.merchant_staff(merchant_id,user_id,is_active,username,full_name,role) VALUES (m,st,true,'st_'||left(st::text,8),'Staff One','branch_manager');
  INSERT INTO public.drivers(id,user_id,full_name) VALUES (dr,dr_u,'f577');
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,payment_method,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude)
    VALUES (o,rider,m,dr,'delivering','unpaid','cash',100,120,20,30.12345678,31.23456789);
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,ride_type,status,fare,merchant_id,recipient_name,recipient_phone,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude,dropoff_address,pickup_address,dropoff_notes)
    VALUES (r,rider,dr,o,'motorcycle','searching',25,m,'Recip Name','01000000002',30.05,31.23,30.12345678,31.23456789,'12 Some St, Maadi, Cairo','Shop St','call 01999999999');
  ASSERT (SELECT count(*) FROM public.deliveries WHERE id=r) = 1, '577: view returned no row for the fixture ride';

  -- the rider sees everything
  PERFORM set_config('request.jwt.claim.sub', rider::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',rider,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT * INTO rec FROM public.deliveries WHERE id=r;
  ASSERT rec.customer_name='Recip Name' AND rec.customer_phone='01000000002' AND rec.customer_latitude=30.12345678, format('577: rider masked %s', rec.customer_name);
  RESET ROLE;

  INSERT INTO public.ride_requests(ride_id, driver_id, status) VALUES (r, dr, 'offered');

  -- an offered driver: name and phone blank, coordinates rounded, area kept
  PERFORM set_config('request.jwt.claim.sub', dr_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',dr_u,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT * INTO rec FROM public.deliveries WHERE id=r;
  ASSERT rec.customer_name='' AND rec.customer_phone='', format('577: driver saw %s / %s', rec.customer_name, rec.customer_phone);
  ASSERT rec.customer_latitude=30.12::numeric(10,8) AND rec.customer_longitude=31.23::numeric(11,8), format('577: coords %s,%s', rec.customer_latitude, rec.customer_longitude);
  ASSERT rec.delivery_address='Maadi, Cairo' AND rec.delivery_fee=25 AND rec.merchant_name='M', '577: area/fare/merchant lost';
  ASSERT rec.notes IS NULL, format('577: driver saw notes %s', rec.notes);
  ASSERT position('12 Some St' in rec.delivery_address)=0, '577: street leaked';
  ASSERT public._offer_area_only('Only Street')='', '577: no-comma address leaked';
  RESET ROLE;

  -- the merchant owner and active staff see 0 rows through the view:
  -- security_invoker and rides has no SELECT policy for them (documented
  -- reality, defect 1059 decision: no new policy)
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',ow,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT (SELECT count(*) FROM public.deliveries WHERE id=r) = 0, '577: owner unexpectedly saw the offered row';
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', st::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',st,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT (SELECT count(*) FROM public.deliveries WHERE id=r) = 0, '577: staff unexpectedly saw the offered row';
  RESET ROLE;

  -- once accepted (matched), the driver sees everything
  UPDATE public.rides SET status='matched', driver_id=dr WHERE id=r;
  PERFORM set_config('request.jwt.claim.sub', dr_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',dr_u,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT * INTO rec FROM public.deliveries WHERE id=r;
  ASSERT rec.customer_name='Recip Name' AND rec.customer_phone='01000000002' AND rec.customer_latitude=30.12345678 AND rec.status='accepted' AND rec.notes='call 01999999999', '577: accepted still masked';
  RESET ROLE;
END $$;
ROLLBACK;
