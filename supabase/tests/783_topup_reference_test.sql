-- pgTAP for migration 783: one bank transfer funds one top-up, and the ledger
-- row carries the account. Synthetic fixtures only, everything rolls back.
BEGIN;
SELECT plan(8);

SELECT lives_ok($setup$
DO $do$
DECLARE cu uuid := gen_random_uuid(); ow uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[cu,ow]) z;
  INSERT INTO public.users(id,email,full_name,role)
  SELECT z, z::text||'@example.invalid','783 fixture', CASE WHEN z = ow THEN 'owner' ELSE 'customer' END
    FROM unnest(ARRAY[cu,ow]) z ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  PERFORM public._ensure_wallet(cu);
  CREATE TEMP TABLE _783_fx (k text PRIMARY KEY, v uuid);
  INSERT INTO _783_fx VALUES ('cu',cu),('ow',ow);
END $do$;
$setup$, '783 SETUP');

-- t1: a first submission with a reference is accepted
SELECT lives_ok($t1$
DO $do$
DECLARE cu uuid := (SELECT v FROM _783_fx WHERE k='cu'); v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.create_topup_request(200, 'instapay', 'TRX-783-A', NULL, NULL, 'k-a1');
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '783: the first submission was refused: %', v::text;
  END IF;
END $do$;
$t1$, '783 the first submission with a transfer reference is accepted');

-- t2: the same reference with a different idempotency key is refused
SELECT lives_ok($t2$
DO $do$
DECLARE cu uuid := (SELECT v FROM _783_fx WHERE k='cu'); v jsonb; v_n int;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.create_topup_request(200, 'instapay', 'TRX-783-A', NULL, NULL, 'k-a2');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) OR v->>'code' IS DISTINCT FROM 'DUPLICATE_TRANSFER_REFERENCE' THEN
    RAISE EXCEPTION '783: a second submission of one reference was accepted: %', v::text;
  END IF;
  SELECT count(*) INTO v_n FROM public.topup_requests
   WHERE transfer_reference = 'TRX-783-A';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '783: the reference ended up on % requests, expected 1', v_n;
  END IF;
END $do$;
$t2$, '783 the same transfer reference cannot become a second request');

-- t3: approval credits once and stamps the ledger row with the account
SELECT lives_ok($t3$
DO $do$
DECLARE ow uuid := (SELECT v FROM _783_fx WHERE k='ow'); cu uuid := (SELECT v FROM _783_fx WHERE k='cu');
  rid uuid; v jsonb; v_bal numeric; v_uid uuid;
BEGIN
  SELECT id INTO rid FROM public.topup_requests WHERE transfer_reference = 'TRX-783-A';
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.approve_topup_request(rid);
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '783: the owner could not approve the first request: %', v::text;
  END IF;
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = cu;
  IF v_bal <> 200 THEN
    RAISE EXCEPTION '783: the wallet after one approval is %, expected 200', v_bal;
  END IF;
  SELECT user_id INTO v_uid FROM public.wallet_transactions
   WHERE reference_type = 'topup' AND reference_id = rid;
  IF v_uid IS DISTINCT FROM cu THEN
    RAISE EXCEPTION '783: the top-up ledger row has user_id % (expected the account)', v_uid;
  END IF;
END $do$;
$t3$, '783 approving a top-up credits once and the ledger row carries the account');

-- t4: a request that was already pending with the same reference cannot credit
SELECT lives_ok($t4$
DO $do$
DECLARE ow uuid := (SELECT v FROM _783_fx WHERE k='ow'); cu uuid := (SELECT v FROM _783_fx WHERE k='cu');
  rid2 uuid := gen_random_uuid(); v jsonb; v_bal numeric;
BEGIN
  -- pre-migration shape: inserted directly, so the submit check never saw it
  INSERT INTO public.topup_requests(id,account_id,amount,currency,payment_method,transfer_reference,status)
  VALUES (rid2, cu, 200, 'EGP', 'instapay', 'TRX-783-A', 'pending');
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.approve_topup_request(rid2);
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) OR v->>'code' IS DISTINCT FROM 'DUPLICATE_TRANSFER_REFERENCE' THEN
    RAISE EXCEPTION '783: a second request for one transfer was approved: %', v::text;
  END IF;
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = cu;
  IF v_bal <> 200 THEN
    RAISE EXCEPTION '783: the wallet moved to % on a refused approval', v_bal;
  END IF;
END $do$;
$t4$, '783 a request carrying an already-approved reference is refused at approval');

-- t5: a rejected request releases its reference
SELECT lives_ok($t5$
DO $do$
DECLARE cu uuid := (SELECT v FROM _783_fx WHERE k='cu'); v jsonb;
BEGIN
  -- a FRESH reference: TRX-783-A was approved in t3 and stays approved, so
  -- retrying it here would test the approved-reference rule, not the release.
  INSERT INTO public.topup_requests(account_id,amount,currency,payment_method,transfer_reference,status,rejection_reason)
  VALUES (cu, 200, 'EGP', 'instapay', 'TRX-783-C', 'rejected', 'mistyped');
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.create_topup_request(200, 'instapay', 'TRX-783-C', NULL, NULL, 'k-a3');
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '783: a reference released by a rejection was refused: %', v::text;
  END IF;
END $do$;
$t5$, '783 a rejected request releases its transfer reference');

-- t6: a different reference is unaffected (the control)
SELECT lives_ok($t6$
DO $do$
DECLARE cu uuid := (SELECT v FROM _783_fx WHERE k='cu'); v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.create_topup_request(50, 'instapay', 'TRX-783-B', NULL, NULL, 'k-b1');
  PERFORM set_config('role','none',true);
  IF NOT COALESCE((v->>'ok')::boolean,false) THEN
    RAISE EXCEPTION '783: a different reference was refused: %', v::text;
  END IF;
END $do$;
$t6$, '783 a different transfer reference is still accepted');

-- t7: the reference is compared normalised, so case and surrounding spaces
-- cannot turn one deposit into two
SELECT lives_ok($t7$
DO $do$
DECLARE cu uuid := (SELECT v FROM _783_fx WHERE k='cu'); v jsonb;
BEGIN
  INSERT INTO public.topup_requests(account_id,amount,currency,payment_method,transfer_reference,status)
  VALUES (cu, 75, 'EGP', 'instapay', '  TRX-783-D  ', 'pending');
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.create_topup_request(75, 'instapay', 'trx-783-d', NULL, NULL, 'k-d1');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) OR v->>'code' IS DISTINCT FROM 'DUPLICATE_TRANSFER_REFERENCE' THEN
    RAISE EXCEPTION '783: a padded, differently-cased copy of a pending reference was accepted: %', v::text;
  END IF;
END $do$;
$t7$, '783 a reference is compared normalised, so case and spaces do not make a second deposit');

SELECT * FROM finish();
ROLLBACK;
