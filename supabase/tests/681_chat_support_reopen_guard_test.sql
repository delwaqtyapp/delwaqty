-- Rollback-only. Requires migration 681.
-- A closed support room cannot be reopened by direct update (any caller),
-- and only an admin in scope can reopen it through reopen_support_chat,
-- which reassigns the room, clears the close evidence and the stale
-- auto_delete_at, writes a SUPPORT_REOPENED audit row, and notifies every
-- other participant. Order rooms never reopen.
--
-- NOTE on roles: the fixup trigger passes through when current_user differs
-- from session_user (SECURITY DEFINER / service paths) and when auth.uid()
-- is NULL. pgTAP runs as postgres, so the direct-UPDATE parts below run
-- WITHOUT `set local role` (current_user = session_user = postgres, the
-- trigger applies, auth.uid() comes from the JWT settings alone). The RPC
-- parts run WITH `set local role authenticated` (like 621), so the definer
-- bypass inside the RPC behaves as it does behind PostgREST.
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz681-cust@example.invalid','{"user_type":"customer","full_name":"zz681 c"}'::jsonb),
  (gen_random_uuid(),'zz681-owner@example.invalid','{"user_type":"admin","full_name":"zz681 o"}'::jsonb),
  (gen_random_uuid(),'zz681-gov@example.invalid','{"user_type":"admin","full_name":"zz681 g"}'::jsonb),
  (gen_random_uuid(),'zz681-gov2@example.invalid','{"user_type":"admin","full_name":"zz681 g2"}'::jsonb);
insert into public.regions(id, code, type, name_ar, name_en) values
  ('00000000-0000-4000-8000-000000068101'::uuid, 'zz681-r1', 'governorate', 'zz681 r1', 'zz681 r1'),
  ('00000000-0000-4000-8000-000000068102'::uuid, 'zz681-r2', 'governorate', 'zz681 r2', 'zz681 r2');
do $test$
declare
  c uuid; o uuid; g1 uuid; g2 uuid;
  r1 uuid := '00000000-0000-4000-8000-000000068101'::uuid;
  r2 uuid := '00000000-0000-4000-8000-000000068102'::uuid;
  rm_closed uuid; rm_open uuid; rm_order uuid;
  v_active boolean; v_status text; v_closed timestamptz; v_auto timestamptz;
  v_assigned uuid; v_err text; n int;
begin
  select id into c from public.users where email='zz681-cust@example.invalid';
  select id into o from public.users where email='zz681-owner@example.invalid';
  select id into g1 from public.users where email='zz681-gov@example.invalid';
  select id into g2 from public.users where email='zz681-gov2@example.invalid';
  update public.users set role='owner', user_type='admin' where id=o;
  update public.users set role='admin', user_type='admin', region_id=r1 where id=g1;
  update public.users set role='admin', user_type='admin', region_id=r2 where id=g2;
  insert into public.admin_management(admin_id, supervisor_id, is_active)
    values (g1, o, true), (g2, o, true);
  insert into public.admin_region_assignments(admin_id, region_id, scope, created_by)
    values (g1, r1, 'self', o), (g2, r2, 'self', o);

  insert into public.chat_rooms(room_type,participant_ids,is_active,status,region_id,
      closed_at,closed_by,closed_reason,auto_delete_at,assigned_admin_id,assigned_at)
    values ('support',array[c,g1],false,'closed',r1,
      now() - interval '1 day', g1, 'admin', now() + interval '6 days', g1, now() - interval '2 days')
    returning id into rm_closed;
  insert into public.chat_rooms(room_type,participant_ids,is_active,status,region_id)
    values ('support',array[c,g1],true,'open',r1) returning id into rm_open;
  insert into public.chat_rooms(room_type,participant_ids,is_active,status,region_id,order_chat_kind,
      closed_at,closed_reason)
    values ('order',array[c,o],false,'closed',r1,'merchant',
      now() - interval '1 day', 'admin') returning id into rm_order;

  -- 681 FIX: the closed fixtures must be forced AFTER the insert. The
  -- baseline insert triggers rewrite a closed room on the way in: for a
  -- non-admin insert fixup_insert forces status='open' and clears the
  -- assignment/close time, then auto_route assigns the (now open) room to
  -- the region admin, so rm_closed landed 'assigned' with closed_at NULL
  -- and the section-1/2 freeze asserts read the trigger's rewrite, not
  -- the freeze. With the JWT cleared (auth.uid() NULL) both the fixup
  -- and the order guard pass through, so these UPDATEs land exactly.
  perform set_config('request.jwt.claim.sub', '', true);
  update public.chat_rooms set is_active = false, status = 'closed',
    closed_at = now() - interval '1 day', closed_by = g1, closed_reason = 'admin',
    auto_delete_at = now() + interval '6 days',
    assigned_admin_id = g1, assigned_at = now() - interval '2 days'
    where id = rm_closed;
  update public.chat_rooms set is_active = false, status = 'closed',
    closed_at = now() - interval '1 day', closed_reason = 'admin'
    where id = rm_order;

  -- 1. a participant cannot reopen by direct update (the R4-03 repro, silent before 681)
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  update public.chat_rooms set is_active = true where id = rm_closed;
  select is_active, status, closed_at, auto_delete_at into v_active, v_status, v_closed, v_auto
    from public.chat_rooms where id = rm_closed;
  assert v_active is false, '681: participant direct update must not reopen the room';
  assert v_status = 'closed', '681: participant direct update must not change status, got ' || coalesce(v_status,'null');
  assert v_closed is not null, '681: participant direct update must not clear closed_at';

  -- 2. an admin cannot reopen by direct update either (the freeze covers every caller)
  perform set_config('request.jwt.claims', json_build_object('sub',g1,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', g1::text, true);
  update public.chat_rooms set is_active = true, status = 'open', closed_at = null where id = rm_closed;
  select is_active, status, closed_at into v_active, v_status, v_closed
    from public.chat_rooms where id = rm_closed;
  assert v_active is false, '681: admin direct update must not reopen the room';
  assert v_status = 'closed', '681: admin direct update must not change status, got ' || coalesce(v_status,'null');
  assert v_closed is not null, '681: admin direct update must not clear closed_at';

  -- 3. a participant cannot reopen through the RPC
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    perform public.reopen_support_chat(rm_closed);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'Not authorized', '681: participant reopen must be refused, got ' || coalesce(v_err,'success');

  -- 4. an out-of-region admin cannot reopen through the RPC
  perform set_config('request.jwt.claims', json_build_object('sub',g2,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', g2::text, true);
  set local role authenticated;
  begin
    perform public.reopen_support_chat(rm_closed);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'Not authorized', '681: out-of-region admin reopen must be refused, got ' || coalesce(v_err,'success');

  -- 5. an in-region admin reopens: room live again, close evidence cleared,
  -- stale auto-delete cleared, audit written, the other participant notified
  perform set_config('request.jwt.claims', json_build_object('sub',g1,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', g1::text, true);
  set local role authenticated;
  begin
    perform public.reopen_support_chat(rm_closed);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, '681: in-region admin reopen failed: ' || coalesce(v_err,'');
  select is_active, status, closed_at, auto_delete_at, assigned_admin_id
    into v_active, v_status, v_closed, v_auto, v_assigned
    from public.chat_rooms where id = rm_closed;
  assert v_active is true, '681: reopened room must be active';
  assert v_status = 'assigned', '681: reopened room must be assigned, got ' || coalesce(v_status,'null');
  assert v_closed is null, '681: reopen must clear closed_at';
  assert v_auto is null, '681: reopen must clear the stale auto_delete_at';
  assert v_assigned = g1, '681: reopen must assign the room to the reopening admin';
  select count(*) into n from public.activity_logs
    where action = 'SUPPORT_REOPENED' and resource_id = rm_closed::text;
  assert n >= 1, '681: reopen must write a SUPPORT_REOPENED audit row';
  select count(*) into n from public.notifications
    where user_id = c and data ->> 'action' = 'reopened'
      and data ->> 'entity_id' = rm_closed::text
      and deep_link = '/support/room/' || rm_closed::text;
  assert n >= 1, '681: reopen must notify the other participant with a room link';

  -- 5b. the reopened room takes messages again
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  insert into public.chat_messages(room_id,sender_id,message) values (rm_closed,c,'back again');
  select count(*) into n from public.chat_messages where room_id = rm_closed and message = 'back again';
  assert n = 1, '681: message after reopen must land';

  -- 6. reopening an already-open room is refused
  perform set_config('request.jwt.claims', json_build_object('sub',g1,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', g1::text, true);
  set local role authenticated;
  begin
    perform public.reopen_support_chat(rm_open);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'ALREADY_OPEN', '681: reopen of an open room must be refused, got ' || coalesce(v_err,'success');

  -- 7. order rooms never reopen, even for the owner
  perform set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', o::text, true);
  set local role authenticated;
  begin
    perform public.reopen_support_chat(rm_order);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'ORDER_CHAT_CLOSED', '681: order room reopen must stay refused, got ' || coalesce(v_err,'success');
end
$test$;
rollback;
