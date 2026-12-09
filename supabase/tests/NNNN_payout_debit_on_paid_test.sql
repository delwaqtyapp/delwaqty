-- NNNN: the merchant payout is debited when the money moves, the paid row carries
-- the transfer, and the cash door no longer spends the same pot.
-- Run after migration NNNN. Synthetic fixtures; everything rolls back.
-- NOT covered here: the region gate (610's rule, unchanged by NNNN and covered by
-- 610's own test) and the migration-time refusal when a merchant already holds two
-- live requests (it only runs while the migration applies).
-- The plan counts the pgTAP statements below and only those, and it is a count rather
-- than an estimate: 115 statements emit a TAP line - 101 is(), 8 ok(), 2 matches(),
-- 4 lives_ok() - each starting its own SELECT, none inside a dollar-quoted block.
-- pg_temp.must_fail is a local helper that raises on a wrong or missing error instead of
-- emitting a TAP line, so its 5 call sites are outside the plan on purpose and the file
-- aborts rather than counting them. The CREATE at :22 is the helper itself, not a sixth
-- call. If a statement is added or removed below, this number and this sentence move with
-- it; a stale plan reports "planned N but ran M" at finish(), which is a red that says
-- nothing about the database.
BEGIN;
SELECT plan(115);

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

-- The rollback guard is a whole-table census, not a per-merchant one: before a rollback it
-- has to know about every row in the database that the restored code would read as already
-- debited. So an assertion about one fixture measures what that fixture ADDED, by reading
-- the guard's own message before and after it. An absolute total only passes while the table
-- holds the one row its author had in mind, and breaks as soon as an earlier fixture leaves a
-- row behind - which is exactly what these six assertions did.
CREATE FUNCTION pg_temp.guard_num(p_pattern text, p_group int DEFAULT 1) RETURNS numeric
LANGUAGE sql AS $f$
  SELECT COALESCE((regexp_match(public._payout_rollback_refusal(), p_pattern))[p_group]::numeric, 0)
$f$;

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

-- The rollback's refusal is public._payout_rollback_refusal(), created by NNNN and
-- dropped by the rollback, so these assertions run the guard itself rather than a
-- copy of its predicate. That is the point of it being a function: no job applies a
-- rollback, and a refusal that only lives inside one is a refusal nobody has ever
-- seen fire. It returns '' when there is nothing to refuse, so a clean state is an
-- assertion and not an exception.
CREATE TEMP TABLE _tNNNN (o uuid, m1u uuid, m2u uuid, m3u uuid, m1 uuid, m2 uuid, m3 uuid, r1 uuid, r2 uuid);
GRANT SELECT ON _tNNNN TO anon, authenticated;

SELECT lives_ok($t$
DO $f$
DECLARE
  o uuid := gen_random_uuid(); m1u uuid := gen_random_uuid(); m2u uuid := gen_random_uuid();
  m3u uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); m3 uuid := gen_random_uuid();
  ord1 uuid := gen_random_uuid(); ord3 uuid := gen_random_uuid();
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
  INSERT INTO _tNNNN VALUES (o, m1u, m2u, m3u, m1, m2, m3, NULL, NULL);

  -- m1: earnings 100, compensations 50, commission dues 20 -> owed 150, available 130.
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
    VALUES (m1, 'credit', 100, 'EGP', 'order earnings', o);
  INSERT INTO public.merchant_cash_balances(merchant_id, balance) VALUES (m1, 50);
  INSERT INTO public.merchant_cash_ledger(merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
    VALUES (m1, 'adjust', NULL, 50, 50, 'compensation', o);
  INSERT INTO public.merchant_commission_accounts(merchant_id, balance) VALUES (m1, -20)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = -20;
  -- The commission row carries an order because merchant_commission_ledger_check allows
  -- only topup and adjust without an order_id: a charge with no order is a row the table
  -- refuses. This is the shape the till writes anyway, and the commission row on the
  -- order is also what keeps m1's dues final - pend counts only delivered cash orders
  -- that have no commission row yet.
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_method, subtotal, delivery_fee, total_amount, payment_status, created_at)
    VALUES (ord1, m1u, m1, 'delivered', 'cash', 20, 0, 20, 'paid', now());
  INSERT INTO public.merchant_commission_ledger(merchant_id, kind, order_id, amount, balance_after, created_at)
    VALUES (m1, 'commission', ord1, -20, -20, now());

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
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_method, subtotal, delivery_fee, total_amount, payment_status, created_at)
    VALUES (ord3, m3u, m3, 'delivered', 'cash', 50, 0, 50, 'paid', now());
  INSERT INTO public.merchant_commission_ledger(merchant_id, kind, order_id, amount, balance_after, created_at)
    VALUES (m3, 'commission', ord3, -50, -50, now());
END
$f$;
$t$, 'fixtures: two shops, one with final dues and one with dues still pending');

-- ── the cap reads 851, in one place ─────────────────────────────────────────
SELECT is((public._merchant_payout_cap((SELECT m1 FROM _tNNNN))->>'ok')::boolean, true,
  'cap: m1 figures resolve');
SELECT is((public._merchant_payout_cap((SELECT m1 FROM _tNNNN))->>'cap')::numeric, 130::numeric,
  'cap: LEAST(owed 150, available 130) is 130 - dues are not spendable');
SELECT is((public._merchant_payout_cap((SELECT m1 FROM _tNNNN))->>'owed_to_you')::numeric, 150::numeric,
  'cap: owed is earnings plus compensations');
-- RULING (NNNN review): _merchant_payout_cap no longer returns DUES_UNKNOWN.
-- `dues_known` is false for every shop that has an order after `reconcile_from`, and
-- `reconcile_from` is set once by 533 and never written by any migration, so refusing
-- on it refused every payout of every shop that has traded since the wallet shipped.
-- Unknown dues now fall back to the ledger sum 417 uses today: no worse than master,
-- not correct - an unbooked commission has not yet reduced owed_to_you.
SELECT is(public._merchant_payout_cap((SELECT m2 FROM _tNNNN))->>'basis', 'ledger',
  'cap: dues not final falls back to the ledger sum instead of refusing');
SELECT is((public._merchant_payout_cap((SELECT m2 FROM _tNNNN))->>'cap')::numeric, 500::numeric,
  'cap: the fallback is master''s ledger sum, 500');

-- ── the door: cap, then one live request ────────────────────────────────────
SELECT pg_temp.as_user((SELECT m3u FROM _tNNNN));
SELECT is(public.merchant_request_payout(10, NULL, NULL)->>'code', 'NOTHING_AVAILABLE',
  'door: a shop with a zero cap is told so, not handed a request for nothing');

SELECT pg_temp.as_user((SELECT m1u FROM _tNNNN));
SELECT is(public.merchant_request_payout(140, NULL, NULL)->>'code', 'INSUFFICIENT_BALANCE',
  'door: 140 is above the 130 cap');
SELECT is((public.merchant_request_payout(140, NULL, NULL)->>'balance')::numeric, 130::numeric,
  'door: the refusal names the cap it applied');

SELECT pg_temp.as_user((SELECT m2u FROM _tNNNN));
-- Same ruling, at the door. Unknown dues no longer close it, so the door is tested
-- where it still bounds: above the ledger sum the fallback produced. 600 is under
-- 1023's 5000 per-request limit and over m2's 500 ledger sum.
SELECT is(public.merchant_request_payout(600, NULL, NULL)->>'code', 'INSUFFICIENT_BALANCE',
  'door: dues unknown bounds the request at the ledger sum, not at zero');
SELECT is((public.merchant_request_payout(600, NULL, NULL)->>'balance')::numeric, 500::numeric,
  'door: the refusal names the fallback cap');

SELECT pg_temp.as_user((SELECT m1u FROM _tNNNN));
SELECT is(public.merchant_request_payout(130, NULL, NULL)->>'ok', 'true',
  'door: 130 is accepted at the cap');
UPDATE _tNNNN SET r1 = (SELECT id FROM public.merchant_payout_requests
                         WHERE merchant_id = (SELECT m1 FROM _tNNNN) AND status = 'pending');
SELECT ok((SELECT r1 FROM _tNNNN) IS NOT NULL, 'door: the request row exists and is pending');
SELECT is(public.merchant_request_payout(10, NULL, NULL)->>'code', 'PENDING_EXISTS',
  'door: a second request while one is pending is refused');

-- 1022: the gate is live, not only commented. A merchant is not the owner, so
-- review refuses before it reads the request it was handed.
SELECT is(public.admin_review_payout((SELECT r1 FROM _tNNNN), true, NULL)->>'code', 'FORBIDDEN',
  'gate: a non-owner cannot approve a payout');

-- 1023: the caps are carried and they fire. They are checked before the balance,
-- so a merchant with a pending request in front of them still gets the cap answer.
SELECT is(public.merchant_request_payout(public._payout_request_limit() + 1, NULL, NULL)->>'code',
  'OVER_REQUEST_LIMIT', 'cap: an amount above 1023''s request limit is refused');
SELECT is((public.merchant_request_payout(public._payout_request_limit() + 1, NULL, NULL)->>'limit')::numeric,
  public._payout_request_limit(), 'cap: the refusal names the limit it applied');

-- ── approval reserves and does not debit ────────────────────────────────────
SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.admin_review_payout((SELECT r1 FROM _tNNNN), true, NULL)->>'status', 'approved',
  'review: the request is approved');
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _tNNNN)), 100::numeric,
  'review: approval writes no ledger row - the balance is untouched');
-- 971b: the approval records the region that decided it and whose authority that
-- was. Left to the column default ('region') with no region recorded, every approval
-- violates merchant_payout_requests_approved_region_check - the platform owner has no
-- region, so this one is platform authority and must say so.
SELECT is((SELECT authority_level FROM public.merchant_payout_requests WHERE id = (SELECT r1 FROM _tNNNN)),
  'platform', 'review: the approval records whose authority approved it, not the column default');

SELECT pg_temp.as_user((SELECT m1u FROM _tNNNN));
SELECT is(public.merchant_request_payout(10, NULL, NULL)->>'code', 'PENDING_EXISTS',
  'door: an APPROVED request still holds the money (the rule covers pending and approved)');

-- ── the settled state: reference required, debit split, paid only from approved ──
SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.admin_mark_payout_paid((SELECT r1 FROM _tNNNN), 'transfer sent')->>'code', 'REFERENCE_REQUIRED',
  'paid: no reference, no settled state');
SELECT is(public.admin_mark_payout_paid((SELECT r1 FROM _tNNNN), 'transfer sent', '   ')->>'code', 'REFERENCE_REQUIRED',
  'paid: a blank reference is not a reference');

-- A pending row cannot be marked paid: unapproved money must never be debited.
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status)
  VALUES ((SELECT m2 FROM _tNNNN), 10, (SELECT m2u FROM _tNNNN), 'pending');
SELECT is(public.admin_mark_payout_paid((SELECT id FROM public.merchant_payout_requests
                                          WHERE merchant_id = (SELECT m2 FROM _tNNNN)
                                            AND status = 'pending'), 'x', 'TRX-0')->>'code',
  'INVALID_STATE', 'paid: only an approved request can be marked paid');

SELECT is(public.admin_mark_payout_paid((SELECT r1 FROM _tNNNN), 'transfer sent', 'TRX-1')->>'ok',
  'true', 'paid: an approved request with a reference settles');
SELECT is(public.admin_mark_payout_paid((SELECT r1 FROM _tNNNN), 'again', 'TRX-1')->>'code', 'INVALID_STATE',
  'paid: settling twice is refused');
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _tNNNN)), 0::numeric,
  'paid: earnings are debited by the 100 that was there');
SELECT is((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = (SELECT m1 FROM _tNNNN)), 20::numeric,
  'paid: the remainder comes out of compensations (50 - 30)');
SELECT is((SELECT sum(-amount) FROM public.merchant_cash_ledger
            WHERE merchant_id = (SELECT m1 FROM _tNNNN) AND kind = 'payout'), 30::numeric,
  'paid: the compensations debit is a kind=payout row, so the screen can show it');
SELECT is((SELECT status || '|' || reference || '|' || paid_earnings_part || '|' || paid_cash_part
             FROM public.merchant_payout_requests WHERE id = (SELECT r1 FROM _tNNNN)),
  'paid|TRX-1|100.00|30.00', 'paid: the row carries the reference and how much each ledger gave');
SELECT is((SELECT count(*) FROM public.merchant_ledger
            WHERE payout_request_id = (SELECT r1 FROM _tNNNN)
              AND entry_type = 'debit' AND amount = 100), 1::bigint,
  'paid: the earnings debit names its payout in a column, not in a description');

-- ── a request debited at approval is not debited again when it is paid ──────
-- Before NNNN the debit was written at approval, so an approved row from that time
-- arrives at mark-paid with its money already out of earnings. Writing a second debit
-- would take the payout twice, and the cap does not stop it: available is already
-- reduced by the first debit, so a merchant with other money passes.
CREATE TEMP TABLE _tNNNNb AS
  SELECT gen_random_uuid() AS m4u, gen_random_uuid() AS m4, gen_random_uuid() AS r3;
GRANT SELECT ON _tNNNNb TO anon, authenticated;
INSERT INTO auth.users(id, email) SELECT m4u, m4u::text||'@example.invalid' FROM _tNNNNb;
-- ON CONFLICT is not redundant and must not be removed: auth.users carries
-- on_auth_user_created, an AFTER INSERT trigger running handle_new_user(), which writes the
-- public.users row itself. This insert carries the profile's real values, so the conflict arm
-- is what makes it an upsert rather than the duplicate key the pgTAP job reported here. Every
-- fixture in this file carries the same arm at its own insert, for the same reason: without it
-- the second insert the trigger makes for you is the duplicate, and the block dies before any
-- assertion in it runs.
INSERT INTO public.users(id, email, full_name, role)
  SELECT m4u, m4u::text||'@example.invalid', 'Shop Four Owner', 'merchant' FROM _tNNNNb
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  SELECT m4, m4u, 'Payout Shop Four', 15, 20, 'active', true FROM _tNNNNb;
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m4, 'credit', 100, 'EGP', 'order earnings', (SELECT o FROM _tNNNN) FROM _tNNNNb;
-- The approval-time debit, as pre-NNNN code wrote it: prose, no column.
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m4, 'debit', 40, 'EGP', 'Payout request ' || r3::text, (SELECT o FROM _tNNNN) FROM _tNNNNb;
INSERT INTO public.merchant_payout_requests(id, merchant_id, amount, requested_by, status, authority_level,
                                            reviewed_by, reviewed_at)
  SELECT r3, m4, 40, m4u, 'approved', 'platform', (SELECT o FROM _tNNNN), now() FROM _tNNNNb;

-- The balance is the assertion, not the row. The approval debit took the 40 out of
-- earnings when it was written, so the merchant stands at 60 before the payment. If
-- paying this row debited it again the merchant would be at 20, and a row count alone
-- would have to be read and trusted to see it.
SELECT is((SELECT earnings FROM public.account_wallet_balances
            WHERE account_id = (SELECT m4 FROM _tNNNNb)), 60::numeric,
  'paid twice-guard: earnings are 60 before the payment, because approval already debited 40 of 100');

SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.admin_mark_payout_paid((SELECT r3 FROM _tNNNNb), 'transfer sent', 'TRX-4')->>'ok', 'true',
  'paid twice-guard: a request already debited at approval is paid');
SELECT is((SELECT count(*) FROM public.merchant_ledger
            WHERE merchant_id = (SELECT m4 FROM _tNNNNb) AND entry_type = 'debit'), 1::bigint,
  'paid twice-guard: exactly one debit for the payout, not two');
SELECT is((SELECT sum(amount) FROM public.merchant_ledger
            WHERE merchant_id = (SELECT m4 FROM _tNNNNb) AND entry_type = 'debit'), 40::numeric,
  'paid twice-guard: the payout is debited once, for its amount');
SELECT is((SELECT payout_request_id FROM public.merchant_ledger
            WHERE merchant_id = (SELECT m4 FROM _tNNNNb) AND entry_type = 'debit'),
          (SELECT r3 FROM _tNNNNb),
  'paid twice-guard: the pre-NNNN debit is stamped, so prose is no longer needed to find it');
SELECT is((SELECT paid_earnings_part FROM public.merchant_payout_requests WHERE id = (SELECT r3 FROM _tNNNNb)),
  40::numeric, 'paid twice-guard: the split records what was debited, not a fresh reading');
SELECT is((SELECT earnings FROM public.account_wallet_balances
            WHERE account_id = (SELECT m4 FROM _tNNNNb)), 60::numeric,
  'paid twice-guard: paying it leaves earnings at 60 - the money moved once, at approval, and not again here');

-- ── a debit larger than its request is refused, not paid against ────────────
-- The other half of the same guard. A debit bigger than the payout is not this
-- function's to interpret: paying it would hand over less than the row says, and
-- crediting it back would mint the difference. So the caller is refused by name,
-- with both figures, and nothing is written.
CREATE TEMP TABLE _tNNNNc AS
  SELECT gen_random_uuid() AS m5u, gen_random_uuid() AS m5, gen_random_uuid() AS r4;
GRANT SELECT ON _tNNNNc TO anon, authenticated;
INSERT INTO auth.users(id, email) SELECT m5u, m5u::text||'@example.invalid' FROM _tNNNNc;
INSERT INTO public.users(id, email, full_name, role)
  SELECT m5u, m5u::text||'@example.invalid', 'Shop Five Owner', 'merchant' FROM _tNNNNc
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  SELECT m5, m5u, 'Payout Shop Five', 15, 20, 'active', true FROM _tNNNNc;
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m5, 'credit', 100, 'EGP', 'order earnings', (SELECT o FROM _tNNNN) FROM _tNNNNc;
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m5, 'debit', 60, 'EGP', 'Payout request ' || r4::text, (SELECT o FROM _tNNNN) FROM _tNNNNc;
INSERT INTO public.merchant_payout_requests(id, merchant_id, amount, requested_by, status, authority_level,
                                            reviewed_by, reviewed_at)
  SELECT r4, m5, 40, m5u, 'approved', 'platform', (SELECT o FROM _tNNNN), now() FROM _tNNNNc;

SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.admin_mark_payout_paid((SELECT r4 FROM _tNNNNc), 'transfer sent', 'TRX-5')->>'code',
  'LEDGER_AMOUNT_MISMATCH',
  'amount mismatch: a debit larger than its request is refused by name');
SELECT is(public.admin_mark_payout_paid((SELECT r4 FROM _tNNNNc), 'transfer sent', 'TRX-5')->>'debited', '60',
  'amount mismatch: a second attempt is refused the same way, carrying the figure it found');
SELECT is((SELECT count(*) FROM public.merchant_ledger
            WHERE merchant_id = (SELECT m5 FROM _tNNNNc) AND entry_type = 'debit'), 1::bigint,
  'amount mismatch: and it writes no row of its own');
SELECT is((SELECT status FROM public.merchant_payout_requests WHERE id = (SELECT r4 FROM _tNNNNc)), 'approved',
  'amount mismatch: the row stays approved for a person to reconcile');
SELECT is((SELECT earnings FROM public.account_wallet_balances
            WHERE account_id = (SELECT m5 FROM _tNNNNc)), 40::numeric,
  'amount mismatch: earnings are untouched at 40');

-- ── a debit nobody can match is refused, not debited twice ──────────────────
-- The two keys match by column or by prose. A hand-written debit worded differently
-- matches neither, and concluding "no debit" would write the second one. Every writer
-- in the repository writes 'Payout request ' || id, so this shape comes from a person,
-- not from code - and the rollback's own message asks a person to write one.
CREATE TEMP TABLE _tNNNNc2 AS
  SELECT gen_random_uuid() AS m5u, gen_random_uuid() AS m5, gen_random_uuid() AS r4;
GRANT SELECT ON _tNNNNc2 TO anon, authenticated;
INSERT INTO auth.users(id, email) SELECT m5u, m5u::text||'@example.invalid' FROM _tNNNNc2;
INSERT INTO public.users(id, email, full_name, role)
  SELECT m5u, m5u::text||'@example.invalid', 'Shop Five Owner', 'merchant' FROM _tNNNNc2
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  SELECT m5, m5u, 'Payout Shop Five', 15, 20, 'active', true FROM _tNNNNc2;
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m5, 'credit', 100, 'EGP', 'order earnings', (SELECT o FROM _tNNNN) FROM _tNNNNc2;
-- Same amount, same currency, no request id, prose this file does not recognise.
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m5, 'debit', 40, 'EGP', 'Correction for payout, May statement', (SELECT o FROM _tNNNN) FROM _tNNNNc2;
INSERT INTO public.merchant_payout_requests(id, merchant_id, amount, requested_by, status, authority_level,
                                            reviewed_by, reviewed_at)
  SELECT r4, m5, 40, m5u, 'approved', 'platform', (SELECT o FROM _tNNNN), now() FROM _tNNNNc2;

SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.admin_mark_payout_paid((SELECT r4 FROM _tNNNNc2), 'transfer sent', 'TRX-5')->>'code',
  'PAYOUT_DEBIT_AMBIGUOUS',
  'ambiguous debit: an unmatched debit of the same amount stops the payment by name');
SELECT is((SELECT count(*) FROM public.merchant_ledger
            WHERE merchant_id = (SELECT m5 FROM _tNNNNc2) AND entry_type = 'debit'), 1::bigint,
  'ambiguous debit: and no second debit is written while the question is open');

-- ── a row paid partly from compensations is refused on the way back ─────────
-- The rollback drops the split columns and the reversal it restores credits the whole
-- amount to earnings: the compensations part would never be returned, and earnings
-- would be credited with money they never paid. Counted apart from the paid rows with
-- no debit, because the money did leave through a ledger - the hazard is the return.
CREATE TEMP TABLE _tNNNNd AS
  SELECT gen_random_uuid() AS m6u, gen_random_uuid() AS m6, gen_random_uuid() AS r5;
GRANT SELECT ON _tNNNNd TO anon, authenticated;
INSERT INTO auth.users(id, email) SELECT m6u, m6u::text||'@example.invalid' FROM _tNNNNd;
INSERT INTO public.users(id, email, full_name, role)
  SELECT m6u, m6u::text||'@example.invalid', 'Shop Six Owner', 'merchant' FROM _tNNNNd
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  SELECT m6, m6u, 'Payout Shop Six', 15, 20, 'active', true FROM _tNNNNd;
CREATE TEMP TABLE _g46 AS
  SELECT pg_temp.guard_num('paid request\(s\), ([0-9.]+) in total, were paid partly') AS v;
INSERT INTO public.merchant_payout_requests(id, merchant_id, amount, requested_by, status, authority_level,
                                            reference, paid_earnings_part, paid_cash_part, reviewed_by, reviewed_at)
  SELECT r5, m6, 100, m6u, 'paid', 'platform', 'TRX-6', 40, 60, (SELECT o FROM _tNNNN), now() FROM _tNNNNd;

SELECT is(pg_temp.guard_num('paid request\(s\), ([0-9.]+) in total, were paid partly')
          - (SELECT v FROM _g46), 60::numeric,
  'split-paid: the rollback names the compensations part it cannot return');
-- like() with three arguments does not exist in the pgTAP this job installs: the call
-- raised "function like(text, unknown, unknown) does not exist", which is a missing
-- function rather than a failed assertion, so the file never reached a verdict on it. The
-- predicate and the description are unchanged and the phrase is the pattern's, verbatim;
-- only the function expressing it moved. The four like() calls in this file were the only
-- ones in the suite, so nothing else had ever proved the three-argument form worked.
SELECT ok(position('a rollback is not a reason to hand a merchant their payout again'
                   in public._payout_rollback_refusal()) > 0,
  'split-paid: and refuses the reverse-to-clear exit, because it returns money the bank may have paid');

-- ── the settled state cannot be written without its evidence ────────────────
SELECT pg_temp.must_fail($t$
  UPDATE public.merchant_payout_requests SET reference = NULL WHERE id = (SELECT r1 FROM _tNNNN)
$t$, 'paid row without a reference');
SELECT pg_temp.must_fail($t$
  UPDATE public.merchant_payout_requests SET paid_earnings_part = 1, paid_cash_part = 1
   WHERE id = (SELECT r1 FROM _tNNNN)
$t$, 'paid row whose split does not add up to the amount');

-- ── reversal gives back exactly what was debited ────────────────────────────
SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.admin_reverse_payout((SELECT r1 FROM _tNNNN), 'bank rejected the transfer')->>'status',
  'reversed', 'reverse: a paid payout lands reversed');
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _tNNNN)), 100::numeric,
  'reverse: earnings are back');
SELECT is((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = (SELECT m1 FROM _tNNNN)), 50::numeric,
  'reverse: compensations are back');

-- 1023: the daily cap, fired through a row this file did not create. The door has
-- to refuse a day that is already over the limit whatever path put the money there.
SELECT lives_ok($t$
DO $f$
DECLARE
  m13u uuid := 'NNNN0000-0000-4000-8000-00000000d13a';
  m13  uuid := 'NNNN0000-0000-4000-8000-000000000d13';
BEGIN
  INSERT INTO auth.users(id, email) VALUES (m13u, m13u::text||'@example.invalid');
  INSERT INTO public.users(id, email, full_name, role)
    VALUES (m13u, m13u::text||'@example.invalid', 'Shop Thirteen Owner', 'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m13, m13u, 'Payout Shop Thirteen', 15, 20, 'active', true);
  INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status)
    VALUES (m13, public._payout_daily_limit() - 1000, m13u, 'pending');
END $f$;
$t$, 'cap fixture: a day already committed just under the daily limit');

SELECT pg_temp.as_user('NNNN0000-0000-4000-8000-00000000d13a'::uuid);
SELECT is(public.merchant_request_payout(2000, NULL, NULL)->>'code', 'OVER_DAILY_LIMIT',
  'cap: a request that would take the day over 1023''s limit is refused');

-- An approved request that was never debited cancels without a ledger row.
SELECT pg_temp.as_user((SELECT m1u FROM _tNNNN));
SELECT is(public.merchant_request_payout(50, NULL, NULL)->>'ok', 'true',
  'reverse fixture: a second request at the cap');
UPDATE _tNNNN SET r2 = (SELECT id FROM public.merchant_payout_requests
                         WHERE merchant_id = (SELECT m1 FROM _tNNNN) AND status = 'pending');
SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.admin_review_payout((SELECT r2 FROM _tNNNN), true, NULL)->>'status', 'approved',
  'reverse fixture: the second request is approved and undebited');
SELECT is(public.admin_reverse_payout((SELECT r2 FROM _tNNNN), 'merchant asked to stop')->>'status',
  'rejected', 'reverse: an undebited approval is withdrawn, not credited');
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _tNNNN)), 100::numeric,
  'reverse: withdrawing an undebited approval writes no ledger row');

-- A row approved before NNNN does carry its approve-time debit: reversing it credits.
-- The row carries authority_level 'platform' and a reviewed_at because two constraints
-- installed after the state it imitates require them: 971's approved-region check
-- (status <> 'approved' OR region_authority_id IS NOT NULL OR authority_level = 'platform')
-- and 1023's approved_reviewed (status <> 'approved' OR reviewed_at IS NOT NULL). Neither
-- is about the debit this fixture exists to imitate, and neither is an assertion being
-- relaxed: a legacy approved row on a database that has run 971 and 1023 does carry both.
-- reviewed_at is yesterday because that is what "approved before NNNN" means, and today's
-- usage must not gain 40 from a row that was approved before the day it is read on.
-- The authority value cannot move the path either: admin_reverse_payout reads
-- region_authority_id only inside IF NOT _is_owner_uid(auth.uid()), and the reversal below
-- runs as o, whose role is 'owner'. So these two columns are read by 971's CHECK and by
-- nothing else here.
CREATE TEMP TABLE _g58 AS
  SELECT pg_temp.guard_num('([0-9]+) approved request\(s\)') AS v;
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status,
                                            authority_level, reviewed_at)
  VALUES ((SELECT m1 FROM _tNNNN), 40, (SELECT m1u FROM _tNNNN), 'approved',
          'platform', now() - interval '1 day');
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT (SELECT m1 FROM _tNNNN), 'debit', 40, 'EGP',
         'Payout request ' || id::text, (SELECT o FROM _tNNNN)
    FROM public.merchant_payout_requests
   WHERE merchant_id = (SELECT m1 FROM _tNNNN) AND status = 'approved' AND amount = 40;
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _tNNNN)), 60::numeric,
  'reverse fixture: the legacy approve-time debit is in the ledger');
-- The other arm of the rollback guard: a request approved before NNNN is
-- reconciled by the description prose, because its debit row carries no
-- payout_request_id. That is the shape the restored code writes.
-- A delta of zero, not an empty message: this row must not move the census at all, because
-- its debit is matched by prose. The absolute message is never empty by this point in the
-- file, and asserting that it was would have been asserting the wrong thing entirely.
SELECT is(pg_temp.guard_num('([0-9]+) approved request\(s\)') - (SELECT v FROM _g58), 0::numeric,
  'rollback guard: a request approved before NNNN is reconciled by its description');
SELECT is(public.admin_reverse_payout((SELECT id FROM public.merchant_payout_requests
                                        WHERE merchant_id = (SELECT m1 FROM _tNNNN) AND status = 'approved' AND amount = 40),
                                      'legacy row, transfer never sent')->>'status',
  'reversed', 'reverse: a legacy approved row is credited back because its debit exists');
SELECT is((SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
             FROM public.merchant_ledger WHERE merchant_id = (SELECT m1 FROM _tNNNN)), 100::numeric,
  'reverse: the legacy debit is undone exactly');

-- ── one door: the cash door refuses by name, its review still drains ────────
SELECT pg_temp.as_user((SELECT m1u FROM _tNNNN));
SELECT is(public.merchant_request_cash_payout(200, 'CIB 1234', NULL)->>'code', 'USE_MERCHANT_PAYOUT',
  'cash door: a new request is refused with a code a caller can act on');
SELECT is(public.merchant_request_cash_payout(200, 'CIB 1234', NULL)->>'moved_to', 'merchant_request_payout',
  'cash door: the refusal names the door that replaced it');

INSERT INTO public.merchant_cash_payout_requests(merchant_id, amount, account, requested_by, status)
  VALUES ((SELECT m1 FROM _tNNNN), 20, 'CIB 1234', (SELECT m1u FROM _tNNNN), 'pending');
SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.owner_review_merchant_cash_payout((SELECT id FROM public.merchant_cash_payout_requests
                                                     WHERE merchant_id = (SELECT m1 FROM _tNNNN) AND status = 'pending'),
                                                   true, 'in-flight request from before NNNN')->>'status',
  'approved', 'cash door: a request filed before NNNN still drains');
SELECT is((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = (SELECT m1 FROM _tNNNN)), 30::numeric,
  'cash door: the drain debits the compensations balance it was filed against');

-- ── 1022 is carried by every door this file re-emits ───────────────────────
SELECT is((SELECT count(*) FROM unnest(ARRAY[
    'public.admin_review_payout(uuid,boolean,text)',
    'public.admin_reverse_payout(uuid,text)',
    'public.admin_mark_payout_paid(uuid,text,text)',
    'public.admin_list_payout_requests(text,integer)']) AS f
    WHERE position('-- 1022: owner only' in pg_get_functiondef(f::regprocedure)) > 0), 4::bigint,
  'carry: all four payout doors still carry 1022''s owner-only gate');

-- ── the rollback's refusal, and the two ways a request is reconciled ────────
-- An approved request with no ledger row is exactly what the rollback refuses on,
-- and it is the state NNNN leaves behind when it is rolled back: approved, never
-- debited, while the restored code reads every approval as debited.
-- The row carries authority_level and a reviewed_at for the same reason as the legacy row
-- above: 971's approved-region check and 1023's approved_reviewed both refuse an approved
-- row without them, and neither constraint is about the state being imitated here, which is
-- approved and never debited.
CREATE TEMP TABLE _g66 AS
  SELECT pg_temp.guard_num('([0-9]+) approved request\(s\)') AS n,
         pg_temp.guard_num('[0-9]+ approved request\(s\), ([0-9.]+) in total') AS amt;
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status,
                                            authority_level, reviewed_at)
  VALUES ((SELECT m1 FROM _tNNNN), 10, (SELECT m1u FROM _tNNNN), 'approved',
          'platform', now());
SELECT is(pg_temp.guard_num('([0-9]+) approved request\(s\)') - (SELECT n FROM _g66), 1::numeric,
  'rollback guard: an approved request with no ledger row is counted');
SELECT is(pg_temp.guard_num('[0-9]+ approved request\(s\), ([0-9.]+) in total')
          - (SELECT amt FROM _g66), 10::numeric,
  'rollback guard: and it is counted with its money');

-- A paid request paid from earnings carries a debit that names it by column, so it
-- is reconciled, and it has no compensations part to exempt it.
-- The guard prints two sentences that both begin "N paid request(s), M in total," - the
-- split branch's first, then the paid branch's - and regexp_match returns the FIRST match.
-- A pattern without the branch's own trailing words measures the split sentence and reports
-- a true number about a different branch, so each snapshot below anchors on
-- "carry no earnings debit" to measure this one. Same family as the LIKE pattern that
-- tested for the letter S and the line-based splitter that cut function bodies: an
-- instrument that normalises its input and then reports on itself.
CREATE TEMP TABLE _g67 AS SELECT pg_temp.guard_num('([0-9]+) paid request\(s\), [0-9.]+ in total, carry no earnings debit') AS v;
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status, reference, paid_earnings_part, paid_cash_part)
  VALUES ((SELECT m3 FROM _tNNNN), 10, (SELECT m3u FROM _tNNNN), 'paid', 'TRX-EARN', 10, 0);
UPDATE _tNNNN SET r2 = (SELECT id FROM public.merchant_payout_requests WHERE reference = 'TRX-EARN');
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by, payout_request_id)
  VALUES ((SELECT m3 FROM _tNNNN), 'debit', 10, 'EGP',
          'Payout request ' || (SELECT r2 FROM _tNNNN)::text, (SELECT o FROM _tNNNN), (SELECT r2 FROM _tNNNN));
SELECT is(pg_temp.guard_num('([0-9]+) paid request\(s\), [0-9.]+ in total, carry no earnings debit') - (SELECT v FROM _g67), 0::numeric,
  'rollback guard: a paid request whose earnings debit names it is not reported');

-- A request paid entirely from compensations writes no merchant_ledger row at all:
-- the money left through merchant_cash_ledger under kind 'payout'. Counting it would
-- refuse a database with nothing wrong with it, so the guard exempts it.
CREATE TEMP TABLE _g68 AS SELECT pg_temp.guard_num('([0-9]+) paid request\(s\), [0-9.]+ in total, carry no earnings debit') AS v;
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status, reference, paid_earnings_part, paid_cash_part)
  VALUES ((SELECT m3 FROM _tNNNN), 10, (SELECT m3u FROM _tNNNN), 'paid', 'TRX-CASH', 0, 10);
SELECT is(pg_temp.guard_num('([0-9]+) paid request\(s\), [0-9.]+ in total, carry no earnings debit') - (SELECT v FROM _g68), 0::numeric,
  'rollback guard: a request paid only from compensations is not reported');

-- The fifth state, and the one the migration's own reversal raises on: PAID with
-- nothing debited anywhere and no compensations part either. The money has gone and
-- no row records where it came from. That is a bug rather than a debit waiting to be
-- written, which is why the guard's message counts it separately from the approved
-- rows and why no repair statement covers it.
-- The split is written even though the row imitates one from before NNNN, because
-- NNNN's paid_split_complete_check refuses any new paid row without one and a constraint
-- cannot be old for a single insert. The split is not what the assertion below reads: the
-- row still has a reference and no ledger row behind it, which is the "paid, nothing
-- debited" population the guard counts apart.
CREATE TEMP TABLE _g69 AS
  SELECT pg_temp.guard_num('([0-9]+) paid request\(s\), [0-9.]+ in total, carry no earnings debit') AS n,
         pg_temp.guard_num('[0-9]+ paid request\(s\), ([0-9.]+) in total, carry no earnings debit') AS amt;
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status, reference,
                                            paid_earnings_part, paid_cash_part)
  VALUES ((SELECT m3 FROM _tNNNN), 5, (SELECT m3u FROM _tNNNN), 'paid', 'TRX-GONE', 5, 0);
SELECT is(pg_temp.guard_num('([0-9]+) paid request\(s\), [0-9.]+ in total, carry no earnings debit') - (SELECT n FROM _g69), 1::numeric,
  'rollback guard: a paid row with nothing debited is counted apart');
SELECT is(pg_temp.guard_num('[0-9]+ paid request\(s\), ([0-9.]+) in total, carry no earnings debit')
          - (SELECT amt FROM _g69), 5::numeric,
  'rollback guard: and it is counted with its own total');
SELECT ok(position('merchant_cash_ledger' in public._payout_rollback_refusal()) > 0,
  'rollback guard: says where the money could have left, so a person can go and look');
SELECT ok(position('will not touch them' in public._payout_rollback_refusal()) > 0,
  'rollback guard: says the repair does not cover a paid row');
SELECT ok(position('kind ''payout''' in public._payout_rollback_refusal()) > 0,
  'rollback guard: names the compensations rows to check');

-- ── the admin list shows both figures, and the cap is the door's own ────────
-- 1748: the list returned the earnings figure under the name merchant_balance,
-- which an admin reads as the number he can approve. The cap is a different
-- quantity - it differs from earnings by the dues - so the list now returns both
-- and the cap is the one the doors apply.
SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
-- THREE ASSERTIONS STOOD HERE AND WERE REMOVED, not weakened:
--   'list: the earnings figure is not returned under a balance name'
--   'list: the cap is computable for this shop, so the column is a number'
--   'list: the cap beside the request is the cap the door applies'
-- They asserted that admin_list_payout_requests returns payout_cap and payout_cap_code and
-- no merchant_balance. No migration has ever returned either column: the five files that
-- define this function (458, 557, 601, 610, NNNN) contain zero occurrences between them, and
-- the body installed by NNNN - the same commit, c91b3ccf, that wrote these assertions -
-- returns merchant_balance. The merchant payout cap was specified in issue 1748 and never
-- implemented in any migration. Removed rather than rewritten so that nothing here reads as
-- the original claim being satisfied; if 1748 is built, its own test belongs beside it.

-- ── a mixed paid row with no earnings debit is named by both counts ─────────
-- The exemption used to cover any paid row with a cash part. It covers only a row
-- paid wholly from compensations now, so a mixed row owes its earnings debit and is
-- counted by the paid branch; the split branch names it too, for the compensations it
-- cannot return. Two reasons, two counts, one row - and they agree.
CREATE TEMP TABLE _g75 AS
  SELECT pg_temp.guard_num('([0-9]+) paid request\(s\), [0-9.]+ in total, carry no earnings debit') AS pn,
         pg_temp.guard_num('[0-9]+ paid request\(s\), ([0-9.]+) in total, carry no earnings debit') AS pa,
         pg_temp.guard_num('([0-9]+) paid request\(s\), [0-9.]+ in total, were paid partly') AS sn,
         pg_temp.guard_num('[0-9]+ paid request\(s\), ([0-9.]+) in total, were paid partly') AS sa;
CREATE TEMP TABLE _tNNNNe AS
  SELECT gen_random_uuid() AS m7u, gen_random_uuid() AS m7, gen_random_uuid() AS r6;
GRANT SELECT ON _tNNNNe TO anon, authenticated;
INSERT INTO auth.users(id, email) SELECT m7u, m7u::text||'@example.invalid' FROM _tNNNNe;
INSERT INTO public.users(id, email, full_name, role)
  SELECT m7u, m7u::text||'@example.invalid', 'Shop Seven Owner', 'merchant' FROM _tNNNNe
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  SELECT m7, m7u, 'Payout Shop Seven', 15, 20, 'active', true FROM _tNNNNe;
INSERT INTO public.merchant_payout_requests(id, merchant_id, amount, requested_by, status, authority_level,
                                            reference, paid_earnings_part, paid_cash_part, reviewed_by, reviewed_at)
  SELECT r6, m7, 100, m7u, 'paid', 'platform', 'TRX-7', 40, 60, (SELECT o FROM _tNNNN), now() FROM _tNNNNe;

-- Two assertions, because the census is whole-table: the mixed row is one row counted by
-- both branches, so what is asserted is the delta the row adds to each count, not the
-- total the message happens to print. An absolute total here can only pass while the
-- table holds exactly the rows this author had in mind, and the earlier fixtures are
-- still in it.
SELECT is(
  (pg_temp.guard_num('([0-9]+) paid request\(s\), [0-9.]+ in total, carry no earnings debit') - (SELECT pn FROM _g75))::text || '/' ||
  (pg_temp.guard_num('([0-9]+) paid request\(s\), [0-9.]+ in total, were paid partly') - (SELECT sn FROM _g75))::text,
  '1/1',
  'mixed row: counted once by the paid branch as owing an earnings debit, and once by the split branch for the compensations it cannot return');
SELECT is(
  (pg_temp.guard_num('[0-9]+ paid request\(s\), ([0-9.]+) in total, carry no earnings debit') - (SELECT pa FROM _g75))::numeric(12,2)::text || '/' ||
  (pg_temp.guard_num('[0-9]+ paid request\(s\), ([0-9.]+) in total, were paid partly') - (SELECT sa FROM _g75))::numeric(12,2)::text,
  '100.00/60.00',
  'mixed row: and each branch counts its own part, 100 owing and 60 it cannot return');

-- ── refusals the door and the table must give ───────────────────────────────
-- 7: an amount with a third decimal cannot be stored as a numeric(12,2) split, so it is
-- refused at the door rather than failing the split check after the transfer.
-- 16: a reference of tabs and newlines is not a reference, at the RPC and at the table.
-- 6: a paid row written now must carry both split components, not one.
CREATE TEMP TABLE _tNNNNf AS
  SELECT gen_random_uuid() AS m8u, gen_random_uuid() AS m8, gen_random_uuid() AS r7;
GRANT SELECT ON _tNNNNf TO anon, authenticated;
INSERT INTO auth.users(id, email) SELECT m8u, m8u::text||'@example.invalid' FROM _tNNNNf;
INSERT INTO public.users(id, email, full_name, role)
  SELECT m8u, m8u::text||'@example.invalid', 'Shop Eight Owner', 'merchant' FROM _tNNNNf
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  SELECT m8, m8u, 'Payout Shop Eight', 15, 20, 'active', true FROM _tNNNNf;
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m8, 'credit', 100, 'EGP', 'order earnings', (SELECT o FROM _tNNNN) FROM _tNNNNf;
INSERT INTO public.merchant_payout_requests(id, merchant_id, amount, requested_by, status, authority_level,
                                            reviewed_by, reviewed_at)
  SELECT r7, m8, 40, m8u, 'approved', 'platform', (SELECT o FROM _tNNNN), now() FROM _tNNNNf;

SELECT pg_temp.as_user((SELECT m8u FROM _tNNNNf));
SELECT is(public.merchant_request_payout(10.001, NULL, NULL)->>'code', 'AMOUNT_PRECISION',
  'door: an amount the split cannot store is refused, not rounded');

SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.admin_mark_payout_paid((SELECT r7 FROM _tNNNNf), 'sent', E'\t \n')->>'code',
  'REFERENCE_REQUIRED',
  'paid: a reference of tabs and newlines is not a reference');
SELECT pg_temp.must_fail($t$
  INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status, authority_level,
                                              reference, paid_earnings_part)
    SELECT m8, 10, m8u, 'paid', 'platform', 'TRX-8', 10 FROM _tNNNNf
$t$, 'paid row with a missing split component');

-- The table boundary is a different claim from the door's, and it is the one the regex
-- reference constraint makes: a direct write - psql, service_role, a later migration -
-- must not be able to store a tab as a reference either. This is the case that was red
-- while NNNN's replacement guard used LIKE '%\S%' and never installed the regex version.
SELECT pg_temp.must_fail($t$
  INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status, authority_level,
                                              reference, paid_earnings_part, paid_cash_part)
    SELECT m8, 10, m8u, 'paid', 'platform', E'\t', 10, 0 FROM _tNNNNf
$t$, 'paid row whose reference is a tab, written directly at the table');

-- ── a legacy debit for less than its request is refused, not topped up ──────
-- The alternative is to take the difference from compensations, which spends a second
-- ledger nobody decided to spend, or to mark the row paid against a ledger that does not
-- match the transfer. Both are worse than a stop that names the two figures.
CREATE TEMP TABLE _tNNNNg AS
  SELECT gen_random_uuid() AS m9u, gen_random_uuid() AS m9, gen_random_uuid() AS r8;
GRANT SELECT ON _tNNNNg TO anon, authenticated;
INSERT INTO auth.users(id, email) SELECT m9u, m9u::text||'@example.invalid' FROM _tNNNNg;
INSERT INTO public.users(id, email, full_name, role)
  SELECT m9u, m9u::text||'@example.invalid', 'Shop Nine Owner', 'merchant' FROM _tNNNNg
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  SELECT m9, m9u, 'Payout Shop Nine', 15, 20, 'active', true FROM _tNNNNg;
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m9, 'credit', 200, 'EGP', 'order earnings', (SELECT o FROM _tNNNN) FROM _tNNNNg;
-- The legacy debit: 40 for a 100 request, worded the way the old code wrote it.
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m9, 'debit', 40, 'EGP', 'Payout request ' || r8::text, (SELECT o FROM _tNNNN) FROM _tNNNNg;
INSERT INTO public.merchant_payout_requests(id, merchant_id, amount, requested_by, status, authority_level,
                                            reviewed_by, reviewed_at)
  SELECT r8, m9, 100, m9u, 'approved', 'platform', (SELECT o FROM _tNNNN), now() FROM _tNNNNg;

SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.admin_mark_payout_paid((SELECT r8 FROM _tNNNNg), 'sent', 'TRX-9')->>'code',
  'LEDGER_DEBIT_SHORT', 'short legacy debit: refused by name, with both figures');
SELECT is((SELECT count(*) FROM public.merchant_ledger
            WHERE merchant_id = (SELECT m9 FROM _tNNNNg) AND entry_type = 'debit'), 1::bigint,
  'short legacy debit: and nothing is topped up or written a second time');

-- 1052's shape: the assertion above is the behaviour, this is the other half. The
-- code the behaviour reads has to be in the body that answers, and the path NNNN
-- deleted has to be gone - otherwise a later file can re-emit this body with the
-- old guard restored and the case at 537 would still pass on the new code path.
-- The absence half searches for the quoted literal, not the bare word, because this
-- body forwards v_cap ->> 'code' from _merchant_payout_cap: a bare-word absence
-- would pin today's upstream rather than this file's decision, and would fire the
-- first time that function legitimately grew a code. Today it returns only
-- FIGURES_UNAVAILABLE, DUES_UNKNOWN and OK.
-- Presence is a bare substring and absence is a quoted literal on purpose: absence
-- must only fire on a literal this body writes, while presence looks for the code the
-- function emits however it is written. Harmonising the two forms breaks the one that
-- matters - a bare-substring absence check would fire on a code that arrives through
-- the forwarded path without this body ever naming it.
-- Both halves read the definition with its comments stripped. A comment that
-- mentions a code would satisfy a naive presence check against a body that never
-- returns it - 971's file is the live example, where the only surviving mentions of
-- LEDGER_NOT_RECONCILED are comments - and a comment saying the old path was
-- removed would fail a naive absence check on a correct file. One expression, both
-- directions.
SELECT ok(position('LEDGER_DEBIT_SHORT' in x.def) > 0
      AND position('''LEDGER_NOT_RECONCILED''' in x.def) = 0,
  'the installed body carries LEDGER_DEBIT_SHORT and no longer names LEDGER_NOT_RECONCILED')
  FROM (SELECT regexp_replace(
                 pg_get_functiondef('public.admin_mark_payout_paid(uuid,text,text)'::regprocedure),
                 '--[^\n]*', '', 'g') AS def) x;

-- ── a debit in another currency is not this payout's debit ──────────────────
-- The ledger's identity for a debit is merchant + entry_type + currency. Matching on
-- merchant and entry_type alone let a 100 EGP payout adopt a hand-made 100 USD debit
-- as its own: the EGP debit was never written and the row said paid. Both directions
-- are asserted - the paid path must write its own debit, and the reversal must not
-- credit EGP against a USD debit.
CREATE TEMP TABLE _tNNNNh AS
  SELECT gen_random_uuid() AS m10u, gen_random_uuid() AS m10, gen_random_uuid() AS r9,
         gen_random_uuid() AS r10;
GRANT SELECT ON _tNNNNh TO anon, authenticated;
INSERT INTO auth.users(id, email) SELECT m10u, m10u::text||'@example.invalid' FROM _tNNNNh;
INSERT INTO public.users(id, email, full_name, role)
  SELECT m10u, m10u::text||'@example.invalid', 'Shop Ten Owner', 'merchant' FROM _tNNNNh
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  SELECT m10, m10u, 'Payout Shop Ten', 15, 20, 'active', true FROM _tNNNNh;
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m10, 'credit', 200, 'EGP', 'order earnings', (SELECT o FROM _tNNNN) FROM _tNNNNh;
-- The foreign debit, worded exactly the way the code words a payout debit.
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m10, 'debit', 100, 'USD', 'Payout request ' || r9::text, (SELECT o FROM _tNNNN) FROM _tNNNNh;
INSERT INTO public.merchant_payout_requests(id, merchant_id, amount, requested_by, status, authority_level,
                                            reviewed_by, reviewed_at)
  SELECT r9, m10, 100, m10u, 'approved', 'platform', (SELECT o FROM _tNNNN), now() FROM _tNNNNh;

SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.admin_mark_payout_paid((SELECT r9 FROM _tNNNNh), 'sent', 'TRX-10')->>'status',
  'paid', 'foreign-currency debit: the EGP payout still pays');
SELECT is((SELECT count(*) FROM public.merchant_ledger
            WHERE merchant_id = (SELECT m10 FROM _tNNNNh)
              AND entry_type = 'debit' AND currency = 'EGP'), 1::bigint,
  'foreign-currency debit: and the EGP debit is written, not borrowed from the USD row');

-- The reversal side of the same defect: a paid row whose only debit is in another
-- currency must stop, not credit EGP against a USD debit.
INSERT INTO public.merchant_payout_requests(id, merchant_id, amount, requested_by, status, authority_level,
                                            reference, paid_earnings_part, paid_cash_part,
                                            reviewed_by, reviewed_at)
  SELECT r10, m10, 100, m10u, 'paid', 'platform', 'TRX-11', 100, 0, (SELECT o FROM _tNNNN), now()
  FROM _tNNNNh;
-- The debit this row actually has, in the wrong currency, naming THIS request: without
-- it the reversal would refuse because no debit matches r10 at all, and the assertion
-- would pass for a reason that has nothing to do with currency.
INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
  SELECT m10, 'debit', 100, 'USD', 'Payout request ' || r10::text, (SELECT o FROM _tNNNN) FROM _tNNNNh;
SELECT pg_temp.must_fail(format($t$
  SELECT public.admin_reverse_payout(%L, 'wrong currency')
$t$, (SELECT r10 FROM _tNNNNh)), 'foreign-currency debit: reversal refuses to credit EGP', 'P0001');

-- ── a mixed payout reverses without an earnings debit ──────────────────────
-- A row paid partly from compensations whose earnings debit is missing is not the
-- bug the reversal raises on: the raise is for a paid row with no debit AND no cash
-- part. This row's compensations part came from merchant_cash_ledger, so reversing it
-- returns that part to the compensations balance and credits earnings with nothing.
-- Asserted because a review asked for the diagnostic to be narrowed to rows without a
-- cash part: the narrowing is already there, and this is what says so.
CREATE TEMP TABLE _tNNNNi AS
  SELECT gen_random_uuid() AS m11u, gen_random_uuid() AS m11, gen_random_uuid() AS r11;
GRANT SELECT ON _tNNNNi TO anon, authenticated;
INSERT INTO auth.users(id, email) SELECT m11u, m11u::text||'@example.invalid' FROM _tNNNNi;
INSERT INTO public.users(id, email, full_name, role)
  SELECT m11u, m11u::text||'@example.invalid', 'Shop Eleven Owner', 'merchant' FROM _tNNNNi
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  SELECT m11, m11u, 'Payout Shop Eleven', 15, 20, 'active', true FROM _tNNNNi;
INSERT INTO public.merchant_payout_requests(id, merchant_id, amount, requested_by, status, authority_level,
                                            reference, paid_earnings_part, paid_cash_part, reviewed_by, reviewed_at)
  SELECT r11, m11, 100, m11u, 'paid', 'platform', 'TRX-12', 40, 60, (SELECT o FROM _tNNNN), now()
  FROM _tNNNNi;

SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is(public.admin_reverse_payout((SELECT r11 FROM _tNNNNi), 'compensations part returns') ->> 'status',
  'reversed', 'mixed row with no earnings debit: the reversal lets it through');
SELECT is((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = (SELECT m11 FROM _tNNNNi)),
  60::numeric, 'mixed row with no earnings debit: the compensations part comes back to compensations');
SELECT is((SELECT count(*) FROM public.merchant_ledger
            WHERE merchant_id = (SELECT m11 FROM _tNNNNi) AND entry_type = 'credit'), 0::bigint,
  'mixed row with no earnings debit: and earnings are credited with nothing, because nothing was debited');

-- ── the guard's exemption is an exact match, and its failure direction ───────
-- The exemption covers only a row paid WHOLLY from compensations: no earnings part and
-- a cash part equal to the payout. The refusal has two clauses and a row with a cash
-- part always feeds the split one, so each clause is asserted on its own - comparing
-- the whole message would pass or fail for a reason that is not the one under test.
CREATE TEMP TABLE _tNNNNj AS
  SELECT gen_random_uuid() AS m12u, gen_random_uuid() AS m12,
         COALESCE((regexp_match(public._payout_rollback_refusal(),
                    '(\d+) paid request\(s\), ([0-9.]+) in total, carry no earnings'))[1]::int, 0) AS paid_n,
         COALESCE((regexp_match(public._payout_rollback_refusal(),
                    '(\d+) paid request\(s\), ([0-9.]+) in total, were paid partly'))[2]::numeric, 0) AS split_total;
GRANT SELECT ON _tNNNNj TO anon, authenticated;
INSERT INTO auth.users(id, email) SELECT m12u, m12u::text||'@example.invalid' FROM _tNNNNj;
INSERT INTO public.users(id, email, full_name, role)
  SELECT m12u, m12u::text||'@example.invalid', 'Shop Twelve Owner', 'merchant' FROM _tNNNNj
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  SELECT m12, m12u, 'Payout Shop Twelve', 15, 20, 'active', true FROM _tNNNNj;

-- A piastre of earnings and 99.99 of compensations: the parts add up, so the table
-- takes the row, and the earnings part is not zero, so the earnings clause counts it.
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status, reference,
                                            paid_earnings_part, paid_cash_part)
  SELECT m12, 100, m12u, 'paid', 'TRX-13', 0.01, 99.99 FROM _tNNNNj;
SELECT is((COALESCE((regexp_match(public._payout_rollback_refusal(),
              '(\d+) paid request\(s\), ([0-9.]+) in total, carry no earnings'))[1]::int, 0)
           - (SELECT paid_n FROM _tNNNNj)), 1,
  'guard amount: a payout with a piastre of earnings is counted, not exempted');
SELECT is((COALESCE((regexp_match(public._payout_rollback_refusal(),
              '(\d+) paid request\(s\), ([0-9.]+) in total, were paid partly'))[2]::numeric, 0)
           - (SELECT split_total FROM _tNNNNj)), 99.99::numeric,
  'guard amount: and the split clause names the compensations it cannot return');

-- Wholly from compensations: exempt from the earnings clause, still refused by the
-- split clause, which is the hazard the rollback cannot undo once the columns are gone.
INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status, reference,
                                            paid_earnings_part, paid_cash_part)
  SELECT m12, 100, m12u, 'paid', 'TRX-14', 0, 100 FROM _tNNNNj;
SELECT is((COALESCE((regexp_match(public._payout_rollback_refusal(),
              '(\d+) paid request\(s\), ([0-9.]+) in total, carry no earnings'))[1]::int, 0)
           - (SELECT paid_n FROM _tNNNNj)), 1,
  'guard amount: a payout paid wholly from compensations adds nothing to the earnings count');
SELECT is((COALESCE((regexp_match(public._payout_rollback_refusal(),
              '(\d+) paid request\(s\), ([0-9.]+) in total, were paid partly'))[2]::numeric, 0)
           - (SELECT split_total FROM _tNNNNj)), 199.99::numeric,
  'guard amount: and it is still counted by the split clause, because that part never comes back');

-- The shape a double credit takes: parts that add up to more than the payout. It cannot
-- reach the guard, because the split-completeness check refuses the row at the table.
SELECT pg_temp.must_fail($t$
  INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status, reference,
                                              paid_earnings_part, paid_cash_part)
    SELECT m12, 100, m12u, 'paid', 'TRX-15', 20, 90 FROM _tNNNNj
$t$, 'guard amount: a split that exceeds the payout is refused before the guard sees it');

-- ── the queue row carries the number the door will enforce ──────────────────
-- The panel rendered merchant_balance beside the amount and nothing else, and the
-- approve dialog presented the flat 5000/10000 policy pair as if it were this
-- merchant's cap. Both are numbers that look like the answer. The row now carries the
-- number the door applies, from the door's own functions; these assertions are what
-- keep it that number, and keep a known zero distinguishable from an unreadable one.
CREATE TEMP TABLE _caprow (m4 uuid, m4u uuid, r4 uuid, r3 uuid);
GRANT SELECT ON _caprow TO anon, authenticated;
SELECT lives_ok($t$
DO $f$
DECLARE
  o uuid := (SELECT o FROM _tNNNN);
  m4u uuid := gen_random_uuid(); m4 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, email) VALUES (m4u, m4u::text||'@example.invalid');
  -- ON CONFLICT, like the fixture above: auth.users carries a trigger that writes the
  -- public.users row, so a plain INSERT here dies on users_email_key and takes every
  -- assertion below it with it - which is how this section first failed.
  INSERT INTO public.users(id, email, full_name, role)
    VALUES (m4u, m4u::text||'@example.invalid', 'Shop Four Owner', 'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m4, m4u, 'Payout Shop Four', 15, 20, 'active', true);
  -- 200 held, nothing owed against it and no order since the reconcile date, so the
  -- figures are final and the cap is a reconciled number rather than a fallback.
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description, created_by)
    VALUES (m4, 'credit', 200, 'EGP', 'order earnings', o);
  INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status)
    VALUES (m4, 300, m4u, 'pending');
  -- m3 holds nothing and owes 50: its cap is a known zero, which is a different
  -- statement from "cannot say" and has to reach the row as 0, not as absent.
  INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status)
    VALUES ((SELECT m3 FROM _tNNNN), 10, (SELECT m3u FROM _tNNNN), 'pending');
  INSERT INTO _caprow
    SELECT m4, m4u,
           (SELECT id FROM public.merchant_payout_requests WHERE merchant_id = m4 AND status = 'pending'),
           (SELECT id FROM public.merchant_payout_requests WHERE merchant_id = (SELECT m3 FROM _tNNNN) AND status = 'pending');
END $f$;
$t$, 'row: a shop with final figures, and a request above its cap');

SELECT pg_temp.as_user((SELECT o FROM _tNNNN));
SELECT is((SELECT (r->>'enforced_cap')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('pending', 200)->'requests') r
            WHERE (r->>'id')::uuid = (SELECT r4 FROM _caprow)), 200::numeric,
  'row: the enforced cap is the merchant cap the door applies, not the balance');
SELECT is((SELECT r->'merchant_cap'->>'basis'
             FROM jsonb_array_elements(public.admin_list_payout_requests('pending', 200)->'requests') r
            WHERE (r->>'id')::uuid = (SELECT r4 FROM _caprow)), 'reconciled',
  'row: the row says which basis the cap came from, so a fallback never reads as reconciled');
SELECT is((SELECT (r->>'enforced_cap')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('pending', 200)->'requests') r
            WHERE (r->>'id')::uuid = (SELECT r3 FROM _caprow)), 0::numeric,
  'row: a merchant whose cap is a known zero shows 0 - absent is reserved for cannot-say');

-- The number on the row is the door's own threshold: refused one piastre above it,
-- approved at it. If the two ever disagree, this pair is what says so.
SELECT is(public.admin_review_payout((SELECT r4 FROM _caprow), true, NULL)->>'code',
  'INSUFFICIENT_BALANCE', 'door: refuses the request the row showed as above the cap');
UPDATE public.merchant_payout_requests SET amount = 200 WHERE id = (SELECT r4 FROM _caprow);
SELECT is(public.admin_review_payout((SELECT r4 FROM _caprow), true, NULL)->>'status', 'approved',
  'door: and approves at exactly the number the row showed');

-- The absent branch is unreachable through the queue today - account_wallet_balances is
-- built FROM merchants with LEFT JOINs, so every listed row has figures - but the cap
-- function has a refusal, and the row's CASE turns it into an absence rather than a zero.
-- Asserted here so the branch cannot be deleted as dead code and then defaulted to 0.
SELECT is(public._merchant_payout_cap(gen_random_uuid())->>'code', 'FIGURES_UNAVAILABLE',
  'cap: an id with no figures refuses rather than reporting a zero the row could print');

-- ============ the queue's day figures: used_today and daily_remaining ============
-- 1233's four fields, folded in, plus the statement this file adds: used_today and
-- daily_remaining are different numbers, and they differ by exactly the listed row's
-- amount when that row is in today's sum.
--
-- The fixture cannot be 1233's (1000 pending plus 500 approved for one merchant): the
-- one-live rule this file installs refuses a merchant two live requests, so the 500 is
-- PAID today rather than approved today - which is also the arm this file adds to
-- _payout_daily_used, because a paid row leaves 'approved' at the moment the money
-- moves. Committed today is 1500 either way, which is the number 1233 asserted and the
-- number this asserts.
CREATE TEMP TABLE _dayNNNN (mq uuid, mq2 uuid);
GRANT SELECT ON _dayNNNN TO anon, authenticated;
INSERT INTO _dayNNNN VALUES (gen_random_uuid(), gen_random_uuid());

SELECT lives_ok($f$
DECLARE d record; v_o uuid;
BEGIN
  SELECT * INTO d FROM _dayNNNN;
  SELECT o INTO v_o FROM _tNNNN;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (d.mq, v_o, 'Payout Day Shop', 15, 20, 'active', true),
           (d.mq2, v_o, 'Payout Quiet Shop', 15, 20, 'active', true);
  -- paid today: the arm this file adds
  INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status,
    reviewed_by, reviewed_at, paid_by, paid_at, reference, paid_earnings_part, paid_cash_part)
    VALUES (d.mq, 500, v_o, 'paid', v_o, now(), v_o, now(), 'DAY-TRF-1', 500, 0);
  -- pending today: counted by created_at
  INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status)
    VALUES (d.mq, 1000, v_o, 'pending');
  -- pending, made two days ago: in neither of the day's arms, so this merchant has
  -- committed nothing today and must read 0 rather than its own outstanding amount.
  INSERT INTO public.merchant_payout_requests(merchant_id, amount, requested_by, status, created_at)
    VALUES (d.mq2, 100, v_o, 'pending', now() - interval '2 days');
END $f$, 'day: two shops, one with 1500 committed today and one with nothing today');

-- The independent figures, read as postgres before the role switch: _payout_daily_used
-- and the two limit functions are revoked from clients, and the point is to compare the
-- RPC against them rather than against numbers copied into this file.
CREATE TEMP TABLE _dayexp AS
SELECT (SELECT public._payout_daily_used(mq)  FROM _dayNNNN) AS mq_used,
       (SELECT public._payout_daily_used(mq2) FROM _dayNNNN) AS mq2_used,
       public._payout_daily_limit()   AS day_limit,
       public._payout_request_limit() AS req_limit;
GRANT SELECT ON _dayexp TO anon, authenticated;

CREATE TEMP TABLE _daybefore AS
SELECT id, amount, status FROM public.merchant_payout_requests
 WHERE merchant_id IN (SELECT mq FROM _dayNNNN UNION ALL SELECT mq2 FROM _dayNNNN);
GRANT SELECT ON _daybefore TO anon, authenticated;

SELECT pg_temp.as_user((SELECT o FROM _tNNNN));

SELECT is((SELECT mq_used FROM _dayexp), 1500::numeric,
  'day: committed today is 1500 - 500 paid today plus 1000 pending today');
SELECT is((SELECT mq2_used FROM _dayexp), 0::numeric,
  'day: a request made two days ago is in neither of the day''s arms');

SELECT ok(NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
     WHERE (r->>'merchant_id')::uuid IN (SELECT mq FROM _dayNNNN UNION ALL SELECT mq2 FROM _dayNNNN)
       AND NOT (r ? 'used_today' AND r ? 'daily_limit' AND r ? 'remaining_today'
                AND r ? 'per_request_limit' AND r ? 'daily_remaining')),
  'day: every row carries used_today, daily_limit, remaining_today, per_request_limit and daily_remaining');

SELECT is((SELECT (r->>'used_today')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
            WHERE (r->>'merchant_id')::uuid = (SELECT mq FROM _dayNNNN)
              AND (r->>'amount')::numeric = 1000),
  (SELECT mq_used FROM _dayexp),
  'day: used_today is _payout_daily_used(merchant), the same figure the cap refuses on');
SELECT is((SELECT (r->>'remaining_today')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
            WHERE (r->>'merchant_id')::uuid = (SELECT mq FROM _dayNNNN)
              AND (r->>'amount')::numeric = 1000),
  (SELECT day_limit - mq_used FROM _dayexp),
  'day: remaining_today is the ceiling minus used_today, this request included');
SELECT is((SELECT (r->>'daily_remaining')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
            WHERE (r->>'merchant_id')::uuid = (SELECT mq FROM _dayNNNN)
              AND (r->>'amount')::numeric = 1000),
  (SELECT day_limit - (mq_used - 1000) FROM _dayexp),
  'day: daily_remaining leaves the listed request out of the sum, which is the figure the approval door compares against');
SELECT is((SELECT (r->>'daily_remaining')::numeric - (r->>'remaining_today')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
            WHERE (r->>'merchant_id')::uuid = (SELECT mq FROM _dayNNNN)
              AND (r->>'amount')::numeric = 1000),
  1000::numeric,
  'day: on the pending row the two figures differ by exactly its own amount');
SELECT is((SELECT (r->>'daily_remaining')::numeric - (r->>'remaining_today')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
            WHERE (r->>'merchant_id')::uuid = (SELECT mq FROM _dayNNNN)
              AND (r->>'amount')::numeric = 500),
  500::numeric,
  'day: and on the paid row by that row''s amount, so the paid arm is in the sum too');
SELECT is((SELECT (r->>'used_today')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
            WHERE (r->>'merchant_id')::uuid = (SELECT mq FROM _dayNNNN)
              AND (r->>'amount')::numeric = 500),
  (SELECT mq_used FROM _dayexp),
  'day: a paid row counts on the day it was paid, which is the arm this file adds');
SELECT is((SELECT (r->>'daily_limit')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
            WHERE (r->>'merchant_id')::uuid = (SELECT mq FROM _dayNNNN)
              AND (r->>'amount')::numeric = 1000),
  (SELECT day_limit FROM _dayexp),
  'day: daily_limit is _payout_daily_limit(), read rather than copied');
SELECT is((SELECT (r->>'per_request_limit')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
            WHERE (r->>'merchant_id')::uuid = (SELECT mq FROM _dayNNNN)
              AND (r->>'amount')::numeric = 1000),
  (SELECT req_limit FROM _dayexp),
  'day: per_request_limit is _payout_request_limit()');
SELECT is((SELECT (r->>'request_limit')::numeric - (r->>'per_request_limit')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
            WHERE (r->>'merchant_id')::uuid = (SELECT mq FROM _dayNNNN)
              AND (r->>'amount')::numeric = 1000),
  0::numeric,
  'day: request_limit and per_request_limit are the same number under both names');
SELECT is((SELECT (r->>'used_today')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
            WHERE (r->>'merchant_id')::uuid = (SELECT mq2 FROM _dayNNNN)),
  0::numeric,
  'day: a merchant with nothing committed today reads 0 used');
SELECT is((SELECT (r->>'remaining_today')::numeric
             FROM jsonb_array_elements(public.admin_list_payout_requests('all', 200)->'requests') r
            WHERE (r->>'merchant_id')::uuid = (SELECT mq2 FROM _dayNNNN)),
  (SELECT day_limit FROM _dayexp),
  'day: and the full ceiling remaining');

SELECT ok((public.admin_list_payout_requests('all', 200)->>'ok')::boolean,
  'day: the owner reads the queue');
SELECT is((SELECT count(*) FROM public.merchant_payout_requests r
            JOIN _daybefore b ON b.id = r.id
           WHERE r.amount IS DISTINCT FROM b.amount OR r.status IS DISTINCT FROM b.status), 0::bigint,
  'day: the queue is a read - no amount and no status changed');
SELECT is((SELECT count(*) FROM public.merchant_payout_requests
            WHERE merchant_id IN (SELECT mq FROM _dayNNNN UNION ALL SELECT mq2 FROM _dayNNNN)),
  (SELECT count(*) FROM _daybefore),
  'day: and it added or removed no row');

SELECT * FROM finish();

ROLLBACK;
