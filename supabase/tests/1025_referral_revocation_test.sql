-- 1025: referral codes can be revoked by an admin, and a referral is for new
-- customers only.
--
-- The two halves of the new-customer rule are tested separately on purpose: an
-- account one day old with no orders passes, an account one day old with an
-- order fails, and an account thirty days old with no orders fails. A rule that
-- tested only one of them would let the other case through.
--
-- The region cases are tested for the same reason. A delegated REFERRAL_REVOKE
-- grant is scoped to a region, and the failure this suite exists to prevent is a
-- scoped admin reading or revoking an inviter in another one - so there is an
-- admin inside the inviter's region, an admin outside it, and an inviter with no
-- region at all, and each has its own expected answer.
begin;
do $$
declare
  u_inv   uuid := gen_random_uuid();
  u_new   uuid := gen_random_uuid();
  u_new2  uuid := gen_random_uuid();
  u_old   uuid := gen_random_uuid();
  u_buyer uuid := gen_random_uuid();
  u_adm   uuid := gen_random_uuid();
  u_out   uuid := gen_random_uuid();
  u_plain uuid := gen_random_uuid();
  u_noreg uuid := gen_random_uuid();
  u_boss  uuid := gen_random_uuid();
  -- referral_codes has user_id as its PRIMARY KEY: one code per user. The paging
  -- cases need four codes, so they need four inviters, not four codes on one.
  u_inv2  uuid := gen_random_uuid();
  u_inv3  uuid := gen_random_uuid();
  u_inv4  uuid := gen_random_uuid();
  r_root  uuid := '00000000-0000-0000-0000-000000000001';
  r_a     uuid := '00000000-0000-0000-0000-000000000101';
  r_b     uuid := '00000000-0000-0000-0000-000000000102';
  v_merch uuid := gen_random_uuid();
  v_code  text := 'RVL1025';
  v_noreg_code text := 'RVL1025N';
  v_p1    text := 'RVL1025P1';
  v_p2    text := 'RVL1025P2';
  v_p3    text := 'RVL1025P3';
  v_r     jsonb;
  v_n     integer;
  v_seen  integer;
begin
  insert into auth.users(id,email)
    select g, g::text||'@x.i' from unnest(array[u_inv,u_new,u_new2,u_old,u_buyer,u_adm,u_out,u_plain,u_noreg,u_boss,u_inv2,u_inv3,u_inv4]) g;
  insert into public.users(id,email,role,created_at)
    select g, g::text||'@x.i', 'customer',
           case when g = u_old then now() - interval '30 days' else now() - interval '1 day' end
      from unnest(array[u_inv,u_new,u_new2,u_old,u_buyer,u_noreg,u_inv2,u_inv3,u_inv4]) g
    on conflict (id) do update set role = excluded.role, created_at = excluded.created_at;
  insert into public.users(id,email,role)
    select g, g::text||'@x.i', 'admin' from unnest(array[u_adm,u_out,u_plain,u_boss]) g
    on conflict (id) do update set role = excluded.role;

  -- Two governorates under one country: the inviter is in A, one admin is in A
  -- and the other in B.
  insert into public.regions(id, code, parent_region_id, country_code, type, name_ar, name_en, is_active)
    values (r_root,'EG',null,'EG','country','مصر','Egypt',true),
           (r_a,'EG-1025A',r_root,'EG','governorate','أ','Region A',true),
           (r_b,'EG-1025B',r_root,'EG','governorate','ب','Region B',true)
    on conflict (id) do nothing;

  -- admin_management refuses admin_id = supervisor_id, so both admins report to
  -- one boss. The self-supervisor in the first version of this fixture was one
  -- of the reasons the suite could never have run.
  insert into public.admin_management(admin_id,supervisor_id,is_active)
    values (u_adm,u_boss,true), (u_out,u_boss,true);
  insert into public.admin_region_assignments(admin_id,region_id,scope,created_by)
    values (u_adm,r_a,'self',u_boss), (u_out,r_b,'self',u_boss);
  insert into public.admin_permission_grants(admin_id,permission,granted_by,region_id)
    values (u_adm,'REFERRAL_REVOKE',u_adm,r_a),
           (u_out,'REFERRAL_REVOKE',u_out,r_b);

  -- The inviter lives in region A; the second inviter has no region at all.
  -- 'manual' is one of the three sources user_region_preferences_source_check
  -- accepts; this fixture used 'test', which the check refuses, and the suite
  -- errored on its own fixture before reaching a single assertion.
  insert into public.user_region_preferences(user_id,region_id,source)
    values (u_inv,r_a,'manual'),
           (u_inv2,r_a,'manual'),(u_inv3,r_a,'manual'),(u_inv4,r_a,'manual');

  -- A real merchant, because orders.merchant_id is a foreign key and the order
  -- needs a subtotal. A random uuid here is what made this suite unprovable.
  insert into public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
    values (v_merch,u_inv,'1025 store','active',true,0,0,15);

  insert into public.referral_codes(user_id,code) values (u_inv,v_code);
  insert into public.referral_codes(user_id,code) values (u_noreg,v_noreg_code);
  insert into public.referral_codes(user_id,code)
    values (u_inv2,v_p1),(u_inv3,v_p2),(u_inv4,v_p3);

  insert into public.orders(user_id,merchant_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    values (u_buyer,v_merch,'delivered','pending','cash',100,15,115);

  -- A reward already paid, which a revocation must leave alone. Seeded as
  -- postgres, before any role switch: it is fixture, not a call under test.
  insert into public.referral_free_deliveries(inviter_id,order_id,week_start)
    values (u_inv,gen_random_uuid(),current_date);

  -- ─── the new-customer rule ──────────────────────────────────────────────
  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.sub',u_new::text,true);
  v_r := public.register_referral(v_code);
  assert (v_r->>'ok')::boolean, '1025: a new customer was refused: '||v_r::text;

  perform set_config('request.jwt.claim.sub',u_old::text,true);
  v_r := public.register_referral(v_code);
  assert v_r->>'code' = 'NOT_A_NEW_CUSTOMER', '1025: an old account was accepted: '||v_r::text;

  perform set_config('request.jwt.claim.sub',u_buyer::text,true);
  v_r := public.register_referral(v_code);
  assert v_r->>'code' = 'NOT_A_NEW_CUSTOMER', '1025: a customer with an order was accepted: '||v_r::text;

  -- ─── who may revoke ─────────────────────────────────────────────────────
  perform set_config('request.jwt.claim.sub',u_plain::text,true);
  v_r := public.admin_revoke_referral_code(v_code,'1025 test');
  assert v_r->>'code' = 'FORBIDDEN', '1025: a member revoked a code: '||v_r::text;

  -- An admin whose grant and assignment are for region B cannot touch a code
  -- whose inviter is in region A. This is the finding the review opened with.
  perform set_config('request.jwt.claim.sub',u_out::text,true);
  v_r := public.admin_revoke_referral_code(v_code,'1025 out of region');
  assert v_r->>'code' = 'REGION_FORBIDDEN', '1025: an out-of-region admin revoked a code: '||v_r::text;

  -- Nor can they see it in the list, and the list says nothing about it.
  v_r := public.admin_list_referral_codes();
  assert (v_r->>'ok')::boolean, '1025: the out-of-region admin could not list: '||v_r::text;
  select count(*) into v_seen from jsonb_array_elements(v_r->'codes') e where e->>'code' = v_code;
  assert v_seen = 0, '1025: the out-of-region admin saw a code outside their region: '||v_r::text;

  -- An admin in the inviter's region may, and must give a reason.
  perform set_config('request.jwt.claim.sub',u_adm::text,true);
  v_r := public.admin_revoke_referral_code(v_code,'');
  assert v_r->>'code' = 'NOTE_REQUIRED', '1025: a revocation without a reason was accepted: '||v_r::text;
  v_r := public.admin_revoke_referral_code(v_code,'1025 test revocation');
  assert (v_r->>'ok')::boolean, '1025: the in-region admin could not revoke: '||v_r::text;
  assert (v_r->>'paid_rewards_kept')::int = 1, '1025: the revocation did not report the kept reward: '||v_r::text;

  -- The inviter with no region fails closed for a delegated admin: a named
  -- refusal, not "no region means every region".
  v_r := public.admin_revoke_referral_code(v_noreg_code,'1025 no region');
  assert v_r->>'code' = 'REGION_UNKNOWN', '1025: an inviter with no region was revocable: '||v_r::text;

  -- ─── the reward survives, the code stops ────────────────────────────────
  perform set_config('role','postgres',true);
  select count(*) into v_n from public.referral_free_deliveries where inviter_id = u_inv;
  assert v_n = 1, '1025: the revocation touched a paid reward';

  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.sub',u_new2::text,true);
  v_r := public.register_referral(v_code);
  assert v_r->>'code' = 'CODE_REVOKED', '1025: a revoked code was redeemed: '||v_r::text;

  perform set_config('request.jwt.claim.sub',u_adm::text,true);
  v_r := public.admin_revoke_referral_code(v_code,'1025 again');
  assert v_r->>'code' = 'ALREADY_REVOKED', '1025: a second revocation was accepted: '||v_r::text;

  -- ─── the list the panel reads ───────────────────────────────────────────
  v_r := public.admin_list_referral_codes();
  assert (v_r->>'ok')::boolean, '1025: the admin could not list codes: '||v_r::text;
  select count(*) into v_n
    from jsonb_array_elements(v_r->'codes') e
   where e->>'code' = v_code and e->>'revoked_at' is not null
     and (e->>'free_deliveries_used')::int = 1;
  assert v_n = 1, '1025: the list does not show the revoked code with its kept reward: '||v_r::text;

  -- The code with no resolvable region is not listed for a scoped admin, and
  -- the response counts it rather than going quietly short.
  select count(*) into v_seen from jsonb_array_elements(v_r->'codes') e where e->>'code' = v_noreg_code;
  assert v_seen = 0, '1025: a code with no region was listed for a scoped admin: '||v_r::text;
  assert (v_r->>'region_unresolved')::int >= 1, '1025: the hidden code was not counted: '||v_r::text;

  -- ─── paging reaches older codes ─────────────────────────────────────────
  -- Limit 2 over four codes: the first page must say there is more and hand
  -- back a cursor, and walking it must reach the rest. Without this an admin
  -- can only ever revoke from the newest page, and revocation is final.
  v_r := public.admin_list_referral_codes(2);
  assert (v_r->>'has_more')::boolean, '1025: a page of 2 over 4 codes did not report more: '||v_r::text;
  assert (v_r->>'next_before_created_at') is not null, '1025: no cursor was returned: '||v_r::text;
  v_r := public.admin_list_referral_codes(
           2, (v_r->>'next_before_created_at')::timestamptz, v_r->>'next_before_code');
  assert jsonb_array_length(v_r->'codes') > 0, '1025: the second page was empty: '||v_r::text;

  -- An exact lookup finds a code by name, which is how support hands one over.
  v_r := public.admin_list_referral_codes(50, null, null, v_p3);
  select count(*) into v_seen from jsonb_array_elements(v_r->'codes') e where e->>'code' = v_p3;
  assert v_seen = 1, '1025: an exact code lookup did not find the code: '||v_r::text;
end $$;
rollback;
