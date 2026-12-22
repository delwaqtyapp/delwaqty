-- 1393: the sign-up number stays off the ride, and the gate it was stripped
-- behind still stands - proven by calling the thing, not by reading it.
--
-- The defect is one term: 788's dispatch patch ends the coalesce filling
-- rides.recipient_phone with users.contact_phone, and the assigned captain reads
-- that column (581:36-37, 653:174-183). So the assertions below dispatch real
-- orders and read the ride the captain would read: an order whose number is
-- stored carries it, an order with only a profile phone carries that, and an
-- order with nothing but a sign-up contact phone carries no number at all.
-- World 2 rebuilds 788's leak by hand and proves the same dispatch then puts
-- the sign-up number on the ride (red), re-runs the carrier, and proves the
-- next dispatch does not (green). A carrier whose strip anchors had quietly
-- moved would refuse in world 2 instead of healing, and this file would say so.
--
-- Confinement of order_recipient_phones by caller (merchant 0 rows, customer
-- 1, assigned captain 1 while live) is 788's test, section F; this file covers
-- the leak 1393 exists to close and the gate behaviour around it. Everything
-- runs in one transaction that rolls back.
BEGIN;

DO $$
DECLARE
  cust_signup  uuid := gen_random_uuid();
  cust_profile uuid := gen_random_uuid();
  cust_nophone uuid := gen_random_uuid();
  m_owner      uuid := gen_random_uuid();
  m_id         uuid := gen_random_uuid();
  p_id         uuid := gen_random_uuid();
  v_err   text;
  v_res   jsonb;
  v_order uuid;
  v_phone text;
  v_ride_phone text;
  lat numeric := 30.04440000;
  lng numeric := 31.23570000;
BEGIN
  -- ─── fixtures ──────────────────────────────────────────────────────────
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[cust_signup,cust_profile,cust_nophone,m_owner]) z;
  INSERT INTO public.users(id,email,role,full_name,phone,contact_phone)
  VALUES
    (cust_signup,  cust_signup::text||'@x.invalid',  'customer', 'zz1393 منى',    NULL,            '+201011122233'),
    (cust_profile, cust_profile::text||'@x.invalid', 'customer', 'zz1393 سامي',   '+201044455566', '+201077788899'),
    (cust_nophone, cust_nophone::text||'@x.invalid', 'customer', 'zz1393 بلا رقم', NULL,            NULL),
    (m_owner,      m_owner::text||'@x.invalid',      'customer', 'zz1393 owner',  NULL,            NULL)
  ON CONFLICT (id) DO UPDATE
    SET role = EXCLUDED.role,
        full_name = EXCLUDED.full_name,
        phone = EXCLUDED.phone,
        contact_phone = EXCLUDED.contact_phone;

  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m_id, m_owner, 'zz1393 shop', 'active', true, lat, lng, 10);
  INSERT INTO public.products(id,merchant_id,name,name_ar,price,is_available,stock_quantity,category)
  VALUES (p_id, m_id, 'zz1393 item', 'zz1393 صنف', 25, true, 10, 'zz1393-bakery');

  -- ─── A. the surface the gate confines (ACLs and catalog, as 788 asserts) ─
  ASSERT NOT EXISTS (SELECT 1 FROM pg_attribute
                      WHERE attrelid = 'public.orders'::regclass
                        AND attname = 'recipient_phone' AND NOT attisdropped),
    '1393: orders.recipient_phone exists - the shop could read a customer number';
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.order_recipient_phones'::regclass),
    '1393: order_recipient_phones has no row level security';
  ASSERT NOT has_table_privilege('anon', 'public.order_recipient_phones', 'SELECT'),
    '1393: anon can read order_recipient_phones';
  ASSERT has_table_privilege('authenticated', 'public.order_recipient_phones', 'SELECT'),
    '1393: authenticated cannot read its own recipient row';
  ASSERT NOT has_table_privilege('authenticated', 'public.order_recipient_phones', 'INSERT')
     AND NOT has_table_privilege('authenticated', 'public.order_recipient_phones', 'UPDATE')
     AND NOT has_table_privilege('authenticated', 'public.order_recipient_phones', 'DELETE'),
    '1393: a client can write order_recipient_phones';
  ASSERT to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)') IS NOT NULL,
    '1393: the 12-arg create_order is missing';
  ASSERT to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NULL,
    '1393: the 10-arg create_order survived - PostgREST would see two overloads';
  ASSERT NOT has_function_privilege('authenticated', 'public.delivery_contact_reason(uuid)', 'EXECUTE'),
    '1393: any signed-in caller can probe delivery_contact_reason for a known account id';

  -- ─── B. the gate still refuses, and still accepts the sign-up number ───
  -- A delivery with no reachable number is refused and writes nothing.
  PERFORM set_config('request.jwt.claim.sub', cust_nophone::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_nophone,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := null;
  BEGIN
    PERFORM public.create_order(
      m_id,
      jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
      'zz1393 near', lat + 0.001, lng, 'cash', null, null, 'zz1393-k1');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'RECIPIENT_PHONE_REQUIRED',
    format('1393: a phone-less account ordered (%s)', coalesce(v_err,'<no error>'));
  ASSERT (SELECT count(*) FROM public.orders WHERE user_id = cust_nophone) = 0,
    '1393: the refused order still wrote a row';
  PERFORM set_config('role','none',true);

  -- The creation-time fallback stands: the sign-up number becomes the order's
  -- own recipient phone, stored where the shop cannot read it. This is the
  -- number the order carries to its captain by design - the strip removes it
  -- only from orders that never stored one.
  PERFORM set_config('request.jwt.claim.sub', cust_signup::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_signup,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.create_order(
    m_id,
    jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
    'zz1393 near', lat + 0.001, lng, 'cash', null, null, 'zz1393-k2');
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: a sign-up-number account could not order (%s)', v_res::text);
  v_order := (v_res->>'order_id')::uuid;
  PERFORM set_config('role','none',true);
  SELECT p.phone INTO v_phone FROM public.order_recipient_phones p WHERE p.order_id = v_order;
  ASSERT v_phone = '+201011122233',
    format('1393: the stored recipient phone is %s, not the sign-up number the gate accepted', coalesce(v_phone,'<null>'));

  -- ─── C. dispatch: the stored number reaches the ride ───────────────────
  PERFORM set_config('request.jwt.claim.sub', m_owner::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',m_owner,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_dispatch_order_driver(v_order);
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: dispatch failed (%s)', v_res::text);
  PERFORM set_config('role','none',true);
  SELECT r.recipient_phone INTO v_ride_phone FROM public.rides r WHERE r.order_id = v_order;
  ASSERT v_ride_phone = '+201011122233',
    format('1393: the ride carries %s, not the stored order number', coalesce(v_ride_phone,'<null>'));

  -- ─── D. dispatch: a pre-788 order gets no sign-up number ───────────────
  -- Build the leak's exact case: an order with no stored recipient phone,
  -- from an account whose only number is the sign-up contact phone. The
  -- order is created through the gate, then its stored row is removed to
  -- stand where a pre-788 order stands.
  PERFORM set_config('request.jwt.claim.sub', cust_signup::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_signup,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.create_order(
    m_id,
    jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
    'zz1393 near', lat + 0.001, lng, 'cash', null, null, 'zz1393-k3');
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: the pre-788 stand-in order could not be created (%s)', v_res::text);
  v_order := (v_res->>'order_id')::uuid;
  PERFORM set_config('role','none',true);
  DELETE FROM public.order_recipient_phones WHERE order_id = v_order;

  PERFORM set_config('request.jwt.claim.sub', m_owner::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',m_owner,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_dispatch_order_driver(v_order);
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: dispatch of the pre-788 stand-in failed (%s)', v_res::text);
  PERFORM set_config('role','none',true);
  SELECT r.recipient_phone INTO v_ride_phone FROM public.rides r WHERE r.order_id = v_order;
  ASSERT v_ride_phone IS NULL,
    format('1393: the ride carries %s - a sign-up number the customer never gave this order reached the captain', coalesce(v_ride_phone,'<null>'));

  -- The profile fallback stands: with no stored number, the profile phone -
  -- never the contact phone behind it - is what the ride carries.
  PERFORM set_config('request.jwt.claim.sub', cust_profile::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_profile,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.create_order(
    m_id,
    jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
    'zz1393 near', lat + 0.001, lng, 'cash', null, null, 'zz1393-k4');
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: the profile stand-in order could not be created (%s)', v_res::text);
  v_order := (v_res->>'order_id')::uuid;
  PERFORM set_config('role','none',true);
  DELETE FROM public.order_recipient_phones WHERE order_id = v_order;

  PERFORM set_config('request.jwt.claim.sub', m_owner::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',m_owner,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_dispatch_order_driver(v_order);
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: dispatch of the profile stand-in failed (%s)', v_res::text);
  PERFORM set_config('role','none',true);
  SELECT r.recipient_phone INTO v_ride_phone FROM public.rides r WHERE r.order_id = v_order;
  ASSERT v_ride_phone = '+201044455566',
    format('1393: the ride carries %s, not the profile phone', coalesce(v_ride_phone,'<null>'));

  -- ─── E. the direct-delivery path still refuses a phone-less rider ──────
  PERFORM set_config('request.jwt.claim.sub', cust_nophone::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_nophone,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.request_courier_delivery(
    lat, lng, 'zz1393 pickup', lat + 0.01, lng, 'zz1393 dropoff', 'zz1393 parcel', null, 'standard');
  ASSERT COALESCE((v_res->>'ok')::boolean, true) = false,
    '1393: a phone-less rider created a courier delivery';
  ASSERT v_res->>'reason' = 'RECIPIENT_PHONE_REQUIRED',
    format('1393: the courier refusal reason is %s', coalesce(v_res->>'reason','<null>'));
  PERFORM set_config('role','none',true);
END
$$;

-- ── world 2 (red): 788's leak, rebuilt by hand ──────────────────────────────
-- Splice the account-phone term back into the ride write exactly as 788 left
-- it, prove by dispatch that the sign-up number reaches the ride, then run
-- the carrier and prove by dispatch that it no longer does.
DO $$
DECLARE
  v_def text;
  v_new text;
  v_cust_new text := E'  -- 788: the recipient on the order wins; the profile is the fallback for orders\n  -- created before this migration. The account phone is deliberately absent from both: the\n  -- captain assigned to the ride reads rides.recipient_phone (581:36-37, 653:174-183), so a\n  -- sign-up number the customer never gave for this order must not be written into it.\n  SELECT full_name, phone INTO v_customer\n';
  v_rep text := E'      -- 788: the recipient on the order wins; the profile is the fallback\n'
             || E'      -- for orders created before this migration. No account-phone term: see\n'
             || E'      -- the header of 1393.\n'
             || E'      coalesce(nullif(btrim(v_order.recipient_name), \'\'), v_customer.full_name),\n'
             || E'      coalesce((select p.phone from public.order_recipient_phones p\n'
             || E'                  where p.order_id = v_order.id),\n'
             || E'               nullif(btrim(v_customer.phone), \'\')),\n';
  v_788_sel text := E'  -- 788: contact_phone is the sign-up fallback the recipient gate accepts too,\n  -- so a rider approved by the gate always leaves with a number.\n  SELECT full_name, phone, contact_phone INTO v_customer\n';
  v_788_rep text := E'      -- 788: the recipient on the order wins; the profile is the fallback\n'
                 || E'      -- for orders created before this migration.\n'
                 || E'      coalesce(nullif(btrim(v_order.recipient_name), \'\'), v_customer.full_name),\n'
                 || E'      coalesce((select p.phone from public.order_recipient_phones p\n'
                 || E'                  where p.order_id = v_order.id),\n'
                 || E'               nullif(btrim(v_customer.phone), \'\'),\n'
                 || E'               nullif(btrim(v_customer.contact_phone), \'\')),\n';
BEGIN
  v_def := pg_get_functiondef('public._cashier_order_dispatch_core(uuid)'::regprocedure);
  ASSERT (length(v_def) - length(replace(v_def, v_cust_new, ''))) / length(v_cust_new) = 1,
    '1393: the stripped select anchor is not unique, so the red world cannot be built';
  ASSERT (length(v_def) - length(replace(v_def, v_rep, ''))) / length(v_rep) = 1,
    '1393: the stripped recipient block is not unique, so the red world cannot be built';
  v_new := replace(v_def, v_cust_new, v_788_sel);
  v_new := replace(v_new, v_rep, v_788_rep);
  EXECUTE v_new;
END $$;

DO $$
DECLARE
  cust_signup uuid;
  m_owner uuid;
  m_id uuid;
  p_id uuid;
  v_res jsonb;
  v_order uuid;
  v_ride_phone text;
  lat numeric := 30.04440000;
  lng numeric := 31.23570000;
BEGIN
  SELECT id INTO cust_signup FROM public.users WHERE email LIKE '%@x.invalid' AND full_name = 'zz1393 منى';
  SELECT id INTO m_owner FROM public.users WHERE email LIKE '%@x.invalid' AND full_name = 'zz1393 owner';
  SELECT id INTO m_id FROM public.merchants WHERE name = 'zz1393 shop';
  SELECT id INTO p_id FROM public.products WHERE name = 'zz1393 item';

  PERFORM set_config('request.jwt.claim.sub', cust_signup::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_signup,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.create_order(
    m_id,
    jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
    'zz1393 near', lat + 0.001, lng, 'cash', null, null, 'zz1393-k5');
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: the red-world order could not be created (%s)', v_res::text);
  v_order := (v_res->>'order_id')::uuid;
  PERFORM set_config('role','none',true);
  DELETE FROM public.order_recipient_phones WHERE order_id = v_order;

  PERFORM set_config('request.jwt.claim.sub', m_owner::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',m_owner,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_dispatch_order_driver(v_order);
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: red-world dispatch failed (%s)', v_res::text);
  PERFORM set_config('role','none',true);
  SELECT r.recipient_phone INTO v_ride_phone FROM public.rides r WHERE r.order_id = v_order;
  ASSERT v_ride_phone = '+201011122233',
    format('1393: the red state did not read as red - the rebuilt leak put %s on the ride, so this test cannot prove the carrier strips it', coalesce(v_ride_phone,'<null>'));
  RAISE NOTICE '1393: red proven - with 788''s term restored, dispatch puts the sign-up number on the ride';
END $$;

\i supabase/migrations/1393_delivery_recipient_contact_gate.sql

DO $$
DECLARE
  cust_signup uuid;
  m_owner uuid;
  m_id uuid;
  p_id uuid;
  v_res jsonb;
  v_order uuid;
  v_ride_phone text;
  lat numeric := 30.04440000;
  lng numeric := 31.23570000;
BEGIN
  SELECT id INTO cust_signup FROM public.users WHERE email LIKE '%@x.invalid' AND full_name = 'zz1393 منى';
  SELECT id INTO m_owner FROM public.users WHERE email LIKE '%@x.invalid' AND full_name = 'zz1393 owner';
  SELECT id INTO m_id FROM public.merchants WHERE name = 'zz1393 shop';
  SELECT id INTO p_id FROM public.products WHERE name = 'zz1393 item';

  PERFORM set_config('request.jwt.claim.sub', cust_signup::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_signup,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.create_order(
    m_id,
    jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
    'zz1393 near', lat + 0.001, lng, 'cash', null, null, 'zz1393-k6');
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: the healed-world order could not be created (%s)', v_res::text);
  v_order := (v_res->>'order_id')::uuid;
  PERFORM set_config('role','none',true);
  DELETE FROM public.order_recipient_phones WHERE order_id = v_order;

  PERFORM set_config('request.jwt.claim.sub', m_owner::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',m_owner,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_dispatch_order_driver(v_order);
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: healed-world dispatch failed (%s)', v_res::text);
  PERFORM set_config('role','none',true);
  SELECT r.recipient_phone INTO v_ride_phone FROM public.rides r WHERE r.order_id = v_order;
  ASSERT v_ride_phone IS NULL,
    format('1393: after the carrier, the ride carries %s - the sign-up number still reaches the captain', coalesce(v_ride_phone,'<null>'));
END $$;

-- ── and the second run, which has to change nothing ─────────────────────────
\i supabase/migrations/1393_delivery_recipient_contact_gate.sql

DO $$
DECLARE
  cust_signup uuid;
  m_owner uuid;
  m_id uuid;
  p_id uuid;
  v_res jsonb;
  v_order uuid;
  v_ride_phone text;
  lat numeric := 30.04440000;
  lng numeric := 31.23570000;
BEGIN
  SELECT id INTO cust_signup FROM public.users WHERE email LIKE '%@x.invalid' AND full_name = 'zz1393 منى';
  SELECT id INTO m_owner FROM public.users WHERE email LIKE '%@x.invalid' AND full_name = 'zz1393 owner';
  SELECT id INTO m_id FROM public.merchants WHERE name = 'zz1393 shop';
  SELECT id INTO p_id FROM public.products WHERE name = 'zz1393 item';

  PERFORM set_config('request.jwt.claim.sub', cust_signup::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_signup,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.create_order(
    m_id,
    jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
    'zz1393 near', lat + 0.001, lng, 'cash', null, null, 'zz1393-k7');
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: the re-run order could not be created (%s)', v_res::text);
  v_order := (v_res->>'order_id')::uuid;
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', m_owner::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',m_owner,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_dispatch_order_driver(v_order);
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('1393: re-run dispatch failed (%s)', v_res::text);
  PERFORM set_config('role','none',true);
  SELECT r.recipient_phone INTO v_ride_phone FROM public.rides r WHERE r.order_id = v_order;
  ASSERT v_ride_phone = '+201011122233',
    format('1393: after re-applying the carrier, the ride carries %s, not the stored order number - the re-run moved something', coalesce(v_ride_phone,'<null>'));
END $$;

ROLLBACK;
