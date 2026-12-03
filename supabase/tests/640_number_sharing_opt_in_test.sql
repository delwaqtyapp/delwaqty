-- Rollback-only. Requires migration 640.
-- Number sharing is opt-in: the counterparty's phone comes back from
-- get_support_room_contact only when that person opted in, withheld-by-opt-in
-- reports phone_hidden, the platform support_phone never travels here, a
-- member sees no staff number in a support room, and the per-order rows are
-- owner-only in every direction.
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz640-cust@example.invalid','{"user_type":"customer","full_name":"zz640 c"}'::jsonb),
  (gen_random_uuid(),'zz640-merch@example.invalid','{"user_type":"merchant","full_name":"zz640 m"}'::jsonb),
  (gen_random_uuid(),'zz640-out@example.invalid','{"user_type":"customer","full_name":"zz640 o"}'::jsonb),
  (gen_random_uuid(),'zz640-owner@example.invalid','{"user_type":"admin","full_name":"zz640 a"}'::jsonb),
  (gen_random_uuid(),'zz640-driver@example.invalid','{"user_type":"driver","full_name":"zz640 d"}'::jsonb),
  (gen_random_uuid(),'zz640-staff@example.invalid','{"user_type":"customer","full_name":"zz640 s"}'::jsonb);
do $test$
declare
  cu uuid; mu uuid; ot uuid; au uuid; du uuid; su uuid;
  mid uuid := gen_random_uuid();
  oid uuid := gen_random_uuid();
  oid2 uuid := gen_random_uuid();
  mroom uuid; sroom uuid;
  v jsonb;
  v_txt text;
  v_branch uuid;
  v_n integer;
  v_blocked boolean;
begin
  select id into cu from public.users where email='zz640-cust@example.invalid';
  select id into mu from public.users where email='zz640-merch@example.invalid';
  select id into ot from public.users where email='zz640-out@example.invalid';
  select id into au from public.users where email='zz640-owner@example.invalid';
  select id into du from public.users where email='zz640-driver@example.invalid';
  select id into su from public.users where email='zz640-staff@example.invalid';
  update public.users set role='owner', user_type='admin' where id=au;
  update public.users set phone='+201000000640' where id=cu;
  update public.users set phone='+201000000641' where id=mu;
  update public.users set phone='+201000000642' where id=au;

  insert into public.merchants(id, owner_user_id, name, status)
    values (mid, mu, 'zz640 merchant', 'active');
  insert into public.orders(id, user_id, merchant_id, status, subtotal, total_amount)
    values (oid, cu, mid, 'delivering', 10, 10);
  -- A second order owned by somebody else, for the grant-insert refusal.
  insert into public.orders(id, user_id, merchant_id, status, subtotal, total_amount)
    values (oid2, ot, mid, 'delivering', 10, 10);

  -- Order rooms, opened by the customer (the merchant becomes a participant).
  perform set_config('role','none',true);
  perform set_config('request.jwt.claim.sub', cu::text, true);
  perform set_config('role','authenticated',true);
  mroom := public.order_chat_open(oid);
  if mroom is null then raise exception '640: merchant room not opened'; end if;
  perform set_config('role','none',true);

  -- 1. A non-participant gets nothing at all.
  perform set_config('request.jwt.claim.sub', ot::text, true);
  perform set_config('role','authenticated',true);
  if public.get_support_room_contact(mroom) is not null then
    raise exception '640: outsider read an order room contact';
  end if;

  -- 2. Participant, nobody opted in: no number, and it reports as hidden.
  perform set_config('request.jwt.claim.sub', cu::text, true);
  perform set_config('role','authenticated',true);
  v := public.get_support_room_contact(mroom);
  if v->>'other_phone' is not null then
    raise exception '640: phone returned without opt-in: %', v;
  end if;
  if (v->>'phone_hidden')::boolean is not true then
    raise exception '640: withheld-by-opt-in not reported as hidden: %', v;
  end if;

  -- 3. Standing opt-in returns the number.
  perform set_config('role','none',true);
  update public.users set share_phone_with_orders = true where id = mu;
  perform set_config('request.jwt.claim.sub', cu::text, true);
  perform set_config('role','authenticated',true);
  v := public.get_support_room_contact(mroom);
  if v->>'other_phone' is distinct from '+201000000641' then
    raise exception '640: standing opt-in did not share: %', v;
  end if;
  if (v->>'phone_hidden')::boolean is true then
    raise exception '640: phone reported hidden while shared: %', v;
  end if;

  -- 4. One-order grant, written by the customer through RLS: the merchant
  --    now sees the customer's number.
  perform set_config('role','none',true);
  update public.users set share_phone_with_orders = false where id = cu;
  perform set_config('request.jwt.claim.sub', cu::text, true);
  perform set_config('role','authenticated',true);
  insert into public.order_number_shares(order_id, user_id, decision) values (oid, cu, 'share');
  perform set_config('request.jwt.claim.sub', mu::text, true);
  v := public.get_support_room_contact(mroom);
  if v->>'other_phone' is distinct from '+201000000640' then
    raise exception '640: one-order grant did not share: %', v;
  end if;

  -- 5. Declining persists, and the owner can flip the decision back (UPDATE).
  perform set_config('request.jwt.claim.sub', cu::text, true);
  update public.order_number_shares set decision='decline'
   where order_id=oid and user_id=cu;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '640: owner could not flip the decision'; end if;
  perform set_config('request.jwt.claim.sub', mu::text, true);
  v := public.get_support_room_contact(mroom);
  if v->>'other_phone' is not null or (v->>'phone_hidden')::boolean is not true then
    raise exception '640: declined grant still shared: %', v;
  end if;

  -- 6. Grants are owner-only: the merchant cannot read the customer's row.
  select count(*) into v_n from public.order_number_shares where order_id = oid;
  if v_n <> 0 then raise exception '640: counterparty reads the customer grant'; end if;

  -- 7. Grant insert refused for somebody else's order, and for another person.
  perform set_config('request.jwt.claim.sub', cu::text, true);
  v_blocked := false;
  begin
    insert into public.order_number_shares(order_id, user_id, decision) values (oid2, cu, 'share');
  exception when insufficient_privilege then
    v_blocked := true;
  end;
  if not v_blocked then raise exception '640: grant written for a stranger''s order'; end if;
  v_blocked := false;
  begin
    insert into public.order_number_shares(order_id, user_id, decision) values (oid, ot, 'share');
  exception when insufficient_privilege then
    v_blocked := true;
  end;
  if not v_blocked then raise exception '640: grant written for another person'; end if;

  -- 8. Support rooms: the member gets no staff number, staff get the member's.
  perform set_config('role','none',true);
  insert into public.chat_rooms(room_type, participant_ids, is_active, status, assigned_admin_id)
    values ('support', array[cu], true, 'open', au)
    returning id into sroom;
  perform set_config('request.jwt.claim.sub', cu::text, true);
  perform set_config('role','authenticated',true);
  v := public.get_support_room_contact(sroom);
  if v->>'other_phone' is not null or (v->>'phone_hidden')::boolean is not true then
    raise exception '640: member got a staff number from a support room: %', v;
  end if;
  if v ? 'support_phone' then
    raise exception '640: support_phone still in the contact payload: %', v;
  end if;
  perform set_config('request.jwt.claim.sub', au::text, true);
  v := public.get_support_room_contact(sroom);
  if v->>'other_phone' is distinct from '+201000000640' then
    raise exception '640: staff could not reach the member: %', v;
  end if;

  -- 9. 617/12 rewrote every is_merchant_owner( caller to the scoped-admin
  --    helper. Re-creating merchant_order_contacts from its 361 body would
  --    silently revert that and lock out scoped regional admins, so pin it.
  if position('_merchant_owner_or_scoped_admin' in
              pg_get_functiondef('public.merchant_order_contacts(uuid)'::regprocedure)) = 0 then
    raise exception '640: merchant_order_contacts lost the 617 scoped-admin helper';
  end if;
  if position('is_merchant_owner(' in
              pg_get_functiondef('public.merchant_order_contacts(uuid)'::regprocedure)) > 0 then
    raise exception '640: merchant_order_contacts went back to owner-only';
  end if;

  -- 10. The three contact RPCs return no number until the owner shares, and
  --     none at all once the order is finished.
  perform set_config('role','none',true);
  update public.users set share_phone_with_orders = false where id = cu;
  insert into public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, current_latitude, current_longitude)
    values (gen_random_uuid(), du, 'zz640 driver', 'online', true, true, true, 30, 31);
  update public.orders set driver_id = du, status = 'delivering' where id = oid;

  perform set_config('request.jwt.claim.sub', mu::text, true);
  perform set_config('role','authenticated',true);
  v_txt := (select phone from public.merchant_order_contacts(mid) where order_id = oid);
  if v_txt is not null then
    raise exception '640: merchant_order_contacts leaked an unshared number: %', v_txt;
  end if;

  perform set_config('request.jwt.claim.sub', du::text, true);
  v_txt := (select phone from public.driver_order_contacts() where order_id = oid);
  if v_txt is not null then
    raise exception '640: driver_order_contacts leaked an unshared number: %', v_txt;
  end if;

  -- opted in: both feeds carry it
  perform set_config('role','none',true);
  update public.users set share_phone_with_orders = true where id = cu;
  perform set_config('request.jwt.claim.sub', mu::text, true);
  perform set_config('role','authenticated',true);
  v_txt := (select phone from public.merchant_order_contacts(mid) where order_id = oid);
  if v_txt is distinct from '+201000000640' then
    raise exception '640: merchant_order_contacts lost the shared number: %', v_txt;
  end if;
  perform set_config('request.jwt.claim.sub', du::text, true);
  v_txt := (select phone from public.driver_order_contacts() where order_id = oid);
  if v_txt is distinct from '+201000000640' then
    raise exception '640: driver_order_contacts lost the shared number: %', v_txt;
  end if;

  -- delivered and cancelled orders never carry a number, shared or not
  perform set_config('role','none',true);
  update public.orders set status = 'delivered' where id = oid;
  perform set_config('request.jwt.claim.sub', mu::text, true);
  perform set_config('role','authenticated',true);
  v_txt := (select phone from public.merchant_order_contacts(mid) where order_id = oid);
  if v_txt is not null then
    raise exception '640: number returned for a delivered order: %', v_txt;
  end if;
  perform set_config('role','none',true);
  update public.orders set status = 'cancelled' where id = oid;
  perform set_config('request.jwt.claim.sub', mu::text, true);
  perform set_config('role','authenticated',true);
  v_txt := (select phone from public.merchant_order_contacts(mid) where order_id = oid);
  if v_txt is not null then
    raise exception '640: number returned for a cancelled order: %', v_txt;
  end if;
  if public._order_is_live('delivered') or public._order_is_live('cancelled') then
    raise exception '640: _order_is_live accepted a terminal status';
  end if;
  if not public._order_is_live('delivering') or not public._order_is_live('preparing') then
    raise exception '640: _order_is_live rejected a live status';
  end if;

  -- 11. Shop staff feed, same rule. Needs the staff feature flags and a
  --     branch-scoped cashier.
  perform set_config('role','none',true);
  update public.platform_settings
     set feature_flags = coalesce(feature_flags, '{}'::jsonb)
                         || '{"staff_accounts":true,"cashier_mode_mobile":true}'::jsonb
   where id = 'default';
  insert into public.branches(id, merchant_id, name, is_primary)
    values (gen_random_uuid(), mid, 'zz640 branch', true) returning id into v_branch;
  insert into public.merchant_staff(merchant_id, user_id, username, full_name, role, branch_id,
                                    must_change_password)
    values (mid, su, 'zz640staff', 'zz640 staff', 'cashier', v_branch, false);
  update public.orders set branch_id = v_branch, status = 'confirmed' where id = oid;

  perform set_config('request.jwt.claim.sub', su::text, true);
  perform set_config('role','authenticated',true);
  v_txt := (select customer_phone from public.staff_orders_feed(null) where id = oid);
  if v_txt is distinct from '+201000000640' then
    raise exception '640: staff_orders_feed lost the shared number: %', v_txt;
  end if;
  perform set_config('role','none',true);
  update public.users set share_phone_with_orders = false where id = cu;
  perform set_config('request.jwt.claim.sub', su::text, true);
  perform set_config('role','authenticated',true);
  v_txt := (select customer_phone from public.staff_orders_feed(null) where id = oid);
  if v_txt is not null then
    raise exception '640: staff_orders_feed leaked an unshared number: %', v_txt;
  end if;

  -- 12. _order_number_shared is not callable by a client (privacy oracle).
  perform set_config('role','none',true);
  perform set_config('request.jwt.claim.sub', cu::text, true);
  perform set_config('role','authenticated',true);
  v_blocked := false;
  begin
    perform public._order_number_shared(oid, mu);
  exception when insufficient_privilege then
    v_blocked := true;
  end;
  if not v_blocked then
    raise exception '640: _order_number_shared is executable by a client';
  end if;

  raise notice '640 number sharing: all checks passed';
end;
$test$;
rollback;
