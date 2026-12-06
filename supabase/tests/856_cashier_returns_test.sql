-- Run after 837 and 856. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 856: returns at the till. Proves:
--   A. seven visits over three awkward lines (a discount that does not divide, qty
--      5/3/7) sum to the sale total EXACTLY, and the cash/debt/other split sums too;
--   B. a return above the refundable quantity is refused and writes nothing;
--   C. a full return reverses the commission row; a partial one scales it;
--   D. undo writes a negative 'return_undo' row (nothing deleted), restores stock,
--      debt and commission, is refused a second time, and is refused once the
--      shift that took the return is closed;
--   E. a voided sale cannot be returned; a sale with returns cannot be voided;
--   F. a settled commission is not touched: the return is allowed and a plain
--      Arabic flag row says the owner owes nothing;
--   G. the shift close subtracts the cash returned and records it;
--   H. a non-owner is refused; no open shift is refused; replay is idempotent;
--   I. no wallet row is written for a return (the platform refund path is not used);
--   J. a prior-day sale (shift already closed) can still be returned.
BEGIN;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  oth uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  cust uuid := gen_random_uuid();
  shf uuid := gen_random_uuid();
  shf_old uuid := gen_random_uuid();
  prod0 uuid := gen_random_uuid();
  prod1 uuid := gen_random_uuid();
  prod2 uuid := gen_random_uuid();
  s1 uuid := gen_random_uuid();   -- awkward three-line sale, mixed payment, with debt
  s2 uuid := gen_random_uuid();   -- simple cash sale (undo)
  s3 uuid := gen_random_uuid();   -- settled commission
  s4 uuid := gen_random_uuid();   -- voided
  s5 uuid := gen_random_uuid();   -- prior-day sale in a closed shift
  r jsonb; r2 jsonb; v_id uuid; v_n int; v_n2 int; v_sum numeric; v_x numeric; v_status text; v_err text;
  v_wallet_before int;
  v_items jsonb; v_tot numeric; v_cashs numeric; v_debts numeric; v_others numeric; v_k int; v_first uuid; v_first_cash numeric; v_first_debt numeric; v_first_total numeric; v_first_other numeric; v_cash_before numeric;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z856.owner@example.invalid'), (oth, 'z856.other@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status,latitude,longitude) VALUES (mer, 'z856-shop', own, 'food', 'active',30.0444,31.2357);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, '856-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available) VALUES
    (prod0, mer, 'p0', 3.33, 100, true), (prod1, mer, 'p1', 7.77, 100, true), (prod2, mer, 'p2', 1.19, 100, true);
  INSERT INTO public.pos_customers(id, merchant_id, name) VALUES (cust, mer, 'z856 customer');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, is_active, effective_from)
    VALUES ('account', own::text, 3.0, true, CURRENT_DATE);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opening_float, client_op_id, opened_at, closed_at)
    VALUES (shf_old, mer, own, 50, gen_random_uuid(), now() - interval '1 day', now() - interval '20 hours');

  -- no open shift yet
  PERFORM set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
                               payment_method, status, idempotency_key, shift_id)
    VALUES (s5, mer, own, jsonb_build_array(jsonb_build_object('name','old','qty',2,'unit_price',10,'line_total',20)),
            20, 0, 20, 'cash', 'completed', 's5-op', shf_old);
  INSERT INTO public.pos_sale_payments(sale_id, method, amount) VALUES (s5, 'cash', 20);
  r := public.cashier_return_sale(mer, 's5-op', '[{"line_index":0,"qty":1}]'::jsonb, 'x', gen_random_uuid());
  ASSERT r->>'code' = 'NO_OPEN_SHIFT', '856 H: with no open shift the return must be refused, got ' || r::text;

  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opening_float, client_op_id)
    VALUES (shf, mer, own, 100, gen_random_uuid());

  -- s1: lines 16.65 + 23.31 + 8.33 = 48.29, discount 4.07, total 44.22
  v_items := jsonb_build_array(
    jsonb_build_object('product_id', prod0, 'name', 'p0', 'qty', 5, 'unit_price', 3.33, 'line_total', 16.65, 'stock_applied', 5),
    jsonb_build_object('product_id', prod1, 'name', 'p1', 'qty', 3, 'unit_price', 7.77, 'line_total', 23.31, 'stock_applied', 3),
    jsonb_build_object('product_id', prod2, 'name', 'p2', 'qty', 7, 'unit_price', 1.19, 'line_total', 8.33, 'stock_applied', 7));
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
                               payment_method, status, idempotency_key, shift_id, pos_customer_id)
    VALUES (s1, mer, own, v_items, 48.29, 4.07, 44.22, 'cash', 'completed', 's1-op', shf, cust);
  INSERT INTO public.pos_sale_payments(sale_id, method, amount) VALUES (s1,'cash',20.00),(s1,'instapay',10.00),(s1,'deferred',14.22);
  INSERT INTO public.pos_debt_ledger(merchant_id, customer_id, sale_id, kind, amount, created_by)
    VALUES (mer, cust, s1, 'charge', 14.22, own);
  INSERT INTO public.platform_commissions(member_id, reference_type, reference_id, gross_amount, commission_rate,
      commission_amount, net_amount, currency, status)
    VALUES (own, 'pos_sale', s1, 44.22, 3, public.calculate_commission(44.22, 3), 44.22 - public.calculate_commission(44.22, 3), 'EGP', 'computed');
  UPDATE public.products SET stock_quantity = 100 - 5 WHERE id = prod0;
  UPDATE public.products SET stock_quantity = 100 - 3 WHERE id = prod1;
  UPDATE public.products SET stock_quantity = 100 - 7 WHERE id = prod2;
  SELECT count(*) INTO v_wallet_before FROM public.wallet_transactions;

  -- G (setup): s1's cash is 20.00 of the shift
  -- A: visit 1 = one unit of each line. Seven visits in all (the longest line has 7
  -- units); per-visit rounding without the cumulative form adds up to 44.24 here.
  r := public.cashier_return_sale(mer, 's1-op',
    '[{"line_index":0,"qty":1},{"line_index":1,"qty":1},{"line_index":2,"qty":1}]'::jsonb, 'visit 1', gen_random_uuid());
  ASSERT (r->>'ok')::boolean, '856 A: visit 1 refused: ' || r::text;
  v_first := (r->>'return_id')::uuid; v_first_cash := (r->>'refund_cash')::numeric; v_first_debt := (r->>'refund_debt')::numeric;
  ASSERT (r->>'total_refund')::numeric > 0, '856 A: visit 1 refunded nothing';
  ASSERT (r->>'refund_cash')::numeric + (r->>'refund_debt')::numeric + (r->>'refund_other')::numeric = (r->>'total_refund')::numeric,
    '856 A: visit 1 split does not sum to the refund';
  -- B: over-return refused, nothing written
  SELECT count(*) INTO v_n FROM public.pos_returns WHERE sale_id = s1;
  r2 := public.cashier_return_sale(mer, 's1-op', '[{"line_index":0,"qty":5}]'::jsonb, 'too many', gen_random_uuid());
  ASSERT r2->>'code' = 'QTY_EXCEEDS_REFUNDABLE' AND (r2->>'refundable_qty')::numeric = 4,
    '856 B: 5 more of line 0 (4 left) must be refused with refundable 4, got ' || r2::text;
  SELECT count(*) INTO v_n2 FROM public.pos_returns WHERE sale_id = s1;
  ASSERT v_n = v_n2, '856 B: a refused return wrote a row';
  -- C (partial): the commission row scaled to the net still sold
  SELECT gross_amount INTO v_x FROM public.platform_commissions WHERE reference_type='pos_sale' AND reference_id = s1;
  ASSERT v_x = 44.22 - (r->>'total_refund')::numeric, '856 C: partial return must scale the commission gross';
  -- A: visits 2..7, one unit of every line that still has units
  v_tot := (r->>'total_refund')::numeric; v_cashs := (r->>'refund_cash')::numeric;
  v_debts := (r->>'refund_debt')::numeric; v_others := (r->>'refund_other')::numeric;
  FOR v_k IN 2 .. 7 LOOP
    r2 := public.cashier_return_sale(mer, 's1-op',
      CASE WHEN v_k <= 3 THEN '[{"line_index":0,"qty":1},{"line_index":1,"qty":1},{"line_index":2,"qty":1}]'
           WHEN v_k <= 5 THEN '[{"line_index":0,"qty":1},{"line_index":2,"qty":1}]'
           ELSE '[{"line_index":2,"qty":1}]' END::jsonb, 'visit ' || v_k, gen_random_uuid());
    ASSERT (r2->>'ok')::boolean, '856 A: visit ' || v_k || ' refused: ' || r2::text;
    v_tot := v_tot + (r2->>'total_refund')::numeric; v_cashs := v_cashs + (r2->>'refund_cash')::numeric;
    v_debts := v_debts + (r2->>'refund_debt')::numeric; v_others := v_others + (r2->>'refund_other')::numeric;
  END LOOP;
  ASSERT v_tot = 44.22, '856 A: seven visits must sum to exactly 44.22, got ' || v_tot::text;
  ASSERT v_cashs = 20.00, '856 A: cash over the visits must be exactly 20.00, got ' || v_cashs::text;
  ASSERT v_debts = 14.22, '856 A: debt over the visits must be exactly 14.22, got ' || v_debts::text;
  ASSERT v_others = 10.00, '856 A: other over the visits must be exactly 10.00, got ' || v_others::text;
  SELECT sum(amount) INTO v_sum FROM public.pos_return_lines WHERE sale_id = s1;
  ASSERT v_sum = 44.22, '856 A: line amounts must sum to the sale total, got ' || v_sum::text;
  SELECT status INTO v_status FROM public.platform_commissions WHERE reference_type='pos_sale' AND reference_id = s1;
  ASSERT v_status = 'reversed', '856 C: a fully returned sale must reverse its commission, got ' || v_status;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = prod0) = 100
     AND (SELECT stock_quantity FROM public.products WHERE id = prod1) = 100
     AND (SELECT stock_quantity FROM public.products WHERE id = prod2) = 100, '856 A: stock must be fully restored';
  ASSERT (SELECT COALESCE(sum(CASE kind WHEN 'charge' THEN amount WHEN 'reversal' THEN -amount END),0)
            FROM public.pos_debt_ledger WHERE sale_id = s1) = 0, '856 A: the customer debt for the sale must be cleared';
  ASSERT public.cashier_return_sale(mer, 's1-op', '[{"line_index":0,"qty":1}]'::jsonb, 'again', gen_random_uuid())->>'code' = 'QTY_EXCEEDS_REFUNDABLE',
    '856 A: nothing is left to return';
  -- E: a sale with returns cannot be voided
  BEGIN
    UPDATE public.pos_sales SET status = 'voided' WHERE id = s1;
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'SALE_HAS_RETURNS', '856 E: a sale with returns must not be voidable, got ' || coalesce(v_err,'no error');
  -- H: replay
  SELECT count(*) INTO v_n FROM public.pos_returns WHERE merchant_id = mer;
  v_id := gen_random_uuid();
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount, payment_method, status, idempotency_key, shift_id)
    VALUES (s2, mer, own, jsonb_build_array(jsonb_build_object('product_id', prod0, 'name','p0','qty',4,'unit_price',10,'line_total',40,'stock_applied',4)),
            40, 0, 40, 'cash', 'completed', 's2-op', shf);
  INSERT INTO public.pos_sale_payments(sale_id, method, amount) VALUES (s2, 'cash', 40);
  UPDATE public.products SET stock_quantity = 96 WHERE id = prod0;
  INSERT INTO public.platform_commissions(member_id, reference_type, reference_id, gross_amount, commission_rate, commission_amount, net_amount, currency, status)
    VALUES (own, 'pos_sale', s2, 40, 3, public.calculate_commission(40,3), 40 - public.calculate_commission(40,3), 'EGP', 'computed');
  r := public.cashier_return_sale(mer, 's2-op', '[{"line_index":0,"qty":1}]'::jsonb, 'one', v_id);
  ASSERT (r->>'ok')::boolean AND (r->>'total_refund')::numeric = 10 AND (r->>'refund_cash')::numeric = 10, '856 D: return of 1 of 4 at 10 = 10 cash: ' || r::text;
  SELECT count(*) INTO v_n FROM public.pos_returns WHERE merchant_id = mer;
  r2 := public.cashier_return_sale(mer, 's2-op', '[{"line_index":0,"qty":1}]'::jsonb, 'one', v_id);
  ASSERT (r2->>'duplicate')::boolean AND r2->>'return_id' = r->>'return_id', '856 H: a replayed op id must return the same return';
  SELECT count(*) INTO v_n2 FROM public.pos_returns WHERE merchant_id = mer;
  ASSERT v_n = v_n2, '856 H: a replay wrote a second row';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = prod0) = 97, '856 D: stock after the return';
  -- D: undo
  r2 := public.cashier_return_undo(mer, (r->>'return_id')::uuid, gen_random_uuid());
  ASSERT (r2->>'ok')::boolean AND (r2->>'total_refund')::numeric = -10, '856 D: undo refused: ' || r2::text;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = prod0) = 96, '856 D: undo must take the stock back out';
  ASSERT (SELECT count(*) FROM public.pos_returns WHERE kind = 'return_undo' AND undoes_return_id = (r->>'return_id')::uuid) = 1
     AND EXISTS (SELECT 1 FROM public.pos_returns WHERE id = (r->>'return_id')::uuid), '856 D: undo must add a row and keep the original';
  ASSERT (SELECT sum(total_refund) FROM public.pos_returns WHERE sale_id = s2) = 0, '856 D: return and undo must net to zero';
  SELECT gross_amount INTO v_x FROM public.platform_commissions WHERE reference_type='pos_sale' AND reference_id = s2;
  ASSERT v_x = 40, '856 D: undo must restore the commission gross';
  ASSERT public.cashier_return_undo(mer, (r->>'return_id')::uuid, gen_random_uuid())->>'code' = 'ALREADY_UNDONE', '856 D: second undo';
  -- D/J: after the shift closes, undo is refused. Return again, close, then undo.
  r := public.cashier_return_sale(mer, 's2-op', '[{"line_index":0,"qty":2}]'::jsonb, 'two', gen_random_uuid());
  ASSERT (r->>'ok')::boolean AND (r->>'refund_cash')::numeric = 20, '856 G: a 20.00 cash return';

  -- F: settled commission
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount, payment_method, status, idempotency_key, shift_id)
    VALUES (s3, mer, own, jsonb_build_array(jsonb_build_object('name','p','qty',2,'unit_price',50,'line_total',100)), 100, 0, 100, 'cash', 'completed', 's3-op', shf);
  INSERT INTO public.platform_commissions(member_id, reference_type, reference_id, gross_amount, commission_rate, commission_amount, net_amount, currency, status)
    VALUES (own, 'pos_sale', s3, 100, 3, 3, 97, 'EGP', 'settled');
  r2 := public.cashier_return_sale(mer, 's3-op', '[{"line_index":0,"qty":1}]'::jsonb, 'settled', gen_random_uuid());
  ASSERT (r2->>'ok')::boolean AND (r2->>'commission_flag')::boolean, '856 F: a settled-commission return must be allowed and flagged: ' || r2::text;
  SELECT gross_amount INTO v_x FROM public.platform_commissions WHERE reference_type='pos_sale' AND reference_id = s3;
  ASSERT v_x = 100, '856 F: a settled commission must not be touched';
  ASSERT (SELECT message_ar FROM public.pos_return_flags WHERE return_id = (r2->>'return_id')::uuid) LIKE '%لا يترتب عليك أي مبلغ%',
    '856 F: the flag must say in Arabic that the owner owes nothing';
  ASSERT jsonb_array_length(public.cashier_returns_list(mer)->'returns') >= 3, '856 F: the owner list must show the returns';
  ASSERT jsonb_array_length((public.cashier_returns_list(mer)->'returns')->0->'flags') >= 0, '856 F: list shape';
  ASSERT (public.cashier_returns_list(mer)->>'open_shift_cash_returned')::numeric
       = (SELECT COALESCE(sum(refund_cash),0) FROM public.pos_returns WHERE shift_id = shf),
    '856 F: the list must carry the open shift''s cash returned, as the server sums it';

  -- E: a voided sale cannot be returned
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount, payment_method, status, idempotency_key, shift_id)
    VALUES (s4, mer, own, jsonb_build_array(jsonb_build_object('name','v','qty',1,'unit_price',5,'line_total',5)), 5, 0, 5, 'cash', 'voided', 's4-op', shf);
  ASSERT public.cashier_return_sale(mer, 's4-op', '[{"line_index":0,"qty":1}]'::jsonb, 'v', gen_random_uuid())->>'code' = 'SALE_VOIDED', '856 E: voided sale';

  -- J: a sale from a closed shift can be returned today, in today's shift
  r := public.cashier_return_sale(mer, 's5-op', '[{"line_index":0,"qty":1}]'::jsonb, 'yesterday', gen_random_uuid());
  ASSERT (r->>'ok')::boolean AND (r->>'refund_cash')::numeric = 10, '856 J: a prior-day sale must be returnable: ' || r::text;
  ASSERT (SELECT shift_id FROM public.pos_returns WHERE id = (r->>'return_id')::uuid) = shf, '856 J: the cash goes out of today''s shift';

  -- I: no wallet money
  ASSERT (SELECT count(*) FROM public.wallet_transactions) = v_wallet_before, '856 I: a till return must not write wallet transactions';

  -- D (split): undoing a visit of the debt sale reverses the SAME split: cash back into the
  -- drawer, debt re-charged, other unwound, as its own negative row.
  SELECT total_refund, refund_other INTO v_first_total, v_first_other FROM public.pos_returns WHERE id = v_first;
  ASSERT v_first_debt > 0 AND v_first_cash > 0, '856 D: the first visit must have a cash and a debt part for this test';
  SELECT COALESCE(sum(refund_cash),0) INTO v_cash_before FROM public.pos_returns WHERE shift_id = shf;
  r := public.cashier_return_undo(mer, v_first, gen_random_uuid());
  ASSERT (r->>'ok')::boolean, '856 D: undo of a debt visit refused: ' || r::text;
  ASSERT (r->>'refund_cash')::numeric = -v_first_cash AND (r->>'refund_debt')::numeric = -v_first_debt
     AND (r->>'refund_other')::numeric = -v_first_other AND (r->>'total_refund')::numeric = -v_first_total,
    '856 D: undo must negate cash, debt and other as the return made them: ' || r::text;
  ASSERT (SELECT COALESCE(sum(refund_cash),0) FROM public.pos_returns WHERE shift_id = shf) = v_cash_before - v_first_cash,
    '856 D: the drawer must get the undone cash back (shift cash returned drops by it)';
  ASSERT (SELECT COALESCE(sum(CASE kind WHEN 'charge' THEN amount WHEN 'reversal' THEN -amount END),0)
            FROM public.pos_debt_ledger WHERE sale_id = s1) = v_first_debt,
    '856 D: undo must re-charge exactly the debt the return took off';
  ASSERT (SELECT status FROM public.platform_commissions WHERE reference_type='pos_sale' AND reference_id = s1) = 'computed',
    '856 D: undoing part of a fully returned sale must reopen its commission';

  -- G: close. Returns' cash in shf: s1 20.00 + s2 20 + s3 50 + s5 10 = 100.00 (s1's cash 20 + s2 20 returned of cash sold ...)
  SELECT COALESCE(sum(refund_cash),0) INTO v_x FROM public.pos_returns WHERE shift_id = shf;
  r := public.cashier_daily_close(mer, shf, 0);
  ASSERT (r->>'ok')::boolean, '856 G: close refused: ' || r::text;
  ASSERT (r->>'returns_cash')::numeric = v_x, '856 G: the close must report the returned cash';
  ASSERT (r->>'returns_cash_out')::numeric - (r->>'returns_cash_undone')::numeric = v_x
     AND (r->>'returns_cash_undone')::numeric = v_first_cash + 10, '856 G: the close must show both directions (this visit plus the 10.00 undone on s2)';
  ASSERT (r->>'expected_cash')::numeric = 100 + (SELECT COALESCE(sum(p.amount),0) FROM public.pos_sale_payments p JOIN public.pos_sales s ON s.id=p.sale_id
        WHERE s.shift_id = shf AND s.status='completed' AND p.method='cash')
        + (SELECT COALESCE(sum(s.total_amount),0) FROM public.pos_sales s WHERE s.shift_id = shf AND s.status='completed' AND s.payment_method='cash'
             AND NOT EXISTS (SELECT 1 FROM public.pos_sale_payments p WHERE p.sale_id = s.id)) - v_x,
    '856 G: expected cash must be float + cash sales - cash returned';
  -- D: after the close, undo is refused
  ASSERT public.cashier_return_undo(mer, (SELECT id FROM public.pos_returns WHERE sale_id = s2 AND kind='return' AND total_refund = 20), gen_random_uuid())->>'code' = 'UNDO_SHIFT_CLOSED',
    '856 D: undo after the close must be refused';

  -- H: a non-owner is refused
  PERFORM set_config('request.jwt.claims', json_build_object('sub', oth, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM public.cashier_return_sale(mer, 's2-op', '[{"line_index":0,"qty":1}]'::jsonb, 'x', gen_random_uuid());
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authorized', '856 H: a non-owner must be refused, got ' || coalesce(v_err,'no error');

  -- grants
  ASSERT NOT has_function_privilege('anon', 'public.cashier_return_sale(uuid,text,jsonb,text,uuid)', 'EXECUTE'), '856: anon can return sales';
  ASSERT NOT has_table_privilege('authenticated', 'public.pos_returns', 'INSERT'), '856: authenticated can write pos_returns';
END $$;
ROLLBACK;
