-- Rollback-only. Requires migration 686.
-- A voice message without a positive duration_ms is rejected on INSERT and
-- on UPDATE; a voice message with a duration passes, and text messages are
-- unaffected. Rows that render as voice through audio_url alone — a NULL
-- type or a 'text' type with an audio_url — are rejected too (tests 9-10).
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz686-cust@example.invalid','{"user_type":"customer","full_name":"zz686 c"}'::jsonb);
do $test$
declare
  c uuid; rm uuid;
  v_err text; n int;
begin
  select id into c from public.users where email='zz686-cust@example.invalid';
  insert into public.chat_rooms(room_type,participant_ids,is_active,status)
    values ('support',array[c],true,'open') returning id into rm;

  -- 1. a voice message with no meta_data at all is rejected
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type,audio_url)
      values (rm,c,'voice','audio','chat_attachments/x.m4a');
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'AUDIO_DURATION_REQUIRED', '686: audio without duration must be rejected, got ' || coalesce(v_err,'success');

  -- 2. a zero duration is rejected
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type,audio_url,meta_data)
      values (rm,c,'voice','audio','chat_attachments/x.m4a','{"duration_ms":0}'::jsonb);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'AUDIO_DURATION_REQUIRED', '686: zero duration must be rejected, got ' || coalesce(v_err,'success');

  -- 3. a negative duration is rejected
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type,audio_url,meta_data)
      values (rm,c,'voice','audio','chat_attachments/x.m4a','{"duration_ms":-5}'::jsonb);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'AUDIO_DURATION_REQUIRED', '686: negative duration must be rejected, got ' || coalesce(v_err,'success');

  -- 4. a voice message with a positive duration passes
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type,audio_url,meta_data)
      values (rm,c,'voice','audio','chat_attachments/x.m4a','{"duration_ms":65000}'::jsonb);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, '686: audio with duration must pass: ' || coalesce(v_err,'');
  select count(*) into n from public.chat_messages
    where room_id = rm and (meta_data ->> 'duration_ms') = '65000';
  assert n = 1, '686: audio with duration must land';

  -- 5. stripping the duration off an existing voice message is rejected
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    update public.chat_messages set meta_data = '{}'::jsonb
      where room_id = rm and message_type = 'audio';
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'AUDIO_DURATION_REQUIRED', '686: update stripping duration must be rejected, got ' || coalesce(v_err,'success');

  -- 6. text messages are unaffected (no duration needed)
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
  assert v_err is null, '686: text must pass: ' || coalesce(v_err,'');

  -- 7. a null duration_ms is rejected (key present, value null)
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type,audio_url,meta_data)
      values (rm,c,'voice','audio','chat_attachments/x.m4a','{"duration_ms":null}'::jsonb);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'AUDIO_DURATION_REQUIRED', '686: null duration must be rejected, got ' || coalesce(v_err,'success');

  -- 8. a non-numeric duration_ms is rejected (no cast error)
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type,audio_url,meta_data)
      values (rm,c,'voice','audio','chat_attachments/x.m4a','{"duration_ms":"abc"}'::jsonb);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'AUDIO_DURATION_REQUIRED', '686: non-numeric duration must be rejected, got ' || coalesce(v_err,'success');

  -- 9. a null type with an audio_url renders as voice, so it needs a duration too
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type,audio_url,meta_data)
      values (rm,c,'voice',null,'chat_attachments/x.m4a','{}'::jsonb);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'AUDIO_DURATION_REQUIRED', '686: null-type audio_url without duration must be rejected, got ' || coalesce(v_err,'success');

  -- 10. a 'text' type with an audio_url renders as voice, so it needs a duration too
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    insert into public.chat_messages(room_id,sender_id,message,message_type,audio_url,meta_data)
      values (rm,c,'voice','text','chat_attachments/x.m4a','{}'::jsonb);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'AUDIO_DURATION_REQUIRED', '686: text-type audio_url without duration must be rejected, got ' || coalesce(v_err,'success');
end
$test$;
rollback;
