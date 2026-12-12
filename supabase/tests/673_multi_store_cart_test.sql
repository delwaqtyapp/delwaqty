-- Run after 673. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
-- Covers the multi-store group rules in create_order: the flag gate, the +5
-- EGP surcharge on stores after the first, one order per store per group,
-- the shipping-merchant ban and group ownership/freshness.
BEGIN;

create temporary table zz673(c uuid, c2 uuid, ma uuid, mb uuid, ms uuid,
                             pa uuid, pb uuid, ps uuid, g uuid, g_old uuid) on commit drop;
insert into zz673
select gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
       gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
       gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid();

insert into public.users(id,email,full_name,role,user_type,verification_status)
select c,'zz673-c@example.invalid','zz673-c','customer','customer','approved' from zz673
union all
select c2,'zz673-c2@example.invalid','zz673-c2','customer','customer','approved' from zz673;
update public.users set phone=v.phone
  from (select id, '+2010' || lpad((row_number() over (order by email))::text,8,'0') as phone
          from public.users where email like 'zz673-c%') v
 where public.users.id=v.id;

insert into public.merchants(id,name,status,is_open,latitude,longitude,delivery_fee,fulfillment_type)
select ma,'zz673-store-a','active',true,0,0,15,'delivery' from zz673
union all select mb,'zz673-store-b','active',true,0,0,20,'delivery' from zz673
union all select ms,'zz673-store-s','active',true,0,0,30,'shipping' from zz673;

insert into public.products(id,merchant_id,name,price,is_available,stock_quantity)
select pa,ma,'zz673-prod-a',10,true,100 from zz673
union all select pb,mb,'zz673-prod-b',10,true,100 from zz673
union all select ps,ms,'zz673-prod-s',10,true,100 from zz673;

do $$
declare
  t record; r jsonb; v_fee numeric; v_gid uuid;
begin
  select * into t from zz673;
  perform set_config('request.jwt.claim.sub', t.c::text, true);

  -- 1. flag OFF (default): any grouped order is refused.
  begin
    perform public.create_order(t.ma, jsonb_build_array(jsonb_build_object('product_id',t.pa,'quantity',1)),
      'zz673-address', 0.001, 0.001, 'cash', null, null, 'zz673-k01', t.g);
    raise exception 'TEST_FAIL_FLAG_OFF_ACCEPTED';
  exception when others then
    if sqlerrm <> 'FEATURE_DISABLED' then raise; end if;
  end;

  -- The flag flip must not run under the customer JWT:
  -- guard_platform_settings_owner_fields refuses it. Clear the claim for
  -- this one UPDATE (security review 2026-12-03).
  perform set_config('request.jwt.claim.sub', '', true);
  update public.platform_settings
     set feature_flags = coalesce(feature_flags,'{}'::jsonb) || '{"multi_store_cart": true}'::jsonb
   where id = 'default';
  perform set_config('request.jwt.claim.sub', t.c::text, true);

  -- 2. first store of the group: normal fee.
  r := public.create_order(t.ma, jsonb_build_array(jsonb_build_object('product_id',t.pa,'quantity',1)),
        'zz673-address', 0.001, 0.001, 'cash', null, null, 'zz673-k02', t.g);
  assert r->>'ok' = 'true' and (r->>'delivery_fee')::numeric = 15, 'first store fee unchanged';

  -- 3. second store: flat +5 on its fee, and the group link is stored.
  r := public.create_order(t.mb, jsonb_build_array(jsonb_build_object('product_id',t.pb,'quantity',1)),
        'zz673-address', 0.001, 0.001, 'cash', null, null, 'zz673-k03', t.g);
  assert r->>'ok' = 'true' and (r->>'delivery_fee')::numeric = 20, 'second store pays the platform price + 5 (1375: the store fee column no longer prices)';
  select o.checkout_group_id into v_gid from public.orders o
   where o.id = (r->>'order_id')::uuid;
  assert v_gid = t.g, 'order carries the checkout group';

  -- 4. same store twice in one group is refused.
  begin
    perform public.create_order(t.ma, jsonb_build_array(jsonb_build_object('product_id',t.pa,'quantity',1)),
      'zz673-address', 0.001, 0.001, 'cash', null, null, 'zz673-k04', t.g);
    raise exception 'TEST_FAIL_DUP_STORE_ACCEPTED';
  exception when others then
    if sqlerrm <> 'MERCHANT_ALREADY_IN_GROUP' then raise; end if;
  end;

  -- 5. a shipping merchant can never open or join a group.
  begin
    perform public.create_order(t.ms, jsonb_build_array(jsonb_build_object('product_id',t.ps,'quantity',1)),
      'zz673-address', 0.001, 0.001, 'cash', null, null, 'zz673-k05', gen_random_uuid());
    raise exception 'TEST_FAIL_SHIPPING_GROUP_ACCEPTED';
  exception when others then
    if sqlerrm <> 'MIXED_FULFILLMENT' then raise; end if;
  end;

  -- 6. a group containing a shipping merchant is refused for delivery stores too.
  insert into public.orders(user_id, merchant_id, merchant_name, status, payment_status,
                            payment_method, subtotal, delivery_fee, discount, tax, total_amount,
                            delivery_address, delivery_latitude, delivery_longitude, items,
                            checkout_group_id, dispatch_status)
  values (t.c, t.ms, 'zz673-store-s', 'pending', 'pending', 'cash', 10, 30, 0, 0, 40,
          'zz673-address', 0.001, 0.001, '[]'::jsonb, t.g_old, 'PENDING_DISPATCH');
  begin
    perform public.create_order(t.ma, jsonb_build_array(jsonb_build_object('product_id',t.pa,'quantity',1)),
      'zz673-address', 0.001, 0.001, 'cash', null, null, 'zz673-k06', t.g_old);
    raise exception 'TEST_FAIL_MIXED_GROUP_ACCEPTED';
  exception when others then
    if sqlerrm <> 'MIXED_FULFILLMENT' then raise; end if;
  end;

  -- 7. another user's group is not ours.
  perform set_config('request.jwt.claim.sub', t.c2::text, true);
  begin
    perform public.create_order(t.mb, jsonb_build_array(jsonb_build_object('product_id',t.pb,'quantity',1)),
      'zz673-address', 0.001, 0.001, 'cash', null, null, 'zz673-k07', t.g);
    raise exception 'TEST_FAIL_FOREIGN_GROUP_ACCEPTED';
  exception when others then
    if sqlerrm <> 'CHECKOUT_GROUP_FORBIDDEN' then raise; end if;
  end;

  -- 8. a stale group (older than 30 min) is expired.
  perform set_config('request.jwt.claim.sub', t.c::text, true);
  update public.orders set created_at = now() - interval '45 minutes'
   where checkout_group_id = t.g;
  begin
    perform public.create_order(t.mb, jsonb_build_array(jsonb_build_object('product_id',t.pb,'quantity',1)),
      'zz673-address', 0.001, 0.001, 'cash', null, null, 'zz673-k08', t.g);
    raise exception 'TEST_FAIL_STALE_GROUP_ACCEPTED';
  exception when others then
    if sqlerrm <> 'CHECKOUT_GROUP_EXPIRED' then raise; end if;
  end;

  -- 9. the client-facing flag RPC answers the flag.
  assert public.multi_store_cart_enabled() is true, 'flag RPC reads the flag';

  -- 10. the admin fulfillment-type RPC is gated: a customer cannot flip a
  -- store's type.
  begin
    perform public.admin_set_merchant_fulfillment_type(t.ma, 'shipping');
    raise exception 'TEST_FAIL_CUSTOMER_FLIPPED_TYPE';
  exception when others then
    if sqlerrm <> 'Not authorized' then raise; end if;
  end;

  -- 11. a merchant owner cannot flip fulfillment_type directly: the 673
  -- arm of merchants_guard_sensitive_fields refuses it (security review).
  update public.merchants set owner_user_id = t.c2 where id = t.ma;
  perform set_config('request.jwt.claim.sub', t.c2::text, true);
  set local role authenticated;
  begin
    update public.merchants set fulfillment_type = 'shipping' where id = t.ma;
    raise exception 'TEST_FAIL_OWNER_FLIPPED_FULFILLMENT';
  exception when others then
    if sqlerrm <> 'fulfillment_type is managed by the admin RPCs' then raise; end if;
  end;
  reset role;

  raise notice '673 multi-store cart tests passed';
end $$;

ROLLBACK;
