-- 425 / 843: who can read public.driver_locations, with real roles.
--
-- Rewritten under 843. The first version of this file replayed the 425
-- migration's own guard against the exact policy text 425 left (449 has since
-- changed it), and credited the read an admin has to the DELIVERY_LOCATION_VIEW
-- grant. That code has never been in _valid_permission(), so the grant opens
-- nothing. The file was not in ci.yml, so nothing noticed.
--
-- What is true, and asserted here:
--   * the customer and the merchant owner of a live (not delivered, not
--     cancelled) order read the row; they lose it on delivered and on cancelled;
--   * the driver (own row) and the owner read it throughout;
--   * an admin reads it through the separate "driver location read" policy
--     (362): _admin_member_scope, i.e. the driver's member region is inside the
--     admin's region assignment. No permission code is involved, so the
--     DELIVERY_LOCATION_VIEW grant `ad` holds is irrelevant, and an admin with
--     no region assignment (np) or one in another region (ao) reads nothing;
--   * a stranger reads nothing;
--   * get_member_ops_profile returns the captain's last known position to an
--     in-region admin and NULL to an out-of-region, unassigned or stranger caller.
BEGIN;

DO $$
DECLARE
  c uuid := gen_random_uuid(); u1 uuid := gen_random_uuid(); mu uuid := gen_random_uuid();
  ow uuid := gen_random_uuid(); ad uuid := gen_random_uuid();
  st uuid := gen_random_uuid(); np uuid := gen_random_uuid(); ao uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid(); m uuid := gen_random_uuid(); o1 uuid := gen_random_uuid();
  v_n int;
BEGIN
  INSERT INTO auth.users(id,email) SELECT g, g::text||'@x.i' FROM unnest(ARRAY[c,u1,mu,ow,ad,st,np,ao]) g;
  INSERT INTO public.users(id,email,role) VALUES
    (c,c::text||'@x.i','customer'),(mu,mu::text||'@x.i','merchant'),
    (ow,ow::text||'@x.i','owner'),(ad,ad::text||'@x.i','admin'),
    (st,st::text||'@x.i','customer'),(np,np::text||'@x.i','admin'),(ao,ao::text||'@x.i','admin')
    ON CONFLICT(id) DO UPDATE SET role=EXCLUDED.role;
  INSERT INTO public.users(id,email,role) VALUES (u1,u1::text||'@x.i','driver')
    ON CONFLICT(id) DO UPDATE SET role=EXCLUDED.role;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ad,ow,true),(np,ow,true),(ao,ow,true);
  -- An admin assigned to a parentless region is a country-level admin and sees every
  -- region below it, so the two cities hang off a root and each admin gets one city.
  INSERT INTO public.regions(id,code,country_code,name_ar,type,is_active) VALUES (gen_random_uuid(),'425C','EG','425c','governorate',true);
  INSERT INTO public.regions(id,code,country_code,name_ar,type,is_active,parent_region_id) SELECT gen_random_uuid(),'425R','EG','425','city',true,id FROM public.regions WHERE code='425C';
  INSERT INTO public.regions(id,code,country_code,name_ar,type,is_active,parent_region_id) SELECT gen_random_uuid(),'425S','EG','425s','city',true,id FROM public.regions WHERE code='425C';
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) SELECT ad, id, 'self' FROM public.regions WHERE code='425R';
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) SELECT ao, id, 'self' FROM public.regions WHERE code='425S';
  INSERT INTO public.user_region_preferences(user_id,region_id,source) SELECT u1, id, 'manual' FROM public.regions WHERE code='425R';
  INSERT INTO public.location_updates(user_id,latitude,longitude) VALUES (u1, 30.05, 31.25);
  INSERT INTO public.admin_permission_grants(admin_id,permission) VALUES (ad,'DELIVERY_LOCATION_VIEW');
  -- np: active admin with NO DELIVERY_LOCATION_VIEW grant (non-permissioned negative)
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (d1,u1,'425 D1','approved',true,true,true,ARRAY['parcel']::text[],15,20);
  INSERT INTO public.merchants(id,name,owner_user_id,type,status,is_open)
    VALUES (m,'425 M',mu,'restaurant','active',true);
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,dispatch_status,payment_status,payment_method,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude)
    VALUES (o1,c,m,d1,'delivering','ACCEPTED','unpaid','cash',100,120,20,30.001,31.001);
  INSERT INTO public.driver_locations(driver_id,latitude,longitude) VALUES (d1,30.05,31.25);

  PERFORM set_config('role','authenticated',true);

  -- while delivering: customer, merchant, driver, owner and the in-region admin read
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 1, '425: customer cannot read while delivering';
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 1, '425: merchant cannot read while delivering';
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 1, '425: driver cannot read own row';
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 1, '425: owner cannot read while delivering';
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 1, '425/843: an in-region admin reads through the 362 member-scope policy';
  -- negatives while delivering: stranger and unassigned admin
  PERFORM set_config('request.jwt.claim.sub', st::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 0, '425: stranger can read driver location';
  PERFORM set_config('request.jwt.claim.sub', np::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 0, '425: unassigned admin can read driver location';
  PERFORM set_config('request.jwt.claim.sub', ao::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 0, '425/843: an admin from another region can read driver location';

  -- delivery completes
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET status='delivered' WHERE id=o1;
  PERFORM set_config('role','authenticated',true);

  -- customer + merchant lose the row; owner, driver and the in-region admin keep it; other admins stay shut out
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 0, '425: customer still reads after delivered';
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 0, '425: merchant still reads after delivered';
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 1, '425: owner lost access after delivered';
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 1, '425/843: an in-region admin keeps the 362 member-scope read after delivered';
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 1, '425: driver lost own row after delivered';
  PERFORM set_config('request.jwt.claim.sub', np::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 0, '425: unassigned admin gained access after delivered';

  -- cancelled orders also close the window
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET status='delivering' WHERE id=o1;
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 1, '425: customer lost access while delivering (restore)';
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET status='cancelled' WHERE id=o1;
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 0, '425: customer still reads after cancelled';
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  SELECT count(*) INTO v_n FROM public.driver_locations WHERE driver_id=d1;
  ASSERT v_n = 0, '425: merchant still reads after cancelled';


  -- the supported path: the member RPC, region-scoped behind MEMBER_VIEW_LOCATION
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  ASSERT (public.get_member_ops_profile(u1) -> 'location' ->> 'latitude')::numeric = 30.05,
         '843: an in-region admin must see the captain location through get_member_ops_profile';
  PERFORM set_config('request.jwt.claim.sub', ao::text, true);
  ASSERT public.get_member_ops_profile(u1) IS NULL,
         '843: an admin from another region must get NULL from get_member_ops_profile';
  PERFORM set_config('request.jwt.claim.sub', np::text, true);
  ASSERT public.get_member_ops_profile(u1) IS NULL,
         '843: an unassigned admin must get NULL from get_member_ops_profile';
  PERFORM set_config('request.jwt.claim.sub', st::text, true);
  ASSERT public.get_member_ops_profile(u1) IS NULL,
         '843: a stranger must get NULL from get_member_ops_profile';

  RAISE NOTICE '425/843 driver_locations access: all assertions passed';
  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
