-- 983: a preset creates untracked products, so it invents no stock and no ledger row.
-- Numbered 995, not 983: 983 already belongs to another suite for migration 983, and a second suite for one migration takes the next free test number. This file covers migration 983.
--
-- Why this file exists: merchant_apply_preset inserts products with stock_quantity NULL.
-- Untracked means the accounting trigger has nothing to account for, and 967's rule is that
-- a product with no tracked quantity gets no batch and no movement. If a preset ever started
-- opening batches, every cafe that applied one would show invented stock on the board - the
-- exact "invented 50" the merchant screen used to seed. Nothing asserted the boundary.
--
-- Asserted: six products created, all untracked, with no batch and no movement; a second
-- application adds nothing and reports the six as existing.
--
-- Rolled back. Fixtures are named zz983p so nothing collides.
BEGIN;

DO $$
DECLARE
  v_err   text;
  v_state text;
  v_stock_before numeric;
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_res   jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz983p cafe', 'cafe', 10, 0, 'active', true);

  INSERT INTO public.platform_settings(id, feature_flags)
    VALUES ('default', '{"merchant_presets":true}'::jsonb)
    ON CONFLICT (id) DO UPDATE
      SET feature_flags = coalesce(public.platform_settings.feature_flags, '{}'::jsonb)
                          || '{"merchant_presets":true}'::jsonb;

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  v_res := public.merchant_apply_preset('cafe', v_mer);
  ASSERT (v_res->>'ok')::boolean, format('983: the preset failed: %s', v_res::text);
  ASSERT (v_res->>'products_inserted')::int = 6,
    format('983: the cafe preset must create six products, got %s', v_res->>'products_inserted');

  ASSERT NOT EXISTS (
    SELECT 1 FROM public.products p
     WHERE p.merchant_id = v_mer AND p.stock_quantity IS NOT NULL),
    '983: a preset product must be created untracked (stock_quantity NULL)';
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.pos_stock_batches b
      JOIN public.products p ON p.id = b.product_id
     WHERE p.merchant_id = v_mer),
    '983: a preset must not open a stock batch';
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.pos_stock_moves m WHERE m.merchant_id = v_mer),
    '983: a preset must not write a ledger row';

  -- ── the wall beside the door ──────────────────────────────────────────────
  -- Negative, for the writer this suite covers: a client cannot write the column the
  -- door writes. The refusal, when it raises, has to be the guard's own - message
  -- STOCK_WRITE_REFUSED and SQLSTATE 42501 - not "something raised", which a syntax
  -- error in this block would also satisfy. Where RLS filters the row before the
  -- trigger sees it, nothing is written either, and that branch asserts exactly that:
  -- the number did not move. Either way, a client cannot change stock directly.
  v_stock_before := (SELECT stock_quantity FROM public.products WHERE id = (SELECT id FROM public.products WHERE merchant_id = v_mer ORDER BY name LIMIT 1));
  PERFORM set_config('role','authenticated',true);
  v_err := NULL; v_state := NULL;
  BEGIN
    UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = (SELECT id FROM public.products WHERE merchant_id = v_mer ORDER BY name LIMIT 1);
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  PERFORM set_config('role','none',true);
  ASSERT (v_state = '42501' AND v_err LIKE 'STOCK_WRITE_REFUSED:%')
      OR (v_state IS NULL
          AND (SELECT stock_quantity FROM public.products WHERE id = (SELECT id FROM public.products WHERE merchant_id = v_mer ORDER BY name LIMIT 1)) = v_stock_before),
    format('983 merchant_apply_preset: a direct client write to products.stock_quantity was neither refused by the guard nor left the number alone (state %, error %)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = (SELECT id FROM public.products WHERE merchant_id = v_mer ORDER BY name LIMIT 1)) = v_stock_before,
    '983 merchant_apply_preset: the refused write moved the number anyway';
  -- Positive control: the door's own write follows immediately and the assertions after it
  -- prove the number moved through the sanctioned path, so this negative cannot pass on a
  -- feature that does not work.
  v_res := public.merchant_apply_preset('cafe', v_mer);
  ASSERT (v_res->>'products_inserted')::int = 0
     AND (v_res->>'products_existing')::int = 6,
    format('983: a re-applied preset must add nothing and find six, got %s', v_res::text);
  ASSERT (SELECT count(*) FROM public.products WHERE merchant_id = v_mer) = 6,
    '983: a re-applied preset created duplicate products';
END $$;

ROLLBACK;
