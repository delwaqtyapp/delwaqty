-- Run after 927. Fixtures rolled back.
-- Verifies (R4-CAP-11):
--   A. the CUSTOMER can close a delivery chat (was 'Not authorized'),
--      the room closes with reason 'customer', the driver is notified
--      in Arabic and the customer is not notified about their own close;
--   B. the MERCHANT can close a merchant chat, reason 'merchant', and
--      the customer is notified;
--   C. a non-participant still cannot close ('Not authorized');
--   D. closing an already-closed room raises ALREADY_CLOSED;
--   E. the DRIVER can close a delivery chat, reason 'driver', and the
--      customer is notified.

BEGIN;

DO $$
DECLARE
  cu uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  ot uuid := gen_random_uuid();
  mid uuid := gen_random_uuid();
  oid uuid := gen_random_uuid();
  oid2 uuid := gen_random_uuid();
  rid uuid := gen_random_uuid();
  rid2 uuid := gen_random_uuid();
  mroom uuid;
  droom uuid;
  droom2 uuid;
  v_txt text;
  v_reason text;
  v_title text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (cu,cu::text||'@example.invalid'),(mu,mu::text||'@example.invalid'),
    (du,du::text||'@example.invalid'),(ot,ot::text||'@example.invalid');
  INSERT INTO public.users(id,email,language) VALUES
    (cu,cu::text||'@example.invalid','ar'),(mu,mu::text||'@example.invalid','ar'),
    (du,du::text||'@example.invalid','ar'),(ot,ot::text||'@example.invalid','ar')
    ON CONFLICT(id) DO UPDATE SET language = excluded.language;
  INSERT INTO public.merchants(id, owner_user_id, name, status) VALUES (mid, mu, 'Fixture Merchant', 'active');
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, total_amount) VALUES
    (oid, cu, mid, 'delivering', 10, 10),
    (oid2, cu, mid, 'delivering', 10, 10);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries, current_latitude, current_longitude)
    VALUES (du, du, 'Fixture Driver', 'online', true, true, true, 30, 31);
  INSERT INTO public.rides(id, rider_id, driver_id, order_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude) VALUES
    (rid, cu, du, oid, 'inTrip', 30.0, 31.0, 30.1, 31.1),
    (rid2, cu, du, oid2, 'inTrip', 30.0, 31.0, 30.1, 31.1);

  PERFORM pg_temp.as_user(cu);
  mroom := public.order_chat_open(oid);
  droom := public.order_chat_open_delivery(oid);
  droom2 := public.order_chat_open_delivery(oid2);
  IF mroom IS NULL OR droom IS NULL OR droom2 IS NULL THEN RAISE EXCEPTION '927: rooms not opened'; END IF;

  -- A: the customer closes the delivery chat.
  PERFORM public.order_chat_close(droom);
  SELECT closed_reason INTO v_reason FROM public.chat_rooms WHERE id = droom;
  IF v_reason <> 'customer' THEN RAISE EXCEPTION '927 A: closed_reason must be customer, got %', v_reason; END IF;
  SELECT title INTO v_title FROM public.notifications
   WHERE user_id = du AND idempotency_key = 'chat-closed-' || droom::text || '-' || du::text;
  IF v_title <> 'تم إغلاق المحادثة' THEN RAISE EXCEPTION '927 A: driver must be notified in Arabic, got %', v_title; END IF;
  IF EXISTS (SELECT 1 FROM public.notifications
              WHERE user_id = cu AND idempotency_key = 'chat-closed-' || droom::text || '-' || cu::text) THEN
    RAISE EXCEPTION '927 A: the closer must not be notified about their own close';
  END IF;

  -- B: the merchant closes the merchant chat.
  PERFORM pg_temp.as_user(mu);
  PERFORM public.order_chat_close(mroom);
  SELECT closed_reason INTO v_reason FROM public.chat_rooms WHERE id = mroom;
  IF v_reason <> 'merchant' THEN RAISE EXCEPTION '927 B: closed_reason must be merchant, got %', v_reason; END IF;
  SELECT title INTO v_title FROM public.notifications
   WHERE user_id = cu AND idempotency_key = 'chat-closed-' || mroom::text || '-' || cu::text;
  IF v_title <> 'تم إغلاق المحادثة' THEN RAISE EXCEPTION '927 B: customer must be notified in Arabic, got %', v_title; END IF;

  -- C: a non-participant still cannot close.
  PERFORM pg_temp.as_user(ot);
  v_txt := NULL;
  BEGIN PERFORM public.order_chat_close(droom2); EXCEPTION WHEN OTHERS THEN v_txt := SQLERRM; END;
  IF v_txt IS NULL OR v_txt NOT LIKE '%Not authorized%' THEN
    RAISE EXCEPTION '927 C: non-participant close must raise Not authorized, got %', v_txt;
  END IF;

  -- D: closing an already-closed room raises ALREADY_CLOSED.
  PERFORM pg_temp.as_user(cu);
  v_txt := NULL;
  BEGIN PERFORM public.order_chat_close(droom); EXCEPTION WHEN OTHERS THEN v_txt := SQLERRM; END;
  IF v_txt IS NULL OR v_txt NOT LIKE '%ALREADY_CLOSED%' THEN
    RAISE EXCEPTION '927 D: re-close must raise ALREADY_CLOSED, got %', v_txt;
  END IF;

  -- E: the driver closes the second delivery chat.
  PERFORM pg_temp.as_user(du);
  PERFORM public.order_chat_close(droom2);
  SELECT closed_reason INTO v_reason FROM public.chat_rooms WHERE id = droom2;
  IF v_reason <> 'driver' THEN RAISE EXCEPTION '927 E: closed_reason must be driver, got %', v_reason; END IF;
  SELECT title INTO v_title FROM public.notifications
   WHERE user_id = cu AND idempotency_key = 'chat-closed-' || droom2::text || '-' || cu::text;
  IF v_title <> 'تم إغلاق المحادثة' THEN RAISE EXCEPTION '927 E: customer must be notified in Arabic, got %', v_title; END IF;

  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
