-- Run after 788. Fixtures rolled back.
-- Verifies:
--   A. structure: orders carries recipient_name and NOT recipient_phone, the
--      phone lives in order_recipient_phones (RLS on, one policy, no client
--      write grant), create_order is the single 12-arg function (the 10-arg is
--      gone) and executable by authenticated only, and the delivery_contact_reason
--      helper is not executable by authenticated.
--   B. an account with no phone and no contact phone cannot order a delivery:
--      RECIPIENT_PHONE_REQUIRED, and nothing is written.
--   C. an account that only gave a contact phone at sign-up can order, the order
--      carries the name, and the number is in the private table - the captain
--      has someone to call.
--   D. the typed recipient wins over the profile, and a garbage number is
--      refused rather than stored.
--   E. the 'User' placeholder name is refused unless a real name is given.
--   E2. a landline number is refused: the number must be an Egyptian mobile
--      (010/011/012/015), typed or from the profile.
--   F. dispatch puts the order's recipient on the ride, and the privacy rule
--      holds: the shop that owns the order cannot read the number, the customer
--      can, and the assigned captain can only while the order is live.
--   G. the direct-delivery RPC refuses a caller with no usable number.
--   H. the helper answers for a real account (as the owner, not as a client).

BEGIN;

DO $$
DECLARE
  cust_nophone uuid := gen_random_uuid();
  cust_contact  uuid := gen_random_uuid();
  cust_landline uuid := gen_random_uuid();
  m_owner       uuid := gen_random_uuid();
  cap_user      uuid := gen_random_uuid();
  m_id          uuid := gen_random_uuid();
  p_id          uuid := gen_random_uuid();
  cap_id        uuid := gen_random_uuid();
  v_err   text;
  v_res   jsonb;
  v_order uuid;
  v_phone text;
  v_name  text;
  v_def   text;
  v_n     int;
  lat numeric := 30.04440000;
  lng numeric := 31.23570000;
BEGIN
  -- ─── fixtures ──────────────────────────────────────────────────────────
  -- handle_new_user creates the public.users row from the auth.users insert,
  -- so the profile fields must be written with DO UPDATE, not DO NOTHING.
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[cust_nophone,cust_contact,cust_landline,m_owner,cap_user]) z;
  INSERT INTO public.users(id,email,role,full_name,phone,contact_phone)
  VALUES
    (cust_nophone, cust_nophone::text||'@x.invalid', 'customer', 'User', NULL, NULL),
    (cust_contact, cust_contact::text||'@x.invalid', 'customer', 'zz788 منى', NULL, '+201012345678'),
    (cust_landline, cust_landline::text||'@x.invalid','customer', 'zz788 landline', '+201312345678', NULL),
    (m_owner,      m_owner::text||'@x.invalid',      'customer', 'zz788 owner', NULL, NULL),
    (cap_user,     cap_user::text||'@x.invalid',     'driver',   'zz788 captain', NULL, NULL)
  ON CONFLICT (id) DO UPDATE
    SET role = EXCLUDED.role,
        full_name = EXCLUDED.full_name,
        phone = EXCLUDED.phone,
        contact_phone = EXCLUDED.contact_phone;

  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m_id, m_owner, 'zz788 shop', 'active', true, lat, lng, 10);
  INSERT INTO public.products(id,merchant_id,name,name_ar,price,is_available,stock_quantity,category)
  VALUES (p_id, m_id, 'zz788 item', 'zz788 صنف', 25, true, 10, 'zz788-bakery');

  -- ─── A. structure ──────────────────────────────────────────────────────
  -- These read the qual only. The single policy on this table is a SELECT policy today, so there
  -- is no WITH CHECK to miss; if a FOR ALL policy ever joins this table, with_check has to join
  -- the predicate too, or the assertion measures half the policy.
  ASSERT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid='public.orders'::regclass
                    AND attname='recipient_name' AND NOT attisdropped),
    '788: orders.recipient_name is missing';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_attribute
                      WHERE attrelid='public.orders'::regclass
                        AND attname='recipient_phone' AND NOT attisdropped),
    '788: orders.recipient_phone exists - a merchant can read every order row of its shop';
  ASSERT to_regclass('public.order_recipient_phones') IS NOT NULL,
    '788: order_recipient_phones is missing';
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid='public.order_recipient_phones'::regclass),
    '788: order_recipient_phones has no row level security';
  ASSERT (SELECT count(*) FROM pg_policy WHERE polrelid='public.order_recipient_phones'::regclass) = 1,
    '788: order_recipient_phones carries an unexpected policy set';
  -- The count above passes for one USING (true) policy; the qual is what confines the table.
  ASSERT EXISTS (SELECT 1 FROM pg_policy
                  WHERE polrelid='public.order_recipient_phones'::regclass
                    AND polcmd='r'
                    AND position('_order_recipient_phone_visible' in pg_get_expr(polqual,polrelid)) > 0),
    '788: the one policy on order_recipient_phones is not the visibility predicate';
  ASSERT NOT has_table_privilege('anon','public.order_recipient_phones','SELECT'),
    '788: anon can read order_recipient_phones';
  ASSERT has_table_privilege('authenticated','public.order_recipient_phones','SELECT'),
    '788: authenticated cannot read its own recipient row';
  ASSERT NOT has_table_privilege('authenticated','public.order_recipient_phones','INSERT')
     AND NOT has_table_privilege('authenticated','public.order_recipient_phones','UPDATE')
     AND NOT has_table_privilege('authenticated','public.order_recipient_phones','DELETE'),
    '788: a client can write order_recipient_phones';
  ASSERT to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)') IS NOT NULL,
    '788: the 12-arg create_order is missing';
  ASSERT to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NULL,
    '788: the 10-arg create_order survived - PostgREST would see two overloads';
  ASSERT has_function_privilege('authenticated',
           'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)','EXECUTE'),
    '788: authenticated cannot execute create_order';
  ASSERT NOT has_function_privilege('anon',
           'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)','EXECUTE'),
    '788: create_order is executable by anon';
  ASSERT to_regprocedure('public.delivery_contact_reason(uuid)') IS NOT NULL,
    '788: the delivery_contact_reason helper is missing';
  ASSERT NOT has_function_privilege('anon','public.delivery_contact_reason(uuid)','EXECUTE'),
    '788: the helper is executable by anon';
  ASSERT NOT has_function_privilege('authenticated','public.delivery_contact_reason(uuid)','EXECUTE'),
    '788: any signed-in caller can probe delivery_contact_reason for a known account id';
  v_def := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure);
  ASSERT position('RECIPIENT_PHONE_REQUIRED' in v_def) > 0
     AND position('RECIPIENT_NAME_REQUIRED' in v_def) > 0,
    '788: create_order carries no recipient guard';
  ASSERT position('672: platform-wide fallback' in v_def) > 0,
    '788: create_order lost the 672 reach fallback';
  ASSERT position('checkout_group_id' in v_def) > 0,
    '788: create_order lost the 673 checkout group';
  ASSERT position('order_recipient_phones' in v_def) > 0,
    '788: create_order does not store the number in the private table';

  -- ─── B. no phone anywhere: no order ────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', cust_nophone::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_nophone,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  v_err := null;
  BEGIN
    PERFORM public.create_order(
      m_id,
      jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
      'zz788 near', lat + 0.001, lng, 'cash', null, null, 'zz788-k1');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'RECIPIENT_PHONE_REQUIRED',
    format('788: a phone-less account ordered (%s)', coalesce(v_err,'<no error>'));
  ASSERT (SELECT count(*) FROM public.orders WHERE user_id = cust_nophone) = 0,
    '788: the refused order still wrote a row';

  -- the 'User' placeholder is refused as a name, with a real number typed
  v_err := null;
  BEGIN
    PERFORM public.create_order(
      m_id,
      jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
      'zz788 near', lat + 0.001, lng, 'cash', null, null, 'zz788-k2',
      NULL, NULL, '+201012345679');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'RECIPIENT_NAME_REQUIRED',
    format('788: a User-named account ordered (%s)', coalesce(v_err,'<no error>'));

  -- 788 review: the number must be a MOBILE. '+201312345678' is 013 - a
  -- landline area code - and passes the old shape check while no captain can
  -- reach it.
  PERFORM set_config('request.jwt.claim.sub', cust_landline::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_landline,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  v_err := null;
  BEGIN
    PERFORM public.create_order(
      m_id,
      jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
      'zz788 near', lat + 0.001, lng, 'cash', null, null, 'zz788-k2b');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'RECIPIENT_PHONE_REQUIRED',
    format('788: a landline passed the reachability check (%s)', coalesce(v_err,'<no error>'));

  -- and the typed number must be a mobile too, not only the profile one
  v_err := null;
  BEGIN
    PERFORM public.create_order(
      m_id,
      jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
      'zz788 near', lat + 0.001, lng, 'cash', null, null, 'zz788-k2c',
      NULL, 'zz788 منى', '01312345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'RECIPIENT_PHONE_REQUIRED',
    format('788: a typed landline passed the reachability check (%s)', coalesce(v_err,'<no error>'));

  PERFORM set_config('role','none',true);

  -- ─── C. contact phone from sign-up is enough ───────────────────────────
  PERFORM set_config('request.jwt.claim.sub', cust_contact::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_contact,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  v_res := public.create_order(
    m_id,
    jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
    'zz788 near', lat + 0.001, lng, 'cash', null, null, 'zz788-k3');
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('788: a contact-phone account could not order (%s)', v_res::text);
  v_order := (v_res->>'order_id')::uuid;
  PERFORM set_config('role','none',true);

  SELECT o.recipient_name INTO v_name FROM public.orders o WHERE o.id = v_order;
  ASSERT v_name = 'zz788 منى',
    format('788: the order recipient name is %s', coalesce(v_name,'<null>'));
  SELECT p.phone INTO v_phone FROM public.order_recipient_phones p WHERE p.order_id = v_order;
  ASSERT v_phone = '+201012345678',
    format('788: the stored recipient phone is %s', coalesce(v_phone,'<null>'));

  -- ─── D. the typed recipient wins; garbage is refused ───────────────────
  PERFORM set_config('request.jwt.claim.sub', cust_contact::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_contact,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  v_res := public.create_order(
    m_id,
    jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
    'zz788 near', lat + 0.001, lng, 'cash', null, null, 'zz788-k4',
    NULL, 'zz788 الجارة', '01099998888');
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('788: an explicit recipient could not order (%s)', v_res::text);

  v_err := null;
  BEGIN
    PERFORM public.create_order(
      m_id,
      jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
      'zz788 near', lat + 0.001, lng, 'cash', null, null, 'zz788-k5',
      NULL, 'zz788 bad', '12345');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'RECIPIENT_PHONE_REQUIRED',
    format('788: a five-digit number was accepted (%s)', coalesce(v_err,'<no error>'));
  PERFORM set_config('role','none',true);

  SELECT o.recipient_name, p.phone INTO v_name, v_phone
    FROM public.orders o
    JOIN public.order_recipient_phones p ON p.order_id = o.id
   WHERE o.idempotency_key = 'zz788-k4';
  ASSERT v_name = 'zz788 الجارة',
    format('788: the typed name did not win (%s)', coalesce(v_name,'<null>'));
  ASSERT v_phone = '+201099998888',
    format('788: the typed phone was not normalized (%s)', coalesce(v_phone,'<null>'));

  -- ─── F. dispatch carries the order's recipient onto the ride ───────────
  PERFORM set_config('request.jwt.claim.sub', m_owner::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',m_owner,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  v_res := public.merchant_dispatch_order_driver(v_order);
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('788: dispatch failed (%s)', v_res::text);

  -- the privacy rule: the shop that owns the order cannot read the number
  SELECT count(*) INTO v_n FROM public.order_recipient_phones WHERE order_id = v_order;
  ASSERT v_n = 0,
    format('788: the merchant read the recipient phone (%s rows)', v_n);
  PERFORM set_config('role','none',true);

  SELECT count(*) INTO v_n
    FROM public.rides r
   WHERE r.order_id = v_order
     AND r.recipient_phone = '+201012345678'
     AND r.recipient_name = 'zz788 منى';
  ASSERT v_n = 1,
    format('788: the ride did not carry the order recipient (%s rows)', v_n);

  -- the customer can read their own recipient number
  PERFORM set_config('request.jwt.claim.sub', cust_contact::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_contact,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO v_n FROM public.order_recipient_phones WHERE order_id = v_order;
  ASSERT v_n = 1,
    format('788: the customer cannot read the number they typed (%s rows)', v_n);
  PERFORM set_config('role','none',true);

  -- the assigned captain can read it while the order is live, and not after
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (cap_id, cap_user, 'zz788 captain', true, true, 'verified');
  UPDATE public.rides SET driver_id = cap_id WHERE order_id = v_order;

  PERFORM set_config('request.jwt.claim.sub', cap_user::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cap_user,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO v_n FROM public.order_recipient_phones WHERE order_id = v_order;
  ASSERT v_n = 1,
    format('788: the assigned captain cannot read the number he must call (%s rows)', v_n);
  PERFORM set_config('role','none',true);

  UPDATE public.orders SET status = 'cancelled' WHERE id = v_order;
  PERFORM set_config('request.jwt.claim.sub', cap_user::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cap_user,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO v_n FROM public.order_recipient_phones WHERE order_id = v_order;
  ASSERT v_n = 0,
    format('788: the captain still reads a finished order''s number (%s rows)', v_n);
  PERFORM set_config('role','none',true);

  -- ─── G. the direct-delivery path ───────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', cust_nophone::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_nophone,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  v_res := public.request_courier_delivery(
    lat, lng, 'zz788 pickup', lat + 0.01, lng, 'zz788 dropoff', 'zz788 parcel', null, 'standard');
  ASSERT COALESCE((v_res->>'ok')::boolean, true) = false,
    '788: a phone-less rider created a courier delivery';
  ASSERT v_res->>'reason' = 'RECIPIENT_PHONE_REQUIRED',
    format('788: the courier refusal reason is %s', coalesce(v_res->>'reason','<null>'));
  PERFORM set_config('role','none',true);

  -- ─── H. the helper answers for a real account (as the owner) ───────────
  ASSERT public.delivery_contact_reason(cust_contact) IS NULL,
    '788: a reachable account is reported unreachable';
  ASSERT public.delivery_contact_reason(cust_nophone) = 'RECIPIENT_PHONE_REQUIRED',
    '788: the helper does not report the missing phone';
END
$$;

ROLLBACK;
