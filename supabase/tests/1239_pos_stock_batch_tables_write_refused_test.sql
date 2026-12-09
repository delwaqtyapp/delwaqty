-- 1239: a merchant owner cannot write the batch tables directly.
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
--   * UPDATE pos_stock_batches SET expiry_date = ... - 1243's expiry rule reads that column,
--     so the till sells expired stock with no ops row and no ledger row;
--   * DELETE FROM pos_stock_batches - pos_stock_levels.batch_id is ON DELETE CASCADE, so the
--     levels go with it: quantity is gone, products.shelf_qty/store_qty go stale, and the
--     ledger is untouched.
--
-- What this asserts, in two halves that answer different questions:
--
--   1. THE GRANT ITSELF, from the catalog: for each of the three tables, `authenticated` and
--      `anon` hold no INSERT, no UPDATE and no DELETE. Three tables x three verbs x two roles
--      is eighteen lookups, and the assertion reports how many it made and names every pair
--      that is still granted. This is the half that pins the object rather than the outcome.
--
--   2. THE OUTCOME, as the merchant owner: the direct UPDATE and the direct DELETE are
--      refused, for each of the three tables.
--
-- Half 2 alone cannot tell "the grant is gone" from "a policy said no": SQLSTATE 42501 is
-- raised both by a privilege refusal and by a row-level security violation ("new row
-- violates row-level security policy for table ..."). Restore the grant and add a WITH CHECK
-- that rejects, and all six behavioural assertions stay green with the privilege back in
-- place. Half 1 is what closes that, and it is also the half that fails on the next commit
-- that forgets the revoke rather than the next table that forgets its policy.
--
-- The three positive controls are the other side: the owner can still SELECT a row it owns in
-- each of the three tables, so a REVOKE that also closed reads - or a policy that closed them -
-- is caught here rather than by the first shop that opened the stock board.
--
-- The grants here come from default privileges, not from this file: 1239 creates the tables and
-- grants nothing, so what `authenticated` holds depends on which role applied the chain.
-- 000_baseline's `FOR ROLE postgres` defaults grant it SELECT, REFERENCES, TRIGGER and MAINTAIN
-- and no write verb, while the `FOR ROLE supabase_admin` defaults (wrapped in
-- `EXCEPTION WHEN insufficient_privilege`) grant DELETE, INSERT and UPDATE to both anon and
-- authenticated. The revoke is what makes the answer the same either way, and half 1 is what
-- says so out loud.
--
-- Failures are collected rather than thrown one at a time: a plpgsql ASSERT aborts the block, so
-- eighteen separate asserts would report the first missing privilege and never reach the writes.
-- One run reports every failed check.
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
  v_pairs  int;
  v_held   text;
  v_fail   text[] := '{}';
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

  -- ── half 1: the grant, read from the catalog ────────────────────────────────
  -- Run before the session becomes the owner: this is a question about the table's ACL, not
  -- about what the current session can reach, and it must not depend on the owner being able
  -- to touch the table at all.
  SELECT count(*),
         string_agg(format('%s has %s on %s', r, v, t), ', ' ORDER BY t, v, r)
           FILTER (WHERE has_table_privilege(r, t, v))
    INTO v_pairs, v_held
    FROM unnest(ARRAY['authenticated', 'anon']) r
    CROSS JOIN unnest(ARRAY['INSERT', 'UPDATE', 'DELETE']) v
    CROSS JOIN unnest(ARRAY['public.pos_stock_batches',
                            'public.pos_stock_receipts',
                            'public.pos_alert_dismissals']) t;

  IF v_pairs <> 18 THEN
    v_fail := v_fail || format('1211: the grant check looked at %s privilege pairs, not 18 - the check is wrong, not the tables', v_pairs);
  END IF;
  IF v_held IS NOT NULL THEN
    v_fail := v_fail || format('1211: the revoke did not take: %s', v_held);
  END IF;

  -- From here the session is the merchant owner, which is the role the policies were
  -- written for and the role the grant was given to.
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);

  -- ── half 2: pos_stock_batches - the expiry move, then the cascade delete ────
  v_state := NULL; v_err := NULL;
  BEGIN
    UPDATE public.pos_stock_batches SET expiry_date = current_date + 400 WHERE id = v_batch;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1211: a merchant owner could UPDATE pos_stock_batches.expiry_date (state %s, error %s) - the expiry rule reads that column, so the till would sell expired stock with no ops row and no ledger row',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  v_state := NULL; v_err := NULL;
  BEGIN
    DELETE FROM public.pos_stock_batches WHERE id = v_batch;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1211: a merchant owner could DELETE a pos_stock_batches row (state %s, error %s) - pos_stock_levels.batch_id is ON DELETE CASCADE, so the quantity would go with it and the ledger would not see it',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  -- The read must survive the revoke, or the stock board is closed to the shop it is for.
  SELECT count(*) INTO v_seen FROM public.pos_stock_batches WHERE id = v_batch;
  IF v_seen <> 1 THEN
    v_fail := v_fail || format('1211: the owner can no longer read the batch it owns (%s rows visible) - the revoke must close writes, not reads', v_seen);
  END IF;

  -- ── half 2: pos_stock_receipts ──────────────────────────────────────────────
  v_state := NULL; v_err := NULL;
  BEGIN
    UPDATE public.pos_stock_receipts SET total_cost = 1 WHERE id = v_receipt;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1211: a merchant owner could UPDATE pos_stock_receipts (state %s, error %s) - a receipt is the record a batch was received against',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  v_state := NULL; v_err := NULL;
  BEGIN
    DELETE FROM public.pos_stock_receipts WHERE id = v_receipt;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1211: a merchant owner could DELETE a pos_stock_receipts row (state %s, error %s)',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  SELECT count(*) INTO v_seen FROM public.pos_stock_receipts WHERE id = v_receipt;
  IF v_seen <> 1 THEN
    v_fail := v_fail || format('1211: the owner can no longer read its own receipt (%s rows visible) - a revoke that closed reads would pass every assertion above and break the screen', v_seen);
  END IF;

  -- ── half 2: pos_alert_dismissals ────────────────────────────────────────────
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
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1211: a merchant owner could UPDATE pos_alert_dismissals (state %s, error %s) - a client that can move the snooze can silence an expiry alert',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  v_state := NULL; v_err := NULL;
  BEGIN
    DELETE FROM public.pos_alert_dismissals WHERE id = v_dismiss;
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_fail := v_fail || format('1211: a merchant owner could DELETE a pos_alert_dismissals row (state %s, error %s)',
           coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  SELECT count(*) INTO v_seen FROM public.pos_alert_dismissals WHERE id = v_dismiss;
  IF v_seen <> 1 THEN
    v_fail := v_fail || format('1211: the owner can no longer read its own dismissal (%s rows visible) - the board would show a dismissed alert again', v_seen);
  END IF;

  -- ── one report for the whole file ───────────────────────────────────────────
  IF array_length(v_fail, 1) IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'assert_failure',
      MESSAGE = format('1211: %s assertion(s) failed', array_length(v_fail, 1)),
      DETAIL  = array_to_string(v_fail, E'\n');
  END IF;
END
$$;

ROLLBACK;
