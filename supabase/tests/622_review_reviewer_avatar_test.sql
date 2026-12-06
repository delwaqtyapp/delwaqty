-- Rollback-only. Requires migration 622.
-- reviews.reviewer_avatar_url is written by the insert guard from the author's
-- users row (a client-supplied value is overwritten) and frozen on update.
begin;
insert into auth.users(id,email,raw_user_meta_data) values
  (gen_random_uuid(),'zz622-cust@example.invalid','{"user_type":"customer","full_name":"zz622 c"}'::jsonb);
do $test$
declare
  c uuid; m uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid();
  m3 uuid := gen_random_uuid();
  rev uuid;
  v_avatar text; v_err text;
begin
  select id into c from public.users where email='zz622-cust@example.invalid';
  update public.users set avatar_url = 'https://example.invalid/profiles/avatars/' || c::text || '/me.jpg'
   where id = c;

  insert into public.merchants(id, owner_user_id, name, status,latitude,longitude)
    values (m, c, 'zz622 merchant', 'active',30.0444,31.2357),
           (m2, c, 'zz622 merchant 2', 'active',30.0444,31.2357),
           (m3, c, 'zz622 merchant 3', 'active',30.0444,31.2357);

  -- 1. a client-supplied avatar is replaced by the users-row value
  insert into public.reviews(id, user_id, merchant_id, rating, comment, reviewer_avatar_url)
    values (gen_random_uuid(), c, m, 5, 'spoof', 'https://evil.invalid/x.jpg')
    returning id into rev;
  select reviewer_avatar_url into v_avatar from public.reviews where id = rev;
  assert v_avatar = 'https://example.invalid/profiles/avatars/' || c::text || '/me.jpg',
    '622: insert must store the users-row avatar, got ' || coalesce(v_avatar,'null');

  -- 2. an author without a photo stores null (letter fallback in the UI)
  update public.users set avatar_url = null where id = c;
  insert into public.reviews(id, user_id, merchant_id, rating, comment, reviewer_avatar_url)
    values (gen_random_uuid(), c, m2, 4, 'nophoto', 'https://evil.invalid/y.jpg')
    returning id into rev;
  select reviewer_avatar_url into v_avatar from public.reviews where id = rev;
  assert v_avatar is null, '622: no users-row avatar must store null, got ' || coalesce(v_avatar,'null');

  -- restore a photo for the freeze checks
  update public.users set avatar_url = 'https://example.invalid/profiles/avatars/' || c::text || '/me.jpg'
   where id = c;
  insert into public.reviews(id, user_id, merchant_id, rating, comment)
    values (gen_random_uuid(), c, m3, 3, 'frozen') returning id into rev;

  -- 3. the author cannot change the avatar afterwards
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  begin
    update public.reviews set reviewer_avatar_url = 'https://evil.invalid/z.jpg' where id = rev;
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err = 'review author avatar cannot be changed',
    '622: avatar update must raise, got ' || coalesce(v_err,'success');

  -- 4. a non-identity edit still works for the author
  perform set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c::text, true);
  set local role authenticated;
  update public.reviews set comment = 'edited', rating = 4 where id = rev;
  reset role;
  select reviewer_avatar_url into v_avatar from public.reviews where id = rev;
  assert v_avatar = 'https://example.invalid/profiles/avatars/' || c::text || '/me.jpg',
    '622: a comment edit must keep the stored avatar';
end
$test$;
rollback;
