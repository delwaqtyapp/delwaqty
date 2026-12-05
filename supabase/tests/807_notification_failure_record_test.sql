-- 807: the notification failure record. Synthetic fixtures, transaction-wrapped:
-- everything rolls back. Requires migrations 792 and 807.
BEGIN;
DO $test$
DECLARE
  cu uuid := gen_random_uuid(); mu uuid := gen_random_uuid(); ou uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  mid uuid := gen_random_uuid(); oid uuid := gen_random_uuid(); oid2 uuid := gen_random_uuid();
  dr uuid := gen_random_uuid(); rid uuid := gen_random_uuid();
  ghost uuid := gen_random_uuid();
  n int; n0 int; r record; v jsonb; st text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[cu,mu,ou,du]) z;
  INSERT INTO public.users(id,email,full_name,role) SELECT z, z::text||'@example.invalid','807 fixture','customer' FROM unnest(ARRAY[cu,mu,ou,du]) z ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner', account_status='active' WHERE id=ou;
  INSERT INTO public.merchants(id,owner_user_id,name,status) VALUES (mid,mu,'807 merchant','active');
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status) VALUES (dr,du,'807 driver',true,true,'verified');

  -- A. success path writes no record
  SELECT count(*) INTO n0 FROM public.notification_failures;
  PERFORM public._notify_user(cu,'a','b','c','d','order','order',oid,'x','/orders','807-ok-'||oid::text);
  SELECT count(*) INTO n FROM public.notification_failures;
  ASSERT n = n0, '807 A1: a delivered notification leaves no failure row';
  ASSERT EXISTS (SELECT 1 FROM public.notifications WHERE idempotency_key='807-ok-'||oid::text), '807 A2: the notification was inserted';

  -- B. a caught exception is swallowed AND recorded
  --    (an audience outside the table check makes the insert fail with 23514)
  PERFORM public._notify_user(cu,'a','b','c','d','order','order',oid,'x','/orders','807-bad-'||oid::text,'bogus');
  SELECT * INTO r FROM public.notification_failures WHERE idempotency_key='807-bad-'||oid::text;
  ASSERT r.kind='exception' AND r.source='_notify_user' AND r.sqlstate='23514' AND r.user_id=cu AND r.entity_id=oid AND r.entity_type='order',
    '807 B1: exception row with user, entity and sqlstate: '||COALESCE(r.kind,'none')||'/'||COALESCE(r.sqlstate,'-');
  ASSERT NOT EXISTS (SELECT 1 FROM public.notifications WHERE idempotency_key='807-bad-'||oid::text), '807 B2: nothing half-inserted';

  -- C. the two quiet exits
  PERFORM public._notify_user(ghost,'a','b','c','d','order','order',oid,'x','/orders','807-ghost');
  ASSERT EXISTS (SELECT 1 FROM public.notification_failures WHERE kind='user_not_found' AND user_id=ghost AND entity_id=oid), '807 C1: user_not_found';
  PERFORM public._notify_user(NULL,'a','b','c','d','order','order',oid,'x','/orders','807-null-user');
  ASSERT EXISTS (SELECT 1 FROM public.notification_failures WHERE kind='no_recipient' AND idempotency_key='807-null-user'), '807 C2: no_recipient (null user)';
  PERFORM public._notify_user(cu,'a','b','c','d','order','order',oid,'x','/orders',NULL);
  ASSERT EXISTS (SELECT 1 FROM public.notification_failures WHERE kind='no_recipient' AND user_id=cu AND idempotency_key IS NULL AND entity_id=oid), '807 C3: no_recipient (null key)';

  -- D. a lost notification does not touch the order, and is recorded by source
  ALTER TABLE public.notifications ADD CONSTRAINT zz807_block CHECK (type <> 'order') NOT VALID;
  INSERT INTO public.orders(id,user_id,merchant_id,status,subtotal,total_amount) VALUES (oid2,cu,mid,'pending',10,10);
  ASSERT EXISTS (SELECT 1 FROM public.orders WHERE id=oid2), '807 D1: the order insert succeeds although its notification fails';
  ASSERT EXISTS (SELECT 1 FROM public.notification_failures WHERE source='notify_order_events' AND kind='exception' AND entity_id=oid2 AND user_id=cu), '807 D2: new-order failure recorded by notify_order_events';
  UPDATE public.orders SET status='confirmed' WHERE id=oid2;
  ASSERT (SELECT status FROM public.orders WHERE id=oid2)='confirmed', '807 D3: the status update succeeds';
  ASSERT EXISTS (SELECT 1 FROM public.notification_failures WHERE source='_notify_user' AND kind='exception' AND entity_id=oid2 AND idempotency_key='order-'||oid2::text||'-confirmed'), '807 D4: status-change failure recorded, queryable by order and key';
  ALTER TABLE public.notifications DROP CONSTRAINT zz807_block;

  -- E. the record cannot be the reason a delivery fails: make the table unusable
  ALTER TABLE public.notification_failures RENAME TO notification_failures_x;
  PERFORM public._notify_user(cu,'a','b','c','d','order','order',oid,'x','/orders','807-bad2','bogus');
  PERFORM public._notify_user(ghost,'a','b','c','d','order','order',oid,'x','/orders','807-ghost2');
  ALTER TABLE public.notification_failures_x RENAME TO notification_failures;
  ASSERT NOT EXISTS (SELECT 1 FROM public.notification_failures WHERE idempotency_key IN ('807-bad2','807-ghost2')), '807 E1: with the table gone nothing was recorded and nothing raised';

  -- F. ride arrival trigger keeps working and records a missing recipient
  UPDATE public.orders SET status='ready' WHERE id=oid2;
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
    VALUES (rid,cu,dr,oid2,'courier','motorcycle','matched','pending','cash',30,0,0,0.001,0.001);
  UPDATE public.merchants SET owner_user_id=NULL WHERE id=mid;
  UPDATE public.rides SET status='arrived', arrived_at=now() WHERE id=rid;
  ASSERT (SELECT status FROM public.rides WHERE id=rid)='arrived', '807 F1: the ride update succeeds';
  ASSERT EXISTS (SELECT 1 FROM public.notification_failures WHERE source='_trg_ride_arrival_notify' AND kind='no_recipient' AND entity_id=oid2), '807 F2: merchant with no owner recorded';
  UPDATE public.merchants SET owner_user_id=mu WHERE id=mid;

  -- G. read path: owner only
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cu,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  BEGIN
    PERFORM public.admin_notification_failures();
    ASSERT false, '807 G1: a customer must be refused';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS st = MESSAGE_TEXT;
    ASSERT st = 'FORBIDDEN', '807 G1: forbidden, got '||st;
  END;
  BEGIN
    PERFORM public.notification_failures_daily();
    ASSERT false, '807 G2: a customer must be refused';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS st = MESSAGE_TEXT;
    ASSERT st = 'FORBIDDEN', '807 G2: forbidden, got '||st;
  END;
  BEGIN
    PERFORM 1 FROM public.notification_failures LIMIT 1;
    ASSERT false, '807 G3: the table must not be readable by clients';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',ou,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', ou::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_notification_failures(NULL, oid2, NULL, NULL, 100);
  ASSERT jsonb_array_length(v) >= 3, '807 G4: by order: '||jsonb_array_length(v);
  v := public.admin_notification_failures(cu, NULL, NULL, NULL, 2);
  ASSERT jsonb_array_length(v) = 2, '807 G5: by user, limit honoured';
  v := public.notification_failures_daily(14);
  ASSERT jsonb_array_length(v) >= 1 AND (v->0->>'failures')::int >= 1, '807 G6: daily counts: '||v::text;
  PERFORM set_config('role','none',true);

  ASSERT NOT has_function_privilege('authenticated','public._log_notification_failure(text,text,uuid,text,uuid,text,text,text)','EXECUTE'), '807 H1 helper not callable by clients';
  ASSERT NOT has_function_privilege('anon','public.admin_notification_failures(uuid,uuid,timestamptz,timestamptz,integer)','EXECUTE'), '807 H2 anon';
END
$test$;
ROLLBACK;
