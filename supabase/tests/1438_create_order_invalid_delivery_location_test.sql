-- Run after 1438. Fixtures rolled back.
--
-- The hole: create_order's F4a guard (350:56-59) raises MISSING_DELIVERY_LOCATION only when a
-- coordinate or the address is NULL or blank. A coordinate that is present but unusable - outside
-- -90..90 / -180..180, or exactly 0,0 - passed it, reached 672's reach computation, and came back
-- DELIVERY_OUT_OF_ZONE: "we do not deliver to your area" for a customer whose fix is simply
-- unusable. 1438 refuses those by name, with the code the app already turns into "we need your
-- location".
--
-- Cases:
--   A1-A4. latitude 91.5, latitude -90.5, longitude 180.5, and exactly 0,0 are each refused with
--          MISSING_DELIVERY_LOCATION, and the refusal leaves no order row and no stock movement.
--   B1.     positive control: a valid ~0.96 km delivery is still accepted end to end, so the guard
--          is not refusing ordinary orders.
--   B2.     regression: a valid but ~28 km delivery still refuses with DELIVERY_OUT_OF_ZONE, so the
--          out-of-area sentence survives for the case it was written for.
--
-- Every create_order call passes a distinct idempotency key (566 makes it mandatory) and a
-- recipient name/phone (788), so no earlier guard can mask the coordinate guard.
BEGIN;

DO $$
DECLARE
  cust      uuid := gen_random_uuid();
  own_u     uuid := gen_random_uuid();
  m_coord   uuid := gen_random_uuid();
  p_coord   uuid := gen_random_uuid();
  v_err     text;
  v_res     jsonb;
  v_orders0 int;
  v_orders1 int;
  v_stock0  integer;
  v_stock1  integer;
  -- merchant point 30.0444/31.2357; near ~0.96 km north, far ~28.4 km north
  near_lat  numeric := 30.05300000;
  far_lat   numeric := 30.30000000;
  lng       numeric := 31.23570000;
  v_items   jsonb;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[cust,own_u]) z;
  INSERT INTO public.users(id,email,role)
    SELECT z, z::text||'@x.invalid','customer' FROM unnest(ARRAY[cust,own_u]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='merchant' WHERE id = own_u;

  INSERT INTO public.merchants(id,owner_user_id,name,delivery_fee,min_order,status,is_open,latitude,longitude)
  VALUES (m_coord, own_u, 'zz1438 with coords', 15, 20, 'active', true, 30.04440000, lng);
  INSERT INTO public.products(id,merchant_id,name,price,is_available,stock_quantity)
  VALUES (p_coord, m_coord, 'zz1438 item', 50, true, 100);
  v_items := jsonb_build_array(jsonb_build_object('product_id', p_coord, 'quantity', 1));

  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);

  -- ─── A. present but unusable coordinates ────────────────────────────────
  SELECT count(*) INTO v_orders0 FROM public.orders WHERE merchant_id = m_coord;
  SELECT stock_quantity INTO v_stock0 FROM public.products WHERE id = p_coord;

  -- A1. latitude above the pole
  v_err := null; v_res := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v_res := public.create_order(m_coord, v_items, 'zz1438 lat91', 91.5, lng,
             'cash', null, null, 'zz1438-k1', null, 'zz1438 recipient', '+201012345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'MISSING_DELIVERY_LOCATION',
    format('1438 A1: latitude 91.5 was not refused as an unusable location (err=%s res=%s)',
           coalesce(v_err,'<no error>'), coalesce(v_res::text,'<none>'));

  -- A2. latitude below the pole
  v_err := null; v_res := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v_res := public.create_order(m_coord, v_items, 'zz1438 lat-90', -90.5, lng,
             'cash', null, null, 'zz1438-k2', null, 'zz1438 recipient', '+201012345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'MISSING_DELIVERY_LOCATION',
    format('1438 A2: latitude -90.5 was not refused as an unusable location (err=%s res=%s)',
           coalesce(v_err,'<no error>'), coalesce(v_res::text,'<none>'));

  -- A3. longitude past the antimeridian
  v_err := null; v_res := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v_res := public.create_order(m_coord, v_items, 'zz1438 lng180', near_lat, 180.5,
             'cash', null, null, 'zz1438-k3', null, 'zz1438 recipient', '+201012345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'MISSING_DELIVERY_LOCATION',
    format('1438 A3: longitude 180.5 was not refused as an unusable location (err=%s res=%s)',
           coalesce(v_err,'<no error>'), coalesce(v_res::text,'<none>'));

  -- A4. exactly 0,0 - the null island a broken fix reports
  v_err := null; v_res := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v_res := public.create_order(m_coord, v_items, 'zz1438 null island', 0, 0,
             'cash', null, null, 'zz1438-k4', null, 'zz1438 recipient', '+201012345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'MISSING_DELIVERY_LOCATION',
    format('1438 A4: 0,0 was not refused as an unusable location (err=%s res=%s)',
           coalesce(v_err,'<no error>'), coalesce(v_res::text,'<none>'));

  SELECT count(*) INTO v_orders1 FROM public.orders WHERE merchant_id = m_coord;
  SELECT stock_quantity INTO v_stock1 FROM public.products WHERE id = p_coord;
  ASSERT v_orders1 = v_orders0 AND v_stock1 = v_stock0,
    format('1438 A: the refusals left rows behind (orders %s->%s, stock %s->%s)',
           v_orders0, v_orders1, v_stock0, v_stock1);

  -- ─── B1. positive control: a valid near delivery is still accepted ──────
  v_err := null; v_res := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v_res := public.create_order(m_coord, v_items, 'zz1438 near', near_lat, lng,
             'cash', null, null, 'zz1438-k5', null, 'zz1438 recipient', '+201012345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err IS NULL AND v_res IS NOT NULL,
    format('1438 B1: a valid 0.96 km delivery was refused (err=%s)', coalesce(v_err,'<none>'));
  ASSERT (SELECT count(*) FROM public.orders WHERE merchant_id = m_coord) = v_orders0 + 1,
    '1438 B1: the accepted order left no order row';

  -- ─── B2. regression: a valid far delivery still says out of zone ────────
  v_err := null; v_res := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v_res := public.create_order(m_coord, v_items, 'zz1438 far', far_lat, lng,
             'cash', null, null, 'zz1438-k6', null, 'zz1438 recipient', '+201012345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'DELIVERY_OUT_OF_ZONE',
    format('1438 B2: a valid 28 km delivery no longer reports out of zone (err=%s res=%s)',
           coalesce(v_err,'<no error>'), coalesce(v_res::text,'<none>'));
END $$;

ROLLBACK;
