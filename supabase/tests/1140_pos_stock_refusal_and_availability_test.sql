-- 1140: the three things the series must never get wrong again.
--
-- 1. A sale past the stock is refused AND the number does not move. This is the test
--    that would have caught the FOUND clobber in 1134's surgery: the two
--    PERFORM set_config calls sat between the guarded decrement and the IF NOT FOUND
--    that read its result, PERFORM sets FOUND, and the raise was dead code. The sale
--    was recorded, nothing was raised, and the count stayed where it was.
-- 2. Availability follows stock in both directions: sold to zero it goes off sale, and
--    restocked it comes back. 617's adjust_stock set is_available and 1131's totals
--    write replaced it without the line, so both directions were broken. 3. A value the
--    merchant set is left alone: the accountant derives availability only where the
--    number it holds is one the derivation could have produced.
--
-- Fixtures are named zz1140. Synthetic only.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_err   text;
  v_res   jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text || '@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role, user_type, verification_status, username, account_status)
    VALUES (v_owner, v_owner::text || '@example.invalid', 'customer', 'customer', 'approved',
            'zz1140owner', 'active')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_mer, 'zz1140-shop', v_owner, 'food', 'active');
  INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available)
    VALUES (v_p, v_mer, 'zz1140-rice', 'أرز', 120, 2, true);

  -- 1) sell 3 against 2: refused, and the number is still 2
  BEGIN
    PERFORM public._price_order_line(v_mer, jsonb_build_object('product_id', v_p, 'quantity', 3), true);
    RAISE EXCEPTION 'zz1140 sentinel: an over-stock sale was allowed';
  EXCEPTION
    WHEN raise_exception THEN
      IF SQLERRM LIKE 'zz1140 sentinel:%' THEN RAISE; END IF;
      v_err := SQLERRM;
  END;
  ASSERT v_err LIKE 'INSUFFICIENT_STOCK%',
    format('1140: an over-stock sale was not refused with INSUFFICIENT_STOCK (got %)', coalesce(v_err, 'no error'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 2,
    '1140: the refused sale moved the stock anyway';

  -- 2) sell exactly 2: allowed, and the product goes off sale
  PERFORM public._price_order_line(v_mer, jsonb_build_object('product_id', v_p, 'quantity', 2), true);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 0,
    '1140: selling the whole shelf did not reach zero';
  ASSERT (SELECT is_available FROM public.products WHERE id = v_p) IS FALSE,
    '1140: a product at zero stock is still available, so the storefront offers what the shop cannot sell';

  -- 3) restock: it comes back on sale
  UPDATE public.products SET stock_quantity = 4 WHERE id = v_p;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 4,
    '1140: the restock did not land';
  ASSERT (SELECT is_available FROM public.products WHERE id = v_p) IS TRUE,
    '1140: a restocked product stayed off sale, so a shop that counts its stock back in still cannot sell it';

  -- 4) a merchant's own hide is not undone by a stock movement. The value disagrees with
  --    the stock it had, so it is a person's decision rather than a derived number, and the
  --    accountant has to leave it alone. Without this case a future "just derive it" edit
  --    would quietly relist every product a merchant had withdrawn.
  UPDATE public.products SET is_available = false WHERE id = v_p;
  UPDATE public.products SET stock_quantity = 3 WHERE id = v_p;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 3,
    '1140: the stock movement on a hidden product did not land';
  ASSERT (SELECT is_available FROM public.products WHERE id = v_p) IS FALSE,
    '1140: a stock movement turned a product the merchant had hidden back on sale';

  -- 5) the same hide survives a receive through the app's door. pos_stock_apply ends in
  --    _pos_stock_write_totals, which derived is_available unconditionally, so a merchant
  --    who withdrew a product and then booked stock in had it relisted - the same defect
  --    as case 2, at the other entry point. Both halves are one mechanism, so both are
  --    tested here rather than in a file of their own.
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'receive', p_qty => 4,
    p_place => 'store', p_batch_no => 'zz1140-L1');
  ASSERT (v_res->>'ok')::boolean, format('1140: the receive failed: %s', v_res);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 7,
    '1140: the receive did not reach the total';
  ASSERT (SELECT is_available FROM public.products WHERE id = v_p) IS FALSE,
    '1140: a receive through pos_stock_apply put a product the merchant had hidden back on sale';
  ASSERT (SELECT withdrawn_at IS NOT NULL FROM public.products WHERE id = v_p),
    '1140: the merchant''s hide was never recorded as a withdrawal, so the next stock movement could relist it';

  -- 6) sold to zero and restocked, a withdrawn product stays off sale. This is the case
  --    one boolean could not hold: at zero stock "sold out" and "withdrawn" look the same,
  --    so before withdrawn_at existed the restock relisted it.
  UPDATE public.products SET stock_quantity = 0 WHERE id = v_p;
  ASSERT (SELECT is_available FROM public.products WHERE id = v_p) IS FALSE,
    '1140: selling a withdrawn product to zero put it back on sale';
  UPDATE public.products SET stock_quantity = 5 WHERE id = v_p;
  ASSERT (SELECT is_available FROM public.products WHERE id = v_p) IS FALSE,
    '1140: a withdrawn product came back on sale when it was restocked, which is the case withdrawn_at exists for';
END $$;

ROLLBACK;
