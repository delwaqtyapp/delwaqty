-- Run after 1374. Fixtures rolled back.
-- The hole (trial-blocking defect, red-confirmed 2026-12-12 12:31 EET):
-- create_order's reach gate is wrapped in
--   IF merchant.latitude IS NOT NULL AND merchant.longitude IS NOT NULL
--      AND delivery coords IS NOT NULL THEN ... END IF
-- The delivery-coords half is closed by F4a (MISSING_DELIVERY_LOCATION),
-- but a merchant whose own coordinates are NULL skips the gate entirely:
-- the 672 platform fallback sits INSIDE the guard, so it never fires, and
-- an order to any destination is silently accepted. A merchant with no
-- coordinates has no verifiable reach, so 1374 refuses by name
-- (MERCHANT_LOCATION_MISSING) instead of accepting.
--
-- Cases:
--   A. coord-less merchant: far delivery, near delivery, and coord-less
--      merchant WITH an active zone are all refused by name, and the
--      refusal leaves no order row and no stock movement behind. A4
--      covers exactly one coordinate NULL (the guard is OR, not AND:
--      either missing coordinate makes reach unverifiable).
--   B. regression + positive control: a merchant WITH coordinates still
--      refuses a 28 km delivery (DELIVERY_OUT_OF_ZONE) and still accepts
--      a ~1 km one end to end (order row exists, stock decremented).
--
-- Every create_order call passes a distinct idempotency key (566 makes it
-- mandatory) and a recipient name/phone (788), so no earlier guard can
-- mask the reach gate.
BEGIN;

DO $$
DECLARE
  cust        uuid := gen_random_uuid();
  own_u       uuid := gen_random_uuid();
  m_nocoord   uuid := gen_random_uuid();
  m_nc_zone   uuid := gen_random_uuid();
  m_latonly   uuid := gen_random_uuid();
  m_coord     uuid := gen_random_uuid();
  p_nocoord   uuid := gen_random_uuid();
  p_nc_zone   uuid := gen_random_uuid();
  p_latonly   uuid := gen_random_uuid();
  p_coord     uuid := gen_random_uuid();
  v_err       text;
  v_res       jsonb;
  v_orders0   int;
  v_orders1   int;
  v_stock0    int;
  v_stock1    int;
  -- merchant point 30.0444/31.2357; far ~28.4 km north, near ~0.96 km
  far_lat     numeric := 30.30000000;
  near_lat    numeric := 30.05300000;
  lng         numeric := 31.23570000;
  v_items_nc  jsonb;
  v_items_ncz jsonb;
  v_items_lat jsonb;
  v_items_c   jsonb;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[cust,own_u]) z;
  INSERT INTO public.users(id,email,role)
    SELECT z, z::text||'@x.invalid','customer' FROM unnest(ARRAY[cust,own_u]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='merchant' WHERE id = own_u;

  INSERT INTO public.merchants(id,owner_user_id,name,delivery_fee,min_order,status,is_open,latitude,longitude) VALUES
    (m_nocoord, own_u, 'zz1374 no coords',      15, 20, 'active', true, NULL,       NULL),
    (m_nc_zone, own_u, 'zz1374 no coords zone', 15, 20, 'active', true, NULL,       NULL),
    (m_latonly, own_u, 'zz1374 lat only',       15, 20, 'active', true, 30.04440000, NULL),
    (m_coord,   own_u, 'zz1374 with coords',    15, 20, 'active', true, 30.04440000, lng);
  INSERT INTO public.delivery_zones(merchant_id,name,radius_km,is_active)
  VALUES (m_nc_zone,'zz1374 zone',50.0,true);
  INSERT INTO public.products(id,merchant_id,name,price,is_available,stock_quantity) VALUES
    (p_nocoord, m_nocoord, 'zz1374 item', 50, true, 100),
    (p_nc_zone, m_nc_zone, 'zz1374 item', 50, true, 100),
    (p_latonly, m_latonly, 'zz1374 item', 50, true, 100),
    (p_coord,   m_coord,   'zz1374 item', 50, true, 100);

  v_items_nc  := jsonb_build_array(jsonb_build_object('product_id', p_nocoord, 'quantity', 1));
  v_items_ncz := jsonb_build_array(jsonb_build_object('product_id', p_nc_zone, 'quantity', 1));
  v_items_lat := jsonb_build_array(jsonb_build_object('product_id', p_latonly, 'quantity', 1));
  v_items_c   := jsonb_build_array(jsonb_build_object('product_id', p_coord,   'quantity', 1));

  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);

  -- ─── A1. coord-less merchant, far delivery, real item ──────────────────
  SELECT count(*) INTO v_orders0 FROM public.orders WHERE merchant_id = m_nocoord;
  SELECT stock_quantity INTO v_stock0 FROM public.products WHERE id = p_nocoord;
  v_err := null; v_res := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v_res := public.create_order(m_nocoord, v_items_nc, 'zz1374 far', far_lat, lng,
             'cash', null, null, 'zz1374-k1', null, 'zz1374 recipient', '+201012345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'MERCHANT_LOCATION_MISSING',
    format('1374 A1: a coord-less merchant accepted a far delivery (err=%s res=%s)',
           coalesce(v_err,'<no error>'), coalesce(v_res::text,'<none>'));
  SELECT count(*) INTO v_orders1 FROM public.orders WHERE merchant_id = m_nocoord;
  SELECT stock_quantity INTO v_stock1 FROM public.products WHERE id = p_nocoord;
  ASSERT v_orders1 = v_orders0 AND v_stock1 = v_stock0,
    format('1374 A1: the refusal left rows behind (orders %s->%s, stock %s->%s)',
           v_orders0, v_orders1, v_stock0, v_stock1);

  -- ─── A2. coord-less merchant, near delivery: still unverifiable ────────
  v_err := null; v_res := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v_res := public.create_order(m_nocoord, v_items_nc, 'zz1374 near', near_lat, lng,
             'cash', null, null, 'zz1374-k2', null, 'zz1374 recipient', '+201012345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'MERCHANT_LOCATION_MISSING',
    format('1374 A2: a coord-less merchant accepted a near delivery (err=%s res=%s)',
           coalesce(v_err,'<no error>'), coalesce(v_res::text,'<none>'));

  -- ─── A3. coord-less merchant WITH an active zone: zones have no center ─
  v_err := null; v_res := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v_res := public.create_order(m_nc_zone, v_items_ncz, 'zz1374 far', far_lat, lng,
             'cash', null, null, 'zz1374-k3', null, 'zz1374 recipient', '+201012345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'MERCHANT_LOCATION_MISSING',
    format('1374 A3: a coord-less merchant with a zone accepted a far delivery (err=%s res=%s)',
           coalesce(v_err,'<no error>'), coalesce(v_res::text,'<none>'));

  -- ─── A4. exactly one coordinate NULL: reach is still unverifiable ─────
  -- Kills an OR->AND mutation of the 1374 guard: with AND, this merchant
  -- (latitude set, longitude NULL) would skip the refusal and the reach
  -- gate's own AND would skip the gate, silently accepting the order.
  v_err := null; v_res := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v_res := public.create_order(m_latonly, v_items_lat, 'zz1374 near', near_lat, lng,
             'cash', null, null, 'zz1374-k6', null, 'zz1374 recipient', '+201012345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'MERCHANT_LOCATION_MISSING',
    format('1374 A4: a lat-only merchant accepted a delivery (err=%s res=%s)',
           coalesce(v_err,'<no error>'), coalesce(v_res::text,'<none>'));

  -- ─── B1. regression: merchant with coords, far delivery ────────────────
  v_err := null; v_res := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v_res := public.create_order(m_coord, v_items_c, 'zz1374 far', far_lat, lng,
             'cash', null, null, 'zz1374-k4', null, 'zz1374 recipient', '+201012345678');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'DELIVERY_OUT_OF_ZONE',
    format('1374 B1: the out-of-zone refusal regressed (err=%s res=%s)',
           coalesce(v_err,'<no error>'), coalesce(v_res::text,'<none>'));

  -- ─── B2. positive control: merchant with coords, near delivery ─────────
  SELECT count(*) INTO v_orders0 FROM public.orders WHERE merchant_id = m_coord;
  SELECT stock_quantity INTO v_stock0 FROM public.products WHERE id = p_coord;
  PERFORM set_config('role','authenticated',true);
  v_res := public.create_order(m_coord, v_items_c, 'zz1374 near', near_lat, lng,
           'cash', null, null, 'zz1374-k5', null, 'zz1374 recipient', '+201012345678');
  PERFORM set_config('role','none',true);
  ASSERT (v_res->>'ok')::boolean AND v_res->>'order_id' IS NOT NULL,
    format('1374 B2: a legitimate near order was refused (%s)', v_res);
  SELECT count(*) INTO v_orders1 FROM public.orders WHERE merchant_id = m_coord;
  SELECT stock_quantity INTO v_stock1 FROM public.products WHERE id = p_coord;
  ASSERT v_orders1 = v_orders0 + 1 AND v_stock1 = v_stock0 - 1,
    format('1374 B2: the accepted order left no trace (orders %s->%s, stock %s->%s)',
           v_orders0, v_orders1, v_stock0, v_stock1);

  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
