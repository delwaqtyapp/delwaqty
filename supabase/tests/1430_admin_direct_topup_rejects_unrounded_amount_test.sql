-- Run after 410, 687, 971 and 1430. Fixtures roll back.
-- Fails on the pre-1430 body: 10.999 was accepted, stored as 11.00 in the
-- numeric(10,2) ledger columns, and audited/notified/replied as 10.999.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid();
  tg uuid := gen_random_uuid();
  v jsonb; n int; amt numeric; bal numeric; audit_amt numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,tg]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010005'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[ow,tg]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);

  -- unrounded amounts are refused INVALID_AMOUNT, nothing written
  FOREACH amt IN ARRAY ARRAY[10.999, 10.994, 0.005, 0.004]::numeric[] LOOP
    v := public.admin_direct_topup('customer', tg, amt, 'rounding fixture');
    IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN
      RAISE EXCEPTION 'unrounded % was not refused: %', amt, v;
    END IF;
  END LOOP;
  v := public.admin_direct_topup('customer', tg, 'NaN'::numeric, 'rounding fixture');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'NaN was not refused: %', v; END IF;
  v := public.admin_direct_topup('customer', tg, 'Infinity'::numeric, 'rounding fixture');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'Infinity was not refused: %', v; END IF;
  v := public.admin_direct_topup('customer', tg, '-Infinity'::numeric, 'rounding fixture');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION '-Infinity was not refused: %', v; END IF;

  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.wallet_transactions wt
    JOIN public.wallets w ON w.id = wt.wallet_id WHERE w.user_id = tg;
  IF n <> 0 THEN RAISE EXCEPTION 'refused amounts wrote % ledger rows', n; END IF;
  SELECT count(*) INTO n FROM public.audit_log
   WHERE action = 'ADMIN_DIRECT_TOPUP' AND after->>'account_id' = tg::text;
  IF n <> 0 THEN RAISE EXCEPTION 'refused amounts wrote % audit rows', n; END IF;
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = tg AND type = 'admin_topup';
  IF n <> 0 THEN RAISE EXCEPTION 'refused amounts wrote % notifications', n; END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = tg;
  IF bal IS NOT NULL AND bal <> 0 THEN RAISE EXCEPTION 'refused amounts moved the balance to %', bal; END IF;

  -- exact amount succeeds; stored ledger = audit = reply, to the piastre
  PERFORM set_config('role','authenticated',true);
  v := public.admin_direct_topup('customer', tg, 10.99, 'rounding fixture');
  IF NOT (v->>'ok')::boolean OR v->>'code' <> 'OK' THEN RAISE EXCEPTION 'exact 10.99 refused: %', v; END IF;
  IF (v->>'amount')::numeric <> 10.99 THEN RAISE EXCEPTION 'reply amount % is not 10.99', v->>'amount'; END IF;
  PERFORM set_config('role','none',true);
  SELECT wt.amount, wt.balance_after INTO amt, bal FROM public.wallet_transactions wt
    JOIN public.wallets w ON w.id = wt.wallet_id WHERE w.user_id = tg;
  IF amt <> 10.99 THEN RAISE EXCEPTION 'stored ledger amount % is not 10.99', amt; END IF;
  IF bal <> 10.99 THEN RAISE EXCEPTION 'stored balance_after % is not 10.99', bal; END IF;
  SELECT (after->>'amount')::numeric INTO audit_amt FROM public.audit_log
   WHERE action = 'ADMIN_DIRECT_TOPUP' AND after->>'account_id' = tg::text;
  IF audit_amt IS DISTINCT FROM amt THEN
    RAISE EXCEPTION 'audit amount % diverges from stored ledger amount %', audit_amt, amt;
  END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = tg;
  IF bal <> 10.99 THEN RAISE EXCEPTION 'wallet balance % is not 10.99', bal; END IF;
END $$;
ROLLBACK;
