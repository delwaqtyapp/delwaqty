-- pgTAP-style asserts for 587 (additive half; plain DO/assert, everything rolls back).
begin;
do $$
declare n int; u1 uuid := gen_random_uuid(); u2 uuid := gen_random_uuid();
begin
  assert has_table_privilege('anon','public.service_reviews_public','select'), 'view not readable by anon';
  assert has_table_privilege('authenticated','public.service_reviews_public','select'), 'view not readable by authenticated';
  assert not exists (select 1 from information_schema.columns where table_schema='public' and table_name='service_reviews_public' and column_name in ('user_id','booking_id')), 'view leaks user_id/booking_id';
  assert exists (select 1 from pg_policies where tablename='service_reviews' and policyname='service_reviews_select_own'), 'own policy missing';
  assert exists (select 1 from pg_policies where tablename='service_reviews' and policyname='service_reviews_select_admin'), 'admin policy missing';
  assert to_regprocedure('public.geo_test_alpha(double precision,double precision)') is null, 'geo_test_alpha still exists';
  assert to_regprocedure('public.geo_test_beta(double precision,double precision,integer,double precision)') is null, 'geo_test_beta still exists';
  assert exists (select 1 from pg_policies where tablename='order_items' and policyname='order_items_select_merchant_owner'), 'F1 owner policy missing';
  assert exists (select 1 from pg_policies where tablename='order_items' and policyname='order_items_select_admin'), 'F1 admin policy missing';
  assert exists (select 1 from pg_policies where tablename='order_items' and policyname='Order items viewable by order owner'), 'customer policy must stay';
  insert into auth.users(id,email) values (u1,'zz587a@example.invalid'),(u2,'zz587b@example.invalid');
  insert into public.service_reviews(user_id,category_type,user_name,rating,comment) values
    (u1,'plumbing','a',5,'x'),(u2,'plumbing','b',4,'y');
  set local role anon;
  select count(*) into n from public.service_reviews_public; assert n >= 2, 'anon view empty';
  reset role;
end $$;
rollback;
