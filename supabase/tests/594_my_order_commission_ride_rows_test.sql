-- 594: a driver sees the commission row recorded against the ride of the order. Fixtures roll back.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); m uuid := gen_random_uuid(); du uuid := gen_random_uuid(); x uuid := gen_random_uuid();
  mid uuid := gen_random_uuid(); dr uuid := gen_random_uuid(); o uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
  r uuid := gen_random_uuid(); j jsonb;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[c,m,du,x]) z;
  INSERT INTO public.merchants(id,owner_user_id,name,status,type,latitude,longitude) VALUES (mid,m,'zz-594-merchant','pending','restaurant',30.0444,31.2357);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status) VALUES (dr,du,'zz-594-driver',true,true,'verified');
  INSERT INTO public.orders(id,user_id,merchant_id,status,subtotal,total_amount) VALUES (o,c,mid,'pending',100,120),(o2,c,mid,'pending',50,60);
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
    VALUES (r,c,dr,o,'courier','motorcycle','inTrip','pending','cash',20,0,0,0.001,0.001);
  -- the driver's row is keyed by the RIDE id; the merchant's row by the ORDER id
  INSERT INTO public.platform_commissions(member_id,reference_type,reference_id,gross_amount,commission_rate,commission_amount,net_amount)
    VALUES (du,'ride',r,20,7,1.4,18.6), (m,'order',o,100,3,3,97);

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  j := public.my_order_commission(o);
  ASSERT jsonb_array_length(j) = 1, '594: driver should see exactly 1 row, got '||j::text;
  ASSERT j->0->>'role' = 'driver' AND (j->0->>'commission')::numeric = 1.4 AND (j->0->>'net')::numeric = 18.6, '594: wrong driver row '||j::text;
  ASSERT public.my_order_commission(o2) = '[]'::jsonb, '594: driver sees a row for an order with no ride of theirs';
  RESET ROLE;

  -- the merchant still sees only its own order row
  PERFORM set_config('request.jwt.claim.sub', m::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',m,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  j := public.my_order_commission(o);
  ASSERT jsonb_array_length(j) = 1 AND j->0->>'role' = 'merchant', '594: merchant row wrong '||j::text;
  RESET ROLE;

  -- an unrelated user gets nothing, even with the ride id or order id
  PERFORM set_config('request.jwt.claim.sub', x::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',x,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT public.my_order_commission(o) = '[]'::jsonb, '594: unrelated user sees commission rows';
  RESET ROLE;

  -- grants unchanged: no anon access
  ASSERT NOT has_function_privilege('anon','public.my_order_commission(uuid)','EXECUTE'), '594: anon can execute';
  ASSERT has_function_privilege('authenticated','public.my_order_commission(uuid)','EXECUTE'), '594: authenticated lost execute';
END $$;
ROLLBACK;
