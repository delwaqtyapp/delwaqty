-- 1131: a merchant owner cannot write the batch tables directly.
--
-- pos_stock_batches, pos_stock_receipts and pos_alert_dismissals were created with
-- `FOR ALL TO authenticated` policies scoped to the owner or an admin, while
-- pos_stock_levels and pos_stock_ops got SELECT-only policies with a comment explaining
-- why: quantity is written by the definer functions and by nothing else. The reasoning was
-- written down and then applied to two of the four tables, and the two it missed are the
-- two that cascade.
--
-- Two verbs a merchant owner had from that policy, and both are the defect this series
-- exists to remove, wearing the series' own clothes:
--
--   * UPDATE pos_stock_batches SET expiry_date = ... - 1135's expiry rule reads that column,
--     so the till sells expired stock with no ops row and no ledger row;
--   * DELETE FROM pos_stock_batches - pos_stock_levels.batch_id is ON DELETE CASCADE, so the
--     levels go with it: quantity is gone, products.shelf_qty/store_qty go stale, and the
--     ledger is untouched.
--
-- What this asserts, for each of the three tables: the owner's direct UPDATE is refused and
-- the owner's direct DELETE is refused, both by privilege (SQLSTATE 42501) rather than by a
-- policy quietly filtering the row, because a filtered row also "writes nothing" while
-- leaving the grant in place for the next table that forgets its policy. And one positive
-- control: the owner can still SELECT a batch, so a REVOKE that also closed reads would be
-- caught here rather than by the first shop that opened the stock board.
--
-- Rolled back. Fixtures are named zz1131w so nothing collides.

BEGIN;

DO $$
DECLARE
  v_owner  uuid := gen_random_uuid();
  v_mer    uuid := gen_random_uuid();
  v_p      uuid := gen_random_uuid();
  v_batch  bigint;
  v_receipt bigint;
  v_dismiss bigint;
  v_err    text;
  v_state  text;
  v_seen   bigint;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text || '@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role)
    VALUES (v_owner, v_owner::text || '@example.invalid', 'merchant')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz1131w store', 'grocery', 10, 0, 'active', true);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz1131w rice', 20, true, 5);

  INSERT INTO public.pos_stock_batches(merchant_id, product_id, batch_no, expiry_date, unit_cost)
    VALUES (v_mer, v_p, 'zz1131w-b1', current_date + 30, 10) RETURNING id INTO v_batch;
  INSERT INTO public.pos_stock_receipts(merchant_id, supplier, invoice_no, total_cost)
    VALUES (v_mer, 'zz1131w supplier', 'zz1131w-inv', 100) RETURNING id INTO v_receipt;
  INSERT INTO public.pos_alert_dismissals(merchant_id, product_id, rule, dedupe_key, dismissed_by)
    VALUES (v_mer, v_p, 'expiry', 'zz1131w-2026-12-31', v_owner) RETURNING id INTO v_dismiss;
  INSERT INTO public.pos_stock_levels(batch_id, product_id, place, qty)
    VALUES (v_batch, v_p, 'shelf', 5);

  -- From here the session is the merchant owner, which is the role the policies were
  -- written for and the role the grant was given to.
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);

  -- ── pos_stock_batches: the expiry move, then the cascade delete ─────────────
  v_state := NULL; v_err := NULL;
  BEGIN
    UPDATE public.pos_stock_batches SET expiry_date = current_date + 400 WHERE id = v_batch;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  ASSERT v_state = '42501',
    format('1131: a merchant owner could UPDATE pos_stock_batches.expiry_date (state %s, error %s) - the expiry rule reads that column, so the till would sell expired stock with no ops row and no ledger row',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));

  v_state := NULL; v_err := NULL;
  BEGIN
    DELETE FROM public.pos_stock_batches WHERE id = v_batch;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  ASSERT v_state = '42501',
    format('1131: a merchant owner could DELETE a pos_stock_batches row (state %s, error %s) - pos_stock_levels.batch_id is ON DELETE CASCADE, so the quantity would go with it and the ledger would not see it',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));

  -- The read must survive the revoke, or the stock board is closed to the shop it is for.
  SELECT count(*) INTO v_seen FROM public.pos_stock_batches WHERE id = v_batch;
  ASSERT v_seen = 1,
    format('1131: the owner can no longer read the batch it owns (%s rows visible) - the revoke must close writes, not reads', v_seen);

  -- ── pos_stock_receipts ──────────────────────────────────────────────────────
  v_state := NULL; v_err := NULL;
  BEGIN
    UPDATE public.pos_stock_receipts SET total_cost = 1 WHERE id = v_receipt;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  ASSERT v_state = '42501',
    format('1131: a merchant owner could UPDATE pos_stock_receipts (state %s, error %s) - a receipt is the record a batch was received against',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));

  v_state := NULL; v_err := NULL;
  BEGIN
    DELETE FROM public.pos_stock_receipts WHERE id = v_receipt;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  ASSERT v_state = '42501',
    format('1131: a merchant owner could DELETE a pos_stock_receipts row (state %s, error %s)',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));

  -- ── pos_alert_dismissals ────────────────────────────────────────────────────
  -- This one is a judgement call and it is written down rather than assumed: a dismissal is
  -- not a stock movement, so a direct write here does not skip the ledger. It is revoked
  -- with the other two because the dismissal is what tells the board an alert was seen, and
  -- a client that can write or delete it can silence an expiry alert for a product whose
  -- stock it cannot otherwise touch. If a shop ever needs to dismiss from the client, that
  -- becomes a definer function with its own row in the ledger of who dismissed what.
  v_state := NULL; v_err := NULL;
  BEGIN
    UPDATE public.pos_alert_dismissals SET snooze_until = now() + interval '30 days' WHERE id = v_dismiss;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  ASSERT v_state = '42501',
    format('1131: a merchant owner could UPDATE pos_alert_dismissals (state %s, error %s) - a client that can move the snooze can silence an expiry alert',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));

  v_state := NULL; v_err := NULL;
  BEGIN
    DELETE FROM public.pos_alert_dismissals WHERE id = v_dismiss;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  ASSERT v_state = '42501',
    format('1131: a merchant owner could DELETE a pos_alert_dismissals row (state %s, error %s)',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
END
$$;

ROLLBACK;
