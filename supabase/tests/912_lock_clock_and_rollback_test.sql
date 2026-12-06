-- 912: the grace clock and the rollback must respect the same invariant as the
-- lock state - a refusal fee is not commission debt, so it can neither start the
-- clock that decides when a shop stops selling nor lock it.
--
-- Why this file exists, separately from 912_refusal_debt_and_reversal_test.sql:
-- that file proves the refusal path end to end, and it stayed green while the
-- clock path was wrong. The bug was not in the refusal, it was in the arithmetic
-- that reads the wallet balance: 533 starts the grace clock when the balance
-- goes negative, and the balance included fees the rule says must not count. A
-- shop charged one fee began a grace episode for money it did not owe on
-- commission, and when real commission debt arrived later the grace was already
-- spent, so the first lock landed immediately.
--
-- What this proves:
--   1. a refusal fee leaves the shop in 'open', with no grace clock started;
--   2. commission debt does start the clock, and the debt it reports excludes
--      the fee that is already on the balance;
--   3. the rollback arithmetic - delete the refusal rows, rebuild the balance
--      from what remains - leaves a shop that was only ever charged a fee with a
--      zero balance, no grace clock and no lock.
--
-- What it does NOT prove: that the rollback FILE runs. No test in this repo
-- executes a rollback; the arithmetic is reproduced here in the same statements
-- the rollback uses, and the file itself is checked by the parsers only.

BEGIN;
SELECT plan(14);

CREATE TEMP TABLE _t912b (owner uuid, m_fee uuid, m_both uuid);
GRANT SELECT ON _t912b TO anon, authenticated;

SELECT lives_ok($f$
DO $fx$
DECLARE
  o uuid := gen_random_uuid();
  mf uuid := gen_random_uuid();
  mb uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.users(id, email, full_name, role)
  VALUES (o, o::text || '@example.invalid', 'Wallet Owner', 'merchant')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  VALUES (mf, o, 'Fee Only Shop', 15, 0, 'active', true),
         (mb, o, 'Fee And Commission Shop', 15, 0, 'active', true);

  INSERT INTO _t912b VALUES (o, mf, mb);
END
$fx$;
$f$, 'fixtures: one merchant who is only ever charged a fee, one who is also charged commission');

-- ── 1. a refusal fee does not start the grace clock ───────────────────────
SELECT lives_ok($f$
  SELECT public._mwallet_post((SELECT m_fee FROM _t912b), 'refusal_delivery_fee',
                              -15, gen_random_uuid(), 'refusal fee, test', NULL);
$f$, 'a refusal fee posts to the merchant wallet');

SELECT is((SELECT a.balance FROM public.merchant_commission_accounts a
            WHERE a.merchant_id = (SELECT m_fee FROM _t912b)),
          -15::numeric, 'the balance carries the fee');

SELECT is((SELECT a.grace_started_at IS NULL FROM public.merchant_commission_accounts a
            WHERE a.merchant_id = (SELECT m_fee FROM _t912b)),
          true, 'a refusal fee does not start the commission grace clock');

SELECT is((public._merchant_lock_state((SELECT m_fee FROM _t912b)))->>'state',
          'open', 'the shop with only a refusal fee is open, not in grace');

SELECT is((public._merchant_lock_state((SELECT m_fee FROM _t912b))->>'debt')::numeric,
          0::numeric, 'the debt that drives the lock is zero');

SELECT is((public._merchant_lock_state((SELECT m_fee FROM _t912b))->>'refusal_fee_debt')::numeric,
          15::numeric, 'the fee is reported separately, so it is not lost either');

-- ── 2. commission debt does start the clock, and the fee stays out of it ──
SELECT lives_ok($f$
  SELECT public._mwallet_post((SELECT m_both FROM _t912b), 'refusal_delivery_fee',
                              -15, gen_random_uuid(), 'refusal fee, test', NULL);
  SELECT public._mwallet_post((SELECT m_both FROM _t912b), 'commission',
                              -5, gen_random_uuid(), 'commission, test', NULL);
$f$, 'the second shop is charged a fee and then commission');

SELECT is((SELECT a.grace_started_at IS NOT NULL FROM public.merchant_commission_accounts a
            WHERE a.merchant_id = (SELECT m_both FROM _t912b)),
          true, 'commission debt starts the grace clock');

SELECT is((public._merchant_lock_state((SELECT m_both FROM _t912b))->>'debt')::numeric,
          5::numeric, 'the debt that drives the lock is the commission, not the balance of 20');

-- ── 3. the rollback arithmetic leaves no lock behind a removed fee ────────
SELECT lives_ok($f$
DO $rb$
DECLARE
  v_buf numeric;
BEGIN
  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  -- The same two statements the rollback runs per merchant: drop the refusal
  -- rows, then rebuild the balance from the rows that remain.
  DELETE FROM public.merchant_commission_ledger
   WHERE merchant_id IN (SELECT m_fee FROM _t912b UNION SELECT m_both FROM _t912b)
     AND kind IN ('refusal_delivery_fee', 'refusal_delivery_fee_reversal');
  UPDATE public.merchant_commission_accounts a
     SET balance = COALESCE((SELECT SUM(l.amount) FROM public.merchant_commission_ledger l
                              WHERE l.merchant_id = a.merchant_id), 0),
         grace_started_at = CASE
           WHEN COALESCE((SELECT SUM(l.amount) FROM public.merchant_commission_ledger l
                           WHERE l.merchant_id = a.merchant_id), 0) < 0
             THEN COALESCE(a.grace_started_at, now())
           ELSE NULL END,
         locked_at = NULL,
         override_until = NULL,
         updated_at = now()
   WHERE a.merchant_id IN (SELECT m_fee FROM _t912b UNION SELECT m_both FROM _t912b);
END
$rb$;
$f$, 'the rollback arithmetic rebuilds both balances after removing the fee rows');

SELECT is((SELECT a.balance FROM public.merchant_commission_accounts a
            WHERE a.merchant_id = (SELECT m_fee FROM _t912b)),
          0::numeric, 'the fee-only shop is back to zero, not to minus fifteen');

SELECT is((public._merchant_lock_state((SELECT m_fee FROM _t912b)))->>'state',
          'open', 'the fee-only shop is not lockable after the rebuild');

SELECT is((public._merchant_lock_state((SELECT m_both FROM _t912b))->>'debt')::numeric,
          5::numeric, 'the shop with real commission debt keeps exactly that debt');

SELECT * FROM finish();
ROLLBACK;
