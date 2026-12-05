-- Run after migration 722. Synthetic fixtures only, everything rolled back.
-- Close-chat and decline notifications must link to the right place (R4-07):
--   1. order_chat_close (merchant closes the merchant room): the customer
--      notification links to /orders/<orderId>/chat/<roomId>, not
--      /support/room/<roomId>.
--   2. close_support_chat on an ORDER room (admin closes the delivery room):
--      same order chat link.
--   3. close_support_chat on a SUPPORT room: the link stays
--      /support/room/<roomId>.
--   4. merchant_reject_order: the decline notification gains the deep link
--      /market/orders/<orderId>/tracking (it had none).
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid(); ad uuid := gen_random_uuid();
  mu uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  mid uuid := gen_random_uuid();
  oid uuid := gen_random_uuid(); oid2 uuid := gen_random_uuid();
  rid uuid := gen_random_uuid();
  mroom uuid; droom uuid; sroom uuid;
  root uuid; v jsonb; v_link text;
BEGIN
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF root IS NULL THEN RAISE EXCEPTION 'no root region'; END IF;
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,ad,mu,cu,du]) z;
  INSERT INTO public.users(id,email,role) SELECT z, z::text||'@example.invalid','customer' FROM unnest(ARRAY[ow,ad,mu,cu,du]) z ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  UPDATE public.users SET role='admin' WHERE id=ad;
  UPDATE public.users SET role='merchant' WHERE id=mu;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ad,ow,true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES (ad,root,'descendants');
  INSERT INTO public.merchants(id, owner_user_id, name, status) VALUES (mid, mu, 'Fixture Merchant', 'active');
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, total_amount)
    VALUES (oid, cu, mid, 'delivering', 10, 10),
           (oid2, cu, mid, 'pending', 10, 10);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries, current_latitude, current_longitude)
    VALUES (du, du, 'Fixture Driver', 'online', true, true, true, 30, 31);
  INSERT INTO public.rides(id, rider_id, driver_id, order_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rid, cu, du, oid, 'inTrip', 30.0, 31.0, 30.1, 31.1);

  -- open both order rooms as the customer
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  mroom := public.order_chat_open(oid);
  droom := public.order_chat_open_delivery(oid);
  IF mroom IS NULL OR droom IS NULL THEN RAISE EXCEPTION 'rooms not opened'; END IF;

  -- (1) merchant closes the merchant room: order chat link.
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.order_chat_close(mroom);
  PERFORM set_config('role','none',true);
  SELECT deep_link INTO v_link FROM public.notifications
   WHERE user_id = cu AND type = 'chat_closed'
     AND data->>'entity_id' = mroom::text ORDER BY created_at DESC LIMIT 1;
  ASSERT v_link = '/orders/' || oid::text || '/chat/' || mroom::text,
    '722 1: merchant-close link is ' || coalesce(v_link, 'NULL');

  -- (2) admin closes the delivery room through close_support_chat: order chat link.
  UPDATE public.chat_rooms SET region_id = root WHERE id = droom;
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.close_support_chat(droom);
  PERFORM set_config('role','none',true);
  SELECT deep_link INTO v_link FROM public.notifications
   WHERE user_id = cu AND type = 'chat_closed'
     AND data->>'entity_id' = droom::text ORDER BY created_at DESC LIMIT 1;
  ASSERT v_link = '/orders/' || oid::text || '/chat/' || droom::text,
    '722 2: admin-close order-room link is ' || coalesce(v_link, 'NULL');

  -- (3) admin closes a support room: the support link is unchanged.
  INSERT INTO public.chat_rooms(room_type, participant_ids, is_active, status)
    VALUES ('support', ARRAY[cu, ad], true, 'open') RETURNING id INTO sroom;
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.close_support_chat(sroom);
  PERFORM set_config('role','none',true);
  SELECT deep_link INTO v_link FROM public.notifications
   WHERE user_id = cu AND type = 'chat_closed'
     AND data->>'entity_id' = sroom::text ORDER BY created_at DESC LIMIT 1;
  ASSERT v_link = '/support/room/' || sroom::text,
    '722 3: support-room link changed to ' || coalesce(v_link, 'NULL');

  -- (4) merchant declines a pending order: decline notification links to tracking.
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_reject_order(oid2, 'test decline');
  ASSERT (v->>'ok')::boolean, '722 4a: merchant reject failed: ' || v::text;
  PERFORM set_config('role','none',true);
  SELECT deep_link INTO v_link FROM public.notifications
   WHERE user_id = cu AND type = 'order'
     AND data->>'order_id' = oid2::text ORDER BY created_at DESC LIMIT 1;
  ASSERT v_link = '/market/orders/' || oid2::text || '/tracking',
    '722 4b: decline link is ' || coalesce(v_link, 'NULL');

  RAISE NOTICE '722 order chat close deep links: all assertions passed';
END $$;
ROLLBACK;
