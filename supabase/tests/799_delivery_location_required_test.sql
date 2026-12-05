-- Run after 799. Fixtures rolled back.
-- Verifies:
--   A. structure: create_order still has one signature (the 12-arg from 788, no
--      10-arg overload), it carries the location guard, and the guard sits
--      BEFORE 672's reach check so a missing location is never reported as
--      "out of zone".
--   B. a delivery order with no coordinates is refused with
--      DELIVERY_LOCATION_REQUIRED and writes nothing.
--   C. one coordinate without the other is refused.
--   D. an out-of-range coordinate is refused.
--   E. 0,0 is refused - the client mapper's "no location" default, not a door.
--   F. a delivery order with a real pin is accepted and the order carries it.
--   G. a shipping store is exempt: no coordinates, and (because 788's recipient
--      guard only runs for a delivery) no phone either - the two rules are
--      independent.

BEGIN;

DO $$
DECLARE
  cust_ok      uuid := gen_random_uuid();
  cust_nophone uuid := gen_random_uuid();
  m_owner      uuid := gen_random_uuid();
  m_del        uuid := gen_random_uuid();
  m_ship       uuid := gen_random_uuid();
  p_del        uuid := gen_random_uuid();
  p_ship       uuid := gen_random_uuid();
  v_err text;
  v_res jsonb;
  v_def text;
  v_n   int;
  v_lat numeric;
  lat numeric := 30.04440000;
  lng numeric := 31.23570000;
BEGIN
  -- ─── fixtures ──────────────────────────────────────────────────────────
  -- handle_new_user creates the public.users row from the auth.users insert,
  -- so the profile fields are written with DO UPDATE.
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[cust_ok,cust_nophone,m_owner]) z;
  INSERT INTO public.users(id,email,role,full_name,phone,contact_phone)
  VALUES
    (cust_ok,      cust_ok::text||'@x.invalid',      'customer', 'zz799 سعاد', NULL, '+201012345678'),
    (cust_nophone, cust_nophone::text||'@x.invalid', 'customer', 'User', NULL, NULL),
    (m_owner,      m_owner::text||'@x.invalid',      'customer', 'zz799 owner', NULL, NULL)
  ON CONFLICT (id) DO UPDATE
    SET role = EXCLUDED.role,
        full_name = EXCLUDED.full_name,
        phone = EXCLUDED.phone,
        contact_phone = EXCLUDED.contact_phone;

  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee,fulfillment_type)
  VALUES
    (m_del,  m_owner, 'zz799 delivery store', 'active', true, lat, lng, 10, 'delivery'),
    (m_ship, m_owner, 'zz799 shipping store', 'active', true, lat, lng, 10, 'shipping');
  INSERT INTO public.products(id,merchant_id,name,name_ar,price,is_available,stock_quantity)
  VALUES
    (p_del,  m_del,  'zz799 item', 'zz799 صنف', 25, true, 100),
    (p_ship, m_ship, 'zz799 ship', 'zz799 شحن', 25, true, 100);

  -- ─── A. structure ──────────────────────────────────────────────────────
  v_def := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure);
  ASSERT position('DELIVERY_LOCATION_REQUIRED' in v_def) > 0,
    '799: create_order carries no location guard';
  ASSERT position('fulfillment_type' in v_def) > 0,
    '799: create_order carries no shipping exemption';
  ASSERT position('DELIVERY_LOCATION_REQUIRED' in v_def) < position('DELIVERY_OUT_OF_ZONE' in v_def),
    '799: the location guard sits after the reach check - a missing pin would be reported as out of zone';
  ASSERT to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NULL,
    '799: the 10-arg create_order reappeared';
  ASSERT position('RECIPIENT_PHONE_REQUIRED' in v_def) > 0,
    '799: create_order lost 788''s recipient guard';

  PERFORM set_config('request.jwt.claim.sub', cust_ok::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_ok,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  -- ─── B. no coordinates at all ──────────────────────────────────────────
  v_err := null;
  BEGIN
    PERFORM public.create_order(
      m_del, jsonb_build_array(jsonb_build_object('product_id', p_del, 'quantity', 1)),
      'zz799 addr', NULL, NULL, 'cash', null, null, 'zz799-k1');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'DELIVERY_LOCATION_REQUIRED',
    format('799: a delivery order without a location was accepted (%s)', coalesce(v_err,'<no error>'));
  ASSERT (SELECT count(*) FROM public.orders WHERE user_id = cust_ok) = 0,
    '799: the refused order still wrote a row';

  -- ─── C. half a coordinate ──────────────────────────────────────────────
  v_err := null;
  BEGIN
    PERFORM public.create_order(
      m_del, jsonb_build_array(jsonb_build_object('product_id', p_del, 'quantity', 1)),
      'zz799 addr', lat, NULL, 'cash', null, null, 'zz799-k2');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'DELIVERY_LOCATION_REQUIRED',
    format('799: latitude without longitude was accepted (%s)', coalesce(v_err,'<no error>'));

  -- ─── D. out of range ───────────────────────────────────────────────────
  v_err := null;
  BEGIN
    PERFORM public.create_order(
      m_del, jsonb_build_array(jsonb_build_object('product_id', p_del, 'quantity', 1)),
      'zz799 addr', 999, lng, 'cash', null, null, 'zz799-k3');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'DELIVERY_LOCATION_REQUIRED',
    format('799: latitude 999 was accepted (%s)', coalesce(v_err,'<no error>'));

  -- ─── E. 0,0 is the client's "no location", not a door ──────────────────
  v_err := null;
  BEGIN
    PERFORM public.create_order(
      m_del, jsonb_build_array(jsonb_build_object('product_id', p_del, 'quantity', 1)),
      'zz799 addr', 0, 0, 'cash', null, null, 'zz799-k4');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'DELIVERY_LOCATION_REQUIRED',
    format('799: 0,0 was accepted as a delivery location (%s)', coalesce(v_err,'<no error>'));
  ASSERT (SELECT count(*) FROM public.orders WHERE user_id = cust_ok) = 0,
    '799: a refused order wrote a row';

  -- ─── F. a real pin is accepted and stored ──────────────────────────────
  v_res := public.create_order(
    m_del, jsonb_build_array(jsonb_build_object('product_id', p_del, 'quantity', 1)),
    'zz799 addr', lat + 0.001, lng, 'cash', null, null, 'zz799-k5');
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('799: a pinned delivery order was refused (%s)', v_res::text);
  SELECT o.delivery_latitude INTO v_lat
    FROM public.orders o WHERE o.id = (v_res->>'order_id')::uuid;
  ASSERT v_lat = lat + 0.001,
    format('799: the order did not store the pin (%s)', coalesce(v_lat::text,'<null>'));

  PERFORM set_config('role','none',true);

  -- ─── G. a shipping store is exempt, and so is 788 ──────────────────────
  PERFORM set_config('request.jwt.claim.sub', cust_nophone::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',cust_nophone,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  v_res := public.create_order(
    m_ship, jsonb_build_array(jsonb_build_object('product_id', p_ship, 'quantity', 1)),
    'zz799 governorate address', NULL, NULL, 'cash', null, null, 'zz799-k6');
  ASSERT COALESCE((v_res->>'ok')::boolean, false),
    format('799: a shipping order was refused for having no pin (%s)', v_res::text);
  PERFORM set_config('role','none',true);

  SELECT count(*) INTO v_n
    FROM public.orders o
   WHERE o.id = (v_res->>'order_id')::uuid
     AND o.delivery_latitude IS NULL;
  ASSERT v_n = 1,
    '799: the shipping order did not land as a coordinate-less order';
END
$$;

ROLLBACK;
