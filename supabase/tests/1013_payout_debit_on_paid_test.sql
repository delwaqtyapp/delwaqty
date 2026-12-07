-- 1013: the merchant payout is debited when the money moves, the paid row carries
-- the transfer, and the cash door no longer spends the same pot.
-- Run after migration 1013. Synthetic fixtures; everything rolls back.
-- NOT covered here: the region gate (610's rule, unchanged by 1013 and covered by
-- 610's own test) and the migration-time refusal when a merchant already holds two
-- live requests (it only runs while the migration applies).
BEGIN;
SELECT plan(44);

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

-- Runs a statement that MUST fail with the expected SQLSTATE (default 23514,
-- check_violation); success or a different error aborts the test.
CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT '23514') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION '% was accepted and should have been refused', label;
END $f$;

-- The rollback's reconciliation count, computed exactly as
-- supabase/rollback/1013_payout_debit_on_paid_rollback.sql computes it. No job
-- applies a rollback, so the guard there never runs in CI, and a refusal that has
-- never fired is a refusal that might never fire: the whole point of the guard is
-- that a rollback can report success while leaving a database the restored code
-- misreads. This is what proves the predicate. Keep the two in step; if the guard
-- changes, this changes.
CREATE FUNCTION pg_temp.unreconciled_payouts() RETURNS TABLE (unreconciled bigint, total numeric)
LANGUAGE sql STABLE AS $f$
  SELECT count(*), COALESCE(sum(r.amount), 0)
    FROM public.merchant_payout_requests r
   WHERE r.status IN ('approved', 'paid')
     AND NOT (r.status = 'paid' AND COALESCE(r.paid_cash_part, 0) > 0)
     AND NOT EXISTS (
       SELECT 1
         FROM public.merchant_ledger l
        WHERE l.merchant_id = r.merchant_id
          AND l.entry_type = 'debit'
          AND (l.payout_request_id = r.id
               OR (l.payout_request_id IS NULL
                   AND l.description = 'Payout request ' || r.id::text)))
$f$;

CREATE TEMP TABLE _t1013 (o uuid, m1u uuid, m2u uuid, m3u uuid, m1 uuid, m2 uuid, m3 uuid, r1 uuid, r2 uuid);
GRANT SELECT ON _t1013 TO anon, authenticated;

SELECT lives_ok($t$
DO $f$
DECLARE
  o uuid := gen_random_uuid(); m1u uuid := gen_random_uuid(); m2u uuid := gen_random_uuid();
  m3u uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); m3 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (o, o::text||'@example.invalid'),
    (m1u, m1u::text||'@example.invalid'),
    (m2u, m2u::text||'@example.invalid');
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (o,   o::text||'@example.invalid',   'Platform Owner',  'customer'),
    (m1u, m1u::text||'@example.invalid', 'Shop One Owner',  'merchant'),
    (m2u, m2u::text||'@example.invalid', 'Shop Two Owner',  'merchant'),
    (m3u, m3u::text||'@example.invalid', 'Shop Three Owner','merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open) VALUES
    (m1, m1u, 'Payout Shop One', 15, 20, 'active', true),
    (m2, m2u, 'Payout Shop Two', 15, 20, 'active', true),
    (m3, m3u, 'Payout Shop Three', 15, 20, 'active', true);
  INSERT INTO _t1013 VALUES (o, m1u, m2u, m3u, m1, m2, m3, NULL, NULL);

  -- m1: earnings 100, compensations 50, commission dues 20 -> owed 150, available 130.
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
    VALUES (m1, 'credit', 100, 'EGP', 'order earnings', o);
  INSERT INTO public.merchant_cash_balances(merchant_id, balance) VALUES (m1, 50);
  INSERT INTO public.merchant_cash_ledger(merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (m1, 'adjust', NULL, 50, 50, 'compensation', o);
  INSERT INTO public.merchant_commission_accounts(merchant_id, balance) VALUES (m1, -20)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = -20;
  INSERT INTO public.merchant_commission_ledger(merchant_id, kind, order_id, amount, balance_after, created_at)
    VALUES (m1, 'commission', NULL, -20, -20, now());

  -- m2: a delivered cash order since the reconcile date with no commission row yet,
  -- so its dues are not final and the door must refuse rather than read them as zero.
  INSERT INTO public.merchant_wallet_settings(id, reconcile_from) VALUES (1, '2026-01-01T00:00:00+02:00')
    ON CONFLICT (id) DO UPDATE SET reconcile_from = '2026-01-01T00:00:00+02:00';
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_method, subtotal, delivery_fee, total_amount, payment_status, created_at)
    VALUES (gen_random_uuid(), m2u, m2, 'delivered', 'cash', 80, 10, 90, 'paid', now());
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
    VALUES (m2, 'credit', 500, 'EGP', 'order earnings', o);

  -- m3: nothing held, and commission owed - the cap is zero and must name itself
  -- rather than accept a request for nothing.
  INSERT INTO public.merchant_commission_accounts(merchant_id, balance) VALUES (m3, -50);
  INSERT INTO public.merchant_commission_ledger(merchant_id, kind, order_id, amount, balance_after, created_at)
    VALUES (m3, 'commission', NULL, -50, -50, now());
END
$f$;
$t$, 'fixtures: two shops, one with final dues and one with dues still pending');

-- ── the cap reads 851, in one place ─────────────────────────────────────────
SELECT is((public._merchant_payout_cap((SELECT m1 FROM _t1013))->>'ok')::boolean, true,
  'cap: m1 figures resolve');
SELECT is((public._merchant_payout_cap((SELECT m1 FROM _t1013))->>'cap')::numeric, 130::numeric,
  'cap: LEAST(owed 150, available 130) is 130 - dues are not spendable');
SELECT is((public._merchant_payout_cap((SELECT m1 FROM _t1013))->>'owed_to_you')::numeric, 150::numeric,
  'cap: owed is earnings plus compensations');
SELECT is(public._merchant_payout_cap((SELECT m2 FROM _t1013))->>'code', 'DUES_UNKNOWN',
  'cap: dues not final refuses instead of reading as zero');

-- ── the door: cap, then one live request ────────────────────────────────────
SELECT pg_temp.as_user((SELECT m3u FROM _t1013));
SELECT is(public.merchant_request_payout(10, NULL, NULL)->>'code', 'NOTHING_AVAILABLE',
  'door: a shop with a zero cap is told so, not handed a request for nothing');

SELECT pg_temp.as_user((SELECT m1u FROM _t1013));
SELECT is(public.merchant_request_payout(140, NULL, NULL)->>'code', 'INSUFFICIENT_BALANCE',
  'door: 140 is above the 130 cap');
SELECT is((public.merchant_request_payout(140, NULL, NULL)->>'balance')::numeric, 130::numeric,
  'door: the refusal names the cap it applied');

SELECT pg_temp.as_user((SELECT m2u FROM _t1013));
SELECT is(public.merchant_request_payout(10, NULL, NULL)->>'code', 'DUES_UNKNOWN',
  'door: a shop whose dues are unknown cannot take money out');

SELECT pg_temp.as_user((SELECT m1u FROM _t1013));
SELECT is(public.merchant_request_payout(130, NULL, NULL)->>'ok', 'true',
  'door: 130 is accepted at the cap');
UPDATE _t1013 SET r1 = (SELECT id FROM public.merchant_payout_requests
                         WHERE merchant_id = (SELECT m1 FROM _t1013) AND status = 'pending');
SELECT ok((SELECT r1 FROM _t1013) IS NOT NULL, 'door: the request row exists and is pending');
SELECT is(public.merchant_request_payout(10, NULL, NULL)->>'code', 'PENDING_EXISTS',
  'door: a second request while one is pending is refused');

-- ── approval reserves and does not debit ────────────────────────────────────
SELECT pg_temp.as_user((SELECT o FROM _t1013));
SELECT is(public.admin_review_payout((SELECT r1 FROM _t1013), true, NULL)->>'status', 'approved',
  'review: the request is approved');
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _t1013)), 100::numeric,
  'review: approval writes no ledger row - the balance is untouched');

SELECT pg_temp.as_user((SELECT m1u FROM _t1013));
SELECT is(public.merchant_request_payout(10, NULL, NULL)->>'code', 'PENDING_EXISTS',
  'door: an APPROVED request still holds the money (the rule covers pending and approved)');

-- ── the settled state: reference required, debit split, paid only from approved ──
SELECT pg_temp.as_user((SELECT o FROM _t1013));
SELECT is(public.admin_mark_payout_paid((SELECT r1 FROM _t1013), 'transfer sent')->>'code', 'REFERENCE_REQUIRED',
  'paid: no reference, no settled state');
SELECT is(public.admin_mark_payout_paid((SELECT r1 FROM _t1013), 'transfer sent', '   ')->>'code', 'REFERENCE_REQUIRED',
  'paid: a blank reference is not a reference');

-- A pending row cannot be marked paid: unapproved money must never be debited.
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status)
  VALUES ((SELECT m2 FROM _t1013), 10, (SELECT m2u FROM _t1013), 'pending');
SELECT is(public.admin_mark_payout_paid((SELECT id FROM public.merchant_payout_requests
                                          WHERE merchant_id = (SELECT m2 FROM _t1013)
                                            AND status = 'pending'), 'x', 'TRX-0')->>'code',
  'INVALID_STATE', 'paid: only an approved request can be marked paid');

SELECT is(public.admin_mark_payout_paid((SELECT r1 FROM _t1013), 'transfer sent', 'TRX-1')->>'ok',
  'true', 'paid: an approved request with a reference settles');
SELECT is(public.admin_mark_payout_paid((SELECT r1 FROM _t1013), 'again', 'TRX-1')->>'code', 'INVALID_STATE',
  'paid: settling twice is refused');
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _t1013)), 0::numeric,
  'paid: earnings are debited by the 100 that was there');
SELECT is((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = (SELECT m1 FROM _t1013)), 20::numeric,
  'paid: the remainder comes out of compensations (50 - 30)');
SELECT is((SELECT sum(-amount) FROM public.merchant_cash_ledger
            WHERE merchant_id = (SELECT m1 FROM _t1013) AND kind = 'payout'), 30::numeric,
  'paid: the compensations debit is a kind=payout row, so the screen can show it');
SELECT is((SELECT status || '|' || reference || '|' || paid_earnings_part || '|' || paid_cash_part
             FROM public.merchant_payout_requests WHERE id = (SELECT r1 FROM _t1013)),
  'paid|TRX-1|100.00|30.00', 'paid: the row carries the reference and how much each ledger gave');
SELECT is((SELECT count(*) FROM public.merchant_ledger
            WHERE payout_request_id = (SELECT r1 FROM _t1013)
              AND entry_type = 'debit' AND amount = 100), 1::bigint,
  'paid: the earnings debit names its payout in a column, not in a description');

-- ── the settled state cannot be written without its evidence ────────────────
SELECT pg_temp.must_fail($t$
  UPDATE public.merchant_payout_requests SET reference = NULL WHERE id = (SELECT r1 FROM _t1013)
$t$, 'paid row without a reference');
SELECT pg_temp.must_fail($t$
  UPDATE public.merchant_payout_requests SET paid_earnings_part = 1, paid_cash_part = 1
   WHERE id = (SELECT r1 FROM _t1013)
$t$, 'paid row whose split does not add up to the amount');

-- ── reversal gives back exactly what was debited ────────────────────────────
SELECT pg_temp.as_user((SELECT o FROM _t1013));
SELECT is(public.admin_reverse_payout((SELECT r1 FROM _t1013), 'bank rejected the transfer')->>'status',
  'reversed', 'reverse: a paid payout lands reversed');
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _t1013)), 100::numeric,
  'reverse: earnings are back');
SELECT is((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = (SELECT m1 FROM _t1013)), 50::numeric,
  'reverse: compensations are back');

-- An approved request that was never debited cancels without a ledger row.
SELECT pg_temp.as_user((SELECT m1u FROM _t1013));
SELECT is(public.merchant_request_payout(50, NULL, NULL)->>'ok', 'true',
  'reverse fixture: a second request at the cap');
UPDATE _t1013 SET r2 = (SELECT id FROM public.merchant_payout_requests
                         WHERE merchant_id = (SELECT m1 FROM _t1013) AND status = 'pending');
SELECT pg_temp.as_user((SELECT o FROM _t1013));
SELECT is(public.admin_review_payout((SELECT r2 FROM _t1013), true, NULL)->>'status', 'approved',
  'reverse fixture: the second request is approved and undebited');
SELECT is(public.admin_reverse_payout((SELECT r2 FROM _t1013), 'merchant asked to stop')->>'status',
  'rejected', 'reverse: an undebited approval is withdrawn, not credited');
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _t1013)), 100::numeric,
  'reverse: withdrawing an undebited approval writes no ledger row');

-- A row approved before 1013 does carry its approve-time debit: reversing it credits.
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status)
  VALUES ((SELECT m1 FROM _t1013), 40, (SELECT m1u FROM _t1013), 'approved');
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT (SELECT m1 FROM _t1013), 'debit', 40, 'EGP',
         'Payout request ' || id::text, (SELECT o FROM _t1013)
    FROM public.merchant_payout_requests
   WHERE merchant_id = (SELECT m1 FROM _t1013) AND status = 'approved' AND amount = 40;
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _t1013)), 60::numeric,
  'reverse fixture: the legacy approve-time debit is in the ledger');
-- The other arm of the rollback guard: a request approved before 1013 is
-- reconciled by the description prose, because its debit row carries no
-- payout_request_id. That is the shape the restored code writes.
SELECT is((SELECT unreconciled FROM pg_temp.unreconciled_payouts()), 0::bigint,
  'rollback guard: a request approved before 1013 is reconciled by its description');
SELECT is(public.admin_reverse_payout((SELECT id FROM public.merchant_payout_requests
                                        WHERE merchant_id = (SELECT m1 FROM _t1013) AND status = 'approved' AND amount = 40),
                                      'legacy row, transfer never sent')->>'status',
  'reversed', 'reverse: a legacy approved row is credited back because its debit exists');
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _t1013)), 100::numeric,
  'reverse: the legacy debit is undone exactly');

-- ── one door: the cash door refuses by name, its review still drains ────────
SELECT pg_temp.as_user((SELECT m1u FROM _t1013));
SELECT is(public.merchant_request_cash_payout(200, 'CIB 1234', NULL)->>'code', 'USE_MERCHANT_PAYOUT',
  'cash door: a new request is refused with a code a caller can act on');
SELECT is(public.merchant_request_cash_payout(200, 'CIB 1234', NULL)->>'moved_to', 'merchant_request_payout',
  'cash door: the refusal names the door that replaced it');

INSERT INTO public.merchant_cash_payout_requests(merchant_id, amount, account, requested_by, status)
  VALUES ((SELECT m1 FROM _t1013), 20, 'CIB 1234', (SELECT m1u FROM _t1013), 'pending');
SELECT pg_temp.as_user((SELECT o FROM _t1013));
SELECT is(public.owner_review_merchant_cash_payout((SELECT id FROM public.merchant_cash_payout_requests
                                                     WHERE merchant_id = (SELECT m1 FROM _t1013) AND status = 'pending'),
                                                   true, 'in-flight request from before 1013')->>'status',
  'approved', 'cash door: a request filed before 1013 still drains');
SELECT is((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = (SELECT m1 FROM _t1013)), 30::numeric,
  'cash door: the drain debits the compensations balance it was filed against');

-- ── the rollback's refusal, and the two ways a request is reconciled ────────
-- An approved request with no ledger row is exactly what the rollback refuses on,
-- and it is the state 1013 leaves behind when it is rolled back: approved, never
-- debited, while the restored code reads every approval as debited.
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status)
  VALUES ((SELECT m1 FROM _t1013), 10, (SELECT m1u FROM _t1013), 'approved');
SELECT is((SELECT unreconciled FROM pg_temp.unreconciled_payouts()), 1::bigint,
  'rollback guard: an approved request with no ledger row is counted');
SELECT is((SELECT total FROM pg_temp.unreconciled_payouts()), 10::numeric,
  'rollback guard: and it names the money, not only the fact');

-- A paid request paid from earnings carries a debit that names it by column, so it
-- is reconciled, and it has no compensations part to exempt it.
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status, reference, paid_earnings_part, paid_cash_part)
  VALUES ((SELECT m3 FROM _t1013), 10, (SELECT m3u FROM _t1013), 'paid', 'TRX-EARN', 10, 0);
UPDATE _t1013 SET r2 = (SELECT id FROM public.merchant_payout_requests WHERE reference = 'TRX-EARN');
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by, payout_request_id)
  VALUES ((SELECT m3 FROM _t1013), 'debit', 10, 'EGP',
          'Payout request ' || (SELECT r2 FROM _t1013)::text, (SELECT o FROM _t1013), (SELECT r2 FROM _t1013));
SELECT is((SELECT unreconciled FROM pg_temp.unreconciled_payouts()), 1::bigint,
  'rollback guard: a paid request whose earnings debit names it is reconciled');

-- A request paid entirely from compensations writes no merchant_ledger row at all:
-- the money left through merchant_cash_ledger under kind 'payout'. Counting it would
-- refuse a database with nothing wrong with it, so the guard exempts it.
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status, reference, paid_earnings_part, paid_cash_part)
  VALUES ((SELECT m3 FROM _t1013), 10, (SELECT m3u FROM _t1013), 'paid', 'TRX-CASH', 0, 10);
SELECT is((SELECT unreconciled FROM pg_temp.unreconciled_payouts()), 1::bigint,
  'rollback guard: a request paid only from compensations is not counted');

SELECT * FROM finish();
ROLLBACK;
