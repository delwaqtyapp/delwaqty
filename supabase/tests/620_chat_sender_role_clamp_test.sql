-- Rollback-only. Requires migration 620.
-- A chat message cannot claim an admin sender: the trigger clamps
-- is_from_admin / sender_type / meta_data.sender_role to the sender's real
-- users row, while a real admin keeps whatever it sends (downgrades allowed).
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz620-cust@example.invalid','{"user_type":"customer","full_name":"zz620 c"}'::jsonb),
  (gen_random_uuid(),'zz620-admin@example.invalid','{"user_type":"admin","full_name":"zz620 a"}'::jsonb),
  (gen_random_uuid(),'zz620-drv@example.invalid','{"user_type":"driver","full_name":"zz620 d"}'::jsonb);
do $test$
declare
  c uuid; a uuid; d uuid; rm uuid;
  v_type text; v_from boolean; v_meta jsonb;
begin
  select id into c from public.users where email='zz620-cust@example.invalid';
  select id into a from public.users where email='zz620-admin@example.invalid';
  select id into d from public.users where email='zz620-drv@example.invalid';
  update public.users set role='admin', user_type='admin' where id=a;
  update public.users set role='driver', user_type='driver' where id=d;

  insert into public.chat_rooms(room_type,participant_ids,is_active,status)
    values ('support',array[c,a,d],true,'open') returning id into rm;

  -- 1. a customer claiming admin is clamped to their real type, other meta kept
  -- auth.uid() reads request.jwt.claim.sub first, so both are set
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  insert into public.chat_messages(room_id,sender_id,message,sender_type,is_from_admin,meta_data)
    values (rm,c,'claim-admin','admin',true,'{"sender_role":"admin","sender_name":"zz"}'::jsonb);
  reset role;
  select sender_type, is_from_admin, meta_data into v_type, v_from, v_meta
    from public.chat_messages where room_id=rm and message='claim-admin';
  assert v_from is false, '620: is_from_admin must be clamped for a non-admin';
  assert v_type = 'customer', '620: sender_type must be the sender real user_type, got ' || coalesce(v_type,'null');
  assert v_meta ->> 'sender_role' = 'customer', '620: meta sender_role must be clamped';
  assert v_meta ->> 'sender_name' = 'zz', '620: unrelated meta must be kept';

  -- 2. the owner spelling of the claim is clamped too
  -- auth.uid() reads request.jwt.claim.sub first, so both are set
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  insert into public.chat_messages(room_id,sender_id,message,sender_type,is_from_admin,meta_data)
    values (rm,c,'claim-owner','owner',true,'{"sender_role":"super_admin"}'::jsonb);
  reset role;
  select sender_type, is_from_admin, meta_data into v_type, v_from, v_meta
    from public.chat_messages where room_id=rm and message='claim-owner';
  assert v_from is false, '620: owner claim clamped';
  assert v_type = 'customer', '620: owner sender_type clamped';
  assert v_meta ->> 'sender_role' = 'customer', '620: super_admin meta claim clamped';

  -- 3. a driver claiming admin is clamped to driver
  -- auth.uid() reads request.jwt.claim.sub first, so both are set
  perform set_config('request.jwt.claims', json_build_object('sub',d,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', d::text, true);
  set local role authenticated;
  insert into public.chat_messages(room_id,sender_id,message,sender_type,is_from_admin)
    values (rm,d,'driver-claim','admin',true);
  reset role;
  select sender_type, is_from_admin into v_type, v_from
    from public.chat_messages where room_id=rm and message='driver-claim';
  assert v_from is false, '620: driver is_from_admin clamped';
  assert v_type = 'driver', '620: driver sender_type kept as the real type';

  -- 3b. lateral claims: a customer cannot store driver / provider / merchant
  -- auth.uid() reads request.jwt.claim.sub first, so both are set
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  insert into public.chat_messages(room_id,sender_id,message,sender_type,is_from_admin,meta_data)
    values (rm,c,'claim-driver','driver',false,'{"sender_role":"provider"}'::jsonb);
  reset role;
  select sender_type, meta_data into v_type, v_meta
    from public.chat_messages where room_id=rm and message='claim-driver';
  assert v_type = 'customer', '620: a customer cannot store sender_type driver, got ' || coalesce(v_type,'null');
  assert v_meta ->> 'sender_role' = 'customer', '620: a customer cannot store meta provider';

  -- 3c. delivery normalizes to driver: a customer claiming delivery is clamped,
  -- a real driver claiming delivery is stored as driver
  -- auth.uid() reads request.jwt.claim.sub first, so both are set
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  insert into public.chat_messages(room_id,sender_id,message,sender_type)
    values (rm,c,'claim-delivery','delivery');
  reset role;
  select sender_type into v_type from public.chat_messages where room_id=rm and message='claim-delivery';
  assert v_type = 'customer', '620: a customer cannot store delivery, got ' || coalesce(v_type,'null');

  -- auth.uid() reads request.jwt.claim.sub first, so both are set
  perform set_config('request.jwt.claims', json_build_object('sub',d,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', d::text, true);
  set local role authenticated;
  insert into public.chat_messages(room_id,sender_id,message,sender_type)
    values (rm,d,'driver-delivery','delivery');
  reset role;
  select sender_type into v_type from public.chat_messages where room_id=rm and message='driver-delivery';
  assert v_type = 'driver', '620: a real driver claiming delivery stores as driver, got ' || coalesce(v_type,'null');

  -- 3d. the guard also runs on UPDATE: a customer cannot escalate their own row
  -- auth.uid() reads request.jwt.claim.sub first, so both are set
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  update public.chat_messages
     set sender_type = 'admin', is_from_admin = true,
         meta_data = jsonb_set(coalesce(meta_data, '{}'::jsonb), '{sender_role}', '"admin"')
   where room_id = rm and message = 'claim-admin';
  reset role;
  select sender_type, is_from_admin, meta_data into v_type, v_from, v_meta
    from public.chat_messages where room_id = rm and message = 'claim-admin';
  assert v_from is false, '620: an UPDATE must not set is_from_admin for a non-admin';
  assert v_type = 'customer', '620: an UPDATE must not set sender_type admin, got ' || coalesce(v_type,'null');
  assert v_meta ->> 'sender_role' = 'customer', '620: an UPDATE must not set meta sender_role admin';

  -- 4. a real admin keeps the admin claim
  -- auth.uid() reads request.jwt.claim.sub first, so both are set
  perform set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', a::text, true);
  set local role authenticated;
  insert into public.chat_messages(room_id,sender_id,message,sender_type,is_from_admin,meta_data)
    values (rm,a,'admin-real','admin',true,'{"sender_role":"admin"}'::jsonb);
  reset role;
  select sender_type, is_from_admin, meta_data into v_type, v_from, v_meta
    from public.chat_messages where room_id=rm and message='admin-real';
  assert v_from is true, '620: a real admin keeps is_from_admin';
  assert v_type = 'admin', '620: a real admin keeps sender_type';
  assert v_meta ->> 'sender_role' = 'admin', '620: a real admin keeps the meta role';

  -- 5. a real admin may still downgrade
  -- auth.uid() reads request.jwt.claim.sub first, so both are set
  perform set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', a::text, true);
  set local role authenticated;
  insert into public.chat_messages(room_id,sender_id,message,sender_type,is_from_admin)
    values (rm,a,'admin-downgrade','customer',false);
  reset role;
  select sender_type, is_from_admin into v_type, v_from
    from public.chat_messages where room_id=rm and message='admin-downgrade';
  assert v_from is false, '620: downgrade keeps is_from_admin false';
  assert v_type = 'customer', '620: downgrade keeps sender_type customer';
end
$test$;
rollback;
