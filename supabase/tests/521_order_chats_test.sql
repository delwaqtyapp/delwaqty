-- Run after migration 521. Every fixture and resulting row is rolled back.
-- Order chats: merchant and delivery rooms, who may close, rate and complain,
-- phone hiding after close, cron auto-close, and the frozen close columns.
BEGIN;
DO $$
DECLARE
  cu uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  ot uuid := gen_random_uuid();
  mid uuid := gen_random_uuid();
  oid uuid := gen_random_uuid();
  rid uuid := gen_random_uuid();
  mroom uuid;
  droom uuid;
  v jsonb;
  v_txt text;
  v_n integer;
  dr2 uuid := gen_random_uuid();
  v_blocked boolean;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (cu,cu::text||'@example.invalid'),(mu,mu::text||'@example.invalid'),
    (du,du::text||'@example.invalid'),(ot,ot::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES
    (cu,cu::text||'@example.invalid'),(mu,mu::text||'@example.invalid'),
    (du,du::text||'@example.invalid'),(ot,ot::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  -- 640: a number is shared only when its owner opted in. The visibility
  -- checks below opt the merchant in; the hiding checks expect no opt-in.
  UPDATE public.users SET phone = '+201000000521' WHERE id = cu;
  UPDATE public.users SET phone = '+201000000522' WHERE id = mu;
  UPDATE public.users SET phone = '+201000000523' WHERE id = du;
  INSERT INTO public.merchants(id, owner_user_id, name, status,latitude,longitude) VALUES (mid, mu, 'Fixture Merchant', 'active',30.0444,31.2357);
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, total_amount) VALUES (oid, cu, mid, 'delivering', 10, 10);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries, current_latitude, current_longitude)
    VALUES (du, du, 'Fixture Driver', 'online', true, true, true, 30, 31);
  INSERT INTO public.rides(id, rider_id, driver_id, order_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rid, cu, du, oid, 'inTrip', 30.0, 31.0, 30.1, 31.1);

  -- open rooms
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  mroom := public.order_chat_open(oid);
  droom := public.order_chat_open_delivery(oid);
  IF mroom IS NULL OR droom IS NULL OR mroom = droom THEN RAISE EXCEPTION 'rooms not opened'; END IF;

  -- driver reassignment: old driver loses the room, new driver gets it, then back
  PERFORM set_config('role','none',true);
  INSERT INTO auth.users(id,email) VALUES (dr2, dr2::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES (dr2, dr2::text||'@example.invalid') ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries, current_latitude, current_longitude)
    VALUES (dr2, dr2, 'Fixture Driver 2', 'online', true, true, true, 30, 31);
  UPDATE public.rides SET driver_id = dr2 WHERE id = rid;
  IF (SELECT participant_ids FROM public.chat_rooms WHERE id = droom) @> ARRAY[du] THEN RAISE EXCEPTION 'old driver kept the delivery room'; END IF;
  IF NOT ((SELECT participant_ids FROM public.chat_rooms WHERE id = droom) @> ARRAY[dr2]) THEN RAISE EXCEPTION 'new driver not in the delivery room'; END IF;
  IF NOT ((SELECT participant_ids FROM public.chat_rooms WHERE id = droom) @> ARRAY[cu]) THEN RAISE EXCEPTION 'customer lost the delivery room'; END IF;
  IF (SELECT participant_ids FROM public.chat_rooms WHERE id = mroom) @> ARRAY[du] THEN RAISE EXCEPTION 'driver in merchant room'; END IF;
  PERFORM set_config('request.jwt.claim.sub', dr2::text, true);
  PERFORM set_config('role','authenticated',true);
  IF public.order_chat_open_delivery(oid) IS DISTINCT FROM droom THEN RAISE EXCEPTION 'new driver cannot open the delivery room'; END IF;
  PERFORM set_config('role','none',true);
  UPDATE public.rides SET driver_id = du WHERE id = rid;
  IF (SELECT participant_ids FROM public.chat_rooms WHERE id = droom) @> ARRAY[dr2] THEN RAISE EXCEPTION 'second driver kept the room'; END IF;

  -- driver unassigned: no NULL participant, a non-participant gets nothing from the contact RPC
  UPDATE public.rides SET driver_id = NULL WHERE id = rid;
  IF array_position((SELECT participant_ids FROM public.chat_rooms WHERE id = droom), NULL) IS NOT NULL THEN RAISE EXCEPTION 'NULL participant after unassign'; END IF;
  IF (SELECT array_length(participant_ids,1) FROM public.chat_rooms WHERE id = droom) IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'unassign left a driver in the room'; END IF;
  v_blocked := false;
  BEGIN UPDATE public.chat_rooms SET participant_ids = ARRAY[cu, NULL]::uuid[] WHERE id = droom;
  EXCEPTION WHEN check_violation THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'NULL participant accepted'; END IF;
  PERFORM set_config('request.jwt.claim.sub', ot::text, true);
  PERFORM set_config('role','authenticated',true);
  IF public.get_support_room_contact(droom) IS NOT NULL THEN RAISE EXCEPTION 'non-participant got contact after unassign'; END IF;
  PERFORM set_config('role','none',true);
  UPDATE public.rides SET driver_id = du WHERE id = rid;

  -- stranger cannot open
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', ot::text, true);
  PERFORM set_config('role','authenticated',true);
  v_blocked := false;
  BEGIN PERFORM public.order_chat_open(oid); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'stranger opened merchant chat'; END IF;
  v_blocked := false;
  BEGIN PERFORM public.order_chat_close(mroom); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'stranger closed a chat'; END IF;

  -- customer cannot close, reopen or re-staff the room by a direct UPDATE
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  UPDATE public.chat_rooms SET status = 'closed', closed_at = now(), is_active = false, participant_ids = ARRAY[cu] WHERE id = mroom;
  PERFORM set_config('role','none',true);
  IF (SELECT status || is_active::text || array_length(participant_ids,1) FROM public.chat_rooms WHERE id = mroom) IS DISTINCT FROM 'opentrue2' THEN RAISE EXCEPTION 'customer closed or re-staffed the room by UPDATE'; END IF;
  IF has_function_privilege('authenticated', 'public._order_chat_expired(uuid)', 'EXECUTE') THEN RAISE EXCEPTION '_order_chat_expired still granted'; END IF;

  -- customer cannot close, cannot forge close columns
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v_blocked := false;
  BEGIN PERFORM public.order_chat_close(mroom); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'customer closed a chat'; END IF;
  v_blocked := false;
  BEGIN PERFORM public.close_support_chat(mroom); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'customer closed order room through close_support_chat'; END IF;
  UPDATE public.chat_rooms SET closed_reason = 'merchant', closed_by = cu WHERE id = mroom;
  PERFORM set_config('role','none',true);
  IF (SELECT closed_reason FROM public.chat_rooms WHERE id = mroom) IS NOT NULL THEN RAISE EXCEPTION 'client forged closed_reason'; END IF;

  -- rating before delivery is refused
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.order_chat_rate(mroom, 5, 'x');
  IF (v->>'ok')::boolean THEN RAISE EXCEPTION 'rated before delivery'; END IF;

  -- phone visible while open, once the merchant opted in (640)
  PERFORM set_config('role','none',true);
  UPDATE public.users SET share_phone_with_orders = true WHERE id = mu;
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.get_support_room_contact(mroom);
  IF (v->>'phone_hidden')::boolean IS TRUE THEN RAISE EXCEPTION 'phone hidden while open'; END IF;
  IF v->>'other_phone' IS NULL THEN RAISE EXCEPTION 'opt-in did not share the phone'; END IF;
  PERFORM set_config('role','none',true);
  UPDATE public.users SET share_phone_with_orders = false WHERE id = mu;
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);

  -- merchant owner closes merchant chat but not the delivery chat
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v_blocked := false;
  BEGIN PERFORM public.order_chat_close(droom); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'merchant closed delivery chat'; END IF;
  PERFORM public.order_chat_close(mroom);
  PERFORM set_config('role','none',true);
  IF (SELECT closed_reason FROM public.chat_rooms WHERE id = mroom) IS DISTINCT FROM 'merchant' THEN RAISE EXCEPTION 'merchant close not recorded'; END IF;

  -- driver cannot close merchant chat, closes the delivery chat
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v_blocked := false;
  BEGIN PERFORM public.order_chat_close(mroom); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'driver closed merchant chat'; END IF;
  PERFORM public.order_chat_close(droom);

  -- closed: no messages, phone hidden
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v_blocked := false;
  BEGIN INSERT INTO public.chat_messages(room_id, sender_id, message) VALUES (droom, cu, 'hi');
  EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'message accepted in closed room'; END IF;
  v := public.get_support_room_contact(droom);
  IF (v->>'phone_hidden')::boolean IS NOT TRUE OR v->>'other_phone' IS NOT NULL THEN RAISE EXCEPTION 'phone not hidden after close'; END IF;

  -- rate and complain: customer only, once per chat
  v := public.order_chat_rate(droom, 4, 'ok');
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'customer rate failed: %', v; END IF;
  PERFORM public.order_chat_complain(droom, 'chat_conduct', 'rude');
  v_blocked := false;
  BEGIN PERFORM public.order_chat_complain(droom, 'chat_conduct', 'again'); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'second complaint accepted'; END IF;
  v_blocked := false;
  BEGIN PERFORM public.order_chat_complain(droom, 'nope', 'x'); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'bad category accepted'; END IF;
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.order_chat_rate(droom, 5, 'x');
  IF (v->>'ok')::boolean THEN RAISE EXCEPTION 'driver rated own chat'; END IF;
  v_blocked := false;
  BEGIN PERFORM public.order_chat_complain(droom, 'chat_conduct', 'x'); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'driver complained'; END IF;

  -- ratings are private to the author
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', ot::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO v_n FROM public.chat_ratings;
  IF v_n <> 0 THEN RAISE EXCEPTION 'stranger reads ratings'; END IF;

  -- cron function: not callable by clients, closes due rooms when run server-side
  v_blocked := false;
  BEGIN PERFORM public.order_chats_close_due(); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'client ran order_chats_close_due'; END IF;
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  UPDATE public.chat_rooms SET is_active = true, status = 'open', closed_at = NULL, closed_reason = NULL,
    created_at = now() - interval '2 days' WHERE id = mroom;
  IF public.order_chats_close_due() < 1 THEN RAISE EXCEPTION 'cron did not close old room'; END IF;
  IF (SELECT closed_reason FROM public.chat_rooms WHERE id = mroom) IS DISTINCT FROM 'auto_no_rating' THEN RAISE EXCEPTION 'auto close reason wrong'; END IF;

  -- delivered and rated closes; cancelled closes
  UPDATE public.chat_rooms SET is_active = true, status = 'open', closed_at = NULL, closed_reason = NULL, created_at = now() WHERE id = mroom;
  UPDATE public.orders SET status = 'delivered' WHERE id = oid;
  IF public._order_chat_close_reason(mroom) IS NOT NULL THEN RAISE EXCEPTION 'delivered unrated closed early'; END IF;
  -- rating the chat itself closes it (owner rule: rate each chat, then it closes)
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.order_chat_rate(mroom, 5, 'good');
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'rate after delivery failed: %', v; END IF;
  PERFORM set_config('role','none',true);
  -- 681: reopening a closed room by direct update is frozen for any caller
  -- with a JWT, so these server-side resets clear the JWT first (auth.uid()
  -- NULL), exactly like the cron section above. A client reopen stays
  -- refused; the 681 test proves it.
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF (SELECT closed_reason FROM public.chat_rooms WHERE id = mroom) IS DISTINCT FROM 'delivered_and_rated' THEN RAISE EXCEPTION 'rating did not close the chat'; END IF;
  UPDATE public.chat_rooms SET is_active = true, status = 'open', closed_at = NULL, closed_reason = NULL WHERE id = mroom;
  DELETE FROM public.chat_ratings WHERE room_id = mroom;
  IF public._order_chat_close_reason(mroom) IS NOT NULL THEN RAISE EXCEPTION 'unrated chat due after rating removed'; END IF;
  INSERT INTO public.reviews(user_id, merchant_id, order_id, rating) VALUES (cu, mid, oid, 5);
  IF public._order_chat_close_reason(mroom) IS DISTINCT FROM 'delivered_and_rated' THEN RAISE EXCEPTION 'delivered+rated not due'; END IF;
  UPDATE public.chat_rooms SET is_active = true, status = 'open', closed_at = NULL, closed_reason = NULL WHERE id = mroom;
  UPDATE public.orders SET status = 'cancelled' WHERE id = oid;
  IF public._order_chat_close_reason(mroom) IS DISTINCT FROM 'order_cancelled' THEN RAISE EXCEPTION 'cancelled not due'; END IF;
  PERFORM set_config('role','none',true);
END;
$$;
ROLLBACK;
