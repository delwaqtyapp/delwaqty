-- 1024: referral codes can be revoked by an admin, and a referral is for new
-- customers only.
--
-- The two halves of the new-customer rule are tested separately on purpose: an
-- account one day old with no orders passes, an account one day old with an
-- order fails, and an account thirty days old with no orders fails. A rule that
-- tested only one of them would let the other case through.
begin;
do $$
declare
  u_inv   uuid := gen_random_uuid();
  u_new   uuid := gen_random_uuid();
  u_new2  uuid := gen_random_uuid();
  u_old   uuid := gen_random_uuid();
  u_buyer uuid := gen_random_uuid();
  u_adm   uuid := gen_random_uuid();
  u_plain uuid := gen_random_uuid();
  u_root  uuid := '00000000-0000-0000-0000-000000000001';
  v_code  text := 'RVL1024';
  v_r     jsonb;
  v_n     integer;
begin
  insert into auth.users(id,email)
    select g, g::text||'@x.i' from unnest(array[u_inv,u_new,u_new2,u_old,u_buyer,u_adm,u_plain]) g;
  insert into public.users(id,email,role,created_at)
    select g, g::text||'@x.i', 'customer',
           case
             when g = u_old then now() - interval '30 days'
             when g = u_buyer then now() - interval '1 day'
             else now() - interval '1 day'
           end
      from unnest(array[u_inv,u_new,u_new2,u_old,u_buyer]) g
    on conflict (id) do update set role = excluded.role, created_at = excluded.created_at;
  insert into public.users(id,email,role)
    select g, g::text||'@x.i', 'admin' from unnest(array[u_adm,u_plain]) g
    on conflict (id) do update set role = excluded.role;
  insert into public.admin_management(admin_id,supervisor_id,is_active) values (u_adm,u_adm,true);
  insert into public.admin_region_assignments(admin_id,region_id,scope) values (u_adm,u_root,'descendants');
  insert into public.admin_permission_grants(admin_id,permission,granted_by,region_id)
    values (u_adm,'REFERRAL_REVOKE',u_adm,null);

  -- the inviter's code, and one order for the customer who must be refused
  insert into public.referral_codes(user_id,code) values (u_inv,v_code);
  insert into public.orders(user_id,merchant_id,total_amount,status)
    values (u_buyer,gen_random_uuid(),100,'delivered');

  -- a new customer, no orders, young account: accepted
  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.sub',u_new::text,true);
  v_r := public.register_referral(v_code);
  assert (v_r->>'ok')::boolean, '1024: a new customer was refused: '||v_r::text;

  -- an old account with no orders: refused
  perform set_config('request.jwt.claim.sub',u_old::text,true);
  v_r := public.register_referral(v_code);
  assert v_r->>'code' = 'NOT_A_NEW_CUSTOMER', '1024: an old account was accepted: '||v_r::text;

  -- a young account that has already ordered: refused
  perform set_config('request.jwt.claim.sub',u_buyer::text,true);
  v_r := public.register_referral(v_code);
  assert v_r->>'code' = 'NOT_A_NEW_CUSTOMER', '1024: a customer with an order was accepted: '||v_r::text;

  -- a reward already paid, which a revocation must leave alone
  insert into public.referral_free_deliveries(inviter_id,order_id,week_start)
    values (u_inv,gen_random_uuid(),current_date);

  -- a member cannot revoke, and an admin without the code cannot either
  perform set_config('request.jwt.claim.sub',u_plain::text,true);
  v_r := public.admin_revoke_referral_code(v_code,'1024 test');
  assert v_r->>'code' = 'FORBIDDEN', '1024: a member revoked a code: '||v_r::text;

  -- an admin with REFERRAL_REVOKE can, and must give a reason
  perform set_config('request.jwt.claim.sub',u_adm::text,true);
  v_r := public.admin_revoke_referral_code(v_code,'');
  assert v_r->>'code' = 'NOTE_REQUIRED', '1024: a revocation without a reason was accepted: '||v_r::text;
  v_r := public.admin_revoke_referral_code(v_code,'1024 test revocation');
  assert (v_r->>'ok')::boolean, '1024: the admin could not revoke: '||v_r::text;
  assert (v_r->>'paid_rewards_kept')::int = 1, '1024: the revocation did not report the kept reward: '||v_r::text;

  -- the reward is still there, and the code stops new redemptions
  select count(*) into v_n from public.referral_free_deliveries where inviter_id = u_inv;
  assert v_n = 1, '1024: the revocation touched a paid reward';
  perform set_config('request.jwt.claim.sub',u_new2::text,true);
  v_r := public.register_referral(v_code);
  assert v_r->>'code' = 'CODE_REVOKED', '1024: a revoked code was redeemed: '||v_r::text;

  -- and revoking twice is refused rather than silently repeated
  perform set_config('request.jwt.claim.sub',u_adm::text,true);
  v_r := public.admin_revoke_referral_code(v_code,'1024 again');
  assert v_r->>'code' = 'ALREADY_REVOKED', '1024: a second revocation was accepted: '||v_r::text;

  -- the list the panel reads shows the revoked state and the kept reward
  v_r := public.admin_list_referral_codes();
  assert (v_r->>'ok')::boolean, '1024: the admin could not list codes: '||v_r::text;
  select count(*) into v_n
    from jsonb_array_elements(v_r->'codes') e
   where e->>'code' = v_code and e->>'revoked_at' is not null
     and (e->>'free_deliveries_used')::int = 1;
  assert v_n = 1, '1024: the list does not show the revoked code with its kept reward: '||v_r::text;
end $$;
rollback;
