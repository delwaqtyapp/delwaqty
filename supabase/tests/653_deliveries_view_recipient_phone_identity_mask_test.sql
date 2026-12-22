-- Run after 577 + 653. Fixtures rolled back.
-- Verifies:
--   A. the mask holds on its own: with a deliberately permissive rides SELECT
--      policy in place (the "future policy regression" this migration guards
--      against), a caller who is not a party to the delivery reads the row and
--      still gets '' for customer_phone, while the assigned driver and the
--      rider keep the real number;
--   B. the assigned driver keeps the number after acceptance (no regression on
--      the delivery calling flow), and the rider keeps it while the ride is
--      still 'searching' (577's rider exemption);
--   C. the admin branch is behavioural, both ways: the platform owner and a
--      country-level admin (in scope for every region) see the number, while an
--      active admin whose only assignment does not cover the delivery's region
--      gets ''. These deliveries carry no merchant, so the region under test is
--      the root region that _ops_scope_region(NULL) resolves to;
--   D. the view definition carries the identity branches and lost the
--      status-only customer_phone rule; the ACL and trigger are intact.
BEGIN;

-- A caller who can read any rides row, standing in for a future/scoped policy
-- that admits more than a party to the delivery.
CREATE POLICY rides_653_test_permissive_read ON public.rides
  AS PERMISSIVE FOR SELECT TO authenticated USING (true);

DO $$
DECLARE
  rider   uuid := gen_random_uuid();
  dr_u    uuid := gen_random_uuid();
  oth_u   uuid := gen_random_uuid();
  own_u   uuid := gen_random_uuid();
  cadm_u  uuid := gen_random_uuid();
  oadm_u  uuid := gen_random_uuid();
  dr      uuid := gen_random_uuid();
  r_match uuid := gen_random_uuid();
  r_search uuid := gen_random_uuid();
  o_id    uuid;
  o_id2   uuid;
  root_r  uuid;
  leaf_r  uuid := gen_random_uuid();
  v text;
  n int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid'
      FROM unnest(ARRAY[rider,dr_u,oth_u,own_u,cadm_u,oadm_u]) z;
  INSERT INTO public.users(id,email,role)
    SELECT z, z::text||'@x.invalid','customer'
      FROM unnest(ARRAY[rider,dr_u,oth_u,own_u,cadm_u,oadm_u]) z
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.drivers(id,user_id,full_name) VALUES (dr, dr_u, 'f653');

  -- The view admits a row when ride_type = 'delivery' OR order_id IS NOT NULL.
  -- ride_type itself must stay inside rides_ride_type_check
  -- (motorcycle/tuk_tuk/tricycle/car), so this fixture is a courier ride with a
  -- real order behind it, which is what a delivery ride looks like in prod.
  INSERT INTO public.orders(user_id,status,subtotal,total_amount,payment_status)
  VALUES (rider,'confirmed',25,25,'pending')
  RETURNING id INTO o_id;
  -- one order per delivery ride: rides_one_active_delivery_per_order is unique
  INSERT INTO public.orders(user_id,status,subtotal,total_amount,payment_status)
  VALUES (rider,'pending',20,20,'pending')
  RETURNING id INTO o_id2;

  INSERT INTO public.rides(id,rider_id,driver_id,ride_type,service_type,status,fare,
                            recipient_name,recipient_phone,order_id,
                            pickup_latitude,pickup_longitude,pickup_address,
                            dropoff_latitude,dropoff_longitude,dropoff_address,dropoff_notes)
  VALUES
    (r_match, rider, dr, 'motorcycle', 'courier', 'matched', 25, 'Recip', '01000000653', o_id,
     30.55555555, 31.66666666, '3 Pick St, Nasr City, Cairo',
     30.12345678, 31.23456789, '12 Some St, Maadi, Cairo', 'call 01999999999'),
    (r_search, rider, NULL, 'motorcycle', 'courier', 'searching', 20, 'Recip2', '01000000654', o_id2,
     30.55555555, 31.66666666, '3 Pick St, Nasr City, Cairo',
     30.12345678, 31.23456789, '12 Some St, Maadi, Cairo', 'note 2');

  -- Admin fixtures. _is_owner_uid reads users.role; _is_active_admin_uid needs
  -- users.role='admin' plus an active admin_management row; country scope is an
  -- assignment to a root region with scope='descendants'.
  UPDATE public.users SET role='owner' WHERE id = own_u;
  UPDATE public.users SET role='admin' WHERE id IN (cadm_u, oadm_u);

  SELECT r.id INTO root_r FROM public.regions r
   WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1;
  IF root_r IS NULL THEN
    root_r := gen_random_uuid();
    INSERT INTO public.regions(id,code,type,name_ar,parent_region_id)
    VALUES (root_r,'ZZ653ROOT','country','653 root',NULL);
  END IF;
  INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id)
  VALUES (leaf_r,'ZZ653LEAF','area','653 leaf','zz653leaf',root_r);

  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active)
  VALUES (cadm_u, own_u, true), (oadm_u, own_u, true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope)
  VALUES (cadm_u, root_r, 'descendants'),   -- country level: every region
         (oadm_u, leaf_r, 'self');          -- that one area only

  -- A. a non-party reads the row through the permissive policy and is masked
  PERFORM set_config('request.jwt.claim.sub', oth_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',oth_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.rides WHERE id = r_match;
  ASSERT n = 1, format('653: fixture policy did not admit the row (%s)', n);
  SELECT customer_phone INTO v FROM public.deliveries WHERE id = r_match;
  ASSERT v = '', format('653: non-party got the recipient phone (%s)', coalesce(v,'<null>'));
  SELECT customer_name INTO v FROM public.deliveries WHERE id = r_match;
  -- 1208 masks the name by identity, so a non-party reads '' here. This assertion used
  -- to expect 'Recip': the name was left on 577's status rule alone, and the decision
  -- to mask it - with 577's searching window kept as the first branch - is recorded in
  -- 1208's header. A party's name is unchanged and 1208's own test asserts it.
  ASSERT v = '', format('653: non-party got the recipient name (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- C1. the platform owner sees the number on a delivery they are not party to
  PERFORM set_config('request.jwt.claim.sub', own_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_phone INTO v FROM public.deliveries WHERE id = r_match;
  ASSERT v = '01000000653', format('653: owner did not get the phone (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- C2. an in-scope (country-level) admin sees the number
  PERFORM set_config('request.jwt.claim.sub', cadm_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cadm_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_phone INTO v FROM public.deliveries WHERE id = r_match;
  ASSERT v = '01000000653', format('653: in-scope admin did not get the phone (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- C3. an active admin outside the delivery's region stays masked
  PERFORM set_config('request.jwt.claim.sub', oadm_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',oadm_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_phone INTO v FROM public.deliveries WHERE id = r_match;
  ASSERT v = '', format('653: out-of-scope admin got the phone (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- B1. the assigned driver keeps the number after acceptance
  PERFORM set_config('request.jwt.claim.sub', dr_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',dr_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_phone INTO v FROM public.deliveries WHERE id = r_match;
  ASSERT v = '01000000653', format('653: assigned driver lost the phone (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- B2. the rider keeps the number, including while the ride is 'searching'
  PERFORM set_config('request.jwt.claim.sub', rider::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',rider,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_phone INTO v FROM public.deliveries WHERE id = r_match;
  ASSERT v = '01000000653', format('653: rider lost the phone on a matched ride (%s)', coalesce(v,'<null>'));
  SELECT customer_phone INTO v FROM public.deliveries WHERE id = r_search;
  ASSERT v = '01000000654', format('653: rider lost the phone on a searching ride (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- A2. a non-party is masked on the searching ride too (577 branch preserved)
  PERFORM set_config('request.jwt.claim.sub', oth_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',oth_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT customer_phone INTO v FROM public.deliveries WHERE id = r_search;
  ASSERT v = '', format('653: non-party got the phone on a searching ride (%s)', coalesce(v,'<null>'));
  SELECT delivery_address INTO v FROM public.deliveries WHERE id = r_search;
  ASSERT v = 'Maadi, Cairo', format('653: 577 area mask lost (%s)', coalesce(v,'<null>'));
  PERFORM set_config('role','none',true);

  -- D. definition and ACL
  SELECT pg_get_viewdef('public.deliveries'::regclass) INTO v;
  ASSERT position('_admin_write_scope' in v) > 0, '653: viewdef lost the row-scoped admin branch';
  ASSERT position('_merchant_region_id' in v) > 0, '653: viewdef lost the region argument';
  ASSERT position('user_id = auth.uid()' in v) > 0, '653: viewdef lost the assigned-driver branch';
  ASSERT position('_offer_area_only' in v) > 0, '653: viewdef lost the 577 address mask';
  -- 966 revokes UPDATE from authenticated and leaves SELECT, so this pin now
  -- asserts the closed door rather than the open one. service_role keeps UPDATE:
  -- the trigger below still guards every write that reaches the view.
  ASSERT has_table_privilege('authenticated','public.deliveries','SELECT')
     AND NOT has_table_privilege('authenticated','public.deliveries','UPDATE')
     AND NOT has_table_privilege('anon','public.deliveries','SELECT')
     AND has_table_privilege('service_role','public.deliveries','UPDATE'),
    '653: deliveries ACL moved (966: authenticated SELECT only, service_role UPDATE kept)';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update'),
    '653: deliveries_view_update trigger missing';
END $$;

DROP POLICY rides_653_test_permissive_read ON public.rides;

ROLLBACK;
