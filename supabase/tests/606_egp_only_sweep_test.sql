-- 606: EGP-only sweep — the last two 'SAR' currency defaults (wallets,
-- topup_requests) are now 'EGP', no 'SAR' row remains, the EGP CHECK exists
-- on both tables, and a 'SAR' insert is rejected. Fixtures roll back.
BEGIN;
DO $$
DECLARE
  u uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  w uuid;
  t uuid;
  v_cur text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (u,u::text||'@example.invalid'),(u2,u2::text||'@example.invalid');
  INSERT INTO public.users(id,email,role) VALUES (u,u::text||'@example.invalid','customer'),(u2,u2::text||'@example.invalid','customer')
    ON CONFLICT(id) DO NOTHING;

  -- defaults: omitting currency must book EGP
  INSERT INTO public.wallets (user_id, balance) VALUES (u, 0) RETURNING id, currency INTO w, v_cur;
  IF v_cur <> 'EGP' THEN RAISE EXCEPTION '606: wallets default currency is %', v_cur; END IF;
  INSERT INTO public.topup_requests (account_id, amount) VALUES (u, 100) RETURNING id, currency INTO t, v_cur;
  IF v_cur <> 'EGP' THEN RAISE EXCEPTION '606: topup_requests default currency is %', v_cur; END IF;

  -- no 'SAR' row may remain in either table
  IF EXISTS (SELECT 1 FROM public.wallets WHERE currency = 'SAR') THEN RAISE EXCEPTION '606: wallets still has SAR rows'; END IF;
  IF EXISTS (SELECT 1 FROM public.topup_requests WHERE currency = 'SAR') THEN RAISE EXCEPTION '606: topup_requests still has SAR rows'; END IF;

  -- the EGP CHECK exists on both tables
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.wallets'::regclass AND conname = 'wallets_currency_egp_check' AND contype = 'c') THEN
    RAISE EXCEPTION '606: wallets_currency_egp_check missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.topup_requests'::regclass AND conname = 'topup_requests_currency_egp_check' AND contype = 'c') THEN
    RAISE EXCEPTION '606: topup_requests_currency_egp_check missing';
  END IF;

  -- 'SAR' is rejected by the CHECK on both tables
  BEGIN
    INSERT INTO public.wallets (user_id, balance, currency) VALUES (u2, 0, 'SAR');
    RAISE EXCEPTION '606: wallets accepted SAR';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.topup_requests (account_id, amount, currency) VALUES (u2, 100, 'SAR');
    RAISE EXCEPTION '606: topup_requests accepted SAR';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END $$;
ROLLBACK;
