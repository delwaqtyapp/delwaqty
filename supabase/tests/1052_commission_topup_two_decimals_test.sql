-- Run after migration 1052. A merchant commission top-up carrying more than two
-- decimals is refused by name instead of rounded, and the two doors behave
-- differently on purpose: the RPC refuses the caller's value, the column type rounds
-- a direct insert, and the column says so.
--
-- What this file deliberately does NOT assert: that a direct insert of 10.005 raises
-- 23514. It cannot, and an earlier revision of this pair asserted it and would have
-- failed here. merchant_commission_topups.amount is numeric(12,2) (533:83), so
-- PostgreSQL rounds the value on the way in, before any constraint on the column is
-- evaluated. Measured on a local PostgreSQL 16 against that column: 10.005 stores as
-- 10.01 with no error, and no row in the table can ever have amount <> round(amount,2).
-- Assertion 12 below is the evidence that the column is still that type, because the
-- whole argument depends on it.
--
-- Mutation, in words, and what fails:
--   put 535's body back (drop the refusal, restore round(p_amount, 2)) -> 1, 2, 7, 13
--   move the amount refusal above the idempotency replay                 -> 7, 13
--   widen the column to bare numeric (the CHECK would then be possible)  -> 12
--   drop the column comment                                             -> 14
BEGIN;

SELECT plan(15);

-- the merchant the RPC resolves, and the identity it resolves it for
DO $fx$
DECLARE
  u uuid := '00000000-0000-4000-8000-0000000a1052';
  m uuid := '00000000-0000-4000-8000-0000000b1052';
BEGIN
  INSERT INTO auth.users (id, email) VALUES (u, '1052-topup@example.test')
    ON CONFLICT (id) DO NOTHING;
  -- the trigger makes the public.users row as 'customer'; the role is set
  -- explicitly because ON CONFLICT DO NOTHING never sets one
  UPDATE public.users SET role = 'merchant' WHERE id = u;
  INSERT INTO public.merchants (id, owner_user_id, name)
    VALUES (m, u, '1052 shop') ON CONFLICT (id) DO NOTHING;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
END
$fx$;

-- ─── the refusal ──────────────────────────────────────────────────────────
SELECT is(public.merchant_request_commission_topup(10.005, '1052 ref', NULL, '00000000-0000-4000-8000-0000000b1052', NULL) ->> 'code',
  'AMOUNT_NOT_TWO_DECIMALS',
  'a top-up of 10.005 is refused by name rather than rounded');

SELECT is(public.merchant_request_commission_topup(10.0055, '1052 ref', NULL, '00000000-0000-4000-8000-0000000b1052', NULL) ->> 'code',
  'AMOUNT_NOT_TWO_DECIMALS',
  'a top-up of 10.0055 is refused by name rather than rounded');

-- The code alone is not an answer. 1032 refuses the same figure from
-- merchant_request_payout with this code and a sentence, so the two must not differ in
-- whether the caller is told what is wrong.
SELECT is(public.merchant_request_commission_topup(10.005, '1052 ref', NULL, '00000000-0000-4000-8000-0000000b1052', NULL) ->> 'message',
  'Amounts are in piastres: the amount must have at most two decimal places.',
  'the refusal carries the sentence 1032 uses, not the code alone');

-- ─── what still passes ────────────────────────────────────────────────────
SELECT ok((public.merchant_request_commission_topup(10.00, '1052 ref', NULL, '00000000-0000-4000-8000-0000000b1052', NULL) ->> 'ok')::boolean,
  'a two-decimal top-up still succeeds');

SELECT is((SELECT amount FROM public.merchant_commission_topups
            WHERE merchant_id = '00000000-0000-4000-8000-0000000b1052'
            ORDER BY created_at DESC LIMIT 1),
  10.00::numeric, 'the stored amount is the amount asked for, to the piastre');

SELECT ok((public.merchant_request_commission_topup(10.5, '1052 ref', NULL, '00000000-0000-4000-8000-0000000b1052', NULL) ->> 'ok')::boolean,
  'a one-decimal top-up still succeeds');

-- ─── a replay of an accepted key answers with its row, not with a refusal ──
SELECT ok((public.merchant_request_commission_topup(10.00, '1052 replay', NULL, '00000000-0000-4000-8000-0000000b1052', 'k1052replay01') ->> 'ok')::boolean,
  'the first request under a key is accepted');

SELECT is(public.merchant_request_commission_topup(10.005, '1052 replay', NULL, '00000000-0000-4000-8000-0000000b1052', 'k1052replay01') ->> 'duplicate',
  'true',
  'a replay of that key carrying three decimals is answered as a duplicate, not refused: the row is the answer to a request that was accepted');

SELECT is((SELECT count(*) FROM public.merchant_commission_topups
            WHERE merchant_id = '00000000-0000-4000-8000-0000000b1052'
              AND idempotency_key = 'k1052replay01'),
  1::bigint, 'the replay created no second row');

SELECT is((SELECT amount FROM public.merchant_commission_topups
            WHERE idempotency_key = 'k1052replay01'),
  10.00::numeric, 'the replayed row still holds the amount it was accepted at');

-- ─── the direct-insert door: the type rounds, and says so ─────────────────
SELECT lives_ok($t$ INSERT INTO public.merchant_commission_topups (merchant_id, amount, reference, requested_by)
                     VALUES ('00000000-0000-4000-8000-0000000b1052', 10.005, '1052 direct',
                             '00000000-0000-4000-8000-0000000a1052') $t$,
  'a direct insert of a three-decimal amount is not refused: numeric(12,2) has already rounded it');

SELECT is((SELECT amount FROM public.merchant_commission_topups WHERE reference = '1052 direct'),
  10.01::numeric, 'and what it stored is 10.01 - a rounding, not the 10.005 the caller sent');

SELECT is((SELECT a.atttypmod FROM pg_attribute a
            WHERE a.attrelid = 'public.merchant_commission_topups'::regclass
              AND a.attname = 'amount'),
  ((12 << 16) | 2) + 4,
  'the amount column is still numeric(12,2): that type is what rounds a direct insert, and widening it changes the answer this file documents');

-- ─── the body itself ──────────────────────────────────────────────────────
SELECT ok(position('AMOUNT_NOT_TWO_DECIMALS' in pg_get_functiondef('public.merchant_request_commission_topup(numeric,text,text,uuid,text)'::regprocedure)) > 0
      AND position('VALUES (v_m, round(p_amount, 2)' in pg_get_functiondef('public.merchant_request_commission_topup(numeric,text,text,uuid,text)'::regprocedure)) = 0
      AND position('AMOUNT_NOT_TWO_DECIMALS' in pg_get_functiondef('public.merchant_request_commission_topup(numeric,text,text,uuid,text)'::regprocedure))
        > position('''duplicate''' in pg_get_functiondef('public.merchant_request_commission_topup(numeric,text,text,uuid,text)'::regprocedure)),
  'the installed body carries the refusal, no longer rounds the amount on insert, and evaluates the replay first');

SELECT ok(EXISTS (SELECT 1 FROM pg_description d
                    JOIN pg_attribute a ON a.attrelid = d.objoid AND a.attnum = d.objsubid
                   WHERE d.objoid = 'public.merchant_commission_topups'::regclass
                     AND a.attname = 'amount'
                     AND position('1052' in d.description) > 0
                     AND position('rounds' in d.description) > 0),
  'the amount column carries a comment saying that it rounds and where the refusal lives');

SELECT * FROM finish();
ROLLBACK;
