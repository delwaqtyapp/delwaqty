-- Run after migration 911. Everything is rolled back.
--
-- 911 closes three holes and normalises one column:
--   1. cash and other are not top-up methods (create_topup_request refuses them);
--   2. approve_topup_request refuses a request with no proof and no reference,
--      and refuses cash/other outright, including rows that predate the CHECK;
--   3. clients can no longer insert into topup_requests directly;
--   4. a blank platform_receiving_accounts number is NULL, so the owner's mask
--      shows the real account number instead of a bare '****';
--   5. both ends of the top-up flow read the customer wallet switch, so no
--      customer request is filed or credited while the wallet cannot spend.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

DO $$
DECLARE
  v_cust  uuid := gen_random_uuid();
  v_owner uuid := gen_random_uuid();
  v_id    uuid;
  v_id2   uuid;
  v_id3   uuid;
  v_j     jsonb;
  v_n     bigint;
  v_bal   numeric;
  v_acc   uuid;
  v_wallet text;
  v_account text;
  v_receivers jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (v_cust,  v_cust::text  || '@911.invalid'),
    (v_owner, v_owner::text || '@911.invalid');
  UPDATE public.users SET role = 'owner', user_type = 'admin' WHERE id = v_owner;
  UPDATE public.users SET role = 'customer' WHERE id = v_cust;

  -- ── T1 cash and other are refused at creation, and write no row ──────────
  PERFORM pg_temp.as_user(v_cust);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_j := public.create_topup_request(50, 'cash');
  ASSERT (v_j->>'ok')::boolean IS FALSE, '911 T1: a cash top-up was accepted';
  ASSERT v_j->>'code' = 'METHOD_NOT_A_TOPUP', format('911 T1: cash code is %s', v_j->>'code');
  v_j := public.create_topup_request(50, 'other');
  ASSERT (v_j->>'ok')::boolean IS FALSE, '911 T1: an other top-up was accepted';
  ASSERT v_j->>'code' = 'METHOD_NOT_A_TOPUP', format('911 T1: other code is %s', v_j->>'code');
  SELECT count(*) INTO v_n FROM public.topup_requests WHERE account_id = v_cust;
  ASSERT v_n = 0, format('911 T1: %s row(s) written for a refused method', v_n);

  -- ── T2 a client cannot file a request directly any more ──────────────────
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, status, payment_method)
    VALUES (v_cust, 500, 'pending', 'instapay');
    RAISE EXCEPTION '911 T2: a client could still insert a top-up request';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  -- ── T3 no proof and no reference: filed, then refused at approval ────────
  v_j := public.create_topup_request(50, 'instapay');
  ASSERT (v_j->>'ok')::boolean IS TRUE, format('911 T3: an instapay request was refused: %s', v_j);
  v_id := (v_j->>'id')::uuid;
  EXECUTE 'RESET ROLE';

  PERFORM pg_temp.as_user(v_owner);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_j := public.approve_topup_request(v_id);
  ASSERT (v_j->>'ok')::boolean IS FALSE, '911 T3: approval with no proof and no reference succeeded';
  ASSERT v_j->>'code' = 'NO_PROOF_NO_REFERENCE', format('911 T3: code is %s', v_j->>'code');

  -- Read the state outside the authenticated role. wallets carries only
  -- "Users can view own wallet" (auth.uid() = user_id), so a read made as the
  -- owner returns no row and a NULL balance, which is indistinguishable from a
  -- balance that never moved. The approval above ran as the owner; the reading
  -- below runs as the test's own role, where RLS does not hide the row.
  EXECUTE 'RESET ROLE';
  ASSERT (SELECT status FROM public.topup_requests WHERE id = v_id) = 'pending',
    '911 T3: status moved on a refusal';
  ASSERT NOT EXISTS (SELECT 1 FROM public.regional_collections WHERE topup_request_id = v_id),
    '911 T3: a collection row was written for a refused approval';
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = v_cust;
  ASSERT coalesce(v_bal, 0) = 0, format('911 T3: balance moved to %s', v_bal);

  -- ── T4 the same method with a reference still approves, and credits once ─
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp.as_user(v_cust);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_j := public.create_topup_request(75, 'instapay', 'TX-911-1');
  ASSERT (v_j->>'ok')::boolean IS TRUE, format('911 T4: request with a reference refused: %s', v_j);
  v_id2 := (v_j->>'id')::uuid;
  EXECUTE 'RESET ROLE';

  PERFORM pg_temp.as_user(v_owner);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_j := public.approve_topup_request(v_id2);
  ASSERT (v_j->>'ok')::boolean IS TRUE, format('911 T4: approval refused: %s', v_j);
  EXECUTE 'RESET ROLE';
  -- Same read outside the authenticated role as T3: as the owner, the customer's
  -- wallet row is invisible and the balance reads NULL rather than 75.
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = v_cust;
  ASSERT v_bal IS NOT NULL,
    '911 T4: no wallet row for the customer after an approval that returned ok';
  ASSERT v_bal = 75, format('911 T4: balance is %s, expected 75', v_bal);

  -- ── T5 a pending cash row that predates the CHECK is still unapprovable ──
  -- The constraint is dropped only to build the row a pre-911 database could
  -- hold. It is re-added exactly as 911 defines it before the approval attempt.
  ALTER TABLE public.topup_requests DROP CONSTRAINT topup_requests_pending_method_check;
  INSERT INTO public.topup_requests(account_id, amount, status, payment_method, transfer_reference)
  VALUES (v_cust, 100, 'pending', 'cash', 'TX-911-2')
  RETURNING id INTO v_id3;
  ALTER TABLE public.topup_requests
    ADD CONSTRAINT topup_requests_pending_method_check
    CHECK (status IS DISTINCT FROM 'pending'
           OR payment_method IS NULL
           OR payment_method NOT IN ('cash','other'))
    NOT VALID;

  PERFORM pg_temp.as_user(v_owner);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_j := public.approve_topup_request(v_id3);
  ASSERT (v_j->>'ok')::boolean IS FALSE, '911 T5: a legacy cash row was approved';
  ASSERT v_j->>'code' = 'METHOD_NOT_A_TOPUP', format('911 T5: code is %s', v_j->>'code');
  EXECUTE 'RESET ROLE';
  ASSERT (SELECT status FROM public.topup_requests WHERE id = v_id3) = 'pending',
    '911 T5: status moved on a refused approval';

  -- ── T6 the CHECK refuses a pending cash row from any writer ──────────────
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, status, payment_method)
    VALUES (v_cust, 10, 'pending', 'cash');
    RAISE EXCEPTION '911 T6: a pending cash row was inserted despite the CHECK';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- ── T7 a blank number is NULL, and the owner's mask is the real number ───
  PERFORM pg_temp.as_user(v_owner);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_acc := public.owner_create_receiving_account(
    'instapay', '911 test', '911 Name', '01000000123', '');
  SELECT wallet_number, account_number INTO v_wallet, v_account
    FROM public.platform_receiving_accounts WHERE id = v_acc;
  ASSERT v_wallet IS NULL, format('911 T7: a blank wallet_number was stored as %L', v_wallet);
  ASSERT v_account = '01000000123', format('911 T7: account_number is %L', v_account);

  v_receivers := public.resolve_topup_receivers();
  ASSERT (SELECT count(*) FROM jsonb_array_elements(v_receivers->'receivers') e
           WHERE e->>'account_number' = '****0123'
             AND (e->>'wallet_number') IS NULL) = 1,
    format('911 T7: the owner mask is not the account number: %s', v_receivers);
  EXECUTE 'RESET ROLE';

  BEGIN
    UPDATE public.platform_receiving_accounts SET wallet_number = ' ' WHERE id = v_acc;
    RAISE EXCEPTION '911 T7: a blank wallet_number was accepted by the CHECK';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  -- ── T8 a customer top-up is refused while the wallet cannot spend ────────
  -- The switch is platform_settings.feature_flags -> 'customer_wallet_payments',
  -- read through feature_enabled (absent means off). Off: a customer's request is
  -- refused at the door, because money must not enter a wallet with no spend path.
  PERFORM pg_temp.as_user(v_cust);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_j := public.create_topup_request(50, 'instapay', 'REF-911-T8');
  ASSERT (v_j->>'ok')::boolean IS FALSE, '911 T8: a customer top-up was filed while the wallet spend path is off';
  ASSERT v_j->>'code' = 'WALLET_SPEND_DISABLED', format('911 T8: code is %s', v_j->>'code');
  EXECUTE 'RESET ROLE';
  SELECT count(*) INTO v_n FROM public.topup_requests
   WHERE account_id = v_cust AND transfer_reference = 'REF-911-T8';
  ASSERT v_n = 0, format('911 T8: %s row(s) written for a refused request', v_n);

  -- ── T9 with the switch on the same request is filed ─────────────────────
  -- A switch, not a ban: the flow the owner designed still works when the wallet
  -- can spend.
  PERFORM pg_temp.as_user(v_owner);
  UPDATE public.platform_settings
     SET feature_flags = feature_flags || '{"customer_wallet_payments": true}'::jsonb
   WHERE id = 'default';
  PERFORM pg_temp.as_user(v_cust);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_j := public.create_topup_request(50, 'instapay', 'REF-911-T9');
  ASSERT (v_j->>'ok')::boolean IS TRUE, format('911 T9: the request was refused with the switch on: %s', v_j::text);
  v_id := (v_j->>'id')::uuid;
  EXECUTE 'RESET ROLE';

  -- ── T10 a request filed before the switch went off cannot land after ─────
  PERFORM pg_temp.as_user(v_owner);
  UPDATE public.platform_settings
     SET feature_flags = feature_flags || '{"customer_wallet_payments": false}'::jsonb
   WHERE id = 'default';
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_j := public.approve_topup_request(v_id);
  ASSERT (v_j->>'ok')::boolean IS FALSE, '911 T10: a request filed before the switch went off was credited after it';
  ASSERT v_j->>'code' = 'WALLET_SPEND_DISABLED', format('911 T10: code is %s', v_j->>'code');
  EXECUTE 'RESET ROLE';
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = v_cust;
  ASSERT v_bal IS NULL OR v_bal = 0, format('911 T10: the refused approval moved the balance to %s', v_bal);
  ASSERT (SELECT status FROM public.topup_requests WHERE id = v_id) = 'pending',
    '911 T10: status moved on a refused approval';

  -- ── T11 with the switch on the same request credits exactly once ─────────
  PERFORM pg_temp.as_user(v_owner);
  UPDATE public.platform_settings
     SET feature_flags = feature_flags || '{"customer_wallet_payments": true}'::jsonb
   WHERE id = 'default';
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_j := public.approve_topup_request(v_id);
  ASSERT (v_j->>'ok')::boolean IS TRUE, format('911 T11: the approval failed with the switch on: %s', v_j::text);
  EXECUTE 'RESET ROLE';
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = v_cust;
  ASSERT v_bal = 50, format('911 T11: balance is %s after one approved top-up', v_bal);
  ASSERT (SELECT status FROM public.topup_requests WHERE id = v_id) = 'approved',
    '911 T11: the approved request is not marked approved';

END $$;

ROLLBACK;
