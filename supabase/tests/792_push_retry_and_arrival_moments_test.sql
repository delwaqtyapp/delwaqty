-- 792: push retry with backoff, flush on registration, vault read, and the two
-- delivery moments. Synthetic fixtures, transaction-wrapped: everything rolls back.
-- Requires migration 792.
BEGIN;
-- Inserting a notification dispatches it (trigger), so fixtures are put into the
-- wanted state with an update afterwards.
CREATE FUNCTION pg_temp.fx792(p_user uuid, p_status text, p_err text, p_att int, p_last timestamptz, p_created timestamptz)
RETURNS uuid LANGUAGE plpgsql AS $f$
DECLARE v uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.notifications(id,user_id,title,body,type,send_push) VALUES (v,p_user,'t','b','order',true);
  UPDATE public.notifications SET push_status=p_status, push_error=p_err, push_attempts=p_att,
         push_last_attempt_at=p_last, created_at=p_created WHERE id=v;
  RETURN v;
END $f$;
DO $test$
DECLARE
  cu uuid := gen_random_uuid(); mu uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  ou uuid := gen_random_uuid(); nu uuid := gen_random_uuid();
  mid uuid := gen_random_uuid(); oid uuid := gen_random_uuid();
  dr uuid := gen_random_uuid(); rid uuid := gen_random_uuid();
  n1 uuid; n2 uuid; n3 uuid; n4 uuid; n5 uuid; n6 uuid; n7 uuid;
  v jsonb; n int; t text; st text; er text; at_ int; tok text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[cu,mu,du,ou,nu]) z;
  INSERT INTO public.users(id,email,full_name,role) SELECT z, z::text||'@example.invalid','792 fixture','customer' FROM unnest(ARRAY[cu,mu,du,ou,nu]) z ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,status) VALUES (mid,mu,'792 merchant','active');
  INSERT INTO public.orders(id,user_id,merchant_id,status,subtotal,total_amount) VALUES (oid,cu,mid,'ready',10,10);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status) VALUES (dr,du,'792 driver',true,true,'verified');
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
    VALUES (rid,cu,dr,oid,'courier','motorcycle','matched','pending','cash',30,0,0,0.001,0.001);

  -- the dispatch config is a single row; make it usable inside this transaction
  INSERT INTO public.notification_push_config(id,is_enabled,function_url,auth_token)
    VALUES (1,true,'https://example.invalid/send-push','792-test-token')
    ON CONFLICT (id) DO UPDATE SET is_enabled=true, function_url='https://example.invalid/send-push', auth_token='792-test-token';
  tok := public._push_auth_token();
  ASSERT tok IS NOT NULL AND btrim(tok) <> '', '792 B: the push token resolves (vault or fallback)';

  -- ---------------------------------------------------------------- C. retry
  INSERT INTO public.notification_tokens(user_id,token,platform,device_id,is_active,app) VALUES
    (mu,'792-tok-mu','android','dev-mu',true,'provider'),
    (ou,'792-tok-ou','android','dev-ou',false,'customer');

  -- a user who never registered a device is left alone
  n1 := pg_temp.fx792(cu,'failed','no_active_tokens',0,NULL,now());
  -- retryable failure, due
  n2 := pg_temp.fx792(mu,'failed','pg_net_error',1,now()-interval '2 minutes',now());
  -- retryable failure, not yet due (backoff after attempt 1 is one minute)
  n3 := pg_temp.fx792(mu,'failed','pg_net_error',1,now()-interval '20 seconds',now());
  -- permanent fault: bad request is never re-sent
  n4 := pg_temp.fx792(mu,'failed','fcm_400:bad',1,now()-interval '2 hours',now());
  -- user whose only device is gone
  n5 := pg_temp.fx792(ou,'failed','no_active_tokens',0,NULL,now());
  -- attempts used up
  n6 := pg_temp.fx792(mu,'failed','pg_net_error',5,now()-interval '2 hours',now());
  -- older than the 60 minute window
  n7 := pg_temp.fx792(mu,'failed','pg_net_error',0,NULL,now()-interval '3 hours');

  PERFORM public.retry_undelivered_pushes();

  SELECT push_status, push_attempts INTO st, at_ FROM public.notifications WHERE id=n1;
  ASSERT st='failed' AND at_=0, '792 C1: a never-registered user is not retried: '||st||'/'||at_;
  SELECT push_status, push_attempts INTO st, at_ FROM public.notifications WHERE id=n2;
  ASSERT at_=2 AND st IN ('pending','failed'), '792 C2: a due retry is dispatched once: '||st||'/'||at_;
  SELECT push_attempts INTO at_ FROM public.notifications WHERE id=n3;
  ASSERT at_=1, '792 C3: a retry that is not due yet waits: '||at_;
  SELECT push_attempts INTO at_ FROM public.notifications WHERE id=n4;
  ASSERT at_=1, '792 C4: a permanent fault is not re-sent';
  SELECT push_error, push_attempts INTO er, at_ FROM public.notifications WHERE id=n5;
  ASSERT er='undelivered_no_active_device' AND at_=5, '792 C5: a lost device is marked undelivered: '||er;
  SELECT push_attempts INTO at_ FROM public.notifications WHERE id=n6;
  ASSERT at_=5, '792 C6: exhausted attempts are not re-sent';
  SELECT push_attempts INTO at_ FROM public.notifications WHERE id=n7;
  ASSERT at_=0, '792 C7: nothing older than 60 minutes is re-sent';

  -- reconcile: a call lost for 10 minutes fails as no_response and is retried
  n1 := pg_temp.fx792(mu,'pending',NULL,0,NULL,now()-interval '10 minutes');
  PERFORM public.reconcile_pending_pushes();
  SELECT push_attempts INTO at_ FROM public.notifications WHERE id=n1;
  ASSERT at_=1, '792 C8: reconcile hands a lost pending push to the retry';

  -- flush on registration
  n1 := pg_temp.fx792(nu,'failed','no_active_tokens',0,NULL,now());
  PERFORM set_config('request.jwt.claims', json_build_object('sub',nu,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', nu::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.register_device_token('792-tok-nu','android','dev-nu','1.2.3','customer');
  PERFORM set_config('role','none',true);
  SELECT push_attempts INTO at_ FROM public.notifications WHERE id=n1;
  ASSERT at_=1, '792 C9: registering a device re-sends the failed push: '||at_;
  SELECT app_version INTO t FROM public.notification_tokens WHERE token='792-tok-nu';
  ASSERT t='1.2.3', '792 C10: the app version is stored';

  -- the heartbeat check
  PERFORM set_config('role','authenticated',true);
  ASSERT public.check_device_token('792-tok-nu')='active', '792 C11 active';
  ASSERT public.check_device_token('792-nope')='missing', '792 C11 missing';
  PERFORM set_config('role','none',true);
  UPDATE public.notification_tokens SET is_active=false WHERE token='792-tok-nu';
  PERFORM set_config('role','authenticated',true);
  ASSERT public.check_device_token('792-tok-nu')='inactive', '792 C11 inactive';
  PERFORM set_config('role','none',true);

  -- ------------------------------------------------- D. arrival moments
  -- captain reaches the merchant
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_arrive(rid, dr);
  ASSERT v->>'success'='true', '792 D1 arrive: '||v::text;
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=mu AND idempotency_key='order-'||oid::text||'-captain-arrived-m';
  ASSERT n=1, '792 D2: the merchant is told the captain arrived';
  SELECT title INTO t FROM public.notifications WHERE user_id=mu AND idempotency_key='order-'||oid::text||'-captain-arrived-m';
  ASSERT t ~ '[\u0600-\u06FF]' OR t LIKE 'Captain%', '792 D2b: titled in Arabic or English';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=cu AND idempotency_key LIKE 'order-'||oid::text||'-captain-%';
  ASSERT n=0, '792 D3: the customer is NOT told "at the door" while the captain is at the shop';

  -- not allowed before the trip starts
  PERFORM set_config('role','authenticated',true);
  v := public.driver_arrive_at_dropoff(rid, dr);
  ASSERT v->>'reason'='invalid_transition', '792 D4: not at dropoff before inTrip: '||v::text;
  PERFORM set_config('role','none',true);

  UPDATE public.rides SET status='inTrip', started_at=now(), picked_up_at=now() WHERE id=rid;

  -- another user cannot act for this captain
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cu,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_arrive_at_dropoff(rid, dr);
  ASSERT v->>'reason'='forbidden', '792 D5: only the captain: '||v::text;
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_arrive_at_dropoff(rid, dr);
  ASSERT v->>'success'='true' AND v->>'at_dropoff'='true', '792 D6: captain at the customer: '||v::text;
  v := public.driver_arrive_at_dropoff(rid, dr);
  ASSERT v->>'already'='true', '792 D7: second tap is a no-op: '||v::text;
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=cu AND idempotency_key='order-'||oid::text||'-captain-at-gate';
  ASSERT n=1, '792 D8: the customer is told once';
  SELECT count(*) INTO n FROM public.trip_events WHERE ride_id=rid AND event_type='driver_at_dropoff';
  ASSERT n=1, '792 D9: one trip event';
  ASSERT (SELECT status FROM public.rides WHERE id=rid)='inTrip', '792 D10: the ride status did not change';
  ASSERT (SELECT status FROM public.orders WHERE id=oid)='delivering', '792 D11: order stays on the way (existing sync)';

  -- completing still works and the earlier five milestones are untouched
  UPDATE public.rides SET status='completed', completed_at=now() WHERE id=rid;
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=cu AND idempotency_key IN ('order-'||oid::text||'-delivering','order-'||oid::text||'-delivered');
  ASSERT n=2, '792 D12: on the way and delivered still fire: '||n;

  -- clients cannot reach internals
  ASSERT NOT has_function_privilege('authenticated','public._enqueue_push(uuid)','EXECUTE'), '792 E1 enqueue';
  ASSERT NOT has_function_privilege('authenticated','public._flush_recent_pushes(uuid)','EXECUTE'), '792 E2 flush';
  ASSERT NOT has_function_privilege('anon','public.driver_arrive_at_dropoff(uuid,uuid)','EXECUTE'), '792 E3 anon';
END
$test$;
ROLLBACK;
