-- pgTAP-style asserts for 588 (destructive half; run after 587) (plain DO/assert so it runs on staging; everything rolls back).
begin;
do $$
declare r regprocedure;
begin
  -- T1
  for r in select p.oid::regprocedure from pg_proc p where p.pronamespace='public'::regnamespace and p.proname in ('search_merchants_ar','search_products_ar') loop
    assert not has_function_privilege('authenticated', r, 'execute'), 'T1 authenticated still executes '||r;
    assert not has_function_privilege('anon', r, 'execute'), 'T1 anon executes '||r;
    assert has_function_privilege('service_role', r, 'execute'), 'T1 service_role lost '||r;
  end loop;
  -- T4 revoked set
  for r in select p.oid::regprocedure from pg_proc p where p.pronamespace='public'::regnamespace and (p.proname in ('_user_verified_badge','service_provider_effective_pricing')) loop
    assert not has_function_privilege('anon', r, 'execute'), 'T4 anon executes '||r;
    assert has_function_privilege('authenticated', r, 'execute'), 'T4 authenticated lost '||r;
  end loop;
  -- 880 narrowed three helpers. is_admin(uuid), is_supervisor_of and
  -- _is_global_admin_uid are predicates whose callers all run as their owner
  -- (SECURITY DEFINER) or as service_role, so no client role keeps EXECUTE.
  -- is_admin() with no argument is a different function and is untouched.
  for r in select p.oid::regprocedure from pg_proc p where p.pronamespace='public'::regnamespace and p.proname in ('is_admin','is_supervisor_of','_is_global_admin_uid') and p.pronargs > 0 loop
    assert not has_function_privilege('anon', r, 'execute'), '880 anon executes '||r;
    assert not has_function_privilege('authenticated', r, 'execute'), '880 authenticated still executes '||r;
    assert has_function_privilege('service_role', r, 'execute'), '880 service_role lost '||r;
  end loop;
  -- 880 revoked the PUBLIC grant on _storage_doc_admin_scope. anon held it only
  -- through PUBLIC and no policy on that bucket is granted to anon, so the
  -- refusal is the assertion now. authenticated keeps it: the four
  -- driver_documents policies and identity_documents_admin_scoped_read call it.
  assert not has_function_privilege('anon', 'public._storage_doc_admin_scope(uuid,text)', 'execute'), '880 anon still executes _storage_doc_admin_scope';
  assert has_function_privilege('authenticated', 'public._storage_doc_admin_scope(uuid,text)', 'execute'), '880 authenticated lost _storage_doc_admin_scope';
  -- T4 kept on purpose (guest browsing policies)
  for r in select p.oid::regprocedure from pg_proc p where p.pronamespace='public'::regnamespace and p.proname in ('_merchant_is_active','is_merchant_owner','_owns_merchant_row','_provider_is_owner','auth_methods','campaign_published_for_storage') loop
    assert has_function_privilege('anon', r, 'execute'), 'anon must keep '||r;
  end loop;
  -- request_whatsapp_otp and whatsapp_otp_status were in this list until 1406.
  -- They are not guest-browsing functions: no policy, no storage rule and no
  -- app path calls them while browsing - their only client was the OTP sheet
  -- #1989 deleted - so the reason this list exists never applied to them.
  -- 1406 revoked anon AND authenticated, reversing the earlier "a signed-out
  -- session must be able to call it" decision, because the grant was a
  -- resource-exhaustion lever rather than an authorization question: an anon
  -- caller mints codes for arbitrary numbers and drives the 1000/24h cap into
  -- the 300 reserved for signed-in use. Their refusal is asserted here as well
  -- as in 1406_request_whatsapp_otp_grant_test.sql, so this file cannot lose
  -- sight of them by dropping them from a list.
  assert not has_function_privilege('anon', 'public.request_whatsapp_otp(text,text)', 'execute'), '1406: anon still executes request_whatsapp_otp';
  assert not has_function_privilege('anon', 'public.whatsapp_otp_status(text,text,uuid)', 'execute'), '1406: anon still executes whatsapp_otp_status';
  -- T3a
  assert not exists (select 1 from pg_policies where tablename='restaurant_settings' and cmd='SELECT' and ('public'=any(roles) or 'anon'=any(roles))), 'T3 open restaurant_settings policy remains';
  assert not has_table_privilege('anon','public.restaurant_settings','select'), 'T3 anon select restaurant_settings';
  assert has_table_privilege('authenticated','public.restaurant_settings','select'), 'T3 authenticated lost restaurant_settings';
  -- T3b
  assert not has_table_privilege('anon','public.service_reviews','select'), 'T3 anon select service_reviews';
  assert has_table_privilege('anon','public.service_reviews_public','select'), 'T3 view not readable by anon';
  assert not exists (select 1 from information_schema.columns where table_schema='public' and table_name='service_reviews_public' and column_name in ('user_id','booking_id')), 'T3 view leaks user_id/booking_id';
  assert not exists (select 1 from pg_policies where tablename='service_reviews' and cmd='SELECT' and qual='true'), 'T3 open select policy remains';
end $$;

-- T5 / F1
do $$
begin
  assert to_regprocedure('public.geo_test_alpha(double precision,double precision)') is null, 'geo_test_alpha still exists';
  assert to_regprocedure('public.geo_test_beta(double precision,double precision,integer,double precision)') is null, 'geo_test_beta still exists';
  assert exists (select 1 from pg_policies where tablename='order_items' and policyname='order_items_select_merchant_owner'), 'F1 owner policy missing';
  assert exists (select 1 from pg_policies where tablename='order_items' and policyname='order_items_select_admin'), 'F1 admin policy missing';
  assert exists (select 1 from pg_policies where tablename='order_items' and policyname='Order items viewable by order owner'), 'customer policy must stay';
  assert not has_table_privilege('anon','public.order_items','select'), 'anon select order_items';
end $$;

-- behaviour as roles
do $$
declare n int; u1 uuid := gen_random_uuid(); u2 uuid := gen_random_uuid();
begin
  insert into auth.users(id,email) values (u1,'zz587a@example.invalid'),(u2,'zz587b@example.invalid');
  -- handle_new_user trigger creates the public.users rows
  insert into public.service_reviews(user_id,category_type,user_name,rating,comment) values
    (u1,'plumbing','a',5,'x'),(u2,'plumbing','b',4,'y');

  set local role anon;
  select count(*) into n from public.service_reviews_public; assert n >= 2, 'anon view empty';
  begin perform 1 from public.service_reviews limit 1; assert false, 'anon read base table';
  exception when insufficient_privilege then null; end;
  -- zero-arg is_admin() stays callable by anon (413/418); guest policy evaluation must not error
  perform public.is_admin();
  begin perform public.is_admin(gen_random_uuid()); assert false, 'anon is_admin(uuid)';
  exception when insufficient_privilege then null; end;
  -- fire every function guest policies call, directly (does not depend on seeded rows): no error allowed
  perform public._provider_is_owner(gen_random_uuid());
  -- 880 revoked anon's access to this one (it came through PUBLIC), so the
  -- guest path no longer fires it; the refusal is what is asserted now.
  begin perform public._storage_doc_admin_scope(gen_random_uuid(), 'ORDER_VIEW'); assert false, 'anon _storage_doc_admin_scope'; exception when insufficient_privilege then null; end;
  perform public._merchant_is_active(gen_random_uuid());
  perform public.is_merchant_owner(gen_random_uuid());
  perform public._owns_merchant_row(gen_random_uuid());
  -- guest SELECT must return rows or empty, never an error, wherever anon holds a table grant (smoke only; the direct calls above are the real check)
  declare t text;
  begin
    foreach t in array array['regions','categories','service_categories','service_providers','platform_settings',
        'service_providers_with_effective_pricing','provider_documents','service_bookings','branches','merchants'] loop
      if to_regclass('public.'||t) is not null and has_table_privilege('anon','public.'||t,'select') then
        execute format('select 1 from public.%I limit 1', t);
      end if;
    end loop;
  end;
  begin perform 1 from public.restaurant_settings limit 1; assert false, 'anon read restaurant_settings';
  exception when insufficient_privilege then null; end;
  reset role;

  perform set_config('request.jwt.claim.sub', u1::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  set local role authenticated;
  select count(*) into n from public.service_reviews; assert n = 1, 'authenticated must see only own review, saw '||n;
  select count(*) into n from public.service_reviews_public; assert n >= 2, 'authenticated view';
  reset role;
end $$;
rollback;
