-- 1435_amount_scale_test.sql
--
-- TWO PROPERTIES, each with the control that makes it mean something:
--   * a figure with a third decimal is refused with INVALID_AMOUNT, and
--   * a figure with two decimals is NOT refused - because a guard that refuses everything passes the first
--     assertion and tells nobody anything.
--
-- Both assertions red on the pre-1435 bodies: create_topup_request stored 100.01 and answered ok, and
-- merchant_request_payout stored scale 4 in a bare numeric column. The typmod alone does not do this - a
-- cast to numeric(12,2) rounds silently - which is why the refusal is asserted by behaviour and the column
-- by type.
--
-- FIRST EXECUTION IS CI's pgTAP JOB: written 2026-12-27 in an environment with no database.
-- Agent: money-chain

BEGIN;
SELECT plan(6);

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

-- fixture: one merchant, which is the role create_topup_request's payer path and
-- merchant_request_payout's caller path both accept.
DO $fx$
DECLARE m uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, email) VALUES (m, 'zz1435.merchant@example.invalid');
  INSERT INTO public.users(id, email, role) SELECT id, email, 'merchant' FROM auth.users WHERE id = m
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  ASSERT (SELECT role FROM public.users WHERE id = m) = 'merchant',
    'fixture: the seeded role is not merchant, so both calls below would be refused before the amount guard';
  PERFORM set_config('zz1435.m', m::text, true);
  PERFORM pg_temp.as_user(m);
END $fx$;

-- 1-2: create_topup_request
SELECT is(public.create_topup_request(100.005) ->> 'code', 'INVALID_AMOUNT',
          'create_topup_request refuses a third decimal rather than storing 100.01 and reporting 100.005');
SELECT isnt(public.create_topup_request(100.00) ->> 'code', 'INVALID_AMOUNT',
          'create_topup_request still accepts two decimals - the control that a guard refusing everything cannot pass');

-- 3-4: merchant_request_payout
SELECT is(public.merchant_request_payout(10.0055) ->> 'code', 'INVALID_AMOUNT',
          'merchant_request_payout refuses a third decimal rather than storing scale 4 in a balance');
SELECT isnt(public.merchant_request_payout(10.00) ->> 'code', 'INVALID_AMOUNT',
          'merchant_request_payout still accepts two decimals - the same control');

-- 5-6: the columns cannot hold one either
SELECT is((SELECT format_type(atttypid, atttypmod) FROM pg_attribute
            WHERE attrelid = 'public.merchant_payout_requests'::regclass AND attname = 'amount'),
          'numeric(12,2)', 'merchant_payout_requests.amount is numeric(12,2)');
SELECT is((SELECT format_type(atttypid, atttypmod) FROM pg_attribute
            WHERE attrelid = 'public.merchant_ledger'::regclass AND attname = 'amount'),
          'numeric(12,2)', 'merchant_ledger.amount is numeric(12,2)');

SELECT * FROM finish();
ROLLBACK;
