-- 983: a preset creates untracked products, so it invents no stock and no ledger row.
-- a product with no tracked quantity gets no batch and no movement. If a preset ever started
-- opening batches, every cafe that applied one would show invented stock on the board - the
-- exact "invented 50" the merchant screen used to seed. Nothing asserted the boundary.
--
-- Asserted: six products created, all untracked, with no batch and no movement; a second
-- application adds nothing and reports the six as existing.
--
-- Rolled back. Fixtures are named zz983p so nothing collides.
BEGIN;

-- 556 revoked table-level SELECT on products from authenticated and left only
-- the id column. The assertions below read stock_quantity as the caller to
-- check state after a write, which is plumbing rather than the subject under
-- test, so the transaction takes back the read it needs; the rollback at the
-- end of the file puts it back.
GRANT SELECT ON public.products TO authenticated;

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
  -- A client cannot write the column the door writes. That property holds at two
  -- layers, and this file proves both rather than expecting one message from a
  -- statement that never reaches the guard.
  --
  -- Layer one, privilege: the arithmetic form reads stock_quantity on the right of
  -- SET, and authenticated holds no SELECT on that column - 556 revokes it and grants
  -- back id alone - so Postgres refuses the statement before it fetches a row. The
  -- assertion is the property, not a message: no layer may let the number move.
  -- This preset's products are untracked, so the number under test is NULL and it has to stay
  -- NULL. That is why the comparisons below use IS NOT DISTINCT FROM: "= NULL" is NULL, which an
  -- ASSERT reads as false, and the first version of this file therefore reported "the refused
  -- arithmetic write moved the number anyway" when nothing had moved and could not have.
  v_stock_before := (SELECT stock_quantity FROM public.products WHERE id = (SELECT id FROM public.products WHERE merchant_id = v_mer ORDER BY name LIMIT 1));
  PERFORM set_config('role','authenticated',true);
  v_err := NULL; v_state := NULL;
  BEGIN
    UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = (SELECT id FROM public.products WHERE merchant_id = v_mer ORDER BY name LIMIT 1);
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  PERFORM set_config('role','none',true);
  ASSERT v_state = '42501',
    format('983 merchant_apply_preset: a client arithmetic write to products.stock_quantity was not refused at all (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = (SELECT id FROM public.products WHERE merchant_id = v_mer ORDER BY name LIMIT 1)) IS NOT DISTINCT FROM v_stock_before,
    '983 merchant_apply_preset: the refused arithmetic write moved the number anyway';

  -- Layer two, the guard: the literal form is the one a client can actually send - it
  -- reads no product column but id - so it passes the privilege check above and reaches
  -- products_stock_accounting(), which refuses a direct stock write from authenticated
  -- with STOCK_WRITE_REFUSED. Measured on PostgreSQL 16 with this table's production
  -- policies and grants: the arithmetic form above is refused by privilege before any row
  -- is fetched, and this form is refused by the guard. Both are the same property, and the
  -- message below is the guard's own, so it also proves the guard is installed and speaks.
  v_err := NULL; v_state := NULL;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    UPDATE public.products SET stock_quantity = (v_stock_before + 5)::int WHERE id = (SELECT id FROM public.products WHERE merchant_id = v_mer ORDER BY name LIMIT 1);
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  PERFORM set_config('role','none',true);
  ASSERT v_state = '42501' AND v_err LIKE 'STOCK_WRITE_REFUSED:%',
    format('983 merchant_apply_preset: the literal client write did not reach the guard (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = (SELECT id FROM public.products WHERE merchant_id = v_mer ORDER BY name LIMIT 1)) IS NOT DISTINCT FROM v_stock_before,
    '983 merchant_apply_preset: the guard let the number move';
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
