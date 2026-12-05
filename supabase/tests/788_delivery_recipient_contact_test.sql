-- Run after 788. Fixtures rolled back.
-- Verifies:
--   A. structure: orders carries recipient_name / recipient_phone, create_order
--      is the single 12-arg function (the 10-arg is gone), it is executable by
--      authenticated only, and the delivery_contact_reason helper exists.
--   B. an account with no phone and no contact phone cannot order:
--      RECIPIENT_PHONE_REQUIRED, and no order row is written.
--   C. an account that only gave a contact phone at sign-up can order, and the
--      order carries the normalized number - the captain has someone to call.
--   D. the typed recipient wins over the profile, and a garbage number is
--      refused rather than stored.
--   E. the 'User' placeholder name is refused unless a real name is given.
--   F. dispatch puts the order's recipient on the ride (the end-to-end proof:
--      the captain's screen reads the ride, not the profile).
--   G. the direct-delivery RPC refuses a caller with no usable number.
--   H. anon holds neither create_order nor the helper.

BEGIN;

DO $$
DECLARE
  cust_nophone uuid := gen_random_uuid();
  cust_contact  uuid := gen_random_uuid();
  m_owner       uuid := gen_random_uuid();
  m_id          uuid := gen_random_uuid();
  p_id          uuid := gen_random_uuid();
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
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[cust_nophone,cust_contact,m_owner]) z;
  INSERT INTO public.users(id,email,role,full_name,phone,contact_phone)
  VALUES
    (cust_nophone, cust_nophone::text||'@x.invalid', 'customer', 'User', NULL, NULL),
    (cust_contact, cust_contact::text||'@x.invalid', 'customer', 'zz788 منى', NULL, '+201012345678'),
    (m_owner,      m_owner::text||'@x.invalid',      'customer', 'zz788 owner', NULL, NULL)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m_id, m_owner, 'zz788 shop', 'active', true, lat, lng, 10);
  INSERT INTO public.products(id,merchant_id,name,name_ar,price,is_available,stock_quantity,category)
  VALUES (p_id, m_id, 'zz788 item', 'zz788 صنف', 25, true, 10, 'zz788-bakery');

  -- ─── A. structure ──────────────────────────────────────────────────────
  ASSERT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid='public.orders'::regclass
                    AND attname='recipient_name' AND NOT attisdropped),
    '788: orders.recipient_name is missing';
  ASSERT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid='public.orders'::regclass
                    AND attname='recipient_phone' AND NOT attisdropped),
    '788: orders.recipient_phone is missing';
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
  v_def := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure);
  ASSERT position('RECIPIENT_PHONE_REQUIRED' in v_def) > 0
     AND position('RECIPIENT_NAME_REQUIRED' in v_def) > 0,
    '788: create_order carries no recipient guard';
  ASSERT position('672: platform-wide fallback' in v_def) > 0,
    '788: create_order lost the 672 reach fallback';
  ASSERT position('checkout_group_id' in v_def) > 0,
    '788: create_order lost the 673 checkout group';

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
  SELECT recipient_phone, recipient_name INTO v_phone, v_name
    FROM public.orders WHERE id = v_order;
  ASSERT v_phone = '+201012345678',
    format('788: the order recipient phone is %s', coalesce(v_phone,'<null>'));
  ASSERT v_name = 'zz788 منى',
    format('788: the order recipient name is %s', coalesce(v_name,'<null>'));

  -- ─── D. the typed recipient wins; garbage is refused ───────────────────
  v_res := public.create_order(
    m_id,
    jsonb_build_array(jsonb_build_object('product_id', p_id, 'quantity', 1)),
    'zz788 near', lat + 0.001, lng, 'cash', null, null, 'zz788-k4',
    NULL, 'zz788 الجارة', '01099998888');
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('788: an explicit recipient could not order (%s)', v_res::text);
  SELECT recipient_phone, recipient_name INTO v_phone, v_name
    FROM public.orders WHERE id = (v_res->>'order_id')::uuid;
  ASSERT v_phone = '+201099998888',
    format('788: the typed phone was not normalized (%s)', coalesce(v_phone,'<null>'));
  ASSERT v_name = 'zz788 الجارة',
    format('788: the typed name did not win (%s)', coalesce(v_name,'<null>'));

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

  -- ─── F. dispatch carries the order's recipient onto the ride ───────────
  PERFORM set_config('request.jwt.claim.sub', m_owner::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',m_owner,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  v_res := public.merchant_dispatch_order_driver(v_order);
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('788: dispatch failed (%s)', v_res::text);
  SELECT count(*) INTO v_n
    FROM public.rides r
   WHERE r.order_id = v_order
     AND r.recipient_phone = '+201012345678'
     AND r.recipient_name = 'zz788 منى';
  ASSERT v_n = 1,
    format('788: the ride did not carry the order recipient (%s rows)', v_n);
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

  -- ─── H. the helper answers for a real account ──────────────────────────
  ASSERT public.delivery_contact_reason(cust_contact) IS NULL,
    '788: a reachable account is reported unreachable';
  ASSERT public.delivery_contact_reason(cust_nophone) = 'RECIPIENT_PHONE_REQUIRED',
    '788: the helper does not report the missing phone';
END
$$;

ROLLBACK;
