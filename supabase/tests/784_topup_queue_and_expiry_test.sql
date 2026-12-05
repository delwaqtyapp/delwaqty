-- pgTAP for migration 784: the owner queue says who is asking, the customer can
-- withdraw a pending request, and an unreviewed request expires. Everything
-- rolls back.
BEGIN;
SELECT plan(6);

SELECT lives_ok($setup$
DO $do$
DECLARE ow uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  mu uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();
  rc uuid := gen_random_uuid(); rm uuid := gen_random_uuid();
  rd uuid := gen_random_uuid(); rold uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,cu,mu,du]) z;
  -- The auth.users insert above already created these rows through
  -- handle_new_user(), with full_name 'User' and no phone (475). DO NOTHING
  -- would keep those values and the queue assertions would fail on a queue
  -- that works, so the fixture writes what it needs.
  --
  -- Phones are derived from each fixture id, not typed in: translate() maps
  -- the first eight hex characters of the uuid one-for-one onto digits, so two
  -- distinct ids cannot produce the same phone, and a case added later gets
  -- its own numbers without anyone choosing them. Hard-coded numbers collide
  -- the moment someone copies this block.
  INSERT INTO public.users(id,email,full_name,phone,role)
  SELECT n.z, n.z::text||'@example.invalid', n.full_name,
         '+2010' || translate(substr(replace(n.z::text,'-',''),1,8),'abcdef','012345'),
         n.rl
    FROM (VALUES
           (ow,'784 Owner','owner'),
           (cu,'784 Customer','customer'),
           (mu,'784 Merchant','customer'),
           (du,'784 Captain','customer')
         ) AS n(z, full_name, rl)
  ON CONFLICT (id) DO UPDATE SET full_name = EXCLUDED.full_name,
                                 phone = EXCLUDED.phone,
                                 role = EXCLUDED.role;
  IF (SELECT count(DISTINCT phone) FROM public.users
       WHERE id IN (ow,cu,mu,du)) <> 4 THEN
    RAISE EXCEPTION '784 fixture: two fixture users share a phone number';
  END IF;
  UPDATE public.users SET role='owner' WHERE id=ow;
  INSERT INTO public.merchants(id,owner_user_id,name,type,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m1,mu,'784 shop','grocery','active',true,0,0,15);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (d1,du,'784 captain',true,true,'verified');
  INSERT INTO public.topup_requests(id,account_id,amount,currency,payment_method,transfer_reference,status,created_at)
  VALUES (rc, cu, 100, 'EGP', 'instapay', 'TRX-784-C', 'pending', now()),
         (rm, mu, 200, 'EGP', 'instapay', 'TRX-784-M', 'pending', now()),
         (rd, du, 300, 'EGP', 'instapay', 'TRX-784-D', 'pending', now()),
         (rold, cu, 400, 'EGP', 'instapay', 'TRX-784-OLD', 'pending', now() - interval '13 days');
  CREATE TEMP TABLE _784_fx (k text PRIMARY KEY, v uuid);
  INSERT INTO _784_fx VALUES ('ow',ow),('cu',cu),('mu',mu),('du',du),('m1',m1),('d1',d1),
                             ('rc',rc),('rm',rm),('rd',rd),('rold',rold);
END $do$;
$setup$, '784 SETUP');

SELECT lives_ok($t1$
DO $do$
DECLARE ow uuid := (SELECT v FROM _784_fx WHERE k='ow'); rc uuid := (SELECT v FROM _784_fx WHERE k='rc');
  rm uuid := (SELECT v FROM _784_fx WHERE k='rm'); rd uuid := (SELECT v FROM _784_fx WHERE k='rd');
  v jsonb; r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.list_all_topup_requests('pending');
  PERFORM set_config('role','none',true);
  SELECT e INTO r FROM jsonb_array_elements(v->'requests') e WHERE e->>'id' = rc::text;
  IF r->>'account_name' IS DISTINCT FROM '784 Customer' OR COALESCE(r->>'account_phone','') = '' THEN
    RAISE EXCEPTION '784: the customer row has no name or phone: %', r;
  END IF;
  IF r->>'requester_kind' IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION '784: the customer row says %', r->>'requester_kind';
  END IF;
  SELECT e INTO r FROM jsonb_array_elements(v->'requests') e WHERE e->>'id' = rm::text;
  IF r->>'requester_kind' IS DISTINCT FROM 'merchant' THEN
    RAISE EXCEPTION '784: the merchant row says %', r->>'requester_kind';
  END IF;
  SELECT e INTO r FROM jsonb_array_elements(v->'requests') e WHERE e->>'id' = rd::text;
  IF r->>'requester_kind' IS DISTINCT FROM 'captain' THEN
    RAISE EXCEPTION '784: the captain row says %', r->>'requester_kind';
  END IF;
END $do$;
$t1$, '784 the owner queue carries the holder name, phone and requester kind');

SELECT lives_ok($t2$
DO $do$
DECLARE ow uuid := (SELECT v FROM _784_fx WHERE k='ow'); rc uuid := (SELECT v FROM _784_fx WHERE k='rc');
  rold uuid := (SELECT v FROM _784_fx WHERE k='rold'); v jsonb; r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.list_all_topup_requests('pending');
  PERFORM set_config('role','none',true);
  SELECT e INTO r FROM jsonb_array_elements(v->'requests') e WHERE e->>'id' = rold::text;
  IF (r->>'expires_soon')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '784: a 13-day-old request on a 14-day window is not marked expires_soon: %', r;
  END IF;
  IF r->>'expires_at' IS NULL THEN
    RAISE EXCEPTION '784: the queue row has no expires_at';
  END IF;
  SELECT e INTO r FROM jsonb_array_elements(v->'requests') e WHERE e->>'id' = rc::text;
  IF (r->>'expires_soon')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION '784: a fresh request is marked expires_soon: %', r;
  END IF;
END $do$;
$t2$, '784 the queue marks a request that is about to expire');

SELECT lives_ok($t3$
DO $do$
DECLARE cu uuid := (SELECT v FROM _784_fx WHERE k='cu'); rc uuid := (SELECT v FROM _784_fx WHERE k='rc');
  v jsonb; st text; v_n int;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.cancel_my_topup_request(rc, 'sent it twice');
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '784: the customer could not cancel a pending request: %', v::text;
  END IF;
  SELECT status INTO st FROM public.topup_requests WHERE id = rc;
  IF st <> 'cancelled' THEN
    RAISE EXCEPTION '784: the request is %, expected cancelled', st;
  END IF;
  IF (SELECT rejection_reason LIKE '%sent it twice%' FROM public.topup_requests WHERE id = rc) IS NOT TRUE THEN
    RAISE EXCEPTION '784: the reason was not recorded';
  END IF;
  SELECT count(*) INTO v_n FROM public.notifications WHERE user_id = cu AND type = 'topup_cancelled';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '784: the customer got % cancellation notifications, expected 1', v_n;
  END IF;
END $do$;
$t3$, '784 a customer cancels their own pending request and only they are told');

SELECT lives_ok($t4$
DO $do$
DECLARE mu uuid := (SELECT v FROM _784_fx WHERE k='mu'); rm uuid := (SELECT v FROM _784_fx WHERE k='rm');
        cu uuid := (SELECT v FROM _784_fx WHERE k='cu');
  v jsonb; st text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.cancel_my_topup_request(rm, 'not mine to cancel');
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION '784: a request was cancelled by the wrong account: %', v::text;
  END IF;
  SELECT status INTO st FROM public.topup_requests WHERE id = rm;
  IF st <> 'pending' THEN
    RAISE EXCEPTION '784: a refused cancellation changed the status to %', st;
  END IF;
  UPDATE public.topup_requests SET status = 'approved' WHERE id = rm;
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.cancel_my_topup_request(rm, 'too late');
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'NOT_PENDING' THEN
    RAISE EXCEPTION '784: an approved request was cancellable: %', v::text;
  END IF;
END $do$;
$t4$, '784 a request can only be withdrawn by its owner while it is pending');

SELECT lives_ok($t5$
DO $do$
DECLARE ow uuid := (SELECT v FROM _784_fx WHERE k='ow'); rd uuid := (SELECT v FROM _784_fx WHERE k='rd');
  v jsonb; st text; v_n int;
BEGIN
  UPDATE public.topup_requests SET created_at = now() - interval '20 days' WHERE id = rd;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.expire_stale_topup_requests();
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '784: the sweep refused the owner: %', v::text;
  END IF;
  IF (v->>'expired')::int IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION '784: the sweep expired % requests, expected 1', v->>'expired';
  END IF;
  SELECT status INTO st FROM public.topup_requests WHERE id = rd;
  IF st <> 'expired' THEN
    RAISE EXCEPTION '784: the stale request is %, expected expired', st;
  END IF;
  SELECT count(*) INTO v_n FROM public.notifications
   WHERE user_id = (SELECT account_id FROM public.topup_requests WHERE id = rd) AND type = 'topup_expired';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '784: the customer got % expiry notifications, expected 1', v_n;
  END IF;
END $do$;
$t5$, '784 a pending request past the window expires and the customer is told');

SELECT * FROM finish();
ROLLBACK;
