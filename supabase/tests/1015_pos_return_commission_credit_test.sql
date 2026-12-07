-- 1015: a POS sale returned after its commission was settled nets to zero at the
-- next settlement. Run after 1015_pos_return_commission_credit_when_settled.
--
-- The assertions are about the settlement totals, not about the rows: what the
-- merchant is owed is the sum the settlement run pays, so that is what the test
-- reads. The row-level checks come after, as evidence of how the total got there.
--
-- The fixture sits in one day in 2001 so no other suite's rows are in range.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_merchant uuid := gen_random_uuid();
  v_shift uuid := gen_random_uuid();
  v_sale_full uuid := gen_random_uuid();
  v_sale_part uuid := gen_random_uuid();
  v_ret_full uuid := gen_random_uuid();
  v_ret_part uuid := gen_random_uuid();
  v_sale_red uuid := gen_random_uuid();
  v_ret_red uuid := gen_random_uuid();
  v_b jsonb;
  v_status text;
  v_n integer;
  v_g numeric;
  v_c numeric;
  v_s text;
  v_t text;
  v_settlement uuid;
BEGIN
  -- The user comes from auth.users only: that fires handle_new_user, which writes the
  -- public.users row. Writing it here as well would collide on the primary key, and the app
  -- never inserts public.users directly, so neither does this fixture. One insert, not two:
  -- a second insert of the same id fails on auth.users' primary key, which would kill the
  -- fixture before the assertion below and take the whole file with it.
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid');
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = v_owner) THEN
    RAISE EXCEPTION '1015 test: handle_new_user did not create the public.users row';
  END IF;
  UPDATE public.users SET role='owner' WHERE id=v_owner;

  -- The parents. cashier_return_sale writes a pos_returns header at 985:892 before it calls the
  -- helper, and the helper links a credit back to its sale through that header, so a fixture
  -- without them would exercise a path production cannot produce - and, worse, the sum over the
  -- sale's credits would read zero and every delta would be computed as if nothing had been
  -- credited yet.
  INSERT INTO public.merchants(id, name, owner_user_id, status)
  VALUES (v_merchant, '1015 fixture shop', v_owner, 'active');
  INSERT INTO public.pos_shifts(id, merchant_id) VALUES (v_shift, v_merchant);
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount)
  VALUES (v_sale_full, v_merchant, v_owner, '[]'::jsonb, 100, 100),
         (v_sale_part, v_merchant, v_owner, '[]'::jsonb, 50, 50);
  INSERT INTO public.pos_returns(id, merchant_id, number, kind, sale_id, shift_id, client_op_id,
                                 total_refund, refund_cash, refund_debt, refund_other)
  VALUES (v_ret_full, v_merchant, 1, 'return', v_sale_full, v_shift, gen_random_uuid(), 100, 100, 0, 0),
         (v_ret_part, v_merchant, 2, 'return', v_sale_part, v_shift, gen_random_uuid(), 20, 20, 0, 0);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- Two sales whose commission was already collected: 100 at 10% and 50 at 10%.
  INSERT INTO public.platform_commissions
    (member_id,reference_type,reference_id,gross_amount,commission_rate,
     commission_amount,net_amount,currency,status,created_at)
  VALUES
    (v_owner,'pos_sale',v_sale_full,100,10,10, 90,'EGP','settled','2001-03-04 12:00:00+00'),
    (v_owner,'pos_sale',v_sale_part, 50,10, 5, 45,'EGP','settled','2001-03-04 12:00:00+00');

  -- ── The full return of the 100 sale ──────────────────────────────────────
  v_status := public._pos_return_commission(v_sale_full, 100, 0, 100, v_ret_full);
  IF v_status IS DISTINCT FROM 'settled' THEN
    RAISE EXCEPTION '1015: a return of a settled sale returned %, expected settled', v_status;
  END IF;

  -- The collected row is untouched: it is the evidence of what was collected.
  SELECT gross_amount, commission_amount INTO v_g, v_c
    FROM public.platform_commissions
   WHERE reference_type='pos_sale' AND reference_id=v_sale_full;
  IF v_g IS DISTINCT FROM 100 OR v_c IS DISTINCT FROM 10 THEN
    RAISE EXCEPTION '1015: the settled row was mutated to gross % commission %, expected 100 and 10', v_g, v_c;
  END IF;

  -- The credit is its own row, negative, accrued, against the return header.
  SELECT count(*), max(gross_amount), max(commission_amount)
    INTO v_n, v_g, v_c
    FROM public.platform_commissions
   WHERE reference_type='pos_sale_return' AND reference_id=v_ret_full;
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1015: the full return wrote % credit rows, expected 1', v_n;
  END IF;
  IF v_g IS DISTINCT FROM -100 OR v_c IS DISTINCT FROM -10 THEN
    RAISE EXCEPTION '1015: the credit row is gross % commission %, expected -100 and -10', v_g, v_c;
  END IF;

  -- A retried return of the same header credits once, not twice.
  PERFORM public._pos_return_commission(v_sale_full, 100, 0, 100, v_ret_full);
  SELECT count(*) INTO v_n FROM public.platform_commissions
   WHERE reference_type='pos_sale_return' AND reference_id=v_ret_full;
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1015: a retried return wrote % credit rows, expected the same 1', v_n;
  END IF;

  -- ── A partial return of the 50 sale ──────────────────────────────────────
  PERFORM public._pos_return_commission(v_sale_part, 50, 0, 20, v_ret_part);

  -- The two credit rows were written now(); move them into the fixture's day so the
  -- window below can see them. The settlement sweep keys on created_at, so this is
  -- the same date the payout would have used.
  UPDATE public.platform_commissions SET created_at='2001-03-04 12:00:00+00'
   WHERE reference_type='pos_sale_return' AND reference_id IN (v_ret_full, v_ret_part);

  -- ── What the settlement pays ─────────────────────────────────────────────
  -- 10 + 5 collected, -10 - 2 credited: the platform is owed 3, not 15.
  v_b := public.platform_revenue_breakdown('2001-03-04 00:00+00'::timestamptz,
                                           '2001-03-05 00:00+00'::timestamptz, NULL);
  IF (v_b->>'total_commission')::numeric IS DISTINCT FROM 3 THEN
    RAISE EXCEPTION '1015: total_commission is %, expected 3 after both returns net out', v_b->>'total_commission';
  END IF;
  IF (v_b->>'fulfilled_commission')::numeric IS DISTINCT FROM 15 THEN
    RAISE EXCEPTION '1015: fulfilled_commission is %, expected the 15 actually collected', v_b->>'fulfilled_commission';
  END IF;
  IF (v_b->>'pending_commission')::numeric IS DISTINCT FROM -12 THEN
    RAISE EXCEPTION '1015: pending_commission is %, expected -12 waiting for the next settlement', v_b->>'pending_commission';
  END IF;

  -- ── The next settlement pays the credit ──────────────────────────────────
  -- The settlement run sweeps the computed rows in its window into settled and
  -- stamps the settlement id. Re-point them here the way it would, then read the
  -- collected figure again: it must be the net, not the gross.
  -- A real settlement row: 1026 gives the adjustment link a foreign key, so a random
  -- uuid here would be a link to nothing.
  INSERT INTO public.platform_settlements
    (admin_id, member_id, payout_type, amount, currency, status)
  VALUES (v_owner, v_owner, 'driver', 3.00, 'EGP', 'approved')
  RETURNING id INTO v_settlement;

  UPDATE public.platform_commissions SET status='settled', settlement_id=v_settlement
   WHERE reference_type='pos_sale_return'
     AND created_at >= '2001-03-04 00:00+00'::timestamptz
     AND created_at <  '2001-03-05 00:00+00'::timestamptz;
  v_b := public.platform_revenue_breakdown('2001-03-04 00:00+00'::timestamptz,
                                           '2001-03-05 00:00+00'::timestamptz, NULL);
  IF (v_b->>'total_commission')::numeric IS DISTINCT FROM 3 THEN
    RAISE EXCEPTION '1015: total_commission is % after the settlement swept the credits, expected 3', v_b->>'total_commission';
  END IF;
  IF (v_b->>'fulfilled_commission')::numeric IS DISTINCT FROM 3 THEN
    RAISE EXCEPTION '1015: fulfilled_commission is % after the settlement swept the credits, expected 3', v_b->>'fulfilled_commission';
  END IF;

  -- ── Undoing the return takes the credit back ─────────────────────────────
  -- A third settled sale on its own day: 80 at 10%, returned in full, then the
  -- return is undone. The credit was never paid, so it goes, and the collected
  -- commission stands.
  DECLARE
    v_sale_undo uuid := gen_random_uuid();
    v_ret_undo uuid := gen_random_uuid();
  BEGIN
    INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount)
    VALUES (v_sale_undo, v_merchant, v_owner, '[]'::jsonb, 80, 80);
    INSERT INTO public.pos_returns(id, merchant_id, number, kind, sale_id, shift_id, client_op_id,
                                   total_refund, refund_cash, refund_debt, refund_other)
    VALUES (v_ret_undo, v_merchant, 3, 'return', v_sale_undo, v_shift, gen_random_uuid(), 80, 80, 0, 0);
    INSERT INTO public.platform_commissions
      (member_id,reference_type,reference_id,gross_amount,commission_rate,
       commission_amount,net_amount,currency,status,created_at)
    VALUES (v_owner,'pos_sale',v_sale_undo,80,10,8,72,'EGP','settled','2001-03-06 12:00:00+00');

    PERFORM public._pos_return_commission(v_sale_undo, 80, 0, 80, v_ret_undo);
    UPDATE public.platform_commissions SET created_at='2001-03-06 12:00:00+00'
     WHERE reference_type='pos_sale_return' AND reference_id=v_ret_undo;
    v_b := public.platform_revenue_breakdown('2001-03-06 00:00+00'::timestamptz,
                                             '2001-03-07 00:00+00'::timestamptz, NULL);
    IF (v_b->>'total_commission')::numeric IS DISTINCT FROM 0 THEN
      RAISE EXCEPTION '1015: total_commission is % on the undo day before the undo, expected 0', v_b->>'total_commission';
    END IF;

    PERFORM public._pos_return_commission(v_sale_undo, 80, 80, 0, v_ret_undo);
    -- The reversal is appended at now(). The window below honours created_at, so a row left at
    -- now() is outside it and the assertion would pass by not counting the row it was written to
    -- count. Move it into the fixture day with the rows it corrects. Widening the window instead
    -- would pull every other suite's commission rows into range and make the number depend on them.
    UPDATE public.platform_commissions SET created_at='2001-03-06 12:00:00+00'
     WHERE reference_type='pos_sale_return_undo' AND reference_id=v_ret_undo;
    -- The credit is still there. Undoing a return reverses it, it does not erase it.
    SELECT count(*) INTO v_n FROM public.platform_commissions
     WHERE reference_type='pos_sale_return' AND reference_id=v_ret_undo;
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1015: undoing a return removed its credit row (% left); a ledger is corrected by appending, not by deleting', v_n;
    END IF;
    -- The reversal is its own row, the mirror of the credit, and names no settlement
    -- because this credit was never netted.
    SELECT count(*), max(gross_amount), max(commission_amount), max(adjusts_settlement_id::text)
      INTO v_n, v_g, v_c, v_s
      FROM public.platform_commissions
     WHERE reference_type='pos_sale_return_undo' AND reference_id=v_ret_undo;
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1015: the undo wrote % reversal rows, expected 1', v_n;
    END IF;
    IF v_g IS DISTINCT FROM 80 OR v_c IS DISTINCT FROM 8 THEN
      RAISE EXCEPTION '1015: the reversal is gross % commission %, expected the mirror of the credit, 80 and 8', v_g, v_c;
    END IF;
    IF v_s IS NOT NULL THEN
      RAISE EXCEPTION '1015: the reversal names settlement %, but the credit it reverses was never netted', v_s;
    END IF;
    v_b := public.platform_revenue_breakdown('2001-03-06 00:00+00'::timestamptz,
                                             '2001-03-07 00:00+00'::timestamptz, NULL);
    IF (v_b->>'total_commission')::numeric IS DISTINCT FROM 8 THEN
      RAISE EXCEPTION '1015: total_commission is % after the undo, expected the 8 collected', v_b->>'total_commission';
    END IF;

    -- ── A netted credit is reversed beside the cycle, not deleted ───────────
    -- The full-return credit from the first case was netted by the settlement above.
    -- Undoing that return appends the reversal and names the settlement it corrects;
    -- the credit row and the paid cycle both stay exactly as they were.
    PERFORM public._pos_return_commission(v_sale_full, 100, 100, 0, v_ret_full);
    -- Same reason as the undo above: the reversal of a netted credit is appended at now(), and
    -- the 2001-03-04 window can only see it once it carries the day it corrects.
    UPDATE public.platform_commissions SET created_at='2001-03-04 12:00:00+00'
     WHERE reference_type='pos_sale_return_undo' AND reference_id=v_ret_full;

    SELECT count(*), max(status), max(settlement_id::text)
      INTO v_n, v_s, v_t
      FROM public.platform_commissions
     WHERE reference_type='pos_sale_return' AND reference_id=v_ret_full;
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1015: undoing a netted return left % credit rows, expected the original 1', v_n;
    END IF;
    IF v_s IS DISTINCT FROM 'settled' OR v_t IS DISTINCT FROM v_settlement::text THEN
      RAISE EXCEPTION '1015: undoing a netted return changed the credit row (status %, settlement %), expected settled and %', v_s, v_t, v_settlement;
    END IF;

    SELECT count(*), max(gross_amount), max(adjusts_settlement_id::text)
      INTO v_n, v_g, v_t
      FROM public.platform_commissions
     WHERE reference_type='pos_sale_return_undo' AND reference_id=v_ret_full;
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1015: undoing a netted return wrote % reversal rows, expected 1', v_n;
    END IF;
    IF v_g IS DISTINCT FROM 100 THEN
      RAISE EXCEPTION '1015: the reversal of a netted credit is gross %, expected 100', v_g;
    END IF;
    IF v_t IS DISTINCT FROM v_settlement::text THEN
      RAISE EXCEPTION '1015: the reversal names settlement %, expected the settlement it corrects, %', v_t, v_settlement;
    END IF;

    -- The paid cycle still reads as it settled: 15 collected minus 12 credited.
    v_b := public.platform_revenue_breakdown('2001-03-04 00:00+00'::timestamptz,
                                             '2001-03-05 00:00+00'::timestamptz, NULL);
    IF (v_b->>'fulfilled_commission')::numeric IS DISTINCT FROM 3 THEN
      RAISE EXCEPTION '1015: fulfilled_commission is % after an undo, expected the paid cycle to still read 3', v_b->>'fulfilled_commission';
    END IF;
    IF (v_b->>'total_commission')::numeric IS DISTINCT FROM 13 THEN
      RAISE EXCEPTION '1015: total_commission is % after the reversal, expected 3 collected plus the 10 reversal', v_b->>'total_commission';
    END IF;
  END;


  -- ── A dangling settlement_id is tolerated, and the tolerance is pinned ───
  -- While 1027's foreign key is not in place a credit can name a settlement that no
  -- longer exists. The undo must still write its reversal, with a NULL link, rather
  -- than abort on a data problem that has nothing to do with this return. When 1027
  -- lands this state becomes impossible, the join becomes a plain one, and this case
  -- comes out with it in its own change.
  DECLARE
    v_sale_dang uuid := gen_random_uuid();
    v_ret_dang uuid := gen_random_uuid();
  BEGIN
    INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount)
    VALUES (v_sale_dang, v_merchant, v_owner, '[]'::jsonb, 60, 60);
    INSERT INTO public.pos_returns(id, merchant_id, number, kind, sale_id, shift_id, client_op_id,
                                   total_refund, refund_cash, refund_debt, refund_other)
    VALUES (v_ret_dang, v_merchant, 4, 'return', v_sale_dang, v_shift, gen_random_uuid(), 60, 60, 0, 0);
    INSERT INTO public.platform_commissions
      (member_id,reference_type,reference_id,gross_amount,commission_rate,
       commission_amount,net_amount,currency,status,created_at)
    VALUES (v_owner,'pos_sale',v_sale_dang,60,10,6,54,'EGP','settled','2001-03-08 12:00:00+00');

    PERFORM public._pos_return_commission(v_sale_dang, 60, 0, 60, v_ret_dang);
    UPDATE public.platform_commissions SET status='settled', settlement_id=gen_random_uuid()
     WHERE reference_type='pos_sale_return' AND reference_id=v_ret_dang;

    PERFORM public._pos_return_commission(v_sale_dang, 60, 60, 0, v_ret_dang);

    SELECT count(*), max(adjusts_settlement_id::text) INTO v_n, v_s
      FROM public.platform_commissions
     WHERE reference_type='pos_sale_return_undo' AND reference_id=v_ret_dang;
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1015: a dangling settlement_id stopped the reversal (% rows written), expected the undo to tolerate it and still write 1', v_n;
    END IF;
    IF v_s IS NOT NULL THEN
      RAISE EXCEPTION '1015: the reversal links settlement % from a credit whose settlement no longer exists, expected a NULL link', v_s;
    END IF;
  END;

  -- ── Two half returns credit the sale's commission once ───────────────────
  -- 0.10 at 10% records 0.01 of commission. Returning it in two halves must credit
  -- 0.01 in total, not 0.01 twice: the credit is the change in the cumulative
  -- commission, so the rounded halves add up to the commission on the whole.
  DECLARE
    v_sale_small uuid := gen_random_uuid();
    v_ret_a uuid := gen_random_uuid();
    v_ret_b uuid := gen_random_uuid();
    v_credit numeric;
  BEGIN
    INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount)
    VALUES (v_sale_small, v_merchant, v_owner, '[]'::jsonb, 0.10, 0.10);
    INSERT INTO public.pos_returns(id, merchant_id, number, kind, sale_id, shift_id, client_op_id,
                                   total_refund, refund_cash, refund_debt, refund_other)
    VALUES (v_ret_a, v_merchant, 5, 'return', v_sale_small, v_shift, gen_random_uuid(), 0.05, 0.05, 0, 0),
           (v_ret_b, v_merchant, 6, 'return', v_sale_small, v_shift, gen_random_uuid(), 0.03, 0.03, 0, 0);
    INSERT INTO public.platform_commissions
      (member_id,reference_type,reference_id,gross_amount,commission_rate,
       commission_amount,net_amount,currency,status,created_at)
    VALUES (v_owner,'pos_sale',v_sale_small,0.10,10,0.01,0.09,'EGP','settled','2001-03-09 12:00:00+00');

    PERFORM public._pos_return_commission(v_sale_small, 0.10, 0.00, 0.05, v_ret_a);
    PERFORM public._pos_return_commission(v_sale_small, 0.10, 0.05, 0.10, v_ret_b);

    SELECT COALESCE(sum(commission_amount), 0) INTO v_credit
      FROM public.platform_commissions
     WHERE reference_type='pos_sale_return' AND reference_id IN (v_ret_a, v_ret_b);
    IF v_credit IS DISTINCT FROM -0.01 THEN
      RAISE EXCEPTION '1015: two half returns of a 0.10 sale credited % in commission, expected the -0.01 the sale recorded', v_credit;
    END IF;
  END;

  -- ── Undoing one of two returns lands on the commission that REMAINS ──────
  -- The case the delta rule exists for, and the one a mirror cannot pass. 0.10 at 10% records
  -- 0.01. Return 0.05, then 0.03, then undo the 0.03: what is still returned is 0.05, whose
  -- commission rounds to the same 0.01 as the whole sale, so nothing should stay credited. The
  -- assertion is the ROW SET and the sum together, because a sum compared at the end can be
  -- right for the wrong reason when the wrong implementation writes a row that mirrors a zero.
  DECLARE
    v_s4 uuid := gen_random_uuid();
    v_r1 uuid := gen_random_uuid();
    v_r2 uuid := gen_random_uuid();
    v_rows integer;
    v_sum numeric;
  BEGIN
    INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount)
    VALUES (v_s4, v_merchant, v_owner, '[]'::jsonb, 0.10, 0.10);
    INSERT INTO public.pos_returns(id, merchant_id, number, kind, sale_id, shift_id, client_op_id,
                                   total_refund, refund_cash, refund_debt, refund_other)
    VALUES (v_r1, v_merchant, 7, 'return', v_s4, v_shift, gen_random_uuid(), 0.05, 0.05, 0, 0),
           (v_r2, v_merchant, 8, 'return', v_s4, v_shift, gen_random_uuid(), 0.03, 0.03, 0, 0);
    INSERT INTO public.platform_commissions
      (member_id,reference_type,reference_id,gross_amount,commission_rate,
       commission_amount,net_amount,currency,status,created_at)
    VALUES (v_owner,'pos_sale',v_s4,0.10,10,0.01,0.09,'EGP','settled','2001-03-10 12:00:00+00');

    PERFORM public._pos_return_commission(v_s4, 0.10, 0.00, 0.05, v_r1);
    PERFORM public._pos_return_commission(v_s4, 0.10, 0.05, 0.08, v_r2);
    PERFORM public._pos_return_commission(v_s4, 0.10, 0.08, 0.05, v_r2);

    SELECT count(*), COALESCE(sum(c.commission_amount), 0) INTO v_rows, v_sum
      FROM public.platform_commissions c
      JOIN public.pos_returns r ON r.id = c.reference_id
     WHERE r.sale_id = v_s4 AND c.reference_type LIKE 'pos_sale_return%';
    IF v_sum IS DISTINCT FROM 0.00 THEN
      RAISE EXCEPTION '1015: after undoing the 0.03 return the sale is credited %, expected 0.00 - the 0.05 still returned carries the same commission the whole sale recorded', v_sum;
    END IF;
    IF v_rows <> 2 THEN
      RAISE EXCEPTION '1015: the sale carries % credit rows, expected 2 (the 0.03 return and its reversal). Three means the undo mirrored a zero row instead of landing on what remains returned', v_rows;
    END IF;
  END;

  -- A return whose header is missing is refused by name rather than counted as nothing.
  DECLARE
    v_s5 uuid := gen_random_uuid();
    v_ghost uuid := gen_random_uuid();
    v_raised boolean := false;
    v_msg text;
  BEGIN
    INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount)
    VALUES (v_s5, v_merchant, v_owner, '[]'::jsonb, 30, 30);
    INSERT INTO public.platform_commissions
      (member_id,reference_type,reference_id,gross_amount,commission_rate,
       commission_amount,net_amount,currency,status,created_at)
    VALUES (v_owner,'pos_sale',v_s5,30,10,3,27,'EGP','settled','2001-03-11 12:00:00+00');
    BEGIN
      PERFORM public._pos_return_commission(v_s5, 30, 0, 10, v_ghost);
    EXCEPTION WHEN OTHERS THEN
      v_raised := true; v_msg := SQLERRM;
    END;
    IF NOT v_raised THEN
      RAISE EXCEPTION '1015: a return with no pos_returns header was credited, so a missing header reads as nothing credited';
    END IF;
    IF v_msg NOT LIKE '%return header%does not exist%' THEN
      RAISE EXCEPTION '1015: the missing-header refusal does not name the header: %', v_msg;
    END IF;
  END;

  -- ── A row that was already reduced before it settled ─────────────────────
  -- 100 at 10% with 20 returned BEFORE the settlement. 856 recomputes the row on every
  -- pre-settlement return, so what the settlement collected is the commission on the 80
  -- that remained, which is 8, not the 10 on the sale's original total. A further 30
  -- returned afterwards leaves 50 of goods, whose commission is 5, so the credit is -3
  -- and the net commission is 5.
  --
  -- This is the case that separates the two possible bases. Against the sale's original
  -- total the credit would be -(f(100) - f(50)) = -5 and the merchant would be left
  -- charged 3 for goods the customer kept; against what the row actually recorded it is
  -- -(8 - 5) = -3 and the books land on 5. A test that only ever settles a row whose
  -- gross equals the sale total cannot tell those apart, which is why this fixture builds
  -- the reduced row by hand instead of reusing one of the sales above.
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount)
  VALUES (v_sale_red, v_merchant, v_owner, '[]'::jsonb, 100, 100);
  INSERT INTO public.pos_returns(id, merchant_id, number, kind, sale_id, shift_id, client_op_id,
                                 total_refund, refund_cash, refund_debt, refund_other)
  VALUES (v_ret_red, v_merchant, 9, 'return', v_sale_red, v_shift, gen_random_uuid(), 50, 50, 0, 0);
  INSERT INTO public.platform_commissions
    (member_id,reference_type,reference_id,gross_amount,commission_rate,
     commission_amount,net_amount,currency,status,created_at)
  VALUES
    (v_owner,'pos_sale',v_sale_red,80,10,8,72,'EGP','settled','2001-03-07 12:00:00+00');

  PERFORM public._pos_return_commission(v_sale_red, 100, 20, 50, v_ret_red);
  SELECT commission_amount INTO v_c FROM public.platform_commissions
   WHERE reference_type='pos_sale_return' AND reference_id=v_ret_red;
  IF v_c IS DISTINCT FROM -3 THEN
    RAISE EXCEPTION '1015: a return against a row reduced at settlement credited %, expected -3: the settled row recorded 8 on the 80 that remained, the commission on the 50 still held is 5, so the difference is 3', v_c;
  END IF;
  SELECT sum(commission_amount) INTO v_c FROM public.platform_commissions
   WHERE reference_id = v_sale_red AND reference_type IN ('pos_sale','pos_sale_return');
  IF v_c IS DISTINCT FROM 5 THEN
    RAISE EXCEPTION '1015: the sale''s net commission after the return is %, expected 5 - the commission on the 50 the customer kept', v_c;
  END IF;

  -- The old overload is gone: nothing can reach the behaviour this replaces.
  IF to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric)') IS NOT NULL THEN
    RAISE EXCEPTION '1015: the 4-argument _pos_return_commission is still installed';
  END IF;
END
$$;

ROLLBACK;
