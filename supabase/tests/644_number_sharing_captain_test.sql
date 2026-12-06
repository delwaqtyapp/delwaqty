-- Rollback-only. Requires migrations 640 and 644.
-- The captain writes their own per-order number-sharing answer: accepted for
-- their own order (drivers.id != users.id, and with no orders SELECT policy),
-- refused for somebody else's, and never able to read the customer's row.
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz644-cust@example.invalid','{"user_type":"customer","full_name":"zz644 c"}'::jsonb),
  (gen_random_uuid(),'zz644-merch@example.invalid','{"user_type":"merchant","full_name":"zz644 m"}'::jsonb),
  (gen_random_uuid(),'zz644-driver@example.invalid','{"user_type":"driver","full_name":"zz644 d"}'::jsonb),
  (gen_random_uuid(),'zz644-driver2@example.invalid','{"user_type":"driver","full_name":"zz644 d2"}'::jsonb);
do $test$
declare
  cu uuid; mu uuid; du uuid; du2 uuid;
  dd uuid := gen_random_uuid();
  dd2 uuid := gen_random_uuid();
  mid uuid := gen_random_uuid();
  oid uuid := gen_random_uuid();
  oid2 uuid := gen_random_uuid();
  v_n integer;
  v_blocked boolean;
begin
  select id into cu from public.users where email='zz644-cust@example.invalid';
  select id into mu from public.users where email='zz644-merch@example.invalid';
  select id into du from public.users where email='zz644-driver@example.invalid';
  select id into du2 from public.users where email='zz644-driver2@example.invalid';

  insert into public.merchants(id, owner_user_id, name, status,latitude,longitude)
    values (mid, mu, 'zz644 merchant', 'active',30.0444,31.2357);
  -- drivers.id deliberately differs from the user id: orders.driver_id holds
  -- the drivers.id, which is exactly what the policy has to resolve.
  insert into public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, current_latitude, current_longitude)
    values (dd, du, 'zz644 driver', 'online', true, true, true, 30, 31),
           (dd2, du2, 'zz644 driver 2', 'online', true, true, true, 30, 31);
  insert into public.orders(id, user_id, merchant_id, driver_id, status, subtotal, total_amount)
    values (oid, cu, mid, dd, 'delivering', 10, 10),
           (oid2, cu, mid, dd2, 'delivering', 10, 10);

  -- 1. The helper resolves the captain through drivers.user_id.
  perform set_config('role','none',true);
  perform set_config('request.jwt.claim.sub', du::text, true);
  perform set_config('role','authenticated',true);
  if not public._is_order_captain(oid) then
    raise exception '644: _is_order_captain said no for the assigned captain';
  end if;
  if public._is_order_captain(oid2) then
    raise exception '644: _is_order_captain said yes for another captain''s order';
  end if;

  -- 2. Captain writes their own answer for their own order.
  insert into public.order_number_shares(order_id, user_id, decision)
    values (oid, du, 'share');
  if not exists (select 1 from public.order_number_shares
                  where order_id = oid and user_id = du and decision = 'share') then
    raise exception '644: captain could not write their own share row';
  end if;

  -- 3. Captain flips the answer on their own row (UPDATE policy).
  update public.order_number_shares set decision = 'decline'
   where order_id = oid and user_id = du;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '644: captain could not flip their own decision'; end if;

  -- 4. Refused: somebody else's order, and another person's row.
  v_blocked := false;
  begin
    insert into public.order_number_shares(order_id, user_id, decision)
      values (oid2, du, 'share');
  exception when insufficient_privilege then v_blocked := true;
  end;
  if not v_blocked then raise exception '644: captain wrote a row for another order'; end if;

  v_blocked := false;
  begin
    insert into public.order_number_shares(order_id, user_id, decision)
      values (oid, cu, 'share');
  exception when insufficient_privilege then v_blocked := true;
  end;
  if not v_blocked then raise exception '644: captain wrote a row for another person'; end if;

  -- 5. The customer cannot read the captain's row, and vice versa.
  perform set_config('role','none',true);
  perform set_config('request.jwt.claim.sub', cu::text, true);
  perform set_config('role','authenticated',true);
  select count(*) into v_n from public.order_number_shares where order_id = oid;
  if v_n <> 0 then raise exception '644: customer reads the captain row'; end if;
  -- the customer's own write still works (640 unchanged)
  insert into public.order_number_shares(order_id, user_id, decision)
    values (oid, cu, 'share');
  perform set_config('request.jwt.claim.sub', du::text, true);
  select count(*) into v_n from public.order_number_shares where order_id = oid;
  if v_n <> 1 then raise exception '644: captain sees % rows, expected only their own', v_n; end if;

  -- 6. A stranger with neither role gets nowhere.
  perform set_config('role','none',true);
  perform set_config('request.jwt.claim.sub', mu::text, true);
  perform set_config('role','authenticated',true);
  v_blocked := false;
  begin
    insert into public.order_number_shares(order_id, user_id, decision)
      values (oid, mu, 'share');
  exception when insufficient_privilege then v_blocked := true;
  end;
  if not v_blocked then raise exception '644: merchant wrote a share row for an order'; end if;

  raise notice '644 captain sharing: all checks passed';
end;
$test$;
rollback;
