-- 879: a captain and a shop owner read their obligations but never the settlement code,
-- and reading obligations writes nothing. Rolls everything back.
BEGIN;
DO $$
DECLARE
 ucap uuid:=gen_random_uuid(); uoth uuid:=gen_random_uuid(); usho uuid:=gen_random_uuid();
 dcap uuid; doth uuid; msh uuid:=gen_random_uuid();
 o_soon uuid; o_late uuid; o_oth uuid;
 n int; n_notif_before int; n_notif_after int; keys text[]; blocked boolean;
BEGIN
 INSERT INTO auth.users(id,email) VALUES
  (ucap,ucap::text||'@example.invalid'),(uoth,uoth::text||'@example.invalid'),(usho,usho::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (ucap,ucap::text||'@example.invalid','delivery',NULL),
  (uoth,uoth::text||'@example.invalid','delivery',NULL),
  (usho,usho::text||'@example.invalid','merchant',NULL)
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 INSERT INTO public.drivers(user_id,full_name) VALUES (ucap,'Cap 879') RETURNING id INTO dcap;
 INSERT INTO public.drivers(user_id,full_name) VALUES (uoth,'Oth 879') RETURNING id INTO doth;
 INSERT INTO public.merchants(id,owner_user_id,name,latitude,longitude) VALUES (msh,usho,'Shop 879',30.0444,31.2357);
 INSERT INTO public.driver_obligations(driver_id,merchant_id,kind,amount,owed_to,status,due_at,settlement_code)
  VALUES (dcap,msh,'goods',120,'merchant','open',now()+interval '3 hours','4821') RETURNING id INTO o_soon;
 INSERT INTO public.driver_obligations(driver_id,merchant_id,kind,amount,owed_to,status,due_at,settlement_code)
  VALUES (dcap,msh,'goods',80,'merchant','open',now()-interval '1 hour','7305') RETURNING id INTO o_late;
 INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,status,due_at,settlement_code)
  VALUES (doth,'goods',55,'platform','open',now()+interval '9 hours','1111') RETURNING id INTO o_oth;

 -- 1. the captain reads every column the screen needs, from the table and from the RPC
 PERFORM set_config('request.jwt.claim.sub',ucap::text,true);
 PERFORM set_config('role','authenticated',true);
 SELECT count(*) INTO n FROM public.driver_obligations
  WHERE id IN (o_soon,o_late);
 ASSERT n=2,'879: the captain must see his two rows, saw '||n;
 PERFORM id,driver_id,ride_id,order_id,merchant_id,kind,amount,currency,owed_to,status,due_at,
         settled_at,settled_via,dispute_reason,created_at,updated_at,
         settled_amount,shortfall,actual_amount,cash_topup_amount
    FROM public.driver_obligations WHERE id=o_soon;
 SELECT count(*) INTO n FROM public.driver_obligations WHERE id=o_oth;
 ASSERT n=0,'879: the captain must not see another captain''s row, saw '||n;

 -- 2. the code and the lockout columns are unreadable, by name and by star
 blocked:=false;
 BEGIN PERFORM settlement_code FROM public.driver_obligations WHERE id=o_soon;
 EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
 ASSERT blocked,'879: the captain read settlement_code';
 blocked:=false;
 BEGIN PERFORM * FROM public.driver_obligations WHERE id=o_soon;
 EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
 ASSERT blocked,'879: select * on driver_obligations must be refused';
 blocked:=false;
 BEGIN PERFORM settlement_attempts FROM public.driver_obligations WHERE id=o_soon;
 EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
 ASSERT blocked,'879: the captain read settlement_attempts';
 blocked:=false;
 BEGIN PERFORM settlement_locked_until FROM public.driver_obligations WHERE id=o_soon;
 EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
 ASSERT blocked,'879: the captain read settlement_locked_until';
 PERFORM set_config('role','none',true);

 -- 3. a shop owner reads the shop's rows but not the code
 PERFORM set_config('request.jwt.claim.sub',usho::text,true);
 PERFORM set_config('role','authenticated',true);
 SELECT count(*) INTO n FROM public.driver_obligations WHERE merchant_id=msh;
 ASSERT n=2,'879: the shop owner must still see his shop''s rows, saw '||n;
 blocked:=false;
 BEGIN PERFORM settlement_code FROM public.driver_obligations WHERE merchant_id=msh;
 EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
 ASSERT blocked,'879: the shop owner read settlement_code';
 PERFORM set_config('role','none',true);

 -- 4. anon reads nothing at all
 PERFORM set_config('role','anon',true);
 blocked:=false;
 BEGIN PERFORM id FROM public.driver_obligations LIMIT 1;
 EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
 ASSERT blocked,'879: anon must have no SELECT on driver_obligations';
 PERFORM set_config('role','none',true);

 -- 5. the RPC returns the captain's rows, every needed column, no code, no other captain's row
 SELECT count(*) INTO n_notif_before FROM public.notifications WHERE user_id=ucap;
 PERFORM set_config('request.jwt.claim.sub',ucap::text,true);
 PERFORM set_config('role','authenticated',true);
 SELECT count(*) INTO n FROM public.get_my_obligations();
 ASSERT n=2,'879: get_my_obligations must return the captain''s 2 rows, got '||n;
 SELECT array_agg(DISTINCT k) INTO keys
   FROM (SELECT jsonb_object_keys(to_jsonb(t)) k FROM public.get_my_obligations() t) q;
 ASSERT NOT ('settlement_code'=ANY(keys)) AND NOT ('settlement_attempts'=ANY(keys))
        AND NOT ('settlement_locked_until'=ANY(keys)),
   '879: get_my_obligations returned a lockout column: '||keys::text;
 ASSERT keys @> ARRAY['id','driver_id','order_id','merchant_id','kind','amount','currency','owed_to',
                      'status','due_at','settled_at','settled_via','dispute_reason','created_at',
                      'updated_at','shortfall','actual_amount','settled_amount','cash_topup_amount','ride_id'],
   '879: get_my_obligations is missing a column the screen needs: '||keys::text;
 PERFORM set_config('role','none',true);
 PERFORM set_config('request.jwt.claim.sub',uoth::text,true);
 PERFORM set_config('role','authenticated',true);
 SELECT count(*) INTO n FROM public.get_my_obligations();
 ASSERT n=1,'879: the other captain must get only his own row, got '||n;
 PERFORM set_config('role','none',true);

 -- 6. reading writes nothing: no notification, no reminder stamp
 SELECT count(*) INTO n_notif_after FROM public.notifications WHERE user_id=ucap;
 ASSERT n_notif_after=n_notif_before,'879: get_my_obligations wrote a notification';
 SELECT count(*) INTO n FROM public.driver_obligations
  WHERE id IN (o_soon,o_late) AND (reminded_due_soon_at IS NOT NULL OR reminded_overdue_at IS NOT NULL);
 ASSERT n=0,'879: get_my_obligations stamped a reminder';

 -- 7. the moved ladder still works, for the service role only
 PERFORM set_config('request.jwt.claim.sub',ucap::text,true);
 PERFORM set_config('role','authenticated',true);
 blocked:=false;
 BEGIN PERFORM public._obligation_reminder_sweep();
 EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
 ASSERT blocked,'879: a captain must not be able to run the reminder sweep';
 PERFORM set_config('role','none',true);
 PERFORM public._obligation_reminder_sweep();
 SELECT count(*) INTO n FROM public.notifications WHERE user_id=ucap AND type='settlement';
 ASSERT n=2,'879: the reminder sweep must send the due-soon and the overdue notice, sent '||n;
 PERFORM public._obligation_reminder_sweep();
 SELECT count(*) INTO n FROM public.notifications WHERE user_id=ucap AND type='settlement';
 ASSERT n=2,'879: the reminder sweep must send each notice once, total '||n;

 RAISE NOTICE '879 obligations code hidden: all assertions passed';
END $$;
ROLLBACK;
