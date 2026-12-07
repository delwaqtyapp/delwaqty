-- Run after 570. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  du uuid := gen_random_uuid(); ad uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  ob uuid := gen_random_uuid(); ow uuid := gen_random_uuid(); rg uuid := gen_random_uuid(); r jsonb; i int; v_code text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (du,du::text||'@example.invalid'),(ad,ad::text||'@example.invalid'),(ow,ow::text||'@example.invalid');
  UPDATE public.users SET role='admin' WHERE id=ad;
  UPDATE public.users SET role='owner' WHERE id=ow;
  -- is_admin (_is_active_admin_uid) needs a real active admin_management
  -- row; the role flag alone is not enough (same fixture family as 572+).
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true);
  -- Second gate _admin_write_scope (356/361): a region-less admin gets
  -- nothing, and a driver with no region preference maps to the shared CI
  -- DB root region. Give the driver a region and assign the admin to it
  -- (same wiring family as 408).
  -- 971: the row is 'verified', not 'manual', because admin_create_settlement_code
  -- reads the AUTHORITY helper and a 'manual' row is the captain's own choice,
  -- which no longer decides which admin may act on his money. The product path
  -- that writes 'verified' is admin_assign_region_by_id (baseline:3837).
  INSERT INTO public.regions(id,code,type,name_ar,name_en) VALUES (rg,'ZZ570','city','570','zz570');
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES (ad,rg,'self');
  INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES (du,rg,'verified');
  INSERT INTO public.drivers(id,user_id,full_name) VALUES (dr,du,'f570');
  INSERT INTO public.driver_obligations(id,driver_id,amount,owed_to,status,due_at) VALUES (ob,dr,10,'platform','open',now()+interval '1 day');

  -- admin issues a code
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',ad,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  r := public.admin_create_settlement_code(ob);
  ASSERT (r->>'ok')::boolean, format('570: code issue %s', r);
  v_code := r->>'code';
  RESET ROLE;

  -- driver: 5 wrong guesses lock; 6th with the RIGHT code is LOCKED
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  FOR i IN 1..5 LOOP
    r := public.driver_confirm_settlement(ob, CASE WHEN v_code = '9999' THEN '0000' ELSE '9999' END);
    ASSERT r->>'code' = 'INVALID_CODE', format('570: wrong %s: %s', i, r);
  END LOOP;
  r := public.driver_confirm_settlement(ob, v_code);
  ASSERT r->>'code' = 'LOCKED', format('570: expected LOCKED got %s', r);
  RESET ROLE;
  ASSERT (SELECT status FROM public.driver_obligations WHERE id=ob) = 'open', '570: settled while locked';
  ASSERT (SELECT settlement_attempts FROM public.driver_obligations WHERE id=ob) = 5, '570: attempts';

  -- lock expiry: right code works again
  UPDATE public.driver_obligations SET settlement_locked_until = now() - interval '1 second' WHERE id=ob;
  SET LOCAL ROLE authenticated;
  r := public.driver_confirm_settlement(ob, v_code);
  ASSERT (r->>'ok')::boolean, format('570: confirm after expiry %s', r);
  RESET ROLE;
  ASSERT (SELECT status FROM public.driver_obligations WHERE id=ob) = 'settled', '570: not settled';

  -- admin re-issue resets counter and lock
  UPDATE public.driver_obligations SET status='open', settlement_attempts=5, settlement_locked_until=now()+interval '5 minutes' WHERE id=ob;
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',ad,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  r := public.admin_create_settlement_code(ob);
  RESET ROLE;
  ASSERT (SELECT settlement_attempts FROM public.driver_obligations WHERE id=ob) = 0
     AND (SELECT settlement_locked_until FROM public.driver_obligations WHERE id=ob) IS NULL, '570: admin reissue did not reset';
END $$;
ROLLBACK;
