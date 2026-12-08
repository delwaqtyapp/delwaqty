-- 1202: a named batch means that batch.
--
-- The accountant took whatever the batches' FEFO order gave it and ignored the batch the
-- caller named, so a merchant who withdrew batch B had the write-off take batch A instead -
-- the nearest expiring one. The dead batch stayed on the shelf and the fresh one left the
-- books, and nothing on any screen said which batch had actually gone.
--
-- The first assertion is the defect: named B, and only B may move. It fails against the body
-- before this migration because FEFO hands the take to A.
--
-- Rolled back. Fixtures are named zz1176 so nothing collides.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_a     bigint;
  v_b     bigint;
  v_res   jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz1176 store', 10, 0, 'active', true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz1176 lentils', 40, true, 0);

  -- Two batches on one product: A is already past its date and expires first, B is live and
  -- expires later. FEFO therefore reaches for A on every call that does not name a batch.
  v_res := public.pos_stock_apply(p_merchant_id => v_mer, p_product_id => v_p, p_op => 'receive',
                                  p_qty => 5, p_place => 'shelf', p_batch_no => 'zz1176-A',
                                  p_expiry_date => current_date - 1);
  ASSERT (v_res->>'ok')::boolean, format('1202: the first receive failed: %s', v_res);
  v_res := public.pos_stock_apply(p_merchant_id => v_mer, p_product_id => v_p, p_op => 'receive',
                                  p_qty => 5, p_place => 'shelf', p_batch_no => 'zz1176-B',
                                  p_expiry_date => current_date + 30);
  ASSERT (v_res->>'ok')::boolean, format('1202: the second receive failed: %s', v_res);

  SELECT id INTO v_a FROM public.pos_stock_batches WHERE product_id = v_p AND batch_no = 'zz1176-A';
  SELECT id INTO v_b FROM public.pos_stock_batches WHERE product_id = v_p AND batch_no = 'zz1176-B';
  ASSERT v_a IS NOT NULL AND v_b IS NOT NULL, '1202: fixture failed, both batches have to exist';

  -- ── 1. naming the live batch must take from the live batch ────────────────
  v_res := public.pos_stock_apply(p_merchant_id => v_mer, p_product_id => v_p,
                                  p_op => 'write_off', p_qty => 2, p_reason => 'expired',
                                  p_batch_id => v_b);
  ASSERT (v_res->>'ok')::boolean, format('1202: the named write-off was refused: %s', v_res);
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b AND place = 'shelf') = 3,
    format('1202: the named batch was not the one written off, B holds %s',
           (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b AND place = 'shelf'));
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_a AND place = 'shelf') = 5,
    format('1202: the write-off took the batch nobody named, A holds %s',
           (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_a AND place = 'shelf'));

  -- ── 2. naming the dead batch takes from the dead batch ───────────────────
  v_res := public.pos_stock_apply(p_merchant_id => v_mer, p_product_id => v_p,
                                  p_op => 'write_off', p_qty => 2, p_reason => 'expired',
                                  p_batch_id => v_a);
  ASSERT (v_res->>'ok')::boolean, format('1202: the second named write-off was refused: %s', v_res);
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_a AND place = 'shelf') = 3,
    '1202: naming the dead batch did not write it off';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b AND place = 'shelf') = 3,
    '1202: the second write-off moved the batch nobody named';

  -- ── 3. no batch named is unchanged: FEFO, dead first ─────────────────────
  -- The default path has to keep behaving as it did, or this fix has moved the defect
  -- instead of removing it.
  v_res := public.pos_stock_apply(p_merchant_id => v_mer, p_product_id => v_p,
                                  p_op => 'write_off', p_qty => 2, p_reason => 'expired');
  ASSERT (v_res->>'ok')::boolean, format('1202: the unnamed write-off was refused: %s', v_res);
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_a AND place = 'shelf') = 1,
    format('1202: an unnamed write-off must still take the nearest expiring batch first, A holds %s',
           (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_a AND place = 'shelf'));
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b AND place = 'shelf') = 3,
    '1202: an unnamed write-off reached a later batch before the nearest one';

  -- ── 4. the total still agrees with the batches ───────────────────────────
  ASSERT (SELECT p.stock_quantity FROM public.products p WHERE p.id = v_p)
         = (SELECT round(COALESCE(SUM(l.qty),0))::int FROM public.pos_stock_levels l WHERE l.product_id = v_p),
    '1202: the total and the batches disagree after three write-offs';
END $$;

ROLLBACK;
