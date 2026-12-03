-- Rollback-only. Requires migration 621.
-- admin_delete_chat: owner and unscoped admins delete any non-order room;
-- a scoped admin only inside their own region; participants (customer, driver,
-- merchant) can no longer delete a support room; order rooms stay refused.
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz621-cust@example.invalid','{"user_type":"customer","full_name":"zz621 c"}'::jsonb),
  (gen_random_uuid(),'zz621-owner@example.invalid','{"user_type":"admin","full_name":"zz621 o"}'::jsonb),
  (gen_random_uuid(),'zz621-gov@example.invalid','{"user_type":"admin","full_name":"zz621 g"}'::jsonb),
  (gen_random_uuid(),'zz621-gov2@example.invalid','{"user_type":"admin","full_name":"zz621 g2"}'::jsonb);
-- users.region_id and chat_rooms.region_id are FKs to regions(id).
insert into public.regions(id, code, type, name_ar, name_en) values
  ('00000000-0000-4000-8000-000000062101'::uuid, 'zz621-r1', 'governorate', 'zz621 r1', 'zz621 r1'),
  ('00000000-0000-4000-8000-000000062102'::uuid, 'zz621-r2', 'governorate', 'zz621 r2', 'zz621 r2');
do $test$
declare
  c uuid; o uuid; g1 uuid; g2 uuid;
  r1 uuid := '00000000-0000-4000-8000-000000062101'::uuid;
  r2 uuid := '00000000-0000-4000-8000-000000062102'::uuid;
  rm_cust uuid; rm_g1 uuid; rm_order uuid;
  n int; v_err text;
begin
  select id into c from public.users where email='zz621-cust@example.invalid';
  select id into o from public.users where email='zz621-owner@example.invalid';
  select id into g1 from public.users where email='zz621-gov@example.invalid';
  select id into g2 from public.users where email='zz621-gov2@example.invalid';
  update public.users set role='owner', user_type='admin' where id=o;
  -- Scoped admins: _is_active_admin_uid wants role 'admin' plus an active
  -- admin_management row; _admin_write_scope wants an admin_region_assignments
  -- row covering the room region.
  update public.users set role='admin', user_type='admin', region_id=r1 where id=g1;
  update public.users set role='admin', user_type='admin', region_id=r2 where id=g2;
  insert into public.admin_management(admin_id, supervisor_id, is_active)
    values (g1, o, true), (g2, o, true);
  insert into public.admin_region_assignments(admin_id, region_id, scope, created_by)
    values (g1, r1, 'self', o), (g2, r2, 'self', o);

  insert into public.chat_rooms(room_type,participant_ids,is_active,status,region_id)
    values ('support',array[c,o],true,'open',r1) returning id into rm_cust;
  insert into public.chat_rooms(room_type,participant_ids,is_active,status,region_id)
    values ('support',array[c,g1],true,'open',r1) returning id into rm_g1;
  -- 521 requires an order kind on every order room.
  insert into public.chat_rooms(room_type,participant_ids,is_active,status,region_id,order_chat_kind)
    values ('order',array[c,o],true,'open',r1,'merchant') returning id into rm_order;
  insert into public.chat_messages(room_id,sender_id,message) values (rm_cust,c,'hi');

  -- 1. a participant (customer) cannot delete the support room
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_delete_chat(rm_cust);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'forbidden', '621: participant delete must be refused, got ' || coalesce(v_err,'success');
  select count(*) into n from public.chat_rooms where id=rm_cust;
  assert n = 1, '621: refused delete must leave the room';

  -- 2. a governorate admin of another region cannot delete it
  perform set_config('request.jwt.claims', json_build_object('sub',g2,'role','authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_delete_chat(rm_cust);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'forbidden', '621: out-of-region admin must be refused, got ' || coalesce(v_err,'success');

  -- 3. a governorate admin of the room region can delete it
  perform set_config('request.jwt.claims', json_build_object('sub',g1,'role','authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_delete_chat(rm_g1);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, '621: in-region admin delete failed: ' || coalesce(v_err,'');
  select count(*) into n from public.chat_rooms where id=rm_g1;
  assert n = 0, '621: in-region admin delete removed the room';

  -- 4. the owner can delete a support room it does not participate in
  perform set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_delete_chat(rm_cust);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, '621: owner delete failed: ' || coalesce(v_err,'');
  select count(*) into n from public.chat_messages where room_id=rm_cust;
  assert n = 0, '621: owner delete removed the messages';

  -- 5. order rooms stay refused, even for the owner
  perform set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_delete_chat(rm_order);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'forbidden', '621: order room delete must stay refused, got ' || coalesce(v_err,'success');
end
$test$;
rollback;
