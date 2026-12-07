-- Run after migration 1051. Every assertion is about the ACL, and the last two
-- call the functions as a client so the refusal is proven at the call, not only
-- in the catalogue.
--
-- Mutation, in words: grant EXECUTE back to authenticated (or to PUBLIC) and
-- assertions 3 to 6 fail, and the two throws_ok cases stop raising 42501. Drop
-- the service_role grant and assertions 7 and 8 fail. So the file cannot pass
-- with the revoke absent, and it cannot pass with the path closed to the server
-- as well.
BEGIN;

SELECT plan(12);

-- the objects exist: a rename would make every assertion below pass for the
-- wrong reason, so the names are asserted before the privileges are
SELECT ok(to_regprocedure('public.merchant_request_cash_payout(numeric,text,uuid)') IS NOT NULL,
  'merchant_request_cash_payout exists with the signature 749 gave it');
SELECT ok(to_regprocedure('public.owner_review_merchant_cash_payout(uuid,boolean,text)') IS NOT NULL,
  'owner_review_merchant_cash_payout exists with the signature 749 gave it');

-- no client role holds EXECUTE on either function
SELECT ok(NOT has_function_privilege('authenticated', 'public.merchant_request_cash_payout(numeric,text,uuid)', 'EXECUTE'),
  'authenticated cannot execute merchant_request_cash_payout');
SELECT ok(NOT has_function_privilege('anon', 'public.merchant_request_cash_payout(numeric,text,uuid)', 'EXECUTE'),
  'anon cannot execute merchant_request_cash_payout');
SELECT ok(NOT has_function_privilege('authenticated', 'public.owner_review_merchant_cash_payout(uuid,boolean,text)', 'EXECUTE'),
  'authenticated cannot execute owner_review_merchant_cash_payout');
SELECT ok(NOT has_function_privilege('anon', 'public.owner_review_merchant_cash_payout(uuid,boolean,text)', 'EXECUTE'),
  'anon cannot execute owner_review_merchant_cash_payout');

-- the server role keeps the path
SELECT ok(has_function_privilege('service_role', 'public.merchant_request_cash_payout(numeric,text,uuid)', 'EXECUTE'),
  'service_role can still execute merchant_request_cash_payout');
SELECT ok(has_function_privilege('service_role', 'public.owner_review_merchant_cash_payout(uuid,boolean,text)', 'EXECUTE'),
  'service_role can still execute owner_review_merchant_cash_payout');

-- the pre-image the rollback restores from is recorded, on both functions
SELECT ok(position('1051 acl pre-image: ' in COALESCE(obj_description('public.merchant_request_cash_payout(numeric,text,uuid)'::regprocedure,'pg_proc'),'')) > 0,
  'the pre-image ACL of merchant_request_cash_payout is recorded for the rollback');
SELECT ok(position('1051 acl pre-image: ' in COALESCE(obj_description('public.owner_review_merchant_cash_payout(uuid,boolean,text)'::regprocedure,'pg_proc'),'')) > 0,
  'the pre-image ACL of owner_review_merchant_cash_payout is recorded for the rollback');

-- and the refusal happens at the call, before any body runs
SELECT set_config('role', 'authenticated', true);

SELECT throws_ok($t$ SELECT public.merchant_request_cash_payout(10, 'CIB 1234', NULL) $t$,
  '42501', NULL, 'a signed-in merchant cannot request a cash payout from the client');

SELECT throws_ok($t$ SELECT public.owner_review_merchant_cash_payout(gen_random_uuid(), true, 'x') $t$,
  '42501', NULL, 'a signed-in user cannot approve one from the client either');

SELECT set_config('role', 'postgres', true);

SELECT * FROM finish();
ROLLBACK;
