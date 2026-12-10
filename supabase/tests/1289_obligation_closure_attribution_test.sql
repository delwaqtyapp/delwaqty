-- 1289: a settled obligation answers what was owed, what arrived, and who decided the difference.
--
-- Fixtures are synthetic and this file rolls itself back: nothing it creates survives the session.
-- Unexecuted in the author's environment (no database there); CI is its first run.
--
-- Cases:
--   1. the table refuses a settled row that carries a difference with no resolution
--   2. the table refuses a resolution that names no record, and refuses one that names a record
--      which does not exist (the foreign key, not the vocabulary)
--   3. the primitive refuses an unattributed shortfall and names the obligation and the amount
--   4. the primitive creates the carry for an obligation with no order_id at all, which is the
--      gap this file widens: the carry is identified by the obligation it came from
--   5. driver_confirm_settlement records the amount it settled instead of closing with nothing
--   6. the census counts A, B, C and the ledger-backed subset of C, and it is computed in one
--      place: this file calls public._1289_closure_census() instead of repeating the rule.
--      Read this before reading a green from case 6: the rows it seeds are rows the closure
--      constraints refuse, so it drops those two constraints inside the test transaction to write
--      them, and the ROLLBACK at the end of the file restores the table. A pass there is a proof of
--      the counting query, not of the constraints; cases 1 and 2 are the proof of the constraints.
--   7. the repair runs on a non-empty A, B and C, and touches only the rows it is meant to touch:
--      it backfills B for the two writers whose declaration it is, leaves B for every other writer
--      alone, attributes C to the ledger row that bore the difference, and invents nothing for C
--      where no ledger row exists. It calls public._1289_closure_backfill(), the same function the
--      migration's census block calls, for the same reason case 6 calls the census function.
--   8. the kill-switch remittance scan settles and names the carry that holds the difference, and
--      its control with the switch on settles with a merchant_borne resolution instead. This is the
--      case that would have caught the dead door: before 1289 read p_resolution regardless of
--      p_shortfall, 1256's switch-off branch wrote amount 100 / settled 60 / no resolution and the
--      closure constraint refused it, so a merchant scanning a QR with insurance off could not
--      complete at all. The control runs against a merchant of its own, because the scan settles
--      every open obligation the captain owes the merchant it is handed - the first version read a
--      row the switch-off scan had already settled and never measured the switch-on path.
--   9. the switch-off scan carries the difference for an obligation with no order at all: the carry
--      is keyed by the obligation it came from, because (order_id, kind) cannot express it, and the
--      partial unique index refuses a second open carry for the same obligation.
--  10. a scan that covers the obligation in full settles it and records no resolution. The
--      commonest scan there is, and it never reaches the shortfall branch: a guard that refused it
--      would be refusing the ordinary case.
--  11. the primitive refuses an artefact kind on a row that settles in full, by its own name,
--      rather than asking for a ledger row backing a difference of nothing.
--  12. the guarantee payout's zero-excess arm - insurance covered the row in full - settles it and
--      names no resolution. It is the arm this migration edited, and until now nothing asserted the
--      value it writes: 749's §4o drives the same path and checks status and settled_via, not the
--      resolution. A branch that is edited and unasserted is a branch nothing can catch going wrong.

BEGIN;

CREATE TEMP TABLE zz1289 ON COMMIT DROP AS
SELECT gen_random_uuid() AS owner_uid, gen_random_uuid() AS driver_uid,
       gen_random_uuid() AS shop, gen_random_uuid() AS driver;

INSERT INTO auth.users(id, email)
SELECT owner_uid, 'zz1289.owner@example.invalid' FROM zz1289
UNION ALL SELECT driver_uid, 'zz1289.driver@example.invalid' FROM zz1289;

INSERT INTO public.users(id, email, role, user_type, verification_status, username, account_status)
SELECT owner_uid, 'zz1289.owner@example.invalid', 'customer', 'customer', 'approved', 'zz1289owner', 'active' FROM zz1289
UNION ALL
SELECT driver_uid, 'zz1289.driver@example.invalid', 'customer', 'customer', 'approved', 'zz1289driver', 'active' FROM zz1289
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.merchants(id, name, owner_user_id, type, status)
SELECT shop, 'zz1289-shop', owner_uid, 'cafe', 'active' FROM zz1289;

INSERT INTO public.drivers(id, user_id, full_name)
SELECT driver, driver_uid, 'zz1289 captain' FROM zz1289;

-- The fixture landed, said out loud, before anything is asserted about it.
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM zz1289) = 1, 'fixture row missing';
  ASSERT (SELECT count(*) FROM public.merchants WHERE id = (SELECT shop FROM zz1289)) = 1,
    'fixture merchant missing';
  ASSERT (SELECT count(*) FROM public.drivers WHERE id = (SELECT driver FROM zz1289)) = 1,
    'fixture driver missing';
END $$;

-- ─── 1. a settled row with a difference and no resolution is unrepresentable ───
DO $$
DECLARE v_ob uuid;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP'
  RETURNING id INTO v_ob;
  BEGIN
    UPDATE public.driver_obligations
       SET status = 'settled', settled_via = 'zz1289_test', settled_amount = 60
     WHERE id = v_ob;
    RAISE EXCEPTION 'the closure constraint did not fire on a settled row with a difference and no resolution';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  -- and the same row settles when it says where the difference went
  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_ob) = 'open',
    'the refused update left the row changed';
END $$;

-- ─── 2. the resolution must name a record, and the record must exist ───
DO $$
DECLARE v_ob uuid;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP'
  RETURNING id INTO v_ob;

  -- the word without the reference
  BEGIN
    UPDATE public.driver_obligations
       SET status = 'settled', settled_via = 'zz1289_test', settled_amount = 60,
           shortfall_resolution = 'carried'
     WHERE id = v_ob;
    RAISE EXCEPTION 'the closure constraint accepted the word carried with no carry row';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- the reference without the record. The reference is immediate, so a name no row answers to is
  -- refused on the statement that writes it.
  BEGIN
    UPDATE public.driver_obligations
       SET status = 'settled', settled_via = 'zz1289_test', settled_amount = 60,
           shortfall_resolution = 'carried', shortfall_carry_id = gen_random_uuid()
     WHERE id = v_ob;
    RAISE EXCEPTION 'the closure constraint accepted a carry id that names no row';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;

  -- an unknown resolution is not in the vocabulary
  BEGIN
    UPDATE public.driver_obligations
       SET status = 'settled', settled_via = 'zz1289_test', settled_amount = 60,
           shortfall_resolution = 'zz1289_not_a_kind', shortfall_carry_id = v_ob
     WHERE id = v_ob;
    RAISE EXCEPTION 'the vocabulary constraint accepted an unknown resolution';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END $$;

-- ─── 3. the primitive refuses an unattributed shortfall, and names it ───
DO $$
DECLARE v_ob uuid; v_msg text;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP'
  RETURNING id INTO v_ob;
  BEGIN
    PERFORM public._749_settle_obligation(v_ob, 'zz1289_test', 60, 60, 40, 0);
    RAISE EXCEPTION 'the primitive settled a shortfall with no resolution';
  EXCEPTION WHEN others THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    ASSERT v_msg LIKE '%SETTLE_SHORTFALL_UNATTRIBUTED%',
      'the primitive failed for a different reason than the unattributed shortfall: ' || v_msg;
  END;
  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_ob) = 'open',
    'the refused settlement left the row settled';
END $$;

-- ─── 4. the carry no longer needs an order_id ───
-- This obligation has neither order_id nor ride_id. Before 1289 nothing here reached a carry at
-- all: merchant_stop_remittance gated the whole tail on ob.order_id IS NOT NULL, and 1256's carry
-- is keyed on order_id with a unique index that requires it.
DO $$
DECLARE v_ob uuid; v_carry uuid;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP'
  RETURNING id INTO v_ob;
  ASSERT (SELECT order_id IS NULL AND ride_id IS NULL FROM public.driver_obligations WHERE id = v_ob),
    'the fixture was meant to have no order and no ride';

  PERFORM public._749_settle_obligation(v_ob, 'zz1289_test', 60, 60, 40, 0,
    '{"kind":"carried"}'::jsonb);

  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_ob) = 'settled',
    'the obligation did not settle';
  ASSERT (SELECT shortfall_resolution FROM public.driver_obligations WHERE id = v_ob) = 'carried',
    'the settled row does not say the difference was carried';
  SELECT shortfall_carry_id INTO v_carry FROM public.driver_obligations WHERE id = v_ob;
  ASSERT v_carry IS NOT NULL, 'the settled row names no carry';

  ASSERT (SELECT carried_from_obligation_id FROM public.driver_obligations WHERE id = v_carry) = v_ob,
    'the carry does not name the obligation it came from';
  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_carry) = 'open',
    'the carry is not an open debt';
  ASSERT (SELECT amount FROM public.driver_obligations WHERE id = v_carry) = 40,
    'the carry does not hold the difference';
  ASSERT (SELECT order_id IS NULL FROM public.driver_obligations WHERE id = v_carry),
    'the carry invented an order';
END $$;

-- ─── 5. the delivery code records the amount it settled ───
DO $$
DECLARE v_ob uuid; v_res jsonb;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency,
                                        settlement_code)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP', '128900'
  RETURNING id INTO v_ob;

  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT driver_uid FROM zz1289))::text, true);
  v_res := public.driver_confirm_settlement(v_ob, '128900');
  ASSERT (v_res->>'ok')::boolean, 'the delivery code was refused: ' || v_res::text;

  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_ob) = 'settled',
    'the obligation did not settle';
  ASSERT (SELECT settled_via FROM public.driver_obligations WHERE id = v_ob) = 'admin_code',
    'the closure does not say how it closed';
  ASSERT (SELECT settled_amount FROM public.driver_obligations WHERE id = v_ob) = 100,
    'the closure records no settled amount, which is the defect this file removes';
END $$;

-- ─── 6. the census counts each population, and there is one copy of the rule ───
-- This calls public._1289_closure_census() rather than repeating its WHERE clauses, because a
-- second copy in a test is a copy that can agree with itself while disagreeing with the migration.
-- The function is the one place those four counts are computed; the census block in the migration
-- prints its NOTICE from the same function.
--
-- The three rows below cannot exist on a database that carries 1289's closure constraints - that is
-- precisely what the constraint does, and it is why category A can only be found in data written
-- before the rule. So the two constraints are dropped inside this transaction, the rows are written,
-- the counts are asserted, and the file's ROLLBACK restores the table.
DO $$
DECLARE v0 jsonb; v1 jsonb;
BEGIN
  -- Callable with nothing of its own seeded, and honest about the answer: on a database with no
  -- obligations every count is 0, and 0 is not a result to pass on. What proves the query finds rows
  -- is the deltas below, not this call.
  v0 := public._1289_closure_census();
  ASSERT (v0 ? 'a') AND (v0 ? 'b') AND (v0 ? 'c') AND (v0 ? 'c_linked'),
    'the census does not answer all four counts: ' || v0::text;
  ASSERT (v0->>'a')::int >= 0 AND (v0->>'b')::int >= 0
     AND (v0->>'c')::int >= 0 AND (v0->>'c_linked')::int >= 0,
    'the census answered a count below zero: ' || v0::text;

  ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_closure_attribution_check;
  ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_shortfall_vocabulary_check;

  -- A: settled, no settled_via
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency,
                                        status, settled_amount)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP', 'settled', 100;

  -- B: settled with a via, no settled_amount
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency,
                                        status, settled_via)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP', 'settled', 'zz1289_census';

  -- C: settled with a difference and no resolution, and no merchant_borne_excess row to point at
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency,
                                        status, settled_via, settled_amount)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP', 'settled', 'zz1289_census', 60;

  v1 := public._1289_closure_census();

  ASSERT (v1->>'a')::int - (v0->>'a')::int = 1,
    'A did not grow by one for a settled row with no settled_via; before ' || v0::text || ', after ' || v1::text;
  ASSERT (v1->>'b')::int - (v0->>'b')::int = 1,
    'B did not grow by one for a settled row with no settled_amount; before ' || v0::text || ', after ' || v1::text;
  ASSERT (v1->>'c')::int - (v0->>'c')::int = 1,
    'C did not grow by one for a settled row with an unresolved difference; before ' || v0::text || ', after ' || v1::text;
  ASSERT (v1->>'c_linked')::int - (v0->>'c_linked')::int = 0,
    'C counted a row as ledger-backed when no merchant_borne_excess row names it; before ' || v0::text || ', after ' || v1::text;
END $$;

-- ─── 7. the repair runs on a non-empty population ───
-- Case 6 proves the counting query. A green there on an empty database is still not evidence that
-- the repair works: A = B = C = 0 is a statement about an empty table. So this case seeds a
-- non-empty A, B and C and runs public._1289_closure_backfill(), which is the function the
-- migration's census block calls. The rules under test are the migration's own, not a copy of them.
--
-- The restriction in the B rule is the part worth proving. Only ('admin_code','merchant_confirm')
-- rows are backfilled, because those two writers close by declaring the debt paid in full. Any
-- other writer that left the amount NULL left it NULL while settling for less, and writing the full
-- amount into it would erase the difference instead of recording it.
DO $$
DECLARE
  v_shop_c uuid := gen_random_uuid();
  v_shop_plain uuid := gen_random_uuid();
  v_a uuid; v_b_ok uuid; v_b_other uuid; v_c_linked uuid; v_c_plain uuid; v_ledger bigint;
  v_row public.driver_obligations;
BEGIN
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  SELECT v_shop_c, 'zz1289-shop-c', owner_uid, 'cafe', 'active' FROM zz1289
  UNION ALL
  SELECT v_shop_plain, 'zz1289-shop-plain', owner_uid, 'cafe', 'active' FROM zz1289;

  ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_closure_attribution_check;
  ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_shortfall_vocabulary_check;

  -- A: settled, no settled_via, and a difference. The C rule requires a via, so the repair must not
  -- reach it; the difference is there so that a repair which ignored that condition would show.
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency,
                                        status, settled_amount)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP', 'settled', 60
  RETURNING id INTO v_a;

  -- B inside the rule: the writer declared the debt paid in full and recorded no amount.
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency,
                                        status, settled_via)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP', 'settled', 'admin_code'
  RETURNING id INTO v_b_ok;

  -- B outside the rule: same shape, a writer that is not one of the two.
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency,
                                        status, settled_via)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP', 'settled', 'zz1289_other_writer'
  RETURNING id INTO v_b_other;

  -- C with the ledger row that bore the difference, on its own merchant so no earlier case's ledger
  -- row can satisfy the EXISTS and make this pass for the wrong reason.
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency,
                                        status, settled_via, settled_amount)
  SELECT (SELECT driver FROM zz1289), v_shop_c, 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP', 'settled', 'zz1289_backfill', 60
  RETURNING id INTO v_c_linked;
  INSERT INTO public.merchant_cash_ledger(merchant_id, kind, order_id, amount, balance_after)
  VALUES (v_shop_c, 'merchant_borne_excess', NULL, 40, 40)
  RETURNING id INTO v_ledger;

  -- C with no ledger row anywhere for its merchant: grandfathered, not invented.
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency,
                                        status, settled_via, settled_amount)
  SELECT (SELECT driver FROM zz1289), v_shop_plain, 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP', 'settled', 'zz1289_backfill', 60
  RETURNING id INTO v_c_plain;

  -- The premise, read back before the repair runs: a fixture that drifted fails as a fixture.
  ASSERT (SELECT settled_via IS NULL AND shortfall_resolution IS NULL FROM public.driver_obligations WHERE id = v_a),
    'A did not seed as a settled row with no settled_via';
  ASSERT (SELECT settled_amount IS NULL AND settled_via = 'admin_code' FROM public.driver_obligations WHERE id = v_b_ok),
    'B inside the rule did not seed with a NULL settled_amount';
  ASSERT (SELECT settled_amount IS NULL AND settled_via = 'zz1289_other_writer' FROM public.driver_obligations WHERE id = v_b_other),
    'B outside the rule did not seed with a NULL settled_amount';
  ASSERT (SELECT shortfall_resolution IS NULL AND amount - settled_amount = 40 FROM public.driver_obligations WHERE id = v_c_linked),
    'C with a ledger row did not seed as an unresolved difference of 40';
  ASSERT (SELECT count(*) FROM public.merchant_cash_ledger WHERE id = v_ledger AND kind = 'merchant_borne_excess' AND merchant_id = v_shop_c) = 1,
    'the ledger row the repair is meant to point at was not written';
  ASSERT (SELECT shortfall_resolution IS NULL FROM public.driver_obligations WHERE id = v_c_plain),
    'C without a ledger row did not seed unresolved';

  PERFORM public._1289_closure_backfill();

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_a;
  ASSERT v_row.settled_via IS NULL AND v_row.settled_amount = 60 AND v_row.shortfall_resolution IS NULL,
    'the repair touched a row with no settled_via: via=' || COALESCE(v_row.settled_via, 'NULL')
      || ' settled_amount=' || COALESCE(v_row.settled_amount::text, 'NULL')
      || ' resolution=' || COALESCE(v_row.shortfall_resolution, 'NULL');

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_b_ok;
  ASSERT v_row.settled_amount = 100 AND v_row.actual_amount = 100 AND v_row.shortfall = 0,
    'the repair did not record the declaration for admin_code: settled_amount='
      || COALESCE(v_row.settled_amount::text, 'NULL') || ' actual_amount='
      || COALESCE(v_row.actual_amount::text, 'NULL') || ' shortfall='
      || COALESCE(v_row.shortfall::text, 'NULL');

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_b_other;
  ASSERT v_row.settled_amount IS NULL,
    'the repair backfilled a writer outside its rule, which erases the difference that writer settled for: settled_amount='
      || COALESCE(v_row.settled_amount::text, 'NULL');

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_c_linked;
  ASSERT v_row.shortfall_resolution = 'merchant_borne' AND v_row.shortfall_ledger_id = v_ledger,
    'the repair did not attribute C to the ledger row that bore the difference: resolution='
      || COALESCE(v_row.shortfall_resolution, 'NULL') || ' ledger_id='
      || COALESCE(v_row.shortfall_ledger_id::text, 'NULL') || ' expected ledger_id=' || v_ledger::text;

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_c_plain;
  ASSERT v_row.shortfall_resolution IS NULL AND v_row.shortfall_ledger_id IS NULL,
    'the repair invented an attribution for a row with no ledger row to point at: resolution='
      || COALESCE(v_row.shortfall_resolution, 'NULL') || ' ledger_id='
      || COALESCE(v_row.shortfall_ledger_id::text, 'NULL');
END $$;

-- ─── 8. the kill-switch scan names the carry, and the switch-on control names the ledger ───
-- 1256's switch-off branch settles the row for the cash that arrived and carries the rest as a new
-- open obligation, reporting p_shortfall = 0 to the primitive because the difference does not stay
-- on this row. That is a legitimate shape and it is the one this case pins. What it also was, until
-- 1289 read p_resolution regardless of p_shortfall, is a row with amount 100, settled_amount 60 and
-- no resolution: the closure constraint refuses it, so the scan dies. A dead door on a money path,
-- which is why this case runs in both directions.
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_shop_owner uuid := gen_random_uuid();
  v_shop_owner2 uuid := gen_random_uuid();
  v_shop uuid := gen_random_uuid();
  v_shop2 uuid := gen_random_uuid();
  v_drv_user uuid := gen_random_uuid();
  v_drv uuid := gen_random_uuid();
  v_oA uuid := gen_random_uuid();
  v_oB uuid := gen_random_uuid();
  v_oC uuid := gen_random_uuid();
  v_obA uuid; v_obB uuid; v_obC uuid; v_tok text; v_res jsonb;
  v_row public.driver_obligations; v_carry public.driver_obligations;
  v_carried_reported numeric; v_carried_written numeric;
BEGIN
  INSERT INTO auth.users(id, email)
  SELECT v_owner, 'zz1289.toggle.owner@example.invalid'
  UNION ALL SELECT v_shop_owner, 'zz1289.toggle.shop@example.invalid'
  UNION ALL SELECT v_shop_owner2, 'zz1289.toggle.shop2@example.invalid'
  UNION ALL SELECT v_drv_user, 'zz1289.toggle.driver@example.invalid';

  -- The three public.users rows already exist: handle_new_user fires on the insert above and writes
  -- one per auth.users row. A second insert of the same email is a duplicate on users_email_key,
  -- which is what this fixture did on its first run. Set the fields that matter instead, then read
  -- them back, so the fixture states the precondition it needs rather than assuming it.
  UPDATE public.users
     SET role = 'owner', full_name = 'Fixture Owner', phone = '+20100030189',
         account_status = 'active'
   WHERE id = v_owner;
  UPDATE public.users
     SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1289togshop', account_status = 'active'
   WHERE id = v_shop_owner;
  UPDATE public.users
     SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1289togshop2', account_status = 'active'
   WHERE id = v_shop_owner2;
  UPDATE public.users
     SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1289togdrv', account_status = 'active'
   WHERE id = v_drv_user;

  ASSERT (SELECT count(*) FROM public.users WHERE id IN (v_owner, v_shop_owner, v_shop_owner2, v_drv_user)) = 4,
    'fixture: the four users handle_new_user should have written are not there';
  ASSERT public._is_owner_uid(v_owner), 'fixture: the toggle fixture owner is not an owner, so '
    'owner_set_insurance_enabled would refuse it and the case would measure the wrong thing';

  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  VALUES (v_shop, 'zz1289-toggle-shop', v_shop_owner, 'cafe', 'active');

  INSERT INTO public.drivers(id, user_id, full_name)
  VALUES (v_drv, v_drv_user, 'zz1289 toggle captain');

  -- Read back what the two inserts above wrote. These read-backs used to run before the inserts,
  -- so they compared null against the expected user and blamed the owner for a row that did not
  -- exist yet. Each one now names which failure it is: no row at all, or a row pointing at the
  -- wrong user. Those are different fixture defects and the next reader will hit the first.
  ASSERT EXISTS (SELECT 1 FROM public.merchants WHERE id = v_shop),
    'fixture: the toggle shop row was not created, so nothing can own it';
  ASSERT (SELECT owner_user_id FROM public.merchants WHERE id = v_shop) = v_shop_owner,
    'fixture: the toggle shop exists but is not owned by the user that mints the remittance token';
  ASSERT EXISTS (SELECT 1 FROM public.drivers WHERE id = v_drv),
    'fixture: the captain row was not created, so there is no captain to scan the QR';
  ASSERT (SELECT user_id FROM public.drivers WHERE id = v_drv) = v_drv_user,
    'fixture: the captain row exists but is not the user that scans the QR';

  -- Both orders and both obligations are written while the switch is off, so nothing here depends
  -- on the reservation trigger having cover to hold.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status, payment_method,
                            subtotal, delivery_fee, total_amount)
  VALUES (v_oA, (SELECT owner_uid FROM zz1289), v_shop, v_drv, 'delivered', 'pending', 'cash', 100, 15, 115),
         (v_oB, (SELECT owner_uid FROM zz1289), v_shop, v_drv, 'delivered', 'pending', 'cash', 100, 15, 115);

  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (v_drv, v_oA, v_shop, 'goods', 100, 'merchant', now() - interval '2 hours')
  RETURNING id INTO v_obA;
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (v_drv, v_oB, v_shop, 'goods', 100, 'merchant', now() - interval '2 hours')
  RETURNING id INTO v_obB;

  ASSERT (SELECT count(*) FROM public.driver_obligations WHERE id IN (v_obA, v_obB) AND status = 'open') = 2,
    'fixture: two open goods obligations did not land';

  -- ── the switch off: the row settles for the cash and names the carry ──
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.owner_set_insurance_enabled(false, '1289 fixture: switch off');
  PERFORM set_config('role', 'postgres', true);
  ASSERT (v_res->>'ok')::boolean, 'fixture: the owner could not close the switch, got ' || v_res::text;

  PERFORM set_config('request.jwt.claim.sub', v_shop_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.merchant_create_remittance_token(60);
  PERFORM set_config('role', 'postgres', true);
  ASSERT coalesce((v_res->>'ok')::boolean, false), 'fixture: the merchant could not mint a token for 60, got ' || v_res::text;
  v_tok := v_res->>'token';

  PERFORM set_config('request.jwt.claim.sub', v_drv_user::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.captain_confirm_remittance_qr(v_tok);
  PERFORM set_config('role', 'postgres', true);
  ASSERT coalesce((v_res->>'ok')::boolean, false),
    'the switch-off scan must complete: it is the door this case exists for, got ' || v_res::text;

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_obA;
  ASSERT v_row.status = 'settled' AND v_row.settled_via = 'stop_remittance'
     AND v_row.settled_amount = 60 AND v_row.actual_amount = 60 AND v_row.shortfall = 0,
    'the switch-off scan did not settle for the cash that arrived: status=' || v_row.status
      || ' settled_amount=' || COALESCE(v_row.settled_amount::text, 'NULL')
      || ' actual_amount=' || COALESCE(v_row.actual_amount::text, 'NULL')
      || ' shortfall=' || COALESCE(v_row.shortfall::text, 'NULL');

  ASSERT v_row.shortfall_resolution = 'carried' AND v_row.shortfall_carry_id IS NOT NULL,
    'the switch-off scan settled for less than the row says was owed and named no carry: resolution='
      || COALESCE(v_row.shortfall_resolution, 'NULL') || ' carry_id='
      || COALESCE(v_row.shortfall_carry_id::text, 'NULL');

  SELECT * INTO v_carry FROM public.driver_obligations WHERE id = v_row.shortfall_carry_id;
  ASSERT v_carry.status = 'open' AND v_carry.kind = 'goods' AND v_carry.amount = 40
     AND v_carry.owed_to = 'merchant' AND v_carry.order_id = v_oA,
    'the carry the settled row names is not the open 40 for this order: status=' || v_carry.status
      || ' kind=' || v_carry.kind || ' amount=' || COALESCE(v_carry.amount::text, 'NULL')
      || ' owed_to=' || v_carry.owed_to || ' order=' || COALESCE(v_carry.order_id::text, 'NULL');

  -- The number the captain is told. v_carry_total is accumulated by the branch and read by the
  -- notification it writes, so an accumulation applied twice reports the carried difference at
  -- double while every row above stays exactly right - which is why this assertion reads the
  -- notification rather than the carry. It is the only read of that number there is.
  SELECT (n.data->>'carried')::numeric INTO v_carried_reported
    FROM public.notifications n
   WHERE n.type = 'cash_shortfall_captain_debt'
   ORDER BY n.created_at DESC, n.id DESC LIMIT 1;
  -- What the scan actually wrote, read from the rows rather than assumed: the scan walks every
  -- open obligation for this captain and merchant and takes what cash is left, so the number it
  -- reports has to equal the sum of the carries it created - not the difference on one row.
  -- Compared against the sum of the carry rows and NOT against the cash that arrived, because the
  -- cash is one number from one obligation and the report is a total across every obligation the
  -- loop touched. An equality with the cash would pass while the total was wrong for any fixture
  -- with more than one obligation in it, which is the fixture this case has.
  SELECT COALESCE(sum(d.amount), 0) INTO v_carried_written
    FROM public.driver_obligations d
   WHERE d.carried_from_obligation_id IN (v_obA, v_obB);
  ASSERT v_carried_written > 0 AND v_carried_reported = v_carried_written,
    'the switch-off scan told the captain it carried ' || COALESCE(v_carried_reported::text, 'NULL')
      || ' while the carries it wrote hold ' || v_carried_written::text
      || ': v_carry_total is counted more than once';

  -- ── the control: the switch on, no cover, so the merchant bears the excess ──
  --
  -- The control gets a merchant of its own, and it has to. The scan settles EVERY open goods
  -- obligation the captain owes the merchant it was handed, allocating the token across them
  -- (LEAST(v_cash_left, ob.amount)), so the switch-off scan above settled v_obB as well: it arrived
  -- with no cash left, settled for 0 and carried the whole 100. Asserting on v_obB here would read
  -- the kill-switch branch's own answer - shortfall 0, resolution carried, no ledger row - after
  -- the fact, and report it as the switch-on path answering wrongly. That is what this case did
  -- before this fixture existed, which means the switch-on behaviour had never been measured.
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  VALUES (v_shop2, 'zz1289-toggle-shop-2', v_shop_owner2, 'cafe', 'active');
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status, payment_method,
                            subtotal, delivery_fee, total_amount)
  VALUES (v_oC, (SELECT owner_uid FROM zz1289), v_shop2, v_drv, 'delivered', 'pending', 'cash', 100, 15, 115);
  -- Written while the switch is still off, for the same reason both orders above were.
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (v_drv, v_oC, v_shop2, 'goods', 100, 'merchant', now() - interval '2 hours')
  RETURNING id INTO v_obC;
  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_obC) = 'open',
    'fixture: the control obligation did not land open, so the switch-on scan has nothing to settle';

  -- What the first scan did to v_obB, said out loud, because the control depends on it and a
  -- reader who assumes v_obB was left open would look for the control's answer in the wrong row.
  ASSERT (SELECT shortfall_resolution FROM public.driver_obligations WHERE id = v_obB) = 'carried'
     AND (SELECT shortfall FROM public.driver_obligations WHERE id = v_obB) = 0,
    'fixture: the switch-off scan was expected to carry v_obB too, because the loop settles every open obligation, and it did not';

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.owner_set_insurance_enabled(true, '1289 fixture: switch on for the control');
  PERFORM set_config('role', 'postgres', true);
  ASSERT (v_res->>'ok')::boolean, 'fixture: the owner could not open the switch, got ' || v_res::text;

  PERFORM set_config('request.jwt.claim.sub', v_shop_owner2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.merchant_create_remittance_token(60);
  PERFORM set_config('role', 'postgres', true);
  ASSERT coalesce((v_res->>'ok')::boolean, false), 'fixture: the control token was refused, got ' || v_res::text;
  v_tok := v_res->>'token';

  PERFORM set_config('request.jwt.claim.sub', v_drv_user::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.captain_confirm_remittance_qr(v_tok);
  PERFORM set_config('role', 'postgres', true);
  ASSERT coalesce((v_res->>'ok')::boolean, false), 'the switch-on scan must complete, got ' || v_res::text;

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_obC;
  ASSERT v_row.shortfall_resolution = 'merchant_borne' AND v_row.shortfall_ledger_id IS NOT NULL
     AND v_row.shortfall = 40,
    'with the switch on and no cover the row must record the merchant bearing 40: resolution='
      || COALESCE(v_row.shortfall_resolution, 'NULL') || ' ledger_id='
      || COALESCE(v_row.shortfall_ledger_id::text, 'NULL') || ' shortfall='
      || COALESCE(v_row.shortfall::text, 'NULL');

  ASSERT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                  WHERE id = v_row.shortfall_ledger_id AND kind = 'merchant_borne_excess'
                    AND order_id = v_oC),
    'the ledger row the control names is not a merchant_borne_excess row for this order';

  -- The two branches differ for the right reason, not by accident. v_obA is the switch-off answer
  -- and v_obC the switch-on one; v_obB stays carried, which is what the first scan did to it.
  ASSERT (SELECT shortfall_resolution FROM public.driver_obligations WHERE id = v_obA) = 'carried'
     AND (SELECT shortfall_resolution FROM public.driver_obligations WHERE id = v_obC) = 'merchant_borne',
    'the switch-off and switch-on scans must not reach the same resolution';
END $$;



-- ─── 9. the switch-off scan carries the difference when the obligation names no order ───
-- Case 8 proves the carry where an order exists, and there (order_id, kind) is what identifies the
-- row that holds the difference. An obligation with no order closes short just the same, and the
-- difference still belongs to the merchant: it is carried into a row of its own, keyed by the
-- obligation it came from. The branch hands the primitive a carry id and the amount; the primitive
-- settles the row first, inserts the carry second under exactly that id, and then proves the row
-- exists, is open, is goods, is on the same (null) order and holds 40. The carry is created inside
-- the call that names it, so the id on the settled row and the row that exists cannot drift apart.
DO $$
DECLARE
  v_owner      uuid := gen_random_uuid();
  v_shop_owner uuid := gen_random_uuid();
  v_drv_user   uuid := gen_random_uuid();
  v_shop       uuid := gen_random_uuid();
  v_drv        uuid := gen_random_uuid();
  v_ob         uuid;
  v_tok        text;
  v_res        jsonb;
  v_row        public.driver_obligations;
  v_carry      public.driver_obligations;
BEGIN
  INSERT INTO auth.users(id, email)
  SELECT v_owner, 'zz1289.noord.owner@example.invalid'
  UNION ALL SELECT v_shop_owner, 'zz1289.noord.shop@example.invalid'
  UNION ALL SELECT v_drv_user, 'zz1289.noord.driver@example.invalid';

  UPDATE public.users
     SET role = 'owner', full_name = 'Fixture Owner', phone = '+20100030191',
         account_status = 'active'
   WHERE id = v_owner;
  UPDATE public.users
     SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1289noordshop', account_status = 'active'
   WHERE id = v_shop_owner;
  UPDATE public.users
     SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1289noorddrv', account_status = 'active'
   WHERE id = v_drv_user;

  ASSERT (SELECT count(*) FROM public.users WHERE id IN (v_owner, v_shop_owner, v_drv_user)) = 3,
    'fixture: the three users handle_new_user should have written are not there';

  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  VALUES (v_shop, 'zz1289-noord-shop', v_shop_owner, 'cafe', 'active');

  INSERT INTO public.drivers(id, user_id, full_name)
  VALUES (v_drv, v_drv_user, 'zz1289 noord captain');

  ASSERT EXISTS (SELECT 1 FROM public.merchants WHERE id = v_shop),
    'fixture: the shop row was not created, so nothing can own it';
  ASSERT (SELECT owner_user_id FROM public.merchants WHERE id = v_shop) = v_shop_owner,
    'fixture: the shop exists but is not owned by the user that mints the remittance token';
  ASSERT EXISTS (SELECT 1 FROM public.drivers WHERE id = v_drv),
    'fixture: the captain row was not created, so there is no captain to scan the QR';

  -- One obligation, and it names no order.
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (v_drv, NULL, v_shop, 'goods', 100, 'merchant', now() - interval '2 hours')
  RETURNING id INTO v_ob;

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.owner_set_insurance_enabled(false, '1289 case 9: switch off');
  PERFORM set_config('role', 'postgres', true);
  ASSERT (v_res->>'ok')::boolean, 'fixture: the owner could not close the switch, got ' || v_res::text;

  PERFORM set_config('request.jwt.claim.sub', v_shop_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.merchant_create_remittance_token(60);
  PERFORM set_config('role', 'postgres', true);
  ASSERT coalesce((v_res->>'ok')::boolean, false),
    'fixture: the merchant could not mint a token for 60, got ' || v_res::text;
  v_tok := v_res->>'token';

  PERFORM set_config('request.jwt.claim.sub', v_drv_user::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.captain_confirm_remittance_qr(v_tok);
  PERFORM set_config('role', 'postgres', true);
  ASSERT coalesce((v_res->>'ok')::boolean, false),
    'the switch-off scan must complete for an obligation with no order: the difference is carried, '
    'not lost, got ' || v_res::text;

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_ob;
  ASSERT v_row.status = 'settled' AND v_row.settled_amount = 60
     AND v_row.actual_amount = 60 AND v_row.shortfall = 0,
    'the scan did not settle the order-less obligation for the cash that arrived: status=' || v_row.status
      || ' settled_amount=' || COALESCE(v_row.settled_amount::text, 'NULL')
      || ' actual_amount=' || COALESCE(v_row.actual_amount::text, 'NULL')
      || ' shortfall=' || COALESCE(v_row.shortfall::text, 'NULL');

  ASSERT v_row.shortfall_resolution = 'carried' AND v_row.shortfall_carry_id IS NOT NULL,
    'the settled order-less row carries a difference and names no carry: resolution='
      || COALESCE(v_row.shortfall_resolution, 'NULL') || ' carry_id='
      || COALESCE(v_row.shortfall_carry_id::text, 'NULL');

  SELECT * INTO v_carry FROM public.driver_obligations WHERE id = v_row.shortfall_carry_id;
  ASSERT v_carry.order_id IS NULL AND v_carry.owed_to = 'merchant' AND v_carry.status = 'open'
     AND v_carry.kind = 'goods' AND v_carry.amount = 40
     AND v_carry.carried_from_obligation_id = v_ob,
    'the carry is not the open 40 owed to the merchant that came from this obligation: order='
      || COALESCE(v_carry.order_id::text, 'NULL') || ' owed_to=' || v_carry.owed_to
      || ' status=' || v_carry.status || ' kind=' || v_carry.kind
      || ' amount=' || COALESCE(v_carry.amount::text, 'NULL')
      || ' from=' || COALESCE(v_carry.carried_from_obligation_id::text, 'NULL');

  -- The partial unique index is what stops a second open carry for the same obligation, and an
  -- index nobody has seen refuse is a sentence rather than a guard.
  BEGIN
    INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to,
                                          due_at, carried_at, carried_from_obligation_id)
    VALUES (v_drv, NULL, v_shop, 'goods', 40, 'merchant', now() + interval '24 hours', now(), v_ob);
    RAISE EXCEPTION 'the partial unique index accepted a second open carry for the same obligation';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;
END $$;


-- ─── 10. a scan that covers the obligation in full settles it and records no resolution ───
-- The commonest scan there is, and until now nothing in this file drove it. It does not reach the
-- shortfall branch at all: the loop takes the full-payment arm, settles for the amount, and names
-- nothing, because there is no difference to name. A guard that refused this would be refusing the
-- ordinary case, and no other case in the suite would notice.
DO $$
DECLARE
  v_owner      uuid := gen_random_uuid();
  v_shop_owner uuid := gen_random_uuid();
  v_drv_user   uuid := gen_random_uuid();
  v_shop       uuid := gen_random_uuid();
  v_drv        uuid := gen_random_uuid();
  v_ord        uuid := gen_random_uuid();
  v_ob         uuid;
  v_tok        text;
  v_res        jsonb;
  v_row        public.driver_obligations;
BEGIN
  INSERT INTO auth.users(id, email)
  SELECT v_owner, 'zz1289.full.owner@example.invalid'
  UNION ALL SELECT v_shop_owner, 'zz1289.full.shop@example.invalid'
  UNION ALL SELECT v_drv_user, 'zz1289.full.driver@example.invalid';

  UPDATE public.users SET role = 'owner', full_name = 'Fixture Owner', phone = '+20100030193',
         account_status = 'active' WHERE id = v_owner;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1289fullshop', account_status = 'active' WHERE id = v_shop_owner;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1289fulldrv', account_status = 'active' WHERE id = v_drv_user;

  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  VALUES (v_shop, 'zz1289-full-shop', v_shop_owner, 'cafe', 'active');
  INSERT INTO public.drivers(id, user_id, full_name)
  VALUES (v_drv, v_drv_user, 'zz1289 full captain');
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status, payment_method,
                            subtotal, delivery_fee, total_amount)
  VALUES (v_ord, (SELECT owner_uid FROM zz1289), v_shop, v_drv, 'delivered', 'pending', 'cash', 100, 15, 115);
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (v_drv, v_ord, v_shop, 'goods', 100, 'merchant', now() - interval '2 hours')
  RETURNING id INTO v_ob;

  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_ob) = 'open',
    'fixture: the full-payment obligation did not land open';

  PERFORM set_config('request.jwt.claim.sub', v_shop_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.merchant_create_remittance_token(100);
  PERFORM set_config('role', 'postgres', true);
  ASSERT coalesce((v_res->>'ok')::boolean, false),
    'fixture: the merchant could not mint a token for the full 100, got ' || v_res::text;
  v_tok := v_res->>'token';

  PERFORM set_config('request.jwt.claim.sub', v_drv_user::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.captain_confirm_remittance_qr(v_tok);
  PERFORM set_config('role', 'postgres', true);
  ASSERT coalesce((v_res->>'ok')::boolean, false),
    'a scan that covers the obligation in full must complete, got ' || v_res::text;

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_ob;
  ASSERT v_row.status = 'settled' AND v_row.settled_via = 'merchant_qr_scan'
     AND v_row.settled_amount = 100 AND v_row.actual_amount = 100 AND v_row.shortfall = 0,
    'the full-payment scan did not settle the row for its full amount: status=' || v_row.status
      || ' via=' || COALESCE(v_row.settled_via, 'NULL')
      || ' settled=' || COALESCE(v_row.settled_amount::text, 'NULL')
      || ' actual=' || COALESCE(v_row.actual_amount::text, 'NULL')
      || ' shortfall=' || COALESCE(v_row.shortfall::text, 'NULL');

  ASSERT v_row.shortfall_resolution IS NULL AND v_row.shortfall_carry_id IS NULL
     AND v_row.shortfall_ledger_id IS NULL AND v_row.shortfall_audit_id IS NULL,
    'a row that settles in full must record no resolution: resolution='
      || COALESCE(v_row.shortfall_resolution, 'NULL') || ' carry='
      || COALESCE(v_row.shortfall_carry_id::text, 'NULL') || ' ledger='
      || COALESCE(v_row.shortfall_ledger_id::text, 'NULL') || ' audit='
      || COALESCE(v_row.shortfall_audit_id::text, 'NULL');

  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_obligations WHERE carried_from_obligation_id = v_ob),
    'a row that settles in full must not mint a carry';
END $$;

-- ─── 11. the primitive refuses an artefact kind on a row that settles in full ───
-- The guard exists because a guarantee payout named {"kind":"insurance"} on a row its insurance had
-- covered in full, and the ledger lookup answered with "no backing row" for a difference of nothing.
-- This case drives the primitive directly, so the refusal is pinned here rather than only through
-- the caller that first tripped it. cash_declared is deliberately outside the rule: it asserts a
-- difference that was satisfied, and 749's §4v drives that path.
DO $$
DECLARE v_ob uuid; v_msg text;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP'
  RETURNING id INTO v_ob;
  BEGIN
    PERFORM public._749_settle_obligation(v_ob, 'zz1289_test', 100, 100, 0, 0,
      '{"kind":"merchant_borne"}'::jsonb);
    RAISE EXCEPTION 'the primitive accepted a resolution kind on a row that settles in full';
  EXCEPTION WHEN others THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    ASSERT v_msg LIKE '%SETTLE_RESOLUTION_WITHOUT_SHORTFALL%',
      'the primitive failed for a different reason than the resolution with nothing to attribute: ' || v_msg;
  END;
  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_ob) = 'open',
    'the refused settlement left the row settled';
END $$;

-- ─── 12. the guarantee payout's zero-excess arm settles in full and names nothing ───
-- B4's ELSE arm: the captain's insurance covers the row in full, so v_excess is zero and the settle
-- hands the primitive no resolution. The vocabulary says NULL on a settled row means there was no
-- difference, and the guard refuses an artefact kind on a zero difference - so this arm must write
-- NULL, and if it ever stops doing that this case is what says so.
DO $$
DECLARE
  v_owner      uuid := gen_random_uuid();
  v_shop_owner uuid := gen_random_uuid();
  v_drv_user   uuid := gen_random_uuid();
  v_shop       uuid := gen_random_uuid();
  v_drv        uuid := gen_random_uuid();
  v_ord        uuid := gen_random_uuid();
  v_ob         uuid;
  v_res        jsonb;
  v_row        public.driver_obligations;
BEGIN
  INSERT INTO auth.users(id, email)
  SELECT v_owner, 'zz1289.guar.owner@example.invalid'
  UNION ALL SELECT v_shop_owner, 'zz1289.guar.shop@example.invalid'
  UNION ALL SELECT v_drv_user, 'zz1289.guar.driver@example.invalid';

  UPDATE public.users SET role = 'owner', full_name = 'Fixture Owner', phone = '+20100030194',
         account_status = 'active' WHERE id = v_owner;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1289guarshop', account_status = 'active' WHERE id = v_shop_owner;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1289guardrv', account_status = 'active' WHERE id = v_drv_user;

  ASSERT public._is_owner_uid(v_owner),
    'fixture: the payout fixture owner is not an owner, so admin_settle_from_insurance would refuse it with FORBIDDEN and the case would measure the refusal instead of the arm';

  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  VALUES (v_shop, 'zz1289-guar-shop', v_shop_owner, 'cafe', 'active');
  INSERT INTO public.drivers(id, user_id, full_name)
  VALUES (v_drv, v_drv_user, 'zz1289 guarantee captain');

  -- The cover is seeded before the order exists, so a reserve on insert has balance to hold.
  INSERT INTO public.driver_insurance_accounts(driver_id, balance, reserved)
  VALUES (v_drv, 200, 0)
  ON CONFLICT (driver_id) DO UPDATE SET balance = 200, reserved = 0;
  ASSERT (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id = v_drv) = 200,
    'fixture: the captain''s insurance balance was not seeded, so the payout would consume nothing and measure the merchant-borne arm instead';

  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status, payment_method,
                            subtotal, delivery_fee, total_amount)
  VALUES (v_ord, (SELECT owner_uid FROM zz1289), v_shop, v_drv, 'delivered', 'pending', 'cash', 200, 15, 215);
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (v_drv, v_ord, v_shop, 'goods', 200, 'merchant', now() - interval '3 hours')
  RETURNING id INTO v_ob;

  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_ob) = 'open',
    'fixture: the guarantee obligation did not land open';

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.owner_set_insurance_enabled(true, '1289 case 12: switch on so the guarantee payout runs');
  PERFORM set_config('role', 'postgres', true);
  ASSERT coalesce((v_res->>'ok')::boolean, false),
    'fixture: the owner could not open the insurance switch, got ' || v_res::text;
  ASSERT public._insurance_enabled(),
    'fixture: the switch still reads closed, so the payout would return insurance_disabled and measure nothing';

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.admin_settle_from_insurance(v_ob, '1289 case 12: insurance covered the row in full');
  PERFORM set_config('role', 'postgres', true);
  ASSERT coalesce((v_res->>'ok')::boolean, false)
     AND coalesce((v_res->>'insurance_disabled')::boolean, false) = false
     AND v_res->>'code' IS NULL,
    'the guarantee payout did not complete, got ' || v_res::text;
  ASSERT coalesce((v_res->>'merchant_borne_excess')::numeric, -1) = 0,
    'the payout reported an excess on a row the insurance covered in full: ' || v_res::text;

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_ob;
  ASSERT v_row.status = 'settled' AND v_row.settled_via = 'insurance_guarantee'
     AND v_row.settled_amount = 200 AND v_row.shortfall = 0,
    'the fully covered payout did not settle the row in full: status=' || v_row.status
      || ' via=' || COALESCE(v_row.settled_via, 'NULL')
      || ' settled=' || COALESCE(v_row.settled_amount::text, 'NULL')
      || ' shortfall=' || COALESCE(v_row.shortfall::text, 'NULL');

  ASSERT v_row.shortfall_resolution IS NULL AND v_row.shortfall_carry_id IS NULL
     AND v_row.shortfall_ledger_id IS NULL AND v_row.shortfall_audit_id IS NULL,
    'a payout whose insurance covered the row in full must name no resolution: resolution='
      || COALESCE(v_row.shortfall_resolution, 'NULL') || ' carry='
      || COALESCE(v_row.shortfall_carry_id::text, 'NULL') || ' ledger='
      || COALESCE(v_row.shortfall_ledger_id::text, 'NULL') || ' audit='
      || COALESCE(v_row.shortfall_audit_id::text, 'NULL');

  ASSERT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                  WHERE order_id = v_ord AND kind = 'guarantee_payout' AND amount = 200),
    'the payout did not credit the merchant the full covered amount';
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                      WHERE order_id = v_ord AND kind = 'merchant_borne_excess'),
    'the zero-excess payout wrote a merchant_borne_excess row, which says the merchant bore a difference that did not exist';
END $$;


ROLLBACK;
