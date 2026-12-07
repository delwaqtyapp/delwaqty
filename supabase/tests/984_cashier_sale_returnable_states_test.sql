-- Run after 984. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- cashier_sale_returnable is what a cashier reads before handing money back, and what a
-- requeued void reads before it decides whether the reversal still stands. It is a report,
-- never a refusal: every state below comes back ok true. Proves:
--   A. a completed sale with no returns reports its full quantity refundable and 0 returned;
--   B. a VOIDED sale also reports its full quantity refundable and 0 returned. This is the
--      finding, not a fixture accident: refundable_qty is computed from the sale's items and
--      pos_return_lines alone, so it cannot tell a voided sale from a live one. Any client that
--      reads it as "can this still be returned" is wrong, and status is the only discriminator.
--      The till's requeue guard therefore reads status, and this test is what pins that;
--   C. a voided sale that was partly returned reports both facts: status voided, returned_total
--      40, and the quantity left over. Money and quantity move together;
--   D. a completed sale that was fully returned reports 0 refundable;
--   E. a sale that is not on the server answers ok false, code SALE_NOT_FOUND - a definite
--      answer, not an empty report;
--   F. another shop's owner is refused with Not authorized, and anon with no JWT likewise.
--      The function is SECURITY DEFINER and owner-only on purpose: it moves cash.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  own  uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  mer  uuid := gen_random_uuid();
  shf  uuid := gen_random_uuid();
  s_a  uuid := gen_random_uuid();   -- completed, no returns
  s_b  uuid := gen_random_uuid();   -- voided, no returns
  s_c  uuid := gen_random_uuid();   -- voided after a partial return
  s_d  uuid := gen_random_uuid();   -- completed, fully returned
  r_c  uuid := gen_random_uuid();
  r_d  uuid := gen_random_uuid();
  r jsonb;
  v_caught boolean;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z984.owner@example.invalid'),
                                          (other, 'z984.other@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (mer, 'z984-shop', own, 'food', 'active');
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opening_float, client_op_id)
    VALUES (shf, mer, own, 100, gen_random_uuid());
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount,
                               total_amount, payment_method, status, idempotency_key, shift_id)
    VALUES
    (s_a, mer, own, '[{"name":"item","qty":1,"unit_price":100,"line_total":100}]'::jsonb,
     100, 0, 100, 'cash', 'completed', 's984-a', shf),
    (s_b, mer, own, '[{"name":"item","qty":1,"unit_price":100,"line_total":100}]'::jsonb,
     100, 0, 100, 'cash', 'voided',    's984-b', shf),
    (s_c, mer, own, '[{"name":"item","qty":1,"unit_price":100,"line_total":100}]'::jsonb,
     100, 0, 100, 'cash', 'voided',    's984-c', shf),
    (s_d, mer, own, '[{"name":"item","qty":1,"unit_price":100,"line_total":100}]'::jsonb,
     100, 0, 100, 'cash', 'completed', 's984-d', shf);
  INSERT INTO public.pos_returns(id, merchant_id, number, kind, sale_id, shift_id, client_op_id,
                                 total_refund, refund_cash, refund_debt, refund_other)
    VALUES (r_c, mer, 1, 'return', s_c, shf, gen_random_uuid(), 40, 40, 0, 0),
           (r_d, mer, 2, 'return', s_d, shf, gen_random_uuid(), 100, 100, 0, 0);
  INSERT INTO public.pos_return_lines(return_id, sale_id, line_index, name, qty, amount)
    VALUES (r_c, s_c, 0, 'item', 0.4, 40),
           (r_d, s_d, 0, 'item', 1, 100);

  PERFORM set_config('request.jwt.claims',
                     json_build_object('sub', own, 'role', 'authenticated')::text, true);

  -- A. completed, nothing returned.
  r := public.cashier_sale_returnable(mer, s_a::text);
  ASSERT (r->>'ok')::boolean IS TRUE, '984 A: a live sale must report ok, got ' || r::text;
  ASSERT r->>'status' = 'completed', '984 A: status must be completed, got ' || coalesce(r->>'status','<null>');
  ASSERT (r->>'returned_total')::numeric = 0, '984 A: nothing was returned, got ' || coalesce(r->>'returned_total','<null>');
  ASSERT (r->'lines'->0->>'refundable_qty')::numeric = 1, '984 A: the whole unit is refundable, got ' || coalesce(r->'lines'->0->>'refundable_qty','<null>');

  -- B. voided, nothing returned. The quantity is UNCHANGED by the void - that is the finding.
  r := public.cashier_sale_returnable(mer, s_b::text);
  ASSERT (r->>'ok')::boolean IS TRUE, '984 B: a voided sale must still report, got ' || r::text;
  ASSERT r->>'status' = 'voided', '984 B: status must be voided, got ' || coalesce(r->>'status','<null>');
  ASSERT (r->>'returned_total')::numeric = 0, '984 B: nothing was returned, got ' || coalesce(r->>'returned_total','<null>');
  ASSERT (r->'lines'->0->>'refundable_qty')::numeric = 1,
    '984 B: a voided sale reports its FULL quantity refundable. If this ever starts reporting 0, '
    || 'the report changed shape and every reader that used it as "can still be returned" must be '
    || 're-examined - it was never a safe test, but it was a load-bearing wrong one. Got '
    || coalesce(r->'lines'->0->>'refundable_qty','<null>');

  -- C. voided after a partial return: both facts, and they move together.
  r := public.cashier_sale_returnable(mer, s_c::text);
  ASSERT r->>'status' = 'voided', '984 C: status must be voided, got ' || coalesce(r->>'status','<null>');
  ASSERT (r->>'returned_total')::numeric = 40, '984 C: 40.00 was handed back, got ' || coalesce(r->>'returned_total','<null>');
  ASSERT (r->'lines'->0->>'refundable_qty')::numeric = 0.6, '984 C: 0.6 of the unit is left, got ' || coalesce(r->'lines'->0->>'refundable_qty','<null>');
  ASSERT (r->'lines'->0->>'returned_qty')::numeric = 0.4, '984 C: 0.4 of the unit came back, got ' || coalesce(r->'lines'->0->>'returned_qty','<null>');

  -- D. completed and fully returned: nothing left to give back.
  r := public.cashier_sale_returnable(mer, s_d::text);
  ASSERT r->>'status' = 'completed', '984 D: status must be completed, got ' || coalesce(r->>'status','<null>');
  ASSERT (r->>'returned_total')::numeric = 100, '984 D: the whole sale came back, got ' || coalesce(r->>'returned_total','<null>');
  ASSERT (r->'lines'->0->>'refundable_qty')::numeric = 0, '984 D: nothing is left, got ' || coalesce(r->'lines'->0->>'refundable_qty','<null>');

  -- E. a sale the server does not have: a definite answer, not an empty report.
  r := public.cashier_sale_returnable(mer, 'z984-no-such-sale');
  ASSERT (r->>'ok')::boolean IS FALSE, '984 E: a missing sale must report ok false, got ' || r::text;
  ASSERT r->>'code' = 'SALE_NOT_FOUND', '984 E: expected SALE_NOT_FOUND, got ' || coalesce(r->>'code','<null>');
  ASSERT r->'lines' IS NULL, '984 E: a missing sale must not carry lines, got ' || coalesce((r->'lines')::text,'<null>');

  -- F. another shop's owner.
  PERFORM set_config('request.jwt.claims',
                     json_build_object('sub', other, 'role', 'authenticated')::text, true);
  v_caught := false;
  BEGIN
    r := public.cashier_sale_returnable(mer, s_a::text);
  EXCEPTION WHEN raise_exception THEN
    v_caught := position('Not authorized' IN SQLERRM) > 0;
  END;
  ASSERT v_caught, '984 F: another shop''s owner must be refused with Not authorized';

  -- G. anon, with no JWT at all.
  PERFORM set_config('request.jwt.claims', '', true);
  v_caught := false;
  BEGIN
    r := public.cashier_sale_returnable(mer, s_a::text);
  EXCEPTION WHEN raise_exception THEN
    v_caught := position('Not authorized' IN SQLERRM) > 0;
  END;
  ASSERT v_caught, '984 G: anon with no JWT must be refused with Not authorized';
END
$$;
ROLLBACK;
