-- Run after migration 1051. Every assertion is about the ACL, and the last two
-- call the functions as a client so the refusal is proven at the call, not only
-- in the catalogue.
--
-- Mutation, in words: grant EXECUTE back to authenticated (or to PUBLIC) and
-- assertions 3 to 6 fail, or 7 and 8 for PUBLIC specifically, and the two throws_ok
-- cases stop raising 42501. Drop
-- the service_role grant and assertions 7 and 8 fail. So the file cannot pass
-- with the revoke absent, and it cannot pass with the path closed to the server
-- as well.
BEGIN;

SELECT plan(15);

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

-- PUBLIC explicitly, and separately from the named roles. has_function_privilege cannot ask
-- this question - PUBLIC is not a role name it accepts - so the ACL is read directly:
-- aclexplode reports PUBLIC as grantee 0, and a NULL proacl is the default, EXECUTE to
-- PUBLIC, which is why NULL fails here rather than passing as "nothing granted".
SELECT ok((SELECT p.proacl IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a
                               WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')
             FROM pg_proc p
            WHERE p.oid = 'public.merchant_request_cash_payout(numeric,text,uuid)'::regprocedure),
  'PUBLIC holds no EXECUTE on merchant_request_cash_payout: the grant that covers every unnamed role is revoked');
SELECT ok((SELECT p.proacl IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a
                               WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')
             FROM pg_proc p
            WHERE p.oid = 'public.owner_review_merchant_cash_payout(uuid,boolean,text)'::regprocedure),
  'PUBLIC holds no EXECUTE on owner_review_merchant_cash_payout either');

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

-- The record distinguishes a grant from a grant WITH GRANT OPTION. Without that bit
-- the rollback could restore the privilege and drop the delegation and still report
-- success, because both sides would say "holds EXECUTE".
SELECT ok(CASE WHEN position('1051 acl pre-image: ' in COALESCE(obj_description('public.merchant_request_cash_payout(numeric,text,uuid)'::regprocedure,'pg_proc'),'')) = 0 THEN false
               ELSE (replace(split_part(COALESCE(obj_description('public.merchant_request_cash_payout(numeric,text,uuid)'::regprocedure,'pg_proc'),''), E'\n', 1),
                             '1051 acl pre-image: ', '')::jsonb) ? 'service_role_grant_option' END,
  'the recorded pre-image carries the grant-option bit, not only the grant');

-- and the refusal happens at the call, before any body runs
SELECT set_config('role', 'authenticated', true);

SELECT throws_ok($t$ SELECT public.merchant_request_cash_payout(10, 'CIB 1234', NULL) $t$,
  '42501', NULL, 'a signed-in merchant cannot request a cash payout from the client');

SELECT throws_ok($t$ SELECT public.owner_review_merchant_cash_payout(gen_random_uuid(), true, 'x') $t$,
  '42501', NULL, 'a signed-in user cannot approve one from the client either');

SELECT set_config('role', 'postgres', true);

SELECT * FROM finish();
ROLLBACK;
