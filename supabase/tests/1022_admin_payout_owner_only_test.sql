-- 1022: merchant payout approval, mark-paid and reversal are owner only.
--
-- Behavioural, with the permission actually granted: the owner grants
-- FINANCIAL_SETTLEMENT_APPROVE to an active country admin in the root region,
-- which 554 allows him to do, and that admin is then refused by all four RPCs.
-- Without the grant the admin would be refused by the old code too and this
-- would prove nothing, so the grant and the has_permission assertion are the
-- point of the fixture.
begin;
do $$
declare
  u_owner uuid := gen_random_uuid();
  u_adm   uuid := gen_random_uuid();
  u_m     uuid := gen_random_uuid();
  m1      uuid := gen_random_uuid();
  m2      uuid := gen_random_uuid();
  v_root  uuid := '00000000-0000-0000-0000-000000000001';
  v_req   uuid;
  v_req2  uuid;
  v_r     jsonb;
  v_n     integer;
begin
  insert into auth.users(id,email) select g, g::text||'@x.i' from unnest(array[u_owner,u_adm,u_m]) g;
  insert into public.users(id,email,role)
    select g, g::text||'@x.i',
           case when g = u_owner then 'owner' when g = u_adm then 'admin' else 'merchant' end
      from unnest(array[u_owner,u_adm,u_m]) g
    on conflict (id) do update set role = excluded.role;
  insert into public.admin_management(admin_id,supervisor_id,is_active) values (u_adm,u_owner,true);
  insert into public.admin_region_assignments(admin_id,region_id,scope) values (u_adm,v_root,'descendants');
  insert into public.admin_permission_grants(admin_id,permission,granted_by,region_id)
    values (u_adm,'FINANCIAL_SETTLEMENT_APPROVE',u_owner,null);
  insert into public.merchants(id,owner_user_id,name,type) values
    (m1,u_m,'1022-a','grocery'),
    (m2,u_owner,'1022-b','grocery');
  insert into public.merchant_ledger(merchant_id,entry_type,amount,description) values
    (m1,'credit',500,'1022 fixture'),
    (m2,'credit',500,'1022 fixture');
  insert into public.merchant_payout_requests(merchant_id,amount,requested_by)
    values (m1,100,u_m) returning id into v_req;
  insert into public.merchant_payout_requests(merchant_id,amount,requested_by)
    values (m2,100,u_owner) returning id into v_req2;

  -- The admin holds the code and covers the merchant's region, and is refused.
  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.sub',u_adm::text,true);
  assert public.has_permission('FINANCIAL_SETTLEMENT_APPROVE'),
    '1022 fixture: the admin does not hold FINANCIAL_SETTLEMENT_APPROVE, so the refusals below would prove nothing';
  v_r := public.admin_list_payout_requests('pending');
  assert v_r->>'code' = 'FORBIDDEN', '1022: admin listed payouts: '||v_r::text;
  v_r := public.admin_review_payout(v_req,true);
  assert v_r->>'code' = 'FORBIDDEN', '1022: admin approved a payout: '||v_r::text;
  v_r := public.admin_mark_payout_paid(v_req);
  assert v_r->>'code' = 'FORBIDDEN', '1022: admin marked a payout paid: '||v_r::text;
  v_r := public.admin_reverse_payout(v_req,'1022');
  assert v_r->>'code' = 'FORBIDDEN', '1022: admin reversed a payout: '||v_r::text;
  select count(*) into v_n from public.merchant_payout_requests where id = v_req and status = 'pending';
  assert v_n = 1, '1022: a refused admin changed the request';
  select count(*) into v_n from public.merchant_ledger where merchant_id = m1 and entry_type = 'debit';
  assert v_n = 0, '1022: a refused admin moved the merchant ledger';

  -- The owner gets through the gate, and the guards behind it still fire.
  perform set_config('request.jwt.claim.sub',u_owner::text,true);
  v_r := public.admin_list_payout_requests('pending');
  assert (v_r->>'ok')::boolean, '1022: the owner could not list payouts: '||v_r::text;
  v_r := public.admin_review_payout(v_req2,true);
  assert v_r->>'code' = 'SELF_REVIEW_NOT_ALLOWED', '1022: the owner reviewed his own payout: '||v_r::text;
  v_r := public.admin_review_payout(v_req,true);
  assert (v_r->>'ok')::boolean, '1022: the owner could not approve: '||v_r::text;
  -- 1055 requires the transfer reference before anything else: without it the settled
  -- state is a claim with nothing behind it, and this call answers REFERENCE_REQUIRED.
  v_r := public.admin_mark_payout_paid(v_req,'1022','1022-TRX-1');
  assert (v_r->>'ok')::boolean, '1022: the owner could not mark paid: '||v_r::text;
  v_r := public.admin_reverse_payout(v_req,'1022 reversal');
  assert (v_r->>'ok')::boolean, '1022: the owner could not reverse: '||v_r::text;
end $$;
rollback;
