-- Run after migration 1052. A merchant commission top-up carrying more than two
-- decimals is refused by name instead of rounded, and a direct insert of one is
-- refused by the constraint.
--
-- Mutation, in words: put 535's body back (drop the refusal, restore
-- round(p_amount, 2) on the insert) and assertions 1 and 2 fail, because the call
-- answers ok:true and stores 10.01 for a 10.005 request. Drop the CHECK and
-- assertion 6 fails. Both directions were measured on a local PostgreSQL 16 before
-- this file was written: before the migration 10.005 answered ok:true and stored
-- 10.01; after it, AMOUNT_NOT_TWO_DECIMALS, and the direct insert raised 23514
-- naming merchant_commission_topups_amount_two_decimals.
BEGIN;

SELECT plan(8);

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

-- ─── what still passes ────────────────────────────────────────────────────
SELECT ok((public.merchant_request_commission_topup(10.00, '1052 ref', NULL, '00000000-0000-4000-8000-0000000b1052', NULL) ->> 'ok')::boolean,
  'a two-decimal top-up still succeeds');

SELECT is((SELECT amount FROM public.merchant_commission_topups
            WHERE merchant_id = '00000000-0000-4000-8000-0000000b1052'
            ORDER BY created_at DESC LIMIT 1),
  10.00::numeric, 'the stored amount is the amount asked for, to the piastre');

SELECT ok((public.merchant_request_commission_topup(10.5, '1052 ref', NULL, '00000000-0000-4000-8000-0000000b1052', NULL) ->> 'ok')::boolean,
  'a one-decimal top-up still succeeds');

-- ─── the direct-insert door ───────────────────────────────────────────────
SELECT throws_ok($t$ INSERT INTO public.merchant_commission_topups (merchant_id, amount)
                     VALUES ('00000000-0000-4000-8000-0000000b1052', 10.005) $t$,
  '23514', NULL, 'a direct insert of a three-decimal amount is refused by the CHECK');

SELECT is((SELECT convalidated FROM pg_constraint
            WHERE conname = 'merchant_commission_topups_amount_two_decimals'
              AND conrelid = 'public.merchant_commission_topups'::regclass),
  false, 'the CHECK is NOT VALID on purpose: it binds every new row and blocks nothing on rows nobody has read');

-- ─── the body itself ──────────────────────────────────────────────────────
SELECT ok(position('AMOUNT_NOT_TWO_DECIMALS' in pg_get_functiondef('public.merchant_request_commission_topup(numeric,text,text,uuid,text)'::regprocedure)) > 0
      AND position('VALUES (v_m, round(p_amount, 2)' in pg_get_functiondef('public.merchant_request_commission_topup(numeric,text,text,uuid,text)'::regprocedure)) = 0,
  'the installed body carries the refusal and no longer rounds the amount on insert');

SELECT * FROM finish();
ROLLBACK;
