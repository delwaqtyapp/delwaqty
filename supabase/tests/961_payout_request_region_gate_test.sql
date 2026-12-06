-- Run after 961 (and 610). Fixtures rolled back.
--   A. a merchant with no resolvable region cannot create a payout request;
--      the refusal names REGION_UNRESOLVED and no row is created.
--   B. a merchant whose owner resolves a region can.
--   C. a governorate-scoped admin (r1) is still REGION_FORBIDDEN for a
--      merchant in r2 and can review a merchant in r1; the owner reviews both.
--   D. unchanged: a no-JWT insert (back-office/fixture) is not gated, and 610
--      still answers REGION_UNKNOWN to a scoped admin for it.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;


-- Clear the session identity completely: no JWT claims at all.
CREATE FUNCTION pg_temp.no_user() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF auth.uid() IS NOT NULL THEN
    RAISE EXCEPTION 'harness: auth.uid() still set after no_user(): %', auth.uid();
  END IF;
END $f$;

-- Prove the context a case claims to run in: who auth.uid() is and which
-- database role is active. A case asserts nothing if this does not hold.
CREATE FUNCTION pg_temp.assert_ctx(u uuid, r text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF auth.uid() IS DISTINCT FROM u THEN
    RAISE EXCEPTION 'harness: auth.uid() is %, expected %', auth.uid(), u;
  END IF;
  IF current_user <> r THEN
    RAISE EXCEPTION 'harness: current_user is %, expected %', current_user, r;
  END IF;
END $f$;

DO $$
DECLARE
  o  uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();   -- admin, 'descendants' on r1, payout grant in r1
  mA uuid := gen_random_uuid();   -- merchant owner, NO region preference
  mB uuid := gen_random_uuid();   -- merchant owner, region r1
  mC uuid := gen_random_uuid();   -- merchant owner, region r2
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  merchA uuid := gen_random_uuid();
  merchB uuid := gen_random_uuid();
  merchC uuid := gen_random_uuid();
  reqD uuid := gen_random_uuid();
  jB jsonb; jC jsonb; j jsonb; n int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,'o961@example.invalid'),(a1,'a1-961@example.invalid'),
    (mA,'mA-961@example.invalid'),(mB,'mB-961@example.invalid'),(mC,'mC-961@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,a1,mA,mB,mC)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = a1;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES (a1,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T961-1','city','اختبار ١',NULL),(r2,'T961-2','city','اختبار ٢',NULL);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope,created_by) VALUES (a1,r1,'descendants',o);
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (a1,'FINANCIAL_SETTLEMENT_APPROVE',r1,o);
  INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES
    (mB,r1,'manual'),(mC,r2,'manual');
  INSERT INTO public.merchants(id,name,owner_user_id) VALUES
    (merchA,'M961 A',mA),(merchB,'M961 B',mB),(merchC,'M961 C',mC);
  INSERT INTO public.merchant_ledger(merchant_id,entry_type,amount,currency,description,created_by) VALUES
    (merchA,'credit',100,'EGP','fixture',o),(merchB,'credit',100,'EGP','fixture',o),
    (merchC,'credit',100,'EGP','fixture',o);

  -- A. no region: refused, reason named, nothing created
  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.as_user(mA);
  PERFORM pg_temp.assert_ctx(mA, 'authenticated');
  BEGIN
    PERFORM public.merchant_request_payout(10);
    RAISE EXCEPTION '961 A: request without a region succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF position('REGION_UNRESOLVED' in SQLERRM) = 0 THEN
      RAISE EXCEPTION '961 A: wrong refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  RESET ROLE;
  PERFORM pg_temp.no_user();
  PERFORM pg_temp.assert_ctx(NULL, current_user);
  IF current_user = 'authenticated' THEN RAISE EXCEPTION 'harness: role not reset'; END IF;
  SELECT count(*) INTO n FROM public.merchant_payout_requests WHERE merchant_id = merchA;
  IF n <> 0 THEN RAISE EXCEPTION '961 A: a refused request must leave no row, got %', n; END IF;

  -- B. resolved region: allowed (in r1 and in r2)
  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.as_user(mB);
  PERFORM pg_temp.assert_ctx(mB, 'authenticated');
  jB := public.merchant_request_payout(10);
  IF (jB->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '961 B: r1 merchant request failed: %', jB; END IF;
  PERFORM pg_temp.as_user(mC);
  PERFORM pg_temp.assert_ctx(mC, 'authenticated');
  jC := public.merchant_request_payout(10);
  IF (jC->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '961 B: r2 merchant request failed: %', jC; END IF;
  RESET ROLE;
  PERFORM pg_temp.no_user();
  PERFORM pg_temp.assert_ctx(NULL, current_user);
  IF current_user = 'authenticated' THEN RAISE EXCEPTION 'harness: role not reset'; END IF;

  -- C. scope unchanged
  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.as_user(a1);
  PERFORM pg_temp.assert_ctx(a1, 'authenticated');
  j := public.admin_review_payout((jC->>'id')::uuid, true, NULL);
  IF j->>'code' IS DISTINCT FROM 'REGION_FORBIDDEN' THEN
    RAISE EXCEPTION '961 C: scoped admin on an r2 merchant must be REGION_FORBIDDEN, got %', j;
  END IF;
  j := public.admin_review_payout((jB->>'id')::uuid, true, NULL);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '961 C: in-scope review must succeed, got %', j; END IF;
  PERFORM pg_temp.as_user(o);
  PERFORM pg_temp.assert_ctx(o, 'authenticated');
  j := public.admin_review_payout((jC->>'id')::uuid, true, NULL);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '961 C: owner review must succeed, got %', j; END IF;
  RESET ROLE;
  PERFORM pg_temp.no_user();
  PERFORM pg_temp.assert_ctx(NULL, current_user);
  IF current_user = 'authenticated' THEN RAISE EXCEPTION 'harness: role not reset'; END IF;
  SELECT count(*) INTO n FROM public.merchant_payout_requests
   WHERE id = (jC->>'id')::uuid AND status = 'approved';
  IF n <> 1 THEN RAISE EXCEPTION '961 C: owner approval must have landed'; END IF;

  -- D. no-JWT insert is not gated; 610 still refuses the scoped admin.
  -- First prove the carve-out is about the JWT and nothing else: the same
  -- insert, same merchant, same role (postgres), but WITH a JWT subject set,
  -- is refused by the gate. Then clear the identity and insert for real.
  PERFORM pg_temp.as_user(mA);
  PERFORM pg_temp.assert_ctx(mA, current_user);
  BEGIN
    INSERT INTO public.merchant_payout_requests(id,merchant_id,amount,currency,status,requested_by)
      VALUES (gen_random_uuid(),merchA,10,'EGP','pending',mA);
    RAISE EXCEPTION '961 D: insert with a JWT subject and no region was not refused';
  EXCEPTION WHEN OTHERS THEN
    IF position('REGION_UNRESOLVED' in SQLERRM) = 0 THEN
      RAISE EXCEPTION '961 D: wrong refusal for the with-JWT insert: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
  PERFORM pg_temp.no_user();
  PERFORM pg_temp.assert_ctx(NULL, current_user);
  INSERT INTO public.merchant_payout_requests(id,merchant_id,amount,currency,status,requested_by)
    VALUES (reqD,merchA,10,'EGP','pending',mA);
  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.as_user(a1);
  PERFORM pg_temp.assert_ctx(a1, 'authenticated');
  j := public.admin_review_payout(reqD, true, NULL);
  IF j->>'code' IS DISTINCT FROM 'REGION_UNKNOWN' THEN
    RAISE EXCEPTION '961 D: 610 fail-closed must be unchanged, got %', j;
  END IF;
  RESET ROLE;
  PERFORM pg_temp.no_user();
  PERFORM pg_temp.assert_ctx(NULL, current_user);
  IF current_user = 'authenticated' THEN RAISE EXCEPTION 'harness: role not reset'; END IF;

  -- B2. once the owner resolves a region, the same merchant can request
  INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES (mA,r1,'manual');
  DELETE FROM public.merchant_payout_requests WHERE id = reqD;
  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.as_user(mA);
  PERFORM pg_temp.assert_ctx(mA, 'authenticated');
  j := public.merchant_request_payout(10);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '961 B2: request after resolving region failed: %', j; END IF;
  RESET ROLE;
  PERFORM pg_temp.no_user();
  PERFORM pg_temp.assert_ctx(NULL, current_user);
  IF current_user = 'authenticated' THEN RAISE EXCEPTION 'harness: role not reset'; END IF;
END $$;
ROLLBACK;
