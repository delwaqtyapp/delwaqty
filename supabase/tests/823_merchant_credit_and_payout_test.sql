-- 823: the merchant is credited on a non-cash order, once, and paying a payout moves the balance.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); mu uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  mid uuid := gen_random_uuid(); did uuid := gen_random_uuid();
  ord_wallet uuid := gen_random_uuid(); ord_direct uuid := gen_random_uuid();
  req uuid := gen_random_uuid();
  v_before numeric; v_after numeric; v jsonb; n int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o, o::text||'@example.invalid'), (mu, mu::text||'@example.invalid'), (du, du::text||'@example.invalid');
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='merchant' WHERE id=mu;
  UPDATE public.users SET role='driver' WHERE id=du;
  INSERT INTO public.merchants(id,owner_user_id,name,settlement_model) VALUES (mid,mu,'823 store','platform');
  INSERT INTO public.drivers(id,user_id,full_name) VALUES (did,du,'823 captain');
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_method,subtotal,delivery_fee,discount,total_amount,items)
  VALUES (ord_wallet,o,mid,did,'delivered','wallet',100,10,0,110,'[]'::jsonb),
         (ord_direct,o,mid,did,'delivered','wallet',100,10,0,110,'[]'::jsonb);

  PERFORM public._record_order_settlement(ord_wallet);
  SELECT count(*) INTO n FROM public.merchant_ledger WHERE order_id = ord_wallet AND entry_type = 'credit';
  IF n <> 1 THEN RAISE EXCEPTION '823: a non-cash platform-model order must credit the merchant once, found %', n; END IF;
  PERFORM public._record_order_settlement(ord_wallet);
  SELECT count(*) INTO n FROM public.merchant_ledger WHERE order_id = ord_wallet AND entry_type = 'credit';
  IF n <> 1 THEN RAISE EXCEPTION '823: a replay must not credit twice, found %', n; END IF;

  -- paying a payout debits the ledger
  SELECT COALESCE(sum(CASE WHEN entry_type='credit' THEN amount ELSE -amount END),0) INTO v_before
    FROM public.merchant_ledger WHERE merchant_id = mid;
  INSERT INTO public.merchant_payout_requests(id,merchant_id,amount,requested_by,status,reviewed_by,reviewed_at)
  VALUES (req,mid,40,mu,'approved',o,now());
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.owner_mark_merchant_payout_paid(req, 'BANK-TRF-823');
  PERFORM set_config('role','none', true);
  IF (v->>'status') IS DISTINCT FROM 'paid' THEN RAISE EXCEPTION '823: mark-paid did not pay, got %', v::text; END IF;
  SELECT COALESCE(sum(CASE WHEN entry_type='credit' THEN amount ELSE -amount END),0) INTO v_after
    FROM public.merchant_ledger WHERE merchant_id = mid;
  IF v_after <> v_before - 40 THEN
    RAISE EXCEPTION '823: paying must reduce the balance by 40: before %, after %', v_before, v_after;
  END IF;
  -- idempotent
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.owner_mark_merchant_payout_paid(req, 'BANK-TRF-823');
  PERFORM set_config('role','none', true);
  IF (v->>'already')::boolean IS NOT TRUE THEN RAISE EXCEPTION '823: a second mark-paid must be a no-op, got %', v::text; END IF;
  SELECT COALESCE(sum(CASE WHEN entry_type='credit' THEN amount ELSE -amount END),0) INTO v_after
    FROM public.merchant_ledger WHERE merchant_id = mid;
  IF v_after <> v_before - 40 THEN RAISE EXCEPTION '823: a repeat must not debit twice, balance %', v_after; END IF;

  -- the merchant hears about it, the admin does not
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = mu AND type = 'merchant_payout_paid';
  IF n <> 1 THEN RAISE EXCEPTION '823: the merchant must be notified once, found %', n; END IF;
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = o AND type = 'merchant_payout_paid';
  IF n <> 0 THEN RAISE EXCEPTION '823: the owner must not be the one notified, found %', n; END IF;

  RAISE NOTICE '823: credit, idempotence, debit and notification all hold';
END $$;
ROLLBACK;
