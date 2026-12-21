-- 1401_order_refund_credited_counts_remainders_test.sql
--
-- One invariant, two halves. _order_refund_credited answers "how much has
-- this order been refunded". 1398 taught it the remainder identity for
-- credits that name the customer. 1401 teaches it the legacy shape beside
-- that: a remainder credit whose user_id is NULL (the shape _wallet_credit
-- wrote before 610 put the user on every row - five such credit rows are
-- live on production) still counts when the wallet it landed in is the
-- remainder customer's own, and never counts when the wallet is somebody
-- else's, and a credit naming a different user never counts either.
--
-- Red worlds, traced against the body 1398 leaves: on that body the
-- NULL-user own-wallet case reads 10.00 where 25.00 was credited, so the
-- oF assertion fails there; on the 1234 body every remainder case reads
-- short by exactly the remainder. The foreign-wallet and wrong-user cases
-- are the guards: an unguarded branch (the shape #1814's 1370 carried)
-- would count both and fail them.
-- Agent: money-chain

BEGIN;
SELECT plan(11);

CREATE TEMP TABLE _t1401 AS
SELECT gen_random_uuid() AS owner, gen_random_uuid() AS cust,
       gen_random_uuid() AS other, gen_random_uuid() AS merch,
       gen_random_uuid() AS drv,
       gen_random_uuid() AS oA, gen_random_uuid() AS oB, gen_random_uuid() AS oC,
       gen_random_uuid() AS oD, gen_random_uuid() AS oE, gen_random_uuid() AS oF,
       gen_random_uuid() AS oG, gen_random_uuid() AS oH,
       gen_random_uuid() AS rA, gen_random_uuid() AS rB, gen_random_uuid() AS rC,
       gen_random_uuid() AS rE, gen_random_uuid() AS rF, gen_random_uuid() AS rG,
       gen_random_uuid() AS rH, gen_random_uuid() AS rq;
GRANT SELECT ON _t1401 TO authenticated;

INSERT INTO auth.users (id, email)
SELECT g, g::text || '@example.invalid'
  FROM _t1401 t, unnest(ARRAY[t.owner, t.cust, t.other, t.merch, t.drv]) g
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.users (id, email, full_name, role)
SELECT t.owner, t.owner::text||'@example.invalid', '1401 owner', 'owner' FROM _t1401 t
UNION ALL SELECT t.cust,  t.cust::text||'@example.invalid',  '1401 customer', 'customer' FROM _t1401 t
UNION ALL SELECT t.other, t.other::text||'@example.invalid', '1401 other customer', 'customer' FROM _t1401 t
UNION ALL SELECT t.merch, t.merch::text||'@example.invalid', '1401 merchant', 'merchant' FROM _t1401 t
UNION ALL SELECT t.drv,   t.drv::text||'@example.invalid',   '1401 captain', 'driver' FROM _t1401 t
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;

INSERT INTO public.drivers (id, user_id, full_name)
SELECT t.drv, t.drv, '1401 captain' FROM _t1401 t;

INSERT INTO public.merchants (id, owner_user_id, name, delivery_fee, min_order, status, is_open)
SELECT t.merch, t.merch, '1401 shop', 15, 20, 'active', true FROM _t1401 t;

INSERT INTO public.wallets (user_id, balance)
SELECT t.cust, 0 FROM _t1401 t
UNION ALL SELECT t.other, 0 FROM _t1401 t;

INSERT INTO public.orders (id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, total_amount, payment_status)
SELECT t.oA, t.cust, t.merch, t.drv, 'delivering', 10, 15, 25, 'paid' FROM _t1401 t
UNION ALL SELECT t.oB, t.cust, t.merch, t.drv, 'delivering', 85, 15, 100, 'paid' FROM _t1401 t
UNION ALL SELECT t.oC, t.cust, t.merch, t.drv, 'delivering', 85, 15, 100, 'paid' FROM _t1401 t
UNION ALL SELECT t.oD, t.cust, t.merch, t.drv, 'delivering', 85, 15, 100, 'paid' FROM _t1401 t
UNION ALL SELECT t.oE, t.cust, t.merch, t.drv, 'delivered',  10, 15, 25, 'paid' FROM _t1401 t
UNION ALL SELECT t.oF, t.cust, t.merch, t.drv, 'delivering', 10, 15, 25, 'paid' FROM _t1401 t
UNION ALL SELECT t.oG, t.cust, t.merch, t.drv, 'delivering', 10, 15, 25, 'paid' FROM _t1401 t
UNION ALL SELECT t.oH, t.cust, t.merch, t.drv, 'delivering', 10, 15, 25, 'paid' FROM _t1401 t;

INSERT INTO public.refund_requests (id, order_id, user_id, amount, reason_code, status)
SELECT t.rq, t.oB, t.cust, 10, 'late', 'approved' FROM _t1401 t;

INSERT INTO public._1398_refusal_refund_remainders (id, order_id, user_id)
SELECT t.rA, t.oA, t.cust FROM _t1401 t
UNION ALL SELECT t.rB, t.oB, t.cust FROM _t1401 t
UNION ALL SELECT t.rC, t.oC, t.cust FROM _t1401 t
UNION ALL SELECT t.rE, t.oE, t.cust FROM _t1401 t
UNION ALL SELECT t.rF, t.oF, t.cust FROM _t1401 t
UNION ALL SELECT t.rG, t.oG, t.cust FROM _t1401 t
UNION ALL SELECT t.rH, t.oH, t.cust FROM _t1401 t;

SELECT set_config('delwaqty.wallet_credit_internal', 'on', true);
SELECT public._wallet_credit(t.cust, 10, 'canonical refund',  'refund',                    t.oA) FROM _t1401 t;
SELECT public._wallet_credit(t.cust, 15, 'refund remainder',  'refusal_refund_remainder',  t.rA) FROM _t1401 t;
SELECT public._wallet_credit(t.cust, 10, 'refund request',    'refund_request',            t.rq) FROM _t1401 t;
SELECT public._wallet_credit(t.cust, 15, 'refund remainder',  'refusal_refund_remainder',  t.rB) FROM _t1401 t;
SELECT public._wallet_credit(t.cust, 15, 'refund remainder',  'refusal_refund_remainder',  t.rC) FROM _t1401 t;
SELECT public._wallet_credit(t.cust,  5, 'canonical refund',  'refund',                    t.oD) FROM _t1401 t;
SELECT public._wallet_credit(t.cust, 10, 'canonical refund',  'refund',                    t.oE) FROM _t1401 t;
SELECT public._wallet_credit(t.cust, 15, 'refund remainder',  'refusal_refund_remainder',  t.rE) FROM _t1401 t;
SELECT public._wallet_credit(t.cust, 10, 'canonical refund',  'refund',                    t.oF) FROM _t1401 t;
SELECT public._wallet_credit(t.cust, 10, 'canonical refund',  'refund',                    t.oG) FROM _t1401 t;

-- The legacy shape, written the way the old writer left it: a credit row
-- whose user_id is NULL. oF's landed in the customer's own wallet, oG's in
-- a stranger's, and oH's names the stranger while sitting in the
-- customer's wallet.
INSERT INTO public.wallet_transactions (wallet_id, user_id, type, amount, balance_after, reference_type, reference_id, description)
SELECT w.id, NULL, 'credit', 15, 0, 'refusal_refund_remainder', t.rF, 'legacy remainder credit'
  FROM _t1401 t JOIN public.wallets w ON w.user_id = t.cust;
INSERT INTO public.wallet_transactions (wallet_id, user_id, type, amount, balance_after, reference_type, reference_id, description)
SELECT w.id, NULL, 'credit', 15, 0, 'refusal_refund_remainder', t.rG, 'legacy remainder credit in a foreign wallet'
  FROM _t1401 t JOIN public.wallets w ON w.user_id = t.other;
INSERT INTO public.wallet_transactions (wallet_id, user_id, type, amount, balance_after, reference_type, reference_id, description)
SELECT w.id, t.other, 'credit', 15, 0, 'refusal_refund_remainder', t.rH, 'remainder credit naming another user'
  FROM _t1401 t JOIN public.wallets w ON w.user_id = t.cust;

SELECT is(public._order_refund_credited((SELECT oA FROM _t1401)), 25::numeric,
  'a canonical refund plus its remainder is 25.00 refunded, not the 10.00 the first identity alone shows');
SELECT is(public._order_refund_credited((SELECT oF FROM _t1401)), 25::numeric,
  'a legacy remainder credit with no user on the row counts when the wallet is the customer''s own');
SELECT is(public._order_refund_credited((SELECT oG FROM _t1401)), 10::numeric,
  'the same legacy shape in a stranger''s wallet never counts');
SELECT is(public._order_refund_credited((SELECT oH FROM _t1401)), 0::numeric,
  'a remainder credit naming another user never counts, wherever it sits');
-- This holds for the right reason rather than by accident: the helper is one
-- sum(wt.amount) over an OR of the identities, so it adds the 'refund_request'
-- canonical credit and the remainder beside it. It does not short-circuit on
-- the first match, which is what would make this assertion pass while the
-- second identity went uncounted.
SELECT is(public._order_refund_credited((SELECT oB FROM _t1401)), 25::numeric,
  'the remainder counts whether the canonical credit was a refund or a refund request');
SELECT is(public._order_refund_credited((SELECT oC FROM _t1401)), 15::numeric,
  'a remainder with no canonical credit still counts, so the branch does not depend on the first identity');
SELECT is(public._order_refund_credited((SELECT oD FROM _t1401)), 5::numeric,
  'a plain refund still counts, and one order does not pick up another order''s credits');

-- The UNIQUE on _1398_refusal_refund_remainders.order_id is deliberate, not a
-- limit to work around: the remainder is one computed amount per order - what
-- the customer is owed beyond the base refund when the merchant is at fault -
-- determined by the order, credited once and credited whole. There is no
-- legitimate partial, so there is no legitimate top-up. A second remainder
-- would mean the first was wrong, and a wrong credit is a reversal and a new
-- decision rather than a second credit under the same identity. If a second
-- top-up ever becomes a supported path, it is a new identity, not a reuse of
-- this one. This assertion is the case where the ceiling is reached, so the
-- door owes nothing and must say so rather than raising.
SELECT is((public._merchant_fault_refund((SELECT oA FROM _t1401)) ->> 'refunded')::numeric, 0::numeric,
  '1398''s merchant-fault door answers "nothing owed" instead of raising on its own remainder');

SELECT set_config('request.jwt.claim.sub', (SELECT cust FROM _t1401)::text, true);
SELECT set_config('role', 'authenticated', true);
SELECT is(public.request_refund((SELECT oE FROM _t1401), 'late') ->> 'code', 'NOT_REFUNDABLE',
  'the customer cannot ask again for a remainder the order was already refunded');
SELECT set_config('role', 'postgres', true);

SELECT ok(NOT has_function_privilege('anon', 'public._order_refund_credited(uuid)', 'EXECUTE'),
  'anon cannot execute the refund helper');
SELECT is((SELECT count(*) FROM pg_proc WHERE proname = '_order_refund_credited'), 1::bigint,
  'one signature, the one every caller in the tree uses');

SELECT * FROM finish();
ROLLBACK;
