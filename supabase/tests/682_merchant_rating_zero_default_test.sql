-- 682 test. Requires migration 682. Everything is rolled back.
-- A newly provisioned store/provider starts unrated (0), never 5.0, and the
-- data-correction predicate only touches rows whose 5.0 was never earned
-- (zero reviews); a real 5.0 earned from reviews is untouched.
begin;
create temporary table _t682(mu uuid, pu uuid);
insert into _t682 values(gen_random_uuid(), gen_random_uuid());
insert into public.users(id, email, full_name, role, user_type, verification_status)
select mu, 'zz-test-682-m@example.invalid', 'zz-test-682 merchant', 'merchant', 'merchant', 'approved' from _t682 union all
select pu, 'zz-test-682-p@example.invalid', 'zz-test-682 provider', 'provider', 'provider', 'approved' from _t682;
do $test$
declare
  t record;
  r jsonb;
  v_rating numeric;
  v_n int;
begin
  select * into t from _t682;

  -- Merchant provisioning writes rating 0, not 5.0.
  r := public._provision_business_target(t.mu, 'restaurant', 'zz-test-682-store');
  assert (r->>'merchant_id') is not null, 'merchant provisioned';
  select rating into v_rating from public.merchants where id = (r->>'merchant_id')::uuid;
  assert v_rating = 0, 'new merchant rating is 0';

  -- Provider provisioning writes rating 0, not 5.0.
  r := public._provision_business_target(t.pu, 'plumbing', 'zz-test-682-provider');
  assert (r->>'service_provider_id') is not null, 'provider provisioned';
  select rating into v_rating from public.service_providers where id = (r->>'service_provider_id')::uuid;
  assert v_rating = 0, 'new provider rating is 0';

  -- The data-correction predicate (same text as migration 682) corrects
  -- only unearned 5.0 rows.
  insert into public.merchants(id, owner_user_id, name, type, status, rating, total_reviews)
  values (gen_random_uuid(), t.mu, 'zz-test-682-fake', 'restaurant', 'active', 5.0, 0),
         (gen_random_uuid(), t.mu, 'zz-test-682-real', 'restaurant', 'active', 5.0, 3);
  insert into public.service_providers(id, user_id, name, category_type, rating, rating_count)
  values (gen_random_uuid(), t.pu, 'zz-test-682-fake-sp', 'plumbing', 5.0, 0),
         (gen_random_uuid(), t.pu, 'zz-test-682-real-sp', 'plumbing', 5.0, 2);
  UPDATE public.merchants SET rating = 0 WHERE rating = 5.0 AND total_reviews = 0;
  UPDATE public.service_providers SET rating = 0 WHERE rating = 5.0 AND rating_count = 0;
  select rating into v_rating from public.merchants where name = 'zz-test-682-fake';
  assert v_rating = 0, 'fake merchant 5.0 corrected to 0';
  select rating into v_rating from public.merchants where name = 'zz-test-682-real';
  assert v_rating = 5.0, 'earned merchant 5.0 untouched';
  select rating into v_rating from public.service_providers where name = 'zz-test-682-fake-sp';
  assert v_rating = 0, 'fake provider 5.0 corrected to 0';
  select rating into v_rating from public.service_providers where name = 'zz-test-682-real-sp';
  assert v_rating = 5.0, 'earned provider 5.0 untouched';
end $test$;
select 'PASS682: new stores/providers start at rating 0; only unearned 5.0 rows corrected' result;
rollback;
