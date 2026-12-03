-- Staging rollback-only. Requires migration 619.
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz619-cust@example.invalid','{"user_type":"customer","full_name":"zz619 c"}'::jsonb),
  (gen_random_uuid(),'zz619-own@example.invalid','{"user_type":"customer","full_name":"zz619 o"}'::jsonb);
do $test$
declare c uuid; o uuid; rm uuid; g uuid; n int; t text; b text;
begin
  select id into c from public.users where email='zz619-cust@example.invalid';
  select id into o from public.users where email='zz619-own@example.invalid';
  update public.users set role='owner', account_status='active' where id=o;
  assert public._is_active_admin_uid(o), 'owner is an active admin';
  -- support room: non-admin sender, alternating turns
  insert into public.chat_rooms(room_type,participant_ids,is_active,status) values ('support',array[c,o],true,'open') returning id into rm;
  insert into public.chat_messages(room_id,sender_id,message,created_at) values (rm,c,'m1',now()+interval '1 seconds');
  select count(*), max(title), max(body) into n, t, b from public.notifications where user_id=o and data->>'entity_id'=rm::text;
  assert n = 1, 'first message of a turn notifies the owner once';
  assert t = U&'\0631\0633\0627\0644\0629 \062C\062F\064A\062F\0629' or t = 'New message', 'neutral title for a non-admin sender';
  assert t not like '%عميل%' and t not like '%ustomer%', 'not labelled customer';
  insert into public.chat_messages(room_id,sender_id,message,created_at) values (rm,o,'r1',now()+interval '2 seconds');
  select count(*) into n from public.notifications where user_id=c and data->>'entity_id'=rm::text;
  assert n = 1, 'admin reply notifies the customer once';
  insert into public.chat_messages(room_id,sender_id,message,created_at) values (rm,c,'m2',now()+interval '3 seconds');
  select count(*) into n from public.notifications where user_id=o and data->>'entity_id'=rm::text;
  assert n = 1, 'a second turn while the first is unread adds nothing';
  -- read re-arms
  update public.notifications set is_read=true, read_at=now() where user_id=o and data->>'entity_id'=rm::text;
  insert into public.chat_messages(room_id,sender_id,message,created_at) values (rm,o,'r2',now()+interval '4 seconds');
  insert into public.chat_messages(room_id,sender_id,message,created_at) values (rm,c,'m3',now()+interval '5 seconds');
  select count(*) into n from public.notifications where user_id=o and data->>'entity_id'=rm::text;
  assert n = 2, 'after reading, the next turn creates a new row';
  -- room read re-arms: owner opens the room (mark_support_room_read) -> own unread row is read
  select count(*) into n from public.notifications where user_id=o and data->>'entity_id'=rm::text and not is_read;
  assert n = 1, 'one unread collapsed row before the room is read';
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  set local role authenticated;
  perform public.mark_support_room_read(rm);
  reset role;
  select count(*) into n from public.notifications where user_id=o and data->>'entity_id'=rm::text and not is_read;
  assert n = 1, 'another participant reading the room does not touch the owner row';
  perform set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  set local role authenticated;
  perform public.mark_support_room_read(rm);
  reset role;
  select count(*) into n from public.notifications where user_id=o and data->>'entity_id'=rm::text and not is_read;
  assert n = 0, 'reading the room marks the caller own collapsed row read';
  insert into public.chat_messages(room_id,sender_id,message,created_at) values (rm,o,'r3',now()+interval '20 seconds');
  insert into public.chat_messages(room_id,sender_id,message,created_at) values (rm,c,'m4',now()+interval '21 seconds');
  select count(*) into n from public.notifications where user_id=o and data->>'entity_id'=rm::text and not is_read;
  assert n = 1, 'after the room is read the next turn notifies again';
  -- the unique index is the guard: a direct duplicate unread row is refused
  begin
    insert into public.notifications(user_id,title,body,type,data,idempotency_key,priority,send_push,audience)
    select user_id,title,body,type,data,'zz619-dup',priority,send_push,audience from public.notifications
     where user_id=o and data->>'entity_id'=rm::text and not is_read limit 1;
    assert false, 'duplicate unread collapsed row must be refused';
  exception when unique_violation then null;
  end;
  -- clients cannot call the helper
  assert not has_function_privilege('authenticated','public._notify_chat_user(uuid,text,text,text,text,text,text,uuid,text,text,text)','EXECUTE'), 'helper not executable by authenticated';
  assert not has_function_privilege('anon','public._notify_chat_user(uuid,text,text,text,text,text,text,uuid,text,text,text)','EXECUTE'), 'helper not executable by anon';
  -- general room is unchanged: no collapse, plain _notify_user rows
  insert into public.chat_rooms(room_type,participant_ids,is_active,status) values ('general',array[c,o],true,'open') returning id into g;
  insert into public.chat_messages(room_id,sender_id,message,created_at) values (g,o,'g1',now()+interval '6 seconds');
  insert into public.chat_messages(room_id,sender_id,message,created_at) values (g,c,'g2',now()+interval '7 seconds');
  insert into public.chat_messages(room_id,sender_id,message,created_at) values (g,o,'g3',now()+interval '8 seconds');
  select count(*) into n from public.notifications where user_id=c and data->>'entity_id'=g::text;
  assert n = 2, 'general room still notifies on every turn change';
  assert not exists (select 1 from public.notifications where data->>'entity_id'=g::text and data ? 'collapse'), 'general room rows carry no collapse marker';
end
$test$;
rollback;
