-- 590: commission rates come from one editable set; settlement/read paths use it. Fixtures roll back.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); m uuid := gen_random_uuid(); d uuid := gen_random_uuid(); x uuid := gen_random_uuid();
  r numeric; j jsonb; n int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o,o::text||'@example.invalid'),(m,m::text||'@example.invalid'),
         (d,d::text||'@example.invalid'),(x,x::text||'@example.invalid');
  UPDATE public.users SET role='owner' WHERE id=o;
  INSERT INTO public.merchants(owner_user_id,name,status,type) VALUES (m,'zz-590-merchant','pending','restaurant');
  INSERT INTO public.drivers(user_id,full_name,is_active,is_verified,verification_status) VALUES (d,'zz-590-driver',true,false,'pending');

  -- retired rows: nothing reads service_type, merchant categories are shadowed
  ASSERT NOT EXISTS (SELECT 1 FROM public.commission_rules WHERE is_active AND entity_type='service_type'), '590: service_type row still active';
  ASSERT NOT EXISTS (SELECT 1 FROM public.commission_rules WHERE is_active AND entity_type='service_category' AND entity_key IN ('restaurant','grocery','marketplace','juice_shop','bakery','cafe','advertising')), '590: merchant category row still active';

  -- merchants ignore categories; others keep them
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active) VALUES ('service_category','zz590',11,'EGP',CURRENT_DATE,true);
  ASSERT public.get_commission_rate('provider','zz590',NULL) = 11, '590: provider category rate lost';
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active) VALUES ('service_category','juice_shop',13,'EGP',CURRENT_DATE,true);
  ASSERT public.get_commission_rate('provider','juice_shop',NULL) = 13, '590: fixture category row not read';
  ASSERT public.get_commission_rate('merchant','juice_shop',NULL) IS NOT DISTINCT FROM public.get_commission_rate('merchant',NULL,NULL), '590: juice_shop merchant uses a category rate';
  ASSERT public.get_commission_rate('merchant','zz590',NULL) IS NOT DISTINCT FROM public.get_commission_rate('merchant',NULL,NULL), '590: merchant still uses a category rate';

  -- admin edit as owner
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  BEGIN PERFORM public.set_commission_rate('account_type','merchant',51); RAISE EXCEPTION 'ZZ590a' USING ERRCODE='ZZ590';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ590%' THEN RAISE; END IF; END;
  BEGIN PERFORM public.set_commission_rate('service_type','ride',5); RAISE EXCEPTION 'ZZ590b' USING ERRCODE='ZZ590';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ590%' THEN RAISE; END IF; END;
  BEGIN PERFORM public.set_commission_rate('service_category','restaurant',5); RAISE EXCEPTION 'ZZ590c' USING ERRCODE='ZZ590';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ590%' THEN RAISE; END IF; END;
  BEGIN PERFORM public.set_commission_rate('service_category','juice_shop',5); RAISE EXCEPTION 'ZZ590f' USING ERRCODE='ZZ590';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ590%' THEN RAISE; END IF; END;
  PERFORM public.set_commission_rate('service_category','plumbing',7);
  BEGIN PERFORM public.set_commission_rate('account', x::text, 5, CURRENT_DATE - 1); RAISE EXCEPTION 'ZZ590d' USING ERRCODE='ZZ590';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ590%' THEN RAISE; END IF; END;
  PERFORM public.set_commission_rate('account', m::text, 4.5);
  PERFORM public.set_commission_rate('account', d::text, 6);
  RESET ROLE;

  -- the settlement lookups return exactly what was edited
  ASSERT public.get_commission_rate('merchant','restaurant',m) = 4.5, '590: merchant rate not used';
  ASSERT public.get_commission_rate('driver',NULL,d) = 6, '590: driver rate not used';
  -- 881: settlement reads the ONE resolver, not the 590 lookup directly. The
  -- resolver reads commission_rates - the table owner_set_commission_rate
  -- writes and audits - so an owner-set rate is what a settlement charges.
  -- commission_rules stays the surface get_commission_rate and
  -- my_commission_rate read above; account and service-category rows in it no
  -- longer reach settlement, and 881's PR body records that before/after.
  ASSERT (SELECT prosrc FROM pg_proc WHERE proname='_record_order_settlement' AND pronamespace='public'::regnamespace) ~ '_resolve_commission_rate\(''merchant''', '590: settlement no longer reads _resolve_commission_rate(merchant)';
  ASSERT (SELECT prosrc FROM pg_proc WHERE proname='_record_order_settlement' AND pronamespace='public'::regnamespace) ~ '_resolve_commission_rate\(''driver''', '590: settlement no longer reads _resolve_commission_rate(driver)';
  -- and the resolver actually answers at runtime, on both legs, from that table
  ASSERT public._resolve_commission_rate('merchant', NULL, NULL) IS NOT NULL,
    '590: the resolver returns no merchant rate';
  ASSERT public._resolve_commission_rate('driver', NULL, NULL) IS NOT NULL,
    '590: the resolver returns no driver rate';

  -- scheduled change: the current rate keeps applying until the start date (old code returned NULL here)
  SET LOCAL ROLE authenticated;
  PERFORM public.set_commission_rate('account', m::text, 8, CURRENT_DATE + 3);
  RESET ROLE;
  ASSERT public.get_commission_rate('merchant','restaurant',m) = 4.5, '590: scheduled change applied early or rate vanished';
  SELECT count(*) INTO n FROM public.commission_rules WHERE entity_type='account' AND entity_key=m::text AND is_active;
  ASSERT n = 2, '590: expected current + pending rule, got '||n;
  UPDATE public.commission_rules SET effective_from = CURRENT_DATE - 1 WHERE entity_type='account' AND entity_key=m::text AND rate=8;
  UPDATE public.commission_rules SET effective_from = CURRENT_DATE - 5, effective_to = CURRENT_DATE - 2 WHERE entity_type='account' AND entity_key=m::text AND rate=4.5;
  ASSERT public.get_commission_rate('merchant','restaurant',m) = 8, '590: scheduled rate did not take over';

  -- own-rate read: merchant and driver see their own value, a stranger sees none
  PERFORM set_config('request.jwt.claim.sub', m::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',m,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  j := public.my_commission_rate('merchant');
  ASSERT (j->>'rate')::numeric = 8 AND (j->>'is_custom')::boolean, '590: merchant own rate wrong: '||j::text;
  ASSERT (public.my_commission_rate('driver')->>'rate') IS NULL, '590: merchant sees a driver rate';
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', d::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',d,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT (public.my_commission_rate('driver')->>'rate')::numeric = 6, '590: driver own rate wrong';
  ASSERT public.my_order_commission(gen_random_uuid()) = '[]'::jsonb, '590: order commission leak';
  RESET ROLE;
  SET LOCAL ROLE anon;
  BEGIN PERFORM public.my_commission_rate('merchant'); RAISE EXCEPTION 'ZZ590e' USING ERRCODE='ZZ590';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
END $$;
ROLLBACK;
