-- Staging rollback-only. Requires migration 486.
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz486-cust@example.invalid','{"user_type":"customer","full_name":"zz486 c"}'::jsonb),
  (gen_random_uuid(),'zz486-mer@example.invalid','{"user_type":"customer","full_name":"zz486 m"}'::jsonb),
  (gen_random_uuid(),'zz486-oth@example.invalid','{"user_type":"customer","full_name":"zz486 o"}'::jsonb);
do $test$
declare c uuid; m uuid; o uuid; mer uuid; ord uuid; pid uuid; pid2 uuid; r jsonb; failed boolean;
begin
  select id into c from public.users where email='zz486-cust@example.invalid';
  select id into m from public.users where email='zz486-mer@example.invalid';
  select id into o from public.users where email='zz486-oth@example.invalid';
  insert into public.merchants(owner_user_id,name,type,status,latitude,longitude) values (m,'zz486 shop','general','active',30.0444,31.2357) returning id into mer;
  insert into public.orders(user_id,merchant_id,status,payment_status,payment_method,subtotal,total_amount)
    values (c,mer,'pending','unpaid','instapay',1000,1000) returning id into ord;
  perform set_config('request.jwt.claims', json_build_object('sub',m,'role','authenticated')::text, true);
  set local role authenticated;
  -- merchant sets 30% deposit
  r := public.merchant_set_order_deposit(ord, null, 30);
  assert (r->>'deposit_amount')::numeric = 300, 'deposit is 30 percent';
  -- a stranger cannot set a deposit
  perform set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  failed := false;
  begin perform public.merchant_set_order_deposit(ord, 10, null); exception when others then failed := true; end;
  assert failed, 'stranger cannot set deposit';
  -- customer reports a deposit transfer; too much is refused; wallet refused
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  failed := false;
  begin perform public.customer_submit_order_payment(ord,'deposit',301,'instapay'); exception when others then failed := true; end;
  assert failed, 'deposit above the set amount is refused';
  failed := false;
  begin perform public.customer_submit_order_payment(ord,'deposit',100,'wallet'); exception when others then failed := true; end;
  assert failed, 'wallet method not supported yet';
  failed := false;
  begin perform public.customer_submit_order_payment(ord,'deposit',100,'instapay',null,'someone-else/x.jpg'); exception when others then failed := true; end;
  assert failed, 'proof in another folder is refused';
  r := public.customer_submit_order_payment(ord,'deposit',300,'instapay','REF1',null,'k1');
  pid := (r->>'id')::uuid;
  assert (public.customer_submit_order_payment(ord,'deposit',300,'instapay','REF1',null,'k1')->>'code') = 'ALREADY_EXISTS', 'idempotent';
  assert (public.order_payment_summary(ord)->>'pending')::numeric = 300, 'pending shows 300';
  -- the customer cannot confirm their own payment
  failed := false;
  begin perform public.merchant_decide_order_payment(pid, true, null); exception when others then failed := true; end;
  assert failed, 'customer cannot confirm';
  -- other users see nothing
  perform set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  assert (select count(*) from public.order_payments where order_id=ord) = 0, 'stranger sees no payments';
  -- merchant confirms
  perform set_config('request.jwt.claims', json_build_object('sub',m,'role','authenticated')::text, true);
  assert (select count(*) from public.order_payments where order_id=ord) = 1, 'merchant sees the payment';
  perform public.merchant_decide_order_payment(pid, true, null);
  failed := false;
  begin perform public.merchant_decide_order_payment(pid, false, 'x'); exception when others then failed := true; end;
  assert failed, 'cannot decide twice';
  r := public.order_payment_summary(ord);
  assert (r->>'paid')::numeric = 300 and (r->>'outstanding')::numeric = 700 and (r->>'deposit_paid')::numeric = 300, 'summary after confirm';
  -- balance over outstanding refused, exact balance accepted, then rejected
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  failed := false;
  begin perform public.customer_submit_order_payment(ord,'balance',701,'vodafone_cash'); exception when others then failed := true; end;
  assert failed, 'balance above outstanding is refused';
  r := public.customer_submit_order_payment(ord,'balance',700,'vodafone_cash');
  pid2 := (r->>'id')::uuid;
  perform set_config('request.jwt.claims', json_build_object('sub',m,'role','authenticated')::text, true);
  perform public.merchant_decide_order_payment(pid2, false, 'not received');
  assert (select status from public.order_payments where id=pid2) = 'rejected', 'rejected';
  assert (public.order_payment_summary(ord)->>'outstanding')::numeric = 700, 'rejected does not count';
  -- direct writes are blocked for everyone
  failed := false;
  begin update public.order_payments set status='confirmed' where id=pid2; exception when others then failed := true; end;
  assert failed or (select status from public.order_payments where id=pid2) = 'rejected', 'no direct update';
  -- merchant payment accounts: owner manages, customer with an order sees active ones
  perform public.merchant_upsert_payment_account(mer,'instapay','InstaPay','Shop','shop@instapay',null,true,null);
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  assert (select count(*) from public.merchant_payment_accounts where merchant_id=mer) = 1, 'customer with an order sees the account';
  perform set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  assert (select count(*) from public.merchant_payment_accounts where merchant_id=mer) = 0, 'stranger sees no account';
  reset role;
end
$test$;
rollback;
