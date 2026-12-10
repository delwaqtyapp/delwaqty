-- 1045: compensations counts funded money only.
-- Run after migration 1045. Synthetic fixtures; everything rolls back.
--
-- The test for "funded" is the writer, not the name: _merchant_cash_credit inserts
-- the merchant_cash_ledger row and updates merchant_cash_balances; a bare INSERT
-- copies the balance into balance_after and moves nothing. merchant_borne_excess is
-- the second kind, so it must not reach owed_to_you or available.
BEGIN;
SELECT plan(8);

CREATE TEMP TABLE _t1045 (m1 uuid, m2 uuid);
GRANT SELECT ON _t1045 TO anon, authenticated;

SELECT lives_ok($t$
DO $f$
DECLARE
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
  u1 uuid := gen_random_uuid(); u2 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (u1, u1::text||'@example.invalid'), (u2, u2::text||'@example.invalid');
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (u1, u1::text||'@example.invalid', 'Funded Shop', 'merchant'),
    (u2, u2::text||'@example.invalid', 'Excess Only Shop', 'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open) VALUES
    (m1, u1, 'Funded Shop', 15, 20, 'active', true),
    (m2, u2, 'Excess Only Shop', 15, 20, 'active', true);
  INSERT INTO _t1045 VALUES (m1, m2);

  INSERT INTO public.merchant_wallet_settings(id, reconcile_from) VALUES (1, '2026-01-01T00:00:00+02:00')
    ON CONFLICT (id) DO UPDATE SET reconcile_from = '2026-01-01T00:00:00+02:00';

  -- m1: 100 earnings, and compensations of 50 funded (customer_refusal) then 20 paid
  -- out (payout, negative), plus 30 informational (merchant_borne_excess).
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
    VALUES (m1, 'credit', 100, 'EGP', 'order earnings', u1);
  INSERT INTO public.merchant_cash_balances(merchant_id, balance) VALUES (m1, 30);
  INSERT INTO public.merchant_cash_ledger(merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (m1, 'customer_refusal', NULL, 50, 50, 'customer refused the order', u1);
  INSERT INTO public.merchant_cash_ledger(merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (m1, 'payout', NULL, -20, 30, 'cash payout', u1);
  -- The informational row: written with a bare INSERT in 749, balance_after copied,
  -- merchant_cash_balances untouched - it is 30 here only because the funded rows
  -- left it at 30.
  INSERT INTO public.merchant_cash_ledger(merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (m1, 'merchant_borne_excess', NULL, 30, 30, 'merchant bore the excess', NULL);

  -- m2 holds only an informational row: nothing funded, nothing to take.
  INSERT INTO public.merchant_cash_balances(merchant_id, balance) VALUES (m2, 0);
  INSERT INTO public.merchant_cash_ledger(merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (m2, 'merchant_borne_excess', NULL, 30, 0, 'merchant bore the excess', NULL);
END
$f$;
$t$, 'fixtures: one shop with funded and informational compensation, one with informational only');

-- ── compensations counts the funded rows, and the payout still nets out ─────
SELECT is((SELECT compensations FROM public.account_wallet_balances
            WHERE account_type = 'merchant' AND account_id = (SELECT m1 FROM _t1045)),
          30::numeric,
  'compensations: funded 50 less the 20 already paid out, and the 30 informational row is out');
SELECT is((SELECT payouts FROM public.account_wallet_balances
            WHERE account_type = 'merchant' AND account_id = (SELECT m1 FROM _t1045)),
          20::numeric,
  'payouts: the payout figure is unchanged - it is its own sum over kind = payout');
SELECT is((SELECT owed_to_you FROM public.account_wallet_balances
            WHERE account_type = 'merchant' AND account_id = (SELECT m1 FROM _t1045)),
          130::numeric,
  'owed_to_you: 100 earnings + 30 funded compensation, not 160');
SELECT is((SELECT available FROM public.account_wallet_balances
            WHERE account_type = 'merchant' AND account_id = (SELECT m1 FROM _t1045)),
          130::numeric,
  'available: the number the payout cap reads is the funded one');

-- ── a shop whose only compensation is informational has nothing to take ─────
SELECT is((SELECT compensations FROM public.account_wallet_balances
            WHERE account_type = 'merchant' AND account_id = (SELECT m2 FROM _t1045)),
          0::numeric,
  'compensations: an informational row alone counts as zero');
SELECT is((SELECT available FROM public.account_wallet_balances
            WHERE account_type = 'merchant' AND account_id = (SELECT m2 FROM _t1045)),
          0::numeric,
  'available: and it offers nothing, so no payout can be requested against it');
SELECT is((SELECT dues_known FROM public.account_wallet_balances
            WHERE account_type = 'merchant' AND account_id = (SELECT m1 FROM _t1045)),
          true,
  'dues_known: no pending commission order, so the figure is a number and not unknown');

SELECT * FROM finish();
ROLLBACK;
