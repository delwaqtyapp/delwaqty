-- Staging rollback-only. Requires migration 484.
begin;
do $test$
declare ar uuid; en uuid; n1 uuid; n2 uuid; n3 uuid;
begin
  select id into ar from public.users where coalesce(language,'ar')='ar' limit 1;
  select id into en from public.users where language='en' limit 1;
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
