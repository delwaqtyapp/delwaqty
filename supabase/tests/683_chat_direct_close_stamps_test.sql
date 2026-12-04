-- Rollback-only. Requires migration 683.
-- A direct-update close stamps status='closed', a close time, and clears
-- the assignment, for participants and admins alike; outside a close the
-- old freezes still stand.
--
-- NOTE on roles: the fixup trigger passes through when current_user differs
-- from session_user (SECURITY DEFINER / service paths) and when auth.uid()
-- is NULL. pgTAP runs as postgres, so the direct-UPDATE parts below run
-- WITHOUT `set local role` (current_user = session_user = postgres, the
-- trigger applies, auth.uid() comes from the JWT settings alone).
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz683-cust@example.invalid','{"user_type":"customer","full_name":"zz683 c"}'::jsonb),
  (gen_random_uuid(),'zz683-owner@example.invalid','{"user_type":"admin","full_name":"zz683 o"}'::jsonb),
  (gen_random_uuid(),'zz683-gov@example.invalid','{"user_type":"admin","full_name":"zz683 g"}'::jsonb);
insert into public.regions(id, code, type, name_ar, name_en) values
  ('00000000-0000-4000-8000-000000068301'::uuid, 'zz683-r1', 'governorate', 'zz683 r1', 'zz683 r1');
do $test$
declare
  c uuid; o uuid; g1 uuid;
  r1 uuid := '00000000-0000-4000-8000-000000068301'::uuid;
  rm_cust uuid; rm_admin uuid; rm_keep uuid;
  v_active boolean; v_status text; v_closed timestamptz; v_assigned uuid;
  v_priority text; v_assigned_at timestamptz;
begin
  select id into c from public.users where email='zz683-cust@example.invalid';
  select id into o from public.users where email='zz683-owner@example.invalid';
  select id into g1 from public.users where email='zz683-gov@example.invalid';
  update public.users set role='owner', user_type='admin' where id=o;
  update public.users set role='admin', user_type='admin', region_id=r1 where id=g1;
  insert into public.admin_management(admin_id, supervisor_id, is_active)
    values (g1, o, true);
  insert into public.admin_region_assignments(admin_id, region_id, scope, created_by)
    values (g1, r1, 'self', o);

  -- Assigned, open rooms (the R4-08 repro state: status 'assigned').
  insert into public.chat_rooms(room_type,participant_ids,is_active,status,region_id,
      assigned_admin_id,assigned_at,priority)
    values ('support',array[c,g1],true,'assigned',r1,g1,now() - interval '1 day','high')
    returning id into rm_cust;
  insert into public.chat_rooms(room_type,participant_ids,is_active,status,region_id,
      assigned_admin_id,assigned_at,priority)
    values ('support',array[c,g1],true,'assigned',r1,g1,now() - interval '1 day','high')
    returning id into rm_admin;
  insert into public.chat_rooms(room_type,participant_ids,is_active,status,region_id,
      assigned_admin_id,assigned_at,priority)
    values ('support',array[c,g1],true,'assigned',r1,g1,now() - interval '1 day','high')
    returning id into rm_keep;

  -- 683 FIX: the baseline fixup_insert forces priority='low' for a
  -- non-admin insert, so the 'high' fixture value never lands and the
  -- section-3 priority assert reads the trigger's rewrite, not the
  -- freeze. Force it after the insert with the JWT cleared so the
  -- triggers pass through (auth.uid() NULL). Status/assignment are
  -- already 'assigned'/g1 via auto_route, exactly as the test needs.
  perform set_config('request.jwt.claim.sub', '', true);
  update public.chat_rooms set priority = 'high'
    where id in (rm_cust, rm_admin, rm_keep);

  -- 1. a participant close by direct update stamps the close (the R4-08 repro)
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  update public.chat_rooms set is_active = false where id = rm_cust;
  select is_active, status, closed_at, assigned_admin_id, assigned_at
    into v_active, v_status, v_closed, v_assigned, v_assigned_at
    from public.chat_rooms where id = rm_cust;
  assert v_active is false, '683: participant close must set is_active false';
  assert v_status = 'closed', '683: participant close must stamp status closed, got ' || coalesce(v_status,'null');
  assert v_closed is not null, '683: participant close must stamp closed_at';
  assert v_assigned is null, '683: participant close must unassign the room';
  assert v_assigned_at is null, '683: participant close must clear assigned_at';

  -- 2. an admin close by direct update stamps the same way
  perform set_config('request.jwt.claims', json_build_object('sub',g1,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', g1::text, true);
  update public.chat_rooms set is_active = false where id = rm_admin;
  select is_active, status, closed_at, assigned_admin_id
    into v_active, v_status, v_closed, v_assigned
    from public.chat_rooms where id = rm_admin;
  assert v_active is false, '683: admin close must set is_active false';
  assert v_status = 'closed', '683: admin close must stamp status closed, got ' || coalesce(v_status,'null');
  assert v_closed is not null, '683: admin close must stamp closed_at';
  assert v_assigned is null, '683: admin close must unassign the room';

  -- 3. outside a close, the old freezes still stand: a participant cannot
  -- fake a status, a close time, or an assignment with a plain update
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  update public.chat_rooms
     set priority = 'low', status = 'closed', closed_at = now(),
         assigned_admin_id = NULL, assigned_at = NULL
   where id = rm_keep;
  select status, closed_at, assigned_admin_id, priority
    into v_status, v_closed, v_assigned, v_priority
    from public.chat_rooms where id = rm_keep;
  assert v_status = 'assigned', '683: non-close update must not change status, got ' || coalesce(v_status,'null');
  assert v_closed is null, '683: non-close update must not stamp closed_at';
  assert v_assigned = g1, '683: non-close update must keep the assignment';
  assert v_priority = 'high', '683: non-close update must not change priority';
end
$test$;
rollback;
