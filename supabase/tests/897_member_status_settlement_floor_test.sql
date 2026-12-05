-- 897: a live settlement hold survives an Ops recompute. Rolls everything back.
BEGIN;
DO $$
DECLARE
  uheld uuid:=gen_random_uuid(); uwarn uuid:=gen_random_uuid();
  uexpired uuid:=gen_random_uuid(); uban uuid:=gen_random_uuid();
  udead uuid:=gen_random_uuid();
  dheld uuid; dwarn uuid; dexpired uuid; dban uuid;
  n int; status text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (uheld,uheld::text||'@example.invalid'),(uwarn,uwarn::text||'@example.invalid'),
    (uexpired,uexpired::text||'@example.invalid'),(uban,uban::text||'@example.invalid'),
    (udead,udead::text||'@example.invalid');
  INSERT INTO public.users(id,email,full_name,role,role_key,account_status) VALUES
    (uheld,uheld::text||'@example.invalid','Held 897','delivery',NULL,'suspended'),
    (uwarn,uwarn::text||'@example.invalid','Warn 897','delivery',NULL,'suspended'),
    (uexpired,uexpired::text||'@example.invalid','Expired 897','delivery',NULL,'suspended'),
    (uban,uban::text||'@example.invalid','Ban 897','delivery',NULL,'suspended'),
    (udead,udead::text||'@example.invalid','Dead 897','delivery',NULL,'deactivated')
    ON CONFLICT(id) DO UPDATE SET account_status=excluded.account_status;
  INSERT INTO public.drivers(user_id,full_name) VALUES (uheld,'Held 897') RETURNING id INTO dheld;
  INSERT INTO public.drivers(user_id,full_name) VALUES (uwarn,'Warn 897') RETURNING id INTO dwarn;
  INSERT INTO public.drivers(user_id,full_name) VALUES (uexpired,'Expired 897') RETURNING id INTO dexpired;
  INSERT INTO public.drivers(user_id,full_name) VALUES (uban,'Ban 897') RETURNING id INTO dban;

  -- three captains under a live settlement hold, one with an expired hold, one deactivated account
  UPDATE public.drivers SET settlement_suspended_until = now() + interval '2 days'
   WHERE id IN (dheld, dwarn, dban);
  UPDATE public.drivers SET settlement_suspended_until = now() - interval '1 day'
   WHERE id = dexpired;
  -- an unrelated sanction on one of them: a warning maps to 'restricted'
  INSERT INTO public.sanctions(target_user_id,target_role,sanction_type,reason,issued_by,is_active,action_status)
   VALUES (uwarn,'delivery','warning','897 test',uheld,true,'active');
  -- a sanction stricter than a suspension on another
  INSERT INTO public.sanctions(target_user_id,target_role,sanction_type,reason,issued_by,is_active,action_status)
   VALUES (uban,'delivery','permanent_ban','897 test',uheld,true,'active');

  -- 1. no sanction at all: the recompute must leave a held captain suspended, not lift him to active
  PERFORM public._enforce_member_status(uheld);
  SELECT account_status INTO status FROM public.users WHERE id=uheld;
  ASSERT status='suspended', '897: a recompute with no sanctions lifted a live settlement hold to '||COALESCE(status,'<null>');

  -- 2. an unrelated warning does not soften it either
  PERFORM public._enforce_member_status(uwarn);
  SELECT account_status INTO status FROM public.users WHERE id=uwarn;
  ASSERT status='suspended', '897: a warning sanction softened a live settlement hold to '||COALESCE(status,'<null>');

  -- 3. a sanction stricter than a suspension still wins
  PERFORM public._enforce_member_status(uban);
  SELECT account_status INTO status FROM public.users WHERE id=uban;
  ASSERT status='banned', '897: a permanent ban under a settlement hold read '||COALESCE(status,'<null>');

  -- 4. an expired hold does not hold anyone up
  PERFORM public._enforce_member_status(uexpired);
  SELECT account_status INTO status FROM public.users WHERE id=uexpired;
  ASSERT status='active', '897: an expired settlement hold kept a captain at '||COALESCE(status,'<null>');

  -- 5. a deactivated account is still left alone
  PERFORM public._enforce_member_status(udead);
  SELECT account_status INTO status FROM public.users WHERE id=udead;
  ASSERT status='deactivated', '897: a deactivated account was recomputed to '||COALESCE(status,'<null>');

  -- 6. and the hold itself is untouched by any of this: the recompute reads it, never writes it
  SELECT count(*) INTO n FROM public.drivers
   WHERE id IN (dheld,dwarn,dban) AND settlement_suspended_until > now();
  ASSERT n=3, '897: the recompute disturbed '||(3-n)||' live settlement hold(s)';

  RAISE NOTICE '897 member status settlement floor: all assertions passed';
END $$;
ROLLBACK;
