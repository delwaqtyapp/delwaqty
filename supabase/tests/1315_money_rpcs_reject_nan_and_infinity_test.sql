-- 1315: the three money RPCs refuse an amount that is not a positive finite number, and the two
-- columns refuse one even when the guard is bypassed.
--
-- THE HOLE THIS FILE PROVES. `numeric` has two values that are neither null nor <= 0: 'NaN'
-- sorts ABOVE every other value, so 'NaN' <= 0 is FALSE and 'NaN' > 0 is TRUE, and 'Infinity'
-- is > 0 by definition. Every guard in this chain compared against zero, so neither value could
-- ever make one fire. Measured on PG 17 rather than recalled.
--
-- Verifies:
--   A. create_topup_request refuses NaN, +Infinity and -Infinity with INVALID_AMOUNT;
--   B. it still refuses zero and still accepts 100. A guard that refuses everything passes every
--      negative case in this file, so the positive control is the assertion that makes the rest
--      mean something;
--   C. the topup_requests column refuses a NaN row with 23514 and an 'Infinity' row with 22003.
--      Those are different numbers because the column is numeric(12,2): the cast speaks before
--      the CHECK does, and an assertion that expected one SQLSTATE for both would be wrong about
--      one of them;
--   D. the wallet_funding_requests column refuses both with 23514, because that column is plain
--      numeric and the CHECK is what speaks;
--   E. approve_topup_request refuses a row that already carries NaN, with the wallet balance and
--      the wallet_transactions count unchanged;
--   F. approve_wallet_funding_request does the same on its own table.
--
-- THE CONSTRAINT IS DROPPED INSIDE THIS TRANSACTION for E and F, and the rollback at the end puts
-- it back. That is not a workaround, it is the case the guards exist for: after 1315 no NEW row
-- can carry NaN, and the rows that predate 1315 are exactly what the approve path has to survive.
-- A guard that only holds while the constraint is present is not a guard.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
SELECT plan(14);

DO $fx$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_user  uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (v_owner, 'zz-test-1315-owner@example.invalid'),
    (v_user,  'zz-test-1315-user@example.invalid');
  INSERT INTO public.users(id, email, role, account_status) VALUES
    (v_owner, 'zz-test-1315-owner@example.invalid', 'owner',    'active'),
    (v_user,  'zz-test-1315-user@example.invalid',  'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role, account_status = excluded.account_status;
  -- transaction-local, so they survive this block and vanish with the rollback at the end
  PERFORM set_config('zz.owner', v_owner::text, true);
  PERFORM set_config('zz.user',  v_user::text,  true);
  PERFORM set_config('request.jwt.claims',
                     json_build_object('sub', v_user::text, 'role', 'authenticated')::text, true);
END
$fx$;

-- A. the three values that the old guard could not see
SELECT is(public.create_topup_request('NaN'::numeric)->>'code',       'INVALID_AMOUNT', 'create_topup_request refuses NaN');
SELECT is(public.create_topup_request('Infinity'::numeric)->>'code',  'INVALID_AMOUNT', 'create_topup_request refuses +Infinity');
SELECT is(public.create_topup_request('-Infinity'::numeric)->>'code', 'INVALID_AMOUNT', 'create_topup_request refuses -Infinity');

-- B. the controls: zero was already refused, and a good amount still goes through
SELECT is(public.create_topup_request(0::numeric)->>'code',   'INVALID_AMOUNT', 'create_topup_request still refuses zero');
SELECT is(public.create_topup_request(100::numeric)->>'code', 'OK',             'create_topup_request still accepts a finite amount');

-- C. the topup_requests column: 23514 for NaN, 22003 for Infinity, and the difference is the type
SELECT throws_ok(
  format('INSERT INTO public.topup_requests(account_id, amount, currency) VALUES (%L, %L, %L)',
         current_setting('zz.user'), 'NaN', 'EGP'),
  '23514', NULL, 'the topup_requests column refuses a NaN row at the CHECK');
SELECT throws_ok(
  format('INSERT INTO public.topup_requests(account_id, amount, currency) VALUES (%L, %L, %L)',
         current_setting('zz.user'), 'Infinity', 'EGP'),
  '22003', NULL, 'the topup_requests column refuses Infinity at the cast, because it is numeric(12,2)');

-- D. the wallet_funding_requests column: both refused by the CHECK, because it is plain numeric
SELECT throws_ok(
  format('INSERT INTO public.wallet_funding_requests(user_id, amount, method, reference) VALUES (%L, %L, %L, %L)',
         current_setting('zz.user'), 'NaN', 'instapay', 'zz-1315'),
  '23514', NULL, 'the wallet_funding_requests column refuses a NaN row at the CHECK');
SELECT throws_ok(
  format('INSERT INTO public.wallet_funding_requests(user_id, amount, method, reference) VALUES (%L, %L, %L, %L)',
         current_setting('zz.user'), 'Infinity', 'instapay', 'zz-1315'),
  '23514', NULL, 'the wallet_funding_requests column refuses an Infinity row at the CHECK');

-- E. a row that already carries NaN, approved. The constraint comes off for the insert only.
DO $e$
DECLARE
  v_before_tx bigint;
  v_before_bal numeric;
  v_id uuid;
  v_res jsonb;
BEGIN
  ALTER TABLE public.topup_requests DROP CONSTRAINT topup_requests_amount_finite;
  INSERT INTO public.topup_requests(account_id, amount, currency, status)
    VALUES (current_setting('zz.user')::uuid, 'NaN'::numeric, 'EGP', 'pending')
    RETURNING id INTO v_id;
  SELECT count(*) INTO v_before_tx FROM public.wallet_transactions;
  SELECT coalesce(sum(balance), 0) INTO v_before_bal FROM public.wallets;

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', current_setting('zz.owner'), 'role', 'authenticated')::text, true);
  v_res := public.approve_topup_request(v_id);

  PERFORM set_config('zz.e_code', coalesce(v_res->>'code', '(no code)'), true);
  PERFORM set_config('zz.e_tx',   (SELECT count(*)::text FROM public.wallet_transactions), true);
  PERFORM set_config('zz.e_bal',  (SELECT coalesce(sum(balance), 0)::text FROM public.wallets), true);
  PERFORM set_config('zz.e_tx0',  v_before_tx::text, true);
  PERFORM set_config('zz.e_bal0', v_before_bal::text, true);
  PERFORM set_config('zz.e_status', (SELECT status FROM public.topup_requests WHERE id = v_id), true);
  ALTER TABLE public.topup_requests ADD CONSTRAINT topup_requests_amount_finite
    CHECK (amount > 0 AND amount < 'Infinity'::numeric) NOT VALID;
END
$e$;
SELECT is(current_setting('zz.e_code'), 'INVALID_AMOUNT', 'approve_topup_request refuses a request whose amount is NaN');
SELECT is(current_setting('zz.e_status'), 'pending', 'the NaN request is left pending rather than approved');
SELECT is(current_setting('zz.e_tx') || '/' || current_setting('zz.e_bal'),
          current_setting('zz.e_tx0') || '/' || current_setting('zz.e_bal0'),
          'no wallet transaction and no balance moved while refusing it');

-- F. the same on the funding-request table
DO $f$
DECLARE
  v_before_tx bigint;
  v_before_bal numeric;
  v_id uuid;
  v_res jsonb;
BEGIN
  ALTER TABLE public.wallet_funding_requests DROP CONSTRAINT wallet_funding_requests_amount_finite;
  INSERT INTO public.wallet_funding_requests(user_id, amount, method, reference, status)
    VALUES (current_setting('zz.user')::uuid, 'NaN'::numeric, 'instapay', 'zz-1315-nan', 'pending')
    RETURNING id INTO v_id;
  SELECT count(*) INTO v_before_tx FROM public.wallet_transactions;
  SELECT coalesce(sum(balance), 0) INTO v_before_bal FROM public.wallets;

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', current_setting('zz.owner'), 'role', 'authenticated')::text, true);
  v_res := public.approve_wallet_funding_request(v_id);

  PERFORM set_config('zz.f_code', coalesce(v_res->>'code', '(no code)'), true);
  PERFORM set_config('zz.f_tx',   (SELECT count(*)::text FROM public.wallet_transactions), true);
  PERFORM set_config('zz.f_bal',  (SELECT coalesce(sum(balance), 0)::text FROM public.wallets), true);
  PERFORM set_config('zz.f_tx0',  v_before_tx::text, true);
  PERFORM set_config('zz.f_bal0', v_before_bal::text, true);
  ALTER TABLE public.wallet_funding_requests ADD CONSTRAINT wallet_funding_requests_amount_finite
    CHECK (amount > 0 AND amount < 'Infinity'::numeric) NOT VALID;
END
$f$;
SELECT is(current_setting('zz.f_code'), 'INVALID_AMOUNT', 'approve_wallet_funding_request refuses a request whose amount is NaN');
SELECT is(current_setting('zz.f_tx') || '/' || current_setting('zz.f_bal'),
          current_setting('zz.f_tx0') || '/' || current_setting('zz.f_bal0'),
          'no wallet transaction and no balance moved while refusing it');

SELECT * FROM finish();
ROLLBACK;
