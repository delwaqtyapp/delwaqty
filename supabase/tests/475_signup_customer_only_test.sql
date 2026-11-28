-- 475: every signup yields a customer with no merchants row. Rollback-only.
begin;
insert into auth.users(id,email,raw_user_meta_data)
select gen_random_uuid(), 'zz475-'||t||'@example.invalid', jsonb_build_object('user_type',t,'full_name','zz475 '||t,'verification_status','approved','role',t)
from unnest(array['merchant','provider','driver','delivery','owner','admin','staff','merchant_staff','super_admin','']) t;
insert into auth.users(id,email,raw_user_meta_data)
values (gen_random_uuid(),'zz475-nometa@example.invalid','{}'::jsonb);
do $test$
declare v_bad int; v_n int; v_m int;
begin
  select count(*) into v_n from public.users where email like 'zz475-%@example.invalid';
  if v_n <> 11 then raise exception 'FAIL475: expected 11 users, got %', v_n; end if;
  select count(*) into v_bad from public.users
   where email like 'zz475-%@example.invalid'
     and (role <> 'customer' or user_type <> 'customer' or verification_status <> 'approved');
  if v_bad <> 0 then raise exception 'FAIL475: % signups were not plain approved customers', v_bad; end if;
  select count(*) into v_m from public.merchants m join public.users u on u.id = m.owner_user_id
   where u.email like 'zz475-%@example.invalid';
  if v_m <> 0 then raise exception 'FAIL475: signup created % merchants rows', v_m; end if;
end
$test$;
select 'PASS475: all signup metadata values yield customer, no merchants row' result;
rollback;
