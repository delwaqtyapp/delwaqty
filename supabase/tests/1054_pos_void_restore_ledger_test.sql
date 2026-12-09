-- 1054: a voided legacy sale puts the stock back AND says so on the ledger.
-- Numbered 1054, not 987: it tests 1054_pos_void_restore_ledger.sql, and 987 was a
-- borrowed number that belongs to another migration. A test carries the number of
-- the migration it tests, and a second suite for one migration takes the next free
-- number instead.
--
-- The defect this proves: 983 told the trigger that the caller owns the ledger row on
-- _pos_void_core's legacy arm (staff_id NULL), and that arm restores stock without ever
-- inserting a movement. So the restore was invisible: sum(pos_stock_moves) stopped equalling
-- products.stock_quantity, and the merchant's reconcile screen showed a disagreement with
-- nothing behind it. Every owner-app sale voided through pos_void_sale takes this arm, because
-- pos_create_sale (340:316) writes pos_sales with no staff_id.
--
-- Asserted, in the order the shop would notice them:
--   1. the void puts the units back
--   2. exactly one 'void_restore' row, carrying the quantity that came back and naming the sale
--   3. the ledger adds up to the stock again (opening + sale + restore)
--   4. a second void through the same door is a no-op that reports already_voided, and writes
--      nothing (no second restore, no second row)
--
-- Rolled back. Fixtures are named zz987 so nothing collides.
BEGIN;

DO $$
DECLARE
  v_err   text;
  v_state text;
  v_stock_before numeric;
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_p2    uuid := gen_random_uuid();
  v_sale  uuid := gen_random_uuid();
  v_res   jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz987 store', 10, 0, 'active', true);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz987 rice', 20, true, 10);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    '987: the fixture product must start at 10';

  -- The sale as pos_create_sale writes it: no staff_id, so the legacy arm owns the void.
  INSERT INTO public.pos_sales
    (id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
     payment_method, idempotency_key)
  VALUES (v_sale, v_mer, v_owner,
          jsonb_build_array(jsonb_build_object(
            'product_id', v_p, 'name', 'zz987 rice', 'qty', 2, 'unit_price', 20,
            'line_total', 40, 'stock_applied', 2)),
          40, 0, 40, 'cash', 'zz987-'||v_sale::text);

  -- Its decrement, with the ledger row the sale writer records (what 967/983 leave).
  PERFORM set_config('pos.stock_kind', 'sale', true);
  PERFORM set_config('pos.stock_ledger', 'caller', true);
  UPDATE public.products SET stock_quantity = 8, updated_at = now() WHERE id = v_p;
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);
  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty, sale_id, created_by)
    VALUES (v_mer, v_p, 'sale', -2, v_sale, v_owner);

  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 8,
    '987: the fixture sale must have taken the two units before the void';

  -- ── the void, through the door a merchant actually uses ───────────────────
  -- ── the wall beside the door ──────────────────────────────────────────────
  -- A client cannot write the column the door writes. That property holds at two
  -- layers, and this file proves both rather than expecting one message from a
  -- statement that never reaches the guard.
  --
  -- Layer one, privilege: the arithmetic form reads stock_quantity on the right of
  -- SET, and authenticated holds no SELECT on that column - 556 revokes it and grants
  -- back id alone - so Postgres refuses the statement before it fetches a row. The
  -- assertion is the property, not a message: no layer may let the number move.
  v_stock_before := (SELECT stock_quantity FROM public.products WHERE id = v_p);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL; v_state := NULL;
  BEGIN
    UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = v_p;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  PERFORM set_config('role','none',true);
  ASSERT v_state = '42501',
    format('987 pos_void_sale: a client arithmetic write to products.stock_quantity was not refused at all (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '987 pos_void_sale: the refused arithmetic write moved the number anyway';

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
    UPDATE public.products SET stock_quantity = (v_stock_before + 5)::int WHERE id = v_p;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  PERFORM set_config('role','none',true);
  ASSERT v_state = '42501' AND v_err LIKE 'STOCK_WRITE_REFUSED:%',
    format('987 pos_void_sale: the literal client write did not reach the guard (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '987 pos_void_sale: the guard let the number move';
  -- Positive control: the door's own write follows immediately and the assertions after it
  -- prove the number moved through the sanctioned path, so this negative cannot pass on a
  -- feature that does not work.
  v_res := public.pos_void_sale(v_sale, 'zz987 void');
  ASSERT (v_res->>'ok')::boolean, format('987: the void did not report ok: %s', v_res::text);

  -- 1. the stock came back
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    format('987: the void must put the two units back, stock is %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));

  -- 2. exactly one restore row, right quantity, naming the sale
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'void_restore') = 1,
    format('987: the legacy restore must be exactly one ledger row, got %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'void_restore'));
  ASSERT (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'void_restore') = 2,
    format('987: the restore row must carry the quantity that came back, got %s',
           (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'void_restore'));
  ASSERT (SELECT sale_id FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'void_restore') = v_sale,
    '987: the restore row must name the sale it belongs to';

  -- 3. the ledger explains the stock again: opening + sale + restore
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = 3,
    format('987: opening, sale and one restore - three rows, got %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p));
  ASSERT (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p) = 10,
    format('987: the ledger must add up to the stock (10), got %s',
           (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p));
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 10
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 0,
    '987: the units must come back to the shelf, not the store';

  -- 4. a second void is a no-op that says so
  v_res := public.pos_void_sale(v_sale, 'zz987 void again');
  ASSERT (v_res->>'already_voided')::boolean,
    format('987: a second void must report already_voided, got %s', v_res::text);
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'void_restore') = 1,
    '987: a second void wrote a second restore row';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    '987: a second void restored the stock again';
  -- 5. the tripwire: the double is refused at commit instead of counted
  -- The accounting trigger writes its own row when a writer has not declared ownership, and the
  -- writer writes one too. Nothing can catch that at the UPDATE, because the writer's row does
  -- not exist yet; the check is deferred, so this case inserts the pair and then forces the
  -- deferred check to run. A fresh product keeps the pair unambiguous.
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p2, v_mer, 'zz987 lentils', 20, true, 5);
  v_err := NULL; v_state := NULL;
  BEGIN
    PERFORM set_config('pos.stock_kind', 'return', true);
    -- deliberately NOT setting pos.stock_ledger: this is the writer that forgot
    UPDATE public.products SET stock_quantity = 6, updated_at = now() WHERE id = v_p2;
    PERFORM set_config('pos.stock_kind', '', true);
    INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty, created_by)
      VALUES (v_mer, v_p2, 'return', 1, v_owner);
    EXECUTE 'SET CONSTRAINTS trg_pos_stock_moves_no_double IMMEDIATE';
  EXCEPTION WHEN OTHERS THEN
    v_state := SQLSTATE; v_err := SQLERRM;
  END;
  ASSERT v_state = 'PS001' AND v_err LIKE 'STOCK_LEDGER_DOUBLE:%',
    format('987: a writer that updated stock without setting pos.stock_ledger and then inserted its own movement must be refused with STOCK_LEDGER_DOUBLE (PS001), got state %s, error %s',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p2) = 5,
    '987: the refused transaction must leave the stock alone';

  -- 5b. the negative: two movements of the same product and the same quantity, each recorded by
  -- its own writer, are two real changes and must survive. A check that refused this would
  -- refuse every transaction that moves the same quantity twice.
  PERFORM set_config('pos.stock_kind', 'return', true);
  PERFORM set_config('pos.stock_ledger', 'caller', true);
  UPDATE public.products SET stock_quantity = 11, updated_at = now() WHERE id = v_p;
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);
  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty, created_by)
    VALUES (v_mer, v_p, 'return', 1, v_owner);
  PERFORM set_config('pos.stock_kind', 'return', true);
  PERFORM set_config('pos.stock_ledger', 'caller', true);
  UPDATE public.products SET stock_quantity = 12, updated_at = now() WHERE id = v_p;
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);
  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty, created_by)
    VALUES (v_mer, v_p, 'return', 1, v_owner);
  EXECUTE 'SET CONSTRAINTS trg_pos_stock_moves_no_double IMMEDIATE';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return') = 2,
    format('987: two writer-recorded movements of the same product and quantity must both survive, got %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return'));
END $$;

ROLLBACK;
