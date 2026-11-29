-- Staging rollback-only. Requires migration 484.
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz484-ar@example.invalid','{"user_type":"customer","full_name":"zz484 ar"}'::jsonb),
  (gen_random_uuid(),'zz484-en@example.invalid','{"user_type":"customer","full_name":"zz484 en"}'::jsonb);
update public.users set language='ar' where email='zz484-ar@example.invalid';
update public.users set language='en' where email='zz484-en@example.invalid';
do $test$
declare ar uuid; en uuid; n1 uuid; n2 uuid; n3 uuid;
begin
  select id into ar from public.users where email='zz484-ar@example.invalid';
  select id into en from public.users where email='zz484-en@example.invalid';
  assert ar is not null and en is not null, 'seeded users exist';
  insert into public.notifications(user_id,title,body,type) values (ar,'New complaint','A new complaint requires review','complaint') returning id into n1;
  assert (select title from public.notifications where id=n1) = 'شكوى جديدة', 'arabic recipient gets Arabic title';
  insert into public.notifications(user_id,title,body,type) values (ar,'Top-up approved','Your wallet was credited with 100 EGP','topup') returning id into n2;
  assert (select body from public.notifications where id=n2) like 'تم إضافة 100 EGP%', 'dynamic body translated';
  insert into public.notifications(user_id,title,body,type) values (ar,'Something unknown','Keep me','info') returning id into n3;
  assert (select title from public.notifications where id=n3) = 'Something unknown', 'unknown text untouched';
  if en is not null then
    insert into public.notifications(user_id,title,body,type) values (en,'New complaint','A new complaint requires review','complaint') returning id into n3;
    assert (select title from public.notifications where id=n3) = 'New complaint', 'english recipient untouched';
  end if;
end
$test$;
rollback;
