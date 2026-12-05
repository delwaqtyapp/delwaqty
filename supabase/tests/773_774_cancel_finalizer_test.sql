-- pgTAP for migrations 773 and 774: cancelling an order closes its order
-- chat at once and takes the order out of the dispatch queue.
-- Synthetic fixtures only (@example.invalid), everything rolls back.
BEGIN;
SELECT plan(7);

SELECT lives_ok($setup$
DO $do$
DECLARE
  mo uuid := gen_random_uuid(); du uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); r1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[mo,du,cu]) z;
  INSERT INTO public.users(id,email,full_name,role)
  SELECT z, z::text||'@example.invalid','773 fixture','customer' FROM unnest(ARRAY[mo,du,cu]) z
  ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m1,mo,'773 shop','grocery','active',true,0,0,15);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (d1,du,'773 captain',true,true,'verified');
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,
                            payment_method,subtotal,delivery_fee,total_amount,dispatch_status)
  VALUES (o1,cu,m1,'773 shop',d1,'ready','pending','cash',90,15,105,'ASSIGNED');
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,status,payment_status,
                            payment_method,subtotal,delivery_fee,total_amount,dispatch_status)
  VALUES (o2,cu,m1,'773 shop','ready','pending','cash',50,15,65,'PENDING_DISPATCH');
  INSERT INTO public.chat_rooms(id,room_type,order_chat_kind,participant_ids,order_id,is_active,priority,status)
  VALUES (r1,'order','merchant',ARRAY[cu,mo],o1,true,'low','open'),
         (r2,'order','merchant',ARRAY[cu,mo],o2,true,'low','open');
  CREATE TEMP TABLE _773_fx (k text PRIMARY KEY, v uuid);
  INSERT INTO _773_fx VALUES ('mo',mo),('du',du),('cu',cu),('m1',m1),('d1',d1),
                             ('o1',o1),('r1',r1),('o2',o2),('r2',r2);
END $do$;
$setup$, '773/774 SETUP');

-- t2: the cancel itself, as the customer
SELECT lives_ok($t2$
DO $do$
DECLARE cu uuid := (SELECT v FROM _773_fx WHERE k='cu'); o1 uuid := (SELECT v FROM _773_fx WHERE k='o1');
  v_r jsonb; o public.orders%ROWTYPE;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.cancel_order(o1, '773 test cancel');
  PERFORM set_config('role','none',true);
  IF (v_r->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '773: cancel_order refused: %', v_r::text;
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = o1;
  IF o.status <> 'cancelled' THEN
    RAISE EXCEPTION '773: order status is %, expected cancelled', o.status;
  END IF;
  IF o.dispatch_status IS DISTINCT FROM 'CANCELLED' THEN
    RAISE EXCEPTION '774: dispatch_status is %, expected CANCELLED', o.dispatch_status;
  END IF;
  IF o.driver_id IS NOT NULL THEN
    RAISE EXCEPTION '774: a cancelled order kept driver_id %', o.driver_id;
  END IF;
END $do$;
$t2$, '774 a cancelled order leaves the dispatch queue (dispatch_status CANCELLED, no driver)');

-- t3: the order chat is closed in the same transaction, with the sweep's reason
SELECT lives_ok($t3$
DO $do$
DECLARE r1 uuid := (SELECT v FROM _773_fx WHERE k='r1'); rm public.chat_rooms%ROWTYPE;
BEGIN
  SELECT * INTO rm FROM public.chat_rooms WHERE id = r1;
  IF rm.status <> 'closed' OR rm.is_active THEN
    RAISE EXCEPTION '773: room left open after the cancel — status %, is_active %', rm.status, rm.is_active;
  END IF;
  IF rm.closed_reason IS DISTINCT FROM 'order_cancelled' THEN
    RAISE EXCEPTION '773: closed_reason is %, expected order_cancelled', rm.closed_reason;
  END IF;
  IF rm.closed_at IS NULL THEN
    RAISE EXCEPTION '773: closed_at was not stamped';
  END IF;
END $do$;
$t3$, '773 the order chat is closed at cancel time, not 15 minutes later');

-- t4: a second cancel is still refused, and does not reopen or re-touch anything
SELECT lives_ok($t4$
DO $do$
DECLARE cu uuid := (SELECT v FROM _773_fx WHERE k='cu'); o1 uuid := (SELECT v FROM _773_fx WHERE k='o1');
  v_r jsonb; o public.orders%ROWTYPE;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.cancel_order(o1, '773 second cancel');
  PERFORM set_config('role','none',true);
  IF (v_r->>'code') IS DISTINCT FROM 'NOT_CANCELLABLE' THEN
    RAISE EXCEPTION '773: a second cancel returned %, expected NOT_CANCELLABLE', v_r::text;
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = o1;
  IF o.dispatch_status IS DISTINCT FROM 'CANCELLED' OR o.status <> 'cancelled' THEN
    RAISE EXCEPTION '773: a second cancel changed the order to % / %', o.status, o.dispatch_status;
  END IF;
END $do$;
$t4$, '773 a second cancel is still refused and changes nothing');

-- t5: a path that only flips is_active still ends with a closed room (the repro)
SELECT lives_ok($t5$
DO $do$
DECLARE r2 uuid := (SELECT v FROM _773_fx WHERE k='r2'); rm public.chat_rooms%ROWTYPE;
BEGIN
  UPDATE public.chat_rooms SET is_active = false, updated_at = now() WHERE id = r2;
  SELECT * INTO rm FROM public.chat_rooms WHERE id = r2;
  IF rm.is_active THEN
    RAISE EXCEPTION '773: the room is still active after a close';
  END IF;
  IF rm.status <> 'closed' THEN
    RAISE EXCEPTION '773: is_active = false left status = % (the repro)', rm.status;
  END IF;
  IF rm.closed_at IS NULL OR rm.closed_reason IS DISTINCT FROM 'room_closed' THEN
    RAISE EXCEPTION '773: close evidence not stamped - closed_at %, reason %', rm.closed_at, rm.closed_reason;
  END IF;
END $do$;
$t5$, '773 a close that only flips is_active still ends as a closed room');

-- t6: an insert that arrives closed keeps the closer's own reason
SELECT lives_ok($t6$
DO $do$
DECLARE mo uuid := (SELECT v FROM _773_fx WHERE k='mo'); cu uuid := (SELECT v FROM _773_fx WHERE k='cu');
  o2 uuid := (SELECT v FROM _773_fx WHERE k='o2'); r3 uuid := gen_random_uuid(); rm public.chat_rooms%ROWTYPE;
BEGIN
  INSERT INTO public.chat_rooms(id,room_type,order_chat_kind,participant_ids,order_id,is_active,priority,status,closed_reason)
  VALUES (r3,'order','delivery',ARRAY[cu,mo],o2,false,'low','open','merchant');
  SELECT * INTO rm FROM public.chat_rooms WHERE id = r3;
  IF rm.status <> 'closed' THEN
    RAISE EXCEPTION '773: an inserted inactive room kept status = %', rm.status;
  END IF;
  IF rm.closed_reason IS DISTINCT FROM 'merchant' THEN
    RAISE EXCEPTION '773: the closer reason was overwritten with %', rm.closed_reason;
  END IF;
  IF rm.closed_at IS NULL THEN
    RAISE EXCEPTION '773: closed_at not stamped on insert';
  END IF;
END $do$;
$t6$, '773 an inactive room inserted with a reason keeps that reason');

-- t7: a support room closed with no reason at all still closes (the path the
-- constraint would have rejected: close_support_chat sets is_active = false and
-- stores no reason)
SELECT lives_ok($t7$
DO $do$
DECLARE cu uuid := (SELECT v FROM _773_fx WHERE k='cu'); mo uuid := (SELECT v FROM _773_fx WHERE k='mo');
  rs uuid := gen_random_uuid(); rm public.chat_rooms%ROWTYPE;
BEGIN
  INSERT INTO public.chat_rooms(id,room_type,participant_ids,is_active,priority,status)
  VALUES (rs,'support',ARRAY[cu,mo],true,'low','open');
  UPDATE public.chat_rooms SET is_active = false WHERE id = rs;
  SELECT * INTO rm FROM public.chat_rooms WHERE id = rs;
  IF rm.status <> 'closed' OR rm.closed_at IS NULL THEN
    RAISE EXCEPTION '773: a support room closed with no reason stayed % (closed_at %)', rm.status, rm.closed_at;
  END IF;
  IF rm.closed_reason IS DISTINCT FROM 'room_closed' THEN
    RAISE EXCEPTION '773: a reasonless support close stored reason %', rm.closed_reason;
  END IF;
END $do$;
$t7$, '773 a support room closed with no reason closes and records room_closed');

SELECT * FROM finish();
ROLLBACK;
