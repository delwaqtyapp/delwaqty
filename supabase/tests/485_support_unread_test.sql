-- Staging rollback-only. Requires migration 485.
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz485-cust@example.invalid','{"user_type":"customer","full_name":"zz485 c"}'::jsonb),
  (gen_random_uuid(),'zz485-other@example.invalid','{"user_type":"customer","full_name":"zz485 o"}'::jsonb),
  (gen_random_uuid(),'zz485-adm@example.invalid','{"user_type":"customer","full_name":"zz485 a"}'::jsonb);
do $test$
declare c uuid; o uuid; a uuid; rm uuid; n int;
begin
  select id into c from public.users where email='zz485-cust@example.invalid';
  select id into o from public.users where email='zz485-other@example.invalid';
  select id into a from public.users where email='zz485-adm@example.invalid';
  insert into public.chat_rooms(room_type,participant_ids,is_active,status) values ('support',array[c,a],true,'assigned') returning id into rm;
  insert into public.chat_messages(room_id,sender_id,message,is_read) values (rm,a,'hello',false),(rm,a,'again',false),(rm,c,'mine',false);
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  set local role authenticated;
  assert public.my_unread_support_count() = 2, 'customer sees 2 unread from admin';
  -- a non-participant cannot mark and sees nothing
  perform set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  assert public.mark_support_room_read(rm) = 0, 'non participant marks nothing';
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  n := public.mark_support_room_read(rm);
  assert n = 2, 'participant marks the two incoming messages';
  assert public.my_unread_support_count() = 0, 'count clears';
  reset role;
  assert (select is_read from public.chat_messages where room_id=rm and message='mine') = false, 'own message untouched';
end
$test$;
rollback;
