-- driver_locations post-delivery privacy: the rule 425 proved against a policy
-- that no longer exists, asserted against the policy that actually ships.
--
-- 449_customer_surface_hardening.sql:474 replaced driver_locations_select with
-- four branches: the driver himself, _is_owner_uid, admin DELIVERY_LOCATION_VIEW,
-- and an EXISTS over orders. The fourth branch is the customer window, and it
-- constrains four things: the order's driver is this driver, dispatch_status is
-- ASSIGNED or ACCEPTED, status is neither delivered nor cancelled, and the caller
-- is the order's customer or owns its merchant.
--
-- 425_driver_locations_post_delivery_test.sql pinned the 425 text of that policy
-- and cannot run on a database built by the chain. This file is its replacement
-- and asserts the rule itself, so the rule survives the next rewrite of the
-- predicate. Wrapped and rolled back; disposable database only.

BEGIN;
DO $$
DECLARE
  cust uuid := gen_random_uuid();
  owner uuid := gen_random_uuid();   -- merchant owner, deliberately NOT the customer
  stranger uuid := gen_random_uuid();
  drv_user uuid := gen_random_uuid();
  m uuid := gen_random_uuid();
  d uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  n int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT g, g::text||'@x.i' FROM unnest(ARRAY[cust,owner,stranger,drv_user]) g;
  INSERT INTO public.users(id,email,role)
    SELECT g, g::text||'@x.i', 'customer' FROM unnest(ARRAY[cust,stranger]) g
    ON CONFLICT (id) DO UPDATE SET role = 'customer';
  INSERT INTO public.users(id,email,role) VALUES (owner, owner::text||'@x.i', 'merchant')
    ON CONFLICT (id) DO UPDATE SET role = 'merchant';
  INSERT INTO public.users(id,email,role) VALUES (drv_user, drv_user::text||'@x.i', 'driver')
    ON CONFLICT (id) DO UPDATE SET role = 'driver';

  INSERT INTO public.merchants(id,name,owner_user_id,type,status,is_open)
    VALUES (m,'425R store',owner,'restaurant','active',true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,
                             accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (d,drv_user,'425R D1','approved',true,true,true,ARRAY['parcel']::text[],15,20);
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,dispatch_status,
                            payment_status,subtotal,total_amount)
    VALUES (o,cust,m,d,'pending','ASSIGNED','pending',100,100);
  INSERT INTO public.driver_locations(driver_id,latitude,longitude) VALUES (d,30.0,31.0);

  -- 1. the customer reads the driver's location while the order is live
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 1, '425R: customer cannot read the driver location on an ASSIGNED order';

  -- 2. same order, now ACCEPTED: still live, still visible
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET dispatch_status = 'ACCEPTED', status = 'preparing' WHERE id = o;
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 1, '425R: customer cannot read the driver location on an ACCEPTED order';

  -- 3. delivered ends the window
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET status = 'delivered' WHERE id = o;
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 0, '425R: customer still reads the driver location after delivery';

  -- 4. cancelled ends it the same way (same clause: status <> ALL (delivered,cancelled))
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET status = 'cancelled' WHERE id = o;
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 0, '425R: customer still reads the driver location after cancellation';

  -- 5. a stranger reads nothing, live order or not
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET status = 'preparing' WHERE id = o;
  PERFORM set_config('request.jwt.claim.sub', stranger::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 0, '425R: a stranger reads the driver location';

  PERFORM set_config('role','none',true);
END $$;
-- 2. the five role branches the 425 file proved and this one did not.
--    Same fixtures shape as above: in-transaction, rolled back, disposable database.
--    Each branch of the shipped policy gets its positive and its negative, on a
--    live order and after delivery, and the merchant side of the cancellation.
DO $$
DECLARE
  cust uuid := gen_random_uuid();
  mu   uuid := gen_random_uuid();   -- merchant owner (NOT the customer)
  ow   uuid := gen_random_uuid();   -- platform owner, _is_owner_uid
  ad1  uuid := gen_random_uuid();   -- admin WITH DELIVERY_LOCATION_VIEW
  ad2  uuid := gen_random_uuid();   -- admin WITHOUT it
  du   uuid := gen_random_uuid();   -- driver user
  m uuid := gen_random_uuid();
  d uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  reg uuid := gen_random_uuid();
  n int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT g, g::text||'@x.i' FROM unnest(ARRAY[cust,mu,ow,ad1,ad2,du]) g;
  INSERT INTO public.users(id,email,role) VALUES
    (cust,cust::text||'@x.i','customer'),
    (mu,  mu::text||'@x.i',  'merchant'),
    (ow,  ow::text||'@x.i',  'owner'),
    (ad1, ad1::text||'@x.i', 'admin'),
    (ad2, ad2::text||'@x.i', 'admin')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.users(id,email,role) VALUES (du,du::text||'@x.i','driver')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;

  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ad1,ow,true),(ad2,ow,true);
  INSERT INTO public.regions(id,code,country_code,name_ar,type,is_active)
    VALUES (reg,'425S','EG','425','city',true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id) VALUES (ad1,reg);
  INSERT INTO public.admin_permission_grants(admin_id,permission) VALUES (ad1,'DELIVERY_LOCATION_VIEW');
  -- ad2 is an active admin with no DELIVERY_LOCATION_VIEW grant: the negative.

  INSERT INTO public.merchants(id,name,owner_user_id,type,status,is_open)
    VALUES (m,'425S store',mu,'restaurant','active',true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,
                             accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (d,du,'425S D1','approved',true,true,true,ARRAY['parcel']::text[],15,20);
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,dispatch_status,
                            payment_status,subtotal,total_amount)
    VALUES (o,cust,m,d,'preparing','ACCEPTED','pending',100,100);
  INSERT INTO public.driver_locations(driver_id,latitude,longitude) VALUES (d,30.0,31.0);

  -- live order: the merchant owner, the driver himself, the owner and the granted
  -- admin all read; an admin without the grant does not.
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 1, '425R: merchant owner cannot read the driver location on a live order';

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 1, '425R: driver cannot read his own location row';

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 1, '425R: owner cannot read the driver location on a live order';

  PERFORM set_config('request.jwt.claim.sub', ad1::text, true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 1, '425R: admin with DELIVERY_LOCATION_VIEW cannot read on a live order';

  PERFORM set_config('request.jwt.claim.sub', ad2::text, true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 0, '425R: admin without DELIVERY_LOCATION_VIEW read the driver location';

  -- delivered: the merchant loses the window, everyone with a standing right keeps it
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET status = 'delivered' WHERE id = o;

  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 0, '425R: merchant owner still reads after delivery';

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 1, '425R: driver lost his own row after delivery';

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 1, '425R: owner lost access after delivery';

  PERFORM set_config('request.jwt.claim.sub', ad1::text, true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 1, '425R: granted admin lost access after delivery';

  PERFORM set_config('request.jwt.claim.sub', ad2::text, true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 0, '425R: ungranted admin gained access after delivery';

  -- cancelled closes the merchant window the same way delivery does
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET status = 'preparing' WHERE id = o;
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 1, '425R: merchant owner cannot read again while the order is live (restore)';

  PERFORM set_config('role','none',true);
  UPDATE public.orders SET status = 'cancelled' WHERE id = o;
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.driver_locations WHERE driver_id = d;
  ASSERT n = 0, '425R: merchant owner still reads after cancellation';

  PERFORM set_config('role','none',true);
END $$;

SELECT 'PASS: driver_locations post-delivery privacy' AS result;
ROLLBACK;
