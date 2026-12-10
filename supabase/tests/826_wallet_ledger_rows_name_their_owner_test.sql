-- 826: an approved top-up and an owner adjustment both write ledger rows that name the customer.
-- Run after 826. Fixtures roll back.
-- Verifies:
--   A. approve_topup_request's credit row carries user_id = the request's account;
--   B. wallet_adjust's adjustment row carries user_id = the adjusted account;
--   C. no row on that wallet names nobody, and the customer's own filtered read finds both rows.
-- The count on user_id is the discriminating assertion: the wallet-ownership SELECT policy can show
-- a row whose user_id is NULL, so a visibility-only check would pass without the fix.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid();
  cu uuid := gen_random_uuid();
  tr uuid := gen_random_uuid();
  w uuid;
  v jsonb;
  n integer;
  n_null integer;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[o,cu]) x;
  -- The signup trigger already created both public.users rows from the auth
  -- insert above; the fixture uses those rows rather than inserting a second
  -- copy of them, and only sets the role the approval path checks.
  UPDATE public.users SET role = 'owner', full_name = '826 owner' WHERE id = o;
  UPDATE public.users SET full_name = '826 customer' WHERE id = cu;
  INSERT INTO public.topup_requests(id, account_id, amount, currency, payment_method, status)
    VALUES (tr, cu, 100, 'EGP', 'bank_transfer', 'pending');

  -- ─── A. the owner approves the top-up ────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.approve_topup_request(tr);
  PERFORM set_config('role','none', true);
  ASSERT (v->>'ok')::boolean, '826: approve_topup_request failed: '||v::text;

  SELECT id INTO w FROM public.wallets WHERE user_id = cu;
  ASSERT w IS NOT NULL, '826: no wallet was created for the customer';
  SELECT count(*) INTO n FROM public.wallet_transactions
   WHERE wallet_id = w AND user_id = cu AND type = 'credit' AND amount = 100;
  ASSERT n = 1, '826: the top-up credit row does not name the customer ('||n||' of 1)';

  -- ─── B. the owner adjusts the same wallet ────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated', true);
  v := public.wallet_adjust(cu, 50, '826 test');
  PERFORM set_config('role','none', true);
  ASSERT (v->>'ok')::boolean, '826: wallet_adjust failed: '||v::text;
  SELECT count(*) INTO n FROM public.wallet_transactions
   WHERE wallet_id = w AND user_id = cu AND reference_type = 'admin_adjustment' AND amount = 50;
  ASSERT n = 1, '826: the adjustment row does not name the customer ('||n||' of 1)';

  -- ─── C. nothing on this wallet names nobody, and the customer sees both ──
  SELECT count(*) INTO n_null FROM public.wallet_transactions
   WHERE wallet_id = w AND user_id IS NULL;
  ASSERT n_null = 0, '826: '||n_null||' ledger row(s) on this wallet still name nobody';

  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated', true);
  SELECT count(*) INTO n FROM public.wallet_transactions WHERE user_id = cu;
  PERFORM set_config('role','none', true);
  ASSERT n = 2, '826: the customer sees '||n||' of 2 ledger rows in his own history';
END $$;
ROLLBACK;
