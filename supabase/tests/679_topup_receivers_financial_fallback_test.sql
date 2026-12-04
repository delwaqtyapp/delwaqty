-- 679: the top-up resolvers fall back to the live financial receiving
-- accounts when platform_receiving_accounts has no active row (R4-02).
BEGIN;
SELECT plan(10);

-- Fixture: one ordinary user with no region preference, so
-- resolve_receiver_for_account takes the platform branch; the tables are
-- cleared inside this transaction so other fixtures cannot pollute it.
DELETE FROM public.admin_receiving_wallets;
DELETE FROM public.platform_receiving_accounts;
DELETE FROM public.financial_receiving_accounts;

INSERT INTO auth.users (id, email, encrypted_password, email_confirmed_at)
VALUES ('47900444-1111-4444-8444-111111111679', 'r4-679@example.com', 'x',
        now());
INSERT INTO public.users (id, email, role, created_at, updated_at)
VALUES ('47900444-1111-4444-8444-111111111679', 'r4-679@example.com',
        'merchant', now(), now());
INSERT INTO public.financial_receiving_accounts
  (method, display_name, account_identifier, instructions, display_order,
   is_active)
VALUES
  ('instapay', 'InstaPay', '01000000679a', 'send to instapay', 1, true),
  ('vodafone_cash', 'Vodafone Cash', '01000000679b', 'send to wallet', 2,
   true);

SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub',
                  '47900444-1111-4444-8444-111111111679', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"47900444-1111-4444-8444-111111111679","role":"authenticated"}',
  true);

-- 1-2: fallback - both resolvers return the two financial accounts, mapped
-- to the platform shape, in display order.
SELECT is(
  (public.resolve_receiver_for_account() -> 'receivers') -> 0 ->> 'account_number',
  '01000000679a',
  '679: merchant/captain resolver falls back to the instapay financial account');
SELECT is(
  (public.resolve_receiver_for_account() -> 'receivers') -> 1 ->> 'method_type',
  'vodafone_cash',
  '679: merchant/captain resolver maps the second financial account');
SELECT is(
  (public.resolve_topup_receivers() -> 'receivers') -> 0 ->> 'wallet_number',
  '01000000679a',
  '679: customer wallet resolver falls back to the same account');

SELECT set_config('role', 'postgres', true);

-- 3-4: precedence - a platform row wins over the financial rows.
INSERT INTO public.platform_receiving_accounts
  (method_type, display_name, account_name, account_number, wallet_number,
   instructions, is_active)
VALUES ('instapay', 'Platform InstaPay', 'Delwaqty', '01000000679p',
        '01000000679p', 'platform row', true);

SELECT set_config('role', 'authenticated', true);
SELECT is(
  jsonb_array_length(public.resolve_receiver_for_account() -> 'receivers'),
  1,
  '679: a platform row replaces the financial fallback for merchants');
SELECT is(
  (public.resolve_topup_receivers() -> 'receivers') -> 0 ->> 'account_number',
  '01000000679p',
  '679: a platform row replaces the financial fallback for customers');

SELECT set_config('role', 'postgres', true);
DELETE FROM public.platform_receiving_accounts
 WHERE account_number = '01000000679p';

-- 5-6: inactive financial rows are excluded; the fallback returns when the
-- platform row is gone again.
INSERT INTO public.financial_receiving_accounts
  (method, display_name, account_identifier, instructions, display_order,
   is_active)
VALUES ('bank_transfer', 'Bank', '01000000679c', 'inactive row', 3, false);

SELECT set_config('role', 'authenticated', true);
SELECT is(
  jsonb_array_length(public.resolve_topup_receivers() -> 'receivers'),
  2,
  '679: inactive financial rows are excluded from the fallback');
SELECT is(
  (public.resolve_receiver_for_account() -> 'receivers') -> 1 ->> 'account_number',
  '01000000679b',
  '679: fallback returns after the platform row is removed');

SELECT set_config('role', 'postgres', true);

-- 7-8: the definitions carry the fallback, and the platform table is still read.
SELECT ok(
  position('financial_receiving_accounts' in
    pg_get_functiondef('public.resolve_receiver_for_account()'::regprocedure)) > 0,
  '679: resolve_receiver_for_account carries the financial fallback');
SELECT ok(
  position('financial_receiving_accounts' in
    pg_get_functiondef('public.resolve_topup_receivers()'::regprocedure)) > 0,
  '679: resolve_topup_receivers carries the financial fallback');

-- 9-10: authenticated can call both resolvers, anon cannot.
SELECT ok(
  has_function_privilege('authenticated',
    'public.resolve_receiver_for_account()', 'EXECUTE'),
  '679: authenticated can call resolve_receiver_for_account');
SELECT ok(
  NOT has_function_privilege('anon',
    'public.resolve_topup_receivers()', 'EXECUTE'),
  '679: anon cannot call resolve_topup_receivers');

SELECT * FROM finish();
ROLLBACK;
