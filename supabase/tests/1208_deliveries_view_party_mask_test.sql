-- Run after 577 + 653 + 1208. Fixtures rolled back.
--
-- 1208 keys the recipient name, the dropoff address, the exact dropoff coordinates
-- and the notes on IDENTITY instead of on ride status. 577's searching window is
-- kept as the first term of the name's condition, so no party loses a value 577
-- gave them. This test proves both halves:
--   A. the mask holds on its own. With a deliberately permissive rides SELECT
--      policy in place - the "future policy" that 577 says is expected for the
--      merchant owner and staff - a caller who is not a party reads a COMPLETED
--      delivery and gets '' for the name, the area-only address, the rounded
--      coordinates and NULL notes. Before 1208 that same caller got the real
--      name, address, coordinates and notes, because the CASEs only masked while
--      status = 'searching'.
--   B. no party lost anything. The rider, the assigned driver, the platform
--      owner and an in-scope country admin read byte-identical real values on
--      the same completed delivery, and on the searching one the rider keeps
--      the real values while a non-party stays masked exactly as 577 left it.
--   C. an out-of-scope admin is masked, which is the one behaviour change
--      outside "non-party": they are an admin with no scope over this delivery,
--      and 653 already gives them '' for customer_phone.
--   D. the view definition carries the five identity branches, still carries
--      577's status guard and phone mask, and the ACL still lets authenticated
--      SELECT (1208 replays the pre-image ACL, so UPDATE's state is 966's
--      business and is not asserted here).
BEGIN;

-- A caller who can read any rides row, standing in for a future/scoped policy
-- that admits more than a party to the delivery.
CREATE POLICY rides_1208_test_permissive_read ON public.rides
  AS PERMISSIVE FOR SELECT TO authenticated USING (true);

DO $$
DECLARE
  rider   uuid := gen_random_uuid();
  dr_u    uuid := gen_random_uuid();
  oth_u   uuid := gen_random_uuid();
  own_u   uuid := gen_random_uuid();
  cadm_u  uuid := gen_random_uuid();
  oadm_u  uuid := gen_random_uuid();
  mo_u    uuid := gen_random_uuid();
  mst_u   uuid := gen_random_uuid();
  m_id    uuid := gen_random_uuid();
  r_merch uuid := gen_random_uuid();
  dr      uuid := gen_random_uuid();
  r_done  uuid := gen_random_uuid();
  r_search uuid := gen_random_uuid();
  o_id    uuid;
  o_id2   uuid;
  root_r  uuid;
  leaf_r  uuid := gen_random_uuid();
  v text;
  v_name text;
  v_addr text;
  v_notes text;
  vlat double precision;
  vlon double precision;
  n int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid'
      FROM unnest(ARRAY[rider,dr_u,oth_u,own_u,cadm_u,oadm_u,mo_u,mst_u]) z;
  INSERT INTO public.users(id,email,role)
    SELECT z, z::text||'@x.invalid','customer'
      FROM unnest(ARRAY[rider,dr_u,oth_u,own_u,cadm_u,oadm_u,mo_u,mst_u]) z
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.drivers(id,user_id,full_name) VALUES (dr, dr_u, 'f1055');

  -- The view admits a row when ride_type = 'delivery' OR order_id IS NOT NULL.
  -- ride_type must stay inside rides_ride_type_check, so this is a courier ride
  -- with a real order behind it, which is what a delivery looks like in prod.
  INSERT INTO public.orders(user_id,status,subtotal,total_amount,payment_status)
  VALUES (rider,'confirmed',25,25,'pending')
  RETURNING id INTO o_id;
  INSERT INTO public.orders(user_id,status,subtotal,total_amount,payment_status)
  VALUES (rider,'pending',20,20,'pending')
  RETURNING id INTO o_id2;

  INSERT INTO public.rides(id,rider_id,driver_id,ride_type,service_type,status,fare,
                            recipient_name,recipient_phone,order_id,
                            pickup_latitude,pickup_longitude,pickup_address,
                            dropoff_latitude,dropoff_longitude,dropoff_address,dropoff_notes,
                            delivered_at)
  VALUES
    (r_done, rider, dr, 'motorcycle', 'courier', 'completed', 25, 'Recip', '01000001055', o_id,
     30.55555555, 31.66666666, '3 Pick St, Nasr City, Cairo',
     30.12345678, 31.23456789, '12 Some St, Maadi, Cairo', 'call 01999999999', now()),
    (r_search, rider, NULL, 'motorcycle', 'courier', 'searching', 20, 'Recip2', '01000001056', o_id2,
     30.55555555, 31.66666666, '3 Pick St, Nasr City, Cairo',
     30.12345678, 31.23456789, '12 Some St, Maadi, Cairo', 'note 2', NULL);

  INSERT INTO public.merchants(id,name,owner_user_id) VALUES (m_id,'1208 merchant',mo_u);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,is_active)
  VALUES (m_id,mst_u,'mst1055','1208 staff','branch_manager',true);
  INSERT INTO public.rides(id,rider_id,driver_id,ride_type,service_type,status,fare,merchant_id,
                            recipient_name,recipient_phone,order_id,
                            pickup_latitude,pickup_longitude,pickup_address,
                            dropoff_latitude,dropoff_longitude,dropoff_address,dropoff_notes,
                            delivered_at)
  VALUES (r_merch, rider, dr, 'motorcycle','courier','completed',30,m_id,
          'Recip3','01000001057',o_id,
          30.55555555,31.66666666,'3 Pick St, Nasr City, Cairo',
          30.12345678,31.23456789,'12 Some St, Maadi, Cairo','note 3',now());

  UPDATE public.users SET role='owner' WHERE id = own_u;
  UPDATE public.users SET role='admin' WHERE id IN (cadm_u, oadm_u);

  SELECT r.id INTO root_r FROM public.regions r
   WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1;
  IF root_r IS NULL THEN
    root_r := gen_random_uuid();
    INSERT INTO public.regions(id,code,type,name_ar,parent_region_id)
    VALUES (root_r,'ZZ1055ROOT','country','1208 root',NULL);
  END IF;
  INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id)
  VALUES (leaf_r,'ZZ1055LEAF','area','1208 leaf','zz1055leaf',root_r);

  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active)
  VALUES (cadm_u, own_u, true), (oadm_u, own_u, true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope)
  VALUES (cadm_u, root_r, 'descendants'),
         (oadm_u, leaf_r, 'self');

  -- A. a non-party on a COMPLETED delivery, through the permissive policy.
  PERFORM set_config('request.jwt.claim.sub', oth_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',oth_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.rides WHERE id = r_done;
  ASSERT n = 1, format('1208: fixture policy did not admit the row (%s)', n);
  SELECT customer_name, delivery_address, customer_latitude, customer_longitude, notes
    INTO v_name, v_addr, vlat, vlon, v_notes
    FROM public.deliveries WHERE id = r_done;
  -- The name is masked by identity too, so a non-party reads '' here. This
  -- assertion used to expect 'Recip', when the name was left on 577's status rule
  -- alone; the decision to mask it, with 577's searching window kept first, is
  -- recorded in 1208's header. A2 still asserts the searching window on its own,
  -- and B4/B5 assert that every party keeps the name.
  ASSERT v_name = '',
    format('1208: non-party got the recipient name on a completed ride (%s)', coalesce(v_name,'<null>'));
  ASSERT v_addr = 'Maadi, Cairo', format('1208: non-party got the full address (%s)', coalesce(v_addr,'<null>'));
  ASSERT abs(vlat - 30.12) < 0.0001 AND abs(vlon - 31.23) < 0.0001,
    format('1208: non-party got exact coordinates (%s,%s)', vlat, vlon);
  ASSERT v_notes IS NULL, format('1208: non-party got the notes (%s)', coalesce(v_notes,'<null>'));
  SELECT customer_phone INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = '', format('1208: non-party got the phone (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- A2. a non-party on the searching ride stays masked, 577 branch preserved.
  PERFORM set_config('request.jwt.claim.sub', oth_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',oth_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_name INTO v FROM public.deliveries WHERE id = r_search;
  ASSERT v = '',
    format('1208: non-party kept the name inside the searching window (%s)', coalesce(v,'<null>'));
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_search;
  ASSERT v = 'Maadi, Cairo', format('1208: 577 area mask lost (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- B1. the rider keeps every real value, on a completed ride and a searching one.
  PERFORM set_config('request.jwt.claim.sub', rider::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',rider,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_name INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = 'Recip', format('1208: rider lost the name on a completed ride (%s)', coalesce(v,'<null>'));
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = '12 Some St, Maadi, Cairo', format('1208: rider lost the address (%s)', coalesce(v,'<null>'));
  SELECT customer_latitude INTO vlat FROM public.deliveries WHERE id = r_done;
  ASSERT abs(vlat - 30.12345678) < 0.00000001, format('1208: rider lost exact latitude (%s)', vlat);
  SELECT notes INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = 'call 01999999999', format('1208: rider lost the notes (%s)', coalesce(v,'<null>'));
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_search;
  ASSERT v = '12 Some St, Maadi, Cairo',
    format('1208: rider lost the address on a searching ride (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- B2. the assigned driver keeps every real value after acceptance.
  PERFORM set_config('request.jwt.claim.sub', dr_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',dr_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_name INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = 'Recip', format('1208: assigned driver lost the name (%s)', coalesce(v,'<null>'));
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = '12 Some St, Maadi, Cairo', format('1208: assigned driver lost the address (%s)', coalesce(v,'<null>'));
  SELECT notes INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = 'call 01999999999', format('1208: assigned driver lost the notes (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- B3. the platform owner and an in-scope country admin keep the real values.
  PERFORM set_config('request.jwt.claim.sub', own_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = '12 Some St, Maadi, Cairo', format('1208: owner lost the address (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', cadm_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cadm_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = '12 Some St, Maadi, Cairo', format('1208: in-scope admin lost the address (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', mo_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mo_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_name INTO v FROM public.deliveries WHERE id = r_merch;
  ASSERT v = 'Recip3', format('1208: merchant owner lost the name (%s)', coalesce(v,'<null>'));
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_merch;
  ASSERT v = '12 Some St, Maadi, Cairo', format('1208: merchant owner lost the address (%s)', coalesce(v,'<null>'));
  SELECT notes INTO v FROM public.deliveries WHERE id = r_merch;
  ASSERT v = 'note 3', format('1208: merchant owner lost the notes (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', mst_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mst_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_name INTO v FROM public.deliveries WHERE id = r_merch;
  ASSERT v = 'Recip3', format('1208: active staff lost the name (%s)', coalesce(v,'<null>'));
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_merch;
  ASSERT v = '12 Some St, Maadi, Cairo', format('1208: active staff lost the address (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', oth_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',oth_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_name INTO v FROM public.deliveries WHERE id = r_merch;
  ASSERT v = '', format('1208: non-party got the merchant delivery name (%s)', coalesce(v,'<null>'));
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_merch;
  ASSERT v = 'Maadi, Cairo', format('1208: non-party got the merchant delivery address (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);
  -- B6. the merchant owner and active staff on a delivery their merchant does NOT
  -- own. This is the branch the mask exists for: 577's header says a rides SELECT
  -- policy for the merchant owner and staff is expected, and that day these two
  -- callers read another shop's delivery. B4 asserts them on their own row, which
  -- passes on 653's body too; these two fail there and pass here.
  PERFORM set_config('request.jwt.claim.sub', mo_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mo_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_name INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = '', format('1208: merchant owner got another shop''s name (%s)', coalesce(v,'<null>'));
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = 'Maadi, Cairo', format('1208: merchant owner got another shop''s address (%s)', coalesce(v,'<null>'));
  SELECT customer_latitude INTO vlat FROM public.deliveries WHERE id = r_done;
  SELECT customer_longitude INTO vlon FROM public.deliveries WHERE id = r_done;
  ASSERT abs(vlat - 30.12) < 0.0001 AND abs(vlon - 31.23) < 0.0001,
    format('1208: merchant owner got another shop''s exact coordinates (%s,%s)', vlat, vlon);
  SELECT notes INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v IS NULL, format('1208: merchant owner got another shop''s notes (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', mst_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mst_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_name INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = '', format('1208: active staff got another shop''s name (%s)', coalesce(v,'<null>'));
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = 'Maadi, Cairo', format('1208: active staff got another shop''s address (%s)', coalesce(v,'<null>'));
  SELECT customer_latitude INTO vlat FROM public.deliveries WHERE id = r_done;
  SELECT customer_longitude INTO vlon FROM public.deliveries WHERE id = r_done;
  ASSERT abs(vlat - 30.12) < 0.0001 AND abs(vlon - 31.23) < 0.0001,
    format('1208: active staff got another shop''s exact coordinates (%s,%s)', vlat, vlon);
  SELECT notes INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v IS NULL, format('1208: active staff got another shop''s notes (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- C. an active admin whose scope does not cover the delivery stays masked.
  PERFORM set_config('request.jwt.claim.sub', oadm_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',oadm_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_done;
  ASSERT v = 'Maadi, Cairo', format('1208: out-of-scope admin got the address (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- D. definition and ACL
  SELECT pg_get_viewdef('public.deliveries'::regclass) INTO v;
  ASSERT (length(v) - length(replace(v, 'IS NOT TRUE', ''))) / length('IS NOT TRUE') = 5,
    '1208: the five party conditions are not in the viewdef';
  ASSERT position('_admin_write_scope' in v) > 0, '1208: viewdef lost the row-scoped admin branch';
  ASSERT position('_merchant_region_id' in v) > 0, '1208: viewdef lost the region argument';
  ASSERT position('user_id = auth.uid()' in v) > 0, '1208: viewdef lost the assigned-driver branch';
  ASSERT position('_offer_area_only' in v) > 0, '1208: viewdef lost the 577 address mask';
  ASSERT position('COALESCE(r.recipient_phone, u.phone, ''''::text)' in v) > 0,
    '1208: viewdef lost 653''s phone expression';
  ASSERT has_table_privilege('authenticated','public.deliveries','SELECT')
     AND NOT has_table_privilege('anon','public.deliveries','SELECT'),
    '1208: deliveries ACL moved (authenticated SELECT kept, anon refused)';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update'),
    '1208: deliveries_view_update trigger missing';
END $$;

DROP POLICY rides_1208_test_permissive_read ON public.rides;

ROLLBACK;
