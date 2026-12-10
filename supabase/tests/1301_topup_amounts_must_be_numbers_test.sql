-- 1301_topup_amounts_must_be_numbers_test.sql
-- What this file tests: a top-up amount that is not a number must be refused at the door, at
-- the column, and at the approval, and must never reach a balance. The damage it prevents was
-- measured on production, not argued: 'NaN' passes every `<= 0` guard (NaN sorts above every
-- number, so the comparison is false), passes every `amount > 0` CHECK (for the same reason),
-- and then the approval computes balance + NaN = NaN, which no arithmetic recovers because
-- NaN - NaN is still NaN.
--
-- WHAT A RED MEANS HERE, and what was actually run. This is a run against the real file, not
-- synthetic input: 1301 is applied to the database the file runs on. It was executed on a copy
-- of the 2026-12-07 production shape with 1301 applied (green, every case) and on the same copy
-- with 1301 not applied (red at cases 1, 2, 3, 4, 5, 6 and 7, each with the pre-1301 answer:
-- the RPC returns {"ok": true} and writes the row; the direct INSERT of 'NaN' succeeds; the
-- approval returns {"ok": true} and the balance becomes NaN; the wallets UPDATE stores NaN).
-- Case 8 is green in both worlds by design: a finite top-up must keep working, and it is here
-- so that a fix that refuses everything cannot pass this file.
--
-- THE EIGHT CASES
--   1. door, top-up: create_topup_request('NaN') returns INVALID_AMOUNT and writes no row.
--   2. column, top-up: a direct INSERT of 'NaN' into topup_requests raises 23514.
--   3. approval, top-up: a request whose amount is already NaN - the legacy row, created here
--      by dropping the column guard for one statement - is refused by approve_topup_request,
--      and the four stored values the poison used to reach are unchanged: topup_requests.amount
--      and its status, wallets.balance, wallet_transactions.amount and balance_after, and
--      regional_collections.amount. This is the case that proves the second half of the path.
--   4. door, funding: create_wallet_funding_request('NaN') returns INVALID_AMOUNT, no row.
--   5. column, funding: a direct INSERT of 'NaN' and one of 'Infinity' both raise 23514. This
--      column is a plain numeric, so Infinity is storable there and is excluded by name; on
--      topup_requests numeric(12,2) already refuses it, which is why that check names only NaN.
--   6. approval, funding: the same legacy-row proof for approve_wallet_funding_request.
--   7. the balance itself: with the ledger flag on, so the wallet guard is not what refuses,
--      `UPDATE wallets SET balance = 'NaN'` raises 23514. This is the guard that also covers
--      the doors this file does not touch.
--   8. a finite top-up still works end to end: request, approval, balance, one transaction row
--      with the right amount and balance_after, one collection row.
--
-- Fixtures are synthetic and the file rolls itself back. No timestamp is pinned: every time
-- value is now() plus or minus an interval, so the file cannot rot into a red morning.

BEGIN;

CREATE TEMP TABLE zz1301 ON COMMIT DROP AS
SELECT gen_random_uuid() AS owner_user,
       gen_random_uuid() AS user_a,
       gen_random_uuid() AS user_b,
       gen_random_uuid() AS user_c;

INSERT INTO auth.users(id, email)
SELECT owner_user, 'zz1301.owner@example.invalid' FROM zz1301
UNION ALL SELECT user_a, 'zz1301.a@example.invalid' FROM zz1301
UNION ALL SELECT user_b, 'zz1301.b@example.invalid' FROM zz1301
UNION ALL SELECT user_c, 'zz1301.c@example.invalid' FROM zz1301;

INSERT INTO public.users(id, email)
SELECT id, email FROM auth.users WHERE email LIKE 'zz1301.%@example.invalid';

UPDATE public.users SET role = 'owner'
 WHERE id = (SELECT owner_user FROM zz1301);

DO $$
DECLARE v_owner uuid := (SELECT owner_user FROM zz1301);
BEGIN
  ASSERT (SELECT role FROM public.users WHERE id = v_owner) = 'owner',
    'fixture: the approver is not an owner, so every approval case below would fail on authorization instead of on the amount';
  ASSERT public._is_owner_uid(v_owner), 'fixture: _is_owner_uid does not see the owner';
  ASSERT public.has_financial_permission(v_owner, 'approve_wallet_funding'),
    'fixture: the owner does not hold approve_wallet_funding, so case 6 would fail on authorization';
END $$;

SELECT set_config('zz1301.owner_user', (SELECT owner_user FROM zz1301)::text, true) \g /dev/null
SELECT set_config('zz1301.user_a', (SELECT user_a FROM zz1301)::text, true) \g /dev/null
SELECT set_config('zz1301.user_b', (SELECT user_b FROM zz1301)::text, true) \g /dev/null
SELECT set_config('zz1301.user_c', (SELECT user_c FROM zz1301)::text, true) \g /dev/null

-- ─── 1. the door, top-up: 'NaN' is refused with a code, not stored ───────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1301.user_a'))::text, true) \g /dev/null
SELECT set_config('zz1301.r1',
  public.create_topup_request('NaN', 'instapay', NULL, NULL, NULL, NULL)::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE v jsonb := current_setting('zz1301.r1')::jsonb;
        v_user uuid := current_setting('zz1301.user_a')::uuid;
BEGIN
  ASSERT v IS NOT NULL, 'case 1: create_topup_request(''NaN'') raised instead of returning a code';
  ASSERT (v->>'ok')::boolean IS FALSE,
    'case 1: a NaN top-up was accepted: ' || v::text
    || ' — NaN is not null and not <= 0, so the old one-line guard could not fire';
  ASSERT v->>'code' = 'INVALID_AMOUNT',
    'case 1: refused with the wrong code: ' || coalesce(v->>'code', 'none');
  ASSERT (SELECT count(*) FROM public.topup_requests WHERE account_id = v_user) = 0,
    'case 1: a topup_requests row was written for a NaN amount';
END $$;

-- ─── 2. the column, top-up: 'NaN' is refused by the constraint itself ────────
DO $$
DECLARE v_user uuid := current_setting('zz1301.user_a')::uuid;
        v_state text;
BEGIN
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, currency, payment_method)
    VALUES (v_user, 'NaN', 'EGP', 'cash');
    v_state := 'accepted';
  EXCEPTION WHEN check_violation THEN
    v_state := 'refused';
  END;
  ASSERT v_state = 'refused',
    'case 2: topup_requests accepted amount = NaN, so the column guard is missing or does not bite';
END $$;

-- ─── 4. the door, funding: 'NaN' is refused with a code, not stored ──────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1301.user_b'))::text, true) \g /dev/null
SELECT set_config('zz1301.r4',
  public.create_wallet_funding_request(current_setting('zz1301.user_b')::uuid, 'NaN',
    'instapay', 'zz1301-ref', NULL)::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE v jsonb := current_setting('zz1301.r4')::jsonb;
        v_user uuid := current_setting('zz1301.user_b')::uuid;
BEGIN
  ASSERT v IS NOT NULL, 'case 4: create_wallet_funding_request(''NaN'') raised instead of returning a code';
  ASSERT (v->>'ok')::boolean IS FALSE,
    'case 4: a NaN funding request was accepted: ' || v::text;
  ASSERT v->>'code' = 'INVALID_AMOUNT',
    'case 4: refused with the wrong code: ' || coalesce(v->>'code', 'none');
  ASSERT (SELECT count(*) FROM public.wallet_funding_requests WHERE user_id = v_user) = 0,
    'case 4: a wallet_funding_requests row was written for a NaN amount';
END $$;

-- ─── 5. the column, funding: NaN and Infinity are both refused ──────────────
DO $$
DECLARE v_user uuid := current_setting('zz1301.user_b')::uuid;
        v_nan text;
        v_inf text;
BEGIN
  BEGIN
    INSERT INTO public.wallet_funding_requests(user_id, amount, method, reference, status)
    VALUES (v_user, 'NaN', 'instapay', 'zz1301-nan', 'pending');
    v_nan := 'accepted';
  EXCEPTION WHEN check_violation THEN v_nan := 'refused';
  END;
  ASSERT v_nan = 'refused',
    'case 5: wallet_funding_requests accepted amount = NaN';

  BEGIN
    INSERT INTO public.wallet_funding_requests(user_id, amount, method, reference, status)
    VALUES (v_user, 'Infinity', 'instapay', 'zz1301-inf', 'pending');
    v_inf := 'accepted';
  EXCEPTION WHEN check_violation THEN v_inf := 'refused';
  END;
  ASSERT v_inf = 'refused',
    'case 5: wallet_funding_requests accepted amount = Infinity — this column is a plain numeric, so only the constraint can refuse it';
END $$;

-- ─── the legacy row: an amount that is already NaN, created for one statement ─
-- A CHECK cannot be bypassed, so the two column guards are dropped here and are NOT put back:
-- cases 3 and 6 have to test the approval guard alone, and a constraint restored before them
-- would refuse the approval's own `status = 'approved'` UPDATE instead of letting the approval
-- decide, which is a different case. Cases 2 and 5 have already proved both column guards above,
-- nothing after this point depends on them, and the file rolls back.
ALTER TABLE public.topup_requests DROP CONSTRAINT IF EXISTS topup_requests_amount_is_a_number;
INSERT INTO public.topup_requests(account_id, amount, currency, payment_method, status, idempotency_key)
VALUES (current_setting('zz1301.user_a')::uuid, 'NaN', 'EGP', 'cash', 'pending', 'zz1301-legacy-topup');
SELECT set_config('zz1301.req_legacy',
  (SELECT id::text FROM public.topup_requests
    WHERE idempotency_key = 'zz1301-legacy-topup' LIMIT 1), true) \g /dev/null

ALTER TABLE public.wallet_funding_requests DROP CONSTRAINT IF EXISTS wallet_funding_requests_amount_is_a_number;
INSERT INTO public.wallet_funding_requests(user_id, amount, method, reference, status)
VALUES (current_setting('zz1301.user_b')::uuid, 'NaN', 'instapay', 'zz1301-legacy-funding', 'pending');
SELECT set_config('zz1301.fund_legacy',
  (SELECT id::text FROM public.wallet_funding_requests
    WHERE reference = 'zz1301-legacy-funding' LIMIT 1), true) \g /dev/null

-- ─── 3. the approval, top-up: the half that writes refuses the legacy NaN ────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1301.owner_user'))::text, true) \g /dev/null
SELECT set_config('zz1301.r3',
  public.approve_topup_request(current_setting('zz1301.req_legacy')::uuid)::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE v jsonb := current_setting('zz1301.r3')::jsonb;
        v_req uuid := current_setting('zz1301.req_legacy')::uuid;
        v_user uuid := current_setting('zz1301.user_a')::uuid;
        v_bal numeric;
BEGIN
  ASSERT v IS NOT NULL, 'case 3: approve_topup_request raised instead of returning a code';
  ASSERT (v->>'ok')::boolean IS FALSE,
    'case 3: a NaN top-up was approved: ' || v::text
    || ' — this is the half that writes, and balance + NaN is NaN';
  ASSERT v->>'code' = 'INVALID_AMOUNT',
    'case 3: refused with the wrong code: ' || coalesce(v->>'code', 'none');

  -- the four stored values the poison used to reach
  ASSERT (SELECT status FROM public.topup_requests WHERE id = v_req) = 'pending',
    'case 3: topup_requests.status moved off pending for a refused approval';
  ASSERT (SELECT amount FROM public.topup_requests WHERE id = v_req) = 'NaN'::numeric,
    'case 3: the fixture row is not the NaN row this case is about';
  SELECT w.balance INTO v_bal FROM public.wallets w WHERE w.user_id = v_user;
  ASSERT v_bal IS NULL OR v_bal <> 'NaN'::numeric,
    'case 3: wallets.balance is NaN — the approval credited a non-number';
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.wallet_transactions t
     JOIN public.wallets w ON w.id = t.wallet_id
    WHERE w.user_id = v_user),
    'case 3: a wallet_transactions row was written for a refused approval';
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.regional_collections c WHERE c.topup_request_id = v_req),
    'case 3: a regional_collections row was written for a refused approval';
END $$;

-- ─── 6. the approval, funding: the same proof on the second table ───────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1301.owner_user'))::text, true) \g /dev/null
SELECT set_config('zz1301.r6',
  public.approve_wallet_funding_request(current_setting('zz1301.fund_legacy')::uuid)::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE v jsonb := current_setting('zz1301.r6')::jsonb;
        v_fund uuid := current_setting('zz1301.fund_legacy')::uuid;
        v_user uuid := current_setting('zz1301.user_b')::uuid;
        v_bal numeric;
BEGIN
  ASSERT v IS NOT NULL, 'case 6: approve_wallet_funding_request raised instead of returning a code';
  ASSERT (v->>'ok')::boolean IS FALSE,
    'case 6: a NaN funding request was approved: ' || v::text;
  ASSERT v->>'code' = 'INVALID_AMOUNT',
    'case 6: refused with the wrong code: ' || coalesce(v->>'code', 'none')
    || ' — FORBIDDEN here would mean the case never reached the amount guard';
  ASSERT (SELECT status FROM public.wallet_funding_requests WHERE id = v_fund) = 'pending',
    'case 6: wallet_funding_requests.status moved off pending for a refused approval';
  SELECT w.balance INTO v_bal FROM public.wallets w WHERE w.user_id = v_user;
  ASSERT v_bal IS NULL OR v_bal <> 'NaN'::numeric,
    'case 6: wallets.balance is NaN after a refused funding approval';
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.wallet_transactions t
     JOIN public.wallets w ON w.id = t.wallet_id
    WHERE w.user_id = v_user),
    'case 6: a wallet_transactions row was written for a refused funding approval';
END $$;

-- ─── 7. the balance itself refuses a NaN, flag or no flag ──────────────────
DO $$
DECLARE v_user uuid := current_setting('zz1301.user_c')::uuid;
        v_wallet uuid;
        v_state text;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  INSERT INTO public.wallets(user_id, balance, currency) VALUES (v_user, 0, 'EGP')
  RETURNING id INTO v_wallet;
  PERFORM set_config('delwaqty.ledger_write', 'off', true);

  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  BEGIN
    UPDATE public.wallets SET balance = 'NaN' WHERE id = v_wallet;
    v_state := 'accepted';
  EXCEPTION WHEN check_violation THEN v_state := 'refused';
  END;
  PERFORM set_config('delwaqty.ledger_write', 'off', true);

  ASSERT v_state = 'refused',
    'case 7: wallets.balance stored NaN with the ledger flag on, so the last guard on this path does not exist';
END $$;

-- ─── 8. a finite top-up still works, end to end ────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1301.user_c'))::text, true) \g /dev/null
SELECT set_config('zz1301.r8a',
  public.create_topup_request(250, 'instapay', 'zz1301-ref-8', NULL, NULL, 'zz1301-key-8')::text, true) \g /dev/null
RESET ROLE;
SELECT set_config('zz1301.req_ok',
  (SELECT id::text FROM public.topup_requests
    WHERE idempotency_key = 'zz1301-key-8' LIMIT 1), true) \g /dev/null

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1301.owner_user'))::text, true) \g /dev/null
SELECT set_config('zz1301.r8b',
  public.approve_topup_request(current_setting('zz1301.req_ok')::uuid)::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE v_a jsonb := current_setting('zz1301.r8a')::jsonb;
        v_b jsonb := current_setting('zz1301.r8b')::jsonb;
        v_req uuid := current_setting('zz1301.req_ok')::uuid;
        v_user uuid := current_setting('zz1301.user_c')::uuid;
        v_bal numeric;
BEGIN
  ASSERT (v_a->>'ok')::boolean IS TRUE,
    'case 8: a finite top-up request was refused: ' || v_a::text
    || ' — a fix that refuses everything would pass cases 1 to 7 and is not a fix';
  ASSERT (v_b->>'ok')::boolean IS TRUE,
    'case 8: a finite top-up could not be approved: ' || v_b::text;
  SELECT w.balance INTO v_bal FROM public.wallets w WHERE w.user_id = v_user;
  ASSERT v_bal = 250, 'case 8: the balance is ' || coalesce(v_bal::text, 'null') || ' not 250';
  ASSERT (SELECT count(*) FROM public.wallet_transactions t
           JOIN public.wallets w ON w.id = t.wallet_id
          WHERE w.user_id = v_user AND t.amount = 250 AND t.balance_after = 250) = 1,
    'case 8: the credit did not write exactly one wallet_transactions row with amount 250 and balance_after 250';
  ASSERT (SELECT count(*) FROM public.regional_collections c
           WHERE c.topup_request_id = v_req AND c.amount = 250) = 1,
    'case 8: the approval did not write exactly one regional_collections row of 250';
END $$;

ROLLBACK;
