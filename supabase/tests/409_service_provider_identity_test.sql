-- Staging rollback-only. Requires 407 and 409. Synthetic fixtures, no messages.
BEGIN;
INSERT INTO auth.users(id,email,raw_user_meta_data) VALUES
('fb070000-0000-4000-8000-000000000001','zz407-owner@example.invalid','{"user_type":"customer"}'),
('fb070000-0000-4000-8000-000000000002','zz407-customer@example.invalid','{"user_type":"customer"}'),
('fb070000-0000-4000-8000-000000000003','zz407-provider@example.invalid','{"user_type":"provider"}');
-- 475: signup metadata no longer picks a role. Promote fixtures as the
-- admin-approved flow would (role update, plus the storefront for merchants).
update public.users u set role=a.raw_user_meta_data->>'user_type', user_type=a.raw_user_meta_data->>'user_type', verification_status='approved'
  from auth.users a where a.id=u.id and a.email like 'zz%@example.invalid' and a.raw_user_meta_data->>'user_type' in ('merchant','provider','driver');
insert into public.merchants(owner_user_id,name,email,phone,type,status,is_open,delivery_fee,min_order,delivery_time_min,rating)
  select a.id,coalesce(nullif(a.raw_user_meta_data->>'full_name',''),'User'),coalesce(a.email,''),null,'restaurant','active',true,15,0,30,5.0
  from auth.users a where a.email like 'zz%@example.invalid' and a.raw_user_meta_data->>'user_type'='merchant'
  and not exists (select 1 from public.merchants m where m.owner_user_id=a.id);
UPDATE public.users SET role='owner',user_type='owner',verification_status='approved'
WHERE id='fb070000-0000-4000-8000-000000000001';
INSERT INTO public.provider_business_profiles(id,user_id,category_type,display_name,status)
VALUES ('fb070000-0000-4000-8000-000000000004','fb070000-0000-4000-8000-000000000003','plumbing','zz407-approved-provider','pending');

DO $test$
BEGIN
  ASSERT NOT EXISTS(SELECT 1 FROM public.service_providers WHERE user_id='fb070000-0000-4000-8000-000000000003'), 'signup must await category approval';
  ASSERT NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='service_providers' AND policyname='service_providers_manage_own'), 'FOR ALL self policy removed';
  ASSERT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='service_providers' AND policyname='providers can update own' AND cmd='UPDATE'), 'self UPDATE retained';
END;
$test$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','fb070000-0000-4000-8000-000000000002',true);
DO $test$
BEGIN
  ASSERT NOT has_table_privilege('authenticated','public.service_providers','INSERT'), 'authenticated INSERT revoked';
  ASSERT NOT has_table_privilege('anon','public.service_providers','INSERT'), 'anon INSERT revoked';
  ASSERT NOT has_function_privilege('authenticated','public._provision_business_target(uuid,text,text)','EXECUTE'), 'provision helper private';
  BEGIN
    INSERT INTO public.service_providers(user_id,name,category_type,is_verified,is_available,rating,rating_count,hourly_rate,fixed_price_min,fixed_price_max)
    VALUES(auth.uid(),'zz407-forged','plumbing',true,true,5,999,1,1,1);
    RAISE EXCEPTION 'forged customer INSERT succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM public._provision_business_target(auth.uid(),'plumbing','zz407-forged');
    RAISE EXCEPTION 'direct helper call succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$test$;

-- Real entry point, under an actual authenticated owner JWT, not postgres.
SELECT set_config('request.jwt.claim.sub','fb070000-0000-4000-8000-000000000001',true);
SELECT public.decide_provider_profile_request('fb070000-0000-4000-8000-000000000004','approved');
RESET ROLE;
DO $test$
BEGIN
  ASSERT EXISTS(SELECT 1 FROM public.provider_business_profiles bp JOIN public.service_providers sp ON sp.id=bp.service_provider_id
    WHERE bp.id='fb070000-0000-4000-8000-000000000004' AND bp.status='approved'
      AND sp.user_id='fb070000-0000-4000-8000-000000000003' AND sp.category_type='plumbing'
      AND sp.is_verified AND sp.is_available AND sp.hourly_rate IS NULL
      AND sp.fixed_price_min IS NULL AND sp.fixed_price_max IS NULL), 'admin approval still provisions inherited-price provider';
END;
$test$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','fb070000-0000-4000-8000-000000000003',true);
DO $test$
BEGIN
  -- 556 revoked SELECT on service_providers from anon and authenticated, and
  -- PostgreSQL needs SELECT on every column a statement reads - the WHERE clause
  -- included - so that closes the whole direct client path, not just reads. The
  -- capability is retired on purpose: the app has no .from('service_providers')
  -- call, it reads through get_my_provider_profile (448).
  BEGIN
    PERFORM 1 FROM public.service_providers WHERE user_id = auth.uid();
    RAISE EXCEPTION 'zz409 sentinel: self SELECT on the base table succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz409 sentinel:%' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE public.service_providers SET description='zz409-profile-edit' WHERE user_id=auth.uid();
    RAISE EXCEPTION 'zz409 sentinel: self profile UPDATE succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz409 sentinel:%' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM public.service_providers WHERE user_id=auth.uid();
    RAISE EXCEPTION 'zz409 sentinel: self DELETE reached the base table';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz409 sentinel:%' THEN RAISE; END IF;
  END;
  BEGIN
    INSERT INTO public.service_providers(user_id,name,category_type,is_verified,is_available,rating,rating_count,hourly_rate)
    VALUES(auth.uid(),'zz409-reinsert','plumbing',true,true,5,999,1);
    RAISE EXCEPTION 'zz409 sentinel: delete/reinsert bypass succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz409 sentinel:%' THEN RAISE; END IF;
  END;
  -- the category-identity guard is no longer reachable from the client: the
  -- WHERE cannot read the row, so the statement stops at the privilege check.
  BEGIN
    UPDATE public.service_providers SET category_type='doctor' WHERE user_id=auth.uid();
    RAISE EXCEPTION 'zz409 sentinel: category identity bypass succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz409 sentinel:%' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE public.service_providers SET hourly_rate=1 WHERE user_id=auth.uid();
    RAISE EXCEPTION 'zz409 sentinel: self pricing UPDATE succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz409 sentinel:%' THEN RAISE; END IF;
  END;
END;
$test$;
RESET ROLE;
DO $test$
BEGIN
  ASSERT (SELECT count(*) FROM public.service_providers WHERE user_id='fb070000-0000-4000-8000-000000000003')=1, 'original provider preserved exactly once';
  ASSERT NOT EXISTS(SELECT 1 FROM public.service_providers WHERE user_id='fb070000-0000-4000-8000-000000000002'), 'no customer provider created';
END;
$test$;
SELECT 'PASS409: client INSERT denied, helper private, real approval provisions, direct client read/write closed by 556, delete-reinsert denied' AS result;
ROLLBACK;
