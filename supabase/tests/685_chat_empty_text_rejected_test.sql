-- Rollback-only. Requires migration 685.
-- An empty text message is rejected on INSERT and on UPDATE; a real text
-- message passes, and media messages (content is the attachment) are
-- unaffected.
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz685-cust@example.invalid','{"user_type":"customer","full_name":"zz685 c"}'::jsonb);
do $test$
declare
  c uuid; rm uuid;
  v_err text; n int;
begin
  select id into c from public.users where email='zz685-cust@example.invalid';
  insert into public.chat_rooms(room_type,participant_ids,is_active,status)
    values ('support',array[c],true,'open') returning id into rm;

  -- 1. an empty text message is rejected
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type)
      values (rm,c,'','text');
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'EMPTY_MESSAGE', '685: empty text must be rejected, got ' || coalesce(v_err,'success');

  -- 2. a whitespace-only text message is rejected too
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type)
      values (rm,c,'   ','text');
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'EMPTY_MESSAGE', '685: whitespace-only text must be rejected, got ' || coalesce(v_err,'success');

  -- 3. a real text message passes
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type)
      values (rm,c,'hello','text');
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, '685: real text must pass: ' || coalesce(v_err,'');
  select count(*) into n from public.chat_messages where room_id = rm and message = 'hello';
  assert n = 1, '685: real text must land';

  -- 4. editing a message down to empty is rejected as well
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    update public.chat_messages set message = '' where room_id = rm and message = 'hello';
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'EMPTY_MESSAGE', '685: update to empty text must be rejected, got ' || coalesce(v_err,'success');
  select message into v_err from public.chat_messages where room_id = rm limit 1;
  assert v_err = 'hello', '685: refused update must leave the text';

  -- 5. media messages are unaffected: their content is the attachment
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type,file_url)
      values (rm,c,'','image','chat_attachments/x.png');
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, '685: media message must pass: ' || coalesce(v_err,'');

  -- 6. an empty message with a null type is rejected too (defaults to text)
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type)
      values (rm,c,'',null);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'EMPTY_MESSAGE', '685: empty message with null type must be rejected, got ' || coalesce(v_err,'success');
end
$test$;
rollback;
