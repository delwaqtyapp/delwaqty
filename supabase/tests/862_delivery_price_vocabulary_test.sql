-- Run after migration 862. Fixtures rolled back.
-- The delivery-price refusal, from the merchant's side. 706 wrote the guard
-- against 'picked_up' / 'in_transit', which orders.status can never hold, and
-- 706's own test never asserted PRICE_TOO_LATE at all - so the refusal was
-- green by never running. These assertions prove it fires when the goods are
-- with the captain, that it fires for the reason 862 says (order status, or a
-- ride the order has not caught up with), that it writes nothing, and that it
-- does not fire in the window where a proposal is still legitimate.
BEGIN;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  cu  uuid := gen_random_uuid();
  mu  uuid := gen_random_uuid();
  du  uuid := gen_random_uuid();
  mid uuid := gen_random_uuid();
  vid uuid := gen_random_uuid();
  oTrip    uuid := gen_random_uuid();
  oReady   uuid := gen_random_uuid();
  oLag     uuid := gen_random_uuid();
  oArrived uuid := gen_random_uuid();
  rTrip    uuid := gen_random_uuid();
  rReady   uuid := gen_random_uuid();
  rLag     uuid := gen_random_uuid();
  rArrived uuid := gen_random_uuid();
  v jsonb;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[own,cu,mu,du]) z;
  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own, own::text||'@example.invalid', 'owner', 'active'),
    (cu,  cu::text||'@example.invalid',  'customer', 'active'),
    (mu,  mu::text||'@example.invalid',  'customer', 'active'),
    (du,  du::text||'@example.invalid',  'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (mid, mu, 'Fixture Merchant 862', 'active', 20, 30.0, 31.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries, current_latitude, current_longitude, location_updated_at, active_vehicle_id)
    VALUES (du, du, 'Fixture Driver 862', 'online', true, true, true, 30.0, 31.0, now(), vid);
  INSERT INTO public.vehicles(id, driver_id, category, plate_number, is_active)
    VALUES (vid, du, 'motorcycle', 'TEST-862', true);

  -- oTrip: the goods are with the captain (orders.status='delivering', captain
  -- on the order, ride at inTrip). oArrived: same order status, ride only at
  -- 'arrived'. oLag: order still 'ready', ride already at 'inTrip'.
  -- oReady: the legitimate window - order ready, captain assigned, price open.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount, total_amount, delivery_latitude, delivery_longitude)
    VALUES (oTrip,    cu, mid, du, 'delivering', 100, 20, 0, 120, 30.1, 31.1),
           (oArrived, cu, mid, du, 'delivering', 100, 20, 0, 120, 30.1, 31.1),
           (oLag,     cu, mid, du, 'ready',      100, 20, 0, 120, 30.1, 31.1),
           (oReady,   cu, mid, du, 'ready',      100, 20, 0, 120, 30.1, 31.1);
  INSERT INTO public.rides(id, rider_id, driver_id, merchant_id, order_id, service_type, ride_type, status, payment_method, fare, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rTrip,    cu, du, mid, oTrip,    'food_delivery', 'motorcycle', 'inTrip',  'card', 20, 30.0, 31.0, 30.1, 31.1),
           (rArrived, cu, du, mid, oArrived, 'food_delivery', 'motorcycle', 'arrived', 'card', 20, 30.0, 31.0, 30.1, 31.1),
           (rLag,     cu, du, mid, oLag,     'food_delivery', 'motorcycle', 'inTrip',  'card', 20, 30.0, 31.0, 30.1, 31.1),
           (rReady,   cu, du, mid, oReady,   'food_delivery', 'motorcycle', 'matched', 'card', 20, 30.0, 31.0, 30.1, 31.1);

  ASSERT (SELECT delivery_pricing_mode FROM public.platform_settings WHERE id = 'default') = 'manual',
    '862: the delivery-price setting is not manual, so this test would be measuring the wrong branch';

  -- The merchant, the only caller who may propose.
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mu,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  -- 1. The refusal: order delivering, captain on it, price still open.
  v := public.delivery_price_propose(oTrip);
  ASSERT COALESCE((v->>'ok')::boolean, true) IS FALSE
     AND v->>'reason' = 'PRICE_TOO_LATE',
    format('862: a delivering order with a captain on it accepted a new delivery price (%s)', v::text);
  -- 2. The refusal wrote nothing: no proposal recorded, no fee changed.
  ASSERT (SELECT delivery_price_status FROM public.orders WHERE id = oTrip) = 'pending'
     AND (SELECT delivery_price_proposed FROM public.orders WHERE id = oTrip) IS NULL,
    '862: the refused proposal still wrote a price to the order';
  ASSERT (SELECT delivery_fee FROM public.orders WHERE id = oTrip) = 20,
    '862: the refused proposal moved the delivery fee';

  -- 3. It is the order status that closes the price, not the ride's stage: the
  -- ride here has not been picked up yet.
  v := public.delivery_price_propose(oArrived);
  ASSERT v->>'reason' = 'PRICE_TOO_LATE',
    format('862: a delivering order with a ride still at arrived accepted a new price (%s)', v::text);

  -- 4. And it follows the ride when the order has not caught up.
  v := public.delivery_price_propose(oLag);
  ASSERT v->>'reason' = 'PRICE_TOO_LATE',
    format('862: an order whose ride is already inTrip accepted a new price (%s)', v::text);

  -- 5. Control: the window where proposing is legitimate is still open. If
  -- this fails the guard is blanket, which would be a different bug.
  v := public.delivery_price_propose(oReady);
  ASSERT COALESCE((v->>'ok')::boolean, false) IS TRUE
     AND v->>'status' = 'proposed',
    format('862: a ready order with a captain assigned refused a legitimate proposal (%s)', v::text);
  ASSERT (SELECT delivery_price_status FROM public.orders WHERE id = oReady) = 'proposed'
     AND (SELECT delivery_price_proposed FROM public.orders WHERE id = oReady) = 15,
    '862: the accepted proposal did not record the platform price';

  PERFORM set_config('role','none',true);
  RAISE NOTICE '862 delivery price vocabulary: all assertions passed';
END $$;
ROLLBACK;
