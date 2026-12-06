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
SELECT 'PASS: driver_locations post-delivery privacy' AS result;
ROLLBACK;
